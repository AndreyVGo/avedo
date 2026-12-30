import Foundation

extension AvedoModel {
    // MARK: - Дерево задач из карточек

    /// Строки дерева: настоящие карточки задач, собранные по `parentID`.
    /// Доска, матрица и дерево читают один и тот же список `cards`.
    public func treeRows() -> [TreeRow] {
        if let cached = treeRowsCache,
           cached.cardsVersion == cardsVersion,
           cached.expandedVersion == expandedVersion,
           cached.query == queryText {
            return cached.rows
        }
        treeRowsBuilds += 1
        let rows = TaskTree.rows(cards: cards, expanded: expanded, query: queryText)
        treeRowsCache = TreeRowsCacheEntry(
            cardsVersion: cardsVersion,
            expandedVersion: expandedVersion,
            query: queryText,
            rows: rows
        )
        return rows
    }

    /// Задача, выбранная в дереве. Новая задача из дерева станет её подзадачей.
    public var selectedTreeCardID: String? {
        guard place.section == .tasks, place.taskLayout == .tree else { return nil }
        if screenSelection.kind == .card, screenSelection.ids.count == 1,
           let id = screenSelection.ids.first, card(id) != nil {
            return id
        }
        guard screenSelection.isEmpty else { return nil }
        guard let id = place.cardID, card(id) != nil else { return nil }
        return id
    }

    /// Создаёт задачу в дереве: корень, если ничего не выбрано, иначе подзадачу выбранной задачи.
    @discardableResult
    public func createTask(named rawName: String) -> String? {
        guard let name = trimmedNonEmpty(rawName) else { return nil }
        return insertTask(named: name, parentID: selectedTreeCardID, layout: .tree)
    }

    /// Создаёт подзадачу выбранной задачи дерева.
    @discardableResult
    public func createSubtask(of parentID: String, named rawName: String) -> String? {
        guard let name = trimmedNonEmpty(rawName), card(parentID) != nil else { return nil }
        return insertTask(named: name, parentID: parentID, layout: .tree)
    }

    /// Проверка родителя: задача существует, родитель не она сама и не её потомок.
    func isValidTreeParent(of id: String, to rawParentID: String?) -> Bool {
        guard card(id) != nil else { return false }
        guard let target = trimmedOrNil(rawParentID) else { return true }
        guard target != id, card(target) != nil else { return false }
        return !TaskTree.isDescendant(target, of: id, in: TaskTree.index(cards: cards))
    }

    /// Смена родителя задачи. Один родитель; `nil` — корень.
    /// Запрещены родитель-сама задача и родитель-потомок: тогда ничего не меняется.
    @discardableResult
    public func setTreeParent(_ id: String, to parentID: String?) -> Bool {
        guard let current = card(id) else { return false }
        let target = trimmedOrNil(parentID)
        guard isValidTreeParent(of: id, to: target) else { return false }
        guard current.parentID != target else { return true }
        if let target {
            revealTreeCard(target)
            expandTreeCard(target)
        }
        updateCard(id) { $0.parentID = target }
        return true
    }

    /// Удаляет задачу. Её дети не удаляются, а становятся корнями.
    @discardableResult
    public func deleteTask(_ id: String) -> Bool {
        guard card(id) != nil else { return false }
        var next = cards
        next.removeAll { $0.id == id }
        for index in next.indices where next[index].parentID == id {
            next[index].parentID = nil
        }
        expanded.remove(id)
        if place.cardID == id {
            place.cardID = nil
        }
        if screenSelection.kind == .card, screenSelection.contains(id) {
            var ids = screenSelection.ids
            ids.removeAll { $0 == id }
            if ids.isEmpty {
                screenSelection = ScreenSelection()
            } else {
                let anchor = screenSelection.anchorID.flatMap { ids.contains($0) ? $0 : nil } ?? ids.last
                screenSelection = ScreenSelection(kind: screenSelection.kind, ids: ids, anchorID: anchor)
            }
        }
        cards = next
        persist()
        return true
    }

    public func treeParent(of id: String) -> String? {
        guard let parent = card(id)?.parentID, card(parent) != nil else { return nil }
        return parent
    }

    /// Куда можно перенести задачу: все задачи, кроме неё самой и её ветки.
    public func treeDestinations(for id: String) -> [TreeDestination] {
        guard card(id) != nil else { return [] }
        let index = TaskTree.index(cards: cards)
        let blocked = TaskTree.subtree(of: id, in: index)
        return cards.compactMap { card in
            guard !blocked.contains(card.id) else { return nil }
            return TreeDestination(id: card.id, title: card.title)
        }
    }

    /// Раскрывает задачу дерева, если у неё есть дети.
    public func expandTreeCard(_ id: String) {
        guard card(id) != nil, !expanded.contains(id) else { return }
        expanded.insert(id)
        persistPlace()
    }

    /// Раскрывает ветку до задачи, чтобы её было видно в дереве.
    /// Цикл из руками правленных файлов не зацикливает обход.
    public func revealTreeCard(_ id: String) {
        let index = TaskTree.index(cards: cards)
        var seen: Set<String> = []
        var current = index.parents[id]
        while let parent = current, seen.insert(parent).inserted {
            expanded.insert(parent)
            current = index.parents[parent]
        }
    }

    // MARK: - Миграция старого tree.json

    /// Первый запуск со старым `tree.json`: узлы становятся карточками задач.
    /// Файл `tree.json` не удаляется и не перезаписывается; повторный запуск
    /// не создаёт дублей — идентификаторы карточек выводятся из узлов,
    /// а признак переноса хранится в `settings.json`.
    func migrateLegacyTreeIfNeeded() {
        guard let store, !legacyTreeMigrated else { return }
        legacyTreeMigrated = true
        let plan = LegacyTreeMigration.plan(tree: tree, cards: cards, expanded: expanded)
        if !plan.cards.isEmpty {
            cards += plan.cards
        }
        if !plan.idMap.isEmpty {
            expanded = plan.expanded
        }
        // Пустое дерево переносить нечего и запоминать нечего: лишней записи нет.
        guard !tree.isEmpty else { return }
        let next = snapshot
        guard next != lastSaved else { return }
        do {
            try store.save(next)
            lastSaved = next
            if storageNote != nil { storageNote = nil }
        } catch {
            storageNote = "Не записалось: \(error)"
        }
    }

    // MARK: - Legacy TreeNode

    /// Узлы старого `tree.json` в порядке обхода. Читаются только для старых файлов.
    public func flatTreeNodes() -> [TreeNode] {
        var flat: [TreeNode] = []
        func walk(_ nodes: [TreeNode]) {
            for node in nodes {
                flat.append(node)
                walk(node.children)
            }
        }
        walk(tree)
        return flat
    }

    /// Узел старого `tree.json`. Читается только для миграции и старых файлов.
    public func node(_ id: String) -> TreeNode? {
        findNode(id, in: tree)
    }

    private func findNode(_ id: String, in nodes: [TreeNode]) -> TreeNode? {
        for node in nodes {
            if node.id == id { return node }
            if let found = findNode(id, in: node.children) { return found }
        }
        return nil
    }

    @discardableResult
    func insertTask(named name: String, parentID: String?, layout: TaskLayout) -> String {
        let id = nextID(prefix: "local", taken: Set(cards.map(\.id)))
        let parent = parentID.flatMap { card($0) != nil ? $0 : nil }
        cards.append(WorkCard(id: id, title: name, column: .new, quadrant: 4, parentID: parent))
        if let parent {
            revealTreeCard(parent)
            expandTreeCard(parent)
        }
        openCreatedTask(id, layout: layout)
        return id
    }
}
