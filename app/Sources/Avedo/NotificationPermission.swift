import AvedoCore
import AppKit
import UserNotifications

/// Единая точка запроса разрешения на уведомления.
/// Повторно системный запрос не показывается: если статус уже определён,
/// владелец может открыть настройки уведомлений macOS.
enum NotificationPermission {
    static func requestIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    static func currentStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func statusTitle(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return deskLocalized("Уведомления включены")
        case .denied:
            return deskLocalized("Уведомления выключены в настройках macOS")
        case .notDetermined:
            return deskLocalized("Доступ к уведомлениям ещё не запрошен")
        @unknown default:
            return deskLocalized("Статус уведомлений неизвестен")
        }
    }

    @MainActor
    static func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") else { return }
        NSWorkspace.shared.open(url)
    }
}
