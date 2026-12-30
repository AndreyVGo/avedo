import Foundation

/// Общий драйвер автосинхронизации интеграций («Контакты», «Напоминания»).
///
/// Хранит состояние планировщика: дебаунс локальных и внешних правок,
/// троттлинг по времени последней попытки, паузу после ошибки, очередь
/// отложенного запуска и запрет параллельных синхронизаций. Доменная логика
/// (что именно синхронизировать) остаётся в модели; драйвер знает о ней
/// только через замыкания и классификацию причины запуска, поэтому один и тот
/// же код обслуживает оба домена.
@MainActor
public final class IntegrationSyncDriver<Reason: Equatable> {
    /// Класс причины запуска: от него зависят дебаунс и троттлинг.
    public enum Trigger: Equatable {
        /// Локальная правка: только дебаунс, без троттлинга.
        case local
        /// Внешнее изменение хранилища: дебаунс и троттлинг.
        case storeChange
        /// Вход в раздел, активация, фоновый таймер: без дебаунса, с троттлингом.
        case throttled
        /// Явная ручная синхронизация: сразу, без проверки доступа и троттлинга.
        case manual
    }

    // MARK: - Настройки

    /// Автосинхронизация по триггерам; ручной запуск работает всегда.
    public var enabled = true
    /// Дебаунс локальных правок.
    public var localDebounce: TimeInterval = 1.0
    /// Дебаунс внешних изменений хранилища.
    public var storeChangeDebounce: TimeInterval = 0.7
    /// Минимальный интервал между автоматическими попытками.
    public var minAutoInterval: TimeInterval = 20
    /// Пауза после ошибки: авто-триггеры молчат, ручной запуск работает.
    public var failureThrottle: TimeInterval = 30
    /// Период фоновой синхронизации, пока приложение активно.
    public var fallbackInterval: TimeInterval = 180
    /// Источник текущего времени; в тестах подменяется.
    public var now: () -> Date = { Date() }
    /// Ожидание; в тестах подменяется.
    public var sleep: (TimeInterval) async -> Void = { seconds in
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    // MARK: - Состояние

    public private(set) var debounceTask: Task<Void, Never>?
    public private(set) var debounceDeadline: Date?
    public private(set) var debounceReason: Reason?
    /// Причина, отложенная на время текущей синхронизации.
    public private(set) var pendingReason: Reason?
    public private(set) var lastSyncAttemptAt: Date?
    public private(set) var accessRequesting = false
    public private(set) var accessRefused = false
    public private(set) var isObserving = false
    public private(set) var appActive = false
    public private(set) var appActivationSeen = false
    /// Счётчик собственных записей: пока он больше нуля, автосинк не стартует.
    public private(set) var suppressCount = 0
    /// Версия текущей синхронизации: по ней отбрасываются устаревшие результаты.
    public private(set) var token = 0

    private var debounceGeneration = 0
    private var fallbackTask: Task<Void, Never>?
    private var autoSyncGeneration = 0

    // MARK: - Домен

    private let classify: (Reason) -> Trigger
    private let isStoreAvailable: () -> Bool
    private let isAccessGranted: () -> Bool
    private let isSyncing: () -> Bool
    private let isFailed: () -> Bool
    private let perform: (Reason) -> Void

    public init(
        classify: @escaping (Reason) -> Trigger,
        isStoreAvailable: @escaping () -> Bool,
        isAccessGranted: @escaping () -> Bool,
        isSyncing: @escaping () -> Bool,
        isFailed: @escaping () -> Bool,
        perform: @escaping (Reason) -> Void
    ) {
        self.classify = classify
        self.isStoreAvailable = isStoreAvailable
        self.isAccessGranted = isAccessGranted
        self.isSyncing = isSyncing
        self.isFailed = isFailed
        self.perform = perform
    }

    // MARK: - Триггеры

    /// Планирует синхронизацию по триггеру с дебаунсом и троттлингом.
    /// Без уже выданного доступа автоматические триггеры молчат; ручной
    /// запуск проверку доступа не выполняет.
    public func schedule(reason: Reason) {
        guard enabled, isStoreAvailable() else { return }
        if isSyncing() {
            if !isManual(reason) {
                pendingReason = reason
            }
            return
        }
        let kind = classify(reason)
        if kind != .manual {
            guard isAccessGranted() else { return }
        }
        let moment = now()
        if kind != .manual, isFailed(),
           let last = lastSyncAttemptAt,
           moment.timeIntervalSince(last) < failureThrottle {
            return
        }
        if kind == .storeChange || kind == .throttled,
           let last = lastSyncAttemptAt,
           moment.timeIntervalSince(last) < minAutoInterval {
            return
        }
        let delay = debounceInterval(for: kind)
        guard delay > 0 else {
            cancelDebounce()
            perform(reason)
            return
        }
        cancelDebounce()
        let generation = debounceGeneration
        debounceDeadline = moment.addingTimeInterval(delay)
        debounceReason = reason
        debounceTask = Task { @MainActor [weak self] in
            guard let sleep = self?.sleep else { return }
            await sleep(delay)
            guard !Task.isCancelled, let self, self.debounceGeneration == generation else { return }
            self.debounceTask = nil
            self.debounceDeadline = nil
            self.debounceReason = nil
            self.fireAutoSync(reason: reason)
        }
    }

    /// Внешнее изменение хранилища. Собственные записи синхронизации
    /// игнорируются, внешние — с дебаунсом и троттлингом.
    public func storeChanged(reason: Reason) {
        guard enabled, isStoreAvailable() else { return }
        guard !isSyncing(), suppressCount == 0 else { return }
        schedule(reason: reason)
    }

    /// Возврат в приложение / активация окна. Первая активация при запуске
    /// считается стартом и синхронизацию не запускает; дальше — троттлинг.
    public func appBecameActive(reason: Reason) {
        appActive = true
        defer { appActivationSeen = true }
        guard appActivationSeen else { return }
        schedule(reason: reason)
    }

    public func appResignedActive() {
        appActive = false
    }

    // MARK: - Доступ

    /// Начинает запрос доступа: возвращает `false`, если запрос уже идёт.
    public func beginAccessRequest() -> Bool {
        guard !accessRequesting else { return false }
        accessRequesting = true
        return true
    }

    public func endAccessRequest() {
        accessRequesting = false
    }

    public func markAccessRefused() {
        accessRefused = true
    }

    public func clearAccessRefused() {
        accessRefused = false
    }

    // MARK: - Свои записи и очередь

    /// Начинает собственную запись синхронизации: автосинк не стартует,
    /// пока счётчик больше нуля.
    public func beginSuppressing() {
        suppressCount += 1
    }

    public func endSuppressing() {
        suppressCount -= 1
    }

    /// Запоминает момент попытки: по нему считаются троттлинг и пауза ошибки.
    public func recordSyncAttempt() {
        lastSyncAttemptAt = now()
    }

    /// Выдаёт версию для новой синхронизации; старые результаты отбрасываются.
    public func nextToken() -> Int {
        token += 1
        return token
    }

    /// Ставит причину в очередь на время идущей синхронизации.
    /// Ручной запуск в очередь не попадает.
    public func enqueue(reason: Reason) {
        guard !isManual(reason) else { return }
        pendingReason = reason
    }

    /// Выполняет отложенную на время синхронизации причину, если она есть.
    public func drainPending() {
        guard let pending = pendingReason else { return }
        pendingReason = nil
        schedule(reason: pending)
    }

    /// Ручной запуск: снимает дебаунс и очередь, но не трогает состояние домена.
    public func cancelForManualSync() {
        cancelDebounce()
        pendingReason = nil
    }

    // MARK: - Наблюдение и таймер

    /// Отмечает наблюдение за хранилищем; `false` — уже наблюдаем или выключено.
    public func beginObserving() -> Bool {
        guard enabled, !isObserving else { return false }
        isObserving = true
        return true
    }

    public func endObserving() -> Bool {
        guard isObserving else { return false }
        isObserving = false
        return true
    }

    /// Запускает фоновую синхронизацию, пока приложение активно.
    public func startFallbackTimer(reason: Reason) {
        fallbackTask?.cancel()
        fallbackTask = nil
        guard enabled, isStoreAvailable() else { return }
        let generation = autoSyncGeneration
        fallbackTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval = self.fallbackInterval
                guard interval > 0, self.autoSyncGeneration == generation else { return }
                let sleep = self.sleep
                await sleep(interval)
                guard !Task.isCancelled, self.autoSyncGeneration == generation else { return }
                if self.appActive {
                    self.schedule(reason: reason)
                }
            }
        }
    }

    // MARK: - Остановка и сброс

    /// Останавливает автосинхронизацию: триггеры выключаются навсегда,
    /// таймеры отменяются, очередь сбрасывается.
    public func stop() {
        enabled = false
        autoSyncGeneration += 1
        cancelDebounce()
        pendingReason = nil
        fallbackTask?.cancel()
        fallbackTask = nil
    }

    /// Подключение нового хранилища: сбрасывает дебаунс, очередь и отказ доступа.
    public func resetForNewStore() {
        cancelDebounce()
        pendingReason = nil
        accessRefused = false
        autoSyncGeneration += 1
    }

    // MARK: - Внутреннее

    private func isManual(_ reason: Reason) -> Bool {
        classify(reason) == .manual
    }

    private func debounceInterval(for kind: Trigger) -> TimeInterval {
        switch kind {
        case .local: return localDebounce
        case .storeChange: return storeChangeDebounce
        case .throttled, .manual: return 0
        }
    }

    private func cancelDebounce() {
        debounceTask?.cancel()
        debounceTask = nil
        debounceDeadline = nil
        debounceReason = nil
        debounceGeneration += 1
    }

    private func fireAutoSync(reason: Reason) {
        guard enabled, isStoreAvailable() else { return }
        if isSyncing() {
            if !isManual(reason) {
                pendingReason = reason
            }
            return
        }
        let kind = classify(reason)
        guard kind == .manual || isAccessGranted() else { return }
        let moment = now()
        if kind != .manual, isFailed(),
           let last = lastSyncAttemptAt,
           moment.timeIntervalSince(last) < failureThrottle {
            return
        }
        if kind == .storeChange || kind == .throttled,
           let last = lastSyncAttemptAt,
           moment.timeIntervalSince(last) < minAutoInterval {
            return
        }
        perform(reason)
    }
}
