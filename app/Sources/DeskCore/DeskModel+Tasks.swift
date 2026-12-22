import Foundation

extension DeskModel {
    public func open(_ id: String) {
        var leftTheScreen = false
        if place.section == .today {
            if id.hasPrefix("T-") {
                place.section = .tasks
                place.taskLayout = .board
                leftTheScreen = true
            } else if node(id) != nil {
                place.section = .tasks
                place.taskLayout = .tree
                leftTheScreen = true
            }
        }
        if leftTheScreen {
            resetScreenSelection()
        }
        place.cardID = id
        if let card = card(id) {
            taskWindowID = id
            taskWindowToken += 1
            openCorrespondence(id, card.mail.first?.id)
        }
        persistPlace()
        if leftTheScreen {
            requestRemindersAccessIfNeeded()
        }
    }

    @discardableResult
    public func createTask(from hit: ChannelHit) -> String? {
        guard hit.kind == .mail else { return nil }
        guard let title = trimmedNonEmpty(hit.title) else { return nil }
        guard let mailID = trimmedNonEmpty(hit.id) else { return nil }
        let id = nextCardID()
        cards.append(
            WorkCard(
                id: id,
                title: title,
                column: .new,
                quadrant: 4,
                mail: [TaskMail(id: mailID, title: title)]
            )
        )
        query = ""
        show(layout: .board)
        open(id)
        return id
    }

    @discardableResult
    public func bindMail(_ cardID: String, hit: ChannelHit) -> Bool {
        guard hit.kind == .mail else { return false }
        guard let mailID = trimmedNonEmpty(hit.id) else { return false }
        guard let current = card(cardID) else { return false }
        if current.mail.contains(where: { $0.id == mailID }) { return true }
        let title = hit.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return updateCard(cardID) { $0.mail.append(TaskMail(id: mailID, title: title)) }
    }

    public func removeMail(_ cardID: String, _ mailID: String) {
        updateCard(cardID) { $0.mail.removeAll { $0.id == mailID } }
    }

    public func openCorrespondence(_ cardID: String, _ mailID: String?) {
        guard let mailID else { return }
        guard let item = card(cardID)?.mail.first(where: { $0.id == mailID }) else { return }
        let section = place.section
        let openCard = place.cardID
        guard let channel else {
            channelStatus = ChannelCopy.missing
            return
        }
        Task {
            do {
                let text = try await channel.show(identifier: item.id)
                await MainActor.run {
                    guard self.taskWindowID == cardID || self.place.cardID == cardID else { return }
                    var shown = text
                    if shown.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        shown = ChannelText(id: shown.id, title: item.title, text: shown.text)
                    }
                    self.channelText = shown
                    self.place.section = section
                    self.place.cardID = openCard
                }
            } catch {
                await MainActor.run {
                    self.channelStatus = "\(ChannelCopy.failed) \(error.localizedDescription)"
                    self.place.section = section
                    self.place.cardID = openCard
                }
            }
        }
    }

    public func setDescription(_ id: String, _ text: String) {
        let stored = trimmedNonEmpty(text) == nil ? "" : text
        updateCard(id) { $0.description = stored }
    }

    public func addBranch(_ id: String, kind: TaskBranchKind, name: String) {
        guard let trimmed = trimmedNonEmpty(name) else { return }
        updateCard(id) { $0.branches.append(TaskBranch(kind: kind, name: trimmed)) }
    }

    public func removeBranch(_ id: String, at index: Int) {
        guard let current = card(id), current.branches.indices.contains(index) else { return }
        updateCard(id) { $0.branches.remove(at: index) }
    }

    public func setWho(_ id: String, _ who: String?) {
        let value = trimmedOrNil(who)
        updateCard(id) { $0.who = value }
    }

    public func setCustomer(_ id: String, _ name: String?) {
        let trimmed = trimmedOrNil(name)
        updateCard(id) { card in
            let customerIndexes = card.branches.indices.filter {
                card.branches[$0].kind == .customer
            }
            if let trimmed {
                if let first = customerIndexes.first {
                    card.branches[first] = TaskBranch(kind: .customer, name: trimmed)
                    for extra in customerIndexes.dropFirst().reversed() {
                        card.branches.remove(at: extra)
                    }
                } else {
                    card.branches.append(TaskBranch(kind: .customer, name: trimmed))
                }
            } else {
                card.branches.removeAll { $0.kind == .customer }
            }
        }
    }

    public func answer(_ id: String, _ value: String) {
        answers[id] = value
        place.cardID = id
        persist()
    }

    public func move(_ id: String, to column: WorkColumn) {
        guard card(id) != nil else { return }
        place.cardID = id
        updateCard(id) { $0.place(in: column, closedOn: localDay()) }
        if column == .done { showClosed = true }
        persist()
    }

    public func setQuadrant(_ id: String, _ quadrant: Int) {
        guard (1 ... 4).contains(quadrant) else { return }
        guard card(id) != nil else { return }
        place.cardID = id
        updateCard(id) { $0.quadrant = quadrant }
        persist()
    }

    public func toggleExpanded(_ id: String) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
        place.cardID = id
        persistPlace()
    }

    @discardableResult
    public func createTask(named rawName: String, column: WorkColumn) -> String? {
        guard let name = trimmedNonEmpty(rawName) else { return nil }
        let id = nextCardID()
        var card = WorkCard(id: id, title: name, column: column, quadrant: 4)
        if column == .done {
            card.closed = localDay()
        }
        cards.append(card)
        if column == .done { showClosed = true }
        openCreatedTask(id, layout: .board)
        return id
    }

    @discardableResult
    public func createTask(named rawName: String, quadrant: Int) -> String? {
        guard let name = trimmedNonEmpty(rawName), (1 ... 4).contains(quadrant) else { return nil }
        let id = nextCardID()
        let card = WorkCard(id: id, title: name, column: .new, quadrant: quadrant)
        cards.append(card)
        openCreatedTask(id, layout: .matrix)
        return id
    }

    public func card(_ id: String) -> WorkCard? {
        cardIndex().byID[id]
    }

    public func decision(_ id: String) -> Decision? {
        decisionIndex().byID[id]
    }

    public var embeddingChoice: EmbeddingChoice {
        EmbeddingChoice(provider: embeddingProvider, name: embeddingName)
    }

    public func boardCards(in column: WorkColumn) -> [WorkCard] {
        cardsDerived().byColumn[column] ?? []
    }

    public var visibleColumns: [WorkColumn] {
        WorkColumn.allCases.filter { $0 != .done || showClosed }
    }

    public func matrixCards(in quadrant: Int) -> [WorkCard] {
        cardsDerived().byQuadrant[quadrant] ?? []
    }

    public func todayCards() -> [WorkCard] {
        cardsDerived().today
    }

    public func todayDecisions(in group: DecisionGroup) -> [Decision] {
        decisionsDerived().byGroup[group] ?? []
    }

    public func quadrantTitle(_ id: Int) -> String {
        quadrants.first { $0.id == id }?.title ?? "Квадрант \(id)"
    }

    private func nextCardID() -> String {
        nextID(prefix: "local", taken: Set(cards.map(\.id)))
    }
}
