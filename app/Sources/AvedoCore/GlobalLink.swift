import Foundation

/// Вид элемента в глубокой ссылке `avedo://open?kind=...&id=...`.
public enum GlobalLinkKind: String, CaseIterable, Sendable {
    case task
    case note
    case mail
    case project
    case company
    case person

    public init?(searchKind: GlobalSearchKind) {
        switch searchKind {
        case .task: self = .task
        case .note: self = .note
        case .mail: self = .mail
        case .project: self = .project
        case .company: self = .company
        case .person: self = .person
        case .decision: return nil
        }
    }

    public var searchKind: GlobalSearchKind {
        switch self {
        case .task: .task
        case .note: .note
        case .mail: .mail
        case .project: .project
        case .company: .company
        case .person: .person
        }
    }
}

/// Чистый builder/парсер глубокой ссылки `avedo://open?kind=...&id=...`.
/// Не трогает Store, модель и системный индекс; ссылка `avedo://search?q=...`
/// разбирается отдельным `SearchURL` и остаётся прежней.
public struct GlobalLink: Equatable, Sendable {
    public static let scheme = "avedo"
    public static let host = "open"

    public var kind: GlobalLinkKind
    public var id: String

    /// `nil` для пустого идентификатора: ссылка без элемента не имеет смысла.
    public init?(kind: GlobalLinkKind, id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        self.kind = kind
        self.id = id
    }

    /// Ссылка для строки поиска. Решения в глубокие ссылки не входят.
    public init?(hit: GlobalSearchHit) {
        guard let kind = GlobalLinkKind(searchKind: hit.kind) else { return nil }
        self.init(kind: kind, id: hit.sourceID)
    }

    /// Разбирает только `avedo://open?kind=<известный>&id=<непустой>`.
    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == Self.scheme,
              components.host?.lowercased() == Self.host else {
            return nil
        }
        let items = components.queryItems ?? []
        guard let rawKind = items.first(where: { $0.name == "kind" })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let kind = GlobalLinkKind(rawValue: rawKind),
              let rawID = items.first(where: { $0.name == "id" })?.value else {
            return nil
        }
        self.init(kind: kind, id: rawID)
    }

    public init?(string: String) {
        guard let url = URL(string: string) else { return nil }
        self.init(url: url)
    }

    public var absoluteString: String {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: Self.allowed) ?? id
        return "\(Self.scheme)://\(Self.host)?kind=\(kind.rawValue)&id=\(encoded)"
    }

    public var url: URL {
        // Строка собрана только из схемы, латиницы вида и percent-encoded id.
        URL(string: absoluteString) ?? URL(string: "\(Self.scheme)://\(Self.host)")!
    }

    /// Куда ведёт ссылка в маршрутизаторе открытия.
    public var target: SpotlightDeepLinkTarget {
        switch kind {
        case .task: .task(id)
        case .note: .note(id)
        case .mail: .mail(id)
        case .project: .project(id)
        case .company: .company(id)
        case .person: .person(id)
        }
    }

    /// Кодируются все символы, кроме RFC 3986 unreserved, поэтому `&`, `=`,
    /// `#`, `/` и пробелы внутри id не ломают строку запроса.
    private static let allowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )
}
