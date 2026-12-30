import Foundation
import Testing
@testable import Avedo

struct ArtifactFallbackSearchTests {
    @Test func findsFileInTemporaryFolderWithoutSpotlight() throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("Проект", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let file = nested.appendingPathComponent("Свежий отчёт.txt")
        try Data("x".utf8).write(to: file)

        let hits = ArtifactFallbackSearch.search(query: "отчёт", roots: [root], limit: 50)

        #expect(hits.count == 1)
        #expect(resolved(hits.first?.url) == resolved(file))
        #expect(hits.first?.name == "Свежий отчёт.txt")
    }

    @Test func skipsHiddenFilesAndPackages() throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Видимый отчёт.txt")
        try Data("x".utf8).write(to: file)
        let hidden = root.appendingPathComponent(".скрытый отчёт.txt")
        try Data("x".utf8).write(to: hidden)
        let package = root.appendingPathComponent("Пакет.app", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: package.appendingPathComponent("Внутри отчёта.txt"))

        let hits = ArtifactFallbackSearch.search(query: "отчёт", roots: [root], limit: 50)

        #expect(hits.map { resolved($0.url) } == [resolved(file)])
    }

    @Test func doesNotDescendBeyondDepthLimit() throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        var folder = root
        for index in 0...ArtifactFallbackSearch.maxDepth {
            folder.appendPathComponent("Уровень \(index)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("x".utf8).write(to: folder.appendingPathComponent("Глубокий отчёт.txt"))

        let hits = ArtifactFallbackSearch.search(query: "Глубокий", roots: [root], limit: 50)

        #expect(hits.isEmpty)
    }

    @Test func capsResultsAtTheLimit() throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 1...5 {
            try Data("x".utf8).write(to: root.appendingPathComponent("Отчёт \(index).txt"))
        }

        let hits = ArtifactFallbackSearch.search(query: "Отчёт", roots: [root], limit: 2)

        #expect(hits.count == 2)
    }

    @Test func cancellationStopsTheWalk() throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("x".utf8).write(to: root.appendingPathComponent("Отчёт.txt"))

        let hits = ArtifactFallbackSearch.search(
            query: "Отчёт",
            roots: [root],
            limit: 50,
            isCancelled: { true }
        )

        #expect(hits.isEmpty)
    }

    private func makeTempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-fallback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func resolved(_ url: URL?) -> String? {
        url?.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
