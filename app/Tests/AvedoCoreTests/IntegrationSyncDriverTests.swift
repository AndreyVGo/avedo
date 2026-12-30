import Foundation
import Testing
@testable import AvedoCore

/// Характеристические тесты общего драйвера автосинхронизации: тот же
/// планировщик обслуживает «Контакты» и «Напоминания», поэтому проверяем его
/// правила напрямую, без живых системных хранилищ.
@MainActor
struct IntegrationSyncDriverTests {
    enum Reason: Equatable {
        case local
        case external
        case throttled
        case manual
    }

    @MainActor
    final class Probe {
        var storeAvailable = true
        var accessGranted = true
        var syncing = false
        var failed = false
        var performed: [Reason] = []
    }

    private func makeDriver(_ probe: Probe) -> IntegrationSyncDriver<Reason> {
        let driver = IntegrationSyncDriver<Reason>(
            classify: { reason in
                switch reason {
                case .local: return .local
                case .external: return .storeChange
                case .throttled: return .throttled
                case .manual: return .manual
                }
            },
            isStoreAvailable: { probe.storeAvailable },
            isAccessGranted: { probe.accessGranted },
            isSyncing: { probe.syncing },
            isFailed: { probe.failed },
            perform: { reason in probe.performed.append(reason) }
        )
        driver.sleep = { _ in }
        return driver
    }

    // MARK: - Дебаунс

    @Test func localEditsCoalesceIntoOneDebouncedSync() async {
        let probe = Probe()
        let driver = makeDriver(probe)
        var now = Date(timeIntervalSince1970: 100)
        driver.now = { now }
        driver.localDebounce = 1

        driver.schedule(reason: .local)
        #expect(probe.performed.isEmpty)
        #expect(driver.debounceTask != nil)
        #expect(driver.debounceReason == .local)
        #expect(driver.debounceDeadline == now.addingTimeInterval(1))

        // Повторный триггер перезаписывает ожидание, а не запускает второй синк.
        now = now.addingTimeInterval(0.4)
        driver.schedule(reason: .local)
        #expect(driver.debounceDeadline == now.addingTimeInterval(1))
        #expect(probe.performed.isEmpty)

        await driver.debounceTask?.value
        #expect(probe.performed == [.local])
        #expect(driver.debounceTask == nil)
        #expect(driver.debounceDeadline == nil)
        #expect(driver.debounceReason == nil)
    }

    @Test func externalChangeIsBothDebouncedAndThrottled() async {
        let probe = Probe()
        let driver = makeDriver(probe)
        var now = Date(timeIntervalSince1970: 200)
        driver.now = { now }
        driver.storeChangeDebounce = 0.5
        driver.minAutoInterval = 20

        driver.schedule(reason: .external)
        #expect(driver.debounceDeadline == now.addingTimeInterval(0.5))
        await driver.debounceTask?.value
        #expect(probe.performed == [.external])

        // Попытка записана синхронизацией: повтор в пределах окна отбрасывается,
        // даже несмотря на то, что это внешнее изменение с дебаунсом.
        driver.recordSyncAttempt()
        driver.schedule(reason: .external)
        #expect(driver.debounceTask == nil)
        #expect(probe.performed == [.external])

        now = now.addingTimeInterval(20)
        driver.schedule(reason: .external)
        #expect(driver.debounceTask != nil)
        await driver.debounceTask?.value
        #expect(probe.performed == [.external, .external])
    }

    @Test func throttledTriggersRunImmediatelyButRespectMinInterval() {
        let probe = Probe()
        let driver = makeDriver(probe)
        var now = Date(timeIntervalSince1970: 300)
        driver.now = { now }
        driver.minAutoInterval = 20

        driver.schedule(reason: .throttled)
        #expect(probe.performed == [.throttled])
        #expect(driver.debounceTask == nil)

        driver.recordSyncAttempt()
        driver.schedule(reason: .throttled)
        #expect(probe.performed == [.throttled])

        now = now.addingTimeInterval(20)
        driver.schedule(reason: .throttled)
        #expect(probe.performed == [.throttled, .throttled])
    }

    // MARK: - Активация и таймер

    @Test func firstActivationIsSkippedAndReturnSyncs() {
        let probe = Probe()
        let driver = makeDriver(probe)
        driver.now = { Date(timeIntervalSince1970: 400) }

        // Первая активация — запуск приложения, синка нет.
        driver.appBecameActive(reason: .throttled)
        #expect(driver.appActive)
        #expect(driver.appActivationSeen)
        #expect(probe.performed.isEmpty)

        driver.appResignedActive()
        #expect(!driver.appActive)

        driver.appBecameActive(reason: .throttled)
        #expect(probe.performed == [.throttled])
    }

