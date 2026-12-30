import Foundation

extension AvedoModel {
    public func clearTreeSelection() {
        guard place.cardID != nil || !screenSelection.isEmpty else { return }
        place.cardID = nil
        resetScreenSelection()
        persistPlace()
    }

    public var mainScreenKind: ScreenKind? {
        switch place.section {
        case .today:
            return .card
        case .tasks:
            switch place.taskLayout {
            case .board, .matrix, .tree:
                return .card
            }
        case .triage, .analytics, .setup, .calendar, .mail, .notes, .artifacts, .people, .companies, .contracts:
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
                    return treeRows().map(\.id)
                }
            case .triage, .analytics, .setup, .calendar, .mail, .notes, .artifacts, .people, .companies, .contracts:
                return []
            }
        case .node:
            // Узлы старого tree.json больше не показываются на экране.
            return []
        }
    }

    public func screenShowsChosen(_ id: String, kind: ScreenKind) -> Bool {
        screenSelection.kind == kind && screenSelection.contains(id)
    }

    private func beginSelection() {
        pendingDeletion = []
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
        pendingDeletion = []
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
        guard isTreeScreen else {
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        let index = TaskTree.index(cards: cards)
        var next = expanded
        var changed = 0
        var leaves = 0
        var missing = 0
        for id in screenSelection.ids {
            guard index.byID[id] != nil else {
                missing += 1
                continue
            }
            guard !(index.children[id] ?? []).isEmpty else {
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
            "карточки нет": missing,
        ])
        guard changed > 0 else { return }
        expanded = next
        persistPlace()
    }

    public func requestSelectionDelete() {
        guard isTreeScreen else {
            pendingDeletion = []
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        let existing = Set(cards.map(\.id))
        let offered = screenSelection.ids.filter { existing.contains($0) }
        guard !offered.isEmpty else {
            pendingDeletion = []
            bulkNote = Self.bulkText(changed: 0, skips: [
                "карточки нет": screenSelection.ids.count,
            ])
            return
        }
        pendingDeletion = offered
        bulkNote = nil
    }

    public func cancelSelectionDelete() {
        pendingDeletion = []
    }

    public func confirmSelectionDelete() {
        let offered = pendingDeletion
        pendingDeletion = []
        guard !offered.isEmpty else { return }
        undoGroup { confirmDelete(offered) }
    }

    private func confirmDelete(_ offered: [String]) {
        var changed = 0
        var missing = 0
        persistSuppressed += 1
        for id in offered {
            if deleteTask(id) {
                changed += 1
            } else {
                missing += 1
            }
        }
        persistSuppressed -= 1
        if changed > 0 {
            persist()
        }
        bulkNote = Self.bulkText(changed: changed, skips: [
            "карточки нет": missing,
        ])
    }

    public func moveSelection(toParent parentID: String?) {
        guard isTreeScreen else {
            bulkNote = Self.bulkText(changed: 0, skips: [:])
            return
        }
        undoGroup { moveSelected(toParent: parentID) }
    }

    private func moveSelected(toParent parentID: String?) {
        var changed = 0
        var unchanged = 0
        var refused = 0
        var missing = 0
        persistSuppressed += 1
        for id in screenSelection.ids {
            guard let current = card(id) else {
                missing += 1
                continue
            }
            if setTreeParent(id, to: parentID) {
                if card(id)?.parentID == current.parentID {
                    unchanged += 1
                } else {
                    changed += 1
                }
            } else {
                refused += 1
            }
        }
        persistSuppressed -= 1
        if changed > 0 {
            persist()
        }
        bulkNote = Self.bulkText(changed: changed, skips: [
            "родитель не меняется": unchanged,
            "в свою ветку перенести нельзя": refused,
            "карточки нет": missing,
        ])
    }

    /// Задачи, к которым можно перенести выбранные в дереве.
    public func parentChoices() -> [TreeDestination] {
        guard screenSelection.kind == .card, screenSelection.ids.count == 1,
              let id = screenSelection.ids.first else {
            return cards.map { TreeDestination(id: $0.id, title: $0.title) }
        }
        return treeDestinations(for: id)
    }

    /// Открыт вид «Дерево» раздела «Задачи».
    public var isTreeScreen: Bool {
        place.section == .tasks && place.taskLayout == .tree
    }

    public static func bulkText(changed: Int, skips: [String: Int]) -> String {
        let ordered = [
            "скрыта на экране",
            "нет детей",
            "родитель не меняется",
            "в свою ветку перенести нельзя",
            "квадрант не подходит",
            "карточки нет",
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
        pendingDeletion = []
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
