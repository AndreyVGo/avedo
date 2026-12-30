import Foundation

extension AvedoModel: SpotlightDeepLinkOpening {}

public extension AvedoModel {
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
        case .project(let id):
            guard contractNode(id) != nil else { return false }
            openGlobalSearchHit(GlobalSearchHit(kind: .project, sourceID: id, title: ""))
            return true
        case .company(let id):
            guard company(id) != nil else { return false }
            openGlobalSearchHit(GlobalSearchHit(kind: .company, sourceID: id, title: ""))
            return true
        case .person(let id):
            guard people.contains(where: { $0.id == id }) else { return false }
            openGlobalSearchHit(GlobalSearchHit(kind: .person, sourceID: id, title: ""))
            return true
        }
    }
}
