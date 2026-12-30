import Foundation

/// Ключ подготовленного текста поиска: меняется при любом изменении карточек,
/// решений, индекса заметок, проектов, компаний или людей. В JSON/Store не пишется.
struct GlobalSearchCacheKey: Equatable, Sendable {
    var cards: Int
    var decisions: Int
    var notesIndex: Int
    var notesPicture: Int
    var contracts: Int
    var companies: Int
    var people: Int

    init(
        cards: Int,
        decisions: Int,
        notesIndex: Int,
        notesPicture: Int,
        contracts: Int = 0,
        companies: Int = 0,
        people: Int = 0
    ) {
        self.cards = cards
        self.decisions = decisions
        self.notesIndex = notesIndex
        self.notesPicture = notesPicture
        self.contracts = contracts
        self.companies = companies
        self.people = people
    }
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

    struct ProjectEntry: Sendable {
        let id: String
        let title: String
        let titleLower: String
        let kindLower: String
        let participantNames: [String]
        let participantRoles: [String]
        let excerpt: String
    }

    struct CompanyEntry: Sendable {
        let id: String
        let title: String
        let nameLower: String
        let kindLower: String
        let emailLower: String?
        let phoneLower: String?
        let noteLower: String?
        let excerpt: String
    }

    struct PersonEntry: Sendable {
        let id: String
        let title: String
        let nameLower: String
        let kindLower: String
        let emailLower: String?
        let phoneLower: String?
        let noteLower: String?
        let companyLower: String?
        let excerpt: String
    }

    let tasks: [TaskEntry]
    let notes: [NoteEntry]
    let mails: [MailEntry]
    let decisions: [DecisionEntry]
    let projects: [ProjectEntry]
    let companies: [CompanyEntry]
    let people: [PersonEntry]
    let mailByID: [String: MailEntry]

    init(snapshot: GlobalSearchSnapshot) {
        self.init(
            cards: snapshot.cards,
            notesPicture: snapshot.notesPicture,
            noteEntries: snapshot.noteEntries,
            mailEntries: snapshot.mailEntries,
            decisions: snapshot.decisions,
            contracts: snapshot.contracts,
            companies: snapshot.companies,
            people: snapshot.people
        )
    }

    init(
        cards: [WorkCard],
        notesPicture: [AvedoNoteSummary] = [],
        noteEntries: [String: NotesIndexEntry] = [:],
        mailEntries: [String: MailIndexEntry] = [:],
        decisions: [Decision],
        contracts: [ContractNode] = [],
        companies: [Company] = [],
        people: [Person] = []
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

        var byID: [String: AvedoNoteSummary] = [:]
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

        var companyNames: [String: String] = [:]
        for company in companies {
            companyNames[company.id] = company.name
        }
        var personNames: [String: String] = [:]
        for person in people {
            personNames[person.id] = person.name
        }

        var projectItems: [ProjectEntry] = []
        var seenProjects = Set<String>()
        func appendProjects(_ nodes: [ContractNode]) {
            for node in nodes {
                defer { appendProjects(node.children) }
                let title = node.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, seenProjects.insert(node.id).inserted else { continue }
                var names: [String] = []
                var roles: [String] = []
                var participantText: [String] = []
                for participant in node.participants {
                    let rawName: String?
                    switch participant.kind {
                    case .company: rawName = companyNames[participant.entityID]
                    case .person: rawName = personNames[participant.entityID]
                    }
                    let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    guard !name.isEmpty else { continue }
                    let role = participant.role.title
                    names.append(name.lowercased())
                    roles.append(role.lowercased())
                    participantText.append("\(name) — \(role)")
                }
                let details = [node.kind.title] + participantText
                projectItems.append(
                    ProjectEntry(
                        id: node.id,
                        title: title,
                        titleLower: title.lowercased(),
                        kindLower: node.kind.title.lowercased(),
                        participantNames: names,
                        participantRoles: roles,
                        excerpt: GlobalSearchLexicon.snippet(details.joined(separator: " · "))
                    )
                )
            }
        }
        appendProjects(contracts)
        self.projects = projectItems

        var companyItems: [CompanyEntry] = []
        companyItems.reserveCapacity(companies.count)
        for company in companies {
            let name = company.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let email = Self.cleanOptional(company.email)
            let phone = Self.cleanOptional(company.phone)
            let note = Self.cleanOptional(company.note)
            let details = [company.kind.title, email, phone].compactMap { $0 }
            companyItems.append(
                CompanyEntry(
                    id: company.id,
                    title: name,
                    nameLower: name.lowercased(),
                    kindLower: company.kind.title.lowercased(),
                    emailLower: email?.lowercased(),
                    phoneLower: phone?.lowercased(),
                    noteLower: note?.lowercased(),
                    excerpt: GlobalSearchLexicon.snippet(details.joined(separator: " · "))
                )
            )
        }
        self.companies = companyItems

        var personItems: [PersonEntry] = []
        personItems.reserveCapacity(people.count)
        for person in people {
            let name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let email = Self.cleanOptional(person.email)
            let phone = Self.cleanOptional(person.phone)
            let note = Self.cleanOptional(person.note)
            let companyName = person.companyID.flatMap { companyNames[$0] }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { $0.isEmpty ? nil : $0 }
            let details = [companyName, email, phone].compactMap { $0 }
            personItems.append(
                PersonEntry(
                    id: person.id,
                    title: name,
                    nameLower: name.lowercased(),
                    kindLower: person.kind.title.lowercased(),
                    emailLower: email?.lowercased(),
                    phoneLower: phone?.lowercased(),
                    noteLower: note?.lowercased(),
                    companyLower: companyName?.lowercased(),
                    excerpt: GlobalSearchLexicon.snippet(details.joined(separator: " · "))
                )
            )
        }
        self.people = personItems
    }

