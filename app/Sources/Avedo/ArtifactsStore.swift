import AppKit
import ApplicationServices
import AvedoCore
import Foundation
import UniformTypeIdentifiers

// MARK: - Spotlight

/// Поиск файлов по имени через NSMetadataQuery: читаются только метаданные
/// Spotlight, содержимое файлов не открывается.
@MainActor
final class SpotlightArtifactSearch: NSObject, ArtifactSearching {
    let roots: [URL]
    let timeout: TimeInterval
    let defaultLimit: Int

    private var query: NSMetadataQuery?
    private var queryRoots: [URL] = []
    private var resultLimit = 50
    private var completion: ((Result<[ArtifactSearchHit], ArtifactSearchError>) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var finished = true
    private var queryText = ""
    private var fallbackCancellation: ArtifactFallbackCancellation?

    /// Пользовательские папки, которые существуют и не лежат в ~/Library.
    nonisolated static func defaultRoots() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL
        let libraryPath = home.appendingPathComponent("Library").standardizedFileURL.path
        return ["Documents", "Downloads", "Desktop"].compactMap { name in
            let url = home.appendingPathComponent(name).standardizedFileURL
            guard url.path != libraryPath, !url.path.hasPrefix(libraryPath + "/") else { return nil }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                return nil
            }
            return url
        }
    }

    init(roots: [URL] = SpotlightArtifactSearch.defaultRoots(), timeout: TimeInterval = 5, limit: Int = 50) {
        self.roots = roots
        self.timeout = timeout
        self.defaultLimit = limit
        super.init()
    }

    func search(
        query text: String,
        roots: [URL],
        limit: Int,
        completion: @escaping (Result<[ArtifactSearchHit], ArtifactSearchError>) -> Void
    ) {
        clearCurrent()
        let requestedRoots = roots.isEmpty ? self.roots : roots
        let effectiveRoots = requestedRoots.filter { Self.isAllowedRoot($0) }
        guard !effectiveRoots.isEmpty else {
            completion(.success([]))
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cap = max(1, min(limit > 0 ? limit : defaultLimit, 200))
        resultLimit = trimmed.isEmpty ? min(cap, 20) : cap
        queryRoots = effectiveRoots
        queryText = trimmed

        let q = NSMetadataQuery()
        q.searchScopes = effectiveRoots
        let recentFirst = NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)
        if trimmed.isEmpty {
            // Пустой запрос — последние изменённые файлы (без папок).
            let notFolder = NSPredicate(format: "kMDItemContentType != %@", UTType.folder.identifier)
            let noType = NSPredicate(format: "kMDItemContentType == nil")
            q.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSCompoundPredicate(orPredicateWithSubpredicates: [notFolder, noType])
            ])
        } else {
            let pattern = "*\(Self.escapeLike(trimmed))*"
            let nameMatch = NSPredicate(format: "kMDItemFSName LIKE[cd] %@", pattern)
            let notHidden = NSPredicate(format: "NOT (kMDItemFSName BEGINSWITH %@)", ".")
            q.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [nameMatch, notHidden])
        }
        q.sortDescriptors = [recentFirst]
        q.valueListAttributes = [
            NSMetadataItemFSNameKey,
            NSMetadataItemPathKey,
            NSMetadataItemFSSizeKey,
            NSMetadataItemFSContentChangeDateKey,
            NSMetadataItemContentTypeKey,
            NSMetadataItemKindKey
        ]

        query = q
        self.completion = completion
        finished = false

        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: .NSMetadataQueryDidFinishGathering,
                object: q,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.finishGathering()
                }
            }
        )
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.fail(.timedOut)
            }
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)

        if !q.start() {
            fail(.failed("Поиск Spotlight не запустился"))
        }
    }

    func cancel() {
        guard let pending = completion else {
            clearCurrent()
            return
        }
        clearCurrent()
        pending(.failure(.cancelled))
    }

    private func finishGathering() {
        guard !finished, let q = query else { return }
        finished = true
        let raw = (0..<q.resultCount).compactMap { q.result(at: $0) as? NSMetadataItem }
        let roots = queryRoots
        let cap = resultLimit
        var seen = Set<String>()
        var hits: [ArtifactSearchHit] = []
        for item in raw {
            guard hits.count < cap else { break }
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  !path.isEmpty else { continue }
            let url = URL(fileURLWithPath: path)
            guard Self.isAllowedResult(url, roots: roots) else { continue }
            let normalized = url.standardizedFileURL.path
            guard seen.insert(normalized).inserted else { continue }
            let name = (item.value(forAttribute: NSMetadataItemFSNameKey) as? String) ?? url.lastPathComponent
            let kind = item.value(forAttribute: NSMetadataItemContentTypeKey) as? String
            let size = (item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber)?.int64Value
            let modified = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
            hits.append(
                ArtifactSearchHit(
                    path: normalized,
                    name: name,
                    kind: kind,
                    size: size,
                    modified: modified
                )
            )
        }
        if hits.isEmpty, !queryText.isEmpty {
            startFallback(query: queryText, roots: roots, limit: cap)
        } else {
            let pending = completion
            clearCurrent()
            pending?(.success(hits))
        }
    }

    /// Spotlight не нашёл файл (например, индекс ещё не обновился).
    /// Продолжаем тот же запрос обходом пользовательских папок.
    private func startFallback(query: String, roots: [URL], limit: Int) {
        let cancellation = ArtifactFallbackCancellation()
        fallbackCancellation = cancellation
        stopQuery()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let hits = ArtifactFallbackSearch.search(
                query: query,
                roots: roots,
                limit: limit,
                isCancelled: { cancellation.isCancelled }
            )
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.finishFallback(hits, cancellation: cancellation)
                }
            }
        }
    }

    private func finishFallback(_ hits: [ArtifactSearchHit], cancellation: ArtifactFallbackCancellation) {
        guard fallbackCancellation === cancellation, !cancellation.isCancelled else { return }
        let pending = completion
        clearCurrent()
        pending?(.success(hits))
    }

    private func fail(_ error: ArtifactSearchError) {
        guard !finished, let pending = completion else { return }
        clearCurrent()
        pending(.failure(error))
    }

    private func stopQuery() {
        timeoutWork?.cancel()
        timeoutWork = nil
        query?.stop()
        query = nil
        queryRoots = []
        let center = NotificationCenter.default
        observers.forEach { center.removeObserver($0) }
        observers.removeAll()
    }

    private func clearCurrent() {
        finished = true
        stopQuery()
        fallbackCancellation?.cancel()
        fallbackCancellation = nil
        queryText = ""
        completion = nil
    }

    private static func escapeLike(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            if character == "\\" || character == "*" || character == "?" {
                out.append("\\")
            }
            out.append(character)
        }
        return out
    }

    private static func isAllowedRoot(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let library = home + "/Library"
        guard path != library, !path.hasPrefix(library + "/") else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private static func isAllowedResult(_ url: URL, roots: [URL]) -> Bool {
        let path = url.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let library = home + "/Library"
        if path == library || path.hasPrefix(library + "/") { return false }
        for root in roots {
            let rootPath = root.standardizedFileURL.path
            guard path.hasPrefix(rootPath + "/") else { continue }
            let relative = String(path.dropFirst(rootPath.count + 1))
            let components = relative.split(separator: "/").map(String.init)
            guard !components.isEmpty else { return false }
            if components.contains(where: { $0.hasPrefix(".") }) { return false }
            if let values = try? url.resourceValues(forKeys: [.isPackageKey]),
               values.isPackage == true {
                return false
            }
            return true
        }
        return false
    }
}

