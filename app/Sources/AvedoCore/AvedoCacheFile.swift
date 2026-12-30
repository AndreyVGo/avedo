import Foundation

/// Снимок в дисковом кеше Avedo с временем загрузки.
public protocol AvedoCacheEntry: Codable {
    var loadedAt: Double { get }
}

/// Запись локальных кешей Avedo с закрытыми правами: каталог 0700, файл 0600.
public enum AvedoCacheFile {
    public static let defaultMaxAge: TimeInterval = 7 * 24 * 3600

    public static func defaultURL(override: URL?, fileName: String, hasStore: Bool) -> URL? {
        if let override { return override }
        guard hasStore else { return nil }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent(fileName)
    }

    public static func read<Entry: AvedoCacheEntry>(
        _ type: Entry.Type,
        from url: URL?,
        maxAge: TimeInterval = defaultMaxAge,
        now: Date = Date()
    ) -> Entry? {
        guard let url,
              let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        let age = now.timeIntervalSince1970 - entry.loadedAt
        guard age >= 0, age <= maxAge else { return nil }
        return entry
    }

    public static func writeEntry<Entry: Encodable>(_ entry: Entry, to url: URL?) {
        guard let url, let data = try? JSONEncoder().encode(entry) else { return }
        write(data, to: url)
    }

    public static func remove(at url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    public static func write(_ data: Data, to url: URL) {
        let directory = url.deletingLastPathComponent()
        let manager = FileManager.default
        try? manager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        do {
            try data.write(to: url, options: .atomic)
            try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // Кеш — вспомогательный файл: ошибка записи не должна ронять приложение.
        }
    }
}
