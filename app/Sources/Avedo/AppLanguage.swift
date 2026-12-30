import AppKit
import AvedoCore
import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case ru
    case en

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ru: deskLocalized("Русский")
        case .en: deskLocalized("English")
        }
    }

    /// Язык по умолчанию: русский, если система на русском; во всех остальных
    /// случаях (включая неподдерживаемые языки) — английский.
    static func resolve(preferred: String?) -> AppLanguage {
        let code = (preferred ?? "").lowercased()
        return code == "ru" || code.hasPrefix("ru-") || code.hasPrefix("ru_") ? .ru : .en
    }

    static var current: AppLanguage {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "avedo.language"), let saved = AppLanguage(rawValue: raw) {
            return saved
        }
        return resolve(preferred: Locale.preferredLanguages.first)
    }

    /// Вызывается один раз при запуске приложения, до первого обращения к
    /// локализованным строкам: фиксирует выбранный язык и приводит к нему
    /// AppleLanguages, чтобы неподдерживаемый системный язык давал английский,
    /// а не русский из CFBundleDevelopmentRegion.
    static func prepareForLaunch() {
        guard !CommandLine.arguments.contains("-AppleLanguages") else { return }
        let defaults = UserDefaults.standard
        let language: AppLanguage
        if let raw = defaults.string(forKey: "avedo.language"), let saved = AppLanguage(rawValue: raw) {
            language = saved
        } else {
            language = resolve(preferred: Locale.preferredLanguages.first)
        }
        defaults.set(language.rawValue, forKey: "avedo.language")
        defaults.set([language.rawValue], forKey: "AppleLanguages")
        defaults.synchronize()
    }

    func apply() {
        let defaults = UserDefaults.standard
        defaults.set(rawValue, forKey: "avedo.language")
        defaults.set([rawValue], forKey: "AppleLanguages")
        defaults.synchronize()
    }

    static func relaunch() {
        let url = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }
}
