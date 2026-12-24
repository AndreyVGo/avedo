import Foundation

/// Иерархия настоящих карточек задач по `WorkCard.parentID`.
///
/// Дерево строится только из карточек: доска, матрица и дерево показывают одни
/// и те же задачи. Карточка без родителей (или со ссылкой на отсутствующую
/// карточку) считается корнем; цикл из файла не прячет задачи — первая карточка
/// цикла становится корнем, остальные остаются её веткой.
public enum TaskTree {
    public struct Index: Equatable, Sendable {
        /// Дети каждой карточки в порядке карточек.
        public var children: [String: [String]]
        /// Корни в порядке карточек.
        public var roots: [String]
        public var parents: [String: String]
        public var byID: [String: WorkCard]

        public init(
            children: [String: [String]] = [:],
            roots: [String] = [],
            parents: [String: String] = [:],
            byID: [String: WorkCard] = [:]
        ) {
            self.children = children
            self.roots = roots
            self.parents = parents
            self.byID = byID
        }
    }

    public static func index(cards: [WorkCard]) -> Index {
        var byID: [String: WorkCard] = [:]
        var order: [String] = []
        for card in cards where byID[card.id] == nil {
            byID[card.id] = card
            order.append(card.id)
        }
        var children: [String: [String]] = [:]
        var roots: [String] = []
        for id in order {
            if let parent = byID[id]?.parentID, parent != id, byID[parent] != nil {
                children[parent, default: []].append(id)
            } else {
                roots.append(id)
            }
        }
        var reachable: Set<String> = []
        func mark(_ id: String) {
            guard reachable.insert(id).inserted else { return }
            for child in children[id] ?? [] {
                mark(child)
            }
        }
        for root in roots {
            mark(root)
        }
        for id in order where !reachable.contains(id) {
            roots.append(id)
            mark(id)
        }
        var parents: [String: String] = [:]
        for (parent, kids) in children {
            for child in kids where parents[child] == nil {
                parents[child] = parent
            }
        }
        return Index(children: children, roots: roots, parents: parents, byID: byID)
    }

    /// Карточка и все её потомки.
    public static func subtree(of id: String, in index: Index) -> Set<String> {
        var seen: Set<String> = [id]
        var stack = [id]
        while let next = stack.popLast() {
            for child in index.children[next] ?? [] where seen.insert(child).inserted {
                stack.append(child)
            }
        }
        return seen
    }

    /// `true`, если `id` лежит внутри ветки `ancestor` (сам `ancestor` не считается потомком).
    public static func isDescendant(_ id: String, of ancestor: String, in index: Index) -> Bool {
        guard id != ancestor else { return false }
        var current = index.parents[id]
        var guardCount = 0
        while let parent = current, guardCount <= index.byID.count {
            if parent == ancestor { return true }
            current = index.parents[parent]
            guardCount += 1
        }
        return false
    }

    /// Строки дерева: корни и раскрытые ветки, с фильтром поиска.
    /// При поиске показываются совпадения и их предки, ветки раскрываются.
    public static func rows(cards: [WorkCard], expanded: Set<String>, query rawQuery: String) -> [TreeRow] {
        let index = index(cards: cards)
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let searching = !query.isEmpty
        var visible: [String: Bool] = [:]
        var scanning: Set<String> = []

        func scan(_ id: String) -> Bool {
            if let cached = visible[id] { return cached }
            guard scanning.insert(id).inserted else { return false }
            var found = !searching || matches(id, query: query, index: index)
            for child in index.children[id] ?? [] where scan(child) {
                found = true
            }
            scanning.remove(id)
            visible[id] = found
            return found
        }

        var rows: [TreeRow] = []
        var walked: Set<String> = []
        func walk(_ id: String, depth: Int) {
            guard let card = index.byID[id], walked.insert(id).inserted else { return }
            if searching, scan(id) == false { return }
            let kids = index.children[id] ?? []
            let open = expanded.contains(id) || (searching && kids.contains { scan($0) })
            rows.append(TreeRow(card: card, depth: depth, hasChildren: !kids.isEmpty, isOpen: open))
            guard open else { return }
            for child in kids {
                walk(child, depth: depth + 1)
            }
        }
        for root in index.roots {
            walk(root, depth: 0)
        }
        return rows
    }

