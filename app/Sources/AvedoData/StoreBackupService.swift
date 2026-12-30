import AvedoCore
import Foundation

public enum StoreBackupError: Error, Equatable, CustomStringConvertible {
    case storeMissing
    case storeEmpty
    case destinationInsideStore
    case archiveMissing
    case archiveEmpty
    case archiveTooLarge
    case notAZip
    case manifestMissing
    case manifestTooLarge
    case manifestInvalid
    case invalidStore(String)
    case unsafePath(String)
    case unsupportedSchema(Int)
    case fileListMismatch(missing: [String], extra: [String])
    case sizeMismatch(String)
    case unsupportedEntry(String)
    case copyFailed(String)
    case archiveFailed(String)
    case extractionFailed(String)
    case safetyCopyFailed(String)
    case replaceFailed(String)

    public var description: String {
        switch self {
        case .storeMissing: "папка Store не найдена"
        case .storeEmpty: "Store пуст или в нём нет settings.json"
        case .destinationInsideStore: "копию нельзя сохранять внутрь Store"
        case .archiveMissing: "архив не найден"
        case .archiveEmpty: "архив пуст"
        case .archiveTooLarge: "архив слишком большой"
        case .notAZip: "это не ZIP-архив"
        case .manifestMissing: "в архиве нет manifest.json"
        case .manifestTooLarge: "manifest.json слишком большой"
        case .manifestInvalid: "manifest.json не читается"
        case .invalidStore(let reason): "Store в архиве не читается: \(reason)"
        case .unsafePath(let path): "небезопасный путь в архиве: \(path)"
        case .unsupportedSchema(let version): "версия копии \(version) не поддерживается"
        case .fileListMismatch(let missing, let extra):
            "файлы не совпадают с manifest.json (нет: \(missing.count), лишних: \(extra.count))"
        case .sizeMismatch(let path): "размер файла не совпадает с manifest.json: \(path)"
        case .unsupportedEntry(let path): "неподдерживаемый файл в Store: \(path)"
        case .copyFailed(let reason): "не удалось скопировать Store: \(reason)"
        case .archiveFailed(let reason): "не удалось собрать архив: \(reason)"
        case .extractionFailed(let reason): "не удалось распаковать архив: \(reason)"
        case .safetyCopyFailed(let reason): "не удалось сохранить резервную копию текущего Store: \(reason)"
        case .replaceFailed(let reason): "не удалось заменить Store: \(reason)"
        }
    }
}

public struct StoreBackupResult: Sendable, Equatable {
    public let archiveURL: URL
    public let fileCount: Int
    public let byteCount: Int

    public init(archiveURL: URL, fileCount: Int, byteCount: Int) {
        self.archiveURL = archiveURL
        self.fileCount = fileCount
        self.byteCount = byteCount
    }
}

public struct StoreRestoreResult: Sendable, Equatable {
    public let fileCount: Int
    public let safetyArchiveURL: URL?

    public init(fileCount: Int, safetyArchiveURL: URL?) {
        self.fileCount = fileCount
        self.safetyArchiveURL = safetyArchiveURL
    }
}

/// Экспорт и восстановление каталога Store через системный `ditto`.
/// Никакой сети, тел заметок/писем и секретов: сервис работает только с
/// файлами Store и manifest.json.
public struct StoreBackupService {
    private let fileManager: FileManager
    private let now: () -> Date
    private let appVersion: String?
    private let dittoURL: URL

    public init(
        fileManager: FileManager = .default,
        now: @escaping () -> Date = { Date() },
        appVersion: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
        dittoURL: URL = URL(fileURLWithPath: "/usr/bin/ditto")
    ) {
        self.fileManager = fileManager
        self.now = now
        self.appVersion = appVersion
        self.dittoURL = dittoURL
    }

    // MARK: - Экспорт