// MARK: - Finder selection

enum FinderPermission: Equatable, Sendable {
    case authorized
    case denied
    case consentRequired
    case unknown
}

enum FinderSelectionError: Error, Equatable, Sendable {
    case notAuthorized
    case consentRequired
    case finderNotRunning
    case timedOut
    case failed(String)
}

/// Выбранные в Finder файлы через Apple Events (JXA/osascript).
/// Разрешение проверяется только в момент явного запроса выбора; на старте
/// приложения и в других местах Finder не опрашивается.
struct FinderSelection: Sendable {
    typealias ScriptRunner = @Sendable (String, TimeInterval) throws -> String
    typealias PermissionCheck = @Sendable (Bool) -> FinderPermission

    static let shared = FinderSelection()

    /// JXA: возвращает JSON-массив POSIX-путей выбранных элементов Finder.
    /// Пустое выделение, отсутствие окна и ошибка `-1728` у selection/posixPath
    /// означают пустой список, а не сбой. Если Finder не запущен, возвращается
    /// `null`: приложение не запускает Finder само.
    static let script = """
    (() => {
      const finder = Application('Finder');
      if (!finder.running()) { return JSON.stringify(null); }
      let paths = [];
      try {
        const items = finder.selection();
        paths = items.map(item => {
          try { return item.posixPath(); } catch (error) { return null; }
        }).filter(path => typeof path === 'string' && path.length > 0);
      } catch (error) {
        const text = String(error && error.message ? error.message : error);
        if (text.indexOf('-1728') === -1 && text.indexOf("Can't get object") === -1) {
          throw error;
        }
      }
      return JSON.stringify(paths);
    })()
    """

