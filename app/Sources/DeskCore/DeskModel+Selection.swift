import Foundation

extension DeskModel {
    public var selectedTreeNodeID: String? {
        guard let id = place.cardID, node(id) != nil else { return nil }
        return id
    }

    public func clearTreeSelection() {
        guard selectedTreeNodeID != nil else { return }
        place.cardID = nil
        if screenSelection.kind == .node {
            resetScreenSelection()
        }
        persistPlace()
    }

    public var mainScreenKind: ScreenKind? {
        switch place.section {
        case .today:
            return .card
        case .tasks:
            switch place.taskLayout {
            case .board, .matrix:
                return .card
            case .tree:
                return .node
            }
        case .analytics, .setup, .calendar, .mail, .notes, .artifacts, .people, .companies, .contracts:
            return nil
        }
    }

    public func visibleIDs(of kind: ScreenKind) -> [String] {
        switch kind {
        case .card:
            switch place.section {
            case .today:
                return todayCards().map(\.id)
            case .tasks:
                switch place.taskLayout {
                case .board:
                    return visibleColumns.flatMap { boardCards(in: $0).map(\.id) }
                case .matrix:
                    return (1 ... 4).flatMap { matrixCards(in: $0).map(\.id) }
                case .tree:
                    return []
                }
            case .analytics, .setup, .calendar, .mail, .notes, .artifacts, .people, .companies, .contracts:
                return []
            }
        case .node:
            guard place.section == .tasks, place.taskLayout == .tree else { return [] }
            return treeRows().map(\.id)
        }
    }

    public func screenShowsChosen(_ id: String, kind: ScreenKind) -> Bool {
        screenSelection.kind == kind && screenSelection.contains(id)
    }

    private func beginSelection() {
        pendingLeafDeletion = []
        bulkNote = nil
    }

    private func commitSelection(_ selection: ScreenSelection, cardID: String) {
        screenSelection = selection
        place.cardID = cardID
        persistPlace()
    }

    public func selectOnly(_ id: String, kind: ScreenKind) {
        guard owns(id, kind: kind) else { return }
        beginSelection()
        commitSelection(ScreenSelection(kind: kind, ids: [id], anchorID: id), cardID: id)
    }

    public func toggleScreen(_ id: String, kind: ScreenKind) {
        guard owns(id, kind: kind) else { return }
        beginSelection()
        guard screenSelection.kind == kind else {
            commitSelection(ScreenSelection(kind: kind, ids: [id], anchorID: id), cardID: id)
            return
        }
        var ids = screenSelection.ids
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else {
            ids.append(id)
        }
        let next: ScreenSelection
        if ids.isEmpty {
            next = ScreenSelection()
        } else {
            let anchor = ids.contains(screenSelection.anchorID ?? "") ? screenSelection.anchorID : ids.last
            next = ScreenSelection(kind: kind, ids: ids, anchorID: anchor)
        }
        commitSelection(next, cardID: id)
    }

    public func extendScreen(_ id: String, kind: ScreenKind) {
        guard owns(id, kind: kind) else { return }
        beginSelection()
        let order = visibleIDs(of: kind)
        guard screenSelection.kind == kind,
              let anchor = screenSelection.anchorID,
              let start = order.firstIndex(of: anchor),
              let end = order.firstIndex(of: id)
        else {
            commitSelection(ScreenSelection(kind: kind, ids: [id], anchorID: id), cardID: id)
            return
        }
        let lower = min(start, end)
        let upper = max(start, end)
        commitSelection(ScreenSelection(kind: kind, ids: Array(order[lower ... upper]), anchorID: anchor), cardID: id)
    }

    public func selectAllVisible() {
        pendingLeafDeletion = []
        bulkNote = nil
        guard let kind = screenSelection.kind ?? mainScreenKind else { return }
        let ids = visibleIDs(of: kind)
        screenSelection = ids.isEmpty
            ? ScreenSelection()
            : ScreenSelection(kind: kind, ids: ids, anchorID: ids.first)
    }

    public func clearScreenSelection() {
        resetScreenSelection()
    }

