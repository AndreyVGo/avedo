import Foundation

extension AvedoModel {
    public static func sample() -> AvedoModel {
        let model = AvedoModel(snapshot: .sample(), store: nil)
        model.mailSendDelay = 0
        return model
    }

    public static func missingStore(arguments: [String] = []) -> AvedoModel {
        let model = launch(arguments: arguments)
        model.storageNote = "Папка файлов стола не найдена. Показан пример в памяти, он пропадёт при закрытии."
        return model
    }

    public static func opening(
        store: AvedoStoring,
        arguments: [String] = [],
        memory: (any MemoryStoring)? = nil,
        channel: (any ChannelStoring)? = nil
    ) -> AvedoModel {
        AvedoPerf.mark("store.load.begin")
        do {
            let loaded = try store.load()
            AvedoPerf.mark("store.load.end cards=\(loaded.cards.count) people=\(loaded.people.count) contracts=\(loaded.contracts.count)")
            let model = AvedoModel(snapshot: loaded, store: store, memory: memory, channel: channel)
            model.apply(arguments: arguments)
            return model
        } catch {
            let model = AvedoModel(snapshot: .empty, store: nil, memory: memory, channel: channel)
            model.storageNote = "Файлы стола не прочитаны: \(error). Числа не подставлены."
            model.apply(arguments: arguments)
            return model
        }
    }

    /// Каталог Store, если хранилище файловое. Нужен для копии и восстановления.
    public var storeDirectory: URL? {
        (store as? any StoreDirectoryProviding)?.directory
    }

    /// Останавливает запись на диск на время восстановления: старый снимок
    /// не должен затереть только что распакованные файлы.
    public func beginStoreRestore() {
        guard !storeRestoreInProgress else { return }
        storeRestoreInProgress = true
        persistSuppressed += 1
    }

    /// Возвращает запись после успешной перезагрузки или отмены восстановления.
    public func finishStoreRestore() {
        guard storeRestoreInProgress else { return }
        storeRestoreInProgress = false
        persistSuppressed -= 1
    }

    /// Перечитывает Store после восстановления. Поля и аналитика заменяются
    /// атомарно с точки зрения UI; запись и фоновые интеграции на это время
    /// подавлены. `false` — восстановленный Store не читается, нужен перезапуск.
    @discardableResult
    public func reloadFromStore() -> Bool {
        guard let store else { return false }
        let loaded: AvedoSnapshot
        do {
            loaded = try store.load()
        } catch {
            storageNote = deskLocalized("Данные восстановлены. Перезапустите Avedo.")
            return false
        }
        let analytics = store.loadAnalytics()
        let wasRestoring = storeRestoreInProgress
        storeRestoreInProgress = true
        persistSuppressed += 1
        remindersDriver.beginSuppressing()
        contactsDriver.beginSuppressing()
        defer {
            remindersDriver.endSuppressing()
            contactsDriver.endSuppressing()
            persistSuppressed -= 1
            if !wasRestoring { storeRestoreInProgress = false }
        }

        place = loaded.settings.place
        showManage = loaded.settings.showManage
        showProject = loaded.settings.showProject
        showClosed = loaded.settings.showClosed
        hiddenSections = loaded.settings.hiddenSections
        spotlightEnabled = loaded.settings.spotlightEnabled
        mcpEnabled = loaded.settings.mcpEnabled
        mcpAllowTaskWrites = loaded.settings.mcpAllowTaskWrites
        taskFields = loaded.settings.taskFields
        legacyTreeMigrated = loaded.settings.legacyTreeMigrated
        cards = loaded.cards
        decisions = loaded.decisions
        tree = loaded.tree
        people = loaded.people
        companies = loaded.companies
        contracts = loaded.contracts
        expanded = loaded.settings.expanded
        answers = loaded.answers
        commands = loaded.settings.commands
        if embeddingProvider != loaded.settings.embedding.provider {
            embeddingProvider = loaded.settings.embedding.provider
        }
        if embeddingName != loaded.settings.embedding.name {
            embeddingName = loaded.settings.embedding.name
        }
        if embeddingBaseURL != loaded.settings.embedding.baseURL {
            embeddingBaseURL = loaded.settings.embedding.baseURL
        }
        mailAccountOrder = loaded.settings.mailAccountOrder
        mailMailboxOrder = loaded.settings.mailMailboxOrder
        mailCollapsedAccounts = loaded.settings.mailCollapsedAccounts
        mailFavoriteMailboxes = loaded.settings.mailFavoriteMailboxes
        mailBlockedSenders = loaded.settings.mailBlockedSenders
        analyticsReports = analytics.reports
        analyticsCharts = analytics.charts
        analyticsDashboards = analytics.dashboards
        analyticsSelectedReportID = analytics.selectedReport
        analyticsSelectedDashboardID = analytics.selectedDashboard
        analyticsExtras = analytics.extras
        lastSaved = loaded
        clearSemanticSearchCache()
        undoStack.removeAll()
        undoSeriesKey = nil
        undoSeriesTime = nil
        isUndoing = false
        undoGroupDepth = 0
        undoGroupRecorded = false
        canUndo = false
        globalSearchPreparedCache.reset()
        storageNote = nil
        return true
    }

