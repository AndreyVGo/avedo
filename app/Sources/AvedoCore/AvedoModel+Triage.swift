import Foundation

extension AvedoModel {
    // MARK: - Раздел «Разобрать»

    /// Открытые задачи с пометкой «Разобрать» в порядке карточек.
    /// Закрытые задачи разбирать не нужно — они остаются закрытыми и не занимают очередь.
    public func triageCards() -> [WorkCard] {
        cards.filter { $0.needsTriage && $0.column != .done }
    }

    public var triageCount: Int {
        triageCards().count
    }

    /// «Сделать подзадачей»: выставить родителя и снять пометку.
    /// Циклы запрещены так же, как в дереве: при отказе пометка и файлы не меняются.
    @discardableResult
    public func triageMakeSubtask(_ id: String, of parentID: String) -> Bool {
        guard card(id) != nil, parentID != id else { return false }
        var accepted = false
        undoGroup {
            guard setTreeParent(id, to: parentID) else { return }
            updateCard(id) { $0.needsTriage = false }
            accepted = true
        }
        return accepted
    }

    /// «В корень»: снять родителя и пометку. Если менять нечего — `false`.
    @discardableResult
    public func triageMoveToRoot(_ id: String) -> Bool {
        guard let current = card(id), current.needsTriage || current.parentID != nil else { return false }
        var accepted = false
        undoGroup {
            guard setTreeParent(id, to: nil) else { return }
            updateCard(id) { $0.needsTriage = false }
            accepted = true
        }
        return accepted
    }
}
