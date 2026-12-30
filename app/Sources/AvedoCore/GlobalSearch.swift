import Foundation

/// Вид результата глобального поиска. Порядок групп в выдаче фиксирован:
/// задачи, проекты, заметки, письма, компании, контакты, решения.
public enum GlobalSearchKind: String, CaseIterable, Identifiable, Sendable {
    case task
    case project
    case note
    case mail
    case company
    case person
    case decision

    public var id: String { rawValue }

    public var groupTitle: String {
        switch self {
        case .task: deskLocalized("Задачи")
        case .project: deskLocalized("Проекты")
        case .note: deskLocalized("Заметки")
        case .mail: deskLocalized("Письма")
        case .company: deskLocalized("Компании")
        case .person: deskLocalized("Контакты")
        case .decision: deskLocalized("Решения")
        }
    }

    public var itemTitle: String {
        switch self {
        case .task: deskLocalized("Задача")
        case .project: deskLocalized("Проект")
        case .note: deskLocalized("Заметка")
        case .mail: deskLocalized("Письмо")
        case .company: deskLocalized("Компания")
        case .person: deskLocalized("Контакт")
        case .decision: deskLocalized("Решение")
        }
    }

    /// Смысловое дополнение есть только у задач, заметок и писем.
    public var supportsSemantic: Bool {
        switch self {
        case .task, .note, .mail: true
        case .project, .company, .person, .decision: false
        }
    }

    public init(vector kind: VectorSourceKind) {
        switch kind {
        case .task: self = .task
        case .note: self = .note
        case .mail: self = .mail
        }
    }
}

/// Одна строка выдачи. `id` уникален в панели: вид + идентификатор источника.
public struct GlobalSearchHit: Identifiable, Equatable, Sendable {
    public var kind: GlobalSearchKind
    public var sourceID: String
    public var title: String
    public var excerpt: String
    /// Совпадение пришло из смыслового индекса, а не из словесного.
    public var semantic: Bool
    public var count: Int?

    public init(
        kind: GlobalSearchKind,
        sourceID: String,
        title: String,
        excerpt: String = "",
        semantic: Bool = false,
        count: Int? = nil
    ) {
        self.kind = kind
        self.sourceID = sourceID
        self.title = title
        self.excerpt = excerpt
        self.semantic = semantic
        self.count = count
    }

    public var id: String { "\(kind.rawValue):\(sourceID)" }
}

public struct GlobalSearchGroup: Identifiable, Equatable, Sendable {
    public var kind: GlobalSearchKind
    public var hits: [GlobalSearchHit]

    public var id: GlobalSearchKind { kind }

    public init(kind: GlobalSearchKind, hits: [GlobalSearchHit]) {
        self.kind = kind
        self.hits = hits
    }
}

/// Поисковая сессия панели: не трогает `model.query`, не фильтрует доску и
/// не сбрасывает `channelText`. Словесные результаты публикуются сразу,
/// смысловые добавляются без дублей после ответа индекса.
@MainActor
public final class GlobalSearchSession: ObservableObject {
    public enum Phase: Equatable, Sendable {
        case idle
        case loading
        case loaded
    }

    public static let groupLimit = 8
    public static let groupOrder: [GlobalSearchKind] = [
        .task, .project, .note, .mail, .company, .person, .decision
    ]
    /// Предел названия задачи, созданной из строки поиска.
    public static let createTaskTitleLimit = 200

    @Published public var query = "" {
        didSet {
            guard query != oldValue else { return }
            schedule()
        }
    }
    @Published public private(set) var phase: Phase = .idle
    @Published public private(set) var groups: [GlobalSearchGroup] = []
    /// Пояснение смысловой части: «не настроен», «индекс не построен» или ошибка сервиса.
    @Published public private(set) var notice: String?
    @Published public private(set) var semanticPending = false
    /// Индекс выбранной строки в общем списке; -1 — ничего не выбрано.
    @Published public private(set) var selection = -1
    /// Меняется только при выборе стрелками: панель прокручивает строку,
    /// а наведение мышью список не двигает.
    @Published public private(set) var keyboardMove = 0
    /// Меняется при каждом открытии панели: поле заново получает фокус.
    @Published public private(set) var focusToken = 0

    private weak var model: AvedoModel?
    private let debounce: Duration
    private let semanticDebounce: Duration
    private var task: Task<Void, Never>?
    private(set) var semanticTask: Task<Void, Never>?
    private var generation = 0

