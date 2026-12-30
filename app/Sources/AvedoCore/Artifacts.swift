import Foundation
import UniformTypeIdentifiers

/// Ссылка на артефакт в файлах задач и договоров: только `id` и `title`,
/// без пути к файлу на диске.
public struct ArtifactLink: Equatable, Codable, Sendable, Identifiable {
    public var id: String
    public var title: String

    public init(id: String, title: String = "") {
        self.id = id
        self.title = title
    }

    /// Канонический ключ записи в файле: `id`, percent-encoded
    /// (всё, кроме `A-Z a-z 0-9 - . _ ~`).
    public var key: String {
        MailLinkKey.encode(id)
    }

    /// Восстанавливает ссылку из сохранённого ключа. Пустой или битый ключ → nil.
    public init?(key: String, title: String = "") {
        guard let raw = MailLinkKey.decode(key) else { return nil }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return nil }
        self.id = id
        self.title = title
    }

    /// Строка для списка в файле: заголовок, а если он пустой — идентификатор.
    public var line: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? id : name
    }
}

/// Локальная запись артефакта. Путь, закладка и метаданные живут только
/// в локальном хранилище и никогда не копируются в файлы задач/договоров.
public struct ArtifactRecord: Codable, Equatable, Sendable, Identifiable {
    /// Стабильный UUID записи (не меняется при обновлении и переименовании).
    public var id: String
    public var title: String
    public var path: String
    /// Закладка для устойчивости к перемещению файла. В JSON кодируется base64.
    public var bookmark: Data?
    /// Идентификатор UTType (`public.folder`, `public.jpeg`, …), если определён.
    public var kind: String?
    /// Размер файла в байтах; для папок — nil.
    public var size: Int64?
    /// Время изменения (Unix seconds).
    public var modified: Double?
    /// Время добавления в коллекцию (Unix seconds).
    public var added: Double

    public init(
        id: String = UUID().uuidString,
        title: String,
        path: String,
        bookmark: Data? = nil,
        kind: String? = nil,
        size: Int64? = nil,
        modified: Double? = nil,
        added: Double = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.title = title
        self.path = path
        self.bookmark = bookmark
        self.kind = kind
        self.size = size
        self.modified = modified
        self.added = added
    }
}

/// Локальное хранилище артефактов. Сами файлы не копируются: хранятся только
/// ссылки (путь + закладка) и метаданные.
public struct ArtifactsMap: Codable, Equatable, Sendable {
    public var entries: [String: ArtifactRecord]

    public init(entries: [String: ArtifactRecord] = [:]) {
        self.entries = entries
    }

    // MARK: - Загрузка и сохранение

    /// Отсутствующий, пустой или битый файл → пустая карта.
    public static func load(from url: URL?) -> ArtifactsMap {
        guard let url, let data = try? Data(contentsOf: url), !data.isEmpty else {
            return ArtifactsMap()
        }
        let decoder = JSONDecoder()
        if let map = try? decoder.decode(ArtifactsMap.self, from: data) {
            return map
        }
        if let entries = try? decoder.decode([String: ArtifactRecord].self, from: data) {
            return ArtifactsMap(entries: entries)
        }
        return ArtifactsMap()
    }

