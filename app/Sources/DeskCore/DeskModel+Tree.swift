import Foundation

extension DeskModel {
    @discardableResult
    public func createTask(named rawName: String) -> String? {
        guard let name = trimmedNonEmpty(rawName) else { return nil }
        let parentID = selectedTreeNodeID
        let created = TreeNode(
            id: nextLocalID(),
            kind: .task,
            name: name,
            parent: parentID
        )
        if let parentID {
            guard graft(created, under: parentID) else { return nil }
            reveal(parentID)
        } else {
            tree.append(created)
        }
        treeNote = nil
        openCreatedTask(created.id, layout: .tree)
        return created.id
    }

    public func renameNode(_ id: String, to rawName: String) {
        guard let name = trimmedNonEmpty(rawName), var current = node(id), current.name != name else { return }
        current.name = name
        tree = replacing(id, with: current, in: tree)
        persist()
    }

    @discardableResult
    public func moveNode(_ id: String, toParent parentID: String?) -> Bool {
        guard var moving = node(id) else { return false }
        if let parentID {
            guard node(parentID) != nil, parentID != id, !subtreeContains(parentID, moving) else { return false }
        }
        if structuralParent(of: id) == parentID { return true }
        let saved = tree
        tree = deleting(id, from: tree)
        moving.parent = parentID
        if let parentID {
            guard graft(moving, under: parentID) else {
                tree = saved
                return false
            }
            reveal(parentID)
        } else {
            tree.append(moving)
        }
        treeNote = nil
        persist()
        return true
    }

    @discardableResult
    public func deleteNode(_ id: String) -> Bool {
        guard let target = node(id) else { return false }
        guard target.children.isEmpty else {
            treeNote = Self.childrenBeforeDelete
            return false
        }
        tree = deleting(id, from: tree)
        expanded.remove(id)
        if place.cardID == id { place.cardID = nil }
        treeNote = nil
        persist()
        return true
    }

    public func moveDestinations(for id: String) -> [TreeDestination] {
        moveDestinationsValue(for: id)
    }

    public func structuralParent(of id: String) -> String? {
        treeIndex().parents[id]
    }

    public func treeRows() -> [TreeRow] {
        if let cached = treeRowsCache,
           cached.treeVersion == treeVersion,
           cached.expandedVersion == expandedVersion,
           cached.query == queryText {
            return cached.rows
        }
        treeRowsBuilds += 1
        let index = treeIndex()
        var rows: [TreeRow] = []
        let searching = !queryText.isEmpty
        var info: [String: (own: Bool, below: Bool)] = [:]
        if searching {
            func scan(_ nodes: [TreeNode]) -> Bool {
                var any = false
                for node in nodes {
                    let text = index.searchText[node.id] ?? (node.id + " " + node.name).lowercased()
                    let own = text.contains(queryText)
                    let below = scan(node.children)
                    info[node.id] = (own, below)
                    if own || below { any = true }
                }
                return any
            }
            _ = scan(tree)
        }
        appendTree(tree, depth: 0, searching: searching, info: info, into: &rows)
        treeRowsCache = TreeRowsCacheEntry(
            treeVersion: treeVersion,
            expandedVersion: expandedVersion,
            query: queryText,
            rows: rows
        )
        return rows
    }

    public func node(_ id: String) -> TreeNode? {
        treeIndex().byID[id]
    }

    private func appendTree(
        _ nodes: [TreeNode],
        depth: Int,
        searching: Bool,
        info: [String: (own: Bool, below: Bool)],
        into rows: inout [TreeRow]
    ) {
        for node in nodes {
            let state = info[node.id]
            let own = state?.own ?? false
            let below = searching && (state?.below ?? false)
            if searching && !own && !below {
                continue
            }
            let open = expanded.contains(node.id) || below
            rows.append(TreeRow(node: node, depth: depth, hasChildren: !node.children.isEmpty, isOpen: open))
            if open {
                appendTree(node.children, depth: depth + 1, searching: searching, info: info, into: &rows)
            }
        }
    }

    private func findNode(_ id: String, in nodes: [TreeNode]) -> TreeNode? {
        for node in nodes {
            if node.id == id { return node }
            if let found = findNode(id, in: node.children) { return found }
        }
        return nil
    }

    private func nextLocalID() -> String {
        nextID(prefix: "local", taken: treeIndex().idSet)
    }

    private func ids(in nodes: [TreeNode]) -> Set<String> {
        var set: Set<String> = []
        func walk(_ nodes: [TreeNode]) {
            for node in nodes {
                set.insert(node.id)
                walk(node.children)
            }
        }
        walk(nodes)
        return set
    }

    private func subtreeContains(_ id: String, _ node: TreeNode) -> Bool {
        node.children.contains { $0.id == id || subtreeContains(id, $0) }
    }

    private func reveal(_ id: String) {
        var current: String? = id
        while let next = current {
            expanded.insert(next)
            current = structuralParent(of: next)
        }
    }

    private func graft(_ child: TreeNode, under parentID: String) -> Bool {
        var planted = false
        func walk(_ nodes: [TreeNode]) -> [TreeNode] {
            nodes.map { node in
                var copy = node
                if node.id == parentID {
                    copy.children.append(child)
                    planted = true
                } else {
                    copy.children = walk(node.children)
                }
                return copy
            }
        }
        let next = walk(tree)
        if planted { tree = next }
        return planted
    }

    private func replacing(_ id: String, with replacement: TreeNode, in nodes: [TreeNode]) -> [TreeNode] {
        nodes.map { node in
            if node.id == id {
                var next = replacement
                next.children = node.children
                return next
            }
            var copy = node
            copy.children = replacing(id, with: replacement, in: node.children)
            return copy
        }
    }

    private func deleting(_ id: String, from nodes: [TreeNode]) -> [TreeNode] {
        nodes.compactMap { node in
            if node.id == id { return nil }
            var copy = node
            copy.children = deleting(id, from: node.children)
            return copy
        }
    }
}