    public var snapshot: AvedoSnapshot {
        AvedoSnapshot(
            cards: cards,
            decisions: decisions,
            answers: answers,
            tree: tree,
            settings: AvedoSettings(
                showManage: showManage,
                showProject: showProject,
                showClosed: showClosed,
                place: place,
                expanded: expanded,
                commands: commands,
                embedding: embeddingChoice,
                mailAccountOrder: mailAccountOrder,
                mailMailboxOrder: mailMailboxOrder,
                mailCollapsedAccounts: mailCollapsedAccounts,
                mailFavoriteMailboxes: mailFavoriteMailboxes,
                mailBlockedSenders: mailBlockedSenders,
                hiddenSections: hiddenSections,
                taskFields: taskFields,
                legacyTreeMigrated: legacyTreeMigrated,
                spotlightEnabled: spotlightEnabled,
                mcpEnabled: mcpEnabled,
                mcpAllowTaskWrites: mcpAllowTaskWrites
            ),
            people: people,
            companies: companies,
            contracts: contracts
        )
    }

    public static func launch(arguments: [String] = Array(CommandLine.arguments.dropFirst())) -> AvedoModel {
        let model = sample()
        model.apply(arguments: arguments)
        return model
    }

    public func apply(arguments: [String]) {
        var index = 0
        while index < arguments.count {
            let key = arguments[index]
            let value = index + 1 < arguments.count ? arguments[index + 1] : nil
            switch key {
            case "--section":
                if let value, let section = Section(rawValue: value) {
                    place.section = section
                }
                index += 2
            case "--layout":
                if let value, let layout = TaskLayout(rawValue: value) {
                    place.taskLayout = layout
                    place.section = .tasks
                }
                index += 2
            case "--card":
                if let value {
                    place.cardID = value
                }
                index += 2
            default:
                index += 1
            }
        }
        persistPlace()
    }

    /// Навигация и настройки меняют только `place`/settings: пишем один
    /// settings.json, не пересобирая карточки, решения и справочники.
    /// Если вместе с ними изменились данные, откатываемся к полному persist().
    func persistPlace() {
        guard ready, persistSuppressed == 0 else { return }
        let next = snapshot
        guard next != lastSaved else { return }
        guard let saved = lastSaved, Self.sameContent(next, saved) else {
            persist()
            return
        }
        guard let store else {
            lastSaved = next
            return
        }
        do {
            try store.saveSettings(next.settings)
            lastSaved = next
            if storageNote != nil { storageNote = nil }
        } catch {
            storageNote = "Не записалось: \(error)"
        }
    }

    func persist() {
        persist(undoKey: nil)
    }

    /// Запись снимка. `undoKey` — ключ автосохранения формы (`person:<id>` и
    /// т.п.): последовательные записи одного ключа в окне `undoCoalesceWindow`
    /// схлопываются в один шаг `⌘Z`, сохраняя состояние до начала серии.
    /// Ручные действия идут без ключа и не схлопываются.
    func persist(undoKey: String?) {
        guard ready, persistSuppressed == 0 else { return }
        let next = snapshot
        guard next != lastSaved else { return }
        if !isUndoing, let previous = lastSaved {
            rememberUndo(previous: previous, next: next, undoKey: undoKey)
        }
        guard let store else {
            lastSaved = next
            return
        }
        do {
            try store.save(next)
            lastSaved = next
            if storageNote != nil { storageNote = nil }
        } catch {
            storageNote = "Не записалось: \(error)"
        }
    }

    private static let undoLimit = 50

    private static func sameContent(_ lhs: AvedoSnapshot, _ rhs: AvedoSnapshot) -> Bool {
        lhs.cards == rhs.cards
            && lhs.decisions == rhs.decisions
            && lhs.tree == rhs.tree
            && lhs.people == rhs.people
            && lhs.companies == rhs.companies
            && lhs.contracts == rhs.contracts
            && lhs.answers == rhs.answers
    }

    private func rememberUndo(previous: AvedoSnapshot, next: AvedoSnapshot, undoKey: String?) {
        guard previous.cards != next.cards
            || previous.decisions != next.decisions
            || previous.tree != next.tree
            || previous.people != next.people
            || previous.companies != next.companies
            || previous.contracts != next.contracts
            || previous.answers != next.answers
        else { return }
        if undoGroupDepth > 0 {
            guard !undoGroupRecorded else { return }
            undoGroupRecorded = true
            appendUndo(previous)
            undoSeriesKey = nil
            undoSeriesTime = nil
            return
        }
        let now = undoNow()
        if let undoKey,
           undoSeriesKey == undoKey,
           let last = undoSeriesTime,
           now.timeIntervalSince(last) <= undoCoalesceWindow {
            undoSeriesTime = now
            canUndo = true
            return
        }
        appendUndo(previous)
        undoSeriesKey = undoKey
        undoSeriesTime = undoKey == nil ? nil : now
    }

    private func appendUndo(_ previous: AvedoSnapshot) {
        undoStack.append(previous)
        if undoStack.count > Self.undoLimit {
            undoStack.removeFirst(undoStack.count - Self.undoLimit)
        }
        canUndo = true
    }

    public func undo() {
        guard let entry = undoStack.popLast() else { return }
        undoSeriesKey = nil
        undoSeriesTime = nil
        isUndoing = true
        if cards != entry.cards { cards = entry.cards }
        if decisions != entry.decisions { decisions = entry.decisions }
        if tree != entry.tree { tree = entry.tree }
        if people != entry.people { people = entry.people }
        if companies != entry.companies { companies = entry.companies }
        if contracts != entry.contracts { contracts = entry.contracts }
        if answers != entry.answers { answers = entry.answers }
        persist()
        isUndoing = false
        canUndo = !undoStack.isEmpty
    }

    func undoGroup(_ body: () -> Void) {
        if undoGroupDepth == 0 { undoGroupRecorded = false }
        undoGroupDepth += 1
        body()
        undoGroupDepth -= 1
        if undoGroupDepth == 0 { undoGroupRecorded = false }
    }
}
