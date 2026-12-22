import Testing
@testable import DeskCore

@MainActor
struct EmbeddingModelTests {
    @Test func defaultIsExternalAPIAndTheChoicePersists() {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "C-1", title: "Карточка", column: .back, quadrant: 1),
        ]
        snapshot.settings.place = Place(section: .today, taskLayout: .board, cardID: "C-1")
        snapshot.settings.commands = [
            AgentCommand(id: "probe", title: "probe", executable: "/tmp/probe", arguments: [])
        ]
        let store = TestDeskStore(snapshot)
        let model = DeskModel.opening(store: store)
        let card = model.place.cardID
        let section = model.place.section

        #expect(model.embeddingProvider == .api)
        #expect(model.embeddingName == "")
        #expect(model.embeddingChoice.isDefault)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)

        model.embeddingProvider = .ollama
        model.embeddingName = "nomic-embed-text"
        #expect(store.snapshot.settings.embedding.provider == .ollama)
        #expect(store.snapshot.settings.embedding.name == "nomic-embed-text")
        #expect(store.snapshot.settings.place.cardID == card)
        #expect(store.snapshot.settings.commands.map(\.id) == ["probe"])

        let again = DeskModel.opening(store: store)
        #expect(again.embeddingProvider == .ollama)
        #expect(again.embeddingName == "nomic-embed-text")
        #expect(again.place.cardID == card)
        #expect(again.place.section == section)
        #expect(again.agentSession == nil)
        #expect(again.commands.map(\.id) == ["probe"])

        again.embeddingName = ""
        again.embeddingProvider = .api
        let back = DeskModel.opening(store: store)
        #expect(back.embeddingProvider == .api)
        #expect(back.embeddingName == "")
        #expect(back.place.cardID == card)
        #expect(back.agentSession == nil)
        #expect(back.commands.map(\.id) == ["probe"])
        #expect(back.costLine.value == Money.notCalculated)
        #expect(back.hoursLine.value == Money.notCalculated)
        #expect(back.marginLine.value == Money.notCalculated)
    }
}
