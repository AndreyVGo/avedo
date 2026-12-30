import Foundation

/// Лимиты полей задачи, общие для UI и MCP.
public enum TaskLimits {
    public static let titleMaxLength = 200
    public static let descriptionMaxLength = 10000
    public static let commentMaxLength = 4000
}

extension AvedoModel {
    public func open(_ id: String) {
        var leftTheScreen = false
        if place.section == .today {
            if card(id) != nil {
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

    /// Переименование задачи: пустое и слишком длинное название отклоняется.
    /// Одна запись в Store и один шаг отмены.
    @discardableResult
    public func setTitle(_ id: String, _ rawTitle: String) -> Bool {
        guard let title = trimmedNonEmpty(rawTitle),
              title.count <= TaskLimits.titleMaxLength,
              let current = card(id) else { return false }
        if current.title == title { return true }
        updateCard(id) { $0.title = title }
        return true
    }

    /// Создаёт задачу без перехода в раздел и без открытия окна задачи:
    /// для MCP и импорта. Меняет только `cards` и пишет Store один раз.
    @discardableResult
    public func createTask(
        title rawTitle: String,
        description rawDescription: String = "",
        column: WorkColumn = .new,
        quadrant: Int = 4,
        parentID: String? = nil,
        who: String? = nil
    ) -> String? {
        guard let title = trimmedNonEmpty(rawTitle),
              title.count <= TaskLimits.titleMaxLength,
              rawDescription.count <= TaskLimits.descriptionMaxLength,
              (1 ... 4).contains(quadrant) else { return nil }
        let parent = trimmedOrNil(parentID)
        if let parent, card(parent) == nil { return nil }
        let id = nextCardID()
        let storedDescription = trimmedNonEmpty(rawDescription) == nil ? "" : rawDescription
        var card = WorkCard(
            id: id,
            title: title,
            column: column,
            quadrant: quadrant,
            parentID: parent,
            who: trimmedOrNil(who),
            description: storedDescription
        )
        if column == .done {
            card.closed = localDay()
        }
        cards.append(card)
        persist()
        return id
    }

    /// Добавляет комментарий в ленту задачи. Пустой и слишком длинный текст
    /// отклоняется. Счётчик `comments` растёт вместе с лентой, а запись в Store
    /// идёт одним шагом отмены.
    @discardableResult
    public func addTaskComment(
        _ id: String,
        text rawText: String,
        author: String? = nil,
        date: Date = Date()
    ) -> Bool {
        guard let text = trimmedNonEmpty(rawText),
              text.count <= TaskLimits.commentMaxLength,
              let current = card(id) else { return false }
        let authorName = trimmedNonEmpty(author ?? "") ?? deskLocalized("Вы")
        let comment = TaskComment(
            id: nextID(prefix: "C", taken: Set(current.commentEntries.map(\.id))),
            author: authorName,
            text: text,
            createdAt: date.timeIntervalSince1970
        )
        updateCard(id) { card in
            card.commentEntries.append(comment)
            card.comments = max(card.comments + 1, card.commentEntries.count)
        }
        return true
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

    // MARK: - Пользовательские поля задачи

    @discardableResult
    public func addTaskField(
        title: String,
        kind: TaskCustomFieldKind,
        options: [String] = []
    ) -> String? {
        guard let name = trimmedNonEmpty(title) else { return nil }
        let id = nextID(prefix: "F", taken: Set(taskFields.map(\.id)))
        var cleanOptions: [String] = []
        if kind == .choice {
            var seen: Set<String> = []
            for raw in options {
                guard let option = trimmedNonEmpty(raw), seen.insert(option).inserted else { continue }
                cleanOptions.append(option)
            }
            guard !cleanOptions.isEmpty else { return nil }
        }
        taskFields.append(TaskFieldDefinition(id: id, title: name, kind: kind, options: cleanOptions))
        return id
    }

    public func updateTaskField(_ field: TaskFieldDefinition) {
        guard let index = taskFields.firstIndex(where: { $0.id == field.id }),
              let title = trimmedNonEmpty(field.title) else { return }
        var next = field
        next.title = title
        if next.kind == .choice {
            var seen: Set<String> = []
            next.options = field.options.compactMap { trimmedNonEmpty($0) }.filter { seen.insert($0).inserted }
        } else {
            next.options = []
        }
        taskFields[index] = next
    }

    /// Сколько задач содержат непустое значение этого поля.
    public func taskFieldUsageCount(_ id: String) -> Int {
        cards.filter { !($0.customFields[id] ?? "").isEmpty }.count
    }

    /// Удаляет поле из всех задач вместе с заполненными значениями.
    public func removeTaskField(_ id: String) {
        guard taskFields.contains(where: { $0.id == id }) else { return }
        taskFields.removeAll { $0.id == id }
        if cards.contains(where: { $0.customFields[id] != nil }) {
            cards = cards.map { card in
                var next = card
                next.customFields.removeValue(forKey: id)
                return next
            }
        }
        persist()
    }

    /// Записывает значение, только если оно соответствует типу поля.
    /// Возвращает false при неверном типе или отсутствующем поле.
    @discardableResult
    public func setTaskFieldValue(_ cardID: String, fieldID: String, value: String) -> Bool {
        guard card(cardID) != nil,
              let field = taskFields.first(where: { $0.id == fieldID }) else { return false }
        guard field.validationError(for: value) == nil else { return false }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let stored = (field.kind == .text || field.kind == .longText) && !trimmed.isEmpty ? value : trimmed
        updateCard(cardID) { card in
            if stored.isEmpty {
                card.customFields.removeValue(forKey: fieldID)
            } else {
                card.customFields[fieldID] = stored
            }
        }
        return true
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
        EmbeddingChoice(provider: embeddingProvider, name: embeddingName, baseURL: embeddingBaseURL)
    }

    public func boardCards(in column: WorkColumn) -> [WorkCard] {
        cardsDerived().byColumn[column] ?? []
    }

    public var visibleColumns: [WorkColumn] {
        WorkColumn.allCases.filter { $0 != .done || showClosed }
    }

    public func matrixCards(in quadrant: Int) -> [WorkCard] {
        (cardsDerived().byQuadrant[quadrant] ?? []).filter { $0.column != .done }
    }

    public func todayCards() -> [WorkCard] {
        cardsDerived().today
    }

    public func todayDecisions(in group: DecisionGroup) -> [Decision] {
        decisionsDerived().byGroup[group] ?? []
    }

    /// Активные приоритетные задачи «Главного на сегодня»: вернувшиеся или
    /// первый квадрант, без закрытых и без повторов по одному id.
    public func todayPriorityCards() -> [WorkCard] {
        var seen: Set<String> = []
        return todayCards().filter { card in
            card.column != .done && seen.insert(card.id).inserted
        }
    }

    /// Неотвеченные решения очереди «Ждут ответа».
    public func todayOpenDecisions(in group: DecisionGroup) -> [Decision] {
        todayDecisions(in: group).filter { answers[$0.id] == nil }
    }

    public func quadrantTitle(_ id: Int) -> String {
        quadrants.first { $0.id == id }?.title ?? "Квадрант \(id)"
    }

    private func nextCardID() -> String {
        nextID(prefix: "local", taken: Set(cards.map(\.id)))
    }
}
