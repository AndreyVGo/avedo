import Foundation
import Testing
@testable import AvedoCore

@MainActor
final class FakeReminders: RemindersStoring {
    enum Gate {
        case ready
        case denied
        case notDetermined
    }

    var gate: Gate = .ready
    var failLoad = false
    var failCreate = false
    var failUpdate = false
    var failRemove = false
    var failRequest = false
    var holdLoad = false

    var listExists = false
    var listIdentifier = "list-personal"
    var listTitle = RemindersMapping.defaultListTitle
    var calendarIdentifier = "cal-personal"
    var listIsLocal = false
    var reminders: [AvedoReminder] = []
    var foreignReminders: [AvedoReminder] = []

    private(set) var loadCalls = 0
    private(set) var listCreates = 0
    private(set) var createCalls = 0
    private(set) var updateCalls = 0
    private(set) var removeCalls = 0
    private(set) var requestCalls = 0
    private(set) var observeStartCalls = 0
    private(set) var observeStopCalls = 0
    private(set) var created: [AvedoReminder] = []
    private(set) var updated: [AvedoReminder] = []
    private(set) var removed: [String] = []
    private(set) var loadedNames: [String] = []
    private(set) var loadedIdentifiers: [String?] = []
    private var counter = 0
    private var observerHandler: (@MainActor () -> Void)?
    private var pendingLoads: [() -> Void] = []

    var accessState: RemindersAccessState {
        switch gate {
        case .ready: return .granted
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        }
    }

    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void) {
        requestCalls += 1
        if failRequest {
            update(false)
            return
        }
        if gate == .notDetermined {
            gate = .ready
        }
        update(gate == .ready)
    }

    func startObservingStoreChanges(_ handler: @escaping @MainActor () -> Void) {
        observeStartCalls += 1
        observerHandler = handler
    }

    func stopObservingStoreChanges() {
        observeStopCalls += 1
        observerHandler = nil
    }

    func simulateStoreChanged() {
        observerHandler?()
    }

    func releaseLoads() {
        while !pendingLoads.isEmpty {
            let next = pendingLoads.removeFirst()
            next()
        }
    }

    func loadList(
        named name: String,
        identifier: String?,
        update: @escaping @MainActor (RemindersLoadResult) -> Void
    ) {
        loadCalls += 1
        loadedNames.append(name)
        loadedIdentifiers.append(identifier)
        if holdLoad {
            let gate = self.gate
            let listExists = self.listExists
            let listIdentifier = self.listIdentifier
            let listTitle = self.listTitle
            let calendarIdentifier = self.calendarIdentifier
            let reminders = self.reminders
            let listIsLocal = self.listIsLocal
            pendingLoads.append { [weak self] in
                if gate != .ready {
                    update(.denied)
                    return
                }
                if !listExists {
                    self?.listExists = true
                    self?.listCreates += 1
                }
                update(.loaded(RemindersListSnapshot(
                    listIdentifier: listIdentifier,
                    listTitle: listTitle,
                    calendarIdentifier: calendarIdentifier,
                    reminders: reminders,
                    sourceIsLocal: listIsLocal
                )))
            }
            return
        }
        if gate != .ready {
            update(.denied)
            return
        }
        if failLoad {
            update(.failed("сбой чтения"))
            return
        }
        if !listExists {
            listExists = true
            listCreates += 1
            if let identifier, !identifier.isEmpty {
                listIdentifier = identifier
            }
        } else if let identifier, !identifier.isEmpty, identifier == listIdentifier {
            // список найден по сохранённому идентификатору
        }
        update(.loaded(RemindersListSnapshot(
            listIdentifier: listIdentifier,
            listTitle: listTitle,
            calendarIdentifier: calendarIdentifier,
            reminders: reminders,
            sourceIsLocal: listIsLocal
        )))
    }

    func create(
        _ reminder: AvedoReminder,
        inList listIdentifier: String,
        update: @escaping @MainActor (AvedoReminder?) -> Void
    ) {
        createCalls += 1
        guard gate == .ready, !failCreate, listExists, listIdentifier == self.listIdentifier else {
            update(nil)
            return
        }
        counter += 1
        var item = reminder
        item.identifier = "rem-\(counter)"
        reminders.append(item)
        created.append(item)
        update(item)
    }

    func update(_ reminder: AvedoReminder, update: @escaping @MainActor (Bool) -> Void) {
        updateCalls += 1
        guard gate == .ready, !failUpdate,
              let index = reminders.firstIndex(where: { $0.identifier == reminder.identifier }) else {
            update(false)
            return
        }
        reminders[index] = reminder
        updated.append(reminder)
        update(true)
    }

    func remove(
        identifier: String,
        inList listIdentifier: String,
        update: @escaping @MainActor (Bool) -> Void
    ) {
        removeCalls += 1
        guard gate == .ready, !failRemove, listIdentifier == self.listIdentifier,
              let index = reminders.firstIndex(where: { $0.identifier == identifier }) else {
            update(false)
            return
        }
        reminders.remove(at: index)
        removed.append(identifier)
        update(true)
    }
}

@MainActor
struct RemindersTests {
    // MARK: - Помощники


    private func snapshot(_ reminders: [AvedoReminder] = []) -> RemindersListSnapshot {
        RemindersListSnapshot(
            listIdentifier: "list-personal",
            listTitle: RemindersMapping.defaultListTitle,
            calendarIdentifier: "cal-personal",
            reminders: reminders
        )
    }

