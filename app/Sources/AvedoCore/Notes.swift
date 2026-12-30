import Foundation

public struct AvedoNoteFolder: Codable, Equatable, Identifiable, Sendable, Hashable {
    public var id: String
    public var account: String
    public var name: String
    public var parentID: String?

    public init(id: String, account: String, name: String, parentID: String? = nil) {
        self.id = id
        self.account = account
        self.name = name
        self.parentID = parentID
    }
}

public struct AvedoNoteSummary: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var folderID: String
    public var account: String
    public var folderName: String
    public var title: String
    public var created: Double
    public var modified: Double
    public var protected: Bool

    public init(
        id: String,
        folderID: String,
        account: String,
        folderName: String,
        title: String,
        created: Double,
        modified: Double,
        protected: Bool = false
    ) {
        self.id = id
        self.folderID = folderID
        self.account = account
        self.folderName = folderName
        self.title = title
        self.created = created
        self.modified = modified
        self.protected = protected
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Без названия" : trimmed
    }
}

public struct NotesPicture: Equatable, Sendable {
    public var folders: [AvedoNoteFolder]
    public var notes: [AvedoNoteSummary]
    public var foldersLoaded: Bool

    public init(folders: [AvedoNoteFolder], notes: [AvedoNoteSummary], foldersLoaded: Bool = true) {
        self.folders = folders
        self.notes = notes
        self.foldersLoaded = foldersLoaded
    }
}

/// Метаданные вложения заметки из Apple Events (JXA `read`).
/// Файл и размер вложения Apple Events не отдаёт; поля опциональны и пустые не заполняются.
public struct AvedoNoteAttachment: Equatable, Sendable {
    public var id: String?
    public var name: String
    public var contentIdentifier: String?
    public var contentType: String?
    public var url: String?

    public init(
        id: String? = nil,
        name: String = "",
        contentIdentifier: String? = nil,
        contentType: String? = nil,
        url: String? = nil
    ) {
        self.id = id
        self.name = name
        self.contentIdentifier = contentIdentifier
        self.contentType = contentType
        self.url = url
    }
}

public struct AvedoNoteBody: Equatable, Sendable {
    public var id: String
    public var title: String
    public var plaintext: String
    public var html: String?
    public var attachments: Int
    public var summary: AvedoNoteSummary?
    public var attachmentItems: [AvedoNoteAttachment]

    public init(
        id: String,
        title: String,
        plaintext: String,
        html: String? = nil,
        attachments: Int = 0,
        summary: AvedoNoteSummary? = nil,
        attachmentItems: [AvedoNoteAttachment] = []
    ) {
        self.id = id
        self.title = title
        self.plaintext = plaintext
        self.html = html
        self.attachments = max(attachments, attachmentItems.count)
        self.summary = summary
        self.attachmentItems = attachmentItems
    }
}

public enum NotesLink: Equatable, Sendable {
    case notConnected
    case connected(NotesPicture)
}

/// Запись локального индекса заметок (Application Support/Avedo/notes-index.json).
/// Старый JSON без новых полей читается через значения по умолчанию.
public struct NotesIndexEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var folderID: String
    public var account: String
    public var folderName: String
    public var title: String
    public var created: Double
    public var modified: Double
    public var protected: Bool
    public var body: String
    public var bodyDate: Double?
    public var attachments: Int?

    public init(
        id: String,
        folderID: String,
        account: String,
        folderName: String,
        title: String,
        created: Double,
        modified: Double,
        protected: Bool = false,
        body: String,
        bodyDate: Double? = nil,
        attachments: Int? = nil
    ) {
        self.id = id
        self.folderID = folderID
        self.account = account
        self.folderName = folderName
        self.title = title
        self.created = created
        self.modified = modified
        self.protected = protected
        self.body = body
        self.bodyDate = bodyDate
        self.attachments = attachments
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        folderID = try container.decodeIfPresent(String.self, forKey: .folderID) ?? ""
        account = try container.decodeIfPresent(String.self, forKey: .account) ?? ""
        folderName = try container.decodeIfPresent(String.self, forKey: .folderName) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        created = try container.decodeIfPresent(Double.self, forKey: .created) ?? 0
        modified = try container.decodeIfPresent(Double.self, forKey: .modified) ?? 0
        protected = try container.decodeIfPresent(Bool.self, forKey: .protected) ?? false
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        bodyDate = try container.decodeIfPresent(Double.self, forKey: .bodyDate)
        attachments = try container.decodeIfPresent(Int.self, forKey: .attachments)
    }

    public var summary: AvedoNoteSummary {
        AvedoNoteSummary(
            id: id,
            folderID: folderID,
            account: account,
            folderName: folderName,
            title: title,
            created: created,
            modified: modified,
            protected: protected
        )
    }
}

