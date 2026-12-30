import AppIntents
import AvedoCore
import Foundation

/// «Найти в Avedo»: Siri/Shortcuts передают запрос в мост, приложение
/// открывает панель поиска. Сеть и Store не трогаются.
struct FindInAvedoIntent: AppIntent {
    static var title: LocalizedStringResource = "Найти в Avedo"
    static var description: IntentDescription = IntentDescription("Открыть поиск Avedo с запросом.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Запрос")
    var query: String

    init() {}

    init(query: String) {
        self.query = query
    }

    func perform() async throws -> some IntentResult {
        let value = query
        await MainActor.run {
            SearchRequestBridge.shared.submit(value)
        }
        return .result()
    }
}

/// Фразы «Найти в Avedo» и английская локализация живут в
/// `AppShortcuts.strings`; фраза обязана содержать имя приложения.
struct AvedoAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: FindInAvedoIntent(),
            phrases: ["Найти в \(.applicationName)"],
            shortTitle: "Найти в Avedo",
            systemImageName: "magnifyingglass"
        )
    }
}
