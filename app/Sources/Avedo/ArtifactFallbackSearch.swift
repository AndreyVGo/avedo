import AvedoCore
import Foundation

/// Резервный поиск по имени, когда Spotlight ещё не проиндексировал файл.
/// Обход идёт только по переданным корням, читаются имена и метаданные;
/// содержимое файлов не открывается.
enum ArtifactFallbackSearch {
    static let maxResults = 50
    static let maxDepth = 8
    static let maxVisitedItems = 20_000

    /// Синхронный обход. `roots` уже проверены вызывающей стороной на
    /// допустимость (не `~/Library`); лишние корни здесь не добавляются.
    static func search(
        query: String,
        roots: [URL],
        limit: Int,
        isCancelled: () -> Bool = { false }
    ) -> [ArtifactSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let cap = max(1, min(limit > 0 ? limit : maxResults, maxResults))
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isPackageKey,
            .contentTypeKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]
        let fm = FileManager.default
        var hits: [ArtifactSearchHit] = []
        var visited = 0

        for root in roots {
            guard !isCancelled(), hits.count < cap else { break }
            let rootPath = root.standardizedFileURL.path
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else { continue }

            while let item = enumerator.nextObject() as? URL {
                if isCancelled() { return [] }
                visited += 1
                if visited > maxVisitedItems { return hits }

                let path = item.standardizedFileURL.path
                guard path.hasPrefix(rootPath + "/") else { continue }
                let depth = path.dropFirst(rootPath.count + 1).split(separator: "/").count
                let values = try? item.resourceValues(forKeys: Set(keys))
                let isDirectory = values?.isDirectory ?? false
                let isPackage = values?.isPackage ?? false

                if isDirectory && depth >= maxDepth {
                    enumerator.skipDescendants()
                }
                guard !isPackage else { continue }
                guard item.lastPathComponent.localizedStandardContains(trimmed) else { continue }

                let kind = values?.contentType?.identifier
                let size = isDirectory ? nil : values?.fileSize.map(Int64.init)
                hits.append(
                    ArtifactSearchHit(
                        path: path,
                        name: item.lastPathComponent,
                        kind: kind,
                        size: size,
                        modified: values?.contentModificationDate
                    )
                )
                if hits.count >= cap { break }
            }
        }

        return hits.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
    }
}

/// Отмена фонового резервного поиска. Читается из фоновой очереди и
/// выставляется на главном акторе.
final class ArtifactFallbackCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
