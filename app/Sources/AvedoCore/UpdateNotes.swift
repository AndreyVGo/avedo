import Foundation

/// Текст заметок о выпуске из appcast.
///
/// Заметки приходят из appcast item (`<description>`) или с отдельной ссылки
/// release notes. Внутри они делятся на языковые разделы заголовками
/// `### English` и `### Русский`; окно «Что изменилось» показывает раздел на
/// языке интерфейса.
///
/// Заметки относятся к конкретной сборке: у двух сборок может быть одна
/// короткая версия (`0.4.0`) и разные номера сборки (`7` и `8`), поэтому окно
/// показывается только после запуска той сборки, для которой заметки сохранены.
public struct UpdateReleaseNotes: Equatable, Sendable, Codable {
    /// Версия обновления из appcast (`sparkle:shortVersionString`).
    public var version: String
    /// Номер сборки обновления из appcast (`sparkle:version`).
    /// У файлов, сохранённых до появления поля, его нет.
    public var buildVersion: String?
    /// Полный текст заметок, как он пришёл из appcast.
    public var text: String

    public init(version: String, text: String, buildVersion: String? = nil) {
        self.version = version
        self.text = text
        self.buildVersion = buildVersion
    }

    /// Тело заметок для языка интерфейса (`ru` или `en`).
    public func body(languageCode: String) -> String {
        UpdateReleaseNotesText.section(for: languageCode, in: text)
    }
}

/// Разбор языковых разделов заметок о выпуске.
public enum UpdateReleaseNotesText {
    /// Разделы по кодам языков: `en` и `ru`.
    public static func sections(in text: String) -> [String: String] {
        var collected: [String: [String]] = [:]
        var current: String?
        for line in text.components(separatedBy: "\n") {
            if let language = languageHeading(line) {
                current = language
                if collected[language] == nil {
                    collected[language] = []
                }
                continue
            }
            if let current {
                collected[current, default: []].append(line)
            }
        }
        if collected.isEmpty {
            let whole = trimmed(text)
            guard !whole.isEmpty else { return [:] }
            return ["en": whole, "ru": whole]
        }
        var result: [String: String] = [:]
        for (language, lines) in collected {
            let body = trimmed(lines.joined(separator: "\n"))
            if !body.isEmpty {
                result[language] = body
            }
        }
        return result
    }

    /// Тело заметок для языка: нужный раздел, иначе другой раздел, иначе весь текст.
    public static func section(for languageCode: String, in text: String) -> String {
        let sections = sections(in: text)
        let code = languageCode.lowercased().hasPrefix("ru") ? "ru" : "en"
        if let body = sections[code] {
            return body
        }
        if let body = sections[code == "ru" ? "en" : "ru"] {
            return body
        }
        return trimmed(text)
    }

    /// Заголовок раздела языка. Принимает `### English` и `### Русский`
    /// (с любым числом решёток и без учёта регистра), а также `en` и `ru`.
    static func languageHeading(_ line: String) -> String? {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        guard trimmedLine.hasPrefix("#") else { return nil }
        let title = trimmedLine
            .drop(while: { $0 == "#" })
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
        switch title {
        case "english", "en":
            return "en"
        case "русский", "ru":
            return "ru"
        default:
            return nil
        }
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
