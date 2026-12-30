import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct TriageTests {
    @Test func newReminderBecomesTriagedWhileExistingCardsDoNot() throws {
        let existing = WorkCard(id: "C-1", title: "Своя задача", column: .work, quadrant: 2)
        let (model, _) = makeModel(cards: [existing])
        let fake = FakeReminders()
        fake.reminders = [AvedoReminder(identifier: "rem-new", title: "Из напоминаний", notes: "Текст")]
        model.use(fake)

        #expect(model.triageCount == 0)
        model.syncReminders()

        #expect(model.card("C-1")?.needsTriage == false)
        let created = try #require(model.cards.first { $0.title == "Из напоминаний" })
        #expect(created.needsTriage)
        #expect(created.column == .new)
        #expect(model.triageCards().map(\.id) == [created.id])
        #expect(model.triageCount == 1)

        // Повторный проход без изменений не плодит карточки и не снимает пометку.
        model.syncReminders()
        #expect(model.triageCount == 1)
        #expect(model.cards.filter(\.needsTriage).count == 1)
    }

    @Test func cardCreatedInAvedoIsNotTriaged() throws {
        let (model, _) = makeModel(cards: [])
        let id = try #require(model.createTask(named: "Своя задача"))
        #expect(model.card(id)?.needsTriage == false)
        #expect(model.triageCount == 0)
    }

    @Test func makeSubtaskClearsMarkAndRemovesFromList() throws {
        let parent = WorkCard(id: "P-1", title: "Родитель", column: .work, quadrant: 2)
        let triaged = WorkCard(id: "T-1", title: "Из напоминаний", column: .new, quadrant: 4, needsTriage: true)
        let (model, store) = makeModel(cards: [parent, triaged])
        #expect(model.triageCount == 1)

        #expect(model.triageMakeSubtask("T-1", of: "P-1"))
        #expect(model.card("T-1")?.parentID == "P-1")
        #expect(model.card("T-1")?.needsTriage == false)
        #expect(model.triageCards().isEmpty)
        #expect(model.triageCount == 0)
        #expect(store.fullSaves > 0)
        #expect(model.card("P-1")?.needsTriage == false)

        #expect(model.triageMakeSubtask("missing", of: "P-1") == false)
    }

    @Test func closedTaskIsNotInTriageQueue() throws {
        let closed = WorkCard(id: "T-1", title: "Закрытая из напоминаний", column: .done, quadrant: 4, needsTriage: true)
        let open = WorkCard(id: "T-2", title: "Открытая из напоминаний", column: .new, quadrant: 4, needsTriage: true)
        let (model, _) = makeModel(cards: [closed, open])
        #expect(model.triageCards().map(\.id) == ["T-2"])
        #expect(model.triageCount == 1)
    }

    @Test func leaveUnlinkedClearsMarkWithoutParent() throws {
        let triaged = WorkCard(id: "T-1", title: "Из напоминаний", column: .new, quadrant: 4, needsTriage: true)
        let (model, _) = makeModel(cards: [triaged])
        #expect(model.triageMoveToRoot("T-1"))
        #expect(model.card("T-1")?.parentID == nil)
        #expect(model.card("T-1")?.needsTriage == false)
        #expect(model.triageCount == 0)
    }

    @Test func moveToRootClearsMarkAndRemovesFromList() throws {
        let parent = WorkCard(id: "P-1", title: "Родитель", column: .work, quadrant: 2)
        let triaged = WorkCard(
            id: "T-1",
            title: "Из напоминаний",
            column: .new,
            quadrant: 4,
            parentID: "P-1",
            needsTriage: true
        )
        let (model, _) = makeModel(cards: [parent, triaged])
        #expect(model.triageCount == 1)

        #expect(model.triageMoveToRoot("T-1"))
        #expect(model.card("T-1")?.parentID == nil)
        #expect(model.card("T-1")?.needsTriage == false)
        #expect(model.triageCount == 0)

        // Менять нечего: пометки нет, родителя нет.
        #expect(model.triageMoveToRoot("T-1") == false)
        #expect(model.triageMoveToRoot("missing") == false)
    }

    @Test func cycleIsRefusedAndMarkStays() throws {
        let triaged = WorkCard(id: "T-1", title: "Из напоминаний", column: .new, quadrant: 4, needsTriage: true)
        let child = WorkCard(id: "C-1", title: "Ребёнок", column: .new, quadrant: 4, parentID: "T-1")
        let (model, store) = makeModel(cards: [triaged, child])
        #expect(model.triageCount == 1)

        #expect(model.triageMakeSubtask("T-1", of: "C-1") == false)
        #expect(model.card("T-1")?.parentID == nil)
        #expect(model.card("T-1")?.needsTriage == true)
        #expect(model.triageCount == 1)

        #expect(model.triageMakeSubtask("T-1", of: "T-1") == false)
        #expect(model.card("T-1")?.needsTriage == true)
        #expect(store.fullSaves == 0)
    }

    @Test func undoRestoresMarkAndParentInOneStep() throws {
        let parent = WorkCard(id: "P-1", title: "Родитель", column: .work, quadrant: 2)
        let triaged = WorkCard(id: "T-1", title: "Из напоминаний", column: .new, quadrant: 4, needsTriage: true)
        let (model, _) = makeModel(cards: [parent, triaged])

        #expect(model.triageMakeSubtask("T-1", of: "P-1"))
        #expect(model.card("T-1")?.parentID == "P-1")
        #expect(model.card("T-1")?.needsTriage == false)
        #expect(model.canUndo)

        model.undo()
        #expect(model.card("T-1")?.parentID == nil)
        #expect(model.card("T-1")?.needsTriage == true)
        #expect(model.triageCount == 1)
        #expect(model.canUndo == false)
    }

    @Test func undoRestoresMarkAfterRootAction() throws {
        let parent = WorkCard(id: "P-1", title: "Родитель", column: .work, quadrant: 2)
        let triaged = WorkCard(
            id: "T-1",
            title: "Из напоминаний",
            column: .new,
            quadrant: 4,
            parentID: "P-1",
            needsTriage: true
        )
        let (model, _) = makeModel(cards: [parent, triaged])

        #expect(model.triageMoveToRoot("T-1"))
        #expect(model.triageCount == 0)

        model.undo()
        #expect(model.card("T-1")?.parentID == "P-1")
        #expect(model.card("T-1")?.needsTriage == true)
        #expect(model.triageCount == 1)
        #expect(model.canUndo == false)
    }

    private func makeModel(cards: [WorkCard]) -> (model: AvedoModel, store: TestAvedoStore) {
        let (model, store) = testModel(cards: cards, section: .triage, taskLayout: .tree)
        model.remindersMapFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-triage-reminders-\(UUID().uuidString).json")
        return (model, store)
    }
}
