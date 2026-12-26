import Foundation

/// Ключ подготовленного текста поиска: меняется при любом изменении карточек,
/// решений, индекса заметок или их списка. В JSON/Store не пишется.
struct GlobalSearchCacheKey: Equatable, Sendable {
    var cards: Int
    var decisions: Int
    var notesIndex: Int
    var notesPicture: Int
}

/// Кэш предвычисленного нормализованного текста (вариант A). Хранится в памяти
/// модели, строится в фоновом потоке первого поиска и заменяется при смене
/// версии данных. Потокобезопасен: поиск идёт вне главного актора.
final class GlobalSearchPreparedCache: @unchecked Sendable {
    private let lock = NSLock()
    private var key: GlobalSearchCacheKey?
    private var token = -1
    private var prepared: GlobalSearchPrepared?

    func prepared(
        for key: GlobalSearchCacheKey,
        token: Int,
        build: () -> GlobalSearchPrepared
    ) -> GlobalSearchPrepared {
        lock.lock()
        if let prepared, self.key == key {
            lock.unlock()
            return prepared
        }
        // Старый текст освобождаем до сборки нового, чтобы не держать две копии.
        prepared = nil
        self.key = nil
        lock.unlock()
        let built = build()
        lock.lock()
        if token >= self.token {
            self.key = key
            self.token = token
            self.prepared = built
        }
        lock.unlock()
        return built
    }

    func reset() {
        lock.lock()
        prepared = nil
        key = nil
        token = -1
        lock.unlock()
    }
}

/// Предвычисленный нормализованный поисковый текст. Строится один раз на
/// версию данных; запросы сравнивают needle с готовыми строками без `lowercased()`.
struct GlobalSearchPrepared: Sendable {
    struct BranchEntry: Sendable {
        let name: String
        let line: String
    }

    struct TaskEntry: Sendable {
        let id: String
        let title: String
        let excerpt: String
        let idLower: String
        let titleLower: String
        let descriptionLower: String
        let whoLower: String?
        let branches: [BranchEntry]
        let fields: [String]
    }

    struct NoteEntry: Sendable {
        let id: String
        let displayTitle: String
        let folderName: String
        let titleLower: String
        let folderLower: String
        let bodyLower: String
        let excerpt: String
        let modified: Double
    }

    struct MailEntry: Sendable {
        let id: String
        let title: String
        let excerpt: String
        let subjectLower: String
        let senderLower: String
        let bodyLower: String
        let received: Double
    }

    struct DecisionEntry: Sendable {
        let id: String
        let title: String
        let excerpt: String
        let idLower: String
        let titleLower: String
        let kindLower: String
        let options: [String]
    }

    let tasks: [TaskEntry]
    let notes: [NoteEntry]
    let mails: [MailEntry]
    let decisions: [DecisionEntry]
    let mailByID: [String: MailEntry]

    init(snapshot: GlobalSearchSnapshot) {
        self.init(
            cards: snapshot.cards,
            notesPicture: snapshot.notesPicture,
            noteEntries: snapshot.noteEntries,
            mailEntries: snapshot.mailEntries,
            decisions: snapshot.decisions
        )
    }

