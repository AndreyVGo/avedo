import Foundation

extension AvedoModel {
    // MARK: - Хранилище артефактов

    /// Подключает поиск артефактов. Само по себе ничего не ищет.
    public func useArtifacts(_ search: (any ArtifactSearching)?) {
        artifactsSearchGeneration += 1
        if artifactsSearching {
            artifactsSearch?.cancel()
        }
        artifactsSearch = search
        artifactsSearching = false
        artifactsSearchHits = []
        artifactsSearchNotice = nil
    }

    /// Файл локального реестра: явно подставленный URL, иначе
    /// `Application Support/Avedo/artifacts-map.json` для рабочего хранилища.
    /// Без хранилища и без явного URL реестр живёт только в памяти.
    public var artifactsMapFile: URL? {
        if let artifactsMapFileURL { return artifactsMapFileURL }
        guard store != nil else { return nil }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("artifacts-map.json")
    }

    /// Ленивая загрузка реестра при первом обращении. Битый или отсутствующий
    /// файл читается как пустой и не роняет приложение.
    public func loadArtifactsMapIfNeeded() {
        guard !artifactsMapLoaded else { return }
        artifactsMapLoaded = true
        guard let file = artifactsMapFile else { return }
        AvedoPerf.mark("artifacts.load.begin")
        let loaded = ArtifactsMap.load(from: file)
        if artifactsMap.entries.isEmpty {
            artifactsMap = loaded
        }
        AvedoPerf.mark("artifacts.load.end entries=\(loaded.entries.count)")
    }

    @discardableResult
    private func saveArtifactsMap(_ map: ArtifactsMap, failureNotice: Bool = true) -> Bool {
        artifactsMap = map
        guard let file = artifactsMapFile else { return true }
        if map.save(to: file) { return true }
        if failureNotice {
            artifactsNotice = "Не удалось сохранить список артефактов"
        }
        return false
    }

    // MARK: - Добавление в реестр

    /// Добавляет файл или папку в реестр и возвращает ссылку для задачи/договора.
    /// Отсутствующий файл даёт nil и уведомление.
    @discardableResult
    public func addArtifact(url: URL) -> ArtifactLink? {
        addArtifacts(urls: [url]).first
    }

    /// Добавляет несколько файлов; дубли определяются реестром и возвращаются
    /// одной ссылкой. Частично отсутствующие файлы дают уведомление.
    @discardableResult
    public func addArtifacts(urls: [URL]) -> [ArtifactLink] {
        loadArtifactsMapIfNeeded()
        artifactsNotice = nil
        guard !urls.isEmpty else { return [] }
        var map = artifactsMap
        var records: [ArtifactRecord] = []
        var missing = 0
        for url in urls {
            guard url.isFileURL else {
                missing += 1
                continue
            }
            if let record = map.add(url: url) {
                records.append(record)
            } else {
                missing += 1
            }
        }
        guard !records.isEmpty else {
            if urls.count == 1, let url = urls.first {
                let name = url.lastPathComponent
                artifactsNotice = "Файл не найден: \(name.isEmpty ? url.path : name)"
            } else {
                artifactsNotice = "Файлы не найдены"
            }
            return []
        }
        var seen = Set<String>()
        let links = records.compactMap { record -> ArtifactLink? in
            guard seen.insert(record.id).inserted else { return nil }
            return ArtifactLink(id: record.id, title: record.title)
        }
        let saved = saveArtifactsMap(map, failureNotice: false)
        if !saved {
            artifactsNotice = "Не удалось сохранить список артефактов"
        } else if missing > 0 {
            artifactsNotice = "Некоторые файлы не найдены и не добавлены"
        }
        return links
    }

    /// Записи реестра: сначала недавно добавленные.
    public func recentArtifacts(limit: Int = 10) -> [ArtifactRecord] {
        loadArtifactsMapIfNeeded()
        return artifactsMap.recent(limit: limit)
    }

    // MARK: - Привязка к задаче

    /// Привязывает ссылку артефакта к задаче. Дубликат по `id` не добавляется,
    /// остальные поля карточки не меняются.
    @discardableResult
    public func bindArtifact(to cardID: String, link: ArtifactLink) -> Bool {
        artifactsNotice = nil
        guard UUID(uuidString: link.id) != nil else { return false }
        guard let current = card(cardID) else { return false }
        if current.artifacts.contains(where: { $0.id == link.id }) { return true }
        var clean = link
        clean.title = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return updateCard(cardID) { $0.artifacts.append(clean) }
    }

