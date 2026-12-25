import Foundation

extension DeskModel {
    // MARK: - Подключение хранилища

    /// Подключает хранилище «Напоминаний». Само по себе ничего не читает и
    /// доступ EventKit не запрашивает: автосинхронизация ждёт триггеров,
    /// а системный запрос доступа бывает только при входе в «Задачи» или
    /// при ручном `syncReminders()`.
    public func use(_ reminders: any RemindersStoring) {
        if let existing = remindersStore, remindersObservingStore {
            existing.stopObservingStoreChanges()
            remindersObservingStore = false
        }
        cancelRemindersDebounce()
        remindersPendingAutoSyncReason = nil
        remindersAccessRefused = false
        remindersAutoSyncGeneration += 1
        remindersStore = reminders
        remindersListInfoLoaded = false
        startRemindersObservingIfNeeded()
        startRemindersFallbackTimerIfNeeded()
    }

    public var remindersHasStore: Bool { remindersStore != nil }

    /// Признак локального списка для «Настроек»: последний снимок важнее
    /// сохранённого маппинга. Файлы читаются через модель, не из вида,
    /// и только когда они действительно нужны — при открытии настроек.
    public func loadRemindersListInfoIfNeeded() {
        guard !remindersListInfoLoaded else { return }
        remindersListInfoLoaded = true
        if let snapshot = remindersSnapshot {
            remindersListIsLocal = snapshot.sourceIsLocal
        } else {
            remindersListIsLocal = RemindersMapping.load(from: remindersMapFile).listIsLocal
        }
    }

    public var remindersMapFile: URL? {
        if let remindersMapFileURL { return remindersMapFileURL }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent(RemindersMapping.fileName)
    }

    public func loadRemindersMapping() -> RemindersMapping {
        RemindersMapping.load(from: remindersMapFile)
    }

    public func saveRemindersMapping(_ mapping: RemindersMapping) {
        mapping.save(to: remindersMapFile)
    }

    // MARK: - Триггеры автосинхронизации

    /// Вход в раздел «Задачи»: при первом входе спрашивает полный доступ
    /// (системный диалог один раз), после доступа запускает синхронизацию.
    /// Отказ даёт статус `.denied` и сообщение, повторно диалог не открывается.
    public func requestRemindersAccessIfNeeded() {
        guard remindersAutoSyncEnabled, let store = remindersStore else { return }
        guard !remindersAccessRequesting else { return }
        switch store.accessState {
        case .granted:
            remindersAccessRefused = false
            scheduleRemindersSync(reason: .tasksSection)
        case .notDetermined:
            guard !remindersAccessRefused else {
                showRemindersDeniedState()
                return
            }
            remindersAccessRequesting = true
            let requested = store
            requested.requestAccess { [weak self] granted in
                guard let self else { return }
                self.remindersAccessRequesting = false
                guard self.remindersStore === requested else { return }
                if granted {
                    self.remindersAccessRefused = false
                    self.scheduleRemindersSync(reason: .tasksSection)
                } else {
                    self.showRemindersDeniedState()
                }
            }
        case .denied:
            showRemindersDeniedState()
        }
    }

    /// Планирует синхронизацию по триггеру с дебаунсом и троттлингом.
    /// Не запускает системный запрос доступа: без уже выданного доступа
    /// автотриггеры (кроме входа в «Задачи») молчат.
    public func scheduleRemindersSync(reason: RemindersSyncReason) {
        guard remindersAutoSyncEnabled, let store = remindersStore else { return }
        if remindersSyncing {
            if reason != .manual {
                remindersPendingAutoSyncReason = reason
            }
            return
        }
        switch reason {
        case .localChange, .storeChanged, .appActivated, .fallbackTimer, .tasksSection:
            guard store.accessState == .granted else { return }
        case .manual:
            break
        }
        let now = remindersNow()
        if reason != .manual, case .failed = remindersStatus,
           let last = remindersLastSyncAttemptAt,
           now.timeIntervalSince(last) < remindersFailureThrottle {
            return
        }
        switch reason {
        case .storeChanged, .appActivated, .fallbackTimer, .tasksSection:
            if let last = remindersLastSyncAttemptAt,
               now.timeIntervalSince(last) < remindersMinAutoInterval {
                return
            }
        case .localChange, .manual:
            break
        }
        let delay = remindersDebounceInterval(for: reason)
        guard delay > 0 else {
            cancelRemindersDebounce()
            performRemindersSync(reason: reason)
            return
        }
        cancelRemindersDebounce()
        let generation = remindersDebounceGeneration
        remindersDebounceDeadline = now.addingTimeInterval(delay)
        remindersDebounceReason = reason
        remindersDebounceTask = Task { @MainActor [weak self] in
            guard let sleep = self?.remindersSleep else { return }
            await sleep(delay)
            guard !Task.isCancelled, let self, self.remindersDebounceGeneration == generation else { return }
            self.remindersDebounceTask = nil
            self.remindersDebounceDeadline = nil
            self.remindersDebounceReason = nil
            self.fireRemindersAutoSync(reason: reason)
        }
    }

