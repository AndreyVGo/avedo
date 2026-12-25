import DeskCore
import Foundation

/// Заметки о выпуске, пришедшие из appcast до установки обновления.
///
/// Файл лежит рядом с каталогом стола, в `Application Support/Avedo/updates`,
/// а не в данных стола: это служебное состояние обновления. После запуска
/// новой версии окно «Что изменилось» показывает их один раз.
public struct PendingUpdateNotesStore {
    public static let fileName = "pending-release-notes.json"

    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Нет файла, нет прав или файл битый — заметок нет.
    public func load() -> UpdateReleaseNotes? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let notes = try? JSONDecoder().decode(UpdateReleaseNotes.self, from: data) else {
            return nil
        }
        return notes
    }

    /// Атомарная запись с правами 0600.
    public func save(_ notes: UpdateReleaseNotes) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            var data = try encoder.encode(notes)
            data.append(0x0A)
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: fileURL.path
            )
        } catch {
            throw DeskDataError("не записаны заметки обновления")
        }
    }

    /// Убрать файл после показа; отсутствие файла не ошибка.
    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
