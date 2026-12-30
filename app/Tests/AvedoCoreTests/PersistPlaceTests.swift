import Testing
@testable import AvedoCore

private func fixture() -> AvedoSnapshot {
    var snapshot = AvedoSnapshot.empty
    snapshot.cards = [
        WorkCard(id: "T-1", title: "Первая", column: .new, quadrant: 1),
    ]
    snapshot.decisions = [
        Decision(id: "D-1", group: .manage, kind: "Ответить", title: "Вопрос", options: ["Да"]),
    ]
    snapshot.tree = [
        TreeNode(id: "root", kind: .project, name: "Проект", children: [
            TreeNode(id: "leaf-1", kind: .task, name: "Лист 1"),
            TreeNode(id: "leaf-2", kind: .task, name: "Лист 2"),
        ]),
    ]
    snapshot.settings.place = Place(section: .today, taskLayout: .board, cardID: "T-1")
    return snapshot
}

@MainActor
struct PersistPlaceTests {
    @Test func navigationSavesOnlySettings() {
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
        let fullBefore = store.fullSaves
        let settingsBefore = store.settingsSaves
        let cardsBefore = store.snapshot.cards

        model.show(section: .tasks)
        model.show(layout: .tree)
        model.open("leaf-1")
        model.toggleExpanded("root")
        model.showClosed = true
        model.showManage = false
        model.embeddingProvider = .ollama
        model.embeddingName = "nomic"

        #expect(store.fullSaves == fullBefore)
        #expect(store.settingsSaves > settingsBefore)
        #expect(store.snapshot.settings.place == model.place)
        #expect(store.snapshot.settings.expanded == ["root"])
        #expect(store.snapshot.settings.showClosed == true)
        #expect(store.snapshot.settings.showManage == false)
        #expect(store.snapshot.settings.embedding == EmbeddingChoice(provider: .ollama, name: "nomic"))
        #expect(store.snapshot.cards == cardsBefore)
        #expect(store.snapshot.tree == fixture().tree)
    }

    @Test func navigationSurvivesReopen() {
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
        model.show(section: .tasks)
        model.show(layout: .tree)
        model.open("leaf-1")
        model.toggleExpanded("root")
        model.showClosed = true

        let again = AvedoModel.opening(store: store)
        #expect(again.place == model.place)
        #expect(again.place.section == .tasks)
        #expect(again.place.taskLayout == .tree)
        #expect(again.place.cardID == "root")
        #expect(again.expanded == ["root"])
        #expect(again.showClosed)
    }

    @Test func contentChangeDoesFullSaveAndKeepsPlace() {
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
        model.show(section: .tasks)
        model.open("T-1")
        let fullBefore = store.fullSaves
        model.move("T-1", to: .work)
        #expect(store.fullSaves == fullBefore + 1)
        #expect(store.snapshot.cards.first?.column == .work)
        #expect(store.snapshot.settings.place.cardID == "T-1")
    }

    @Test func toggleExpandedDoesNotCreateUndoAndSavesSettings() {
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
        model.show(layout: .tree)
        let fullBefore = store.fullSaves
        model.toggleExpanded("root")
        #expect(store.fullSaves == fullBefore)
        #expect(store.snapshot.settings.expanded.contains("root"))
        #expect(!model.canUndo)
    }

    @Test func spotlightToggleIsOffByDefaultAndPersists() {
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
        #expect(!model.spotlightEnabled)

        model.spotlightEnabled = true
        #expect(store.snapshot.settings.spotlightEnabled)
        let again = AvedoModel.opening(store: store)
        #expect(again.spotlightEnabled)

        again.spotlightEnabled = false
        #expect(!store.snapshot.settings.spotlightEnabled)
        let back = AvedoModel.opening(store: store)
        #expect(!back.spotlightEnabled)
    }
}
