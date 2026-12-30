import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct RemindersAutoTests {
    // MARK: - Помощники


    private func makeModel(
        cards: [WorkCard],
        section: Section = .today
    ) -> (model: AvedoModel, store: TestAvedoStore) {
        let (model, store) = testModel(
            cards: cards,
            section: section,
            cardID: cards.first?.id
        )
        model.remindersMapFileURL = testTempURL(prefix: "desk-reminders-auto-tests", filename: "reminders-map.json")
        return (model, store)
    }

    private func waitForDebounce(_ model: AvedoModel) async {
        if let task = model.remindersDebounceTask {
            await task.value
        }
    }


    // MARK: - Локальные изменения задач

    @Test func localCardEditsAreDebouncedIntoSingleSync() async throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Старое", column: .new, quadrant: 4)])
        let fake = FakeReminders()
        model.remindersLocalDebounce = 0.02
        model.use(fake)
        #expect(fake.loadCalls == 0)
        #expect(fake.observeStartCalls == 1)

        model.updateCard("C-1") { $0.title = "Первое" }
        model.updateCard("C-1") { $0.title = "Второе" }
        model.updateCard("C-1") { $0.description = "Описание" }
        model.setQuadrant("C-1", 1)
        model.move("C-1", to: .work)
        // На каждую правку синка нет: ждём дебаунс.
        #expect(fake.loadCalls == 0)
        #expect(model.remindersDebounceTask != nil)

        await waitForDebounce(model)
        #expect(fake.loadCalls == 1)
        #expect(fake.createCalls == 1)
        let reminder = try #require(fake.reminders.first)
        #expect(reminder.title == "Второе")
        #expect(reminder.notes == "Описание")
        #expect(reminder.priority == 1)
        #expect(!reminder.completed)
        guard case .synced = model.remindersStatus else {
            Issue.record("после автосинка ожидался статус synced")
            return
        }
        #expect(model.remindersDebounceTask == nil)
    }

    @Test func localChangesWithoutAccessAndWithoutStoreDoNothing() async throws {
        let (noStore, _) = makeModel(cards: [testCard("C-1", quadrant: 4)])
        noStore.updateCard("C-1") { $0.title = "Новое" }
        #expect(noStore.remindersStatus == .idle)
        #expect(noStore.remindersDebounceTask == nil)

        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)])
        let fake = FakeReminders()
        fake.gate = .notDetermined
        model.use(fake)
        model.updateCard("C-1") { $0.title = "Новое" }
        #expect(fake.requestCalls == 0)
        #expect(fake.loadCalls == 0)
        #expect(model.remindersDebounceTask == nil)
        #expect(model.remindersStatus == .idle)
    }

    // MARK: - Вход в «Задачи» и доступ

    @Test func startupWithTasksSectionDoesNotSyncOrRequestAccess() {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .tasks)
        let fake = FakeReminders()
        fake.gate = .notDetermined
        model.use(fake)
        #expect(fake.loadCalls == 0)
        #expect(fake.requestCalls == 0)
        #expect(fake.createCalls == 0)
        #expect(model.remindersStatus == .idle)
        #expect(model.remindersNotice == nil)
    }

    @Test func enteringTasksRequestsAccessOnceAndSyncs() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        fake.gate = .notDetermined
        var now = Date(timeIntervalSince1970: 1_000)
        model.remindersNow = { now }
        model.use(fake)
        #expect(fake.requestCalls == 0)
        #expect(fake.loadCalls == 0)

        model.show(section: .tasks)
        #expect(fake.requestCalls == 1)
        #expect(fake.loadCalls == 1)
        #expect(fake.createCalls == 1)
        #expect(fake.reminders.count == 1)
        guard case .synced = model.remindersStatus else {
            Issue.record("после выдачи доступа ожидался статус synced")
            return
        }

        // Повторный вход в пределах троттлинга не дёргает доступ и хранилище.
        model.show(section: .today)
        model.show(section: .tasks)
        #expect(fake.requestCalls == 1)
        #expect(fake.loadCalls == 1)

        // После окна троттлинга вход синхронизирует снова, идемпотентно.
        now = now.addingTimeInterval(21)
        model.show(section: .tasks)
        #expect(fake.requestCalls == 1)
        #expect(fake.loadCalls == 2)
        #expect(fake.createCalls == 1)
        #expect(fake.reminders.count == 1)
    }

    @Test func refusedAccessShowsNoticeAndDoesNotRepeatRequest() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        fake.gate = .notDetermined
        fake.failRequest = true
        var now = Date(timeIntervalSince1970: 2_000)
        model.remindersNow = { now }
        model.use(fake)

        model.show(section: .tasks)
        #expect(fake.requestCalls == 1)
        #expect(fake.loadCalls == 0)
        #expect(model.remindersStatus == .denied)
        #expect(model.remindersNotice?.contains("Нет доступа") == true)
        #expect(fake.reminders.isEmpty)

        // Локальная правка без доступа не планирует синк.
        model.updateCard("C-1") { $0.title = "Новое" }
        #expect(model.remindersDebounceTask == nil)
        #expect(fake.loadCalls == 0)

        // Повторный вход не спамит запросом.
        model.show(section: .today)
        model.show(section: .tasks)
        #expect(fake.requestCalls == 1)
        #expect(fake.loadCalls == 0)
        #expect(model.remindersStatus == .denied)

        // Ручной retry пробует снова и остаётся отказом, пока доступа нет.
        model.syncReminders()
        #expect(fake.loadCalls == 1)
        #expect(model.remindersStatus == .denied)
        #expect(fake.requestCalls == 1)

        // Доступ выдали в настройках — вход в «Задачи» синхронизирует.
        fake.gate = .ready
        now = now.addingTimeInterval(21)
        model.show(section: .tasks)
        #expect(fake.loadCalls == 2)
        #expect(fake.createCalls == 1)
        guard case .synced = model.remindersStatus else {
            Issue.record("после выдачи доступа в настройках ожидался synced")
            return
        }
    }

    // MARK: - Внешние изменения EKEventStoreChanged

    @Test func externalReminderChangesSyncOnlyWithAccessAndThrottle() async throws {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .notes)
        let fake = FakeReminders()
        var now = Date(timeIntervalSince1970: 3_000)
        model.remindersNow = { now }
        model.remindersStoreChangeDebounce = 0.02
        model.use(fake)
        #expect(fake.observeStartCalls == 1)
        #expect(model.remindersDebounceTask == nil)

        fake.simulateStoreChanged()
        #expect(model.remindersDebounceTask != nil)
        await waitForDebounce(model)
        #expect(fake.loadCalls == 1)
        #expect(fake.createCalls == 1)

        // Повторное внешнее изменение в пределах троттлинга отбрасывается.
        fake.simulateStoreChanged()
        #expect(model.remindersDebounceTask == nil)
        #expect(fake.loadCalls == 1)

        // Внешняя правка напоминания применяется к карточке без нового цикла.
        now = now.addingTimeInterval(21)
        fake.reminders[0].title = "Из напоминания"
        fake.simulateStoreChanged()
        await waitForDebounce(model)
        #expect(fake.loadCalls == 2)
        #expect(model.card("C-1")?.title == "Из напоминания")
        #expect(model.remindersDebounceTask == nil)

        // Без доступа внешние изменения не читаются.
        fake.gate = .denied
        now = now.addingTimeInterval(21)
        fake.simulateStoreChanged()
        #expect(model.remindersDebounceTask == nil)
        #expect(fake.loadCalls == 2)
    }

    @Test func syncApplyingReminderToCardDoesNotScheduleAnotherSync() throws {
        let (model, _) = makeModel(cards: [testCard("C-1", title: "Задача", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        var now = Date(timeIntervalSince1970: 4_000)
        model.remindersNow = { now }
        model.use(fake)
        model.show(section: .tasks)
        #expect(fake.loadCalls == 1)
        #expect(fake.reminders.count == 1)

        fake.reminders[0].title = "Из напоминания"
        now = now.addingTimeInterval(21)
        model.show(section: .tasks)
        #expect(fake.loadCalls == 2)
        #expect(model.card("C-1")?.title == "Из напоминания")
        // Собственная правка карточки синхронизацией не подняла дебаунс.
        #expect(model.remindersDebounceTask == nil)

        // Сигнал EKEventStoreChanged от собственной записи в пределах троттлинга не даёт петлю.
        fake.simulateStoreChanged()
        #expect(model.remindersDebounceTask == nil)
        #expect(fake.loadCalls == 2)
    }

    // MARK: - Активация и таймер

    @Test func activationSyncsOnReturnAndThrottles() {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        var now = Date(timeIntervalSince1970: 5_000)
        model.remindersNow = { now }
        model.use(fake)

        // Первая активация — запуск приложения, синка нет.
        model.notifyRemindersAppBecameActive()
        #expect(fake.loadCalls == 0)

        model.notifyRemindersAppResignedActive()
        model.notifyRemindersAppBecameActive()
        #expect(fake.loadCalls == 1)

        // Повторный возврат в пределах троттлинга.
        model.notifyRemindersAppResignedActive()
        model.notifyRemindersAppBecameActive()
        #expect(fake.loadCalls == 1)

        // После окна троттлинга.
        now = now.addingTimeInterval(21)
        model.notifyRemindersAppResignedActive()
        model.notifyRemindersAppBecameActive()
        #expect(fake.loadCalls == 2)

        // Без доступа активация молчит.
        fake.gate = .denied
        now = now.addingTimeInterval(21)
        model.notifyRemindersAppResignedActive()
        model.notifyRemindersAppBecameActive()
        #expect(fake.loadCalls == 2)
    }

    @Test func fallbackTimerSyncsOnlyWhileActiveAndThrottled() async throws {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        var now = Date(timeIntervalSince1970: 8_000)
        model.remindersNow = { now }
        model.remindersFallbackInterval = 0.02
        let gate = FallbackTimerGate()
        model.remindersSleep = { _ in await gate.sleep() }
        model.use(fake)
        defer {
            model.stopRemindersAutoSync()
            gate.tick()
        }

        await gate.waitUntilSleeping()
        #expect(fake.loadCalls == 0)
        gate.tick()
        await gate.waitUntilSleeping()
        #expect(fake.loadCalls == 0)

        model.notifyRemindersAppBecameActive()
        gate.tick()
        let synced = await waitUntil { fake.loadCalls == 1 }
        #expect(synced)

        gate.tick()
        await gate.waitUntilSleeping()
        #expect(fake.loadCalls == 1)

        now = now.addingTimeInterval(21)
        gate.tick()
        let again = await waitUntil { fake.loadCalls == 2 }
        #expect(again)
    }

    // MARK: - Защита от наложения, ошибки, остановка

    @Test func syncRequestsDuringSyncAreDeferredNotParallel() async throws {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        fake.holdLoad = true
        model.remindersLocalDebounce = 0.02
        var now = Date(timeIntervalSince1970: 6_000)
        model.remindersNow = { now }
        model.use(fake)

        model.show(section: .tasks)
        #expect(fake.loadCalls == 1)
        #expect(model.remindersSyncing)

        // Ручной вызов и новый триггер во время синка не запускают второй параллельно.
        model.syncReminders()
        model.scheduleRemindersSync(reason: .localChange)
        #expect(fake.loadCalls == 1)
        #expect(fake.createCalls == 0)
        #expect(model.remindersDebounceTask == nil)

        fake.holdLoad = false
        fake.releaseLoads()
        #expect(!model.remindersSyncing)
        #expect(fake.loadCalls == 1)
        #expect(fake.createCalls == 1)

        // Отложенный запрос выполняется после завершения, через дебаунс.
        await waitForDebounce(model)
        #expect(fake.loadCalls == 2)
        #expect(fake.createCalls == 1)
    }

    @Test func failureThrottlesAutoAttemptsButNotManualRetry() async throws {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        fake.failLoad = true
        model.remindersLocalDebounce = 0.02
        var now = Date(timeIntervalSince1970: 7_000)
        model.remindersNow = { now }
        model.use(fake)

        model.show(section: .tasks)
        #expect(fake.loadCalls == 1)
        guard case .failed = model.remindersStatus else {
            Issue.record("ошибка чтения должна попасть в статус")
            return
        }
        #expect(model.remindersNotice?.contains("сбой чтения") == true)

        // Локальная правка в пределах окна ошибки не запускает повтор.
        model.updateCard("C-1") { $0.title = "Новое" }
        #expect(model.remindersDebounceTask == nil)
        #expect(fake.loadCalls == 1)

        // После окна ошибки правка снова синхронизирует.
        fake.failLoad = false
        now = now.addingTimeInterval(31)
        model.updateCard("C-1") { $0.title = "Ещё новее" }
        await waitForDebounce(model)
        #expect(fake.loadCalls == 2)
        #expect(fake.reminders.first?.title == "Ещё новее")

        // Ручной retry работает сразу, без ожидания троттлинга.
        fake.failLoad = true
        model.syncReminders()
        #expect(fake.loadCalls == 3)
        fake.failLoad = false
        model.syncReminders()
        #expect(fake.loadCalls == 4)
        guard case .synced = model.remindersStatus else {
            Issue.record("ручной retry должен завершаться успехом")
            return
        }
    }

    @Test func stopRemindersAutoSyncUnsubscribesAndDisablesTriggers() async throws {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let fake = FakeReminders()
        model.use(fake)
        #expect(fake.observeStartCalls == 1)

        model.stopRemindersAutoSync()
        #expect(fake.observeStopCalls == 1)

        model.updateCard("C-1") { $0.title = "Новое" }
        model.show(section: .tasks)
        model.notifyRemindersStoreChanged()
        model.notifyRemindersAppBecameActive()
        model.notifyRemindersAppResignedActive()
        model.notifyRemindersAppBecameActive()
        #expect(fake.loadCalls == 0)
        #expect(fake.requestCalls == 0)
        #expect(model.remindersDebounceTask == nil)

        // Ручная синхронизация остаётся доступной.
        model.syncReminders()
        #expect(fake.loadCalls == 1)
        guard case .synced = model.remindersStatus else {
            Issue.record("ручной sync после остановки автосинка должен работать")
            return
        }
    }

    @Test func replacingStoreUnsubscribesPreviousObserver() {
        let (model, _) = makeModel(cards: [testCard("C-1", quadrant: 4)], section: .today)
        let first = FakeReminders()
        let second = FakeReminders()
        model.use(first)
        #expect(first.observeStartCalls == 1)
        model.use(second)
        #expect(first.observeStopCalls == 1)
        #expect(second.observeStartCalls == 1)
        first.simulateStoreChanged()
        #expect(model.remindersDebounceTask == nil)
        #expect(first.loadCalls == 0)
    }
}

@MainActor
private final class FallbackTimerGate {
    private var sleeper: CheckedContinuation<Void, Never>?
    private var entered: [CheckedContinuation<Void, Never>] = []

    func sleep() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sleeper = continuation
            let waiting = entered
            entered.removeAll()
            for waiter in waiting { waiter.resume() }
        }
    }

    func waitUntilSleeping() async {
        if sleeper != nil { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            entered.append(continuation)
        }
    }

    func tick() {
        let continuation = sleeper
        sleeper = nil
        continuation?.resume()
    }
}
