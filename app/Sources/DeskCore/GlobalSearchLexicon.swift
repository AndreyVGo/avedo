import Foundation

/// Снимок локальных данных для словесного поиска. Собирается на главном
/// акторе, а фильтрация и сортировка идут в неглавном контексте.
public struct GlobalSearchSnapshot: Sendable {
    public var cards: [WorkCard]
    public var notesPicture: [DeskNoteSummary]
    public var noteEntries: [String: NotesIndexEntry]
    public var mailEntries: [String: MailIndexEntry]
    /// Смысловые письма из поиска почты, если ключ запроса совпадает.
    public var legacySemanticMailIDs: Set<String>
    public var decisions: [Decision]

    public init(
        cards: [WorkCard],
        notesPicture: [DeskNoteSummary],
        noteEntries: [String: NotesIndexEntry],
        mailEntries: [String: MailIndexEntry],
        legacySemanticMailIDs: Set<String>,
        decisions: [Decision]
    ) {
        self.cards = cards
        self.notesPicture = notesPicture
        self.noteEntries = noteEntries
        self.mailEntries = mailEntries
        self.legacySemanticMailIDs = legacySemanticMailIDs
        self.decisions = decisions
    }

    @MainActor
    public static func capture(model: DeskModel, query: String) -> GlobalSearchSnapshot {
        model.loadNotesIndexIfNeeded()
        let needle = GlobalSearchLexicon.normalize(query)
        let mailKey = "\(needle)|\(MailFilter.Scope.all.rawValue)|false"
        return GlobalSearchSnapshot(
            cards: model.cards,
            notesPicture: model.notesPicture?.notes ?? [],
            noteEntries: model.notesIndexEntries,
            mailEntries: model.mailIndexEntries,
            legacySemanticMailIDs: model.semanticMailQueryKey == mailKey ? model.semanticMailIDs : [],
            decisions: model.decisions
        )
    }
}

/// Словесный поиск по снимку: те же правила, что у модели, но без обращения
/// к ней и без главного актора.
public enum GlobalSearchLexicon {
    public static func groups(
        snapshot: GlobalSearchSnapshot,
        query: String,
        limit: Int
    ) -> [GlobalSearchGroup] {
        let needle = normalize(query)
        let groups = [
            GlobalSearchGroup(kind: .task, hits: taskHits(cards: snapshot.cards, needle: needle, limit: limit)),
            GlobalSearchGroup(
                kind: .note,
                hits: noteHits(
                    picture: snapshot.notesPicture,
                    entries: snapshot.noteEntries,
                    query: needle,
                    limit: limit
                )
            ),
            GlobalSearchGroup(
                kind: .mail,
                hits: mailHits(
                    entries: snapshot.mailEntries,
                    legacySemanticIDs: snapshot.legacySemanticMailIDs,
                    query: needle,
                    limit: limit
                )
            ),
            GlobalSearchGroup(
                kind: .decision,
                hits: decisionHits(decisions: snapshot.decisions, needle: needle, limit: limit)
            ),
        ]
        return groups.filter { !$0.hits.isEmpty }
    }

    public static func normalize(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - Задачи

    public static func taskHits(cards: [WorkCard], needle: String, limit: Int) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var ranked: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        for (order, card) in cards.enumerated() {
            let title = card.title.lowercased()
            let id = card.id.lowercased()
            let rank: Int
            if id.contains(needle) || title.contains(needle) {
                rank = 0
            } else if cardMatches(card, needle: needle) {
                rank = 1
            } else {
                continue
            }
            ranked.append((
                rank,
                order,
                GlobalSearchHit(
                    kind: .task,
                    sourceID: card.id,
                    title: card.title,
                    excerpt: taskExcerpt(card)
                )
            ))
        }
        ranked.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
        return Array(ranked.prefix(limit).map(\.hit))
    }

    private static func cardMatches(_ card: WorkCard, needle: String) -> Bool {
        if card.description.lowercased().contains(needle) { return true }
        if let who = card.who, who.lowercased().contains(needle) { return true }
        if card.branches.contains(where: {
            $0.name.lowercased().contains(needle) || $0.line.lowercased().contains(needle)
        }) { return true }
        if card.customFields.values.contains(where: { $0.lowercased().contains(needle) }) { return true }
        return false
    }

    private static func taskExcerpt(_ card: WorkCard) -> String {
        let text = card.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return snippet(text) }
        return card.who?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    // MARK: - Заметки