    private static let queue = DispatchQueue(
        label: "com.avedo.mac.finder-selection",
        qos: .userInitiated
    )

    private let runner: ScriptRunner
    private let permission: PermissionCheck
    private let timeout: TimeInterval

    init(
        runner: @escaping ScriptRunner = { try FinderSelection.runScript($0, timeout: $1) },
        timeout: TimeInterval = 5,
        permission: @escaping PermissionCheck = { FinderSelection.checkPermission(ask: $0) }
    ) {
        self.runner = runner
        self.timeout = timeout
        self.permission = permission
    }

    /// Статус разрешения Apple Events для `com.apple.finder`.
    /// `ask: true` показывает системный запрос — только по явному действию владельца.
    static func checkPermission(ask: Bool) -> FinderPermission {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
        switch status {
        case noErr:
            return .authorized
        case -1743: // errAEEventNotPermitted
            return .denied
        case -1744: // errAEEventWouldRequireUserConsent
            return .consentRequired
        default:
            return .unknown
        }
    }

    /// Синхронный запрос выбранных путей (выполняется на отдельной очереди).
    /// В UI вызывать асинхронную `selectedURLs`.
    func selectedPaths(askPermission: Bool = false) -> Result<[String], FinderSelectionError> {
        switch permission(askPermission) {
        case .denied:
            return .failure(.notAuthorized)
        case .consentRequired:
            return .failure(.consentRequired)
        case .authorized, .unknown:
            break
        }
        let runner = self.runner
        let timeout = self.timeout
        return Self.queue.sync {
            do {
                let text = try runner(Self.script, timeout)
                return Self.parse(text)
            } catch let error as FinderSelectionError {
                return Self.mapFailure(error)
            } catch {
                return Self.mapFailure(.failed(error.localizedDescription))
            }
        }
    }

    func selectedURLs(askPermission: Bool = false) async -> Result<[URL], FinderSelectionError> {
        let selection = self
        let ask = askPermission
        return await Task.detached(priority: .userInitiated) {
            selection.selectedPaths(askPermission: ask)
        }.value.map { paths in
            paths.map { URL(fileURLWithPath: $0) }
        }
    }

