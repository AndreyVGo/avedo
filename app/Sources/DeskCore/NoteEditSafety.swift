import Foundation

/// Можно ли править заметку простым текстом, не потеряв вложения и
/// форматирование. Правка пишет HTML заново из открытого текста, поэтому
/// безопасны только заметки без вложений и с простыми контейнерами
/// (`div`, `p`, `br`, `span` без атрибутов).
public enum NoteEditSafety: Equatable, Sendable {
    public enum Protection: Equatable, Sendable {
        case attachments
        case formatting
    }

    /// Обычный текст: правка разрешена.
    case editable
    /// Вложения или форматирование: правится только в «Заметках».
    case protected(Protection)
    /// Защита паролем: не правится вовсе.
    case locked
    /// HTML ещё не прочитан, форматирование не проверить: осторожный отказ.
    case unknown

    public var canEdit: Bool { self == .editable }

    /// Можно прочитать заметку из «Заметок» и уточнить формат (`html` ещё нет).
    public var allowsEditingAttempt: Bool {
        self == .editable || self == .unknown
    }

    public var isReadOnly: Bool { !canEdit }

    /// Текст отказа для уведомления; `nil` для обычной заметки.
    public var refusalText: String? {
        switch self {
        case .editable: nil
        case .locked: deskLocalized("Защищённую паролем заметку изменить нельзя.")
        case .protected:
            deskLocalized("Заметка содержит вложения или форматирование — откройте её в «Заметках».")
        case .unknown:
            deskLocalized("Форматирование заметки не проверено — откройте её в «Заметках».")
        }
    }

    // MARK: - Классификация

    /// Заметка по уже прочитанному телу, записи индекса и списку.
    /// `body` передаётся только для той же заметки, иначе `nil`.
    public static func inspect(
        body: DeskNoteBody?,
        entry: NotesIndexEntry?,
        summary: DeskNoteSummary?
    ) -> NoteEditSafety {
        let protected = summary?.protected == true
            || entry?.protected == true
            || body?.summary?.protected == true
        let attachments = max(
            body?.attachments ?? 0,
            max(body?.attachmentItems.count ?? 0, entry?.attachments ?? 0)
        )
        let html: String?
        if let body,
           let value = body.html,
           value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !body.plaintext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Текст есть, а HTML пуст: формат не прочитан, писать тело нельзя.
            html = nil
        } else {
            html = body?.html
        }
        return classify(html: html, attachments: attachments, protected: protected)
    }

    public static func classify(html: String?, attachments: Int, protected: Bool) -> NoteEditSafety {
        if protected { return .locked }
        if attachments > 0 { return .protected(.attachments) }
        guard let html else { return .unknown }
        return containsFormatting(html) ? .protected(.formatting) : .editable
    }

    /// Есть ли в HTML разметка сверх простого текста.
    public static func containsFormatting(_ html: String) -> Bool {
        var text = html
        if text.contains("<!--") {
            guard let regex = try? NSRegularExpression(pattern: "(?s)<!--.*?-->") else { return true }
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            if text.contains("<!--") { return true }
        }
        var index = text.startIndex
        while let open = text[index...].firstIndex(of: "<") {
            guard let close = text[open...].firstIndex(of: ">") else { return true }
            let inner = text[text.index(after: open)..<close]
            index = text.index(after: close)
            let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let tag = tagName(trimmed) else { return true }
            guard plainTags.contains(tag.name) else { return true }
            if !tag.rest.isEmpty, tag.rest != "/" { return true }
        }
        return false
    }

    /// Контейнеры, которые не несут форматирования.
    private static let plainTags: Set<String> = ["div", "p", "br", "span"]

    private static func tagName(_ inner: String) -> (name: String, rest: String)? {
        guard !inner.isEmpty else { return nil }
        if inner.hasPrefix("!") || inner.hasPrefix("?") {
            // Комментарии уже удалены; прочее объявление документа — разметка.
            return nil
        }
        var body = inner
        if body.hasPrefix("/") { body.removeFirst() }
        let name = body.prefix { $0.isLetter || $0.isNumber }
        guard !name.isEmpty else { return nil }
        let rest = body.dropFirst(name.count).trimmingCharacters(in: .whitespaces)
        return (name.lowercased(), rest)
    }
}
