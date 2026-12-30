import Foundation

/// Вид текста для сервиса эмбеддингов: документы и поисковые запросы
/// могут кодироваться по-разному (например, Voyage AI).
public enum EmbeddingPurpose: String, Sendable {
    case document
    case query
}

/// Сервис, превращающий тексты в векторы. Реализация подключается из слоя данных,
/// чтобы AvedoCore не зависел от HTTP и связки ключей.
public protocol EmbeddingCalculating: Sendable {
    func embed(texts: [String], choice: EmbeddingChoice, purpose: EmbeddingPurpose) async throws -> [[Double]]
}

public enum VectorSourceKind: String, Codable, CaseIterable, Sendable {
    case note
    case mail
    case task
}

/// Запись векторного индекса: один документ и его нормализованный вектор.
public struct EmbeddingRecord: Codable, Equatable, Sendable {
    public var kind: VectorSourceKind
    public var sourceID: String
    public var fingerprint: String
    public var vector: [Float]

    public var id: String { "\(kind.rawValue):\(sourceID)" }

    public init(kind: VectorSourceKind, sourceID: String, fingerprint: String, vector: [Float]) {
        self.kind = kind
        self.sourceID = sourceID
        self.fingerprint = fingerprint
        self.vector = vector
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case sourceID
        case fingerprint
        case vector
    }
}

public struct VectorHit: Equatable, Sendable {
    public var kind: VectorSourceKind
    public var sourceID: String
    public var score: Float

    public init(kind: VectorSourceKind, sourceID: String, score: Float) {
        self.kind = kind
        self.sourceID = sourceID
        self.score = score
    }
}

/// Результат смыслового поиска, готовый для показа в интерфейсе.
public struct SemanticHit: Equatable, Sendable, Identifiable {
    public var kind: VectorSourceKind
    public var sourceID: String
    public var title: String
    public var excerpt: String
    public var score: Float

    public var id: String { "\(kind.rawValue):\(sourceID)" }

    public init(
        kind: VectorSourceKind,
        sourceID: String,
        title: String,
        excerpt: String,
        score: Float
    ) {
        self.kind = kind
        self.sourceID = sourceID
        self.title = title
        self.excerpt = excerpt
        self.score = score
    }
}

/// Локальный индекс эмбеддингов. Хранится вне `data/` и git, привязан к
/// выбранной модели (провайдер, адрес, имя), чтобы векторы разных моделей не смешивались.
public struct EmbeddingIndex: Codable, Equatable, Sendable {
    public var modelKey: String
    public var dimension: Int
    public var records: [EmbeddingRecord]

    public init(modelKey: String, dimension: Int = 0, records: [EmbeddingRecord] = []) {
        self.modelKey = modelKey
        self.dimension = dimension
        self.records = records
    }

    public static func modelKey(for choice: EmbeddingChoice) -> String {
        "\(choice.provider.rawValue)|\(choice.resolvedBaseURL)|\(choice.resolvedModel)"
    }

    public var isEmpty: Bool { records.isEmpty }

    public func isCurrent(for choice: EmbeddingChoice) -> Bool {
        modelKey == Self.modelKey(for: choice) && dimension > 0 && !records.isEmpty
    }

    public func record(kind: VectorSourceKind, sourceID: String) -> EmbeddingRecord? {
        records.first { $0.kind == kind && $0.sourceID == sourceID }
    }

    public func search(
        vector: [Float],
        kind: VectorSourceKind? = nil,
        limit: Int = 10,
        minScore: Float = 0.0
    ) -> [VectorHit] {
        guard !vector.isEmpty, limit > 0 else { return [] }
        let query = EmbeddingMath.normalized(vector)
        guard !query.isEmpty else { return [] }
        let candidates = records.filter { record in
            guard kind == nil || record.kind == kind else { return false }
            return record.vector.count == query.count
        }
        var scored: [VectorHit] = []
        scored.reserveCapacity(candidates.count)
        for record in candidates {
            let score = EmbeddingMath.dot(query, record.vector)
            guard score >= minScore else { continue }
            scored.append(VectorHit(kind: record.kind, sourceID: record.sourceID, score: score))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.kind != rhs.kind { return lhs.kind.rawValue < rhs.kind.rawValue }
            return lhs.sourceID < rhs.sourceID
        }
        return Array(scored.prefix(limit))
    }

    /// Убирает записи, которых нет в актуальном наборе, и записи с недопустимым вектором.
    public mutating func prune(keeping valid: Set<String>, dimension: Int) {
        records = records.filter { valid.contains($0.id) && $0.vector.count == dimension }
        if !records.isEmpty {
            self.dimension = records.first?.vector.count ?? dimension
        }
    }
}

public enum EmbeddingMath {
    /// FNV-1a 64-bit: стабильный между запусками отпечаток текста.
    public static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(format: "%016llx", hash)
    }

    public static func normalized(_ vector: [Float]) -> [Float] {
        var norm: Float = 0
        for value in vector { norm += value * value }
        guard norm > 0 else { return [] }
        let length = sqrtf(norm)
        return vector.map { $0 / length }
    }

    public static func normalized(_ vector: [Double]) -> [Float] {
        normalized(vector.map { Float($0) })
    }

    public static func dot(_ lhs: [Float], _ rhs: [Float]) -> Float {
        guard lhs.count == rhs.count else { return 0 }
        var sum: Float = 0
        for index in lhs.indices {
            sum += lhs[index] * rhs[index]
        }
        return sum
    }
}

/// Документ для индексации: очищенный текст и стабильный отпечаток.
public struct EmbeddingDocument: Equatable, Sendable {
    public var kind: VectorSourceKind
    public var sourceID: String
    public var title: String
    public var text: String
    public var fingerprint: String

    public init(kind: VectorSourceKind, sourceID: String, title: String, text: String) {
        self.kind = kind
        self.sourceID = sourceID
        self.title = title
        self.text = text
        self.fingerprint = EmbeddingMath.fingerprint(text)
    }

    public var recordID: String { "\(kind.rawValue):\(sourceID)" }
}
