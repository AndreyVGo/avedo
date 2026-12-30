import AppKit

/// Запуск и открытие «Почты», а также переходы в системные настройки.
/// Почта поднимается в фоне: окна и иконки не появляются, пока владелец не откроет их сам.
@MainActor
enum MailApp {
    static let bundleIdentifier = "com.apple.mail"

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    /// Запуск без активации: приложение живёт в фоне.
    static func launchHidden() {
        guard let url = applicationURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
    }

    /// Обычное открытие: поднять окно «Почты» для владельца.
    static func open() {
        guard let url = applicationURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    static func openAutomationSettings() {
        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
    }

    static func openInternetAccounts() {
        openURL("x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")
    }

    static func openURL(_ raw: String) {
        guard let url = URL(string: raw) else { return }
        NSWorkspace.shared.open(url)
    }

    private static var applicationURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }
}

/// Подменяемый запуск «Почты»: тесты не поднимают настоящее приложение.
@MainActor
protocol MailAppLaunching {
    var isMailRunning: Bool { get }
    func launchHidden()
}

@MainActor
struct MailAppLauncher: MailAppLaunching {
    var isMailRunning: Bool { MailApp.isRunning }

    func launchHidden() {
        MailApp.launchHidden()
    }
}