    public func moveSelection(to column: WorkColumn) {
        guard screenSelection.kind == .card else {
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        let visible = Set(visibleIDs(of: .card))
        var next = cards
        var changed = 0
        var hidden = 0
        var missing = 0
        for id in screenSelection.ids {
            guard visible.contains(id) else {
                hidden += 1
                continue
            }
            guard let index = next.firstIndex(where: { $0.id == id }) else {
                missing += 1
                continue
            }
            next[index].place(in: column, closedOn: localDay())
            changed += 1
        }
        bulkNote = Self.bulkText(changed: changed, skips: [
            "скрыта на экране": hidden,
            "карточки нет": missing,
        ])
        guard changed > 0 else { return }
        cards = next
        if column == .done {
            showClosed = true
        } else {
            persist()
        }
    }

    public func setSelectionQuadrant(_ quadrant: Int) {
        guard screenSelection.kind == .card else {
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        guard (1 ... 4).contains(quadrant) else {
            bulkNote = Self.bulkText(changed: 0, skips: ["квадрант не подходит": screenSelection.ids.count])
            return
        }
        let visible = Set(visibleIDs(of: .card))
        var next = cards
        var changed = 0
        var hidden = 0
        var missing = 0
        for id in screenSelection.ids {
            guard visible.contains(id) else {
                hidden += 1
                continue
            }
            guard let index = next.firstIndex(where: { $0.id == id }) else {
                missing += 1
                continue
            }
            next[index].quadrant = quadrant
            changed += 1
        }
        bulkNote = Self.bulkText(changed: changed, skips: [
            "скрыта на экране": hidden,
            "карточки нет": missing,
        ])
        guard changed > 0 else { return }
        cards = next
        persist()
    }

    public func setSelectionExpanded(_ open: Bool) {
        guard screenSelection.kind == .node else {
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        var next = expanded
        var changed = 0
        var leaves = 0
        var missing = 0
        for id in screenSelection.ids {
            guard let current = node(id) else {
                missing += 1
                continue
            }
            guard !current.children.isEmpty else {
                leaves += 1
                continue
            }
            if open {
                next.insert(id)
            } else {
                next.remove(id)
            }
            changed += 1
        }
        bulkNote = Self.bulkText(changed: changed, skips: [
            "нет детей": leaves,
            "узла нет": missing,
        ])
        guard changed > 0 else { return }
        expanded = next
        persistPlace()
    }

    public func requestSelectionDelete() {
        guard screenSelection.kind == .node else {
            pendingLeafDeletion = []
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        var leaves: [String] = []
        var blocked = 0
        var missing = 0
        for id in screenSelection.ids {
            guard let current = node(id) else {
                missing += 1
                continue
            }
            if current.children.isEmpty {
                leaves.append(id)
            } else {
                blocked += 1
            }
        }
        if leaves.isEmpty {
            pendingLeafDeletion = []
            bulkNote = Self.bulkText(changed: 0, skips: [
                Self.childrenBeforeDelete: blocked,
                "узла нет": missing,
            ])
            return
        }
        pendingLeafDeletion = leaves
        bulkNote = nil
    }

    public func cancelSelectionDelete() {
        pendingLeafDeletion = []
    }

    public func confirmSelectionDelete() {
        let offered = pendingLeafDeletion
        pendingLeafDeletion = []
        guard !offered.isEmpty else { return }
        undoGroup { confirmDelete(offered) }
    }

    private func confirmDelete(_ offered: [String]) {
        var blocked = 0
        for id in screenSelection.ids where !offered.contains(id) {
            if node(id)?.children.isEmpty == false {
                blocked += 1
            }
        }
        var changed = 0
        persistSuppressed += 1
        for id in offered {
            guard let current = node(id) else { continue }
            guard current.children.isEmpty else {
                blocked += 1
                continue
            }
            if deleteNode(id) {
                changed += 1
            }
        }
        persistSuppressed -= 1
        if changed > 0 {
            persist()
        }
        var selection = screenSelection
        selection.ids.removeAll { offered.contains($0) && node($0) == nil }
        if selection.ids.isEmpty {
            selection = ScreenSelection()
        } else if let anchor = selection.anchorID, !selection.ids.contains(anchor) {
            selection.anchorID = selection.ids.last
        }
        screenSelection = selection
        bulkNote = Self.bulkText(changed: changed, skips: [
            Self.childrenBeforeDelete: blocked,
        ])
    }

    public func moveSelection(toParent parentID: String?) {
        guard screenSelection.kind == .node else {
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        undoGroup { moveSelected(toParent: parentID) }
    }

    private func moveSelected(toParent parentID: String?) {
        var changed = 0
        var refused = 0
        var missing = 0
        persistSuppressed += 1
        for id in screenSelection.ids {
            if node(id) == nil {
                missing += 1
                continue
            }
            if moveNode(id, toParent: parentID) {
                changed += 1
            } else {
                refused += 1
            }
        }
        persistSuppressed -= 1
        if changed > 0 {
            persist()
        }
        bulkNote = Self.bulkText(changed: changed, skips: [
            "в своего потомка узел не переносится": refused,
            "узла нет": missing,
        ])
    }

    public func parentChoices() -> [TreeDestination] {
        treeDestinations()
    }

    public static func bulkText(changed: Int, skips: [String: Int]) -> String {
        let ordered = [
            "скрыта на экране",
            "нет детей",
            childrenBeforeDelete,
            "в своего потомка узел не переносится",
            "квадрант не подходит",
            "карточки нет",
            "узла нет",
        ]
        var parts: [String] = []
        var seen = Set<String>()
        for reason in ordered {
            let count = skips[reason] ?? 0
            if count > 0 {
                parts.append("Пропущено \(count): \(reason).")
                seen.insert(reason)
            }
        }
        for reason in skips.keys.sorted() where !seen.contains(reason) {
            let count = skips[reason] ?? 0
            if count > 0 {
                parts.append("Пропущено \(count): \(reason).")
            }
        }
        let details = parts.joined(separator: " ")
        let skipped = skips.values.reduce(0, +)
        if changed == 0 && skipped == 0 {
            return deskLocalized("Ничего не изменено.")
        }
        if changed == 0 {
            return deskLocalized("Ничего не изменено. \(details)")
        }
        if skipped == 0 {
            return deskLocalized("Изменено \(changed).")
        }
        return deskLocalized("Изменено \(changed). \(details)")
    }

    func resetScreenSelection() {
        screenSelection = ScreenSelection()
        pendingLeafDeletion = []
        bulkNote = nil
    }

    private func owns(_ id: String, kind: ScreenKind) -> Bool {
        switch kind {
        case .card:
            return card(id) != nil
        case .node:
            return node(id) != nil
        }
    }
}