    private func entry(
        card: String,
        reminder: String,
        calendar: String = "cal-personal",
        title: String,
        description: String = "",
        completed: Bool = false,
        priority: Int = 0,
        column: String = "new",
        at: Double = 1_000
    ) -> RemindersMappingEntry {
        RemindersMappingEntry(
            cardID: card,
            reminderIdentifier: reminder,
            calendarIdentifier: calendar,
            lastSyncedTitle: title,
            lastSyncedDescription: description,
            lastSyncedCompleted: completed,
            lastSyncedPriority: priority,
            lastSyncedColumn: column,
            lastSyncedAt: at
        )
    }

    private func mapping(_ entries: [RemindersMappingEntry]) -> RemindersMapping {
        var result = RemindersMapping(listIdentifier: "list-personal", calendarIdentifier: "cal-personal")
        for item in entries {
            result.upsert(item)
        }
        return result
    }

    private func makeModel(
        cards: [WorkCard],
        section: Section = .tasks
    ) -> (model: AvedoModel, store: TestAvedoStore) {
        let (model, store) = testModel(
            cards: cards,
            section: section,
            cardID: cards.first?.id
        )
        model.remindersMapFileURL = testTempURL(prefix: "desk-reminders-tests", filename: "reminders-map.json")
        return (model, store)
    }

    // MARK: - Источник списка «Avedo»

    @Test func listSourcePrefersICloudWithReminders() {
        let sources = [
            RemindersSourceInfo(identifier: "local", title: "On My Mac", kind: .local, hasReminders: true),
            RemindersSourceInfo(identifier: "work", title: "Работа", kind: .other, hasReminders: true),
            RemindersSourceInfo(identifier: "cloud", title: "iCloud", kind: .iCloud, hasReminders: true),
        ]
        #expect(RemindersListSource.choose(from: sources)?.identifier == "cloud")
    }

    @Test func listSourceFallsBackToLocalWithoutICloudReminders() {
        let sources = [
            RemindersSourceInfo(identifier: "cloud", title: "iCloud", kind: .iCloud, hasReminders: false),
            RemindersSourceInfo(identifier: "local", title: "On My Mac", kind: .local, hasReminders: true),
        ]
        #expect(RemindersListSource.choose(from: sources)?.identifier == "local")
    }

    @Test func listSourceFallsBackToAnySourceWithoutLocal() {
        let sources = [
            RemindersSourceInfo(identifier: "cloud", title: "iCloud", kind: .iCloud, hasReminders: false),
            RemindersSourceInfo(identifier: "work", title: "Работа", kind: .other, hasReminders: true),
        ]
        #expect(RemindersListSource.choose(from: sources)?.identifier == "work")
    }

    @Test func listSourceFallsBackToLocalWhenNothingHasReminders() {
        let sources = [
            RemindersSourceInfo(identifier: "cloud", title: "iCloud", kind: .iCloud, hasReminders: false),
            RemindersSourceInfo(identifier: "local", title: "On My Mac", kind: .local, hasReminders: false),
        ]
        #expect(RemindersListSource.choose(from: sources)?.identifier == "local")
    }

    @Test func listSourceFallsBackToFirstSourceWithoutReminders() {
        let sources = [
            RemindersSourceInfo(identifier: "cloud", title: "iCloud", kind: .iCloud, hasReminders: false),
            RemindersSourceInfo(identifier: "work", title: "Работа", kind: .other, hasReminders: false),
        ]
        #expect(RemindersListSource.choose(from: sources)?.identifier == "cloud")
        #expect(RemindersListSource.choose(from: []) == nil)
    }

    // MARK: - Чистый планировщик и маппинг полей

    @Test func priorityMapsToQuadrantAndBack() {
        #expect(RemindersPriority.priority(forQuadrant: 1) == 1)
        #expect(RemindersPriority.priority(forQuadrant: 2) == 5)
        #expect(RemindersPriority.priority(forQuadrant: 3) == 9)
        #expect(RemindersPriority.priority(forQuadrant: 4) == 0)
        #expect(RemindersPriority.quadrant(forPriority: 1) == 1)
        #expect(RemindersPriority.quadrant(forPriority: 5) == 2)
        #expect(RemindersPriority.quadrant(forPriority: 9) == 3)
        #expect(RemindersPriority.quadrant(forPriority: 0) == 4)
        // «Разумно» для произвольных значений Apple.
        #expect(RemindersPriority.quadrant(forPriority: 3) == 1)
        #expect(RemindersPriority.quadrant(forPriority: 7) == 3)
        #expect(RemindersPriority.normalized(4) == 1)
        #expect(RemindersPriority.normalized(6) == 9)
        #expect(RemindersPriority.normalized(0) == 0)
        #expect(RemindersPriority.normalized(-3) == 0)
    }

