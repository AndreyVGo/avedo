import Foundation

/// Что Avedo показывает в системном Spotlight. Решения, справочники и
/// артефакты не индексируются: у них нет перехода, который не ломал бы выдачу.
public enum SpotlightItemKind: String, CaseIterable, Sendable {
    case task
    case note
    case mail

    public var title: String {
        switch self {
        case .task: deskLocalized("Задача")
        case .note: deskLocalized("Заметка")
        case .mail: deskLocalized("Письмо")
        }
    }
}

/// Один элемент системного индекса: только короткие атрибуты, без тел,
/// вложений, путей и секретов.
public struct SpotlightItem: Equatable, Hashable, Sendable, Identifiable {
    public var kind: SpotlightItemKind
    public var sourceID: String
    public var title: String
    public var summary: String

    public init(kind: SpotlightItemKind, sourceID: String, title: String, summary: String = "") {
        self.kind = kind
        self.sourceID = sourceID
        self.title = title
        self.summary = summary
    }

    /// Стабильный идентификатор: `avedo.<kind>.<id>`.
    public var id: String { "avedo.\(kind.rawValue).\(sourceID)" }
}

public struct SpotlightIndexPlan: Equatable, Sendable {
    /// Один домен приложения в Spotlight.
    public static let domainIdentifier = "com.avedo.mac.items"
    /// Предел короткого фрагмента вместе с многоточием.
    public static let summaryLimit = 120

    public var items: [SpotlightItem]

    public init(items: [SpotlightItem]) {
        self.items = items
    }

    public var identifiers: Set<String> { Set(items.map(\.id)) }

    public var isEmpty: Bool { items.isEmpty }

    /// План из уже загруженных данных стола. Пустые и служебные элементы
    /// пропускаются; письма без темы не индексируются.
    public static func build(
        cards: [WorkCard],
        notes: [NotesIndexEntry],
        mail: [String: MailIndexEntry]
    ) -> SpotlightIndexPlan {
        var items: [SpotlightItem] = []
        items.reserveCapacity(cards.count + notes.count + mail.count)

        for card in cards {
            let title = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let source = card.description.isEmpty ? (card.who ?? "") : card.description
            items.append(
                SpotlightItem(
                    kind: .task,
                    sourceID: card.id,
                    title: title,
                    summary: snippet(source)
                )
            )
        }

        for note in notes.sorted(by: { $0.id < $1.id }) {
            let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let source = note.protected || note.body.isEmpty ? note.folderName : note.body
            items.append(
                SpotlightItem(
                    kind: .note,
                    sourceID: note.id,
                    title: title,
                    summary: snippet(source)
                )
            )
        }

        for (id, entry) in mail.sorted(by: { $0.key < $1.key }) {
            let title = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let sender = entry.sender.trimmingCharacters(in: .whitespacesAndNewlines)
            let fragment = snippet(entry.body)
            let summary = [sender, fragment].filter { !$0.isEmpty }.joined(separator: " · ")
            items.append(
                SpotlightItem(
                    kind: .mail,
                    sourceID: id,
                    title: title,
                    summary: snippet(summary)
                )
            )
        }

        items.sort { $0.id < $1.id }
        return SpotlightIndexPlan(items: items)
    }

    /// Одна строка без переносов, не длиннее `limit` символов вместе с «…».
    public static func snippet(_ text: String, limit: Int = summaryLimit) -> String {
        let compact = text
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        guard compact.count > limit else { return compact }
        return String(compact.prefix(max(0, limit - 1))) + "…"
    }
}

/// Куда ведёт системная ссылка Spotlight и глубокая ссылка `avedo://open`.
public enum SpotlightDeepLinkTarget: Equatable, Sendable {
    case task(String)
    case note(String)
    case mail(String)
    case project(String)
    case company(String)
    case person(String)
}

/// Открытие элемента из системной ссылки. Протокол отделяет маршрутизатор
/// ссылок от `AvedoModel`, чтобы AppKit-часть проверялась фейком.
@MainActor
public protocol SpotlightDeepLinkOpening: AnyObject {
    /// `false` — элемент удалён или его нет в локальном индексе.
    func openSpotlightTarget(_ target: SpotlightDeepLinkTarget) async -> Bool
}

public enum SpotlightDeepLink {
    /// Разбирает `avedo.task.<id>`, `avedo.note.<id>` и `avedo.mail.<id>`.
    /// Идентификатор может содержать точки, двоеточия и слэши — он берётся
    /// целиком после префикса вида.
    public static func parse(_ raw: String?) -> SpotlightDeepLinkTarget? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        for (prefix, kind) in [
            ("avedo.task.", SpotlightItemKind.task),
            ("avedo.note.", SpotlightItemKind.note),
            ("avedo.mail.", SpotlightItemKind.mail),
        ] {
            guard value.hasPrefix(prefix) else { continue }
            let id = String(value.dropFirst(prefix.count))
            guard !id.isEmpty else { return nil }
            switch kind {
            case .task: return .task(id)
            case .note: return .note(id)
            case .mail: return .mail(id)
            }
        }
        return nil
    }
}

/// Состояние системного индекса для настроек: выключен, работает,
/// обновляется, недоступен или сбой.
public enum SpotlightIndexStatus: Equatable, Sendable {
    case off
    case indexing
    case ready
    case unavailable
    case failed

    public var isBusy: Bool { self == .indexing }

    /// Короткая подпись для блока настроек; для выключенного состояния её нет.
    public var title: String? {
        switch self {
        case .off: nil
        case .indexing: deskLocalized("Индексирую…")
        case .ready: deskLocalized("Индекс обновлён.")
        case .unavailable: deskLocalized("Spotlight недоступен.")
        case .failed: deskLocalized("Не удалось обновить индекс Spotlight.")
        }
    }
}

/// Тонкий адаптер системного индекса. В тестах используется фейк.
@MainActor
public protocol SpotlightIndexing: AnyObject {
    var isAvailable: Bool { get }
    /// Возвращает ошибку или nil; ошибки не должны ронять приложение.
    func index(_ items: [SpotlightItem]) async -> Error?
    func delete(identifiers: [String]) async -> Error?
    func deleteDomain() async -> Error?
}
