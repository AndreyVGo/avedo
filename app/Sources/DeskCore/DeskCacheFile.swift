import Foundation

/// Запись локальных кешей Avedo с закрытыми правами: каталог 0700, файл 0600.
public enum DeskCacheFile {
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