    /// Внешнее изменение в «Напоминаниях» (EKEventStoreChanged).
    /// Собственные записи синхронизации игнорируются, внешние — с дебаунсом
    /// и троттлингом, только при уже выданном доступе.
    public func notifyRemindersStoreChanged() {
        guard remindersAutoSyncEnabled, remindersHasStore else { return }
        guard !remindersSyncing, remindersSuppressAutoSync == 0 else { return }
        scheduleRemindersSync(reason: .storeChanged)
    }

    /// Возврат в приложение / активация окна. Первая активация при запуске
    /// считается стартом и синхронизацию не запускает; дальше — троттлинг.
    public func notifyRemindersAppBecameActive() {
        remindersAppActive = true
        defer { remindersAppActivationSeen = true }
        guard remindersAppActivationSeen else { return }
        scheduleRemindersSync(reason: .appActivated)
    }

    public func notifyRemindersAppResignedActive() {
        remindersAppActive = false
    }

    /// Останавливает автосинхронизацию: отменяет таймеры, отписывает
    /// наблюдение за хранилищем и выключает триггеры. Ручной `syncReminders()`
    /// остаётся доступен.
    public func stopRemindersAutoSync() {
        remindersAutoSyncEnabled = false
        remindersAutoSyncGeneration += 1
        cancelRemindersDebounce()
        remindersPendingAutoSyncReason = nil
        remindersFallbackTask?.cancel()
        remindersFallbackTask = nil
        if remindersObservingStore, let store = remindersStore {
            store.stopObservingStoreChanges()
            remindersObservingStore = false
        }
    }

    // MARK: - Ручная синхронизация (fallback / retry)

    /// Явная двусторонняя синхронизация задач Avedo со списком «Avedo»
    /// в «Напоминаниях». Работает всегда, в том числе при выключенной
    /// автосинхронизации, и может запросить доступ (ручной retry).
    public func syncReminders() {
        guard !remindersSyncing else { return }
        cancelRemindersDebounce()
        remindersPendingAutoSyncReason = nil
        performRemindersSync(reason: .manual)
    }

    // MARK: - Внутренняя машина синхронизации

    private static let remindersDeniedNotice = "Нет доступа к «Напоминаниям». Разрешите столу доступ в «Настройках» → «Конфиденциальность и безопасность» → «Напоминания» и повторите синхронизацию."

    private func remindersDebounceInterval(for reason: RemindersSyncReason) -> TimeInterval {
        switch reason {
        case .localChange: return remindersLocalDebounce
        case .storeChanged: return remindersStoreChangeDebounce
        case .tasksSection, .appActivated, .fallbackTimer, .manual: return 0
        }
    }

    private func cancelRemindersDebounce() {
        remindersDebounceTask?.cancel()
        remindersDebounceTask = nil
        remindersDebounceDeadline = nil
        remindersDebounceReason = nil
        remindersDebounceGeneration += 1
    }

    private func startRemindersObservingIfNeeded() {
        guard remindersAutoSyncEnabled, !remindersObservingStore, let store = remindersStore else { return }
        remindersObservingStore = true
        store.startObservingStoreChanges { [weak self] in
            self?.notifyRemindersStoreChanged()
        }
    }

