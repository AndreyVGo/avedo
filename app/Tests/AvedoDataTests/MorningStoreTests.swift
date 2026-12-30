import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct MorningStoreTests {
    @Test func closedDateRoundTripsAndLeavesWithTheColumn() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        try store.save(.sample())
        let model = AvedoModel.opening(store: store)
        model.move("T-158", to: .done)
        let day = LocalDay.key(Date(), calendar: .current)
        let task = folder.appendingPathComponent("tasks/T-158.md")
        let closedText = try String(contentsOf: task, encoding: .utf8)
        #expect(closedText.contains("closed: \(day)"))
        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards.first { $0.id == "T-158" }?.closed == day)

        model.move("T-158", to: .new)
        let opened = try String(contentsOf: task, encoding: .utf8)
        #expect(!opened.contains("closed:"))
        let again = try FileAvedoStore(directory: folder).load()
        #expect(again.cards.first { $0.id == "T-158" }?.closed == nil)
    }

    @Test func handWrittenClosedDateWithoutAColumnStayOutOfYesterday() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "C-1", title: "Закрытая задача", column: .new, quadrant: 4),
        ]
        try FileAvedoStore(directory: folder).save(snapshot)
        let task = folder.appendingPathComponent("tasks/C-1.md")
        var text = try String(contentsOf: task, encoding: .utf8)
        text = text.replacingOccurrences(of: "column: new", with: "column: done\nclosed: 2026-12-03")
        try Data(text.utf8).write(to: task)
        let loaded = try FileAvedoStore(directory: folder).load()
        let card = loaded.cards.first { $0.id == "C-1" }
        #expect(card?.column == .done)
        #expect(card?.closed == "2026-12-03")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9))!
        let blocks = MorningFeed.blocks(cards: loaded.cards, now: now, calendar: calendar)
        #expect(blocks.first { $0.id == "closed" }?.titles.contains("Закрытая задача") == true)
    }
}