    @Test func planCreatesReminderForNewCardIncludingDone() {
        let cards = [
            testCard("C-1", title: "Открытая", column: .work, quadrant: 2, description: "Текст"),
            testCard("C-2", title: "Закрытая", column: .done, quadrant: 1, closed: "2026-12-10"),
        ]
        let plan = RemindersSync.plan(
            cards: cards,
            mapping: RemindersMapping(),
            list: snapshot(),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(plan.conflicts.isEmpty)
        #expect(plan.dropCardIDs.isEmpty)
        #expect(plan.actions.count == 2)
        guard case .createReminder(let id1, let first, let recreate1) = plan.actions[0] else {
            Issue.record("ожидалось создание напоминания")
            return
        }
        #expect(id1 == "C-1")
        #expect(!recreate1)
        #expect(first == AvedoReminder(identifier: "", title: "Открытая", notes: "Текст", completed: false, priority: 5))
        guard case .createReminder(let id2, let second, let recreate2) = plan.actions[1] else {
            Issue.record("ожидалось создание напоминания")
            return
        }
        #expect(id2 == "C-2")
        #expect(!recreate2)
        #expect(second == AvedoReminder(identifier: "", title: "Закрытая", notes: "", completed: true, priority: 1))
        let firstEntry = plan.entries["C-1"]
        #expect(firstEntry?.reminderIdentifier == "")
        #expect(firstEntry?.lastSyncedTitle == "Открытая")
        #expect(firstEntry?.lastSyncedDescription == "Текст")
        #expect(firstEntry?.lastSyncedCompleted == false)
        #expect(firstEntry?.lastSyncedPriority == 5)
        #expect(firstEntry?.lastSyncedColumn == "work")
        #expect(firstEntry?.calendarIdentifier == "cal-personal")
        let secondEntry = plan.entries["C-2"]
        #expect(secondEntry?.lastSyncedCompleted == true)
        #expect(secondEntry?.lastSyncedColumn == "new")
    }

    @Test func planAvedoChangeWritesReminderOnly() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "Старое", description: "D", priority: 1, column: "work")
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Новое", column: .work, quadrant: 1, description: "D")],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "Старое", notes: "D", completed: false, priority: 1)]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(plan.conflicts.isEmpty)
        #expect(plan.actions == [
            .updateReminder(
                cardID: "C-1",
                reminder: AvedoReminder(identifier: "rem-1", title: "Новое", notes: "D", completed: false, priority: 1)
            ),
        ])
        let updated = plan.entries["C-1"]
        #expect(updated?.lastSyncedTitle == "Новое")
        #expect(updated?.lastSyncedAt == 2_000)
    }

    @Test func planReminderChangeAppliesToAvedo() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "Старое", description: "D", priority: 1, column: "work")
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Старое", column: .work, quadrant: 1, description: "D")],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(
                identifier: "rem-1",
                title: "Старое",
                notes: "Новое описание",
                completed: false,
                priority: 9
            )]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(plan.conflicts.isEmpty)
        #expect(plan.actions == [
            .applyToCard(RemindersCardChange(
                cardID: "C-1",
                description: "Новое описание",
                quadrant: 3
            )),
        ])
        let updated = plan.entries["C-1"]
        #expect(updated?.lastSyncedDescription == "Новое описание")
        #expect(updated?.lastSyncedPriority == 9)
        #expect(updated?.lastSyncedAt == 2_000)
    }

    @Test func planReminderCompletionAndReopenUseLastColumn() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "Задача", priority: 5, column: "work")
        let completePlan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2)],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "Задача", completed: true, priority: 5)]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(completePlan.actions == [
            .applyToCard(RemindersCardChange(cardID: "C-1", completed: true)),
        ])
        #expect(completePlan.entries["C-1"]?.lastSyncedCompleted == true)
        #expect(completePlan.entries["C-1"]?.lastSyncedColumn == "work")

        let doneBase = entry(
            card: "C-1",
            reminder: "rem-1",
            title: "Задача",
            completed: true,
            priority: 5,
            column: "work"
        )
        let reopenPlan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Задача", column: .done, quadrant: 2, closed: "2026-12-20")],
            mapping: mapping([doneBase]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "Задача", completed: false, priority: 5)]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(reopenPlan.actions == [
            .applyToCard(RemindersCardChange(cardID: "C-1", completed: false, reopenColumn: .work)),
        ])
        #expect(reopenPlan.entries["C-1"]?.lastSyncedCompleted == false)
        #expect(reopenPlan.entries["C-1"]?.lastSyncedColumn == "work")
    }

    @Test func planConflictKeepsAvedoAndRecordsIt() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "База", column: "new")
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Из стола", column: .new, quadrant: 4)],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "Из напоминания", priority: 0)]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(plan.conflicts.count == 1)
        #expect(plan.conflicts.first?.field == "title")
        #expect(plan.conflicts.first?.cardID == "C-1")
        guard case .updateReminder(let cardID, let reminder) = plan.actions.first else {
            Issue.record("побеждает стол: ожидалась запись в напоминание")
            return
        }
        #expect(cardID == "C-1")
        #expect(reminder.title == "Из стола")
        #expect(plan.actions.count == 1)
        #expect(plan.entries["C-1"]?.lastSyncedTitle == "Из стола")
    }

    @Test func planSameChangeOnBothSidesDoesNotWrite() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "A", column: "new")
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "B", column: .new, quadrant: 4)],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "B", priority: 0)]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(plan.actions.isEmpty)
        #expect(plan.conflicts.isEmpty)
        #expect(plan.entries["C-1"]?.lastSyncedTitle == "B")
        #expect(plan.entries["C-1"]?.lastSyncedAt == 2_000)
    }

    @Test func planIgnoresDueBecauseSyncDoesNotOwnIt() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "Задача", priority: 5, column: "work", at: 500)
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2)],
            mapping: mapping([base]),
            list: snapshot([
                AvedoReminder(
                    identifier: "rem-1",
                    title: "Задача",
                    priority: 5,
                    due: Date(timeIntervalSince1970: 1_800_000_000)
                ),
            ]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        // Срок есть в снимке, но синхронизация его не пишет и не считает конфликтом.
        #expect(plan.actions.isEmpty)
        #expect(plan.conflicts.isEmpty)
        #expect(plan.entries["C-1"] == base)
    }

    @Test func planUnchangedMappingProducesNoActionsAndKeepsTimestamp() {
        let base = entry(
            card: "C-1",
            reminder: "rem-1",
            title: "Задача",
            description: "D",
            priority: 5,
            column: "work",
            at: 500
        )
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2, description: "D")],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "Задача", notes: "D", priority: 5)]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(plan.actions.isEmpty)
        #expect(plan.conflicts.isEmpty)
        #expect(plan.entries["C-1"] == base)
    }

    @Test func planMissingReminderRecreatesFromAvedo() {
        let base = entry(card: "C-1", reminder: "rem-gone", title: "Старое", description: "D", priority: 5, column: "work")
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2, description: "D")],
            mapping: mapping([base]),
            list: snapshot(),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000)
        )
        #expect(plan.actions == [
            .createReminder(
                cardID: "C-1",
                reminder: AvedoReminder(identifier: "", title: "Задача", notes: "D", completed: false, priority: 5),
                isRecreate: true
            ),
        ])
        #expect(plan.entries["C-1"]?.reminderIdentifier == "")
        #expect(plan.entries["C-1"]?.lastSyncedColumn == "work")
        #expect(plan.dropCardIDs.isEmpty)
    }

    @Test func planDeletedCardRemovesReminderAndDropsMapping() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "Задача", column: "new")
        let withReminder = RemindersSync.plan(
            cards: [],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "Задача")]),
            today: "2026-12-22"
        )
        #expect(withReminder.actions == [.removeReminder(cardID: "C-1", identifier: "rem-1")])
        #expect(withReminder.dropCardIDs == ["C-1"])
        #expect(withReminder.entries.isEmpty)

        let withoutReminder = RemindersSync.plan(
            cards: [],
            mapping: mapping([base]),
            list: snapshot(),
            today: "2026-12-22"
        )
        #expect(withoutReminder.actions.isEmpty)
        #expect(withoutReminder.dropCardIDs == ["C-1"])
    }

    @Test func planUnmappedReminderCreatesCard() {
        var counter = 0
        let plan = RemindersSync.plan(
            cards: [],
            mapping: RemindersMapping(),
            list: snapshot([
                AvedoReminder(identifier: "rem-1", title: "Из напоминания", notes: "N", completed: false, priority: 9),
                AvedoReminder(identifier: "rem-2", title: "Готово", completed: true, priority: 1),
            ]),
            today: "2026-12-22",
            now: Date(timeIntervalSince1970: 2_000),
            newCardID: { _ in
                counter += 1
                return "local-\(counter)"
            }
        )
        #expect(plan.actions.count == 2)
        guard case .createCard(let first) = plan.actions[0],
              case .createCard(let second) = plan.actions[1] else {
            Issue.record("ожидалось создание карточек из напоминаний")
            return
        }
        #expect(first.card == WorkCard(
            id: "local-1",
            title: "Из напоминания",
            column: .new,
            quadrant: 3,
            needsTriage: true,
            description: "N"
        ))
        // Завершённое новое напоминание тоже ждёт разбора.
        #expect(second.card.needsTriage)
        #expect(first.entry.reminderIdentifier == "rem-1")
        #expect(first.entry.lastSyncedPriority == 9)
        #expect(first.entry.lastSyncedColumn == "new")
        #expect(second.card.id == "local-2")
        #expect(second.card.column == .done)
        #expect(second.card.quadrant == 1)
        #expect(second.card.closed == "2026-12-22")
        #expect(second.entry.reminderIdentifier == "rem-2")
        #expect(plan.entries["local-1"] == first.entry)
        #expect(plan.entries["local-2"] == second.entry)
    }

    @Test func planNormalizesUnknownReminderPriority() {
        let base = entry(card: "C-1", reminder: "rem-1", title: "Задача", priority: 1, column: "work")
        let plan = RemindersSync.plan(
            cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 1)],
            mapping: mapping([base]),
            list: snapshot([AvedoReminder(identifier: "rem-1", title: "Задача", priority: 3)]),
            today: "2026-12-22"
        )
        #expect(plan.actions.isEmpty)
        #expect(plan.conflicts.isEmpty)
    }

    // MARK: - Маппинг: файл, версия, битый JSON, атомарность

    @Test func mappingRoundTripAndAtomicWrite() throws {
        let url = testTempURL(prefix: "desk-reminders-tests", filename: "reminders-map.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let item = entry(
            card: "C-1",
            reminder: "rem-1",
            title: "Задача",
            description: "Описание",
            completed: true,
            priority: 9,
            column: "wait",
            at: 1_700_000_000
        )
        let original = mapping([item])
        #expect(RemindersMapping.load(from: url).isEmpty)
        original.save(to: url)
        let loaded = RemindersMapping.load(from: url)
        #expect(loaded == original.normalized())
        #expect(loaded.version == RemindersMapping.currentVersion)
        #expect(loaded.entries["C-1"] == item)
        let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(files == [RemindersMapping.fileName])
        let data = try Data(contentsOf: url)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["version"] as? Int == RemindersMapping.currentVersion)
        #expect(object?["listIdentifier"] as? String == "list-personal")

        // Повторная запись заменяет файл целиком.
        var changed = original
        changed.entries["C-1"]?.lastSyncedTitle = "Новое"
        changed.save(to: url)
        #expect(RemindersMapping.load(from: url).entries["C-1"]?.lastSyncedTitle == "Новое")
    }

    @Test func mappingKeepsLocalListFlagAndDefaultsForOldFiles() throws {
        let url = testTempURL(prefix: "desk-reminders-tests", filename: "reminders-map.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var local = RemindersMapping(listIdentifier: "list-personal", calendarIdentifier: "cal-personal")
        local.listIsLocal = true
        local.save(to: url)
        #expect(RemindersMapping.load(from: url).listIsLocal)

        let legacy = """
        {"version": 1, "listIdentifier": "list-personal", "listTitle": "Avedo", "calendarIdentifier": "cal-personal", "entries": {}}
        """
        try Data(legacy.utf8).write(to: url)
        let decoded = RemindersMapping.load(from: url)
        #expect(!decoded.listIsLocal)
        #expect(decoded.listIdentifier == "list-personal")
    }

    @Test func corruptOrFutureMappingLoadsAsEmpty() throws {
        let url = testTempURL(prefix: "desk-reminders-tests", filename: "reminders-map.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("не json".utf8).write(to: url)
        #expect(RemindersMapping.load(from: url).isEmpty)

        try Data().write(to: url)
        #expect(RemindersMapping.load(from: url).isEmpty)

        let future = """
        {"version": 99, "listIdentifier": "list", "entries": {"C-1": {
          "cardID": "C-1", "reminderIdentifier": "rem-1", "calendarIdentifier": "cal",
          "lastSyncedTitle": "Задача", "lastSyncedDescription": "", "lastSyncedCompleted": false,
          "lastSyncedPriority": 0, "lastSyncedColumn": "new", "lastSyncedAt": 1
        }}}
        """
        try Data(future.utf8).write(to: url)
        #expect(RemindersMapping.load(from: url).isEmpty)
    }

    @Test func mappingSaveIntoFileParentDoesNotCrashOrWrite() throws {
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-reminders-blocker-\(UUID().uuidString)")
        try Data("файл".utf8).write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        let url = blocker.appendingPathComponent(RemindersMapping.fileName)
        mapping([entry(card: "C-1", reminder: "rem-1", title: "Задача")]).save(to: url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: - Модель: доступ и отсутствие вызовов без синхронизации

    @Test func useDoesNotReadOrRequestRemindersUntilSync() {
        let (model, store) = makeModel(cards: [testCard("C-1", column: .work, quadrant: 2)], section: .today)
        let fake = FakeReminders()
        model.use(fake)
        model.show(section: .today)
        model.show(section: .calendar)
        model.show(section: .notes)
        #expect(fake.loadCalls == 0)
        #expect(fake.createCalls == 0)
        #expect(fake.updateCalls == 0)
        #expect(fake.removeCalls == 0)
        #expect(fake.listCreates == 0)
        #expect(fake.requestCalls == 0)
        #expect(model.remindersStatus == .idle)
        #expect(model.remindersNotice == nil)
        #expect(!model.remindersSyncing)
        #expect(store.fullSaves == 0)
        #expect(model.remindersHasStore)
    }

    @Test func persistedLocalListFlagIsKnownBeforeAnyEventKitRead() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", column: .work, quadrant: 2)], section: .setup)
        var local = RemindersMapping(
            listIdentifier: "list-personal",
            calendarIdentifier: "cal-personal",
            listIsLocal: true
        )
        local.save(to: try #require(model.remindersMapFileURL))

        let fake = FakeReminders()
        model.use(fake)
        model.loadRemindersListInfoIfNeeded()

        #expect(model.remindersListIsLocal)
        #expect(fake.loadCalls == 0)
        #expect(fake.requestCalls == 0)
    }

    @Test func syncPersistsLocalListSourceForSettings() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", column: .work, quadrant: 2)])
        let fake = FakeReminders()
        fake.listIsLocal = true
        model.use(fake)
        #expect(!model.remindersListIsLocal)

        model.syncReminders()

        #expect(model.remindersListIsLocal)
        let saved = RemindersMapping.load(from: try #require(model.remindersMapFileURL))
        #expect(saved.listIsLocal)
    }

    @Test func syncWithICloudListClearsLocalFlag() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", column: .work, quadrant: 2)])
        var local = RemindersMapping(
            listIdentifier: "list-personal",
            calendarIdentifier: "cal-personal",
            listIsLocal: true
        )
        local.save(to: try #require(model.remindersMapFileURL))
        let fake = FakeReminders()
        model.use(fake)
        model.loadRemindersListInfoIfNeeded()
        #expect(model.remindersListIsLocal)

        model.syncReminders()

        #expect(!model.remindersListIsLocal)
        let saved = RemindersMapping.load(from: try #require(model.remindersMapFileURL))
        #expect(!saved.listIsLocal)
    }

    @Test func syncWithoutStoreShowsNotice() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        model.remindersMapFileURL = testTempURL(prefix: "desk-reminders-tests", filename: "reminders-map.json")
        model.syncReminders()
        #expect(model.remindersNotice == "Напоминания не подключены.")
        #expect(!model.remindersSyncing)
        guard case .failed = model.remindersStatus else {
            Issue.record("без хранилища статус должен быть ошибкой")
            return
        }
    }

    @Test func deniedAccessShowsNoticeAndLeavesData() {
        let original = testCard("C-1", column: .work, quadrant: 2)
        let (model, store) = makeModel(cards: [original])
        let fake = FakeReminders()
        fake.gate = .denied
        model.use(fake)
        model.syncReminders()
        #expect(fake.loadCalls == 1)
        #expect(fake.createCalls == 0)
        #expect(fake.updateCalls == 0)
        #expect(fake.removeCalls == 0)
        #expect(model.cards == [original])
        #expect(store.fullSaves == 0)
        #expect(model.remindersStatus == .denied)
        #expect(model.remindersNotice?.contains("Нет доступа") == true)
        #expect(!model.remindersSyncing)
        #expect(!FileManager.default.fileExists(atPath: model.remindersMapFileURL!.path))
    }

    @Test func loadFailureShowsNoticeAndLeavesData() {
        let original = testCard("C-1", column: .work, quadrant: 2)
        let (model, store) = makeModel(cards: [original])
        let fake = FakeReminders()
        fake.failLoad = true
        model.use(fake)
        model.syncReminders()
        #expect(fake.createCalls == 0)
        #expect(fake.updateCalls == 0)
        #expect(fake.removeCalls == 0)
        #expect(model.cards == [original])
        #expect(store.fullSaves == 0)
        #expect(model.remindersNotice?.contains("сбой чтения") == true)
        guard case .failed = model.remindersStatus else {
            Issue.record("ошибка чтения должна попасть в статус")
            return
        }
        #expect(!FileManager.default.fileExists(atPath: model.remindersMapFileURL!.path))
    }

    // MARK: - Модель: двусторонняя синхронизация

    @Test func syncCreatesRemindersMappingAndIsIdempotent() throws {
        let branches = [TaskBranch(kind: .customer, name: "ООО Ромашка")]
        let mail = [TaskMail(id: "m-1", title: "Письмо")]
        let letters = [TaskLetterLink(rfcID: "abc@example.com", subject: "Тема")]
        let open = testCard(
            "C-1",
            title: "Открытая",
            column: .work,
            quadrant: 2,
            description: "Описание",
            branches: branches,
            mail: mail,
            letters: letters
        )
        let done = testCard("C-2", title: "Закрытая", column: .done, quadrant: 1, closed: "2026-12-10")
        let (model, store) = makeModel(cards: [open, done])
        let fake = FakeReminders()
        model.use(fake)

        model.syncReminders()
        #expect(fake.loadCalls == 1)
        #expect(fake.listCreates == 1)
        #expect(fake.loadedNames == [RemindersMapping.defaultListTitle])
        #expect(fake.loadedIdentifiers == [nil])
        #expect(fake.createCalls == 2)
        #expect(fake.updateCalls == 0)
        #expect(fake.reminders.count == 2)
        let openReminder = try #require(fake.reminders.first { $0.title == "Открытая" })
        #expect(openReminder.notes == "Описание")
        #expect(!openReminder.completed)
        #expect(openReminder.priority == 5)
        let doneReminder = try #require(fake.reminders.first { $0.title == "Закрытая" })
        #expect(doneReminder.completed)
        #expect(doneReminder.priority == 1)

        let mapURL = try #require(model.remindersMapFileURL)
        let saved = RemindersMapping.load(from: mapURL)
        #expect(saved.version == RemindersMapping.currentVersion)
        #expect(saved.listIdentifier == fake.listIdentifier)
        #expect(saved.calendarIdentifier == fake.calendarIdentifier)
        #expect(saved.entries.count == 2)
        let openEntry = try #require(saved.entries["C-1"])
        #expect(openEntry.reminderIdentifier == openReminder.identifier)
        #expect(openEntry.lastSyncedTitle == "Открытая")
        #expect(openEntry.lastSyncedDescription == "Описание")
        #expect(openEntry.lastSyncedCompleted == false)
        #expect(openEntry.lastSyncedPriority == 5)
        #expect(openEntry.lastSyncedColumn == "work")
        let doneEntry = try #require(saved.entries["C-2"])
        #expect(doneEntry.reminderIdentifier == doneReminder.identifier)
        #expect(doneEntry.lastSyncedCompleted == true)
        #expect(doneEntry.lastSyncedColumn == "new")

        // Поля карточки и сохранённый снимок не потеряны.
        let after = try #require(model.card("C-1"))
        #expect(after.description == "Описание")
        #expect(after.branches == branches)
        #expect(after.mail == mail)
        #expect(after.letters == letters)
        let storedCard = try #require(store.snapshot.cards.first { $0.id == "C-1" })
        #expect(storedCard.branches == branches)
        #expect(storedCard.mail == mail)
        #expect(storedCard.letters == letters)
        #expect(store.fullSaves == 0)
        #expect(model.remindersOutcome?.createdReminders == 2)
        guard case .synced = model.remindersStatus else {
            Issue.record("после синхронизации ожидался статус synced")
            return
        }
        #expect(!model.remindersSyncing)

        // Повторный sync ничего не меняет и не переписывает маппинг.
        let mapData = try Data(contentsOf: mapURL)
        let cardsBefore = model.cards
        let outcome = model.remindersOutcome
        model.syncReminders()
        #expect(fake.loadCalls == 2)
        #expect(fake.listCreates == 1)
        #expect(fake.loadedIdentifiers == [nil, fake.listIdentifier])
        #expect(fake.createCalls == 2)
        #expect(fake.updateCalls == 0)
        #expect(fake.removeCalls == 0)
        #expect(model.cards == cardsBefore)
        #expect(model.remindersOutcome?.isEmpty == true)
        #expect(model.remindersOutcome?.createdReminders == 0)
        #expect(outcome?.createdReminders == 2)
        #expect(try Data(contentsOf: mapURL) == mapData)
        #expect(model.remindersNotice == "Всё уже синхронизировано.")
        #expect(store.fullSaves == 0)

        // Последний прочитанный список сохранён для статистики: это данные,
        // которые синхронизация и так получила, без дополнительного чтения.
        #expect(model.remindersSnapshot?.reminders.count == 2)
    }

    @Test func deskChangesAreWrittenToReminders() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Старое", column: .work, quadrant: 2, description: "D")])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()
        #expect(fake.createCalls == 1)

        model.updateCard("C-1") { card in
            card.title = "Новое"
            card.description = "Другое"
            card.quadrant = 3
        }
        model.syncReminders()
        #expect(fake.updateCalls == 1)
        #expect(fake.createCalls == 1)
        let reminder = try #require(fake.reminders.first)
        #expect(reminder.title == "Новое")
        #expect(reminder.notes == "Другое")
        #expect(reminder.priority == 9)
        #expect(!reminder.completed)
        let saved = RemindersMapping.load(from: model.remindersMapFileURL)
        #expect(saved.entries["C-1"]?.lastSyncedTitle == "Новое")
        #expect(saved.entries["C-1"]?.lastSyncedDescription == "Другое")
        #expect(saved.entries["C-1"]?.lastSyncedPriority == 9)
        #expect(saved.entries["C-1"]?.lastSyncedColumn == "work")
        #expect(model.remindersOutcome?.updatedReminders == 1)
        #expect(model.remindersOutcome?.updatedCards == 0)
    }

    @Test func reminderChangesApplyToAvedoAndKeepLocalFields() throws {
        let branches = [TaskBranch(kind: .project, name: "Проект")]
        let mail = [TaskMail(id: "m-2", title: "Письмо")]
        let letters = [TaskLetterLink(rfcID: "xyz@example.com", subject: "Тема")]
        let original = testCard(
            "C-1",
            title: "Задача",
            column: .work,
            quadrant: 2,
            description: "Старое описание",
            branches: branches,
            mail: mail,
            letters: letters
        )
        let (model, store) = makeModel(cards: [original])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()

        fake.reminders[0].title = "Из напоминания"
        fake.reminders[0].notes = "Новое описание"
        fake.reminders[0].priority = 9
        model.syncReminders()
        #expect(fake.updateCalls == 0)
        let updated = try #require(model.card("C-1"))
        #expect(updated.title == "Из напоминания")
        #expect(updated.description == "Новое описание")
        #expect(updated.quadrant == 3)
        #expect(updated.column == .work)
        #expect(updated.closed == nil)
        #expect(updated.branches == branches)
        #expect(updated.mail == mail)
        #expect(updated.letters == letters)
        let stored = try #require(store.snapshot.cards.first)
        #expect(stored.title == "Из напоминания")
        #expect(stored.description == "Новое описание")
        #expect(stored.branches == branches)
        #expect(stored.mail == mail)
        #expect(stored.letters == letters)
        #expect(store.fullSaves == 1)
        let saved = RemindersMapping.load(from: model.remindersMapFileURL)
        #expect(saved.entries["C-1"]?.lastSyncedTitle == "Из напоминания")
        #expect(saved.entries["C-1"]?.lastSyncedDescription == "Новое описание")
        #expect(saved.entries["C-1"]?.lastSyncedPriority == 9)
        #expect(saved.entries["C-1"]?.lastSyncedColumn == "work")
        #expect(model.remindersOutcome?.updatedCards == 1)
        #expect(model.remindersOutcome?.updatedReminders == 0)
    }

    @Test func reminderCompletionAndReopenApplyToAvedo() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2)])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()
        let today = model.localDay()

        fake.reminders[0].completed = true
        model.syncReminders()
        var card = try #require(model.card("C-1"))
        #expect(card.column == .done)
        #expect(card.closed == today)
        #expect(model.remindersOutcome?.updatedCards == 1)
        #expect(fake.updateCalls == 0)
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries["C-1"]?.lastSyncedColumn == "work")

        fake.reminders[0].completed = false
        model.syncReminders()
        card = try #require(model.card("C-1"))
        #expect(card.column == .work)
        #expect(card.closed == nil)
        #expect(model.remindersOutcome?.updatedCards == 1)
        #expect(fake.updateCalls == 0)
    }

    @Test func deskCompletionWritesCompletedReminder() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2)])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()
        model.move("C-1", to: .done)
        model.syncReminders()
        #expect(fake.updateCalls == 1)
        #expect(fake.reminders[0].completed)
        #expect(fake.reminders[0].priority == 5)
        #expect(model.remindersOutcome?.updatedReminders == 1)
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries["C-1"]?.lastSyncedColumn == "work")
    }

    @Test func conflictKeepsAvedoAndReportsInNotice() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "База", column: .new, quadrant: 4)])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()

        model.updateCard("C-1") { $0.title = "Из стола" }
        fake.reminders[0].title = "Из напоминания"
        model.syncReminders()
        #expect(model.card("C-1")?.title == "Из стола")
        #expect(fake.reminders[0].title == "Из стола")
        #expect(fake.updateCalls == 1)
        #expect(model.remindersOutcome?.conflicts == 1)
        #expect(model.remindersNotice?.contains("побеждает стол") == true)
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries["C-1"]?.lastSyncedTitle == "Из стола")
    }

    @Test func newRemindersCreateCardsAndPersist() throws {
        let (model, store) = makeModel(cards: [])
        let fake = FakeReminders()
        fake.reminders = [
            AvedoReminder(identifier: "rem-x", title: "Из напоминания", notes: "Заметка", completed: false, priority: 9),
            AvedoReminder(identifier: "rem-y", title: "Сделано", completed: true, priority: 0),
        ]
        model.use(fake)
        model.syncReminders()
        #expect(fake.createCalls == 0)
        #expect(fake.updateCalls == 0)
        #expect(model.cards.count == 2)
        let today = model.localDay()
        let open = try #require(model.cards.first { $0.id != "" && $0.title == "Из напоминания" })
        #expect(open.column == .new)
        #expect(open.quadrant == 3)
        #expect(open.description == "Заметка")
        #expect(open.closed == nil)
        let done = try #require(model.cards.first { $0.title == "Сделано" })
        #expect(done.column == .done)
        #expect(done.quadrant == 4)
        #expect(done.closed == today)
        #expect(store.snapshot.cards.count == 2)
        let saved = RemindersMapping.load(from: model.remindersMapFileURL)
        #expect(saved.entries[open.id]?.reminderIdentifier == "rem-x")
        #expect(saved.entries[done.id]?.reminderIdentifier == "rem-y")
        #expect(model.remindersOutcome?.createdCards == 2)

        // Повторный sync не плодит карточки.
        let ids = model.cards.map(\.id)
        model.syncReminders()
        #expect(model.cards.map(\.id) == ids)
        #expect(model.remindersOutcome?.isEmpty == true)
        #expect(fake.createCalls == 0)
    }

    @Test func deletedCardRemovesReminderAndMapping() throws {
        let (model, store) = makeModel(cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2)])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()
        let identifier = try #require(fake.reminders.first?.identifier)
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries["C-1"] != nil)

        model.cards.removeAll()
        model.persist()
        model.syncReminders()
        #expect(fake.removeCalls == 1)
        #expect(fake.removed == [identifier])
        #expect(fake.reminders.isEmpty)
        #expect(store.snapshot.cards.isEmpty)
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries.isEmpty)
        #expect(model.remindersOutcome?.removedReminders == 1)
    }

    @Test func deletedCardDoesNotTouchReminderOutsideOurList() {
        let (model, _) = makeModel(cards: [])
        let fake = FakeReminders()
        let foreign = AvedoReminder(identifier: "foreign-1", title: "Чужое")
        fake.foreignReminders = [foreign]
        let map = mapping([entry(card: "C-9", reminder: "foreign-1", title: "Чужое")])
        map.save(to: model.remindersMapFileURL)
        model.use(fake)
        model.syncReminders()
        #expect(fake.removeCalls == 0)
        #expect(fake.createCalls == 0)
        #expect(fake.foreignReminders == [foreign])
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries.isEmpty)
    }

    @Test func missingReminderIsRecreatedFromAvedo() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2)])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()
        let firstIdentifier = try #require(fake.reminders.first?.identifier)

        fake.reminders.removeAll()
        model.updateCard("C-1") { $0.title = "Новое имя" }
        model.syncReminders()
        #expect(fake.createCalls == 2)
        #expect(fake.reminders.count == 1)
        let recreated = try #require(fake.reminders.first)
        #expect(recreated.identifier != firstIdentifier)
        #expect(recreated.title == "Новое имя")
        #expect(model.cards.count == 1)
        #expect(model.card("C-1")?.title == "Новое имя")
        #expect(model.remindersOutcome?.recreatedReminders == 1)
        let saved = RemindersMapping.load(from: model.remindersMapFileURL)
        #expect(saved.entries["C-1"]?.reminderIdentifier == recreated.identifier)
        #expect(saved.entries["C-1"]?.lastSyncedTitle == "Новое имя")
    }

    @Test func writeFailureKeepsMappingAndRetriesNextSync() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Старое", column: .work, quadrant: 2)])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()
        let originalEntry = RemindersMapping.load(from: model.remindersMapFileURL).entries["C-1"]

        model.updateCard("C-1") { $0.title = "Новое" }
        fake.failUpdate = true
        model.syncReminders()
        #expect(fake.reminders[0].title == "Старое")
        #expect(model.card("C-1")?.title == "Новое")
        #expect(model.remindersOutcome?.failures == 1)
        #expect(model.remindersNotice?.contains("не записалась") == true)
        guard case .failed = model.remindersStatus else {
            Issue.record("ошибка записи должна попасть в статус")
            return
        }
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries["C-1"] == originalEntry)

        fake.failUpdate = false
        model.syncReminders()
        #expect(fake.reminders[0].title == "Новое")
        #expect(model.remindersOutcome?.failures == 0)
        #expect(model.remindersOutcome?.updatedReminders == 1)
        #expect(RemindersMapping.load(from: model.remindersMapFileURL).entries["C-1"]?.lastSyncedTitle == "Новое")
    }

    @Test func syncDoesNotAddUndoSnapshot() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Задача", column: .work, quadrant: 2)])
        let fake = FakeReminders()
        fake.reminders = [AvedoReminder(identifier: "rem-x", title: "Из напоминания")]
        model.use(fake)
        #expect(!model.canUndo)
        model.syncReminders()
        #expect(!model.canUndo)
        #expect(model.cards.contains { $0.title == "Из напоминания" })
        model.undo()
        #expect(model.cards.contains { $0.title == "Из напоминания" })
    }

    @Test func endToEndNewTaskSyncsToReminderAndCompletionReturns() throws {
        let (model, store) = makeModel(cards: [])
        let fake = FakeReminders()
        model.use(fake)
        model.syncReminders()

        let cardID = try #require(model.createTask(named: "Позвонить клиенту", column: .work))
        model.syncReminders()
        #expect(fake.createCalls == 1)
        let reminder = try #require(fake.reminders.first { $0.title == "Позвонить клиенту" })
        #expect(!reminder.completed)
        #expect(store.snapshot.cards.contains { $0.id == cardID })

        model.updateCard(cardID) { card in
            card.column = .done
            card.closed = "2026-12-29"
        }
        model.syncReminders()
        #expect(fake.reminders.first { $0.identifier == reminder.identifier }?.completed == true)
        #expect(model.card(cardID)?.column == .done)

        model.updateCard(cardID) { card in
            card.column = .work
            card.closed = nil
        }
        model.syncReminders()
        #expect(fake.reminders.first { $0.identifier == reminder.identifier }?.completed == false)
        #expect(model.card(cardID)?.column == .work)
        #expect(model.remindersOutcome?.failures == 0)
    }

    @Test func syncHandlesThousandsOfSyncActionsWithoutStackOverflow() throws {
        let (model, _) = makeModel(cards: [])
        let fake = FakeReminders()
        fake.reminders = (0 ..< 3000).map { index in
            AvedoReminder(identifier: "rem-\(index)", title: "Задача \(index)")
        }
        model.use(fake)
        model.syncReminders()
        #expect(model.cards.count == 3000)
        #expect(model.remindersOutcome?.failures == 0)
        #expect(model.remindersOutcome?.createdCards == 3000)
    }
}