/// Заметка, прочитанная пачкой для фоновой индексации тела.
public struct NotesIndexedNote: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var modified: Double
    public var protected: Bool
    public var body: String

    public init(
        id: String,
        title: String,
        modified: Double,
        protected: Bool = false,
        body: String
    ) {
        self.id = id
        self.title = title
        self.modified = modified
        self.protected = protected
        self.body = body
    }
}

/// Пачка заметок одной папки для фоновой индексации.
public struct NotesIndexedBatch: Equatable, Sendable {
    public var total: Int
    public var notes: [NotesIndexedNote]

    public init(total: Int, notes: [NotesIndexedNote]) {
        self.total = total
        self.notes = notes
    }
}

enum NotesIndex {
    static let limit = 2000
    static let keep = 1500
    static let bodyLimit = 40_000

    static func trimmed(_ entries: [String: NotesIndexEntry]) -> [String: NotesIndexEntry] {
        guard entries.count > limit else { return entries }
        let newest = entries.sorted { lhs, rhs in
            if lhs.value.modified != rhs.value.modified {
                return lhs.value.modified > rhs.value.modified
            }
            return lhs.key < rhs.key
        }
        var kept: [String: NotesIndexEntry] = [:]
        kept.reserveCapacity(keep)
        for item in newest.prefix(keep) {
            kept[item.key] = item.value
        }
        return kept
    }
}

public enum NotesHTML {
    public static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count + 16)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.append(character)
            }
        }
        return result
    }

    public static func html(fromPlain text: String) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        if lines.count == 1 {
            return lines[0].isEmpty ? "<p><br></p>" : "<p>\(escape(lines[0]))</p>"
        }
        return lines.map { line in
            line.isEmpty ? "<p><br></p>" : "<p>\(escape(line))</p>"
        }.joined()
    }

    public static func text(fromHTML html: String) -> String {
        var text = html
        for tag in ["<br>", "<br/>", "<br />", "</p>", "</div>", "</li>"] {
            text = text.replacingOccurrences(of: tag, with: "\n", options: [.caseInsensitive])
        }
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>") else {
            return decodeEntities(text)
        }
        let range = NSRange(text.startIndex..., in: text)
        text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        text = decodeEntities(text)
        while text.contains("\n\n\n") {
            text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: "&nbsp;", with: " ")
        result = result.replacingOccurrences(of: "&lt;", with: "<")
        result = result.replacingOccurrences(of: "&gt;", with: ">")
        result = result.replacingOccurrences(of: "&quot;", with: "\"")
        result = result.replacingOccurrences(of: "&#39;", with: "'")
        result = result.replacingOccurrences(of: "&amp;", with: "&")
        return result
    }
}

@MainActor
public protocol NotesStoring: AnyObject {
    func load(update: @escaping @MainActor (NotesPicture?) -> Void)
    func read(id: String, update: @escaping @MainActor (AvedoNoteBody?) -> Void)
    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (AvedoNoteSummary?) -> Void)
    func show(id: String, update: @escaping @MainActor (Bool) -> Void)
    func update(id: String, title: String, html: String?, update: @escaping @MainActor (AvedoNoteSummary?) -> Void)
    func delete(id: String, update: @escaping @MainActor (Bool) -> Void)
    func move(id: String, folderID: String, update: @escaping @MainActor (AvedoNoteSummary?) -> Void)
    func createFolder(name: String, account: String?, update: @escaping @MainActor (AvedoNoteFolder?) -> Void)
    func ensureFolder(account: String?, parentID: String?, name: String, update: @escaping @MainActor (AvedoNoteFolder?) -> Void)
    func renameFolder(id: String, name: String, update: @escaping @MainActor (AvedoNoteFolder?) -> Void)
    func indexNotes(
        folderID: String,
        offset: Int,
        limit: Int,
        update: @escaping @MainActor (NotesIndexedBatch?) -> Void
    )
}

public extension NotesStoring {
    func update(id: String, title: String, html: String?, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) {
        update(nil)
    }

