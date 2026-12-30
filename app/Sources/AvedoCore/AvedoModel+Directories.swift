import Foundation

extension AvedoModel {
    public func people(of kind: PersonKind?) -> [Person] {
        guard let kind else { return people }
        return people.filter { $0.kind == kind }
    }

    public var responsiblePeople: [Person] {
        responsiblePeopleSlice()
    }

    public var customerPeople: [Person] {
        customerPeopleSlice()
    }

    public func cards(ofCustomer name: String) -> [WorkCard] {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return [] }
        return cardsLookup().byCustomer[key] ?? []
    }

    public func contractNode(_ id: String) -> ContractNode? {
        contractIndex().byID[id]
    }

    public func companyPage(
        query: String = "",
        kind: CompanyKind? = nil,
        offset: Int = 0,
        limit: Int = AvedoPaging.listPageSize,
        alphabetical: Bool = false
    ) -> DirectoryPage<Company> {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let contractsByCompany = self.contractsByCompany()
        var filtered = companies.filter { company in
            guard kind == nil || company.kind == kind else { return false }
            guard !needle.isEmpty else { return true }
            return company.name.localizedCaseInsensitiveContains(needle)
                || company.kind.title.localizedCaseInsensitiveContains(needle)
                || (company.email?.localizedCaseInsensitiveContains(needle) ?? false)
                || (company.phone?.localizedCaseInsensitiveContains(needle) ?? false)
                || (company.note?.localizedCaseInsensitiveContains(needle) ?? false)
                || people.contains { person in
                    person.companyID == company.id
                        && person.name.localizedCaseInsensitiveContains(needle)
                }
                || (contractsByCompany[company.id]?.contains { node in
                    node.title.localizedCaseInsensitiveContains(needle)
                } ?? false)
        }
        if alphabetical {
            filtered.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return pageSlice(filtered, offset: offset, limit: limit)
    }

    public func personPage(
        query: String = "",
        kind: PersonKind? = nil,
        offset: Int = 0,
        limit: Int = AvedoPaging.listPageSize
    ) -> DirectoryPage<Person> {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = people.filter { person in
            guard kind == nil || person.kind == kind else { return false }
            guard !needle.isEmpty else { return true }
            let company = person.companyID.flatMap { company($0) }
            let noCompany = company == nil && "без компании".localizedCaseInsensitiveContains(needle)
            return person.name.localizedCaseInsensitiveContains(needle)
                || person.kind.title.localizedCaseInsensitiveContains(needle)
                || (company?.name.localizedCaseInsensitiveContains(needle) ?? false)
                || (person.email?.localizedCaseInsensitiveContains(needle) ?? false)
                || (person.phone?.localizedCaseInsensitiveContains(needle) ?? false)
                || (person.note?.localizedCaseInsensitiveContains(needle) ?? false)
                || noCompany
        }
        return pageSlice(filtered, offset: offset, limit: limit)
    }

    public func contractPage(
        query: String = "",
        offset: Int = 0,
        limit: Int = AvedoPaging.listPageSize
    ) -> DirectoryPage<ContractNode> {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = contracts.filter { node in
            guard !needle.isEmpty else { return true }
            return contractMatches(node, needle: needle)
        }
        return pageSlice(filtered, offset: offset, limit: limit)
    }

    /// Совпадение проекта с поиском: название, участники, документы, эпики и артефакты.
    private func contractMatches(_ node: ContractNode, needle: String) -> Bool {
        if node.title.localizedCaseInsensitiveContains(needle) { return true }
        if node.participants.contains(where: {
            projectParticipantName($0)?.localizedCaseInsensitiveContains(needle) ?? false
        }) { return true }
        if node.artifacts.contains(where: { $0.title.localizedCaseInsensitiveContains(needle) }) {
            return true
        }
        return node.children.contains { contractMatches($0, needle: needle) }
    }

    /// Число артефактов проекта: собственные и всех вложенных документов и эпиков.
    public func contractArtifactCount(_ id: String) -> Int {
        guard let node = contractCard(id) else { return 0 }
        return countArtifacts(node)
    }

    private func countArtifacts(_ node: ContractNode) -> Int {
        node.artifacts.count + node.children.reduce(0) { $0 + countArtifacts($1) }
    }

    public func hasCompany(named name: String) -> Bool {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return false }
        return companies.contains { $0.name.caseInsensitiveCompare(key) == .orderedSame }
    }

    private func pageSlice<Item>(_ all: [Item], offset: Int, limit: Int) -> DirectoryPage<Item> {
        let safeOffset = max(0, offset)
        let safeLimit = max(1, limit)
        let start = min(safeOffset, all.count)
        let end = min(start + safeLimit, all.count)
        return DirectoryPage(
            items: Array(all[start..<end]),
            total: all.count,
            hasMore: end < all.count
        )
    }

    public func contractCard(_ id: String) -> ContractNode? {
        contractNode(id)
    }

    @discardableResult
    public func addContract(title rawTitle: String, companyID: String? = nil) -> String? {
        guard let title = trimmedNonEmpty(rawTitle) else { return nil }
        let node = ContractNode(
            id: nextContractID(),
            kind: .contract,
            title: title,
            companyID: cleanCompanyLink(companyID)
        )
        contracts.append(node)
        persist()
        return node.id
    }

    public func setContractCompany(_ id: String, _ companyID: String?) {
        guard contractNode(id)?.kind == .contract else { return }
        let value = cleanCompanyLink(companyID)
        guard contractNode(id)?.companyID != value else { return }
        contracts = updatingContractNode(contracts, id: id) { $0.companyID = value }
        persist()
    }

    @discardableResult
    public func updateContract(
        _ id: String,
        title rawTitle: String,
        participants rawParticipants: [ProjectParticipant],
        undoKey: String? = nil
    ) -> Bool {
        guard let title = trimmedNonEmpty(rawTitle), contractNode(id)?.kind == .contract else { return false }
        let participants = cleanedProjectParticipants(rawParticipants)
        guard contractNode(id)?.title != title || contractNode(id)?.participants != participants else { return false }
        contracts = updatingContractNode(contracts, id: id) { node in
            node.title = title
            node.participants = participants
        }
        persist(undoKey: undoKey ?? "contract:\(id)")
        return true
    }

    /// Добавляет участника в проект; контакт с компанией автоматически добавляет
    /// компанию, если её ещё нет. Дубликаты не добавляются.
    @discardableResult
    public func addProjectParticipant(
        projectID: String,
        kind: ProjectParticipant.EntityKind,
        entityID: String,
        role: ProjectRole? = nil
    ) -> Bool {
        guard contractNode(projectID)?.kind == .contract, let node = contractNode(projectID) else { return false }
        var next = node.participants
        let exists = next.contains { $0.kind == kind && $0.entityID == entityID }
        var added = false
        if !exists, let participant = cleanedProjectParticipants([
            ProjectParticipant(kind: kind, entityID: entityID, role: role ?? defaultProjectRole(kind: kind, entityID: entityID))
        ]).first {
            next.append(participant)
            added = true
        }
        if kind == .person,
           let person = people.first(where: { $0.id == entityID }),
           let companyID = person.companyID,
           !next.contains(where: { $0.kind == .company && $0.entityID == companyID }),
           let company = cleanedProjectParticipants([
               ProjectParticipant(kind: .company, entityID: companyID, role: .defaultRole(for: companyKind(companyID)))
           ]).first {
            next.append(company)
            added = true
        }
        guard added else { return false }
        contracts = updatingContractNode(contracts, id: projectID) { $0.participants = next }
        persist()
        return true
    }

    @discardableResult
    public func setProjectParticipantRole(
        projectID: String,
        participantID: String,
        role: ProjectRole
    ) -> Bool {
        guard let node = contractNode(projectID), node.kind == .contract,
              let index = node.participants.firstIndex(where: { $0.id == participantID }) else { return false }
        let participant = node.participants[index]
        guard ProjectRole.allowed(for: participant.kind).contains(role),
              participant.role != role else { return false }
        contracts = updatingContractNode(contracts, id: projectID) { $0.participants[index].role = role }
        persist()
        return true
    }

    @discardableResult
    public func removeProjectParticipant(projectID: String, participantID: String) -> Bool {
        guard let node = contractNode(projectID), node.kind == .contract,
              node.participants.contains(where: { $0.id == participantID }) else { return false }
        contracts = updatingContractNode(contracts, id: projectID) {
            $0.participants.removeAll { $0.id == participantID }
        }
        persist()
        return true
    }

    public func projectParticipantName(_ participant: ProjectParticipant) -> String? {
        switch participant.kind {
        case .company: company(participant.entityID)?.name
        case .person: people.first { $0.id == participant.entityID }?.name
        }
    }

    /// Сводка для списка проектов: первый заказчик (или первый участник) и «+N».
    public func projectParticipantSummary(_ node: ContractNode) -> String {
        let entries = node.participants.compactMap { participant -> (ProjectParticipant, String)? in
            guard let name = projectParticipantName(participant) else { return nil }
            return (participant, name)
        }
        guard let first = entries.first(where: { $0.0.role == .customer }) ?? entries.first else {
            return deskLocalized("Без участников")
        }
        let rest = entries.count - 1
        return rest > 0 ? "\(first.1) +\(rest)" : first.1
    }

    private func defaultProjectRole(kind: ProjectParticipant.EntityKind, entityID: String) -> ProjectRole {
        switch kind {
        case .company: .defaultRole(for: companyKind(entityID))
        case .person: .defaultRole(for: people.first { $0.id == entityID }?.kind ?? .other)
        }
    }

    private func companyKind(_ id: String) -> CompanyKind {
        company(id)?.kind ?? .other
    }

    /// Участники, прошедшие проверку: только существующие компании и люди
    /// с допустимой ролью. Форма проекта сохраняется, когда проверка ничего
    /// не отбросила.
    public func cleanedProjectParticipants(_ raw: [ProjectParticipant]) -> [ProjectParticipant] {
        var seen = Set<String>()
        var result: [ProjectParticipant] = []
        for participant in raw {
            let exists: Bool
            switch participant.kind {
            case .company: exists = companies.contains { $0.id == participant.entityID }
            case .person: exists = people.contains { $0.id == participant.entityID }
            }
            guard exists,
                  ProjectRole.allowed(for: participant.kind).contains(participant.role),
                  seen.insert(participant.id).inserted else { continue }
            result.append(participant)
        }
        return result
    }

    public func company(_ id: String) -> Company? {
        companies.first { $0.id == id }
    }

    public func branchOptions(for kind: TaskBranchKind) -> [String] {
        branchOptionsCacheValue()[kind] ?? []
    }

    public func companies(of kind: CompanyKind?) -> [Company] {
        guard let kind else { return companies }
        return companies.filter { $0.kind == kind }
    }

    public func companyName(_ id: String?) -> String? {
        guard let id else { return nil }
        return companyNamesMap()[id]
    }

    @discardableResult
    public func addCompany(
        name: String,
        kind: CompanyKind,
        email: String? = nil,
        phone: String? = nil,
        note: String? = nil
    ) -> String? {
        guard let trimmed = trimmedNonEmpty(name) else { return nil }
        let id = nextCompanyID()
        companies.append(
            Company(
                id: id,
                name: trimmed,
                kind: kind,
                email: cleanPersonText(email),
                phone: cleanPersonText(phone),
                note: cleanPersonText(note)
            )
        )
        persist()
        return id
    }

    public func updateCompany(
        _ id: String,
        name: String,
        kind: CompanyKind,
        email: String?,
        phone: String?,
        note: String?,
        undoKey: String? = nil
    ) {
        guard let index = companies.firstIndex(where: { $0.id == id }) else { return }
        guard let trimmed = trimmedNonEmpty(name) else { return }
        let updated = Company(
            id: id,
            name: trimmed,
            kind: kind,
            email: cleanPersonText(email),
            phone: cleanPersonText(phone),
            note: cleanPersonText(note),
            avatar: companies[index].avatar
        )
        guard updated != companies[index] else { return }
        var next = companies
        next[index] = updated
        companies = next
        persist(undoKey: undoKey ?? "company:\(id)")
    }

    public func setCompanyAvatar(_ id: String, avatar: String?) {
        guard let index = companies.firstIndex(where: { $0.id == id }) else { return }
        var copy = companies[index]
        copy.avatar = avatar?.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.avatar?.isEmpty == true { copy.avatar = nil }
        guard copy != companies[index] else { return }
        var next = companies
        next[index] = copy
        companies = next
        persist()
    }

    public func deleteCompany(_ id: String) {
        guard companies.contains(where: { $0.id == id }) else { return }
        companies.removeAll { $0.id == id }
        if people.contains(where: { $0.companyID == id }) {
            people = people.map { person in
                var copy = person
                if copy.companyID == id { copy.companyID = nil }
                return copy
            }
        }
        contracts = clearingCompany(contracts, id: id)
        persist()
    }

    private func clearingCompany(_ nodes: [ContractNode], id: String) -> [ContractNode] {
        nodes.map { node in
            var copy = node
            copy.participants.removeAll { $0.kind == .company && $0.entityID == id }
            copy.children = clearingCompany(node.children, id: id)
            return copy
        }
    }

    public func people(ofCompany id: String) -> [Person] {
        peopleByCompany()[id] ?? []
    }

    public func contracts(ofCompany id: String) -> [ContractNode] {
        contractsByCompany()[id] ?? []
    }

    private func nextCompanyID() -> String {
        nextID(prefix: "company", taken: Set(companies.map(\.id)))
    }

    @discardableResult
    public func addContractChild(parentID: String, kind: ContractNodeKind, title rawTitle: String) -> String? {
        guard let title = trimmedNonEmpty(rawTitle) else { return nil }
        guard let parent = contractNode(parentID), parent.kind.childKinds.contains(kind) else { return nil }
        let child = ContractNode(id: nextContractID(), kind: kind, title: title)
        contracts = updatingContractNode(contracts, id: parentID) { node in
            node.children.append(child)
        }
        persist()
        return child.id
    }

    public func renameContractNode(_ id: String, to rawTitle: String) {
        guard let title = trimmedNonEmpty(rawTitle) else { return }
        guard contractNode(id)?.title != title else { return }
        contracts = updatingContractNode(contracts, id: id) { $0.title = title }
        persist()
    }

    public func deleteContractNode(_ id: String) {
        guard contractNode(id) != nil else { return }
        contracts = deletingContractNode(contracts, id: id) ?? contracts
        persist()
    }

    private func updatingContractNode(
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
            copy.children = updatingContractNode(node.children, id: id, change: change)
            return copy
        }
    }

    private func deletingContractNode(_ nodes: [ContractNode], id: String) -> [ContractNode]? {
        if nodes.contains(where: { $0.id == id }) {
            return nodes.filter { $0.id != id }
        }
        var result = nodes
        for index in result.indices {
            if let kept = deletingContractNode(result[index].children, id: id) {
                result[index].children = kept
                return result
            }
        }
        return nil
    }

    private func nextContractID() -> String {
        var taken: Set<String> = []
        func walk(_ nodes: [ContractNode]) {
            for node in nodes {
                taken.insert(node.id)
                walk(node.children)
            }
        }
        walk(contracts)
        return nextID(prefix: "contract", taken: taken)
    }

    public func cardCount(for person: Person) -> Int {
        let key = person.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return 0 }
        let lookup = cardsLookup()
        switch person.kind {
        case .customer:
            return lookup.byCustomer[key]?.count ?? 0
        case .employee, .contractor:
            return lookup.byWho[key]?.count ?? 0
        case .vendor, .personal, .other:
            return 0
        }
    }

    @discardableResult
    public func addPerson(
        name: String,
        kind: PersonKind,
        email: String? = nil,
        phone: String? = nil,
        note: String? = nil,
        companyID: String? = nil
    ) -> String? {
        guard let trimmed = trimmedNonEmpty(name) else { return nil }
        let id = nextPersonID()
        let link = cleanCompanyLink(companyID)
        people.append(
            Person(
                id: id,
                name: trimmed,
                kind: kind,
                email: cleanPersonText(email),
                phone: cleanPersonText(phone),
                note: cleanPersonText(note),
                companyID: link
            )
        )
        persist()
        return id
    }

    public func updatePerson(
        _ id: String,
        name: String,
        kind: PersonKind,
        email: String?,
        phone: String?,
        note: String?,
        companyID: String? = nil,
        undoKey: String? = nil
    ) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        guard let trimmed = trimmedNonEmpty(name) else { return }
        let updated = Person(
            id: id,
            name: trimmed,
            kind: kind,
            email: cleanPersonText(email),
            phone: cleanPersonText(phone),
            note: cleanPersonText(note),
            companyID: cleanCompanyLink(companyID),
            avatar: people[index].avatar
        )
        guard updated != people[index] else { return }
        var next = people
        next[index] = updated
        people = next
        persist(undoKey: undoKey ?? "person:\(id)")
    }

    public func setPersonAvatar(_ id: String, avatar: String?) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        var copy = people[index]
        copy.avatar = avatar?.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.avatar?.isEmpty == true { copy.avatar = nil }
        guard copy != people[index] else { return }
        var next = people
        next[index] = copy
        people = next
        persist()
    }

    private func cleanCompanyLink(_ companyID: String?) -> String? {
        guard let value = cleanPersonText(companyID),
              companies.contains(where: { $0.id == value }) else { return nil }
        return value
    }

    public func deletePerson(_ id: String) {
        guard people.contains(where: { $0.id == id }) else { return }
        var next = people
        next.removeAll { $0.id == id }
        people = next
        persist()
    }

    private func cleanPersonText(_ value: String?) -> String? {
        trimmedOrNil(value)
    }

    private func nextPersonID() -> String {
        nextID(prefix: "person", taken: Set(people.map(\.id)))
    }
}