    private static func matches(_ id: String, query: String, index: Index) -> Bool {
        let title = index.byID[id]?.title ?? ""
        return (id + " " + title).lowercased().contains(query)
    }
}

/// Перенос старого `tree.json` (`TreeNode`) в карточки задач.
///
/// Идентификатор карточки выводится из идентификатора узла, поэтому повторный
/// перенос тех же узлов не создаёт дублей. Вложенность, заголовки и статус
/// сохраняются: ожидание → «Ожидание ответа», выполненный узел → «Закрыты»,
/// начатый → «В работе», остальные → «Новые».
public enum LegacyTreeMigration {
    public struct Plan: Equatable, Sendable {
        public var cards: [WorkCard]
        public var idMap: [String: String]
        public var expanded: Set<String>

        public init(cards: [WorkCard] = [], idMap: [String: String] = [:], expanded: Set<String> = []) {
            self.cards = cards
            self.idMap = idMap
            self.expanded = expanded
        }
    }

    public static let idPrefix = "tree-"

    public static func plan(tree: [TreeNode], cards: [WorkCard], expanded: Set<String>) -> Plan {
        var taken = Set(cards.map(\.id))
        var plan = Plan()
        var seenNodes: Set<String> = []

        func visit(_ node: TreeNode, parentCardID: String?) {
            let nodeID = node.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !nodeID.isEmpty, seenNodes.insert(nodeID).inserted else { return }
            let cardID = cardID(forNode: nodeID)
            if !taken.contains(cardID) {
                taken.insert(cardID)
                let title = node.name.trimmingCharacters(in: .whitespacesAndNewlines)
                plan.cards.append(
                    WorkCard(
                        id: cardID,
                        title: title.isEmpty ? nodeID : title,
                        column: column(for: node),
                        quadrant: 4,
                        parentID: parentCardID
                    )
                )
            }
            plan.idMap[nodeID] = cardID
            for child in node.children {
                visit(child, parentCardID: cardID)
            }
        }

        for node in tree {
            visit(node, parentCardID: nil)
        }
        plan.expanded = Set(expanded.map { plan.idMap[$0] ?? $0 })
        return plan
    }

    /// Стабильный идентификатор карточки для узла: `tree-<id узла>`.
    /// Недопустимые для имени файла символы заменяются, а к результату
    /// добавляется устойчивый хеш — поэтому разные узлы не сливаются.
    public static func cardID(forNode id: String) -> String {
        let cleaned = sanitize(id)
        let valid = cleaned == id && isFileNameSafe(id) && id.count <= 80 - idPrefix.count
        var suffix = ""
        if !valid {
            suffix = "-" + stableHash(id)
        }
        let budget = max(80 - idPrefix.count - suffix.count, 1)
        return idPrefix + String(cleaned.prefix(budget)) + suffix
    }

    public static func column(for node: TreeNode) -> WorkColumn {
        if node.wait != nil { return .wait }
        if node.total > 0, node.done >= node.total { return .done }
        if node.done > 0 { return .work }
        return .new
    }

    private static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
        var out = ""
        for scalar in raw.unicodeScalars {
            if allowed.contains(scalar) {
                out.unicodeScalars.append(scalar)
            } else {
                out.append("-")
            }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return trimmed.isEmpty ? "node" : trimmed
    }

    private static func isFileNameSafe(_ id: String) -> Bool {
        guard let first = id.unicodeScalars.first else { return false }
        guard first.isASCII, CharacterSet.letters.contains(first) else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
        return id.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// FNV-1a: одинаковый результат в каждом запуске, в отличие от `hashValue`.
    private static func stableHash(_ value: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}
