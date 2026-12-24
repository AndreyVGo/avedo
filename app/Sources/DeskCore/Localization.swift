import Foundation

/// Локализация строки из главного бандла приложения.
/// В тестах и при отсутствии перевода возвращает исходный русский ключ.
public func deskLocalized(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}