    public func export(store: URL, to destination: URL) throws -> StoreBackupResult {
        let destination = normalizedZipURL(destination)
        guard !isInside(destination, store) else { throw StoreBackupError.destinationInsideStore }

        let staging = fileManager.temporaryDirectory
            .appendingPathComponent("Avedo-backup-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)

        let stagedStore = staging.appendingPathComponent(StoreBackupSchema.storeFolder, isDirectory: true)
        let sourceFiles = try StoreBackupSnapshot.files(in: store, fileManager: fileManager)
        do {
            try fileManager.createDirectory(at: stagedStore, withIntermediateDirectories: true)
            // Пустые tasks/decisions нужны Store при чтении, даже если файлов нет.
            for folder in ["tasks", "decisions"] {
                try fileManager.createDirectory(
                    at: stagedStore.appendingPathComponent(folder, isDirectory: true),
                    withIntermediateDirectories: true
                )
            }
            for file in sourceFiles {
                let source = store.appendingPathComponent(file.path)
                let target = stagedStore.appendingPathComponent(file.path)
                try fileManager.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try fileManager.copyItem(at: source, to: target)
            }
        } catch {
            throw StoreBackupError.copyFailed(error.localizedDescription)
        }

        let copiedFiles = try StoreBackupSnapshot.files(in: stagedStore, fileManager: fileManager)
        let manifest = StoreBackupManifest(
            createdAt: now(),
            appVersion: appVersion,
            files: copiedFiles
        )
        do {
            try writeManifest(manifest, to: staging.appendingPathComponent(StoreBackupSchema.manifestName))
        } catch {
            throw StoreBackupError.archiveFailed(error.localizedDescription)
        }

        try fileManager.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let temporaryZip = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        defer { try? fileManager.removeItem(at: temporaryZip) }

        do {
            try runDitto(
                ["-c", "-k", "--sequesterRsrc", staging.path, temporaryZip.path],
                failure: { StoreBackupError.archiveFailed($0) }
            )
        } catch {
            throw error
        }

        let data = try Data(contentsOf: temporaryZip, options: .mappedIfSafe)
        guard let names = ZipEntryList.names(in: data),
              names.contains(StoreBackupSchema.manifestName),
              names.contains("\(StoreBackupSchema.storeFolder)/\(StoreBackupSchema.markerName)") else {
            throw StoreBackupError.archiveFailed("в архиве нет manifest.json или Store/settings.json")
        }

        do {
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: temporaryZip)
            } else {
                try fileManager.moveItem(at: temporaryZip, to: destination)
            }
        } catch {
            throw StoreBackupError.archiveFailed(error.localizedDescription)
        }

        let size = (try? fileManager.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.intValue ?? 0
        return StoreBackupResult(
            archiveURL: destination,
            fileCount: copiedFiles.count,
            byteCount: size
        )
    }

    // MARK: - Восстановление

    public func restore(from archive: URL, to store: URL) throws -> StoreRestoreResult {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: archive.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw StoreBackupError.archiveMissing
        }
        let archiveSize = (try? fileManager.attributesOfItem(atPath: archive.path)[.size] as? NSNumber)?.intValue ?? 0
        guard archiveSize > 0 else { throw StoreBackupError.archiveEmpty }
        guard archiveSize <= 4_000_000_000 else { throw StoreBackupError.archiveTooLarge }

        let data: Data
        do {
            data = try Data(contentsOf: archive, options: .mappedIfSafe)
        } catch {
            throw StoreBackupError.archiveMissing
        }
        guard let entries = ZipEntryList.entries(in: data) else { throw StoreBackupError.notAZip }
        let names = entries.map(\.name)

        for entry in entries {
            guard StoreBackupPath.normalizedArchiveEntry(entry.name) != nil else {
                throw StoreBackupError.unsafePath(entry.name)
            }
            guard !entry.isSymlink else {
                throw StoreBackupError.unsafePath(entry.name)
            }
        }
        let prefix = try archivePrefix(names)

        let staging = fileManager.temporaryDirectory
            .appendingPathComponent("Avedo-restore-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        try runDitto(
            ["-x", "-k", archive.path, staging.path],
            failure: { StoreBackupError.extractionFailed($0) }
        )

