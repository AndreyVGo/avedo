import Foundation

/// Формат резервной копии Store. Версия схемы повышается, если меняется
/// структура manifest.json или правила отбора файлов.
public enum StoreBackupSchema {
    public static let version = 1
    /// Каталог Store внутри архива.
    public static let storeFolder = "Store"
    public static let manifestName = "manifest.json"
    /// Файл-маркер настоящего Store.
    public static let markerName = "settings.json"
    /// Защита от раздутого manifest.json.
    public static let manifestLimit = 4 * 1024 * 1024
    /// Защита от архива с миллионами записей.
    public static let fileLimit = 100_000
}

/// Файл в manifest.json. Путь относительный, через `/`, без `..`.
public struct StoreBackupFile: Codable, Equatable, Sendable {
    public var path: String
    public var bytes: Int

    public init(path: String, bytes: Int) {
        self.path = path
        self.bytes = bytes
    }
}

/// manifest.json рядом с каталогом Store внутри архива.
public struct StoreBackupManifest: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var createdAt: Date
    public var appVersion: String?
    public var files: [StoreBackupFile]

    public init(
        schemaVersion: Int = StoreBackupSchema.version,
        createdAt: Date,
        appVersion: String? = nil,
        files: [StoreBackupFile]
    ) {
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.files = files
    }
}

/// Безопасные относительные пути: без абсолютных путей, `..`, обратных слэшей
/// и пустых компонентов. Так отсекается zip-slip и чужие имена файлов.
public enum StoreBackupPath {
    /// Нормализованный относительный путь или `nil`, если путь небезопасен.
    public static func normalized(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("/"), !value.contains("\\"), !value.contains("\0") else {
            return nil
        }
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        for part in parts {
            guard !part.isEmpty, part != ".", part != ".." else { return nil }
        }
        return parts.joined(separator: "/")
    }

    /// Путь из ZIP: у каталогов допустим завершающий `/`, имя проверяется без него.
    public static func normalizedArchiveEntry(_ raw: String) -> String? {
        var value = raw
        if value.hasSuffix("/") { value.removeLast() }
        return normalized(value)
    }

    /// Служебные файлы Finder и AppleDouble: их можно игнорировать.
    public static func isMetadata(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        if parts.contains("__MACOSX") { return true }
        for part in parts {
            if part == ".DS_Store" { return true }
            if part.hasPrefix("._") { return true }
        }
        return false
    }

    /// Секреты и чужие каталоги не входят в копию Store и не принимаются
    /// из чужого архива.
    public static func isForbidden(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        if parts.contains(".git") { return true }
        if parts.first == "data" { return true }
        return parts.contains { part in
            part == ".env" || part.hasPrefix(".env.")
        }
    }

    public static func isExcluded(_ path: String) -> Bool {
        isMetadata(path) || isForbidden(path)
    }
}

/// Проверка manifest до распаковки файлов и до замены Store.
public enum StoreBackupManifestValidator {
    public enum Issue: Equatable, Sendable {
        case unsupportedSchema(Int)
        case empty
        case tooManyFiles(Int)
        case unsafePath(String)
        case duplicate(String)
        case negativeSize(String)
        case missingMarker
    }

    public static func validate(_ manifest: StoreBackupManifest) -> Issue? {
        guard manifest.schemaVersion == StoreBackupSchema.version else {
            return .unsupportedSchema(manifest.schemaVersion)
        }
        guard !manifest.files.isEmpty else { return .empty }
        guard manifest.files.count <= StoreBackupSchema.fileLimit else {
            return .tooManyFiles(manifest.files.count)
        }
        var seen = Set<String>()
        for file in manifest.files {
            guard let path = StoreBackupPath.normalized(file.path), path == file.path else {
                return .unsafePath(file.path)
            }
            guard !StoreBackupPath.isExcluded(path) else { return .unsafePath(file.path) }
            guard file.bytes >= 0 else { return .negativeSize(file.path) }
            guard seen.insert(path).inserted else { return .duplicate(file.path) }
        }
        guard seen.contains(StoreBackupSchema.markerName) else { return .missingMarker }
        return nil
    }
}

/// Имена файлов копии. Даты передаются снаружи, чтобы тесты не зависели от
/// часового пояса и текущего времени.
public enum StoreBackupNaming {
    public static func exportName(
        date: Date,
        timeZone: TimeZone = .current
    ) -> String {
        "Avedo-\(dateString(date, format: "yyyy-MM-dd", timeZone: timeZone)).zip"
    }

    public static func safetyCopyName(
        date: Date,
        timeZone: TimeZone = .current
    ) -> String {
        "Store-backup-\(dateString(date, format: "yyyy-MM-dd-HHmmss", timeZone: timeZone)).zip"
    }

    private static func dateString(_ date: Date, format: String, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

/// Минимальный разбор центрального каталога ZIP: нужны только имена записей,
/// чтобы отсечь zip-slip до вызова `ditto -x`. ZIP64 не поддерживается.
public enum ZipEntryList {
    public struct Entry: Equatable, Sendable {
        public let name: String
        public let isSymlink: Bool

        public init(name: String, isSymlink: Bool) {
            self.name = name
            self.isSymlink = isSymlink
        }
    }

    private static let endSignature: UInt32 = 0x0605_4B50
    private static let centralSignature: UInt32 = 0x0201_4B50
    private static let endSize = 22
    private static let maxComment = 0xFFFF

    public static func names(in data: Data) -> [String]? {
        entries(in: data)?.map(\.name)
    }

    public static func entries(in data: Data) -> [Entry]? {
        guard let end = findEnd(data) else { return nil }
        let total = Int(readUInt16(data, end + 10))
        let centralSize = Int(readUInt32(data, end + 12))
        let centralOffset = Int(readUInt32(data, end + 16))
        guard total != 0xFFFF, centralSize != 0xFFFF_FFFF, centralOffset != 0xFFFF_FFFF else {
            return nil
        }
        guard total >= 0,
              centralOffset >= 0,
              centralSize >= 0,
              centralOffset + centralSize <= data.count else { return nil }

        let centralEnd = centralOffset + centralSize
        var offset = centralOffset
        var result: [Entry] = []
        result.reserveCapacity(total)
        for _ in 0 ..< total {
            guard offset + 46 <= centralEnd,
                  readUInt32(data, offset) == centralSignature else { return nil }
            let external = readUInt32(data, offset + 38)
            let mode = external >> 16
            let isSymlink = (mode & 0xF000) == 0xA000
            let nameLength = Int(readUInt16(data, offset + 28))
            let extraLength = Int(readUInt16(data, offset + 30))
            let commentLength = Int(readUInt16(data, offset + 32))
            let nameStart = offset + 46
            guard nameLength > 0, nameStart + nameLength <= data.count else { return nil }
            let nameData = data.subdata(in: nameStart ..< (nameStart + nameLength))
            guard let name = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1) else { return nil }
            result.append(Entry(name: name, isSymlink: isSymlink))
            offset = nameStart + nameLength + extraLength + commentLength
        }
        guard offset <= centralEnd else { return nil }
        return result
    }

    private static func findEnd(_ data: Data) -> Int? {
        guard data.count >= endSize else { return nil }
        let last = data.count - endSize
        let first = max(0, data.count - endSize - maxComment)
        var index = last
        while index >= first {
            if readUInt32(data, index) == endSignature {
                return index
            }
            index -= 1
        }
        return nil
    }

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
