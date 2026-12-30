import AvedoCore
import Foundation

public enum ChannelExecutable {
    public static func resolved(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let path = home.appendingPathComponent(".local/bin/wk").path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }
}

public final class CommandChannelStore: ChannelStoring, @unchecked Sendable {
    private let executable: String
    private let runner: any AgentRunning
    private let lock = NSLock()
    private var found: [String: ChannelHit] = [:]

    public init(executable: String, runner: any AgentRunning = ProcessAgentRunner()) {
        self.executable = executable
        self.runner = runner
    }

    public func search(query: String, embedding: EmbeddingChoice) async throws -> [ChannelHit] {
        _ = embedding
        let mail = try await run(["search", "--json", "--kind", "mail", "--limit", "10", query])
        let teams = try await run(["search", "--json", "--kind", "teams", "--limit", "10", query])
        let mailHits = try ChannelJSON.hits(from: mail)
        let teamsHits = try ChannelJSON.hits(from: teams)
        let hits = ChannelHit.limited(mailHits + teamsHits)
        remember(hits)
        return hits
    }

    public func read(identifier: String) async throws -> ChannelText {
        let id = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard stored(id) != nil else {
            throw ChannelFailure("Документ не из списка поиска.")
        }
        return try await show(identifier: id)
    }

    public func show(identifier: String) async throws -> ChannelText {
        let id = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw ChannelFailure("Документ не из списка поиска.")
        }
        let output = try await run(["show", id])
        let title = stored(id)?.title ?? ""
        return ChannelText(id: id, title: title, text: ChannelJSON.text(from: output))
    }

    private func remember(_ hits: [ChannelHit]) {
        lock.lock()
        defer { lock.unlock() }
        found = Dictionary(hits.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    private func stored(_ id: String) -> ChannelHit? {
        lock.lock()
        defer { lock.unlock() }
        return found[id]
    }

    private func run(_ arguments: [String]) async throws -> String {
        switch await runner.run(executable: executable, arguments: arguments, workingDirectory: nil) {
        case .finished(let result) where result.code == 0:
            return result.stdout
        case .finished:
            throw ChannelFailure("Указатель не ответил.")
        case .failed:
            throw ChannelFailure("Не удалось запустить указатель.")
        }
    }
}

enum ChannelJSON {
    static func hits(from output: String) throws -> [ChannelHit] {
        guard let data = output.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["hits"] as? [[String: Any]]
        else {
            throw ChannelFailure("Ответ указателя не принят.")
        }
        return rows.compactMap { row in
            ChannelHit.accepted(
                ChannelDraft(
                    id: string(row["id"]),
                    kind: string(row["kind"]),
                    date: string(row["date"]),
                    title: string(row["title"]),
                    excerpt: string(row["snippet"])
                )
            )
        }
    }

    static func text(from output: String) -> String {
        guard let newline = output.range(of: "\n") else { return "" }
        var body = output[newline.upperBound...]
        if body.first == "\n" {
            body = body.dropFirst()
        }
        return String(body)
    }

    private static func string(_ value: Any?) -> String {
        value as? String ?? ""
    }
}
