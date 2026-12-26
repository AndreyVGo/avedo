import Foundation

/// Ссылка `avedo://search?q=...` для Shortcuts/URL и разбор её запроса.
public enum SearchURL {
    public static let scheme = "avedo"
    public static let host = "search"

    /// `nil` — это не ссылка поиска Avedo; `""` — ссылка без запроса.
    public static func query(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == scheme,
              components.host?.lowercased() == host else {
            return nil
        }
        let value = components.queryItems?.first(where: { $0.name == "q" })?.value ?? ""
        return normalize(value)
    }

    public static func normalize(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Мост запроса из Siri/Shortcuts/URL до панели поиска. Запрос, пришедший
/// раньше панели, ждёт в очереди (и в UserDefaults на случай запуска
/// приложения из Shortcuts) и отдаётся один раз после `attach`.
@MainActor
public final class SearchRequestBridge {
    public static let shared = SearchRequestBridge()
    public static let defaultsKey = "avedo.pendingSearchQuery"

    /// Подготовка перед выдачей запроса: приложение открывает основное окно
    /// и вызывает completion. Без неё запрос отдаётся сразу (тесты и предпросмотр).
    public typealias Activation = @MainActor (@escaping @MainActor () -> Void) -> Void

    private let defaults: UserDefaults?
    private var pending: String?
    private var handler: ((String) -> Void)?
    private var waitingForWindow = false

    public init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
    }

    /// Показывает основное окно до того, как панель получит запрос.
    public var activate: Activation?

    public var hasPending: Bool { pending != nil || waitingForWindow }

    /// Запоминает запрос; если панель уже привязана, сразу отдаёт его.
    public func submit(_ query: String) {
        pending = SearchURL.normalize(query)
        defaults?.set(pending, forKey: Self.defaultsKey)
        deliverIfReady()
    }

    /// Привязывает панель после готовности модели и отдаёт ждущий запрос
    /// один раз. Сохранённое значение из UserDefaults читается при запуске.
    public func attach(handler: @escaping (String) -> Void) {
        self.handler = handler
        if pending == nil, let stored = defaults?.string(forKey: Self.defaultsKey) {
            pending = SearchURL.normalize(stored)
        }
        deliverIfReady()
    }

    public func detach() {
        handler = nil
    }

    /// Одноразовое потребление запроса: для тестов и запуска.
    @discardableResult
    public func takePending() -> String? {
        let value = pending
        pending = nil
        defaults?.removeObject(forKey: Self.defaultsKey)
        return value
    }

    private func deliverIfReady() {
        guard handler != nil else { return }
        guard let activate else {
            guard let value = takePending() else { return }
            handler?(value)
            return
        }
        guard !waitingForWindow, let value = takePending() else { return }
        waitingForWindow = true
        activate { [weak self] in
            guard let self else { return }
            self.waitingForWindow = false
            // Пока окно открывалось, мог прийти более новый запрос.
            let latest = self.takePending() ?? value
            self.handler?(latest)
            if self.pending != nil {
                self.deliverIfReady()
            }
        }
    }
}