    init(
        cards: [WorkCard],
        notesPicture: [DeskNoteSummary] = [],
        noteEntries: [String: NotesIndexEntry] = [:],
        mailEntries: [String: MailIndexEntry] = [:],
        decisions: [Decision]
    ) {
        var tasks: [TaskEntry] = []
        tasks.reserveCapacity(cards.count)
        for card in cards {
            let excerpt: String
            let description = card.description.trimmingCharacters(in: .whitespacesAndNewlines)
            if !description.isEmpty {
                excerpt = GlobalSearchLexicon.snippet(description)
            } else {
                excerpt = card.who?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            tasks.append(
                TaskEntry(
                    id: card.id,
                    title: card.title,
                    excerpt: excerpt,
                    idLower: card.id.lowercased(),
                    titleLower: card.title.lowercased(),
                    descriptionLower: card.description.lowercased(),
                    whoLower: card.who?.lowercased(),
                    branches: card.branches.map {
                        BranchEntry(name: $0.name.lowercased(), line: $0.line.lowercased())
                    },
                    fields: card.customFields.values.map { $0.lowercased() }
                )
            )
        }
        self.tasks = tasks

        var byID: [String: DeskNoteSummary] = [:]
        for note in notesPicture {
            byID[note.id] = note
        }
        for entry in noteEntries.values where byID[entry.id] == nil {
            byID[entry.id] = entry.summary
        }
        var notes: [NoteEntry] = []
        notes.reserveCapacity(byID.count)
        for note in byID.values {
            let body = noteEntries[note.id]?.body ?? ""
            let excerpt = GlobalSearchLexicon.snippet(body)
            notes.append(
                NoteEntry(
                    id: note.id,
                    displayTitle: note.displayTitle,
                    folderName: note.folderName,
                    titleLower: note.title.lowercased(),
                    folderLower: note.folderName.lowercased(),
                    bodyLower: body.lowercased(),
                    excerpt: excerpt.isEmpty ? note.folderName : excerpt,
                    modified: note.modified
                )
            )
        }
        notes.sort { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            if lhs.titleLower != rhs.titleLower { return lhs.titleLower < rhs.titleLower }
            return lhs.id < rhs.id
        }
        self.notes = notes

        var mails: [MailEntry] = []
        var mailByID: [String: MailEntry] = [:]
        mails.reserveCapacity(mailEntries.count)
        mailByID.reserveCapacity(mailEntries.count)
        for (id, entry) in mailEntries {
            let title = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            let excerpt = MailSnippet.make(from: entry.body, limit: 120)
            let mail = MailEntry(
                id: id,
                title: title.isEmpty ? deskLocalized("Без темы") : title,
                excerpt: excerpt.isEmpty ? entry.sender : excerpt,
                subjectLower: entry.subject.lowercased(),
                senderLower: entry.sender.lowercased(),
                bodyLower: entry.body.lowercased(),
                received: entry.received
            )
            mails.append(mail)
            mailByID[id] = mail
        }
        self.mails = mails
        self.mailByID = mailByID

        var decisionItems: [DecisionEntry] = []
        decisionItems.reserveCapacity(decisions.count)
        for decision in decisions {
            let details = ([decision.kind] + decision.options).filter { !$0.isEmpty }
            decisionItems.append(
                DecisionEntry(
                    id: decision.id,
                    title: decision.title,
                    excerpt: details.joined(separator: " · "),
                    idLower: decision.id.lowercased(),
                    titleLower: decision.title.lowercased(),
                    kindLower: decision.kind.lowercased(),
                    options: decision.options.map { $0.lowercased() }
                )
            )
        }
        self.decisions = decisionItems
    }

    // MARK: - Поиск по подготовленным данным

    func taskHits(needle: String, limit: Int) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var ranked: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        for (order, card) in tasks.enumerated() {
            let rank: Int
            if card.idLower.contains(needle) || card.titleLower.contains(needle) {
                rank = 0
            } else if card.descriptionLower.contains(needle)
                || (card.whoLower?.contains(needle) ?? false)
                || card.branches.contains(where: {
                    $0.name.contains(needle) || $0.line.contains(needle)
                })
                || card.fields.contains(where: { $0.contains(needle) }) {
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
                    excerpt: card.excerpt
                )
            ))
        }
        ranked.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
        return Array(ranked.prefix(limit).map(\.hit))
    }

    func noteHits(needle: String, limit: Int) -> [GlobalSearchHit] {
        guard limit > 0 else { return [] }
        let matched: [NoteEntry]
        if needle.isEmpty {
            matched = notes
        } else {
            matched = notes.filter { note in
                note.titleLower.contains(needle)
                    || note.folderLower.contains(needle)
                    || note.bodyLower.contains(needle)
            }
        }
        return matched.prefix(limit).map { note in
            GlobalSearchHit(
                kind: .note,
                sourceID: note.id,
                title: note.displayTitle,
                excerpt: note.excerpt
            )
        }
    }

    func mailHits(
        legacySemanticIDs: Set<String>,
        needle: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var matched = mails.filter { mail in
            mail.subjectLower.contains(needle)
                || mail.senderLower.contains(needle)
                || mail.bodyLower.contains(needle)
        }
        matched.sort { $0.received > $1.received }
        var seen = Set(matched.map(\.id))
        for id in legacySemanticIDs.sorted() where seen.insert(id).inserted {
            guard let mail = mailByID[id] else { continue }
            matched.append(mail)
        }
        return matched.prefix(limit).map { mail in
            GlobalSearchHit(
                kind: .mail,
                sourceID: mail.id,
                title: mail.title,
                excerpt: mail.excerpt
            )
        }
    }

    func decisionHits(needle: String, limit: Int) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var ranked: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        for (order, decision) in decisions.enumerated() {
            let rank: Int
            if decision.idLower.contains(needle) || decision.titleLower.contains(needle) {
                rank = 0
            } else if decision.kindLower.contains(needle)
                || decision.options.contains(where: { $0.contains(needle) }) {
                rank = 1
            } else {
                continue
            }
            ranked.append((
                rank,
                order,
                GlobalSearchHit(
                    kind: .decision,
                    sourceID: decision.id,
                    title: decision.title,
                    excerpt: decision.excerpt
                )
            ))
        }
        ranked.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.order < $1.order }
        return Array(ranked.prefix(limit).map(\.hit))
    }
}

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
    var preparedCache: GlobalSearchPreparedCache?
    var cacheKey: GlobalSearchCacheKey?
    var cacheToken: Int

    public init(
        cards: [WorkCard],
        notesPicture: [DeskNoteSummary],
        noteEntries: [String: NotesIndexEntry],
        mailEntries: [String: MailIndexEntry],
        legacySemanticMailIDs: Set<String>,
        decisions: [Decision]
    ) {
        self.init(
            cards: cards,
            notesPicture: notesPicture,
            noteEntries: noteEntries,
            mailEntries: mailEntries,
            legacySemanticMailIDs: legacySemanticMailIDs,
            decisions: decisions,
            preparedCache: nil,
            cacheKey: nil,
            cacheToken: 0
        )
    }

    init(
        cards: [WorkCard],
        notesPicture: [DeskNoteSummary],
        noteEntries: [String: NotesIndexEntry],
        mailEntries: [String: MailIndexEntry],
        legacySemanticMailIDs: Set<String>,
        decisions: [Decision],
        preparedCache: GlobalSearchPreparedCache?,
        cacheKey: GlobalSearchCacheKey?,
        cacheToken: Int
    ) {
        self.cards = cards
        self.notesPicture = notesPicture
        self.noteEntries = noteEntries
        self.mailEntries = mailEntries
        self.legacySemanticMailIDs = legacySemanticMailIDs
        self.decisions = decisions
        self.preparedCache = preparedCache
        self.cacheKey = cacheKey
        self.cacheToken = cacheToken
    }

    @MainActor
    public static func capture(model: DeskModel, query: String) -> GlobalSearchSnapshot {
        model.loadNotesIndexIfNeeded()
        let needle = GlobalSearchLexicon.normalize(query)
        let mailKey = "\(needle)|\(MailFilter.Scope.all.rawValue)|false"
        model.globalSearchCacheToken += 1
        return GlobalSearchSnapshot(
            cards: model.cards,
            notesPicture: model.notesPicture?.notes ?? [],
            noteEntries: model.notesIndexEntries,
            mailEntries: model.mailIndexEntries,
            legacySemanticMailIDs: model.semanticMailQueryKey == mailKey ? model.semanticMailIDs : [],
            decisions: model.decisions,
            preparedCache: model.globalSearchPreparedCache,
            cacheKey: GlobalSearchCacheKey(
                cards: model.cardsVersion,
                decisions: model.decisionsVersion,
                notesIndex: model.notesIndexVersion,
                notesPicture: model.notesLinkVersion
            ),
            cacheToken: model.globalSearchCacheToken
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
        let prepared: GlobalSearchPrepared
        if let cache = snapshot.preparedCache, let key = snapshot.cacheKey {
            prepared = cache.prepared(for: key, token: snapshot.cacheToken) {
                GlobalSearchPrepared(snapshot: snapshot)
            }
        } else {
            prepared = GlobalSearchPrepared(snapshot: snapshot)
        }
        let groups = [
            GlobalSearchGroup(kind: .task, hits: prepared.taskHits(needle: needle, limit: limit)),
            GlobalSearchGroup(kind: .note, hits: prepared.noteHits(needle: needle, limit: limit)),
            GlobalSearchGroup(
                kind: .mail,
                hits: prepared.mailHits(
                    legacySemanticIDs: snapshot.legacySemanticMailIDs,
                    needle: needle,
                    limit: limit
                )
            ),
            GlobalSearchGroup(
                kind: .decision,
                hits: prepared.decisionHits(needle: needle, limit: limit)
            ),
        ]
        return groups.filter { !$0.hits.isEmpty }
    }

    public static func normalize(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - Совместимые помощники

    public static func taskHits(cards: [WorkCard], needle: String, limit: Int) -> [GlobalSearchHit] {
        GlobalSearchPrepared(cards: cards, decisions: []).taskHits(needle: needle, limit: limit)
    }

    public static func noteHits(
        picture: [DeskNoteSummary],
        entries: [String: NotesIndexEntry],
        query: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        let needle = normalize(query)
        return GlobalSearchPrepared(
            cards: [],
            notesPicture: picture,
            noteEntries: entries,
            decisions: []
        ).noteHits(needle: needle, limit: limit)
    }

    public static func mailHits(
        entries: [String: MailIndexEntry],
        legacySemanticIDs: Set<String>,
        query: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        let needle = normalize(query)
        return GlobalSearchPrepared(
            cards: [],
            mailEntries: entries,
            decisions: []
        ).mailHits(legacySemanticIDs: legacySemanticIDs, needle: needle, limit: limit)
    }

    public static func decisionHits(decisions: [Decision], needle: String, limit: Int) -> [GlobalSearchHit] {
        GlobalSearchPrepared(cards: [], decisions: decisions).decisionHits(needle: needle, limit: limit)
    }

    static func snippet(_ text: String) -> String {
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