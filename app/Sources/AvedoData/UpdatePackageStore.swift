import AvedoCore
import Foundation

/// Скачанный архив обновления и его метаданные рядом со столом.
///
/// Архив лежит в `Application Support/Avedo/updates`, а не в каталоге данных;
/// подпись EdDSA и версия хранятся вместе с ним, чтобы при следующей установке
/// отдать Sparkle ту же самую ленту без повторной загрузки.
public struct PendingUpdatePackageStore {
    public static let metadataFileName = "pending-update.json"

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var metadataURL: URL {
        directory.appendingPathComponent(Self.metadataFileName)
    }

    /// Архив и метаданные найдены и файл архива на месте.
    public func load() -> (package: CachedUpdatePackage, archiveURL: URL)? {
        guard let data = try? Data(contentsOf: metadataURL),
              let package = try? JSONDecoder().decode(CachedUpdatePackage.self, from: data),
              !package.archiveName.isEmpty,
              package.archiveName != ".",
              package.archiveName != "..",
              !package.archiveName.contains("/") else { return nil }
        let archiveURL = directory.appendingPathComponent(package.archiveName)
        guard FileManager.default.fileExists(atPath: archiveURL.path) else { return nil }
        return (package, archiveURL)
    }

    /// Скопировать скачанный архив и записать метаданные атомарно.
    public func save(_ package: CachedUpdatePackage, archiveAt source: URL) throws {
        guard !package.archiveName.isEmpty,
              package.archiveName != ".",
              package.archiveName != "..",
              !package.archiveName.contains("/") else {
            throw AvedoDataError("не сохранён скачанный архив обновления")
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let target = directory.appendingPathComponent(package.archiveName)
            if source.standardizedFileURL != target.standardizedFileURL {
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.copyItem(at: source, to: target)
            }
            try JSONFile.writeAtomically(package, to: metadataURL)
            let existing = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )) ?? []
            for file in existing where file.lastPathComponent.hasPrefix("update-") && file.lastPathComponent != package.archiveName {
                try? FileManager.default.removeItem(at: file)
            }
        } catch {
            throw AvedoDataError("не сохранён скачанный архив обновления")
        }
    }

    /// Убрать метаданные и архивы обновления.
    public func clear() {
        try? FileManager.default.removeItem(at: metadataURL)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        for file in files where file.lastPathComponent.hasPrefix("update-") {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