    static func parse(_ text: String) -> Result<[String], FinderSelectionError> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success([]) }
        if trimmed == "null" { return .failure(.finderNotRunning) }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            return .failure(.failed("Некорректный ответ Finder"))
        }
        if object is NSNull { return .failure(.finderNotRunning) }
        guard let raw = object as? [Any] else {
            return .failure(.failed("Некорректный ответ Finder"))
        }
        let paths = raw.compactMap { $0 as? String }.filter { !$0.isEmpty }
        return .success(paths)
    }

    /// `-1728` — нет окна/выделения (пустой успех), `-1743` — отказ в
    /// автоматизации, `-1744` — нужно подтверждение пользователя.
    static func mapFailure(_ error: FinderSelectionError) -> Result<[String], FinderSelectionError> {
        guard case .failed(let message) = error else { return .failure(error) }
        if Self.isNoSelectionMessage(message) { return .success([]) }
        if Self.isNotAuthorizedMessage(message) { return .failure(.notAuthorized) }
        if Self.isConsentRequiredMessage(message) { return .failure(.consentRequired) }
        return .failure(error)
    }

    private static func isNoSelectionMessage(_ text: String) -> Bool {
        text.contains("-1728") || text.localizedCaseInsensitiveContains("Can't get object")
    }

    private static func isNotAuthorizedMessage(_ text: String) -> Bool {
        text.contains("-1743") || text.localizedCaseInsensitiveContains("not authorized")
    }

    private static func isConsentRequiredMessage(_ text: String) -> Bool {
        text.contains("-1744") || text.localizedCaseInsensitiveContains("not allowed to send apple events")
    }

    static func runScript(_ script: String, timeout: TimeInterval) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        let output = ScriptDataBox()
        let error = ScriptDataBox()
        let exited = DispatchSemaphore(value: 0)
        let outputDone = DispatchSemaphore(value: 0)
        let errorDone = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            throw FinderSelectionError.failed(error.localizedDescription)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            output.data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            outputDone.signal()
        }
        DispatchQueue.global(qos: .utility).async {
            error.data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            errorDone.signal()
        }
        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 1)
            }
        }
        defer {
            try? outputPipe.fileHandleForReading.close()
            try? errorPipe.fileHandleForReading.close()
        }
        if outputDone.wait(timeout: .now() + 2) == .timedOut {
            throw FinderSelectionError.timedOut
        }
        _ = errorDone.wait(timeout: .now() + 0.2)
        if timedOut {
            throw FinderSelectionError.timedOut
        }
        guard process.terminationStatus == 0 else {
            let message = String(data: error.data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw FinderSelectionError.failed(message?.isEmpty == false ? message! : "osascript завершился с ошибкой")
        }
        return String(data: output.data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

private final class ScriptDataBox: @unchecked Sendable {
    var data = Data()
}

// MARK: - Artifact actions

struct ArtifactMetadata: Equatable, Sendable {
    var kind: String?
    var kindDescription: String?
    var isDirectory: Bool
    var size: Int64?
    var modified: Date?

    init(
        kind: String? = nil,
        kindDescription: String? = nil,
        isDirectory: Bool = false,
        size: Int64? = nil,
        modified: Date? = nil
    ) {
        self.kind = kind
        self.kindDescription = kindDescription
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }
}

/// Нативные действия с артефактом: открыть, показать в Finder, метаданные.
/// Быстрый просмотр (Quick Look) намеренно не добавлен: QLPreviewPanel требует
/// контроллер и отзывчивую цепочку окна, это задача UI-интеграции.
@MainActor
enum ArtifactActions {
    @discardableResult
    static func open(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        return NSWorkspace.shared.open(url)
    }

    @discardableResult
    static func revealInFinder(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        return true
    }

    static func metadata(for url: URL) -> ArtifactMetadata? {
        let resolved = url.resolvingSymlinksInPath()
        guard let values = try? resolved.resourceValues(forKeys: [
            .isDirectoryKey,
            .contentTypeKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]) else {
            return nil
        }
        let isDirectory = values.isDirectory ?? false
        let type = values.contentType
            ?? (isDirectory ? UTType.folder : UTType(filenameExtension: url.pathExtension))
        let size: Int64?
        if isDirectory {
            size = nil
        } else {
            size = values.fileSize.map { Int64($0) }
        }
        return ArtifactMetadata(
            kind: type?.identifier,
            kindDescription: type?.localizedDescription,
            isDirectory: isDirectory,
            size: size,
            modified: values.contentModificationDate
        )
    }
}
