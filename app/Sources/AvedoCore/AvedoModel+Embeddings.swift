import Foundation

private enum EmbeddingIndexFailure: LocalizedError {
    case vectorCount
    case emptyVector
    case dimensionMismatch(Int, Int)

    var errorDescription: String? {
        switch self {
        case .vectorCount:
            return deskLocalized("Сервис вернул неверное число векторов")
        case .emptyVector:
            return deskLocalized("Сервис вернул пустой вектор")
        case .dimensionMismatch(let expected, let actual):
            return deskLocalized("Размерность вектора изменилась: \(expected) → \(actual)")
        }
    }
}

extension AvedoModel {
    private static let embeddingBatchSize = 16
    private static let maxIndexedTextLength = 6000
    private static let semanticMinScore: Float = 0.30

    private var defaultEmbeddingIndexFile: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("embeddings-index.json")
    }

    private var embeddingIndexFile: URL? {
        embeddingIndexFileURL ?? defaultEmbeddingIndexFile
    }

    public var embeddingIndexIsCurrent: Bool {
        loadEmbeddingIndexIfNeeded()
        return embeddingIndex?.isCurrent(for: embeddingChoice) ?? false
    }

    public func loadEmbeddingIndexIfNeeded() {
        guard !embeddingIndexLoaded else { return }
        embeddingIndexLoaded = true
        guard let file = embeddingIndexFile,
              let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode(EmbeddingIndex.self, from: data) else {
            applyEmbeddingIndexState(nil)
            return
        }
        embeddingIndex = stored
        applyEmbeddingIndexState(stored)
    }

    private func applyEmbeddingIndexState(_ index: EmbeddingIndex?) {
        embeddingIndex = index
        embeddingIndexCount = index?.records.count ?? 0
        embeddingIndexReady = index?.isCurrent(for: embeddingChoice) ?? false
        if let index, !index.isEmpty {
            embeddingIndexBuiltAt = embeddingIndexBuiltAt ?? Date()
        } else {
            embeddingIndexBuiltAt = nil
        }
    }

    private func saveEmbeddingIndex(_ index: EmbeddingIndex) throws {
        guard let file = embeddingIndexFile else { return }
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(index)
        try data.write(to: file, options: .atomic)
    }

    public func startEmbeddingIndexing() {
        guard !embeddingIndexRunning else { return }
        embeddingIndexTask?.cancel()
        embeddingIndexTask = Task { [weak self] in
            await self?.buildEmbeddingIndex()
        }
    }

    /// Запускает фоновое обновление существующего индекса: при старте приложения
    /// и по изменениям заметок, писем, задач и при активации окна.
    public func startEmbeddingBackgroundUpdates() {
        embeddingBackgroundUpdatesEnabled = true
        loadEmbeddingIndexIfNeeded()
        if embeddingIndexReady {
            scheduleEmbeddingIndexRefreshIfNeeded(delay: 2.0)
        }
    }

    public func notifyEmbeddingBackgroundActivation() {
        guard embeddingBackgroundUpdatesEnabled, embeddingIndexReady else { return }
        let now = Date()
        guard now.timeIntervalSince(lastEmbeddingBackgroundActivation) > 30 else { return }
        lastEmbeddingBackgroundActivation = now
        scheduleEmbeddingIndexRefreshIfNeeded(delay: 0.5)
    }

    func scheduleEmbeddingIndexRefreshIfNeeded(delay: TimeInterval? = nil) {
        guard embeddingBackgroundUpdatesEnabled, embeddingIndexReady, embeddingCalculator != nil else { return }
        if embeddingIndexRunning {
            embeddingIndexRefreshPending = true
            return
        }
        embeddingBackgroundTask?.cancel()
        let wait = max(0, delay ?? embeddingBackgroundDebounce)
        embeddingBackgroundTask = Task { [weak self] in
            if wait > 0 {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
            guard !Task.isCancelled, let self else { return }
            self.embeddingBackgroundTask = nil
            if self.embeddingIndexRunning {
                self.embeddingIndexRefreshPending = true
                return
            }
            self.embeddingIndexRefreshPending = false
            await self.buildEmbeddingIndex()
            if self.embeddingIndexRefreshPending, self.embeddingIndexReady {
                self.scheduleEmbeddingIndexRefreshIfNeeded()
            }
        }
    }

    public func stopEmbeddingIndexing() {
        embeddingIndexTask?.cancel()
        embeddingIndexTask = nil
        embeddingIndexRunning = false
    }

    /// Собирает документы заметок, писем и задач и пересчитывает только изменившиеся.
    public func buildEmbeddingIndex() async {
        guard !embeddingIndexRunning else { return }
        loadEmbeddingIndexIfNeeded()
        loadNotesIndexIfNeeded()
        await ensureMailIndexLoaded()
        let choice = embeddingChoice
        guard !choice.resolvedBaseURL.isEmpty, !choice.resolvedModel.isEmpty else {
            embeddingIndexNotice = deskLocalized("Укажите адрес сервиса и имя модели в настройках.")
            return
        }
        guard let calculator = embeddingCalculator else {
            embeddingIndexNotice = deskLocalized("Сервис эмбеддингов не подключён.")
            return
        }
        let documents = embeddingDocuments()
        guard !documents.isEmpty else {
            embeddingIndexNotice = deskLocalized("Нет данных для индексации.")
            return
        }

        embeddingIndexRunning = true
        embeddingIndexTotal = documents.count
        embeddingIndexNotice = nil
        defer {
            embeddingIndexRunning = false
            embeddingIndexTask = nil
            if embeddingIndexRefreshPending, embeddingIndexReady {
                embeddingIndexRefreshPending = false
                scheduleEmbeddingIndexRefreshIfNeeded()
            }
        }

        let key = EmbeddingIndex.modelKey(for: choice)
        var reusing: [String: EmbeddingRecord] = [:]
        if let existing = embeddingIndex, existing.modelKey == key {
            for record in existing.records {
                reusing[record.id] = record
            }
        }
        var pending: [EmbeddingDocument] = []
        for document in documents {
            if let record = reusing[document.recordID],
               record.fingerprint == document.fingerprint,
               !record.vector.isEmpty {
                continue
            }
            pending.append(document)
        }
        embeddingIndexDone = documents.count - pending.count

        var vectors: [String: [Float]] = [:]
        var dimension = pending.isEmpty
            ? (reusing.values.first?.vector.count ?? embeddingIndex?.dimension ?? 0)
            : 0
        do {
            var offset = 0
            while offset < pending.count {
                try Task.checkCancellation()
                let end = min(offset + Self.embeddingBatchSize, pending.count)
                let batch = Array(pending[offset ..< end])
                let computed = try await calculator.embed(
                    texts: batch.map(\.text),
                    choice: choice,
                    purpose: .document
                )
                guard computed.count == batch.count else { throw EmbeddingIndexFailure.vectorCount }
                for (document, raw) in zip(batch, computed) {
                    let vector = EmbeddingMath.normalized(raw)
                    guard !vector.isEmpty else { throw EmbeddingIndexFailure.emptyVector }
                    if dimension == 0 {
                        dimension = vector.count
                    } else if vector.count != dimension {
                        throw EmbeddingIndexFailure.dimensionMismatch(dimension, vector.count)
                    }
                    vectors[document.recordID] = vector
                }
                embeddingIndexDone = min(documents.count, embeddingIndexDone + batch.count)
                offset = end
            }
            try Task.checkCancellation()
            var records: [EmbeddingRecord] = []
            records.reserveCapacity(documents.count)
            for document in documents {
                if let cached = reusing[document.recordID],
                   cached.fingerprint == document.fingerprint,
                   cached.vector.count == dimension {
                    records.append(cached)
                } else if let vector = vectors[document.recordID] {
                    records.append(
                        EmbeddingRecord(
                            kind: document.kind,
                            sourceID: document.sourceID,
                            fingerprint: document.fingerprint,
                            vector: vector
                        )
                    )
                }
            }
            guard dimension > 0, !records.isEmpty else { throw EmbeddingIndexFailure.emptyVector }
            if let existing = embeddingIndex,
               existing.modelKey == key,
               existing.dimension == dimension,
               existing.records == records {
                embeddingIndexReady = true
                embeddingIndexCount = existing.records.count
                embeddingIndexNotice = nil
                embeddingIndexDone = documents.count
                return
            }
            let index = EmbeddingIndex(modelKey: key, dimension: dimension, records: records)
            try saveEmbeddingIndex(index)
            applyEmbeddingIndexState(index)
            embeddingIndexBuiltAt = Date()
            embeddingIndexNotice = nil
            embeddingIndexDone = documents.count
            refreshEmbeddingSearch()
        } catch is CancellationError {
            embeddingIndexNotice = nil
        } catch {
            embeddingIndexNotice = "\(deskLocalized("Не удалось построить индекс:")) \(error.localizedDescription)"
        }
    }

    private func embeddingDocuments() -> [EmbeddingDocument] {
        var documents: [EmbeddingDocument] = []

        let notes = notesIndexEntries.values.sorted { $0.id < $1.id }
        for entry in notes {
            let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = Self.indexedText([title, entry.body])
            guard !text.isEmpty else { continue }
            documents.append(
                EmbeddingDocument(
                    kind: .note,
                    sourceID: entry.id,
                    title: title.isEmpty ? deskLocalized("Без названия") : title,
                    text: text
                )
            )
        }

        let mail = mailIndexEntries.sorted { $0.key < $1.key }
        for (id, entry) in mail {
            let text = Self.indexedText([entry.subject, entry.sender, entry.body])
            guard !text.isEmpty else { continue }
            documents.append(
                EmbeddingDocument(
                    kind: .mail,
                    sourceID: id,
                    title: entry.subject.trimmingCharacters(in: .whitespacesAndNewlines),
                    text: text
                )
            )
        }

        for card in cards {
            var parts = [card.title, card.description]
            parts.append(contentsOf: card.branches.map(\.name))
            parts.append(contentsOf: card.customFields.values)
            let text = Self.indexedText(parts)
            guard !text.isEmpty else { continue }
            documents.append(
                EmbeddingDocument(kind: .task, sourceID: card.id, title: card.title, text: text)
            )
        }
        return documents
    }

    private static func indexedText(_ parts: [String]) -> String {
        var text = parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        if text.count > maxIndexedTextLength {
            text = String(text.prefix(maxIndexedTextLength))
        }
        return text
    }

    /// Настроены ли адрес и модель эмбеддингов.
    public var semanticSearchIsConfigured: Bool {
        !embeddingBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !embeddingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Готов ли смысловой индекс к запросу без пересборки.
    public var semanticSearchIsReady: Bool {
        loadEmbeddingIndexIfNeeded()
        guard embeddingCalculator != nil,
              let index = embeddingIndex,
              index.isCurrent(for: embeddingChoice) else {
            return false
        }
        return true
    }

    /// Спокойное пояснение, почему смысловая часть сейчас не работает;
    /// `nil` — индекс готов и его можно спрашивать.
    public var semanticSearchNotice: String? {
        guard semanticSearchIsConfigured else {
            return deskLocalized("Смысловой поиск не настроен.")
        }
        guard semanticSearchIsReady else {
            return deskLocalized("Индекс не построен.")
        }
        return nil
    }

    /// Смысловой поиск по построенному индексу текущей модели. Если индекса нет,
    /// возвращает пустой список и не обращается к сервису. Успешные запросы
    /// кэшируются в памяти (LRU на `semanticQueryCacheLimit`), ошибки и пустые
    /// векторы не кэшируются; смена индекса или настроек эмбеддингов сбрасывает кэш.
    public func semanticSearch(query raw: String, limit: Int = 12) async -> [SemanticHit] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        loadEmbeddingIndexIfNeeded()
        let choice = embeddingChoice
        guard let index = embeddingIndex,
              index.isCurrent(for: choice),
              let calculator = embeddingCalculator else {
            return []
        }
        let cacheKey = "\(limit)|\(text)"
        if let cached = cachedSemanticHits(for: cacheKey) {
            semanticNotice = nil
            return cached
        }
        do {
            let vectors = try await calculator.embed(
                texts: [text],
                choice: choice,
                purpose: .query
            )
            guard let rawVector = vectors.first else { return [] }
            let vector = EmbeddingMath.normalized(rawVector)
            guard !vector.isEmpty else { return [] }
            let hits = index.search(
                vector: vector,
                limit: max(limit * 3, 24),
                minScore: Self.semanticMinScore
            )
            semanticNotice = nil
            let result = Array(resolveSemanticHits(hits).prefix(limit))
            storeSemanticHits(result, for: cacheKey)
            return result
        } catch is CancellationError {
            return []
        } catch {
            semanticNotice = "\(deskLocalized("Смысловой поиск недоступен:")) \(error.localizedDescription)"
            return []
        }
    }

    func clearSemanticSearchCache() {
        semanticQueryCache.removeAll()
        semanticQueryCacheOrder.removeAll()
    }

    private func cachedSemanticHits(for key: String) -> [SemanticHit]? {
        guard let hits = semanticQueryCache[key] else { return nil }
        if let index = semanticQueryCacheOrder.firstIndex(of: key) {
            semanticQueryCacheOrder.remove(at: index)
        }
        semanticQueryCacheOrder.append(key)
        return hits
    }

    private func storeSemanticHits(_ hits: [SemanticHit], for key: String) {
        semanticQueryCache[key] = hits
        if let index = semanticQueryCacheOrder.firstIndex(of: key) {
            semanticQueryCacheOrder.remove(at: index)
        }
        semanticQueryCacheOrder.append(key)
        while semanticQueryCacheOrder.count > semanticQueryCacheLimit {
            let evicted = semanticQueryCacheOrder.removeFirst()
            semanticQueryCache.removeValue(forKey: evicted)
        }
    }

    private func resolveSemanticHits(_ hits: [VectorHit]) -> [SemanticHit] {
        var result: [SemanticHit] = []
        result.reserveCapacity(hits.count)
        for hit in hits {
            switch hit.kind {
            case .note:
                let entry = notesIndexEntries[hit.sourceID]
                let summary = notesPicture?.notes.first { $0.id == hit.sourceID } ?? entry?.summary
                guard let summary else { continue }
                let excerpt = entry.map { Self.excerpt($0.body, fallback: $0.title) } ?? summary.folderName
                result.append(
                    SemanticHit(
                        kind: .note,
                        sourceID: hit.sourceID,
                        title: summary.displayTitle,
                        excerpt: excerpt,
                        score: hit.score
                    )
                )
            case .mail:
                guard let entry = mailIndexEntries[hit.sourceID] else { continue }
                let title = entry.subject.trimmingCharacters(in: .whitespacesAndNewlines)
                result.append(
                    SemanticHit(
                        kind: .mail,
                        sourceID: hit.sourceID,
                        title: title.isEmpty ? deskLocalized("Без темы") : title,
                        excerpt: MailSnippet.make(from: entry.body, limit: 120),
                        score: hit.score
                    )
                )
            case .task:
                guard let card = card(hit.sourceID) else { continue }
                let excerpt = card.description.trimmingCharacters(in: .whitespacesAndNewlines)
                result.append(
                    SemanticHit(
                        kind: .task,
                        sourceID: hit.sourceID,
                        title: card.title,
                        excerpt: Self.excerpt(excerpt, fallback: card.who ?? ""),
                        score: hit.score
                    )
                )
            }
        }
        return result
    }

    private static func excerpt(_ text: String, fallback: String) -> String {
        let compact = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        let source = compact.isEmpty ? fallback : compact
        if source.count <= 120 { return source }
        return String(source.prefix(120)) + "…"
    }

    // MARK: - Смысловой поиск в глобальной строке

    public func refreshEmbeddingSearch() {
        semanticSearchTask?.cancel()
        semanticSearchTask = nil
        semanticGeneration += 1
        let generation = semanticGeneration
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            semanticHits = []
            semanticNotice = nil
            if !semanticTaskIDs.isEmpty {
                semanticTaskIDs = []
                cardsDerivedCache = nil
            }
            return
        }
        loadEmbeddingIndexIfNeeded()
        guard let index = embeddingIndex,
              index.isCurrent(for: embeddingChoice),
              embeddingCalculator != nil else {
            semanticHits = []
            semanticNotice = nil
            if !semanticTaskIDs.isEmpty {
                semanticTaskIDs = []
                cardsDerivedCache = nil
            }
            return
        }
        semanticSearchTask = Task { [weak self] in
            guard let self else { return }
            let hits = await self.semanticSearch(query: text, limit: 12)
            guard !Task.isCancelled, self.semanticGeneration == generation else { return }
            self.semanticHits = hits
            let ids = Set(hits.filter { $0.kind == .task }.map(\.sourceID))
            if ids != self.semanticTaskIDs {
                self.semanticTaskIDs = ids
                self.cardsDerivedCache = nil
            }
        }
    }

    /// Гибридный поиск заметок: словесные совпадения остаются первыми,
    /// смысловые добавляются после них без дублей.
    public func hybridSearchNotes(query: String, folderID: String? = nil) async -> [AvedoNoteSummary] {
        let word = searchNotes(query: query, folderID: folderID)
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return word }
        let hits = await semanticSearch(query: text, limit: 50).filter { $0.kind == .note }
        guard !hits.isEmpty else { return word }
        var seen = Set(word.map(\.id))
        var merged = word
        for hit in hits {
            guard seen.insert(hit.sourceID).inserted else { continue }
            guard let summary = notesPicture?.notes.first(where: { $0.id == hit.sourceID })
                ?? notesIndexEntries[hit.sourceID]?.summary else { continue }
            if let folderID, summary.folderID != folderID { continue }
            merged.append(summary)
        }
        return Array(merged.prefix(50))
    }

    /// Асинхронно дополняет поиск по индексу писем смысловыми совпадениями.
    /// Вызывается из строки поиска почты при включённом поиске по всем ящикам.
    public func requestSemanticMailSearch(query raw: String, scope: MailFilter.Scope, linkedOnly: Bool) {
        semanticMailTask?.cancel()
        semanticMailTask = nil
        semanticMailGeneration += 1
        let generation = semanticMailGeneration
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "\(text.lowercased())|\(scope.rawValue)|\(linkedOnly)"
        if text.isEmpty {
            semanticMailQueryKey = ""
            if !semanticMailIDs.isEmpty {
                semanticMailIDs = []
                invalidateMailSearchCache()
                mailProjectionCache = nil
            }
            return
        }
        loadEmbeddingIndexIfNeeded()
        guard let index = embeddingIndex,
              index.isCurrent(for: embeddingChoice),
              embeddingCalculator != nil else {
            semanticMailQueryKey = ""
            if !semanticMailIDs.isEmpty {
                semanticMailIDs = []
                invalidateMailSearchCache()
                mailProjectionCache = nil
            }
            return
        }
        semanticMailTask = Task { [weak self] in
            guard let self else { return }
            let hits = await self.semanticSearch(query: text, limit: 50).filter { $0.kind == .mail }
            guard !Task.isCancelled, self.semanticMailGeneration == generation else { return }
            let ids = Set(hits.map(\.sourceID))
            if ids != self.semanticMailIDs || self.semanticMailQueryKey != key {
                self.semanticMailIDs = ids
                self.semanticMailQueryKey = key
                self.invalidateMailSearchCache()
                self.mailProjectionCache = nil
            }
        }
    }

    /// Гибридный поиск писем по локальному индексу.
    public func hybridSearchMail(
        query: String,
        scope: MailFilter.Scope,
        linkedOnly: Bool = false,
        linkedKeys: Set<String>? = nil
    ) async -> [AvedoLetter] {
        let word = searchMailIndex(query: query, scope: scope, linkedOnly: linkedOnly, linkedKeys: linkedKeys)
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return word }
        let hits = await semanticSearch(query: text, limit: 50).filter { $0.kind == .mail }
        guard !hits.isEmpty else { return word }
        let keys = linkedKeys ?? linkedLetterKeys()
        var seen = Set(word.map(\.id))
        var merged = word
        for hit in hits {
            guard seen.insert(hit.sourceID).inserted,
                  let entry = mailIndexEntries[hit.sourceID] else { continue }
            let letter = AvedoLetter(
                id: hit.sourceID,
                mailboxID: entry.mailboxID,
                messageID: entry.messageID,
                subject: entry.subject,
                sender: entry.sender,
                received: Date(timeIntervalSince1970: entry.received),
                read: true,
                flagged: false,
                flagIndex: -1,
                rfcID: entry.rfcID
            )
            if linkedOnly, !MailLetterLinks.isLinked(letter, keys: keys) { continue }
            merged.append(letter)
        }
        return Array(merged.prefix(200))
    }

    // MARK: - Открытие смысловых результатов

    public func openSemanticHit(_ hit: SemanticHit) {
        switch hit.kind {
        case .task:
            open(hit.sourceID)
        case .note:
            openNoteFromGlobalSearch(hit.sourceID)
        case .mail:
            openMailFromGlobalSearch(hit.sourceID)
        }
    }

    public func openNoteFromGlobalSearch(_ id: String) {
        guard !id.isEmpty else { return }
        loadNotesIndexIfNeeded()
        show(section: .notes)
        openNote(id)
        notesOpenReaderToken += 1
    }

    public func openMailFromGlobalSearch(_ id: String) {
        guard let entry = mailIndexEntries[id] else { return }
        show(section: .mail)
        if mailMailboxID != entry.mailboxID {
            showMailbox(entry.mailboxID)
        }
        openLetter(id)
    }
}
