import Foundation
import Testing
@testable import AvedoCore

private struct SpotlightTestError: Error {}

@MainActor
private final class FakeSpotlightIndex: SpotlightIndexing {
    var available = true
    var error: Error?
    private(set) var indexed: [[SpotlightItem]] = []
    private(set) var deletedIDs: [[String]] = []
    private(set) var domainDeletes = 0

    var isAvailable: Bool { available }

    func index(_ items: [SpotlightItem]) async -> Error? {
        indexed.append(items)
        return error
    }

    func delete(identifiers: [String]) async -> Error? {
        deletedIDs.append(identifiers)
        return error
    }

    func deleteDomain() async -> Error? {
        domainDeletes += 1
        return error
    }
}

@MainActor
struct SpotlightIndexerTests {
    private func makeModel(spotlight: Bool = false) -> AvedoModel {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Договор", column: .new, quadrant: 1, description: "Подписать"),
        ]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        model.spotlightEnabled = spotlight
        model.notesIndexFileURL = testTempURL(prefix: "spotlight-index-notes", filename: "notes-index.json")
        model.notesFoldersFileURL = testTempURL(prefix: "spotlight-index-folders", filename: "notes-folders.json")
        model.mailIndexFileURL = testTempURL(prefix: "spotlight-index-mail", filename: "mail-index.json")
        model.notesIndexEntries = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "", account: "", folderName: "Работа",
                title: "План", created: 1, modified: 2, body: "Текст"
            ),
        ]
        model.mailIndexEntries = [
            "m1": MailIndexEntry(
                subject: "Письмо", sender: "a@b.c", received: 1,
                mailboxID: "box", messageID: "1", body: "Текст"
            ),
        ]
        return model
    }

    private func makeIndexer(_ fake: FakeSpotlightIndex) -> SpotlightIndexer {
        SpotlightIndexer(index: fake, debounce: .milliseconds(5))
    }

    @Test func disabledIndexerDoesNotTouchSystemIndex() async {
        let fake = FakeSpotlightIndex()
        let model = makeModel()
        let indexer = makeIndexer(fake)
        indexer.attach(model: model, autoSync: false, observe: false)

        await indexer.apply(full: true)

        #expect(fake.domainDeletes == 0)
        #expect(fake.indexed.isEmpty)
        #expect(fake.deletedIDs.isEmpty)
        #expect(model.spotlightIndexStatus == .off)
    }

    @Test func enablingRebuildsDomainAndIndexesAllowedItems() async {
        let fake = FakeSpotlightIndex()
        let model = makeModel(spotlight: true)
        let indexer = makeIndexer(fake)
        indexer.attach(model: model, autoSync: false, observe: false)

        await indexer.apply(full: true)

        #expect(fake.domainDeletes == 1)
        #expect(fake.indexed.count == 1)
        let ids = Set(fake.indexed[0].map(\.id))
        #expect(ids.contains("avedo.task.T-1"))
        #expect(ids.contains("avedo.note.n1"))
        #expect(ids.contains("avedo.mail.m1"))
        #expect(model.spotlightIndexStatus == .ready)
    }

    @Test func incrementalSyncIndexesChangesAndRemovesGoneItems() async {
        let fake = FakeSpotlightIndex()
        let model = makeModel(spotlight: true)
        let indexer = makeIndexer(fake)
        indexer.attach(model: model, autoSync: false, observe: false)
        await indexer.apply(full: true)
        let indexedBefore = fake.indexed.count
        model.notesIndexEntries = [:]

        var cards = model.cards
        cards[0].title = "Новый договор"
        model.cards = cards
        await indexer.apply()

        #expect(fake.domainDeletes == 1)
        #expect(fake.indexed.count == indexedBefore + 1)
        #expect(fake.indexed.last?.map(\.id) == ["avedo.task.T-1"])
        #expect(fake.deletedIDs.last == ["avedo.note.n1"])
        #expect(model.spotlightIndexStatus == .ready)
    }

    @Test func disablingClearsTheDomain() async {
        let fake = FakeSpotlightIndex()
        let model = makeModel(spotlight: true)
        let indexer = makeIndexer(fake)
        indexer.attach(model: model, autoSync: false, observe: false)
        await indexer.apply(full: true)
        let deletesAfterEnable = fake.domainDeletes

        model.spotlightEnabled = false
        await indexer.apply()

        #expect(fake.domainDeletes == deletesAfterEnable + 1)
        #expect(model.spotlightIndexStatus == .off)
    }

    @Test func unavailableIndexKeepsCellsAndReportsState() async {
        let fake = FakeSpotlightIndex()
        fake.available = false
        let model = makeModel(spotlight: true)
        let indexer = makeIndexer(fake)
        indexer.attach(model: model, autoSync: false, observe: false)

        await indexer.apply(full: true)

        #expect(fake.domainDeletes == 0)
        #expect(fake.indexed.isEmpty)
        #expect(model.spotlightIndexStatus == .unavailable)
    }

    @Test func failureIsReportedWithoutCrash() async {
        let fake = FakeSpotlightIndex()
        fake.error = SpotlightTestError()
        let model = makeModel(spotlight: true)
        let indexer = makeIndexer(fake)
        indexer.attach(model: model, autoSync: false, observe: false)

        await indexer.apply(full: true)

        #expect(model.spotlightIndexStatus == .failed)
    }

    @Test func statusTextIsShort() {
        #expect(SpotlightIndexStatus.off.title == nil)
        #expect(SpotlightIndexStatus.indexing.isBusy)
        #expect(SpotlightIndexStatus.ready.title?.isEmpty == false)
        #expect(SpotlightIndexStatus.unavailable.title?.isEmpty == false)
        #expect(SpotlightIndexStatus.failed.title?.isEmpty == false)
    }
}
