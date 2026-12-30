import AvedoCore
import Foundation

public final class FolderMemoryStore: MemoryStoring, @unchecked Sendable {
    private struct CachedNote {
        let modified: Date
        let size: Int
        let title: String
        let body: String
        let haystack: String
    }

    private static let maxFileSize = 512_000

    public let root: URL
    private let files: FileManager
    private let limit = 20
    private let readData: (URL) -> Data?
    private let cacheLock = NSLock()
    private var cache: [String: CachedNote] = [:]

    public init(
        root: URL,
        files: FileManager = .default,
        readData: @escaping (URL) -> Data? = { try? Data(contentsOf: $0) }
    ) {
        self.root = root.standardizedFileURL
        self.files = files
        self.readData = readData
    }

    public func searchAsync(query: String, embedding: EmbeddingChoice) async throws -> [MemoryHit] {
        try Task.checkCancellation()
        return try search(query: query, embedding: embedding)
    }

    public func search(query: String, embedding: EmbeddingChoice) throws -> [MemoryHit] {
        _ = embedding
        let words = query
            .split(whereSeparator: \.isWhitespace)
            .map { String($0).lowercased() }
            .filter { !$0.isEmpty }
        if words.isEmpty { return [] }
        guard let enumerator = files.enumerator(
            at: root,
            includingPropertiesForKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey,
                .contentModificationDateKey,
            ],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }
        var hits: [MemoryHit] = []
        var seen = Set<String>()
        for case let url as URL in enumerator {
            if Self.taskCancelled() {
                throw CancellationError()
            }
            let values = try? url.resourceValues(forKeys: [
                .isSymbolicLinkKey,
                .fileSizeKey,
                .contentModificationDateKey,
            ])
            if values?.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            guard url.pathExtension.lowercased() == "md" else { continue }
            guard let relative = relativePath(url), !isHidden(relative) else { continue }
            let size = values?.fileSize ?? 0
            guard size <= Self.maxFileSize else {
                removeNote(relative)
                continue
            }
            let modified = values?.contentModificationDate ?? .distantPast
            seen.insert(relative)
            let note: CachedNote
            if let cached = cachedNote(relative, modified: modified, size: size) {
                note = cached
            } else {
                guard let data = readData(url), let text = String(data: data, encoding: .utf8) else {
                    removeNote(relative)
                    continue
                }
                let title = Self.noteTitle(text, fallback: url.deletingPathExtension().lastPathComponent)
                let body = Self.body(text)
                note = CachedNote(
                    modified: modified,
                    size: size,
                    title: title,
                    body: body,
                    haystack: (title + "\n" + body).lowercased()
                )
                storeNote(note, for: relative)
            }
            guard words.allSatisfy({ note.haystack.contains($0) }) else { continue }
            hits.append(MemoryHit(
                id: relative,
                title: note.title,
                excerpt: Self.excerpt(title: note.title, body: note.body, word: words[0])
            ))
        }
        pruneCache(keeping: seen)
        hits.sort { left, right in
            let order = left.title.localizedStandardCompare(right.title)
            if order == .orderedSame { return left.id < right.id }
            return order == .orderedAscending
        }
        return Array(hits.prefix(limit))
    }

    private static func taskCancelled() -> Bool {
        withUnsafeCurrentTask { task in
            task?.isCancelled ?? false
        } == true
    }

    private func cachedNote(_ key: String, modified: Date, size: Int) -> CachedNote? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let note = cache[key], note.modified == modified, note.size == size else { return nil }
        return note
    }

    private func storeNote(_ note: CachedNote, for key: String) {
        cacheLock.lock()
        cache[key] = note
        cacheLock.unlock()
    }

    private func removeNote(_ key: String) {
        cacheLock.lock()
        cache.removeValue(forKey: key)
        cacheLock.unlock()
    }

    private func pruneCache(keeping seen: Set<String>) {
        cacheLock.lock()
        cache = cache.filter { seen.contains($0.key) }
        cacheLock.unlock()
    }

    public func read(identifier: String) throws -> MemoryText {
        let url = try file(identifier)
        guard let text = readText(url) else {
            throw MemoryFailure("Заметка вне памяти personal.")
        }
        return MemoryText(
            id: identifier,
            title: Self.noteTitle(text, fallback: url.deletingPathExtension().lastPathComponent),
            text: Self.body(text)
        )
    }

    public func remember(_ draft: MemoryDraft) throws -> String {
        let folder = root.appendingPathComponent("desk", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let slug = Self.slug(draft.slug)
        var url = folder.appendingPathComponent("\(slug)-\(UUID().uuidString.prefix(8)).md")
        for _ in 0 ..< 4 {
            if !files.fileExists(atPath: url.path) { break }
            url = folder.appendingPathComponent("\(slug)-\(UUID().uuidString.prefix(8)).md")
        }
        guard Self.contains(root, url) else {
            throw MemoryFailure("Запись вне памяти personal.")
        }
        try Data(Self.render(draft).utf8).write(to: url, options: .withoutOverwriting)
        return "desk/\(url.lastPathComponent)"
    }

    private func file(_ identifier: String) throws -> URL {
        if identifier.hasPrefix("/") || identifier.contains("\\") {
            throw MemoryFailure("Заметка вне памяти personal.")
        }
        let parts = identifier.split(separator: "/").map(String.init)
        if parts.isEmpty || parts.contains(where: { $0 == "." || $0 == ".." || $0.hasPrefix(".") }) {
            throw MemoryFailure("Заметка вне памяти personal.")
        }
        var url = root
        for part in parts {
            url.appendPathComponent(part)
        }
        url.standardize()
        guard Self.contains(root, url), files.fileExists(atPath: url.path), !isLink(url) else {
            throw MemoryFailure("Заметка вне памяти personal.")
        }
        return url
    }

    private func relativePath(_ url: URL) -> String? {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard path.hasPrefix(prefix) else { return nil }
        let relative = String(path.dropFirst(prefix.count))
        if relative.isEmpty || relative.contains("..") { return nil }
        return relative
    }

    private func isHidden(_ relative: String) -> Bool {
        relative.split(separator: "/").contains { $0.hasPrefix(".") }
    }

    private func isLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private func readText(_ url: URL) -> String? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > Self.maxFileSize { return nil }
        guard let data = readData(url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func contains(_ root: URL, _ url: URL) -> Bool {
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return path == rootPath || path.hasPrefix(prefix)
    }

    static func noteTitle(_ text: String, fallback: String) -> String {
        if let value = frontmatter(text, key: "title"), !value.isEmpty { return value }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("# ") {
                return String(line.dropFirst(2).trimmingCharacters(in: .whitespaces))
            }
        }
        return fallback
    }

    static func body(_ text: String) -> String {
        guard text.hasPrefix("---") else { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.first?.trimmingCharacters(in: .whitespaces) != "---" { return text }
        lines.removeFirst()
        guard let end = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let rest = lines.dropFirst(end + 1).joined(separator: "\n")
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func frontmatter(_ text: String, key: String) -> String? {
        guard text.hasPrefix("---") else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        let prefix = key + ":"
        for line in lines.dropFirst() {
            if line.trimmingCharacters(in: .whitespaces) == "---" { break }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.lowercased().hasPrefix(prefix) else { continue }
            var value = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            return value.replacingOccurrences(of: "\\\"", with: "\"")
        }
        return nil
    }

    static func excerpt(title: String, body: String, word: String) -> String {
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        let line = lines.first { $0.lowercased().contains(word) } ?? title
        if line.count <= 160 { return line }
        return String(line.prefix(160))
    }

    static func slug(_ raw: String) -> String {
        let mapped = raw.map { character -> Character in
            if character.isLetter || character.isNumber || character == "-" || character == "_" {
                return character
            }
            return "-"
        }
        let text = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return text.isEmpty ? "zametka" : text
    }

    static func render(_ draft: MemoryDraft) -> String {
        let title = draft.title
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        return """
        ---
        title: "\(title)"
        type: note
        tags:
          - стол
        ---

        \(draft.body)
        """
    }
}

public enum PersonalMemory {
    /// Путь к конфигу памяти по умолчанию.
    public static func defaultConfigURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("memory.json")
    }

    /// `memoryPath` верхнего уровня или `projects.personal.path`. Ключ `main` не читается.
    public static func resolve(arguments: [String], config: URL? = nil) -> URL? {
        if let index = arguments.firstIndex(of: "--memory"), index + 1 < arguments.count {
            let path = arguments[index + 1]
            if !path.isEmpty, !path.hasPrefix("-") {
                return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            }
        }
        let file = config ?? defaultConfigURL()
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }
        if let path = json["memoryPath"] as? String, !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        guard let projects = json["projects"] as? [String: Any],
              let personal = projects["personal"] as? [String: Any],
              let path = personal["path"] as? String,
              !path.isEmpty
        else {
            return nil
        }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }
}