    private func startRemindersFallbackTimerIfNeeded() {
        remindersFallbackTask?.cancel()
        remindersFallbackTask = nil
        guard remindersAutoSyncEnabled, remindersStore != nil else { return }
        let generation = remindersAutoSyncGeneration
        remindersFallbackTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.remindersFallbackInterval,
                      interval > 0,
                      self?.remindersAutoSyncGeneration == generation else { return }
                let sleep = self?.remindersSleep ?? { _ in }
                await sleep(interval)
                guard !Task.isCancelled, let self, self.remindersAutoSyncGeneration == generation else { return }
                if self.remindersAppActive {
                    self.scheduleRemindersSync(reason: .fallbackTimer)
                }
            }
        }
    }

    private func fireRemindersAutoSync(reason: RemindersSyncReason) {
        guard remindersAutoSyncEnabled, let store = remindersStore else { return }
        if remindersSyncing {
            if reason != .manual {
                remindersPendingAutoSyncReason = reason
            }
            return
        }
        guard reason == .manual || store.accessState == .granted else { return }
        let now = remindersNow()
        if reason != .manual, case .failed = remindersStatus,
           let last = remindersLastSyncAttemptAt,
           now.timeIntervalSince(last) < remindersFailureThrottle {
            return
        }
        switch reason {
        case .storeChanged, .appActivated, .fallbackTimer, .tasksSection:
            if let last = remindersLastSyncAttemptAt,
               now.timeIntervalSince(last) < remindersMinAutoInterval {
                return
            }
        case .localChange, .manual:
            break
        }
        performRemindersSync(reason: reason)
    }

    private func showRemindersDeniedState() {
        remindersSyncing = false
        remindersAccessRefused = true
        remindersStatus = .denied
        remindersNotice = Self.remindersDeniedNotice
    }

    private func drainRemindersPendingSync() {
        guard let pending = remindersPendingAutoSyncReason else { return }
        remindersPendingAutoSyncReason = nil
        scheduleRemindersSync(reason: pending)
    }

    private func performRemindersSync(reason: RemindersSyncReason) {
        guard !remindersSyncing else {
            if reason != .manual {
                remindersPendingAutoSyncReason = reason
            }
            return
        }
        let mapURL = remindersMapFile
        let mapping = RemindersMapping.load(from: mapURL)
        guard let store = remindersStore else {
            let message = "Напоминания не подключены."
            remindersStatus = .failed(message)
            remindersNotice = message
            remindersSyncing = false
            return
        }
        remindersLastSyncAttemptAt = remindersNow()
        remindersSyncing = true
        remindersStatus = .syncing
        remindersNotice = nil
        remindersToken += 1
        let token = remindersToken
        let hint = mapping.listIdentifier.isEmpty ? nil : mapping.listIdentifier
        store.loadList(
            named: RemindersMapping.defaultListTitle,
            identifier: hint
        ) { [weak self] result in
            guard let self, self.remindersToken == token else { return }
            switch result {
            case .denied:
                self.showRemindersDeniedState()
                self.drainRemindersPendingSync()
            case .failed(let message):
                self.remindersSyncing = false
                self.remindersStatus = .failed(message)
                self.remindersNotice = "Не удалось прочитать «Напоминания»: \(message)"
                self.drainRemindersPendingSync()
            case .loaded(let snapshot):
                self.remindersAccessRefused = false
                // Снимок уже прочитан синхронизацией: статистика берёт его как есть.
                self.remindersSnapshot = snapshot
                self.runRemindersSync(
                    store: store,
                    snapshot: snapshot,
                    initial: mapping,
                    mapURL: mapURL,
                    token: token
                )
            }
        }
    }

    private func runRemindersSync(
        store: any RemindersStoring,
        snapshot: RemindersListSnapshot,
        initial: RemindersMapping,
        mapURL: URL?,
        token: Int
    ) {
        let model = self
        let today = localDay()
        let now = Date()
        let plan = RemindersSync.plan(
            cards: cards,
            mapping: initial,
            list: snapshot,
            today: today,
            now: now
        )

        var nextCards = cards
        var failedCardIDs: Set<String> = []
        var createdIdentifiers: [String: String] = [:]
        var failures = 0
        var outcome = RemindersSyncOutcome()
        outcome.conflicts = plan.conflicts.count

        func persistCards() {
            guard nextCards != model.cards else { return }
            // Синхронизация меняет карточки пачкой и не кладёт снимок в отмену:
            // отмена карточек без отмены напоминаний вернулась бы следующим sync.
            // Своя правка карточек не должна запускать новый автосинк.
            let wasUndoing = model.isUndoing
            model.isUndoing = true
            model.remindersSuppressAutoSync += 1
            model.cards = nextCards
            model.persist()
            model.remindersSuppressAutoSync -= 1
            model.isUndoing = wasUndoing
        }

        func finish() {
            guard model.remindersToken == token else { return }
            persistCards()

            var mapping = initial
            mapping.version = RemindersMapping.currentVersion
            if !snapshot.listIdentifier.isEmpty {
                mapping.listIdentifier = snapshot.listIdentifier
            }
            if !snapshot.listTitle.isEmpty {
                mapping.listTitle = snapshot.listTitle
            }
            if !snapshot.calendarIdentifier.isEmpty {
                mapping.calendarIdentifier = snapshot.calendarIdentifier
            }
            mapping.listIsLocal = snapshot.sourceIsLocal
            model.remindersListIsLocal = snapshot.sourceIsLocal
            model.remindersListInfoLoaded = true
            for (cardID, var entry) in plan.entries where !failedCardIDs.contains(cardID) {
                if entry.reminderIdentifier.isEmpty {
                    guard let identifier = createdIdentifiers[cardID], !identifier.isEmpty else { continue }
                    entry.reminderIdentifier = identifier
                }
                mapping.entries[cardID] = entry
            }
            for cardID in plan.dropCardIDs where !failedCardIDs.contains(cardID) {
                mapping.entries.removeValue(forKey: cardID)
            }
            let nextMapping = mapping.normalized()
            if nextMapping != initial {
                nextMapping.save(to: mapURL)
            }

            outcome.failures = failures
            model.remindersOutcome = outcome
            let summary = outcome.summary
            if failures > 0 {
                let message = summary + " Часть изменений не записалась — повторите синхронизацию."
                model.remindersStatus = .failed(message)
                model.remindersNotice = message
            } else {
                model.remindersStatus = .synced(Date())
                model.remindersNotice = summary
            }
            model.remindersSyncing = false
            model.drainRemindersPendingSync()
        }

        func run(_ index: Int) {
            guard index < plan.actions.count else {
                finish()
                return
            }
            switch plan.actions[index] {
            case .applyToCard(let change):
                if let position = nextCards.firstIndex(where: { $0.id == change.cardID }) {
                    nextCards[position].applyRemindersChange(change, today: today)
                    outcome.updatedCards += 1
                }
                run(index + 1)
            case .createCard(let created):
                nextCards.append(created.card)
                outcome.createdCards += 1
                run(index + 1)
            case .updateReminder(let cardID, let reminder):
                store.update(reminder) { ok in
                    if ok {
                        outcome.updatedReminders += 1
                    } else {
                        failedCardIDs.insert(cardID)
                        failures += 1
                    }
                    run(index + 1)
                }
            case .createReminder(let cardID, let reminder, let isRecreate):
                store.create(reminder, inList: snapshot.listIdentifier) { created in
                    if let created, !created.identifier.isEmpty {
                        createdIdentifiers[cardID] = created.identifier
                        if isRecreate {
                            outcome.recreatedReminders += 1
                        } else {
                            outcome.createdReminders += 1
                        }
                    } else {
                        failedCardIDs.insert(cardID)
                        failures += 1
                    }
                    run(index + 1)
                }
            case .removeReminder(let cardID, let identifier):
                store.remove(identifier: identifier, inList: snapshot.listIdentifier) { ok in
                    if ok {
                        outcome.removedReminders += 1
                    } else {
                        failedCardIDs.insert(cardID)
                        failures += 1
                    }
                    run(index + 1)
                }
            }
        }

        run(0)
    }
}
