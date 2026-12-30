import Foundation
import Testing
@testable import AvedoCore

@MainActor
private func writeModel() -> (model: AvedoModel, store: TestAvedoStore) {
    var snapshot = AvedoSnapshot.empty
    snapshot.cards = [
        WorkCard(id: "T-1", title: "Родитель", column: .new, quadrant: 1),
        WorkCard(id: "T-2", title: "Потомок", column: .work, quadrant: 2, parentID: "T-1"),
        WorkCard(id: "T-3", title: "Третья", column: .new, quadrant: 4),
    ]
    snapshot.settings.place = Place(section: .tasks, taskLayout: .board, cardID: "T-1")
    snapshot.settings.expanded = ["T-1"]
    let store = TestAvedoStore(snapshot)
    let model = AvedoModel(snapshot: snapshot, store: store)
    model.query = "фильтр"
    model.channelText = ChannelText(id: "M-1", title: "Письмо", text: "Текст")
    model.taskWindowID = "T-1"
    model.taskWindowToken = 7
    model.selectOnly("T-1", kind: .card)
    return (model, store)
}

@MainActor
private func writeCall(
    _ model: AvedoModel,
    _ tool: String,
    _ arguments: [String: Any]
) -> (ok: Bool, result: [String: Any]?, code: String?, message: String?) {
    let outcome = model.mcpHandle(
        MCPAPIRequest(
            version: 1,
            id: "1",
            method: MCPWireConstants.methodCall,
            tool: tool,
            arguments: arguments
        )
    )
    return (
        outcome.isSuccess,
        outcome.result as? [String: Any],
        outcome.errorCode,
        outcome.errorMessage
    )
}

@MainActor
struct MCPWriteTests {
    @Test func writesAreDisabledByDefaultAndDoNotTouchTheModel() throws {
        let (model, store) = writeModel()
        #expect(!model.mcpAllowTaskWrites)
        #expect(!model.snapshot.settings.mcpAllowTaskWrites)
        let cardsBefore = model.cards
        let savesBefore = store.fullSaves

        let create = writeCall(model, "avedo_create_task", ["title": "Нельзя"])
        #expect(create.code == "write_disabled")
        #expect(create.message?.contains("Разрешить изменение задач") == true)
        let update = writeCall(model, "avedo_update_task", ["id": "T-1", "title": "Нельзя"])
        #expect(update.code == "write_disabled")

        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
        #expect(!model.canUndo)
    }

    @Test func createUsesDefaultsAndReturnsGetTaskFormat() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let savesBefore = store.fullSaves

        let response = writeCall(model, "avedo_create_task", ["title": "  Новая задача  "])
        #expect(response.ok, "\(response.code ?? "") \(response.message ?? "")")
        let result = try #require(response.result)
        let id = try #require(result["id"] as? String)
        #expect(id.hasPrefix("local-"))
        #expect(result["title"] as? String == "Новая задача")
        #expect(result["description"] as? String == "")
        #expect(result["column"] as? String == "new")
        #expect(result["quadrant"] as? Int == 4)
        #expect(result["parent_id"] is NSNull)
        #expect(result["who"] is NSNull)
        #expect(result["closed"] is NSNull)
        #expect(result["needs_triage"] as? Bool == false)
        #expect(result["comments"] as? Int == 0)
        #expect((result["branches"] as? [Any])?.isEmpty == true)
        #expect((result["custom_fields"] as? [Any])?.isEmpty == true)
        #expect(result["links"] is [String: Any])