    public init(
        model: AvedoModel,
        debounce: Duration = .milliseconds(250),
        semanticDebounce: Duration = .milliseconds(600)
    ) {
        self.model = model
        self.debounce = debounce
        self.semanticDebounce = semanticDebounce
    }

    public func attach(model: AvedoModel) {
        self.model = model
    }

    public var hits: [GlobalSearchHit] {
        groups.flatMap(\.hits)
    }

    public var selectedHit: GlobalSearchHit? {
        let all = hits
        guard all.indices.contains(selection) else { return nil }
        return all[selection]
    }

    /// Открытие панели: пустой запрос и фокус в поле.
    public func begin() {
        focusToken += 1
        if query.isEmpty {
            resetResults()
        } else {
            query = ""
        }
    }

    public func select(_ hit: GlobalSearchHit) {
        guard let index = hits.firstIndex(of: hit) else { return }
        selection = index
    }

    public func moveSelection(_ delta: Int) {
        let all = hits
        guard !all.isEmpty else {
            selection = -1
            return
        }
        let start = all.indices.contains(selection) ? selection : (delta > 0 ? -1 : all.count)
        let next = min(max(start + delta, 0), all.count - 1)
        selection = next
        keyboardMove += 1
    }

    /// Открывает результат в основном окне; запросы и поиск модели не меняются.
    public func open(_ hit: GlobalSearchHit) {
        model?.openGlobalSearchHit(hit)
    }

    /// Создаёт задачу из текущего запроса панели: название обрезается по краям
    /// и ограничивается `createTaskTitleLimit`. Пустой запрос ничего не создаёт.
    @discardableResult
    public func createTaskFromQuery() -> String? {
        guard let model else { return nil }
        return model.createTaskFromGlobalSearch(query)
    }

    public func cancel() {
        task?.cancel()
        task = nil
        semanticTask?.cancel()
        semanticTask = nil
        generation += 1
    }

    /// Дожидается текущего поиска: для тестов. Сначала словесная выдача,
    /// затем отложенная смысловая часть, если она запланирована.
    public func waitForSearch() async {
        let lexical = task
        await lexical?.value
        let semantic = semanticTask
        await semantic?.value
    }

    // MARK: - Поиск

    private func schedule() {
        task?.cancel()
        task = nil
        semanticTask?.cancel()
        semanticTask = nil
        generation += 1
        let current = generation
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let model else {
            resetResults()
            return
        }
        guard !text.isEmpty else {
            resetResults()
            return
        }
        phase = .loading
        semanticPending = false
        let lexicalDelay = debounce
        let lexical = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: lexicalDelay)
            } catch {
                return
            }
            guard let self, self.generation == current, !Task.isCancelled else { return }
            await self.performLexical(text: text, generation: current, model: model)
        }
        task = lexical
        // Смысловая часть ждёт дольше словесной и не запускается для
        // коротких/неинформативных запросов.
        if GlobalSearchSemanticPolicy.isInformative(text) {
            let semanticDelay = semanticDebounce
            semanticTask = Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(for: semanticDelay)
                } catch {
                    return
                }
                guard let self, self.generation == current, !Task.isCancelled else { return }
                await lexical.value
                guard self.generation == current, !Task.isCancelled else { return }
                await self.performSemantic(text: text, generation: current, model: model)
            }
        }
    }

    private func resetResults() {
        groups = []
        phase = .idle
        notice = nil
        semanticPending = false
        selection = -1
    }

    private func performLexical(text: String, generation: Int, model: AvedoModel) async {
        await Task.yield()
        let snapshot = GlobalSearchSnapshot.capture(model: model, query: text)
        let limit = Self.groupLimit
        let lexical = await Task.detached(priority: .utility) {
            GlobalSearchLexicon.groups(snapshot: snapshot, query: text, limit: limit)
        }.value
        guard isCurrent(generation) else { return }
        groups = lexical
        selection = hits.isEmpty ? -1 : 0
        phase = .loaded

        guard GlobalSearchSemanticPolicy.isInformative(text) else {
            notice = nil
            semanticPending = false
            return
        }
        notice = model.semanticSearchNotice
        semanticPending = notice == nil
    }

    private func performSemantic(text: String, generation: Int, model: AvedoModel) async {
        notice = model.semanticSearchNotice
        guard notice == nil else {
            semanticPending = false
            return
        }
        guard isCurrent(generation) else { return }
        semanticPending = true
        let semantic = await model.semanticSearch(query: text, limit: Self.groupLimit * 3)
        guard isCurrent(generation) else { return }
        semanticPending = false
        let selected = GlobalSearchSemanticPolicy.select(semantic, existing: Set(hits.map(\.id)))
        merge(selected)
        if let error = model.semanticNotice, !error.isEmpty {
            notice = error
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        self.generation == generation && !Task.isCancelled
    }

    private func merge(_ hits: [SemanticHit]) {
        guard !hits.isEmpty else { return }
        var buckets: [GlobalSearchKind: [GlobalSearchHit]] = [:]
        var seen = Set<String>()
        for group in groups {
            buckets[group.kind] = group.hits
            for hit in group.hits { seen.insert(hit.id) }
        }
        for hit in hits {
            let kind = GlobalSearchKind(vector: hit.kind)
            guard kind.supportsSemantic else { continue }
            var bucket = buckets[kind, default: []]
            guard bucket.count < Self.groupLimit else { continue }
            let value = GlobalSearchHit(
                kind: kind,
                sourceID: hit.sourceID,
                title: hit.title,
                excerpt: hit.excerpt,
                semantic: true
            )
            guard seen.insert(value.id).inserted else { continue }
            bucket.append(value)
            buckets[kind] = bucket
        }
        groups = Self.groupOrder.compactMap { kind in
            guard let hits = buckets[kind], !hits.isEmpty else { return nil }
            return GlobalSearchGroup(kind: kind, hits: hits)
        }
        if !hits.isEmpty, !groups.isEmpty, selection < 0 || selection >= self.hits.count {
            selection = 0
        }
    }

}

