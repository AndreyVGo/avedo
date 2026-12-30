import Foundation

/// Протокол сервиса эмбеддингов, который владелец выбирает в настройках.
/// Ollama, LM Studio и OpenAI — шаблоны адреса и модели OpenAI-совместимого
/// протокола, а не отдельные провайдеры.
public enum EmbeddingProtocol: String, CaseIterable, Identifiable, Sendable {
    case openAICompatible
    case voyage

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .openAICompatible: deskLocalized("OpenAI-совместимый API")
        case .voyage: deskLocalized("Voyage AI (Anthropic)")
        }
    }

    /// Провайдер, который записывается в настройку для этого протокола.
    public var provider: EmbeddingProvider {
        switch self {
        case .openAICompatible: .api
        case .voyage: .voyage
        }
    }

    /// Прежние значения Ollama, LM Studio и OpenAI читаются как
    /// OpenAI-совместимый протокол: у них тот же `/v1/embeddings`.
    public init(provider: EmbeddingProvider) {
        self = provider == .voyage ? .voyage : .openAICompatible
    }

    /// Ключ нужен облачным сервисам: Voyage AI и OpenAI по адресу api.openai.com.
    /// Локальные серверы и свои OpenAI-совместимые адреса работают без ключа.
    public func requiresKey(baseURL: String) -> Bool {
        if self == .voyage { return true }
        return Self.host(of: baseURL) == "api.openai.com"
    }

    /// Хост адреса без учёта регистра; nil для неполного адреса.
    public static func host(of baseURL: String) -> String? {
        let value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        return URLComponents(string: value)?.host?.lowercased()
    }
}

/// Шаблоны «Заполнить из»: адрес и модель популярных OpenAI-совместимых
/// сервисов. Шаблон подставляет значения в поля, а не становится провайдером.
public enum EmbeddingServicePreset: String, CaseIterable, Identifiable, Sendable {
    case manual
    case ollama
    case lmStudio = "lmstudio"
    case openAI = "openai"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .manual: deskLocalized("Вручную")
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .openAI: "OpenAI"
        }
    }

    public var baseURL: String {
        switch self {
        case .manual: ""
        case .ollama: "http://127.0.0.1:11434/v1"
        case .lmStudio: "http://127.0.0.1:1234/v1"
        case .openAI: "https://api.openai.com/v1"
        }
    }

    public var model: String {
        switch self {
        case .manual: ""
        case .ollama: "bge-m3"
        case .lmStudio: "text-embedding-nomic-embed-text-v1.5"
        case .openAI: "text-embedding-3-small"
        }
    }

    /// Провайдер, с которым шаблон уходит в настройку: прежние `.openAI` и
    /// `.lmStudio` уже говорят на `/embeddings`, поэтому остаются; собственный
    /// `/api/embed` Ollama и Voyage AI уступают место `api`.
    public func provider(startingFrom stored: EmbeddingProvider) -> EmbeddingProvider {
        switch stored {
        case .openAI, .lmStudio: stored
        case .api, .ollama, .voyage: .api
        }
    }

    /// Шаблон, которому соответствуют текущие адрес и модель; nil — значения введены вручную.
    public static func matching(baseURL: String, model: String) -> EmbeddingServicePreset? {
        let address = normalize(baseURL)
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, !name.isEmpty else { return nil }
        return allCases.first { preset in
            preset != .manual && normalize(preset.baseURL) == address && preset.model == name
        }
    }

    private static func normalize(_ baseURL: String) -> String {
        var value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }
}

/// Что не так с адресом сервиса в черновике.
public enum EmbeddingAddressProblem: Equatable, Sendable {
    /// Адрес пуст: сохранять нечего, но и ругаться не на что.
    case missing
    /// Адрес не начинается с `http`/`https` или не содержит хост.
    case invalid
}

/// Черновик настройки эмбеддингов: то, что владелец видит в форме.
/// В файлы стола не попадает; сохраняется только допустимое состояние.
public struct EmbeddingDraft: Equatable, Sendable {
    /// Провайдер, который будет записан в настройку.
    public var provider: EmbeddingProvider
    public var baseURL: String
    public var model: String
    public var apiKey: String

    public init(
        provider: EmbeddingProvider = .api,
        baseURL: String = "",
        model: String = "",
        apiKey: String = ""
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
    }

    public init(choice: EmbeddingChoice, apiKey: String = "") {
        self.init(
            provider: choice.provider,
            baseURL: choice.baseURL,
            model: choice.name,
            apiKey: apiKey
        )
    }

    public var service: EmbeddingProtocol { EmbeddingProtocol(provider: provider) }

    public var trimmedBaseURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedModel: String {
        model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var addressProblem: EmbeddingAddressProblem? {
        let value = trimmedBaseURL
        if value.isEmpty { return .missing }
        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return .invalid
        }
        return nil
    }

    /// Ошибка для показа под полем адреса; пустой адрес ошибку не даёт.
    public var addressError: String? {
        addressProblem == .invalid
            ? deskLocalized("Адрес сервиса не подходит: нужен http:// или https:// с хостом.")
            : nil
    }

    public var keyIsRequired: Bool {
        service.requiresKey(baseURL: trimmedBaseURL)
    }

    /// Ошибка для показа под полем ключа, когда сервис без ключа не пустит.
    public var keyError: String? {
        keyIsRequired && trimmedAPIKey.isEmpty
            ? deskLocalized("Для выбранного провайдера нужен ключ API.")
            : nil
    }

    /// Сохранять можно только полный и допустимый адрес, модель и нужный ключ.
    public var isSavable: Bool {
        addressProblem == nil && !trimmedModel.isEmpty && keyError == nil
    }

    public var choice: EmbeddingChoice {
        EmbeddingChoice(provider: provider, name: trimmedModel, baseURL: trimmedBaseURL)
    }

    /// Нужно ли писать черновик: он допустим и отличается от сохранённого
    /// выбора или ключа в связке ключей.
    public func needsSave(comparedTo choice: EmbeddingChoice, storedKey: String) -> Bool {
        guard isSavable else { return false }
        let saved = EmbeddingChoice(
            provider: choice.provider,
            name: choice.name.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: choice.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        return self.choice != saved
            || trimmedAPIKey != storedKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