    func delete(id: String, update: @escaping @MainActor (Bool) -> Void) {
        update(false)
    }

    func move(id: String, folderID: String, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) {
        update(nil)
    }

    func createFolder(name: String, account: String?, update: @escaping @MainActor (AvedoNoteFolder?) -> Void) {
        update(nil)
    }

    func ensureFolder(account: String?, parentID: String?, name: String, update: @escaping @MainActor (AvedoNoteFolder?) -> Void) {
        update(nil)
    }

    func renameFolder(id: String, name: String, update: @escaping @MainActor (AvedoNoteFolder?) -> Void) {
        update(nil)
    }

    func indexNotes(
        folderID: String,
        offset: Int,
        limit: Int,
        update: @escaping @MainActor (NotesIndexedBatch?) -> Void
    ) {
        update(nil)
    }
}

public enum NotesExchange {
    public static func picture(from text: String) -> NotesPicture? {
        guard let object = jsonObject(text) else { return nil }
        var folders: [AvedoNoteFolder] = []
        var seenFolders = Set<String>()
        for item in objects(object["folders"]) {
            guard let folder = folder(item), seenFolders.insert(folder.id).inserted else { continue }
            folders.append(folder)
        }
        var notes: [AvedoNoteSummary] = []
        var seenNotes = Set<String>()
        for item in objects(object["notes"]) {
            guard let note = summary(item), seenNotes.insert(note.id).inserted else { continue }
            notes.append(note)
        }
        folders.sort {
            if $0.account != $1.account { return $0.account < $1.account }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.id < $1.id
        }
        notes.sort(by: noteOrder)
        return NotesPicture(folders: folders, notes: notes)
    }

    public static func summary(from text: String) -> AvedoNoteSummary? {
        guard let object = jsonObject(text) else { return nil }
        if let nested = object["note"] as? [String: Any], let note = summary(nested) {
            return note
        }
        return summary(object)
    }

    public static func folder(from text: String) -> AvedoNoteFolder? {
        guard let object = jsonObject(text) else { return nil }
        if let nested = object["folder"] as? [String: Any], let folder = folder(nested) {
            return folder
        }
        return folder(object)
    }

    public static func body(
        from text: String,
        fallbackID: String? = nil,
        fallback: AvedoNoteSummary? = nil
    ) -> AvedoNoteBody? {
        guard let object = jsonObject(text) else { return nil }
        let source: [String: Any]
        if let nested = object["note"] as? [String: Any] {
            var merged = nested
            for key in ["plaintext", "html", "body", "attachments", "attachmentItems"] {
                if merged[key] == nil, let value = object[key] {
                    merged[key] = value
                }
            }
            source = merged
        } else {
            source = object
        }
        let resolvedSummary = summary(source, fallbackID: fallbackID) ?? fallback
        let id = resolvedSummary?.id ?? fallbackID ?? ""
        guard !id.isEmpty else { return nil }
        let title = resolvedSummary?.title ?? string(source["title"]) ?? string(source["name"]) ?? fallback?.title ?? ""
        let plaintextRaw = string(source["plaintext"]) ?? ""
        let htmlRaw = string(source["html"]) ?? string(source["body"]) ?? ""
        let plaintext: String
        if !plaintextRaw.isEmpty {
            if !htmlRaw.isEmpty, plaintextRaw == htmlRaw, htmlRaw.contains("<") {
                plaintext = NotesHTML.text(fromHTML: plaintextRaw)
            } else {
                plaintext = plaintextRaw
            }
        } else if !htmlRaw.isEmpty {
            plaintext = NotesHTML.text(fromHTML: htmlRaw)
        } else {
            plaintext = ""
        }
        let rawAttachments = source["attachments"]
        let itemsSource: Any?
        if let explicit = source["attachmentItems"] {
            itemsSource = explicit
        } else if rawAttachments is [Any] {
            itemsSource = rawAttachments
        } else {
            itemsSource = nil
        }
        let items = attachmentItems(itemsSource)
        let count = max(attachmentCount(rawAttachments), items.count)
        return AvedoNoteBody(
            id: id,
            title: title,
            plaintext: plaintext,
            html: htmlRaw.isEmpty ? nil : htmlRaw,
            attachments: count,
            summary: resolvedSummary,
            attachmentItems: items
        )
    }

    public static func boolValue(_ text: String?) -> Bool {
        text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
    }

