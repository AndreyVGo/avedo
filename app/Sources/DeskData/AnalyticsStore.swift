import DeskCore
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
        } catch {
            throw DeskDataError("не записан \(Self.fileName)")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data: Data
        do {
            var encoded = try encoder.encode(file)
            encoded.append(0x0A)
            data = encoded
        } catch {
            throw DeskDataError("не записан \(Self.fileName)")
        }
        do {
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: fileURL.path
            )
        } catch {
            throw DeskDataError("не записан \(Self.fileName)")
        }
    }
}
