import Foundation

public struct MemoryHit: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var excerpt: String

    public init(id: String, title: String, excerpt: String) {
        self.id = id
        self.title = title
        self.excerpt = excerpt
    }
}

public struct MemoryText: Equatable, Sendable {
    public var id: String
    public var title: String
    public var text: String

    public init(id: String, title: String, text: String) {
        self.id = id
        self.title = title
        self.text = text
    }
}

public struct MemoryDraft: Equatable, Sendable {
    public var title: String
    public var slug: String
    public var body: String

    public init(title: String, slug: String, body: String) {
        self.title = title
        self.slug = slug
        self.body = body
    }
}

public enum MemoryCopy {
    public static let nothing = "Запоминать нечего."
    public static let missing = "Память personal не найдена."
    public static let saved = "Запомнено."
    public static let failed = "Не записалось:"
}

public struct MemoryFailure: Error, Equatable, LocalizedError, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }

    public var errorDescription: String? { description }
}

public protocol MemoryStoring: AnyObject {
    func search(query: String, embedding: EmbeddingChoice) throws -> [MemoryHit]
    /// Поиск вне главного потока. По умолчанию вызывает синхронный `search`.
    func searchAsync(query: String, embedding: EmbeddingChoice) async throws -> [MemoryHit]
    func read(identifier: String) throws -> MemoryText
    func remember(_ draft: MemoryDraft) throws -> String
}

public extension MemoryStoring {
    func search(query: String) throws -> [MemoryHit] {
        try search(query: query, embedding: EmbeddingChoice())
    }

    func searchAsync(query: String, embedding: EmbeddingChoice) async throws -> [MemoryHit] {
        try search(query: query, embedding: embedding)
    }

    func searchAsync(query: String) async throws -> [MemoryHit] {
        try await searchAsync(query: query, embedding: EmbeddingChoice())
    }
}