        let fetched = writeCall(model, "avedo_get_task", ["id": id])
        #expect(fetched.result?["id"] as? String == id)
        #expect(Set(result.keys) == Set((fetched.result ?? [:]).keys))
        #expect(store.fullSaves == savesBefore + 1)
        #expect(store.snapshot.cards.contains { $0.id == id })
    }

    @Test func createAcceptsAllFieldsAndDoneSetsClosed() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true

        let response = writeCall(model, "avedo_create_task", [
            "title": "Полная задача",
            "description": "Описание задачи",
            "column": "done",
            "quadrant": 2,
            "parent_id": "T-1",
            "who": "  Иван Петров  ",
        ])
        #expect(response.ok, "\(response.code ?? "") \(response.message ?? "")")
        let result = try #require(response.result)
        let id = try #require(result["id"] as? String)
        #expect(result["title"] as? String == "Полная задача")
        #expect(result["description"] as? String == "Описание задачи")
        #expect(result["column"] as? String == "done")
        #expect(result["quadrant"] as? Int == 2)
        #expect(result["parent_id"] as? String == "T-1")
        #expect(result["who"] as? String == "Иван Петров")
        let closed = try #require(result["closed"] as? String)
        #expect(!closed.isEmpty)

        let reopened = AvedoModel.opening(store: store)
        let saved = try #require(reopened.card(id))
        #expect(saved.column == .done)
        #expect(saved.closed == closed)
        #expect(saved.parentID == "T-1")
    }

    @Test func updateChangesAllFieldsInOneSaveAndOneUndoStep() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let savesBefore = store.fullSaves

        let response = writeCall(model, "avedo_update_task", [
            "id": "T-2",
            "title": "  Обновлённая  ",
            "description": "Новое описание",
            "column": "done",
            "quadrant": 3,
            "parent_id": NSNull(),
        ])
        #expect(response.ok, "\(response.code ?? "") \(response.message ?? "")")
        let result = try #require(response.result)
        #expect(result["id"] as? String == "T-2")
        #expect(result["title"] as? String == "Обновлённая")
        #expect(result["description"] as? String == "Новое описание")
        #expect(result["column"] as? String == "done")
        #expect(result["quadrant"] as? Int == 3)
        #expect(result["parent_id"] is NSNull)
        #expect(result["closed"] as? String != nil)
        #expect(store.fullSaves == savesBefore + 1)
        #expect(model.undoStack.count == 1)

        model.undo()
        let restored = try #require(model.card("T-2"))
        #expect(restored.title == "Потомок")
        #expect(restored.description == "")
        #expect(restored.column == .work)
        #expect(restored.quadrant == 2)
        #expect(restored.parentID == "T-1")
        #expect(restored.closed == nil)
        #expect(!model.canUndo)
    }

    @Test func updateColumnDoneClosesAndLeavingDoneReopens() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true

        let closed = writeCall(model, "avedo_update_task", ["id": "T-1", "column": "done"])
        #expect(closed.ok)
        let closedDay = try #require(closed.result?["closed"] as? String)
        #expect(!closedDay.isEmpty)

        let reopened = writeCall(model, "avedo_update_task", ["id": "T-1", "column": "wait"])
        #expect(reopened.ok)
        #expect(reopened.result?["column"] as? String == "wait")
        #expect(reopened.result?["closed"] is NSNull)
    }

    @Test func updateParentEmptyStringRemovesParentAndValidParentSetsIt() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true

        let removed = writeCall(model, "avedo_update_task", ["id": "T-2", "parent_id": ""])
        #expect(removed.ok)
        #expect(removed.result?["parent_id"] is NSNull)

        let assigned = writeCall(model, "avedo_update_task", ["id": "T-2", "parent_id": "T-3"])
        #expect(assigned.ok)
        #expect(assigned.result?["parent_id"] as? String == "T-3")

        let omitted = writeCall(model, "avedo_update_task", ["id": "T-2", "title": "Без смены родителя"])
        #expect(omitted.ok)
        #expect(omitted.result?["parent_id"] as? String == "T-3")
    }

    @Test func updateRejectsCyclesAndMissingReferences() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let cardsBefore = model.cards
        let savesBefore = store.fullSaves

        let selfParent = writeCall(model, "avedo_update_task", ["id": "T-1", "parent_id": "T-1"])
        #expect(selfParent.code == "invalid_arguments")
        let descendant = writeCall(model, "avedo_update_task", ["id": "T-1", "parent_id": "T-2"])
        #expect(descendant.code == "invalid_arguments")
        let missingParent = writeCall(model, "avedo_update_task", ["id": "T-1", "parent_id": "T-404"])
        #expect(missingParent.code == "not_found")
        let missingTask = writeCall(model, "avedo_update_task", ["id": "T-404", "title": "Нет"])
        #expect(missingTask.code == "not_found")
        let createMissingParent = writeCall(model, "avedo_create_task", [
            "title": "Задача",
            "parent_id": "T-404",
        ])
        #expect(createMissingParent.code == "not_found")

        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
    }

    @Test func updateRejectsInvalidArgumentsWithoutChangingTheCard() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let cardsBefore = model.cards
        let savesBefore = store.fullSaves

        let cases: [([String: Any], String)] = [
            ([:], "invalid_arguments"),
            (["id": "T-1", "title": "   "], "invalid_arguments"),
            (["id": "T-1", "title": String(repeating: "а", count: 201)], "invalid_arguments"),
            (["id": "T-1", "description": String(repeating: "а", count: 10001)], "invalid_arguments"),
            (["id": "T-1", "column": "bogus"], "invalid_arguments"),
            (["id": "T-1", "quadrant": 5], "invalid_arguments"),
            (["id": "T-1", "quadrant": 0], "invalid_arguments"),
            (["id": "T-1", "title": NSNull()], "invalid_arguments"),
            (["id": "T-1", "column": NSNull()], "invalid_arguments"),
            (["id": "T-1", "quadrant": NSNull()], "invalid_arguments"),
            (["id": "T-1", "parent_id": 3], "invalid_arguments"),
            (["id": "T-1", "delete": true], "invalid_arguments"),
            (["id": "T-1", "unknown": "x"], "invalid_arguments"),
        ]
        for (arguments, code) in cases {
            let response = writeCall(model, "avedo_update_task", arguments)
            #expect(response.code == code, "\(arguments) -> \(response.code ?? "ok")")
        }

        let createCases: [[String: Any]] = [
            [:],
            ["title": "   "],
            ["title": String(repeating: "а", count: 201)],
            ["title": "Задача", "description": String(repeating: "а", count: 10001)],
            ["title": "Задача", "column": "bogus"],
            ["title": "Задача", "quadrant": 9],
            ["title": "Задача", "extra": 1],
            ["title": "Задача", "parent_id": NSNull()],
            ["title": "Задача", "who": NSNull()],
        ]
        for arguments in createCases {
            let response = writeCall(model, "avedo_create_task", arguments)
            #expect(response.code == "invalid_arguments", "\(arguments) -> \(response.code ?? "ok")")
        }

        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
    }

    @Test func writeDoesNotChangeSectionSelectionQueryChannelOrTaskWindow() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true
        let place = model.place
        let expanded = model.expanded
        let selection = model.screenSelection
        let windowID = model.taskWindowID
        let windowToken = model.taskWindowToken

        let created = writeCall(model, "avedo_create_task", ["title": "Новая", "parent_id": "T-2"])
        #expect(created.ok)
        let id = try #require(created.result?["id"] as? String)
        let updated = writeCall(model, "avedo_update_task", [
            "id": id,
            "column": "done",
            "parent_id": "T-1",
        ])
        #expect(updated.ok)

        #expect(model.place == place)
        #expect(model.expanded == expanded)
        #expect(model.screenSelection == selection)
        #expect(model.query == "фильтр")
        #expect(model.channelText?.id == "M-1")
        #expect(model.taskWindowID == windowID)
        #expect(model.taskWindowToken == windowToken)
        #expect(model.taskWindowID != id)
    }

    @Test func createCanBeUndone() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true
        let created = writeCall(model, "avedo_create_task", ["title": "Отменяемая"])
        #expect(created.ok)
        let id = try #require(created.result?["id"] as? String)
        #expect(model.card(id) != nil)
        model.undo()
        #expect(model.card(id) == nil)
        #expect(!model.canUndo)
    }

    @Test func writeIsBlockedWhileStoreRestoreIsInProgress() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let cardsBefore = model.cards
        let savesBefore = store.fullSaves

        model.beginStoreRestore()
        let create = writeCall(model, "avedo_create_task", ["title": "Во время восстановления"])
        #expect(create.code == "unavailable")
        let update = writeCall(model, "avedo_update_task", ["id": "T-1", "title": "Нельзя"])
        #expect(update.code == "unavailable")
        model.finishStoreRestore()

        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
    }

    @Test func settingsTogglePersistsThroughSnapshot() throws {
        let (model, _) = writeModel()
        #expect(!model.mcpAllowTaskWrites)
        model.mcpAllowTaskWrites = true
        #expect(model.snapshot.settings.mcpAllowTaskWrites)
        model.mcpAllowTaskWrites = false
        #expect(!model.snapshot.settings.mcpAllowTaskWrites)
    }

    @Test func setTitleValidatesTrimsAndUndoes() throws {
        let (model, store) = writeModel()
        #expect(model.setTitle("T-1", "  Переименована  "))
        #expect(model.card("T-1")?.title == "Переименована")

        let savesAfterRename = store.fullSaves
        #expect(!model.setTitle("T-1", "   "))
        #expect(!model.setTitle("T-1", String(repeating: "а", count: 201)))
        #expect(!model.setTitle("T-404", "Нет задачи"))
        #expect(model.card("T-1")?.title == "Переименована")
        #expect(store.fullSaves == savesAfterRename)

        #expect(model.setTitle("T-1", "Переименована"))
        #expect(store.fullSaves == savesAfterRename)

        model.undo()
        #expect(model.card("T-1")?.title == "Родитель")
    }

    @Test func moveChangesColumnQuadrantAndParentInOneSaveAndOneUndoStep() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let savesBefore = store.fullSaves

        let response = writeCall(model, "avedo_move_task", [
            "id": "T-2",
            "column": "done",
            "quadrant": 3,
            "parent_id": NSNull(),
        ])
        #expect(response.ok, "\(response.code ?? "") \(response.message ?? "")")
        let result = try #require(response.result)
        #expect(result["id"] as? String == "T-2")
        #expect(result["title"] as? String == "Потомок")
        #expect(result["description"] as? String == "")
        #expect(result["column"] as? String == "done")
        #expect(result["quadrant"] as? Int == 3)
        #expect(result["parent_id"] is NSNull)
        #expect(result["closed"] as? String != nil)
        #expect(store.fullSaves == savesBefore + 1)
        #expect(model.undoStack.count == 1)

        model.undo()
        let restored = try #require(model.card("T-2"))
        #expect(restored.title == "Потомок")
        #expect(restored.column == .work)
        #expect(restored.quadrant == 2)
        #expect(restored.parentID == "T-1")
        #expect(restored.closed == nil)
        #expect(!model.canUndo)
    }

    @Test func moveColumnDoneClosesAndLeavingDoneReopens() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true

        let closed = writeCall(model, "avedo_move_task", ["id": "T-1", "column": "done"])
        #expect(closed.ok)
        let closedDay = try #require(closed.result?["closed"] as? String)
        #expect(!closedDay.isEmpty)
        #expect(closed.result?["column"] as? String == "done")

        let reopened = writeCall(model, "avedo_move_task", ["id": "T-1", "column": "wait"])
        #expect(reopened.ok)
        #expect(reopened.result?["column"] as? String == "wait")
        #expect(reopened.result?["closed"] is NSNull)
        #expect(reopened.result?["title"] as? String == "Родитель")
    }

    @Test func moveParentAcceptsNullEmptyAndValidParent() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true

        let cleared = writeCall(model, "avedo_move_task", ["id": "T-2", "parent_id": NSNull()])
        #expect(cleared.ok)
        #expect(cleared.result?["parent_id"] is NSNull)

        let assigned = writeCall(model, "avedo_move_task", ["id": "T-2", "parent_id": "T-3"])
        #expect(assigned.ok)
        #expect(assigned.result?["parent_id"] as? String == "T-3")

        let empty = writeCall(model, "avedo_move_task", ["id": "T-2", "parent_id": ""])
        #expect(empty.ok)
        #expect(empty.result?["parent_id"] is NSNull)
    }

    @Test func moveRejectsMissingFieldsCyclesAndInvalidArguments() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let cardsBefore = model.cards
        let savesBefore = store.fullSaves

        let cases: [([String: Any], String)] = [
            (["id": "T-2"], "invalid_arguments"),
            ([:], "invalid_arguments"),
            (["id": NSNull(), "column": "done"], "invalid_arguments"),
            (["id": "T-2", "column": "bogus"], "invalid_arguments"),
            (["id": "T-2", "column": NSNull()], "invalid_arguments"),
            (["id": "T-2", "quadrant": 5], "invalid_arguments"),
            (["id": "T-2", "quadrant": 0], "invalid_arguments"),
            (["id": "T-2", "quadrant": NSNull()], "invalid_arguments"),
            (["id": "T-2", "parent_id": 3], "invalid_arguments"),
            (["id": "T-2", "extra": true], "invalid_arguments"),
            (["id": "T-1", "parent_id": "T-1"], "invalid_arguments"),
            (["id": "T-1", "parent_id": "T-2"], "invalid_arguments"),
            (["id": "T-1", "parent_id": "T-404"], "not_found"),
            (["id": "T-404", "column": "done"], "not_found"),
        ]
        for (arguments, code) in cases {
            let response = writeCall(model, "avedo_move_task", arguments)
            #expect(response.code == code, "\(arguments) -> \(response.code ?? "ok")")
        }

        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
        #expect(!model.canUndo)
    }

    @Test func moveDoesNotChangeSectionSelectionQueryChannelTaskWindowOrExpanded() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true
        let place = model.place
        let expanded = model.expanded
        let selection = model.screenSelection
        let windowID = model.taskWindowID
        let windowToken = model.taskWindowToken

        let moved = writeCall(model, "avedo_move_task", [
            "id": "T-1",
            "column": "wait",
            "quadrant": 4,
            "parent_id": "T-3",
        ])
        #expect(moved.ok, "\(moved.code ?? "") \(moved.message ?? "")")
        #expect(moved.result?["column"] as? String == "wait")
        #expect(moved.result?["quadrant"] as? Int == 4)
        #expect(moved.result?["parent_id"] as? String == "T-3")
        #expect(moved.result?["title"] as? String == "Родитель")

        #expect(model.place == place)
        #expect(model.expanded == expanded)
        #expect(model.screenSelection == selection)
        #expect(model.query == "фильтр")
        #expect(model.channelText?.id == "M-1")
        #expect(model.taskWindowID == windowID)
        #expect(model.taskWindowToken == windowToken)
    }

    @Test func deletePromotesChildrenReturnsPayloadPersistsAndUndoes() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let savesBefore = store.fullSaves

        let response = writeCall(model, "avedo_delete_task", ["id": "T-1"])
        #expect(response.ok, "\(response.code ?? "") \(response.message ?? "")")
        let result = try #require(response.result)
        #expect(result["id"] as? String == "T-1")
        #expect(result["title"] as? String == "Родитель")
        #expect(result["description"] as? String == "")
        #expect(result["column"] as? String == "new")
        #expect(result["quadrant"] as? Int == 1)
        #expect(result["parent_id"] is NSNull)
        #expect(result["links"] is [String: Any])

        #expect(model.card("T-1") == nil)
        #expect(model.card("T-2")?.parentID == nil)
        #expect(model.card("T-3") != nil)
        #expect(store.fullSaves == savesBefore + 1)
        #expect(store.snapshot.cards.contains { $0.id == "T-1" } == false)
        #expect(store.snapshot.cards.first { $0.id == "T-2" }?.parentID == nil)
        #expect(model.undoStack.count == 1)

        model.undo()
        #expect(model.card("T-1") != nil)
        #expect(model.card("T-1")?.title == "Родитель")
        #expect(model.card("T-2")?.parentID == "T-1")
        #expect(!model.canUndo)
    }

    @Test func deletePersistsAndReloadsStore() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true

        let response = writeCall(model, "avedo_delete_task", ["id": "T-1"])
        #expect(response.ok)

        let reopened = AvedoModel.opening(store: store)
        #expect(reopened.card("T-1") == nil)
        #expect(reopened.card("T-2")?.parentID == nil)
        #expect(reopened.card("T-3") != nil)
    }

    @Test func deleteDoesNotChangeSectionSelectionQueryChannelTaskWindowOrExpanded() throws {
        let (model, _) = writeModel()
        model.mcpAllowTaskWrites = true
        let place = model.place
        let expanded = model.expanded
        let selection = model.screenSelection
        let windowID = model.taskWindowID
        let windowToken = model.taskWindowToken

        let response = writeCall(model, "avedo_delete_task", ["id": "T-1"])
        #expect(response.ok, "\(response.code ?? "") \(response.message ?? "")")
        #expect(model.card("T-1") == nil)
        #expect(model.place == place)
        #expect(model.place.cardID == "T-1")
        #expect(model.expanded == expanded)
        #expect(model.screenSelection == selection)
        #expect(model.query == "фильтр")
        #expect(model.channelText?.id == "M-1")
        #expect(model.taskWindowID == windowID)
        #expect(model.taskWindowToken == windowToken)
    }

    @Test func deleteRejectsInvalidArgumentsAndMissingTask() throws {
        let (model, store) = writeModel()
        model.mcpAllowTaskWrites = true
        let cardsBefore = model.cards
        let savesBefore = store.fullSaves

        let cases: [([String: Any], String)] = [
            ([:], "invalid_arguments"),
            (["id": NSNull()], "invalid_arguments"),
            (["id": 3], "invalid_arguments"),
            (["id": "   "], "invalid_arguments"),
            (["id": "T-1", "extra": true], "invalid_arguments"),
            (["id": "T-404"], "not_found"),
        ]
        for (arguments, code) in cases {
            let response = writeCall(model, "avedo_delete_task", arguments)
            #expect(response.code == code, "\(arguments) -> \(response.code ?? "ok")")
        }

        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
        #expect(!model.canUndo)
    }

    @Test func moveAndDeleteRespectWriteToggleAndStoreRestore() throws {
        let (model, store) = writeModel()
        let cardsBefore = model.cards
        let savesBefore = store.fullSaves

        let moveDisabled = writeCall(model, "avedo_move_task", ["id": "T-2", "column": "done"])
        #expect(moveDisabled.code == "write_disabled")
        #expect(moveDisabled.message?.contains("Разрешить изменение задач") == true)
        let deleteDisabled = writeCall(model, "avedo_delete_task", ["id": "T-1"])
        #expect(deleteDisabled.code == "write_disabled")
        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
        #expect(!model.canUndo)

        model.mcpAllowTaskWrites = true
        model.beginStoreRestore()
        let moveRestore = writeCall(model, "avedo_move_task", ["id": "T-2", "column": "done"])
        #expect(moveRestore.code == "unavailable")
        let deleteRestore = writeCall(model, "avedo_delete_task", ["id": "T-1"])
        #expect(deleteRestore.code == "unavailable")
        model.finishStoreRestore()

        #expect(model.cards == cardsBefore)
        #expect(store.fullSaves == savesBefore)
        #expect(!model.canUndo)
    }
}