    /// Атомарная запись JSON с правами 0600. Без URL — no-op (false).
    @discardableResult
    public func save(to url: URL?) -> Bool {
        guard let url else { return false }
        do {
            let directory = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Добавление и удаление

    /// Добавляет существующий файл или папку. Если запись с тем же путём или
    /// тем же ресурсом (inode) уже есть — обновляет её и возвращает существующую.
    @discardableResult
    public mutating func add(url: URL) -> ArtifactRecord? {
        guard let info = Self.metadata(for: url) else { return nil }
        let path = Self.standardizedPath(url)
        let title = Self.title(for: url, path: path)
        let bookmark = try? url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        if let existing = artifact(for: url) {
            var updated = existing
            // Тот же файл по другому пути (симлинк): сохраняем исходные путь и имя.
            if Self.standardizedPath(URL(fileURLWithPath: existing.path)) == path {
                updated.title = title
                updated.path = path
                if let bookmark {
                    updated.bookmark = bookmark
                }
            }
            updated.kind = info.kind
            updated.size = info.size
            updated.modified = info.modified
            entries[existing.id] = updated
            return updated
        }
        let record = ArtifactRecord(
            id: UUID().uuidString,
            title: title,
            path: path,
            bookmark: bookmark,
            kind: info.kind,
            size: info.size,
            modified: info.modified,
            added: Date().timeIntervalSince1970
        )
        entries[record.id] = record
        return record
    }

    @discardableResult
    public mutating func add(urls: [URL]) -> [ArtifactRecord] {
        urls.compactMap { add(url: $0) }
    }

    @discardableResult
    public mutating func remove(id: String) -> ArtifactRecord? {
        entries.removeValue(forKey: id)
    }

    // MARK: - Поиск и обновление

    /// URL артефакта: сначала по закладке (переживает переименование/перенос),
    /// затем по сохранённому пути. nil, если файл не найден.
    public func resolve(id: String) -> URL? {
        guard let record = entries[id] else { return nil }
        if let data = record.bookmark, !data.isEmpty {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ), FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        if !record.path.isEmpty, FileManager.default.fileExists(atPath: record.path) {
            return URL(fileURLWithPath: record.path)
        }
        return nil
    }

    /// Обновляет путь, закладку и метаданные по фактическому положению файла.
    /// nil, если файл не найден (запись не удаляется).
    @discardableResult
    public mutating func refresh(id: String) -> ArtifactRecord? {
        guard var record = entries[id],
              let url = resolve(id: id),
              let info = Self.metadata(for: url) else {
            return nil
        }
        let oldPath = Self.standardizedPath(URL(fileURLWithPath: record.path))
        let oldName = URL(fileURLWithPath: record.path).lastPathComponent
        let newPath = Self.standardizedPath(url)
        let newName = Self.title(for: url, path: newPath)
        if record.title == oldName || record.title.isEmpty {
            record.title = newName
        } else if oldPath != newPath, record.title == URL(fileURLWithPath: oldPath).lastPathComponent {
            record.title = newName
        }
        record.path = newPath
        if let bookmark = try? url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            record.bookmark = bookmark
        }
        record.kind = info.kind
        record.size = info.size
        record.modified = info.modified
        entries[id] = record
        return record
    }

    public func record(id: String) -> ArtifactRecord? {
        entries[id]
    }

    /// Запись для URL: по нормализованному пути, затем по ресурсу (inode).
    public func artifact(for url: URL) -> ArtifactRecord? {
        let path = Self.standardizedPath(url)
        if let match = entries.values.first(where: {
            Self.standardizedPath(URL(fileURLWithPath: $0.path)) == path
        }) {
            return match
        }
        guard let key = Self.identityKey(for: url) else { return nil }
        return entries.values
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .first { entry in
                Self.identityKey(for: URL(fileURLWithPath: entry.path)) == key
            }
    }

    /// Все записи: сначала недавно добавленные, затем по времени изменения.
    public func all() -> [ArtifactRecord] {
        entries.values.sorted { lhs, rhs in
            if lhs.added != rhs.added { return lhs.added > rhs.added }
            let lm = lhs.modified ?? 0
            let rm = rhs.modified ?? 0
            if lm != rm { return lm > rm }
            if lhs.title != rhs.title {
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
            return lhs.id < rhs.id
        }
    }

    public func recent(limit: Int = 10) -> [ArtifactRecord] {
        guard limit > 0 else { return [] }
        return Array(all().prefix(limit))
    }

    // MARK: - Метаданные

    struct FileInfo: Equatable, Sendable {
        var kind: String?
        var size: Int64?
        var modified: Double?
    }

    static func metadata(for url: URL) -> FileInfo? {
        let resolved = url.resolvingSymlinksInPath()
        let fm = FileManager.default
        guard let attributes = try? fm.attributesOfItem(atPath: resolved.path) else {
            return nil
        }
        let type = attributes[.type] as? FileAttributeType
        let isDirectory = type == .typeDirectory
        let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970
        let size: Int64?
        if isDirectory {
            size = nil
        } else {
            size = (attributes[.size] as? NSNumber)?.int64Value
        }
        return FileInfo(
            kind: contentTypeIdentifier(for: url, isDirectory: isDirectory),
            size: size,
            modified: modified
        )
    }

    static func contentTypeIdentifier(for url: URL, isDirectory: Bool) -> String? {
        if isDirectory { return UTType.folder.identifier }
        if let values = try? url.resourceValues(forKeys: [.contentTypeKey]),
           let type = values.contentType {
            return type.identifier
        }
        let ext = url.pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            return type.identifier
        }
        return nil
    }

    static func standardizedPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    static func title(for url: URL, path: String) -> String {
        let name = url.lastPathComponent
        return name.isEmpty ? path : name
    }

    /// Идентификатор файла на томе (том + inode): ловит тот же файл через
    /// символическую ссылку и после переименования внутри тома.
    static func identityKey(for url: URL) -> String? {
        let resolved = url.resolvingSymlinksInPath()
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolved.path) else {
            return nil
        }
        guard let number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value else {
            return nil
        }
        let volume = (attributes[.systemNumber] as? NSNumber)?.uint64Value ?? 0
        return "\(volume):\(number)"
    }
}

/// Результат поиска артефакта через Spotlight. Путь файла не копируется,
/// попадает только в память результата.
public struct ArtifactSearchHit: Equatable, Identifiable, Sendable {
    public var path: String
    public var url: URL
    public var name: String
    public var kind: String?
    public var size: Int64?
    public var modified: Date?

    public var id: String { path }

    public init(
        path: String,
        name: String? = nil,
        kind: String? = nil,
        size: Int64? = nil,
        modified: Date? = nil
    ) {
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        self.path = normalized
        self.url = URL(fileURLWithPath: normalized)
        let last = URL(fileURLWithPath: normalized).lastPathComponent
        self.name = name ?? (last.isEmpty ? normalized : last)
        self.kind = kind
        self.size = size
        self.modified = modified
    }

    public init(
        url: URL,
        name: String? = nil,
        kind: String? = nil,
        size: Int64? = nil,
        modified: Date? = nil
    ) {
        self.init(
            path: url.standardizedFileURL.path,
            name: name ?? url.lastPathComponent,
            kind: kind,
            size: size,
            modified: modified
        )
    }
}

public enum ArtifactSearchError: Error, Equatable, Sendable {
    case cancelled
    case timedOut
    case failed(String)
}

/// Поиск файлов по имени через нативные метаданные (Spotlight).
/// `roots` — папки поиска; пустой список означает корни по умолчанию
/// (реализация выбирает разумные пользовательские папки и не включает ~/Library).
/// `completion` вызывается на главном акторе.
@MainActor
public protocol ArtifactSearching: AnyObject {
    func search(
        query: String,
        roots: [URL],
        limit: Int,
        completion: @escaping (Result<[ArtifactSearchHit], ArtifactSearchError>) -> Void
    )

    /// Отменяет текущий поиск; незавершённый запрос получает `.cancelled`.
    func cancel()
}
