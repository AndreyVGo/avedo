import Foundation

extension DeskModel: SpotlightDeepLinkOpening {}

public extension DeskModel {
    /// Открывает элемент из системного Spotlight. `false` — элемент не найден
    /// (задача удалена или письма нет в локальном индексе); состояние стола
    /// тогда не меняется. Поисковый запрос и канал не трогаются.
    @discardableResult
    func openSpotlightTarget(_ target: SpotlightDeepLinkTarget) async -> Bool {
        switch target {
        case .task(let id):
            guard card(id) != nil else { return false }
            open(id)
            return true
        case .note(let id):
            loadNotesIndexIfNeeded()
            guard notesIndexEntries[id] != nil else { return false }
            openNoteFromGlobalSearch(id)
            return true
        case .mail(let id):
            await ensureMailIndexLoaded()
            guard mailIndexEntries[id] != nil else { return false }
            openMailFromGlobalSearch(id)
            return true
        }
    }
}
