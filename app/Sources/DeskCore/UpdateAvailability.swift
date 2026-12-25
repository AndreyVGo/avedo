import Foundation

/// Включено ли автообновление для текущего запуска.
///
/// Автообновление отключается в проверочных и служебных запусках:
/// `--render-dir` рисует снимки окна, а `AVEDO_UPDATE_DISABLED=1` выключает
/// проверку явно. Значения `0`, `false`, `no` и пустая строка означают
/// «не выключено».
public enum UpdateAvailability {
    public static func isEnabled(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        if arguments.contains("--render-dir") {
            return false
        }
        guard let raw = environment["AVEDO_UPDATE_DISABLED"] else { return true }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "", "0", "false", "no":
            return true
        default:
            return false
        }
    }
}
