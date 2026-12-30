import AvedoCore
import Foundation
import Security

/// Вид текста для Voyage AI: документы индексируются как `.document`,
/// поисковые запросы — как `.query`.
public enum EmbeddingInputType: String, Sendable {
    case query
    case document
}

public struct EmbeddingConfiguration: Equatable, Sendable {
    public var provider: EmbeddingProvider
    public var baseURL: String
    public var model: String
    public var apiKey: String?

    public init(
        provider: EmbeddingProvider,
        baseURL: String,
        model: String,
        apiKey: String? = nil
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
    }

    /// Ключ нужен для Voyage AI и облачного OpenAI; локальные серверы
    /// и свои OpenAI-совместимые адреса работают без него.
    public var requiresKey: Bool {
        EmbeddingProtocol(provider: provider).requiresKey(baseURL: baseURL)
    }
}

public struct EmbeddingProbeResult: Equatable, Sendable {
    public var model: String
    public var dimension: Int
    public var milliseconds: Int

    public init(model: String, dimension: Int, milliseconds: Int) {
        self.model = model
        self.dimension = dimension
        self.milliseconds = milliseconds
    }
}

public enum EmbeddingClientError: Error, Equatable, LocalizedError, Sendable {
    case incomplete(String)
    case invalidURL(String)
    case http(Int, String)
    case invalidResponse
    case emptyEmbedding
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .incomplete(let message):
            return message
        case .invalidURL(let value):
            return deskLocalized("Некорректный адрес сервиса: \(value)")
        case .http(let code, let message):
            return message.isEmpty ? "Сервис ответил кодом \(code)" : "Сервис ответил кодом \(code): \(message)"
        case .invalidResponse:
            return deskLocalized("Ответ сервиса не похож на JSON с эмбеддингами")
        case .emptyEmbedding:
            return deskLocalized("Сервис вернул пустой вектор")
        case .transport(let message):
            return deskLocalized("Не удалось связаться с сервисом: \(message)")
        }
    }
}

/// Универсальный HTTP-клиент эмбеддингов: OpenAI-совместимый протокол
/// (Ollama по адресу `/v1`, LM Studio, OpenAI, свой сервис), Voyage AI
/// (рекомендованный Anthropic) и прежний выбор Ollama с `/api/embed`.
public struct EmbeddingHTTPClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func probe(configuration: EmbeddingConfiguration) async throws -> EmbeddingProbeResult {
        let started = Date()
        let vectors = try await embed(
            ["Проверка подключения Avedo"],
            configuration: configuration,
            inputType: .document
        )
        guard let first = vectors.first, !first.isEmpty else {
            throw EmbeddingClientError.emptyEmbedding
        }
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        return EmbeddingProbeResult(
            model: configuration.model,
            dimension: first.count,
            milliseconds: elapsed
        )
    }

    public func embed(
        _ texts: [String],
        configuration: EmbeddingConfiguration,
        inputType: EmbeddingInputType = .document
    ) async throws -> [[Double]] {
        guard !texts.isEmpty else { return [] }
        let baseURL = configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = configuration.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty, !model.isEmpty else {
            throw EmbeddingClientError.incomplete("Укажите адрес сервиса и имя модели")
        }
        let key = configuration.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if configuration.requiresKey, key.isEmpty {
            throw EmbeddingClientError.incomplete("Для выбранного провайдера нужен ключ API")
        }
        let endpoint = try Self.endpoint(baseURL: baseURL, provider: configuration.provider)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Avedo", forHTTPHeaderField: "User-Agent")
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try Self.body(
            texts: texts,
            model: model,
            provider: configuration.provider,
            inputType: inputType
        )
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw EmbeddingClientError.transport(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            let message = Self.errorMessage(from: data)
            throw EmbeddingClientError.http(status, message)
        }
        return try Self.vectors(from: data, provider: configuration.provider)
    }

    // MARK: - Формат запроса и ответа

    private static func endpoint(baseURL: String, provider: EmbeddingProvider) throws -> URL {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        let value: String
        if provider == .ollama {
            if trimmed.hasSuffix("/api/embed") {
                value = trimmed
            } else if trimmed.hasSuffix("/api") {
                value = trimmed + "/embed"
            } else {
                value = trimmed + "/api/embed"
            }
        } else if trimmed.hasSuffix("/embeddings") {
            value = trimmed
        } else {
            value = trimmed + "/embeddings"
        }
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            throw EmbeddingClientError.invalidURL(baseURL)
        }
        return url
    }

    private static func body(
        texts: [String],
        model: String,
        provider: EmbeddingProvider,
        inputType: EmbeddingInputType
    ) throws -> Data {
        var payload: [String: Any] = [
            "model": model,
            "input": texts,
        ]
        if provider == .voyage {
            payload["input_type"] = inputType.rawValue
        }
        return try JSONSerialization.data(withJSONObject: payload, options: [])
    }

    private static func vectors(from data: Data, provider: EmbeddingProvider) throws -> [[Double]] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw EmbeddingClientError.invalidResponse
        }
        if provider == .ollama {
            if let embeddings = object["embeddings"] as? [[Any]] {
                let vectors = embeddings.map { row in row.compactMap { ($0 as? NSNumber)?.doubleValue } }
                guard vectors.allSatisfy({ !$0.isEmpty }) else { throw EmbeddingClientError.emptyEmbedding }
                return vectors
            }
            if let single = object["embedding"] as? [Any] {
                let vector = single.compactMap { ($0 as? NSNumber)?.doubleValue }
                guard !vector.isEmpty else { throw EmbeddingClientError.emptyEmbedding }
                return [vector]
            }
            throw EmbeddingClientError.invalidResponse
        }
        guard let rows = object["data"] as? [[String: Any]] else {
            throw EmbeddingClientError.invalidResponse
        }
        let sorted = rows.sorted { lhs, rhs in
            let li = (lhs["index"] as? NSNumber)?.intValue ?? 0
            let ri = (rhs["index"] as? NSNumber)?.intValue ?? 0
            return li < ri
        }
        let vectors = sorted.map { row -> [Double] in
            guard let values = row["embedding"] as? [Any] else { return [] }
            return values.compactMap { ($0 as? NSNumber)?.doubleValue }
        }
        guard !vectors.isEmpty, vectors.allSatisfy({ !$0.isEmpty }) else {
            throw EmbeddingClientError.emptyEmbedding
        }
        return vectors
    }

    private static func errorMessage(from data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300).description ?? ""
        }
        if let error = object["error"] {
            if let message = error as? String { return message }
            if let nested = error as? [String: Any], let message = nested["message"] as? String { return message }
        }
        if let message = object["message"] as? String { return message }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300).description ?? ""
    }
}

