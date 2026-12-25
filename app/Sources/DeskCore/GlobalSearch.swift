import Foundation

/// Вид результата глобального поиска. Порядок групп в выдаче фиксирован:
/// задачи, заметки, письма, решения.
public enum GlobalSearchKind: String, CaseIterable, Identifiable, Sendable {
    case task
    case note
    case mail
    case decision

    public var id: String { rawValue }

    public var groupTitle: String {
        switch self {
        case .task: deskLocalized("Задачи")
        case .note: deskLocalized("Заметки")
        case .mail: deskLocalized("Письма")
        case .decision: deskLocalized("Решения")
        }
    }

    public var itemTitle: String {
        switch self {
        case .task: deskLocalized("Задача")
        case .note: deskLocalized("Заметка")
        case .mail: deskLocalized("Письмо")
        case .decision: deskLocalized("Решение")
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
    public static let groupOrder: [GlobalSearchKind] = [.task, .note, .mail, .decision]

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

    private weak var model: DeskModel?
    private let debounce: Duration
    private var task: Task<Void, Never>?
    private var generation = 0

    public init(model: DeskModel, debounce: Duration = .milliseconds(250)) {
        self.model = model
        self.debounce = debounce
    }

    public func attach(model: DeskModel) {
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

    public func cancel() {
        task?.cancel()
        task = nil
        generation += 1
    }

    /// Дожидается текущего поиска: для тестов.
    public func waitForSearch() async {
        await task?.value
    }

    // MARK: - Поиск

    private func schedule() {
        task?.cancel()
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
        let delay = debounce
        task = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self, self.generation == current, !Task.isCancelled else { return }
            await self.perform(text: text, generation: current, model: model)
        }
    }

    private func resetResults() {
        groups = []
        phase = .idle
        notice = nil
        semanticPending = false
        selection = -1
    }

    private func perform(text: String, generation: Int, model: DeskModel) async {
        await Task.yield()
        let needle = text.lowercased()
        let tasks = Self.taskHits(model, needle: needle)
        let notes = Self.noteHits(model, text: text)
        let mail = Self.mailHits(model, text: text)
        let decisions = Self.decisionHits(model, needle: needle)
        guard isCurrent(generation) else { return }
        groups = Self.makeGroups(tasks: tasks, notes: notes, mail: mail, decisions: decisions)
        selection = hits.isEmpty ? -1 : 0
        phase = .loaded
        notice = model.semanticSearchNotice
        guard notice == nil else {
            semanticPending = false
            return
        }
        semanticPending = true
        let semantic = await model.semanticSearch(query: text, limit: Self.groupLimit * 3)
        guard isCurrent(generation) else { return }
        semanticPending = false
        merge(semantic)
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

    private static func makeGroups(
        tasks: [GlobalSearchHit],
        notes: [GlobalSearchHit],
        mail: [GlobalSearchHit],
        decisions: [GlobalSearchHit]
    ) -> [GlobalSearchGroup] {
        [
            GlobalSearchGroup(kind: .task, hits: tasks),
            GlobalSearchGroup(kind: .note, hits: notes),
            GlobalSearchGroup(kind: .mail, hits: mail),
            GlobalSearchGroup(kind: .decision, hits: decisions),
        ].filter { !$0.hits.isEmpty }
    }

    // MARK: - Источники

    private static func taskHits(_ model: DeskModel, needle: String) -> [GlobalSearchHit] {
        guard !needle.isEmpty else { return [] }
        var ranked: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        for (order, card) in model.cards.enumerated() {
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
        return Array(ranked.prefix(groupLimit).map(\.hit))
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

    private static func noteHits(_ model: DeskModel, text: String) -> [GlobalSearchHit] {
        model.searchNotes(query: text).prefix(groupLimit).map { summary in
            let body = model.notesIndexEntries[summary.id]?.body ?? ""
            let excerpt = snippet(body)
            return GlobalSearchHit(
                kind: .note,
                sourceID: summary.id,
                title: summary.displayTitle,
                excerpt: excerpt.isEmpty ? summary.folderName : excerpt
            )
        }
    }

    private static func mailHits(_ model: DeskModel, text: String) -> [GlobalSearchHit] {
        model.searchMailIndex(query: text, scope: .all, linkedOnly: false).prefix(groupLimit).map { letter in
            let title = letter.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = model.mailIndexEntries[letter.id]?.body ?? ""
            let excerpt = MailSnippet.make(from: body, limit: 120)
            return GlobalSearchHit(
                kind: .mail,
                sourceID: letter.id,
                title: title.isEmpty ? deskLocalized("Без темы") : title,
                excerpt: excerpt.isEmpty ? letter.sender : excerpt
            )
        }
    }

    private static func decisionHits(_ model: DeskModel, needle: String) -> [GlobalSearchHit] {
        guard !needle.isEmpty else { return [] }
        var ranked: [(rank: Int, order: Int, hit: GlobalSearchHit)] = []
        for (order, decision) in model.decisions.enumerated() {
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
        return Array(ranked.prefix(groupLimit).map(\.hit))
    }

    private static func snippet(_ text: String) -> String {
        let compact = text
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        if compact.count <= 120 { return compact }
        return String(compact.prefix(120)) + "…"
    }
}

public extension DeskModel {
    /// Открывает результат панели: задачу — окном задачи, заметку и письмо —
    /// своим разделом, решение — в инспекторе.
    func openGlobalSearchHit(_ hit: GlobalSearchHit) {
        switch hit.kind {
        case .task, .decision:
            open(hit.sourceID)
        case .note:
            openNoteFromGlobalSearch(hit.sourceID)
        case .mail:
            openMailFromGlobalSearch(hit.sourceID)
        }
    }
}
