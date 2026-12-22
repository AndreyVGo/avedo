import DeskCore
import DeskData
import Foundation
import Testing

@MainActor
struct MailTaskTests {
    @Test func letterBecomesABoardCardWithoutTheLetterText() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeDesk(to: folder)
        let channel = MailChannel()
        let body = "ТЕЛО-ПИСЬМА-НЕ-В-ФАЙЛ"
        channel.pages = ["D-9": ChannelText(id: "D-9", title: "Тема письма", text: body)]
        let model = DeskModel.opening(store: FileDeskStore(directory: folder), channel: channel)
        let hit = ChannelHit(id: "D-9", kind: .mail, date: "2026-12-05", title: "Тема письма", excerpt: body)
        let id = try #require(model.createTask(from: hit))
        let card = try #require(model.card(id))
        #expect(card.title == "Тема письма")
        #expect(card.column == .new)
        #expect(card.mail == [TaskMail(id: "D-9", title: "Тема письма")])
        #expect(model.boardCards(in: .new).contains { $0.id == id })
        #expect(model.taskWindowID == id)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
        try await waitUntil { model.channelText?.text == body }
        let file = try String(contentsOf: folder.appendingPathComponent("tasks/\(id).md"), encoding: .utf8)
        #expect(file.contains("Тема письма"))
        #expect(file.contains("D-9"))
        #expect(!file.contains(body))

        let again = DeskModel.opening(store: FileDeskStore(directory: folder), channel: channel)
        #expect(again.taskWindowToken == 0)
        #expect(again.card(id)?.mail == [TaskMail(id: "D-9", title: "Тема письма")])
        #expect(channel.shown().count == 1)
        again.open(id)
        try await waitUntil { channel.shown().count == 2 }
        try await waitUntil { again.channelText?.id == "D-9" && again.channelText?.text == body }
        let reread = try String(contentsOf: folder.appendingPathComponent("tasks/\(id).md"), encoding: .utf8)
        #expect(!reread.contains(body))
    }

    @Test func emptyTitleAndAChatDoNotCreateACard() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeDesk(to: folder)
        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        let before = model.cards.map(\.id)
        #expect(model.createTask(from: ChannelHit(id: "D-1", kind: .mail, date: "", title: "   ", excerpt: "тело")) == nil)
        #expect(model.createTask(from: ChannelHit(id: "C-1", kind: .teams, date: "", title: "Чат", excerpt: "реплика")) == nil)
        #expect(model.cards.map(\.id) == before)
        #expect(model.taskWindowToken == 0)
    }

    @Test func bindingSurvivesReopenAndRemovalKeepsTheCard() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeDesk(to: folder)
        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        let hit = ChannelHit(id: "D-4", kind: .mail, date: "", title: "Договор", excerpt: "ТЕЛО-ПИСЬМА-НЕ-В-ФАЙЛ")
        #expect(model.bindMail("T-9", hit: hit))
        #expect(model.bindMail("T-9", hit: hit))
        #expect(model.card("T-9")?.title == "Временная")
        #expect(model.card("T-9")?.mail == [TaskMail(id: "D-4", title: "Договор")])
        var again = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(again.card("T-9")?.mail.map(\.line) == ["Договор"])
        let file = try String(contentsOf: folder.appendingPathComponent("tasks/T-9.md"), encoding: .utf8)
        #expect(!file.contains("ТЕЛО-ПИСЬМА-НЕ-В-ФАЙЛ"))
        again.removeMail("T-9", "D-4")
        again = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(again.card("T-9")?.mail.isEmpty == true)
        #expect(again.card("T-9")?.title == "Временная")
    }

    @Test func launchDoesNotRequestTheBoundCorrespondence() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeDesk(to: folder, header: "mail:\n  - \"D-4 Договор\"\n")
        let channel = MailChannel()
        channel.pages = ["D-4": ChannelText(id: "D-4", title: "Договор", text: "тело")]
        let model = DeskModel.opening(
            store: FileDeskStore(directory: folder),
            arguments: ["--card", "T-9"],
            channel: channel
        )
        #expect(model.place.cardID == "T-9")
        #expect(model.taskWindowToken == 0)
        #expect(model.card("T-9")?.mail.map(\.id) == ["D-4"])
        #expect(channel.shown().isEmpty)
        #expect(model.channelText == nil)
    }

    @Test func aScalarMailFieldRejectsTheFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeDesk(to: folder, header: "mail: \"D-4 Договор\"\n")
        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(model.cards.isEmpty)
        #expect(model.storageNote?.contains("переписка должна быть списком") == true)
    }
}

private final class MailChannel: ChannelStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var shows: [String] = []
    var pages: [String: ChannelText] = [:]

    func search(query: String, embedding: EmbeddingChoice) async throws -> [ChannelHit] { [] }

    func read(identifier: String) async throws -> ChannelText {
        try await show(identifier: identifier)
    }

    func show(identifier: String) async throws -> ChannelText {
        guard let page = note(identifier) else { throw ChannelFailure("нет") }
        return page
    }

    private func note(_ identifier: String) -> ChannelText? {
        lock.lock()
        defer { lock.unlock() }
        shows.append(identifier)
        return pages[identifier]
    }

    func shown() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return shows
    }
}