        let root = prefix.isEmpty
            ? staging
            : staging.appendingPathComponent(String(prefix.dropLast()), isDirectory: true)
        let manifestURL = root.appendingPathComponent(StoreBackupSchema.manifestName)
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            throw StoreBackupError.manifestMissing
        }
        let manifestData = try Data(contentsOf: manifestURL)
        guard manifestData.count <= StoreBackupSchema.manifestLimit else {
            throw StoreBackupError.manifestTooLarge
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(StoreBackupManifest.self, from: manifestData) else {
            throw StoreBackupError.manifestInvalid
        }
        if let issue = StoreBackupManifestValidator.validate(manifest) {
            throw error(for: issue)
        }

        let newStore = root.appendingPathComponent(StoreBackupSchema.storeFolder, isDirectory: true)
        let actualFiles = try StoreBackupSnapshot.files(
            in: newStore,
            fileManager: fileManager,
            rejectForbidden: true
        )
        let expected = Dictionary(uniqueKeysWithValues: manifest.files.map { ($0.path, $0.bytes) })
        let actual = Dictionary(uniqueKeysWithValues: actualFiles.map { ($0.path, $0.bytes) })
        let missing = Set(expected.keys).subtracting(actual.keys).sorted()
        let extra = Set(actual.keys).subtracting(expected.keys).sorted()
        guard missing.isEmpty, extra.isEmpty else {
            throw StoreBackupError.fileListMismatch(missing: missing, extra: extra)
        }
        for (path, bytes) in actual where expected[path] != bytes {
            throw StoreBackupError.sizeMismatch(path)
        }
        do {
            _ = try FileAvedoStore(directory: newStore).load()
        } catch {
            throw StoreBackupError.invalidStore("\(error)")
        }

        let safety = try safetyCopy(of: store)
        try replace(store: store, with: newStore)
        return StoreRestoreResult(fileCount: actual.count, safetyArchiveURL: safety)
    }

    // MARK: - Замена

    private func safetyCopy(of store: URL) throws -> URL? {
        do {
            _ = try StoreBackupSnapshot.files(in: store, fileManager: fileManager)
        } catch StoreBackupError.storeMissing {
            // Отсутствующий Store сохранять нечего.
            return nil
        } catch StoreBackupError.storeEmpty {
            // Пустой Store сохранять нечего.
            return nil
        } catch {
            throw StoreBackupError.safetyCopyFailed("\(error)")
        }
        let parent = store.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let url = uniqueURL(
            name: StoreBackupNaming.safetyCopyName(date: now()),
            in: parent
        )
        do {
            _ = try export(store: store, to: url)
            return url
        } catch {
            throw StoreBackupError.safetyCopyFailed(error.localizedDescription)
        }
    }

    private func replace(store: URL, with newStore: URL) throws {
        let parent = store.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let work = parent.appendingPathComponent(".avedo-restore-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
        var preserveWork = false
        defer { if !preserveWork { try? fileManager.removeItem(at: work) } }

        let localStore = work.appendingPathComponent("Store", isDirectory: true)
        do {
            try fileManager.copyItem(at: newStore, to: localStore)
        } catch {
            throw StoreBackupError.copyFailed(error.localizedDescription)
        }

        let oldStore = work.appendingPathComponent("old", isDirectory: true)
        let hadStore = fileManager.fileExists(atPath: store.path)
        var oldMoved = false
        do {
            if hadStore {
                try fileManager.moveItem(at: store, to: oldStore)
                oldMoved = true
            }
            try fileManager.moveItem(at: localStore, to: store)
        } catch {
            // Удаляем только частично созданный новый Store. Если не удалось
            // убрать старый, он всё ещё на месте и трогать его нельзя.
            if oldMoved || !hadStore, fileManager.fileExists(atPath: store.path) {
                try? fileManager.removeItem(at: store)
            }
            var rolledBack = true
            if hadStore, fileManager.fileExists(atPath: oldStore.path) {
                do {
                    try fileManager.moveItem(at: oldStore, to: store)
                } catch {
                    rolledBack = false
                }
            }
            if !rolledBack { preserveWork = true }
            throw StoreBackupError.replaceFailed(
                rolledBack
                    ? error.localizedDescription
                    : "\(error.localizedDescription); old Store: \(oldStore.path)"
            )
        }
        try? fileManager.removeItem(at: oldStore)
    }

    // MARK: - Manifest и архив

    private func writeManifest(_ manifest: StoreBackupManifest, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        var data = try encoder.encode(manifest)
        data.append(0x0A)
        try data.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func archivePrefix(_ names: [String]) throws -> String {
        // Манифест лежит рядом с Store: в корне архива или в одной вложенной
        // папке. Файл Store/manifest.json манифестом не считается.
        let candidates = names.compactMap { name -> String? in
            guard !StoreBackupPath.isMetadata(name) else { return nil }
            if name == StoreBackupSchema.manifestName { return "" }
            guard name.hasSuffix("/\(StoreBackupSchema.manifestName)") else { return nil }
            return String(name.dropLast(StoreBackupSchema.manifestName.count))
        }
        let valid = candidates.filter { prefix in
            let storeEntry = prefix + StoreBackupSchema.storeFolder
            let storePrefix = storeEntry + "/"
            return names.contains(storeEntry) || names.contains { $0.hasPrefix(storePrefix) }
        }
        guard valid.count == 1, let prefix = valid.first else {
            throw StoreBackupError.manifestMissing
        }
        let manifestEntry = prefix + StoreBackupSchema.manifestName
        let storeEntry = prefix + StoreBackupSchema.storeFolder
        let storePrefix = storeEntry + "/"
        let folderEntry = prefix // "Avedo/" у архива с вложенной папкой
        for name in names where !StoreBackupPath.isMetadata(name) {
            let allowed = name == manifestEntry
                || name == storeEntry
                || name == storeEntry + "/"
                || (!folderEntry.isEmpty && name == folderEntry)
                || name.hasPrefix(storePrefix)
            guard allowed else {
                throw StoreBackupError.unsafePath(name)
            }
        }
        return prefix
    }

    private func error(for issue: StoreBackupManifestValidator.Issue) -> StoreBackupError {
        switch issue {
        case .unsupportedSchema(let version): .unsupportedSchema(version)
        case .empty: .manifestInvalid
        case .tooManyFiles: .manifestTooLarge
        case .unsafePath(let path): .unsafePath(path)
        case .duplicate(let path): .unsafePath(path)
        case .negativeSize(let path): .sizeMismatch(path)
        case .missingMarker: .manifestMissing
        }
    }

    private func runDitto(
        _ arguments: [String],
        failure: (String) -> StoreBackupError
    ) throws {
        let process = Process()
        process.executableURL = dittoURL
        process.arguments = arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()
        do {
            try process.run()
        } catch {
            throw failure(error.localizedDescription)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let reason = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw failure(reason.isEmpty ? "ditto \(process.terminationStatus)" : reason)
        }
    }

    private func normalizedZipURL(_ url: URL) -> URL {
        url.pathExtension.lowercased() == "zip" ? url : url.appendingPathExtension("zip")
    }

    private func isInside(_ url: URL, _ directory: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let base = directory.resolvingSymlinksInPath().standardizedFileURL.path
        return path == base || path.hasPrefix(base + "/")
    }

    private func uniqueURL(name: String, in parent: URL) -> URL {
        var url = parent.appendingPathComponent(name)
        guard fileManager.fileExists(atPath: url.path) else { return url }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var index = 2
        while fileManager.fileExists(atPath: url.path) {
            let candidate = ext.isEmpty ? "\(base)-\(index)" : "\(base)-\(index).\(ext)"
            url = parent.appendingPathComponent(candidate)
            index += 1
        }
        return url
    }
}

/// Список файлов Store для manifest.json. Симлинки и необычные файлы
/// отклоняются, служебные `.DS_Store`/`._*`/`__MACOSX` пропускаются.
enum StoreBackupSnapshot {
    static func files(
        in store: URL,
        fileManager: FileManager,
        rejectForbidden: Bool = false
    ) throws -> [StoreBackupFile] {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: store.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw StoreBackupError.storeMissing
        }
        let root = store.standardizedFileURL
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [
                .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
            ],
            options: []
        ) else {
            throw StoreBackupError.storeMissing
        }
        var files: [StoreBackupFile] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [
                .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
            ])
            let path = try relativePath(url, root: root)
            if values.isSymbolicLink == true {
                throw StoreBackupError.unsupportedEntry(path)
            }
            if values.isDirectory == true {
                if StoreBackupPath.isMetadata(path) {
                    enumerator.skipDescendants()
                } else if StoreBackupPath.isForbidden(path) {
                    if rejectForbidden { throw StoreBackupError.unsupportedEntry(path) }
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true else {
                throw StoreBackupError.unsupportedEntry(path)
            }
            if StoreBackupPath.isMetadata(path) { continue }
            if StoreBackupPath.isForbidden(path) {
                if rejectForbidden { throw StoreBackupError.unsupportedEntry(path) }
                continue
            }
            guard let bytes = values.fileSize else {
                throw StoreBackupError.unsupportedEntry(path)
            }
            files.append(StoreBackupFile(path: path, bytes: bytes))
        }
        files.sort { $0.path < $1.path }
        guard files.contains(where: { $0.path == StoreBackupSchema.markerName }) else {
            throw StoreBackupError.storeEmpty
        }
        return files
    }

    private static func relativePath(_ url: URL, root: URL) throws -> String {
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else {
            throw StoreBackupError.unsafePath(path)
        }
        let relative = String(path.dropFirst(rootPath.count))
        guard let normalized = StoreBackupPath.normalized(relative), normalized == relative else {
            throw StoreBackupError.unsafePath(relative)
        }
        return normalized
    }
}
