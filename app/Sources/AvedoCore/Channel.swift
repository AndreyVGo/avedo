import Foundation

public enum ChannelKind: String, Equatable, Sendable {
    case mail
    case teams

    public var title: String {
        switch self {
        case .mail: deskLocalized("Письмо")
        case .teams: deskLocalized("Чат")
        }
    }
}

public struct ChannelHit: Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: ChannelKind
    public var date: String
    public var title: String
    public var excerpt: String

    public init(id: String, kind: ChannelKind, date: String, title: String, excerpt: String) {
        self.id = id
        self.kind = kind
        self.date = date
        self.title = title
        self.excerpt = excerpt
    }

    public static func accepted(_ draft: ChannelDraft) -> ChannelHit? {
        let id = draft.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, let kind = ChannelKind(rawValue: draft.kind) else { return nil }
        return ChannelHit(id: id, kind: kind, date: draft.date, title: draft.title, excerpt: draft.excerpt)
    }

    public static func limited(_ hits: [ChannelHit], cap: Int = 10) -> [ChannelHit] {
        var mail = 0
        var teams = 0
        return hits.filter { hit in
            switch hit.kind {
            case .mail:
                guard mail < cap else { return false }
                mail += 1
                return true
            case .teams:
                guard teams < cap else { return false }
                teams += 1
                return true
            }
        }
    }
}

public struct ChannelDraft: Equatable, Sendable {
    public var id: String
    public var kind: String
    public var date: String
    public var title: String
    public var excerpt: String

    public init(id: String, kind: String, date: String = "", title: String = "", excerpt: String = "") {
        self.id = id
        self.kind = kind
        self.date = date
        self.title = title
        self.excerpt = excerpt
    }
}

public struct ChannelText: Equatable, Sendable {
    public var id: String
    public var title: String
    public var text: String

    public init(id: String, title: String, text: String) {
        self.id = id
        self.title = title
        self.text = text
    }
}

public enum ChannelCopy {
    public static let missing = "Письма и чаты не найдены."
    public static let failed = "Поиск писем не выполнен:"
}

public struct ChannelFailure: Error, Equatable, LocalizedError, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }

    public var errorDescription: String? { description }
}

public protocol ChannelStoring: AnyObject, Sendable {
    func search(query: String, embedding: EmbeddingChoice) async throws -> [ChannelHit]
    func read(identifier: String) async throws -> ChannelText
    func show(identifier: String) async throws -> ChannelText
}

extension ChannelStoring {
    public func show(identifier: String) async throws -> ChannelText {
        try await read(identifier: identifier)
    }
}
