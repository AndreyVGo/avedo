import AvedoCore
@preconcurrency import EventKit

@MainActor
final class EventKitRemindersStore: RemindersStoring {
    private struct StoreBox: @unchecked Sendable {
        let store: EKEventStore
    }

    private var eventStore: EKEventStore?
    private var requesting = false
    private var storeChangeObserver: NSObjectProtocol?
    private var storeChangeHandler: (@MainActor () -> Void)?
    private let queue = DispatchQueue(
        label: "com.avedo.mac.reminders",
        qos: .userInitiated
    )

    deinit {
        if let storeChangeObserver {
            NotificationCenter.default.removeObserver(storeChangeObserver)
        }
    }

    private func store() -> EKEventStore {
        if let eventStore { return eventStore }
        let created = EKEventStore()
        eventStore = created
        return created
    }

    /// Проверка доступа без запроса системного диалога.
    var accessState: RemindersAccessState {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if Self.hasRemindersAccess(status) { return .granted }
        if status == .notDetermined { return .notDetermined }
        return .denied
    }

    /// Явный запрос полного доступа (системный диалог показывает система один раз).
    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void) {
        requestFullAccess(update)
    }

    private func requestFullAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if Self.hasRemindersAccess(status) {
            completion(true)
            return
        }
        guard status == .notDetermined else {
            completion(false)
            return
        }
        guard !requesting else {
            completion(false)
            return
        }
        requesting = true
        let requestStore = store()
        if #available(macOS 14.0, *) {
            requestStore.requestFullAccessToReminders { [weak self] granted, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.requesting = false
                    completion(granted)
                }
            }
        } else {
            requestStore.requestAccess(to: .reminder) { [weak self] granted, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.requesting = false
                    completion(granted)
                }
            }
        }
    }

    private nonisolated static func hasRemindersAccess(_ status: EKAuthorizationStatus) -> Bool {
        if #available(macOS 14.0, *) {
            return status == .fullAccess
        } else {
            return status == .authorized
        }
    }

    /// Наблюдение EKEventStoreChanged. Регистрация не требует доступа и не читает данные.
    func startObservingStoreChanges(_ handler: @escaping @MainActor () -> Void) {
        storeChangeHandler = handler
        guard storeChangeObserver == nil else { return }
        storeChangeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.storeChangeHandler?()
            }
        }
    }

    func stopObservingStoreChanges() {
        if let storeChangeObserver {
            NotificationCenter.default.removeObserver(storeChangeObserver)
            self.storeChangeObserver = nil
        }
        storeChangeHandler = nil
    }

    func loadList(
        named name: String,
        identifier: String?,
        update: @escaping @MainActor (RemindersLoadResult) -> Void
    ) {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if Self.hasRemindersAccess(status) {
            fetch(name: name, identifier: identifier, update: update)
            return
        }
        guard status == .notDetermined else {
            update(.denied)
            return
        }
        guard !requesting else {
            update(.failed("Запрос доступа к «Напоминаниям» уже открыт."))
            return
        }
        requesting = true
        let requestStore = store()
        if #available(macOS 14.0, *) {
            requestStore.requestFullAccessToReminders { [weak self] granted, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.requesting = false
                    if granted {
                        self.fetch(name: name, identifier: identifier, update: update)
                    } else {
                        update(.denied)
                    }
                }
            }
        } else {
            requestStore.requestAccess(to: .reminder) { [weak self] granted, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.requesting = false
                    if granted {
                        self.fetch(name: name, identifier: identifier, update: update)
                    } else {
                        update(.denied)
                    }
                }
            }
        }
    }

    private func fetch(
        name: String,
        identifier: String?,
        update: @escaping @MainActor (RemindersLoadResult) -> Void
    ) {
        let box = StoreBox(store: store())
        queue.async {
            let result = Self.load(name: name, identifier: identifier, store: box.store)
            Task { @MainActor in
                update(result)
            }
        }
    }

    func create(
        _ reminder: AvedoReminder,
        inList listIdentifier: String,
        update: @escaping @MainActor (AvedoReminder?) -> Void
    ) {
        guard Self.hasRemindersAccess(EKEventStore.authorizationStatus(for: .reminder)) else {
            update(nil)
            return
        }
        let box = StoreBox(store: store())
        queue.async {
            let created = Self.create(reminder, inList: listIdentifier, store: box.store)
            Task { @MainActor in
                update(created)
            }
        }
    }

    func update(_ reminder: AvedoReminder, update: @escaping @MainActor (Bool) -> Void) {
        guard Self.hasRemindersAccess(EKEventStore.authorizationStatus(for: .reminder)) else {
            update(false)
            return
        }
        let box = StoreBox(store: store())
        queue.async {
            let ok = Self.update(reminder, store: box.store)
            Task { @MainActor in
                update(ok)
            }
        }
    }

    func remove(
        identifier: String,
        inList listIdentifier: String,
        update: @escaping @MainActor (Bool) -> Void
    ) {
        guard Self.hasRemindersAccess(EKEventStore.authorizationStatus(for: .reminder)) else {
            update(false)
            return
        }
        let box = StoreBox(store: store())
        queue.async {
            let ok = Self.remove(identifier: identifier, inList: listIdentifier, store: box.store)
            Task { @MainActor in
                update(ok)
            }
        }
    }

    // MARK: - Фоновая работа с EKEventStore (только последовательная очередь)

    private nonisolated static func load(
        name: String,
        identifier: String?,
        store: EKEventStore
    ) -> RemindersLoadResult {
        let calendar: EKCalendar
        if let existing = existingList(name: name, identifier: identifier, store: store) {
            calendar = existing
        } else {
            guard let created = createList(named: name, store: store) else {
                return .failed("не удалось создать список «\(name)»")
            }
            calendar = created
        }
        let predicate = store.predicateForReminders(in: [calendar])
        let semaphore = DispatchSemaphore(value: 0)
        var fetched: [EKReminder] = []
        _ = store.fetchReminders(matching: predicate) { reminders in
            fetched = reminders ?? []
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + 30) == .success else {
            return .failed("«Напоминания» не ответили вовремя")
        }
        let rows = fetched.compactMap { row($0) }.sorted { $0.identifier < $1.identifier }
        return .loaded(RemindersListSnapshot(
            listIdentifier: calendar.calendarIdentifier,
            listTitle: calendar.title,
            calendarIdentifier: calendar.calendarIdentifier,
            reminders: rows,
            sourceIsLocal: calendar.source?.sourceType == .local
        ))
    }

    private nonisolated static func existingList(
        name: String,
        identifier: String?,
        store: EKEventStore
    ) -> EKCalendar? {
        let calendars = store.calendars(for: .reminder)
        if let identifier, !identifier.isEmpty,
           let found = calendars.first(where: { $0.calendarIdentifier == identifier }) {
            return found
        }
        return calendars.first { $0.title == name }
    }

    private nonisolated static func createList(named name: String, store: EKEventStore) -> EKCalendar? {
        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = name
        guard let source = sourceForNewList(store: store) else { return nil }
        calendar.source = source
        do {
            try store.saveCalendar(calendar, commit: true)
            return calendar
        } catch {
            return nil
        }
    }

    /// Место для нового списка: iCloud с напоминаниями, иначе локальный источник.
    /// Default calendar не используется: он часто и есть локальный, а список
    /// в локальном источнике не попадёт на телефон.
    private nonisolated static func sourceForNewList(store: EKEventStore) -> EKSource? {
        let sources = store.sources
        let infos = sources.map { source in
            RemindersSourceInfo(
                identifier: source.sourceIdentifier,
                title: source.title,
                kind: sourceKind(source),
                hasReminders: !source.calendars(for: .reminder).isEmpty
            )
        }
        guard let chosen = RemindersListSource.choose(from: infos) else { return nil }
        return sources.first { $0.sourceIdentifier == chosen.identifier }
    }

    private nonisolated static func sourceKind(_ source: EKSource) -> RemindersSourceKind {
        if source.sourceType == .local { return .local }
        if source.sourceType == .calDAV || source.sourceType == .mobileMe { return .iCloud }
        if source.title.caseInsensitiveCompare("iCloud") == .orderedSame { return .iCloud }
        return .other
    }

    private nonisolated static func row(_ reminder: EKReminder) -> AvedoReminder? {
        let identifier = reminder.calendarItemIdentifier
        guard !identifier.isEmpty else { return nil }
        return AvedoReminder(
            identifier: identifier,
            title: reminder.title ?? "",
            notes: reminder.notes ?? "",
            completed: reminder.isCompleted,
            priority: reminder.priority,
            due: dueDate(from: reminder.dueDateComponents)
        )
    }

    /// Срок напоминания только датой: время суток отбрасывается, чтобы статистика
    /// группировала по дням. Без года, месяца или дня срок считается неизвестным.
    nonisolated static func dueDate(from components: DateComponents?) -> Date? {
        guard let components,
              let year = components.year,
              let month = components.month,
              let day = components.day else {
            return nil
        }
        var date = DateComponents()
        date.year = year
        date.month = month
        date.day = day
        let calendar = Calendar.current
        guard let value = calendar.date(from: date) else { return nil }
        return calendar.startOfDay(for: value)
    }

    private nonisolated static func create(
        _ reminder: AvedoReminder,
        inList listIdentifier: String,
        store: EKEventStore
    ) -> AvedoReminder? {
        guard let calendar = store.calendars(for: .reminder)
            .first(where: { $0.calendarIdentifier == listIdentifier }) else {
            return nil
        }
        let item = EKReminder(eventStore: store)
        item.calendar = calendar
        apply(reminder, to: item)
        do {
            try store.save(item, commit: true)
        } catch {
            return nil
        }
        return row(item)
    }

    private nonisolated static func update(_ reminder: AvedoReminder, store: EKEventStore) -> Bool {
        guard !reminder.identifier.isEmpty,
              let item = store.calendarItem(withIdentifier: reminder.identifier) as? EKReminder else {
            return false
        }
        apply(reminder, to: item)
        do {
            try store.save(item, commit: true)
            return true
        } catch {
            return false
        }
    }

    private nonisolated static func remove(
        identifier: String,
        inList listIdentifier: String,
        store: EKEventStore
    ) -> Bool {
        guard !identifier.isEmpty,
              let item = store.calendarItem(withIdentifier: identifier) as? EKReminder else {
            return false
        }
        // Удаляем только напоминания нашего списка «Avedo».
        if !listIdentifier.isEmpty,
           item.calendar?.calendarIdentifier != listIdentifier {
            return false
        }
        do {
            try store.remove(item, commit: true)
            return true
        } catch {
            return false
        }
    }

    /// Переносит в EventKit только те поля, которыми владеет синхронизация.
    /// `due` читается из EventKit, но обратно MUST NOT записываться: это зеркало срока,
    /// а не источник истины, и простое изменение `due` не должно трогать «Напоминания».
    private nonisolated static func apply(_ reminder: AvedoReminder, to item: EKReminder) {
        item.title = reminder.title
        item.notes = reminder.notes.isEmpty ? nil : reminder.notes
        item.priority = reminder.priority
        if item.isCompleted != reminder.completed {
            item.isCompleted = reminder.completed
            if reminder.completed {
                item.completionDate = Date()
            } else {
                item.completionDate = nil
            }
        }
    }
}