    public static func noteHits(
        picture: [DeskNoteSummary],
        entries: [String: NotesIndexEntry],
        query: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        let needle = normalize(query)
        guard limit > 0 else { return [] }
        var byID: [String: DeskNoteSummary] = [:]
        for note in picture {
            byID[note.id] = note
        }
        for entry in entries.values where byID[entry.id] == nil {
            byID[entry.id] = entry.summary
        }
        let found = byID.values.filter { note in
            if needle.isEmpty { return true }
            if note.title.lowercased().contains(needle) { return true }
            if note.folderName.lowercased().contains(needle) { return true }
            if let body = entries[note.id]?.body, body.lowercased().contains(needle) {
                return true
            }
            return false
        }
        let sorted = found.sorted { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            let left = lhs.title.lowercased()
            let right = rhs.title.lowercased()
            if left != right { return left < right }
            return lhs.id < rhs.id
        }
        return sorted.prefix(limit).map { summary in
            let body = entries[summary.id]?.body ?? ""
            let excerpt = snippet(body)
            return GlobalSearchHit(
                kind: .note,
                sourceID: summary.id,
                title: summary.displayTitle,
                excerpt: excerpt.isEmpty ? summary.folderName : excerpt
            )
        }
    }

    // MARK: - Письма

    public static func mailHits(
        entries: [String: MailIndexEntry],
        legacySemanticIDs: Set<String>,
        query: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        let needle = normalize(query)
        guard !needle.isEmpty, limit > 0 else { return [] }
        var matched: [(id: String, entry: MailIndexEntry)] = []
        for (id, entry) in entries {
            let subject = entry.subject.lowercased()
            let sender = entry.sender.lowercased()
            let body = entry.body.lowercased()
            guard subject.contains(needle) || sender.contains(needle) || body.contains(needle) else {
                continue
            }
            matched.append((id, entry))
        }
        matched.sort { $0.entry.received > $1.entry.received }
        var seen = Set(matched.map(\.id))
        for id in legacySemanticIDs.sorted() where seen.insert(id).inserted {
            guard let entry = entries[id] else { continue }
            matched.append((id, entry))
        }
        return matched.prefix(limit).map { item in
            let title = item.entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            let excerpt = MailSnippet.make(from: item.entry.body, limit: 120)
            return GlobalSearchHit(
                kind: .mail,
                sourceID: item.id,
                title: title.isEmpty ? deskLocalized("Без темы") : title,
                excerpt: excerpt.isEmpty ? item.entry.sender : excerpt
            )
        }
    }

    // MARK: - Решения

    public static func decisionHits(decisions: [Decision], needle: String, limit: Int) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var ranked: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        for (order, decision) in decisions.enumerated() {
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
            ranked.append((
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
        ranked.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
        return Array(ranked.prefix(limit).map(\.hit))
    }

    private static func snippet(_ text: String) -> String {
        let compact = text
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        if compact.count <= 120 { return compact }
        return String(compact.prefix(120)) + "…"
    }
}

/// Правило отбора смысловых совпадений для панели: не ниже абсолютного и
/// относительного порога, не больше пяти строк на группу, без дублей.
public enum GlobalSearchSemanticPolicy {
    public static let minimumScore: Float = 0.45
    public static let relativeDelta: Float = 0.10
    public static let maxPerGroup = 5
    public static let minimumInformativeLength = 3

    /// Короткие и неинформативные запросы не спрашивают смысловой сервис.
    public static func isInformative(_ query: String) -> Bool {
        let count = query.unicodeScalars.reduce(into: 0) { total, scalar in
            if CharacterSet.alphanumerics.contains(scalar) { total += 1 }
        }
        return count >= minimumInformativeLength
    }

    public static func select(
        _ hits: [SemanticHit],
        existing: Set<String>,
        limitPerKind: Int = maxPerGroup
    ) -> [SemanticHit] {
        guard !hits.isEmpty, limitPerKind > 0 else { return [] }
        var byKind: [GlobalSearchKind: [SemanticHit]] = [:]
        for hit in hits {
            byKind[GlobalSearchKind(vector: hit.kind), default: []].append(hit)
        }
        var selected: [SemanticHit] = []
        var seen = existing
        for kind in GlobalSearchKind.allCases {
            guard let candidates = byKind[kind], !candidates.isEmpty else { continue }
            let top = candidates.map(\.score).max() ?? 0
            let threshold = max(minimumScore, top - relativeDelta)
            var count = 0
            for hit in candidates.sorted(by: {
                $0.score != $1.score ? $0.score > $1.score : $0.sourceID < $1.sourceID
            }) {
                guard hit.score >= threshold else { continue }
                let id = "\(kind.rawValue):\(hit.sourceID)"
                guard seen.insert(id).inserted else { continue }
                selected.append(hit)
                count += 1
                if count >= limitPerKind { break }
            }
        }
        return selected
    }
}
