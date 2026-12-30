import Foundation

extension AvedoModel {
    // MARK: - Подключение хранилища

    /// Подключает хранилище «Напоминаний». Само по себе ничего не читает и
    /// доступ EventKit не запрашивает: автосинхронизация ждёт триггеров,
    /// а системный запрос доступа бывает только при входе в «Задачи» или
    /// при ручном `syncReminders()`.
    public func use(_ reminders: any RemindersStoring) {
        if let existing = remindersStore, remindersDriver.isObserving {
            existing.stopObservingStoreChanges()
            _ = remindersDriver.endObserving()
        }
        remindersDriver.resetForNewStore()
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
        guard !remindersDriver.accessRequesting else { return }
        switch store.accessState {
        case .granted:
            remindersDriver.clearAccessRefused()
            scheduleRemindersSync(reason: .tasksSection)
        case .notDetermined:
            guard !remindersDriver.accessRefused else {
                showRemindersDeniedState()
                return
            }
            _ = remindersDriver.beginAccessRequest()
            let requested = store
            requested.requestAccess { [weak self] granted in
                guard let self else { return }
                self.remindersDriver.endAccessRequest()
                guard self.remindersStore === requested else { return }
                if granted {
                    self.remindersDriver.clearAccessRefused()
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
    public func scheduleRemindersSync(reason: RemindersSyncReason) {
        remindersDriver.schedule(reason: reason)
    }

    /// Внешнее изменение в «Напоминаниях» (EKEventStoreChanged).
    /// Собственные записи синхронизации игнорируются, внешние — с дебаунсом
    /// и троттлингом, только при уже выданном доступе.
    public func notifyRemindersStoreChanged() {
        remindersDriver.storeChanged(reason: .storeChanged)
    }

    /// Возврат в приложение / активация окна. Первая активация при запуске
    /// считается стартом и синхронизацию не запускает; дальше — троттлинг.
    public func notifyRemindersAppBecameActive() {
        remindersDriver.appBecameActive(reason: .appActivated)
    }

    public func notifyRemindersAppResignedActive() {
        remindersDriver.appResignedActive()
    }

    /// Останавливает автосинхронизацию: отменяет таймеры, отписывает
    /// наблюдение за хранилищем и выключает триггеры. Ручной `syncReminders()`
    /// остаётся доступен.
    public func stopRemindersAutoSync() {
        remindersDriver.stop()
        if remindersDriver.isObserving, let store = remindersStore {
            store.stopObservingStoreChanges()
            _ = remindersDriver.endObserving()
        }
    }

    // MARK: - Ручная синхронизация (fallback / retry)

    /// Явная двусторонняя синхронизация задач Avedo со списком «Avedo»
    /// в «Напоминаниях». Работает всегда, в том числе при выключенной
    /// автосинхронизации, и может запросить доступ (ручной retry).
    public func syncReminders() {
        guard !remindersSyncing else { return }
        remindersDriver.cancelForManualSync()
        performRemindersSync(reason: .manual)
    }

    // MARK: - Внутренняя машина синхронизации

    private static let remindersDeniedNotice = "Нет доступа к «Напоминаниям». Разрешите столу доступ в «Настройках» → «Конфиденциальность и безопасность» → «Напоминания» и повторите синхронизацию."

    /// Собирает драйвер автосинхронизации для «Напоминаний».
    func makeRemindersSyncDriver() -> IntegrationSyncDriver<RemindersSyncReason> {
        IntegrationSyncDriver(
            classify: { reason in
                switch reason {
                case .localChange: return .local
                case .storeChanged: return .storeChange
                case .tasksSection, .appActivated, .fallbackTimer: return .throttled
                case .manual: return .manual
                }
            },
            isStoreAvailable: { [weak self] in self?.remindersStore != nil },
            isAccessGranted: { [weak self] in self?.remindersStore?.accessState == .granted },
            isSyncing: { [weak self] in self?.remindersSyncing ?? false },
            isFailed: { [weak self] in
                guard let self else { return false }
                if case .failed = self.remindersStatus { return true }
                return false
            },
            perform: { [weak self] reason in
                self?.performRemindersSync(reason: reason)
            }
        )
    }

    private func startRemindersObservingIfNeeded() {
        guard let store = remindersStore else { return }
        guard remindersDriver.beginObserving() else { return }
        store.startObservingStoreChanges { [weak self] in
            self?.notifyRemindersStoreChanged()
        }
    }

    private func startRemindersFallbackTimerIfNeeded() {
        remindersDriver.startFallbackTimer(reason: .fallbackTimer)
    }

    private func showRemindersDeniedState() {
        remindersSyncing = false
        remindersDriver.markAccessRefused()
        remindersStatus = .denied
        remindersNotice = Self.remindersDeniedNotice
    }

    private func drainRemindersPendingSync() {
        remindersDriver.drainPending()
    }

    private func performRemindersSync(reason: RemindersSyncReason) {
        guard !remindersSyncing else {
            remindersDriver.enqueue(reason: reason)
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
        remindersDriver.recordSyncAttempt()
        remindersSyncing = true
        remindersStatus = .syncing
        remindersNotice = nil
        let token = remindersDriver.nextToken()
        let hint = mapping.listIdentifier.isEmpty ? nil : mapping.listIdentifier
        store.loadList(
            named: RemindersMapping.defaultListTitle,
            identifier: hint
        ) { [weak self] result in
            guard let self, self.remindersDriver.token == token else { return }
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
                self.remindersDriver.clearAccessRefused()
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
            model.remindersDriver.beginSuppressing()
            model.cards = nextCards
            model.persist()
            model.remindersDriver.endSuppressing()
            model.isUndoing = wasUndoing
        }

        func finish() {
            guard model.remindersDriver.token == token else { return }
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

        func run(_ start: Int) {
            var index = start
            while index < plan.actions.count {
                switch plan.actions[index] {
                case .applyToCard(let change):
                    if let position = nextCards.firstIndex(where: { $0.id == change.cardID }) {
                        nextCards[position].applyRemindersChange(change, today: today)
                        outcome.updatedCards += 1
                    }
                    index += 1
                case .createCard(let created):
                    nextCards.append(created.card)
                    outcome.createdCards += 1
                    index += 1
                case .updateReminder(let cardID, let reminder):
                    var synchronous = true
                    var nextIndex: Int?
                    store.update(reminder) { ok in
                        if ok {
                            outcome.updatedReminders += 1
                        } else {
                            failedCardIDs.insert(cardID)
                            failures += 1
                        }
                        if synchronous {
                            nextIndex = index + 1
                        } else {
                            run(index + 1)
                        }
                    }
                    synchronous = false
                    guard let nextIndex else { return }
                    index = nextIndex
                case .createReminder(let cardID, let reminder, let isRecreate):
                    var synchronous = true
                    var nextIndex: Int?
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
                        if synchronous {
                            nextIndex = index + 1
                        } else {
                            run(index + 1)
                        }
                    }
                    synchronous = false
                    guard let nextIndex else { return }
                    index = nextIndex
                case .removeReminder(let cardID, let identifier):
                    var synchronous = true
                    var nextIndex: Int?
                    store.remove(identifier: identifier, inList: snapshot.listIdentifier) { ok in
                        if ok {
                            outcome.removedReminders += 1
                        } else {
                            failedCardIDs.insert(cardID)
                            failures += 1
                        }
                        if synchronous {
                            nextIndex = index + 1
                        } else {
                            run(index + 1)
                        }
                    }
                    synchronous = false
                    guard let nextIndex else { return }
                    index = nextIndex
                }
            }
            finish()
        }

        run(0)
    }
}