    /// Убирает ссылку из задачи. Запись реестра и файл на диске остаются.
    public func unbindArtifact(from cardID: String, artifactID: String) {
        updateCard(cardID) { $0.artifacts.removeAll { $0.id == artifactID } }
    }

    public func artifactLinks(for card: WorkCard) -> [ArtifactLink] {
        card.artifacts
    }

    public func artifactLinks(for cardID: String) -> [ArtifactLink] {
        card(cardID)?.artifacts ?? []
    }

    // MARK: - Привязка к договору и его узлам

    /// Привязывает ссылку к договору (`nodeID == nil`) или узлу в его дереве.
    @discardableResult
    public func bindArtifact(
        toContract contractID: String,
        nodeID: String? = nil,
        link: ArtifactLink
    ) -> Bool {
        artifactsNotice = nil
        guard UUID(uuidString: link.id) != nil else { return false }
        guard let root = contractNode(contractID) else { return false }
        if let nodeID, !Self.contractNodeExists(in: root.children, id: nodeID) {
            return false
        }
        let targetID = nodeID ?? contractID
        guard let target = contractNode(targetID) else { return false }
        if target.artifacts.contains(where: { $0.id == link.id }) { return true }
        var clean = link
        clean.title = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
        contracts = updatingContractsForArtifacts(contracts, id: targetID) {
            $0.artifacts.append(clean)
        }
        persist()
        return true
    }

    /// Снимает ссылку у договора (`nodeID == nil`) или узла в его дереве.
    /// Остальные узлы, иерархия и запись реестра не меняются.
    public func unbindArtifact(
        fromContract contractID: String,
        nodeID: String? = nil,
        artifactID: String
    ) {
        guard let root = contractNode(contractID) else { return }
        if let nodeID, !Self.contractNodeExists(in: root.children, id: nodeID) {
            return
        }
        let targetID = nodeID ?? contractID
        guard let target = contractNode(targetID),
              target.artifacts.contains(where: { $0.id == artifactID }) else { return }
        contracts = updatingContractsForArtifacts(contracts, id: targetID) {
            $0.artifacts.removeAll { $0.id == artifactID }
        }
        persist()
    }

    public func artifactLinks(for node: ContractNode) -> [ArtifactLink] {
        node.artifacts
    }

    public func artifactLinks(forContractNode id: String) -> [ArtifactLink] {
        contractNode(id)?.artifacts ?? []
    }

    private func updatingContractsForArtifacts(
        _ nodes: [ContractNode],
        id: String,
        change: (inout ContractNode) -> Void
    ) -> [ContractNode] {
        nodes.map { node in
            if node.id == id {
                var copy = node
                change(&copy)
                return copy
            }
            var copy = node
            copy.children = updatingContractsForArtifacts(node.children, id: id, change: change)
            return copy
        }
    }

    private static func contractNodeExists(in nodes: [ContractNode], id: String) -> Bool {
        for node in nodes {
            if node.id == id { return true }
            if contractNodeExists(in: node.children, id: id) { return true }
        }
        return false
    }

    // MARK: - Разрешение ссылки

    /// URL файла по ссылке. Сначала закладка, затем путь. Если файл
    /// переименован или изменён — запись обновляется и сохраняется.
    /// Пропавший файл даёт уведомление, но ссылка у сущности остаётся.
    public func artifactURL(for link: ArtifactLink) -> URL? {
        loadArtifactsMapIfNeeded()
        artifactsNotice = nil
        guard let record = artifactsMap.record(id: link.id) else {
            artifactsNotice = "Артефакт не найден"
            return nil
        }
        guard artifactsMap.resolve(id: link.id) != nil else {
            let title = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
            artifactsNotice = "Файл не найден: \(title.isEmpty ? record.title : title)"
            return nil
        }
        var map = artifactsMap
        if let refreshed = map.refresh(id: link.id),
           refreshed.path != record.path
            || refreshed.title != record.title
            || refreshed.kind != record.kind
            || refreshed.size != record.size
            || refreshed.modified != record.modified {
            artifactsMap = map
            if let file = artifactsMapFile, !map.save(to: file) {
                artifactsNotice = "Не удалось сохранить список артефактов"
            }
        }
        guard let url = artifactsMap.resolve(id: link.id) else {
            let title = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
            artifactsNotice = "Файл не найден: \(title.isEmpty ? record.title : title)"
            return nil
        }
        return url
    }

