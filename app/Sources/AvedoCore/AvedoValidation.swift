import Foundation

/// Проверка форм справочников: ошибки возвращаются текстом для показа
/// рядом с полем, чтобы не сохранять заведомо битые контакты.
public enum AvedoValidation {
    /// Простая проверка адреса почты: одна `@`, непустые части,
    /// домен с точкой и без пробелов. Это не полная RFC-грамматика,
    /// а защита от «123» и случайных опечаток в поле почты.
    public static func isValidEmail(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return true }
        guard !value.contains(where: { $0.isWhitespace }),
              value.filter({ $0 == "@" }).count == 1 else {
            return false
        }
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty, !domain.isEmpty else { return false }
        guard !domain.hasPrefix("."), !domain.hasSuffix("."),
              domain.contains(".") else {
            return false
        }
        let labels = domain.split(separator: ".")
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return false }
        return true
    }

    /// Текст ошибки для поля почты; пустое поле допустимо, если поле необязательное.
    public static func emailError(_ raw: String, required: Bool = false) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return required ? "Впишите почту" : nil
        }
        return isValidEmail(value) ? nil : "Почта должна быть в формате name@example.com"
    }

    /// Телефон: пустое поле допустимо; допустимы цифры, пробелы, скобки,
    /// `+`, `-` и точка, при этом цифр должно быть не меньше пяти.
    public static func phoneError(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let allowed = CharacterSet(charactersIn: "0123456789+()- .")
        guard value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return deskLocalized("Телефон может содержать цифры, пробелы, скобки, + и -")
        }
        let digits = value.filter(\.isNumber)
        return digits.count >= 5 ? nil : "В телефоне должно быть не меньше пяти цифр"
    }
}