    // MARK: - Ошибка и пауза

    @Test func failurePausesAutomaticTriggersButNotManual() {
        let probe = Probe()
        let driver = makeDriver(probe)
        var now = Date(timeIntervalSince1970: 500)
        driver.now = { now }
        driver.localDebounce = 0
        driver.failureThrottle = 30
        probe.failed = true
        driver.recordSyncAttempt()

        driver.schedule(reason: .local)
        #expect(probe.performed.isEmpty)

        // Ручной запуск паузу ошибки игнорирует.
        driver.schedule(reason: .manual)
        #expect(probe.performed == [.manual])

        // После окна паузы авто-триггер снова работает.
        now = now.addingTimeInterval(30)
        driver.schedule(reason: .local)
        #expect(probe.performed == [.manual, .local])
    }

    // MARK: - Очередь и запрет параллельных синков

    @Test func requestsDuringSyncAreQueuedButManualIsDropped() {
        let probe = Probe()
        let driver = makeDriver(probe)
        driver.storeChangeDebounce = 0
        driver.minAutoInterval = 0
        probe.syncing = true

        driver.schedule(reason: .external)
        #expect(driver.pendingReason == .external)
        #expect(probe.performed.isEmpty)

        // Ручной запуск во время синка не ставится в очередь и не дублируется.
        driver.schedule(reason: .manual)
        #expect(driver.pendingReason == .external)
        #expect(probe.performed.isEmpty)

        probe.syncing = false
        driver.drainPending()
        #expect(driver.pendingReason == nil)
        #expect(probe.performed == [.external])
    }

    @Test func syncingGuardAlsoProtectsEnqueuedReasons() {
        let probe = Probe()
        let driver = makeDriver(probe)

        driver.enqueue(reason: .manual)
        #expect(driver.pendingReason == nil)

        driver.enqueue(reason: .external)
        #expect(driver.pendingReason == .external)
    }

    // MARK: - Доступ, свои записи, остановка

    @Test func automaticTriggersRequireAccessButManualDoesNot() {
        let probe = Probe()
        let driver = makeDriver(probe)
        driver.localDebounce = 0
        probe.accessGranted = false

        driver.schedule(reason: .local)
        #expect(probe.performed.isEmpty)

        driver.schedule(reason: .manual)
        #expect(probe.performed == [.manual])
    }

    @Test func unavailableStoreSilencesEveryTrigger() {
        let probe = Probe()
        let driver = makeDriver(probe)
        driver.localDebounce = 0
        probe.storeAvailable = false

        driver.schedule(reason: .local)
        driver.schedule(reason: .throttled)
        driver.schedule(reason: .manual)
        #expect(probe.performed.isEmpty)

        driver.startFallbackTimer(reason: .throttled)
        driver.storeChanged(reason: .external)
        #expect(driver.debounceTask == nil)
    }

    @Test func ownWritesSuppressExternalSignals() {
        let probe = Probe()
        let driver = makeDriver(probe)

        driver.beginSuppressing()
        driver.storeChanged(reason: .external)
        #expect(driver.debounceTask == nil)
        #expect(probe.performed.isEmpty)

        driver.endSuppressing()
        driver.storeChanged(reason: .external)
        #expect(driver.debounceTask != nil)
    }

    @Test func resetCancelsQueueAndStopDisablesTriggers() {
        let probe = Probe()
        let driver = makeDriver(probe)
        driver.localDebounce = 10

        driver.schedule(reason: .local)
        #expect(driver.debounceTask != nil)

        driver.resetForNewStore()
        #expect(driver.debounceTask == nil)
        #expect(driver.pendingReason == nil)
        #expect(driver.accessRefused == false)

        driver.localDebounce = 0
        driver.schedule(reason: .local)
        #expect(probe.performed == [.local])

        driver.stop()
        #expect(!driver.enabled)
        driver.schedule(reason: .local)
        #expect(probe.performed == [.local])
    }

    @Test func observingStartsOnlyOnceAndStopsOnDemand() {
        let driver = makeDriver(Probe())

        #expect(driver.beginObserving())
        #expect(!driver.beginObserving())
        #expect(driver.endObserving())
        #expect(!driver.endObserving())
    }

    @Test func tokensIncrementForEverySync() {
        let driver = makeDriver(Probe())

        #expect(driver.nextToken() == 1)
        #expect(driver.nextToken() == 2)
        #expect(driver.token == 2)
    }
}