public extension AvedoModel {
    /// Открывает результат панели: задачу — окном задачи, заметку и письмо —
    /// своим разделом, проект, компанию и контакт — карточкой в своём разделе,
    /// решение — в инспекторе.
    func openGlobalSearchHit(_ hit: GlobalSearchHit) {
        switch hit.kind {
        case .task, .decision:
            open(hit.sourceID)
        case .project:
            guard contractNode(hit.sourceID) != nil else { return }
            openContractCard(hit.sourceID)
        case .note:
            openNoteFromGlobalSearch(hit.sourceID)
        case .mail:
            openMailFromGlobalSearch(hit.sourceID)
        case .company:
            guard company(hit.sourceID) != nil else { return }
            openCompanyCard(hit.sourceID)
        case .person:
            guard people.contains(where: { $0.id == hit.sourceID }) else { return }
            openPersonCard(hit.sourceID)
        }
    }

    /// Создаёт задачу из запроса поиска и открывает её в разделе «Задачи».
    /// `query` и `channelText` не меняются.
    @discardableResult
    func createTaskFromGlobalSearch(_ rawQuery: String) -> String? {
        guard let trimmed = trimmedNonEmpty(rawQuery) else { return nil }
        let title = trimmed.count > GlobalSearchSession.createTaskTitleLimit
            ? String(trimmed.prefix(GlobalSearchSession.createTaskTitleLimit))
            : trimmed
        let id = nextID(prefix: "local", taken: Set(cards.map(\.id)))
        cards.append(WorkCard(id: id, title: title, column: .new, quadrant: 4))
        persist()
        show(layout: .board)
        open(id)
        return id
    }

    /// Открывает раздел «Проекты» с карточкой выбранного проекта.
    func openContractCard(_ id: String) {
        guard contractNode(id) != nil, isSectionVisible(.contracts) else { return }
        show(section: .contracts)
        openContractID = id
    }

    /// Открывает раздел «Компании» с карточкой выбранной компании.
    func openCompanyCard(_ id: String) {
        guard company(id) != nil, isSectionVisible(.companies) else { return }
        show(section: .companies)
        openCompanyID = id
    }

    /// Открывает раздел «Контакты» с карточкой выбранного человека.
    func openPersonCard(_ id: String) {
        guard people.contains(where: { $0.id == id }), isSectionVisible(.people) else { return }
        show(section: .people)
        openPersonID = id
    }

    /// Вьюха забирает ждущую карточку и сбрасывает её.
    func takeOpenContractID() -> String? {
        let id = openContractID
        openContractID = nil
        return id
    }

    func takeOpenCompanyID() -> String? {
        let id = openCompanyID
        openCompanyID = nil
        return id
    }

    func takeOpenPersonID() -> String? {
        let id = openPersonID
        openPersonID = nil
        return id
    }
}
