import Foundation

extension DeskModel {
    public static func sample() -> DeskModel {
        let model = DeskModel(snapshot: .sample(), store: nil)
        model.mailSendDelay = 0
        return model
    }

    public static func missingStore(arguments: [String] = []) -> DeskModel {
        let model = launch(arguments: arguments)
        model.storageNote = "Папка файлов стола не найдена. Показан пример в памяти, он пропадёт при закрытии."
        return model
    }

    public static func opening(
        store: DeskStoring,
        arguments: [String] = [],
        memory: (any MemoryStoring)? = nil,
        channel: (any ChannelStoring)? = nil
    ) -> DeskModel {
        do {
            let loaded = try store.load()
            let model = DeskModel(snapshot: loaded, store: store, memory: memory, channel: channel)
            model.apply(arguments: arguments)
            return model
        } catch {
            let model = DeskModel(snapshot: .empty, store: nil, memory: memory, channel: channel)
            model.storageNote = "Файлы стола не прочитаны: \(error). Числа не подставлены."
            model.apply(arguments: arguments)
            return model
        }
    }

    public var snapshot: DeskSnapshot {
        DeskSnapshot(
            cards: cards,
            decisions: decisions,
            answers: answers,
            tree: tree,
            rates: Rates(hours: hours, client: clientRate, internalRate: internalRate),
            settings: DeskSettings(
                showManage: showManage,
                showProject: showProject,
                showMoney: showMoneySection,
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
                taskFields: taskFields
            ),
            people: people,
            companies: companies,
            contracts: contracts
        )
    }

    public static func launch(arguments: [String] = Array(CommandLine.arguments.dropFirst())) -> DeskModel {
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
        guard ready, persistSuppressed == 0 else { return }
        let next = snapshot
        guard next != lastSaved else { return }
        if !isUndoing, let previous = lastSaved {
            rememberUndo(previous: previous, next: next)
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

    private static func sameContent(_ lhs: DeskSnapshot, _ rhs: DeskSnapshot) -> Bool {
        lhs.cards == rhs.cards
            && lhs.decisions == rhs.decisions
            && lhs.tree == rhs.tree
            && lhs.people == rhs.people
            && lhs.companies == rhs.companies
            && lhs.contracts == rhs.contracts
            && lhs.answers == rhs.answers
            && lhs.rates == rhs.rates
    }

    private func rememberUndo(previous: DeskSnapshot, next: DeskSnapshot) {
        guard previous.cards != next.cards
            || previous.decisions != next.decisions
            || previous.tree != next.tree
            || previous.people != next.people
            || previous.companies != next.companies
            || previous.contracts != next.contracts
            || previous.answers != next.answers
            || previous.rates != next.rates
        else { return }
        if undoGroupDepth > 0 {
            guard !undoGroupRecorded else { return }
            undoGroupRecorded = true
        }
        undoStack.append(previous)
        if undoStack.count > Self.undoLimit {
            undoStack.removeFirst(undoStack.count - Self.undoLimit)
        }
        canUndo = true
    }

    public func undo() {
        guard let entry = undoStack.popLast() else { return }
        isUndoing = true
        if cards != entry.cards { cards = entry.cards }
        if decisions != entry.decisions { decisions = entry.decisions }
        if tree != entry.tree { tree = entry.tree }
        if people != entry.people { people = entry.people }
        if companies != entry.companies { companies = entry.companies }
        if contracts != entry.contracts { contracts = entry.contracts }
        if answers != entry.answers { answers = entry.answers }
        if hours != entry.rates.hours { hours = entry.rates.hours }
        if clientRate != entry.rates.client { clientRate = entry.rates.client }
        if internalRate != entry.rates.internalRate { internalRate = entry.rates.internalRate }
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
