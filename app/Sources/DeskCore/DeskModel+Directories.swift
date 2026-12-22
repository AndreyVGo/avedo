import Foundation

extension DeskModel {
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
        note: String?
    ) {
        guard let index = companies.firstIndex(where: { $0.id == id }) else { return }
        guard let trimmed = trimmedNonEmpty(name) else { return }
        let updated = Company(
            id: id,
            name: trimmed,
            kind: kind,
            email: cleanPersonText(email),
            phone: cleanPersonText(phone),
            note: cleanPersonText(note)
        )
        guard updated != companies[index] else { return }
        var next = companies
        next[index] = updated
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
            if copy.companyID == id { copy.companyID = nil }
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
        companyID: String? = nil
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
            companyID: cleanCompanyLink(companyID)
        )
        guard updated != people[index] else { return }
        var next = people
        next[index] = updated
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