    /// Запись реестра для UI: тип, размер, путь и время изменения.
    public func artifactRecord(for link: ArtifactLink) -> ArtifactRecord? {
        loadArtifactsMapIfNeeded()
        return artifactsMap.record(id: link.id)
    }

    public func artifactRecord(forID id: String) -> ArtifactRecord? {
        loadArtifactsMapIfNeeded()
        return artifactsMap.record(id: id)
    }

    public func artifactExists(_ link: ArtifactLink) -> Bool {
        loadArtifactsMapIfNeeded()
        return artifactsMap.resolve(id: link.id) != nil
    }

    /// Производный снимок раздела «Артефакты» по компаниям, проектам и задачам.
    public var artifactSpace: ArtifactSpace {
        if let cache = artifactSpaceCache,
           cache.cardsVersion == cardsVersion,
           cache.contractsVersion == contractsVersion,
           cache.companiesVersion == companiesVersion,
           cache.map == artifactsMap {
            return cache.snapshot
        }
        let snapshot = ArtifactSpace.build(
            companies: companies,
            contracts: contracts,
            cards: cards,
            registry: artifactsMap
        )
        artifactSpaceCache = ArtifactSpaceCache(
            cardsVersion: cardsVersion,
            contractsVersion: contractsVersion,
            companiesVersion: companiesVersion,
            map: artifactsMap,
            snapshot: snapshot
        )
        return snapshot
    }

    // MARK: - Поиск

    /// Поиск файлов по имени через подключённый `ArtifactSearching`.
    /// Предыдущий запрос отменяется, поздний ответ отбрасывается по поколению.
    /// Пустой запрос показывает недавние артефакты из реестра.
    public func searchArtifacts(query: String, roots: [URL] = []) {
        artifactsSearchGeneration += 1
        let generation = artifactsSearchGeneration
        if artifactsSearching {
            artifactsSearch?.cancel()
        }
        artifactsSearchNotice = nil
        artifactsSearchHits = []
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            artifactsSearchHits = recentArtifactHits(limit: 50)
            artifactsSearching = false
            return
        }
        guard let search = artifactsSearch else {
            artifactsSearching = false
            artifactsSearchNotice = "Поиск артефактов не подключён"
            return
        }
        artifactsSearching = true
        search.search(query: trimmed, roots: roots, limit: 50) { [weak self] result in
            guard let self, self.artifactsSearchGeneration == generation else { return }
            self.artifactsSearching = false
            switch result {
            case .success(let hits):
                self.artifactsSearchHits = hits
                self.artifactsSearchNotice = nil
            case .failure(.cancelled):
                self.artifactsSearchHits = []
                self.artifactsSearchNotice = "Поиск отменён"
            case .failure(.timedOut):
                self.artifactsSearchHits = []
                self.artifactsSearchNotice = "Поиск занял слишком много времени"
            case .failure(.failed(let message)):
                self.artifactsSearchHits = []
                let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
                self.artifactsSearchNotice = text.isEmpty
                    ? "Не удалось выполнить поиск"
                    : "Не удалось выполнить поиск: \(text)"
            }
        }
    }

    /// Отменяет текущий поиск; поздний ответ не применяется.
    public func cancelArtifactSearch() {
        artifactsSearchGeneration += 1
        if artifactsSearching {
            artifactsSearch?.cancel()
        }
        artifactsSearching = false
        artifactsSearchHits = []
        artifactsSearchNotice = nil
    }

    private func recentArtifactHits(limit: Int) -> [ArtifactSearchHit] {
        loadArtifactsMapIfNeeded()
        return artifactsMap.recent(limit: limit).map { record in
            ArtifactSearchHit(
                path: record.path,
                name: record.title,
                kind: record.kind,
                size: record.size,
                modified: record.modified.map { Date(timeIntervalSince1970: $0) }
            )
        }
    }
}