    private static func cleanOptional(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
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

    func projectHits(needle: String, limit: Int) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var ranked: [(rank: Int, title: String, id: String, hit: GlobalSearchHit)] = []
        for project in projects {
            let rank: Int
            if project.titleLower.contains(needle) {
                rank = 0
            } else if project.kindLower.contains(needle)
                || project.participantNames.contains(where: { $0.contains(needle) })
                || project.participantRoles.contains(where: { $0.contains(needle) }) {
                rank = 1
            } else {
                continue
            }
            ranked.append((
                rank,
                project.titleLower,
                project.id,
                GlobalSearchHit(
                    kind: .project,
                    sourceID: project.id,
                    title: project.title,
                    excerpt: project.excerpt
                )
            ))
        }
        ranked.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.title != rhs.title { return lhs.title < rhs.title }
            return lhs.id < rhs.id
        }
        return Array(ranked.prefix(limit).map(\.hit))
    }

    func companyHits(needle: String, limit: Int) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var ranked: [(rank: Int, title: String, id: String, hit: GlobalSearchHit)] = []
        for company in companies {
            let rank: Int
            if company.nameLower.contains(needle) {
                rank = 0
            } else if company.kindLower.contains(needle)
                || (company.emailLower?.contains(needle) ?? false)
                || (company.phoneLower?.contains(needle) ?? false)
                || (company.noteLower?.contains(needle) ?? false) {
                rank = 1
            } else {
                continue
            }
            ranked.append((
                rank,
                company.nameLower,
                company.id,
                GlobalSearchHit(
                    kind: .company,
                    sourceID: company.id,
                    title: company.title,
                    excerpt: company.excerpt
                )
            ))
        }
        ranked.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.title != rhs.title { return lhs.title < rhs.title }
            return lhs.id < rhs.id
        }
        return Array(ranked.prefix(limit).map(\.hit))
    }

    func personHits(needle: String, limit: Int) -> [GlobalSearchHit] {
        guard !needle.isEmpty, limit > 0 else { return [] }
        var ranked: [(rank: Int, title: String, id: String, hit: GlobalSearchHit)] = []
        for person in people {
            let rank: Int
            if person.nameLower.contains(needle) {
                rank = 0
            } else if person.kindLower.contains(needle)
                || (person.emailLower?.contains(needle) ?? false)
                || (person.phoneLower?.contains(needle) ?? false)
                || (person.noteLower?.contains(needle) ?? false)
                || (person.companyLower?.contains(needle) ?? false) {
                rank = 1
            } else {
                continue
            }
            ranked.append((
                rank,
                person.nameLower,
                person.id,
                GlobalSearchHit(
                    kind: .person,
                    sourceID: person.id,
                    title: person.title,
                    excerpt: person.excerpt
                )
            ))
        }
        ranked.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.title != rhs.title { return lhs.title < rhs.title }
            return lhs.id < rhs.id
        }
        return Array(ranked.prefix(limit).map(\.hit))
    }
}

