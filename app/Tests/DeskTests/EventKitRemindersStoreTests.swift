import DeskCore
import Foundation
import Testing
@testable import Desk

struct EventKitRemindersStoreTests {
    @Test func dueDateKeepsOnlyTheCalendarDay() {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 24
        components.hour = 18
        components.minute = 30

        let due = EventKitRemindersStore.dueDate(from: components)
        let expected = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24))
        #expect(due == expected.map { Calendar.current.startOfDay(for: $0) })
    }

    @Test func dueDateNeedsYearMonthAndDay() {
        #expect(EventKitRemindersStore.dueDate(from: nil) == nil)

        var monthOnly = DateComponents()
        monthOnly.year = 2026
        monthOnly.month = 12
        #expect(EventKitRemindersStore.dueDate(from: monthOnly) == nil)

        var dayOnly = DateComponents()
        dayOnly.day = 24
        #expect(EventKitRemindersStore.dueDate(from: dayOnly) == nil)
    }

    @Test func reminderDueDefaultsToNilAndCompares() {
        #expect(DeskReminder(identifier: "r", title: "Без срока").due == nil)
        let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(DeskReminder(identifier: "r", title: "Срок", due: day).due == day)
    }
}
