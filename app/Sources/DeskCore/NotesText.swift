import Foundation

/// Текстовая обработка списка и читалки заметок: сниппет строки, диапазоны
/// подсветки поиска и короткая дата списка. Чистые функции без файлов и сети.
public enum NotesText {
    public static let snippetLimit = 92

    /// Сниппет из тела заметки: пробелы и переводы строк схлопываются,
    /// длинный текст обрезается с многоточием.
    public static func snippet(from body: String, limit: Int = snippetLimit) -> String {
        let flat = body
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard limit > 1, flat.count > limit else { return flat }
        let cut = String(flat.prefix(limit - 1)).trimmingCharacters(in: .whitespaces)
        return cut + "…"
    }

    /// Диапазоны совпадений запроса в тексте без учёта регистра. Пробелы в
    /// запросе совпадают с любым пробельным промежутком, как в макете поиска.
    public static func highlightRanges(in text: String, query: String) -> [Range<String.Index>] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !text.isEmpty else { return [] }
        let parts = trimmed
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .map { NSRegularExpression.escapedPattern(for: $0) }
        guard !parts.isEmpty else { return [] }
        let pattern = parts.joined(separator: "\\s+")
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return plainRanges(in: text, query: trimmed)
        }
        let full = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, options: [], range: full).compactMap { match in
            Range(match.range, in: text)
        }
    }

    private static func plainRanges(in text: String, query: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = text.startIndex
        while start < text.endIndex,
              let range = text.range(of: query, options: [.caseInsensitive], range: start..<text.endIndex) {
            result.append(range)
            if range.isEmpty { break }
            start = range.upperBound
        }
        return result
    }

    /// Короткая дата строки списка: время сегодня, «Вчера», иначе день и месяц.
    public static func listDate(
        _ modified: Double,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        guard modified > 0, modified.isFinite else { return "" }
        let date = Date(timeIntervalSince1970: modified)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        if calendar.isDate(date, inSameDayAs: now) {
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: date)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return deskLocalized("Вчера")
        }
        if locale.identifier.lowercased().hasPrefix("ru") {
            formatter.dateFormat = "d MMM"
        } else {
            formatter.dateFormat = "MMM d"
        }
        return formatter.string(from: date)
    }
}