/// Ключи API хранятся только в связке ключей macOS, в `settings.json` и git
/// попадает лишь выбор провайдера, адрес и модель.
public enum EmbeddingKeychain {
    private static let service = "com.avedo.mac.embeddings"

    @discardableResult
    public static func save(_ key: String, provider: EmbeddingProvider) -> Bool {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return remove(provider: provider)
        }
        guard let data = value.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return true }
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    /// Ключ OpenAI-совместимого протокола: сначала запись `api`, затем старые
    /// записи `openai` и `lmstudio`, оставшиеся от прежнего выбора провайдера.
    public static func loadOpenAICompatibleKey() -> String {
        for provider in [EmbeddingProvider.api, .openAI, .lmStudio] {
            let value = load(provider: provider)
            if !value.isEmpty { return value }
        }
        return ""
    }

    public static func load(provider: EmbeddingProvider) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return ""
        }
        return value
    }

    @discardableResult
    public static func remove(provider: EmbeddingProvider) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

/// Адаптер AvedoData для AvedoCore: берёт ключ из связки ключей и отправляет
/// тексты через универсальный HTTP-клиент. Вызывается только явной индексацией
/// или смысловым поиском по уже построенному индексу.
public struct HTTPEmbeddingCalculator: EmbeddingCalculating {
    private let client: EmbeddingHTTPClient

    public init(client: EmbeddingHTTPClient = EmbeddingHTTPClient()) {
        self.client = client
    }

    public func embed(
        texts: [String],
        choice: EmbeddingChoice,
        purpose: EmbeddingPurpose
    ) async throws -> [[Double]] {
        let key = EmbeddingKeychain.load(provider: choice.provider)
        let configuration = EmbeddingConfiguration(
            provider: choice.provider,
            baseURL: choice.resolvedBaseURL,
            model: choice.resolvedModel,
            apiKey: key.isEmpty ? nil : key
        )
        return try await client.embed(
            texts,
            configuration: configuration,
            inputType: purpose == .query ? .query : .document
        )
    }
}
