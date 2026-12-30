import AppKit

/// Открытие системных приложений из «Настроек»: только стандартный запуск macOS.
enum SystemApp {
    static let remindersBundleIdentifier = "com.apple.reminders"
    static let notesBundleIdentifier = "com.apple.Notes"

    static func open(bundleIdentifier: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }
        NSWorkspace.shared.openApplication(
            at: url,
            configuration: NSWorkspace.OpenConfiguration()
        ) { _, _ in }
    }
}
