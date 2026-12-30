import AvedoCore
import Foundation

/// Чтение и запись `analytics.json` в каталоге стола.
/// Отдельный файл, потому что конфигурация отчётов может быть большой,
/// а `settings.json` переписывается на каждое действие навигации.
public struct AnalyticsStore {
    public static let fileName = "analytics.json"

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL {
        directory.appendingPathComponent(Self.fileName)
    }

    /// Нет файла, нет прав на чтение или файл битый — пустая конфигурация.
    /// Ошибка чтения не поднимается: раздел «Статистика» должен открываться.
    public func load() -> AnalyticsFile {
        guard let data = try? Data(contentsOf: fileURL) else { return .empty }
        guard let file = try? JSONDecoder().decode(AnalyticsFile.self, from: data) else {
            return .empty
        }
        return file
    }

    /// Атомарная запись с правами 0600. Ключи отсортированы, конец строки — `\n`.
    public func save(_ file: AnalyticsFile) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONFile.writeAtomically(file, to: fileURL)
        } catch {
            throw AvedoDataError("не записан \(Self.fileName)")
        }
    }
}