    /// Разбирает ответ операции `index`: `{ok, total, notes: [{id, title, modified, protected, body}]}`.
    /// Поля терпимые: старые/частичные ответы читаются через значения по умолчанию.
    public static func indexedBatch(from text: String) -> NotesIndexedBatch? {
        guard let object = jsonObject(text) else { return nil }
        if let ok = object["ok"], !bool(ok) { return nil }
        let total = int(object["total"])
        var notes: [NotesIndexedNote] = []
        var seen = Set<String>()
        for item in objects(object["notes"]) {
            guard let id = string(item["id"]), !id.isEmpty, seen.insert(id).inserted else { continue }
            let isProtected = bool(item["protected"]) || bool(item["passwordProtected"])
            let rawBody = string(item["body"]) ?? string(item["plaintext"]) ?? ""
            let body: String
            if isProtected {
                body = ""
            } else if rawBody.count > NotesIndex.bodyLimit {
                body = String(rawBody.prefix(NotesIndex.bodyLimit))
            } else {
                body = rawBody
            }
            let title = string(item["title"]) ?? string(item["name"]) ?? ""
            var modified = double(item["modified"])
            if modified == 0 { modified = double(item["modificationDate"]) }
            notes.append(NotesIndexedNote(
                id: id,
                title: title,
                modified: modified,
                protected: isProtected,
                body: body
            ))
        }
        return NotesIndexedBatch(total: max(total, notes.count), notes: notes)
    }

    private static func folder(_ item: [String: Any]) -> AvedoNoteFolder? {
        guard let id = string(item["id"]), !id.isEmpty else { return nil }
        let parent = string(item["parentID"]) ?? string(item["parent"])
        return AvedoNoteFolder(
            id: id,
            account: string(item["account"]) ?? "",
            name: string(item["name"]) ?? "",
            parentID: (parent?.isEmpty ?? true) ? nil : parent
        )
    }

    private static func summary(_ item: [String: Any], fallbackID: String? = nil) -> AvedoNoteSummary? {
        let rawID = string(item["id"]) ?? fallbackID ?? ""
        guard !rawID.isEmpty else { return nil }
        let protected = bool(item["protected"]) || bool(item["passwordProtected"])
        let title = string(item["title"]) ?? string(item["name"]) ?? ""
        return AvedoNoteSummary(
            id: rawID,
            folderID: string(item["folderID"]) ?? "",
            account: string(item["account"]) ?? "",
            folderName: string(item["folderName"]) ?? "",
            title: title,
            created: double(item["created"]),
            modified: double(item["modified"]),
            protected: protected
        )
    }

    private static func noteOrder(_ lhs: AvedoNoteSummary, _ rhs: AvedoNoteSummary) -> Bool {
        if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
        return lhs.id < rhs.id
    }

    private static func jsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data),
              let object = value as? [String: Any] else { return nil }
        return object
    }

    private static func objects(_ value: Any?) -> [[String: Any]] {
        guard let array = value as? [Any] else { return [] }
        return array.compactMap { $0 as? [String: Any] }
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func double(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String, let parsed = Double(text) { return parsed }
        return 0
    }

    private static func bool(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String {
            let lowered = text.lowercased()
            return lowered == "true" || lowered == "1"
        }
        return false
    }

    private static func trimmedString(_ value: Any?) -> String? {
        guard let raw = string(value) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func attachmentItems(_ value: Any?) -> [AvedoNoteAttachment] {
        guard let array = value as? [Any] else { return [] }
        var result: [AvedoNoteAttachment] = []
        for element in array {
            guard let item = element as? [String: Any] else { continue }
            let id = trimmedString(item["id"])
            let name = trimmedString(item["name"]) ?? ""
            let contentIdentifier = trimmedString(item["contentIdentifier"])
            let contentType = trimmedString(item["contentType"])
            let url = trimmedString(item["url"])
            guard !name.isEmpty || contentIdentifier != nil || id != nil else { continue }
            result.append(AvedoNoteAttachment(
                id: id,
                name: name,
                contentIdentifier: contentIdentifier,
                contentType: contentType,
                url: url
            ))
        }
        return result
    }

    private static func attachmentCount(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let array = value as? [Any] { return array.count }
        if let text = value as? String, let parsed = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return parsed
        }
        return 0
    }

    private static func int(_ value: Any?) -> Int {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String, let parsed = Int(text) { return parsed }
        return 0
    }
}