/// Снимок локальных данных для словесного поиска. Собирается на главном
/// акторе, а фильтрация и сортировка идут в неглавном контексте.
public struct GlobalSearchSnapshot: Sendable {
    public var cards: [WorkCard]
    public var notesPicture: [AvedoNoteSummary]
    public var noteEntries: [String: NotesIndexEntry]
    public var mailEntries: [String: MailIndexEntry]
    /// Смысловые письма из поиска почты, если ключ запроса совпадает.
    public var legacySemanticMailIDs: Set<String>
    public var decisions: [Decision]
    public var contracts: [ContractNode]
    public var companies: [Company]
    public var people: [Person]
    var preparedCache: GlobalSearchPreparedCache?
    var cacheKey: GlobalSearchCacheKey?
    var cacheToken: Int

    public init(
        cards: [WorkCard],
        notesPicture: [AvedoNoteSummary],
        noteEntries: [String: NotesIndexEntry],
        mailEntries: [String: MailIndexEntry],
        legacySemanticMailIDs: Set<String>,
        decisions: [Decision],
        contracts: [ContractNode] = [],
        companies: [Company] = [],
        people: [Person] = []
    ) {
        self.init(
            cards: cards,
            notesPicture: notesPicture,
            noteEntries: noteEntries,
            mailEntries: mailEntries,
            legacySemanticMailIDs: legacySemanticMailIDs,
            decisions: decisions,
            contracts: contracts,
            companies: companies,
            people: people,
            preparedCache: nil,
            cacheKey: nil,
            cacheToken: 0
        )
    }

    init(
        cards: [WorkCard],
        notesPicture: [AvedoNoteSummary],
        noteEntries: [String: NotesIndexEntry],
        mailEntries: [String: MailIndexEntry],
        legacySemanticMailIDs: Set<String>,
        decisions: [Decision],
        contracts: [ContractNode] = [],
        companies: [Company] = [],
        people: [Person] = [],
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
        self.contracts = contracts
        self.companies = companies
        self.people = people
        self.preparedCache = preparedCache
        self.cacheKey = cacheKey
        self.cacheToken = cacheToken
    }

    @MainActor
    public static func capture(model: AvedoModel, query: String) -> GlobalSearchSnapshot {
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
            contracts: model.contracts,
            companies: model.companies,
            people: model.people,
            preparedCache: model.globalSearchPreparedCache,
            cacheKey: GlobalSearchCacheKey(
                cards: model.cardsVersion,
                decisions: model.decisionsVersion,
                notesIndex: model.notesIndexVersion,
                notesPicture: model.notesLinkVersion,
                contracts: model.contractsVersion,
                companies: model.companiesVersion,
                people: model.peopleVersion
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
            GlobalSearchGroup(kind: .project, hits: prepared.projectHits(needle: needle, limit: limit)),
            GlobalSearchGroup(kind: .note, hits: prepared.noteHits(needle: needle, limit: limit)),
            GlobalSearchGroup(
                kind: .mail,
                hits: prepared.mailHits(
                    legacySemanticIDs: snapshot.legacySemanticMailIDs,
                    needle: needle,
                    limit: limit
                )
            ),
            GlobalSearchGroup(kind: .company, hits: prepared.companyHits(needle: needle, limit: limit)),
            GlobalSearchGroup(kind: .person, hits: prepared.personHits(needle: needle, limit: limit)),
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
        picture: [AvedoNoteSummary],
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

    public static func projectHits(
        contracts: [ContractNode],
        companies: [Company],
        people: [Person],
        query: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        let needle = normalize(query)
        return GlobalSearchPrepared(
            cards: [],
            decisions: [],
            contracts: contracts,
            companies: companies,
            people: people
        ).projectHits(needle: needle, limit: limit)
    }

    public static func companyHits(
        companies: [Company],
        query: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        let needle = normalize(query)
        return GlobalSearchPrepared(cards: [], decisions: [], companies: companies)
            .companyHits(needle: needle, limit: limit)
    }

    public static func personHits(
        people: [Person],
        companies: [Company] = [],
        query: String,
        limit: Int
    ) -> [GlobalSearchHit] {
        let needle = normalize(query)
        return GlobalSearchPrepared(
            cards: [],
            decisions: [],
            companies: companies,
            people: people
        ).personHits(needle: needle, limit: limit)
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