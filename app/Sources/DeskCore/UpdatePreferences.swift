import Foundation

/// Настройки автообновления в UserDefaults приложения.
///
/// Автообновление включено по умолчанию; ключ хранится рядом с остальными
/// настройками окна, а отметка показанных заметок — отдельно, чтобы окно
/// «Что изменилось» появилось ровно один раз для сборки.
public struct UpdatePreferences {
    public static let automaticUpdatesKey = "avedo.updates.automatic"
    public static let shownNotesVersionKey = "avedo.updates.notesShownVersion"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Автообновление: фоновая проверка и загрузка обновления.
    public var automaticUpdates: Bool {
        get {
            guard defaults.object(forKey: Self.automaticUpdatesKey) != nil else { return true }
            return defaults.bool(forKey: Self.automaticUpdatesKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: Self.automaticUpdatesKey)
        }
    }

    /// Заметки этой сборки ещё не показывались.
    ///
    /// Сборка сравнивается парой «версия + номер сборки»: две сборки одной
    /// версии (`0.4.0/7` и `0.4.0/8`) — разные обновления со своими заметками.
    public func shouldPresentNotes(for version: String, build: String) -> Bool {
        guard !version.isEmpty else { return false }
        return defaults.string(forKey: Self.shownNotesVersionKey) != Self.notesKey(version: version, build: build)
    }

    /// Отметить, что заметки сборки показаны.
    public func markNotesPresented(for version: String, build: String) {
        defaults.set(Self.notesKey(version: version, build: build), forKey: Self.shownNotesVersionKey)
    }

    private static func notesKey(version: String, build: String) -> String {
        let trimmedBuild = build.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedBuild.isEmpty ? version : "\(version)/\(trimmedBuild)"
    }
}
