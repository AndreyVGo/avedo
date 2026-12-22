import AppKit
import DeskCore
@preconcurrency import EventKit

@MainActor
final class EventKitCalendarStore: CalendarStoring {
    private struct EventStoreBox: @unchecked Sendable {
        let store: EKEventStore
    }

    private var eventStore: EKEventStore?
    private var requesting = false
    private var cache = CalendarDayCache(ttl: 60)
    private var generation = 0
    private var dayGeneration: [Date: Int] = [:]
    private var changeObserver: NSObjectProtocol?
    private let loadQueue = DispatchQueue(label: "com.avedo.mac.calendar", qos: .userInitiated)

    deinit {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
    }

    func load(day: Date, update: @escaping @MainActor (CalendarDay?) -> Void) {
        let start = Calendar.current.startOfDay(for: day)
        load(days: [start], requestsAccess: true, force: false) { pictures in
            update(pictures?[start])
        }
    }

    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor ([Date: CalendarDay]?) -> Void
    ) {
        let calendar = Calendar.current
        let normalized = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted()
        guard !normalized.isEmpty else {
            update([:])
            return
        }
        let status = EKEventStore.authorizationStatus(for: .event)
        if Self.hasEventAccess(status) {
            loadFull(days: normalized, force: force, update: update)
        } else if status == .notDetermined {
            guard requestsAccess else {
                update(nil)
                return
            }
            guard !requesting else { return }
            requesting = true
            let requestStore = store()
            if #available(macOS 14.0, *) {
                requestStore.requestFullAccessToEvents { [weak self] granted, _ in
                    Task { @MainActor in
                        guard let self else { return }
                        self.requesting = false
                        if granted {
                            self.load(days: normalized, requestsAccess: false, force: force, update: update)
                        } else {
                            update(nil)
                        }
                    }
                }
            } else {
                requestStore.requestAccess(to: .event) { [weak self] granted, _ in
                    Task { @MainActor in
                        guard let self else { return }
                        self.requesting = false
                        if granted {
                            self.load(days: normalized, requestsAccess: false, force: force, update: update)
                        } else {
                            update(nil)
                        }
                    }
                }
            }
        } else {
            update(nil)
        }
    }

    private nonisolated static func hasEventAccess(_ status: EKAuthorizationStatus) -> Bool {
        if #available(macOS 14.0, *) {
            return status == .fullAccess
        } else {
            return status == .authorized
        }
    }

    private func loadFull(
        days: [Date],
        force: Bool,
        update: @escaping @MainActor ([Date: CalendarDay]?) -> Void
    ) {
        let now = Date()
        var result: [Date: CalendarDay] = [:]
        var missing: [Date] = []
        for day in days {
            if force {
                cache.remove(day: day)
                missing.append(day)
            } else if let picture = cache.picture(for: day, now: now) {
                result[day] = picture
            } else {
                missing.append(day)
            }
        }
        if missing.isEmpty {
            update(result)
            return
        }
        generation += 1
        let requestGeneration = generation
        for day in missing {
            dayGeneration[day] = requestGeneration
        }
        let startedAt = Date()
        let eventStore = EventStoreBox(store: store())
        let queue = loadQueue
        queue.async { [weak self] in
            let pictures = Self.pictures(days: missing, store: eventStore.store)
            Task { @MainActor in
                guard let self else { return }
                for day in missing {
                    guard let picture = pictures[day] else { continue }
                    if self.dayGeneration[day] == requestGeneration {
                        self.cache.store(picture, for: day, at: startedAt)
                    }
                    result[day] = picture
                }
                update(result)
            }
        }
    }

    private func invalidateCache() {
        cache.invalidate()
        generation += 1
        dayGeneration.removeAll()
    }

    func makeEvent(on day: Date) -> CalendarScreenRequest? {
        guard Self.hasEventAccess(EKEventStore.authorizationStatus(for: .event)) else { return nil }
        let eventStore = store()
        guard let calendar = eventStore.defaultCalendarForNewEvents else { return nil }
        let event = EKEvent(eventStore: eventStore)
        event.calendar = calendar
        event.title = ""
        let start = nine(on: day)
        event.startDate = start
        event.endDate = start.addingTimeInterval(3600)
        event.isAllDay = false
        do {
            try eventStore.save(event, span: .thisEvent, commit: true)
        } catch {
            return nil
        }
        invalidateCache()
        return present(event)
    }

    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest? {
        guard Self.hasEventAccess(EKEventStore.authorizationStatus(for: .event)) else { return nil }
        guard let event = find(eventID, on: day) else { return nil }
        return present(event)
    }

    func remove(eventID: String, on day: Date) -> Bool {
        guard Self.hasEventAccess(EKEventStore.authorizationStatus(for: .event)) else { return false }
        let eventStore = store()
        guard let event = find(eventID, on: day) else { return false }
        do {
            try eventStore.remove(event, span: .thisEvent, commit: true)
            invalidateCache()
            return true
        } catch {
            return false
        }
    }

    private func store() -> EKEventStore {
        if let eventStore { return eventStore }
        let created = EKEventStore()
        eventStore = created
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: created,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.invalidateCache()
            }
        }
        return created
    }

    private nonisolated static func pictures(days: [Date], store: EKEventStore) -> [Date: CalendarDay] {
        guard let first = days.first, let last = days.last else { return [:] }
        let end = dayBounds(last).end
        let eventCalendars = store.calendars(for: .event)
        let calendars = eventCalendars.map {
            DeskCalendar(id: $0.calendarIdentifier, title: $0.title)
        }.sorted { $0.title < $1.title }
        let rows = events(between: first, and: end, calendars: eventCalendars, store: store).compactMap { event -> DeskEvent? in
            row(event)
        }
        var result: [Date: CalendarDay] = [:]
        for day in days {
            let bounds = dayBounds(day)
            let visible = rows
                .filter { $0.starts < bounds.end && $0.ends > bounds.start }
                .sorted { $0.starts < $1.starts }
            result[day] = CalendarDay(day: bounds.start, calendars: calendars, events: visible)
        }
        return result
    }

    private nonisolated static func events(on day: Date, store: EKEventStore) -> [EKEvent] {
        let bounds = dayBounds(day)
        let calendars = store.calendars(for: .event)
        return events(between: bounds.start, and: bounds.end, calendars: calendars, store: store)
    }

    private nonisolated static func events(
        between start: Date,
        and end: Date,
        calendars: [EKCalendar],
        store: EKEventStore
    ) -> [EKEvent] {
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate)
    }

    private func events(on day: Date) -> [EKEvent] {
        Self.events(on: day, store: store())
    }

    private func find(_ eventID: String, on day: Date) -> EKEvent? {
        events(on: day).first { event in
            guard let row = Self.row(event) else { return false }
            return row.id == eventID
        }
    }

    private nonisolated static func row(_ event: EKEvent) -> DeskEvent? {
        guard let starts = event.startDate, let ends = event.endDate else { return nil }
        let identifier = event.calendarItemIdentifier
        guard !identifier.isEmpty else { return nil }
        return DeskEvent(
            id: DeskEvent.rowID(identifier: identifier, starts: starts),
            calendarID: event.calendar?.calendarIdentifier ?? "",
            calendarTitle: event.calendar?.title ?? "",
            title: event.title ?? "",
            starts: starts,
            ends: ends,
            allDay: event.isAllDay
        )
    }

    private func present(_ event: EKEvent) -> CalendarScreenRequest? {
        guard let row = Self.row(event) else { return nil }
        let identifier = event.calendarItemIdentifier
        guard let url = CalendarSystemScreen.url(identifier: identifier, starts: row.starts) else { return nil }
        NSWorkspace.shared.open(url)
        return CalendarScreenRequest(eventID: row.id, url: url)
    }

    private func nine(on day: Date) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start) ?? start
    }

    private nonisolated static func dayBounds(_ day: Date) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return (start, end)
    }
}
