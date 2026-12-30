import Darwin
import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct GlobalSearchBenchmarkTests {
    private static let words = [
        "договор", "поставка", "проект", "задача", "письмо", "встреча",
        "бюджет", "отчёт", "заметка", "смета", "подрядчик", "согласование",
    ]

    private static func text(_ index: Int, length: Int) -> String {
        var result = ""
        while result.count < length {
            result += words[(index + result.count) % words.count] + " "
        }
        return result
    }

    private struct Synthetic {
        var cards: [WorkCard] = []
        var notesPicture: [AvedoNoteSummary] = []
        var noteEntries: [String: NotesIndexEntry] = [:]
        var mailEntries: [String: MailIndexEntry] = [:]
        var decisions: [Decision] = []
    }

    private static func synthetic(_ total: Int) -> Synthetic {
        var data = Synthetic()
        let cardsCount = total / 4
        let notesCount = total / 4
        let decisionsCount = total / 10
        let mailCount = max(0, total - cardsCount - notesCount - decisionsCount)
        data.cards.reserveCapacity(cardsCount)
        for index in 0 ..< cardsCount {
            data.cards.append(
                WorkCard(
                    id: "T-\(index)",
                    title: "Задача \(index) \(words[index % words.count])",
                    column: .new,
                    quadrant: 1,
                    who: index % 3 == 0 ? "Иван Петров \(index % 50)" : nil,
                    description: text(index, length: 160),
                    branches: [TaskBranch(kind: .custom, name: words[(index + 3) % words.count] + " \(index)")],
                    customFields: ["field": "значение \(index) \(words[index % words.count])"]
                )
            )
        }
        data.notesPicture.reserveCapacity(notesCount)
        data.noteEntries.reserveCapacity(notesCount)
        for index in 0 ..< notesCount {
            let id = "n\(index)"
            let title = "Заметка \(index) \(words[(index + 1) % words.count])"
            let folder = "Папка \(index % 12)"
            let body = text(index + 2, length: 500)
            let summary = AvedoNoteSummary(
                id: id,
                folderID: "f\(index % 12)",
                account: "iCloud",
                folderName: folder,
                title: title,
                created: 1,
                modified: Double(index % 1_000)
            )
            data.notesPicture.append(summary)
            data.noteEntries[id] = NotesIndexEntry(
                id: id,
                folderID: summary.folderID,
                account: summary.account,
                folderName: folder,
                title: title,
                created: 1,
                modified: summary.modified,
                body: body
            )
        }
        data.mailEntries.reserveCapacity(mailCount)
        for index in 0 ..< mailCount {
            let id = "m\(index)"
            data.mailEntries[id] = MailIndexEntry(
                subject: "Письмо \(index) \(words[(index + 4) % words.count])",
                sender: "user\(index % 200)@example.com",
                received: Double(index % 10_000),
                mailboxID: "box",
                messageID: id,
                body: text(index + 5, length: 800)
            )
        }
        data.decisions.reserveCapacity(decisionsCount)
        for index in 0 ..< decisionsCount {
            data.decisions.append(
                Decision(
                    id: "D-\(index)",
                    group: .manage,
                    kind: index % 2 == 0 ? "Выбрать" : "Ждать",
                    title: "Решение \(index) \(words[(index + 6) % words.count])",
                    options: ["Вариант \(index)", words[(index + 7) % words.count]]
                )
            )
        }
        return data
    }

    private static func snapshot(
        _ data: Synthetic,
        cache: GlobalSearchPreparedCache? = nil
    ) -> GlobalSearchSnapshot {
        GlobalSearchSnapshot(
            cards: data.cards,
            notesPicture: data.notesPicture,
            noteEntries: data.noteEntries,
            mailEntries: data.mailEntries,
            legacySemanticMailIDs: [],
            decisions: data.decisions,
            preparedCache: cache,
            cacheKey: cache == nil ? nil : GlobalSearchCacheKey(cards: 1, decisions: 1, notesIndex: 1, notesPicture: 1),
            cacheToken: 0
        )
    }

    // MARK: - Прежнее поведение для сверки

    private static func snippet(_ text: String) -> String {
        let compact = text
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        if compact.count <= 120 { return compact }
        return String(compact.prefix(120)) + "…"
    }

    private static func baselineGroups(
        snapshot: GlobalSearchSnapshot,
        query: String,
        limit: Int
    ) -> [GlobalSearchGroup] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var rankedTasks: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        for (order, card) in snapshot.cards.enumerated() {
            let title = card.title.lowercased()
            let id = card.id.lowercased()
            let rank: Int
            if id.contains(needle) || title.contains(needle) {
                rank = 0
            } else if card.description.lowercased().contains(needle)
                || (card.who?.lowercased().contains(needle) ?? false)
                || card.branches.contains(where: {
                    $0.name.lowercased().contains(needle) || $0.line.lowercased().contains(needle)
                })
                || card.customFields.values.contains(where: { $0.lowercased().contains(needle) }) {
                rank = 1
            } else {
                continue
            }
            let text = card.description.trimmingCharacters(in: .whitespacesAndNewlines)
            let excerpt = !text.isEmpty
                ? snippet(text)
                : (card.who?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            rankedTasks.append((
                rank,
                order,
                GlobalSearchHit(kind: .task, sourceID: card.id, title: card.title, excerpt: excerpt)
            ))
        }
        rankedTasks.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
        let taskHits = Array(rankedTasks.prefix(limit).map(\.hit))

        var byID: [String: AvedoNoteSummary] = [:]
        for note in snapshot.notesPicture {
            byID[note.id] = note
        }
        for entry in snapshot.noteEntries.values where byID[entry.id] == nil {
            byID[entry.id] = entry.summary
        }
        let foundNotes = byID.values.filter { note in
            if needle.isEmpty { return true }
            if note.title.lowercased().contains(needle) { return true }
            if note.folderName.lowercased().contains(needle) { return true }
            if let body = snapshot.noteEntries[note.id]?.body, body.lowercased().contains(needle) {
                return true
            }
            return false
        }
        let sortedNotes = foundNotes.sorted { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            let left = lhs.title.lowercased()
            let right = rhs.title.lowercased()
            if left != right { return left < right }
            return lhs.id < rhs.id
        }
        let noteHits = sortedNotes.prefix(limit).map { summary in
            let body = snapshot.noteEntries[summary.id]?.body ?? ""
            let excerpt = snippet(body)
            return GlobalSearchHit(
                kind: .note,
                sourceID: summary.id,
                title: summary.displayTitle,
                excerpt: excerpt.isEmpty ? summary.folderName : excerpt
            )
        }

        var matchedMail: [(id: String, entry: MailIndexEntry)] = []
        if !needle.isEmpty {
            for (id, entry) in snapshot.mailEntries {
                let subject = entry.subject.lowercased()
                let sender = entry.sender.lowercased()
                let body = entry.body.lowercased()
                guard subject.contains(needle) || sender.contains(needle) || body.contains(needle) else {
                    continue
                }
                matchedMail.append((id, entry))
            }
        }
        matchedMail.sort { $0.entry.received > $1.entry.received }
        var seenMail = Set(matchedMail.map(\.id))
        for id in snapshot.legacySemanticMailIDs.sorted() where seenMail.insert(id).inserted {
            guard let entry = snapshot.mailEntries[id] else { continue }
            matchedMail.append((id, entry))
        }
        let mailHits = matchedMail.prefix(limit).map { item in
            let title = item.entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            let excerpt = MailSnippet.make(from: item.entry.body, limit: 120)
            return GlobalSearchHit(
                kind: .mail,
                sourceID: item.id,
                title: title.isEmpty ? deskLocalized("Без темы") : title,
                excerpt: excerpt.isEmpty ? item.entry.sender : excerpt
            )
        }

        var rankedDecisions: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        if !needle.isEmpty {
            for (order, decision) in snapshot.decisions.enumerated() {
                let title = decision.title.lowercased()
                let id = decision.id.lowercased()
                let rank: Int
                if id.contains(needle) || title.contains(needle) {
                    rank = 0
                } else if decision.kind.lowercased().contains(needle)
                    || decision.options.contains(where: { $0.lowercased().contains(needle) }) {
                    rank = 1
                } else {
                    continue
                }
                let details = ([decision.kind] + decision.options).filter { !$0.isEmpty }
                rankedDecisions.append((
                    rank,
                    order,
                    GlobalSearchHit(
                        kind: .decision,
                        sourceID: decision.id,
                        title: decision.title,
                        excerpt: details.joined(separator: " · ")
                    )
                ))
            }
        }
        rankedDecisions.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
        let decisionHits = Array(rankedDecisions.prefix(limit).map(\.hit))

        return [
            GlobalSearchGroup(kind: .task, hits: taskHits),
            GlobalSearchGroup(kind: .note, hits: noteHits),
            GlobalSearchGroup(kind: .mail, hits: mailHits),
            GlobalSearchGroup(kind: .decision, hits: decisionHits),
        ].filter { !$0.hits.isEmpty }
    }

    private static func caseInsensitiveHitCount(snapshot: GlobalSearchSnapshot, query: String) -> Int {
        let options: String.CompareOptions = [.caseInsensitive]
        var hits = 0
        for card in snapshot.cards {
            if card.id.range(of: query, options: options) != nil
                || card.title.range(of: query, options: options) != nil
                || card.description.range(of: query, options: options) != nil
                || (card.who?.range(of: query, options: options) != nil)
                || card.branches.contains(where: {
                    $0.name.range(of: query, options: options) != nil
                        || $0.line.range(of: query, options: options) != nil
                })
                || card.customFields.values.contains(where: { $0.range(of: query, options: options) != nil }) {
                hits += 1
            }
        }
        for note in snapshot.notesPicture {
            if note.title.range(of: query, options: options) != nil
                || note.folderName.range(of: query, options: options) != nil
                || (snapshot.noteEntries[note.id]?.body.range(of: query, options: options) != nil) {
                hits += 1
            }
        }
        for entry in snapshot.mailEntries.values {
            if entry.subject.range(of: query, options: options) != nil
                || entry.sender.range(of: query, options: options) != nil
                || entry.body.range(of: query, options: options) != nil {
                hits += 1
            }
        }
        for decision in snapshot.decisions {
            if decision.id.range(of: query, options: options) != nil
                || decision.title.range(of: query, options: options) != nil
                || decision.kind.range(of: query, options: options) != nil
                || decision.options.contains(where: { $0.range(of: query, options: options) != nil }) {
                hits += 1
            }
        }
        return hits
    }

    private static func footprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? UInt64(info.phys_footprint) : 0
    }

    private static func milliseconds(_ body: () -> Void) -> Double {
        let start = Date()
        body()
        return Date().timeIntervalSince(start) * 1_000
    }

    // MARK: - Тесты

    @Test func preparedSearchMatchesBaseline() {
        let data = Self.synthetic(200)
        let snapshot = Self.snapshot(data)
        for query in ["договор", "12", "папка", "письмо", "решение", "нет-совпадений"] {
            let expected = Self.baselineGroups(snapshot: snapshot, query: query, limit: 8)
            let actual = GlobalSearchLexicon.groups(snapshot: snapshot, query: query, limit: 8)
            #expect(actual == expected)
        }
    }

    @Test(.disabled("Ручной замер производительности: AVEDO_SEARCH_BENCHMARK=1"))
    func benchmarkMeasuresSyntheticStore() {
        guard ProcessInfo.processInfo.environment["AVEDO_SEARCH_BENCHMARK"] == "1" else { return }
        for total in [5_000, 10_000] {
            let data = Self.synthetic(total)
            let snapshot = Self.snapshot(data)
            let cache = GlobalSearchPreparedCache()
            let cachedSnapshot = Self.snapshot(data, cache: cache)
            let query = "договор 12"
            let warmQueries = ["договор", "поставка", "проект", "задача", "письмо"]

            let baselineStart = Date()
            let baseline = Self.baselineGroups(snapshot: snapshot, query: query, limit: 8)
            let baselineMs = Date().timeIntervalSince(baselineStart) * 1_000

            var baselineWarm = 0.0
            for warm in warmQueries {
                baselineWarm += Self.milliseconds {
                    _ = Self.baselineGroups(snapshot: snapshot, query: warm, limit: 8)
                }
            }

            let caseInsensitiveMs = Self.milliseconds {
                _ = Self.caseInsensitiveHitCount(snapshot: snapshot, query: query)
            }

            let memoryBefore = Self.footprintBytes()
            let start = Date()
            let prepared = GlobalSearchLexicon.groups(snapshot: cachedSnapshot, query: query, limit: 8)
            let coldMs = Date().timeIntervalSince(start) * 1_000
            let memoryAfter = Self.footprintBytes()

            var warm = 0.0
            for warmQuery in warmQueries {
                warm += Self.milliseconds {
                    _ = GlobalSearchLexicon.groups(snapshot: cachedSnapshot, query: warmQuery, limit: 8)
                }
            }

            print(
                "AVEDO_SEARCH_BENCHMARK n=\(total) " +
                "catalog(cards=\(data.cards.count) notes=\(data.notesPicture.count) " +
                "mail=\(data.mailEntries.count) decisions=\(data.decisions.count)) " +
                "baselineCold=\(String(format: "%.1f", baselineMs))ms " +
                "baselineWarmAvg=\(String(format: "%.1f", baselineWarm / Double(warmQueries.count)))ms " +
                "variantB=\(String(format: "%.1f", caseInsensitiveMs))ms " +
                "variantACold=\(String(format: "%.1f", coldMs))ms " +
                "variantAWarmAvg=\(String(format: "%.1f", warm / Double(warmQueries.count)))ms " +
                "memoryBefore=\(String(format: "%.1f", Double(memoryBefore) / 1_048_576))MB " +
                "memoryAfter=\(String(format: "%.1f", Double(memoryAfter) / 1_048_576))MB " +
                "memoryDelta=\(String(format: "%.1f", Double(Int64(memoryAfter) - Int64(memoryBefore)) / 1_048_576))MB " +
                "hits=\(prepared.reduce(0) { $0 + $1.hits.count }) baselineHits=\(baseline.reduce(0) { $0 + $1.hits.count })"
            )
            withExtendedLifetime(cache) {}
        }
    }
}
