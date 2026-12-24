import Foundation

struct CardsDerived {
    let cardsVersion: Int
    let query: String
    let filtered: [WorkCard]
    let byColumn: [WorkColumn: [WorkCard]]
    let byQuadrant: [Int: [WorkCard]]
    let today: [WorkCard]
}

struct DecisionsDerived {
    let decisionsVersion: Int
    let query: String
    let byGroup: [DecisionGroup: [Decision]]
}

struct CardIndex {
    let version: Int
    let byID: [String: WorkCard]
}

struct DecisionIndex {
    let version: Int
    let byID: [String: Decision]
}

struct TreeIndex {
    let version: Int
    let byID: [String: TreeNode]
    let parents: [String: String]
    let searchText: [String: String]
    let flat: [TreeNode]
    let idSet: Set<String>
}

struct TreeRowsCacheEntry {
    let treeVersion: Int
    let expandedVersion: Int
    let query: String
    let rows: [TreeRow]
}

struct TreeDestinationsCacheEntry {
    let treeVersion: Int
    let destinations: [TreeDestination]
}

struct MoveDestinationsCache {
    let treeVersion: Int
    var byID: [String: [TreeDestination]]
}

struct WaitingCacheEntry {
    let cardsVersion: Int
    let decisionsVersion: Int
    let answersVersion: Int
    let query: String
    let items: [WaitingItem]
}

struct CardsLookup {
    let version: Int
    let byCustomer: [String: [WorkCard]]
    let byWho: [String: [WorkCard]]
}

struct PersonCountsCacheEntry {
    let cardsVersion: Int
    let peopleVersion: Int
    let counts: [String: Int]
}

struct CompanyNamesCacheEntry {
    let companiesVersion: Int
    let names: [String: String]
}

public struct CompanyCounts: Equatable, Sendable {
    public var people: [String: Int]
    public var contracts: [String: Int]

    public init(people: [String: Int], contracts: [String: Int]) {
        self.people = people
        self.contracts = contracts
    }
}

struct CompanyCountsCacheEntry {
    let peopleVersion: Int
    let contractsVersion: Int
    let counts: CompanyCounts
}

struct PeopleByCompanyCacheEntry {
    let version: Int
    let map: [String: [Person]]
}

struct ContractsByCompanyCacheEntry {
    let version: Int
    let map: [String: [ContractNode]]
}

public struct ContractChildCounts: Equatable, Sendable {
    public var documents: Int
    public var epics: Int
    public var amendments: Int

    public init(documents: Int, epics: Int, amendments: Int = 0) {
        self.documents = documents
        self.epics = epics
        self.amendments = amendments
    }
}

struct ContractIndex {
    let version: Int
    let byID: [String: ContractNode]
    let childCounts: [String: ContractChildCounts]
}

struct BranchOptionsCacheEntry {
    let companiesVersion: Int
    let contractsVersion: Int
    let treeVersion: Int
    let options: [TaskBranchKind: [String]]
}

struct CustomerOptionsCacheEntry {
    let companiesVersion: Int
    let peopleVersion: Int
    let names: [String]
}

struct PeopleSliceCacheEntry {
    let version: Int
    let people: [Person]
}

struct NamesCacheEntry {
    let version: Int
    let names: [String]
}

struct DayPlanCacheEntry {
    let today: Date
    let cardsVersion: Int
    let planDay: Date?
    let planEventsVersion: Int
    let plan: DayPlan
}

struct MoneyRatesKey: Equatable {
    let hours: String
    let client: String
    let internalRate: String
}

struct MoneyDerived {
    let key: MoneyRatesKey
    let hoursLine: MoneyLine
    let costLine: MoneyLine
    let marginLine: MoneyLine
}

extension DeskModel {
    func cardsDerived() -> CardsDerived {
        if let cached = cardsDerivedCache, cached.cardsVersion == cardsVersion, cached.query == queryText {
            return cached
        }
        cardsDerivedBuilds += 1
        let needle = queryText
        var filtered: [WorkCard] = []
        filtered.reserveCapacity(cards.count)
        var byColumn: [WorkColumn: [WorkCard]] = [:]
        var byQuadrant: [Int: [WorkCard]] = [:]
        var today: [WorkCard] = []
        for card in cards {
            if !needle.isEmpty {
                let text = (card.id + " " + card.title).lowercased()
                if !text.contains(needle), !semanticTaskIDs.contains(card.id) { continue }
            }
            filtered.append(card)
            byColumn[card.column, default: []].append(card)
            byQuadrant[card.quadrant, default: []].append(card)
            if card.column == .back || card.quadrant == 1 {
                today.append(card)
            }
        }
        let derived = CardsDerived(
            cardsVersion: cardsVersion,
            query: needle,
            filtered: filtered,
            byColumn: byColumn,
            byQuadrant: byQuadrant,
            today: today
        )
        cardsDerivedCache = derived
        return derived
    }

    public var filteredCards: [WorkCard] {
        cardsDerived().filtered
    }

    func decisionsDerived() -> DecisionsDerived {
        if let cached = decisionsDerivedCache,
           cached.decisionsVersion == decisionsVersion,
           cached.query == queryText {
            return cached
        }
        decisionsDerivedBuilds += 1
        let needle = queryText
        var byGroup: [DecisionGroup: [Decision]] = [:]
        for decision in decisions {
            if !needle.isEmpty {
                let text = (decision.id + " " + decision.title).lowercased()
                if !text.contains(needle) { continue }
            }
            byGroup[decision.group, default: []].append(decision)
        }
        let derived = DecisionsDerived(decisionsVersion: decisionsVersion, query: needle, byGroup: byGroup)
        decisionsDerivedCache = derived
        return derived
    }

    func cardIndex() -> CardIndex {
        if let cached = cardIndexCache, cached.version == cardsVersion {
            return cached
        }
        cardIndexBuilds += 1
        var byID: [String: WorkCard] = [:]
        byID.reserveCapacity(cards.count)
        for card in cards where byID[card.id] == nil {
            byID[card.id] = card
        }
        let index = CardIndex(version: cardsVersion, byID: byID)
        cardIndexCache = index
        return index
    }

    func decisionIndex() -> DecisionIndex {
        if let cached = decisionIndexCache, cached.version == decisionsVersion {
            return cached
        }
        decisionIndexBuilds += 1
        var byID: [String: Decision] = [:]
        byID.reserveCapacity(decisions.count)
        for decision in decisions where byID[decision.id] == nil {
            byID[decision.id] = decision
        }
        let index = DecisionIndex(version: decisionsVersion, byID: byID)
        decisionIndexCache = index
        return index
    }

    func treeIndex() -> TreeIndex {
        if let cached = treeIndexCache, cached.version == treeVersion {
            return cached
        }
        treeIndexBuilds += 1
        var byID: [String: TreeNode] = [:]
        var parents: [String: String] = [:]
        var searchText: [String: String] = [:]
        var flat: [TreeNode] = []
        var idSet: Set<String> = []
        func walk(_ nodes: [TreeNode], parent: String?) {
            for node in nodes {
                flat.append(node)
                idSet.insert(node.id)
                if byID[node.id] == nil {
                    byID[node.id] = node
                    if let parent {
                        parents[node.id] = parent
                    }
                    searchText[node.id] = (node.id + " " + node.name).lowercased()
                }
                walk(node.children, parent: node.id)
            }
        }
        walk(tree, parent: nil)
        let index = TreeIndex(
            version: treeVersion,
            byID: byID,
            parents: parents,
            searchText: searchText,
            flat: flat,
            idSet: idSet
        )
        treeIndexCache = index
        return index
    }

    func treeDestinations() -> [TreeDestination] {
        if let cached = treeDestinationsCache, cached.treeVersion == treeVersion {
            return cached.destinations
        }
        treeDestinationsBuilds += 1
        let destinations = treeIndex().flat.map { node in
            TreeDestination(id: node.id, title: "\(node.kind.title) · \(node.name)")
        }
        treeDestinationsCache = TreeDestinationsCacheEntry(treeVersion: treeVersion, destinations: destinations)
        return destinations
    }

    func moveDestinationsValue(for id: String) -> [TreeDestination] {
        var cache = moveDestinationsCache.flatMap { $0.treeVersion == treeVersion ? $0 : nil }
            ?? MoveDestinationsCache(treeVersion: treeVersion, byID: [:])
        if let cached = cache.byID[id] {
            moveDestinationsCache = cache
            return cached
        }
        moveDestinationsBuilds += 1
        let index = treeIndex()
        guard let moving = index.byID[id] else {
            cache.byID[id] = []
            moveDestinationsCache = cache
            return []
        }
        var blocked: Set<String> = []
        func collect(_ node: TreeNode) {
            blocked.insert(node.id)
            for child in node.children {
                collect(child)
            }
        }
        collect(moving)
        let destinations = treeDestinations().filter { !blocked.contains($0.id) }
        cache.byID[id] = destinations
        moveDestinationsCache = cache
        return destinations
    }

    func waitingItems() -> [WaitingItem] {
        if let cached = waitingCache,
           cached.cardsVersion == cardsVersion,
           cached.decisionsVersion == decisionsVersion,
           cached.answersVersion == answersVersion,
           cached.query == queryText {
            return cached.items
        }
        waitingBuilds += 1
        var items: [WaitingItem] = (cardsDerived().byColumn[.back] ?? []).map {
            WaitingItem(id: $0.id, title: $0.title)
        }
        items += decisions
            .filter { answers[$0.id] == nil }
            .map { WaitingItem(id: $0.id, title: $0.title) }
        waitingCache = WaitingCacheEntry(
            cardsVersion: cardsVersion,
            decisionsVersion: decisionsVersion,
            answersVersion: answersVersion,
            query: queryText,
            items: items
        )
        return items
    }

    func cardsLookup() -> CardsLookup {
        if let cached = cardsLookupCache, cached.version == cardsVersion {
            return cached
        }
        cardsLookupBuilds += 1
        var byCustomer: [String: [WorkCard]] = [:]
        var byWho: [String: [WorkCard]] = [:]
        for card in cards {
            var counted: Set<String> = []
            for branch in card.branches where branch.kind == .customer {
                let key = branch.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !key.isEmpty, counted.insert(key).inserted else { continue }
                byCustomer[key, default: []].append(card)
            }
            let whoKey = (card.who ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !whoKey.isEmpty {
                byWho[whoKey, default: []].append(card)
            }
        }
        let lookup = CardsLookup(version: cardsVersion, byCustomer: byCustomer, byWho: byWho)
        cardsLookupCache = lookup
        return lookup
    }

    public func personCardCounts() -> [String: Int] {
        if let cached = personCountsCache,
           cached.cardsVersion == cardsVersion,
           cached.peopleVersion == peopleVersion {
            return cached.counts
        }
        personCountsBuilds += 1
        let lookup = cardsLookup()
        var counts: [String: Int] = [:]
        counts.reserveCapacity(people.count)
        for person in people {
            let key = person.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch person.kind {
            case .customer:
                counts[person.id] = key.isEmpty ? 0 : (lookup.byCustomer[key]?.count ?? 0)
            case .employee, .contractor:
                counts[person.id] = key.isEmpty ? 0 : (lookup.byWho[key]?.count ?? 0)
            case .vendor, .personal, .other:
                counts[person.id] = 0
            }
        }
        personCountsCache = PersonCountsCacheEntry(
            cardsVersion: cardsVersion,
            peopleVersion: peopleVersion,
            counts: counts
        )
        return counts
    }

    public func companyNamesMap() -> [String: String] {
        if let cached = companyNamesCache, cached.companiesVersion == companiesVersion {
            return cached.names
        }
        companyNamesBuilds += 1
        var names: [String: String] = [:]
        for company in companies where names[company.id] == nil {
            names[company.id] = company.name
        }
        companyNamesCache = CompanyNamesCacheEntry(companiesVersion: companiesVersion, names: names)
        return names
    }

    public func companyCounts() -> CompanyCounts {
        if let cached = companyCountsCache,
           cached.peopleVersion == peopleVersion,
           cached.contractsVersion == contractsVersion {
            return cached.counts
        }
        companyCountsBuilds += 1
        var peopleCounts: [String: Int] = [:]
        for person in people {
            guard let id = person.companyID else { continue }
            peopleCounts[id, default: 0] += 1
        }
        var contractCounts: [String: Int] = [:]
        for node in contracts {
            for id in Set(node.participants.filter { $0.kind == .company }.map(\.entityID)) {
                contractCounts[id, default: 0] += 1
            }
        }
        let counts = CompanyCounts(people: peopleCounts, contracts: contractCounts)
        companyCountsCache = CompanyCountsCacheEntry(
            peopleVersion: peopleVersion,
            contractsVersion: contractsVersion,
            counts: counts
        )
        return counts
    }

    func peopleByCompany() -> [String: [Person]] {
        if let cached = peopleByCompanyCache, cached.version == peopleVersion {
            return cached.map
        }
        var map: [String: [Person]] = [:]
        for person in people {
            guard let id = person.companyID else { continue }
            map[id, default: []].append(person)
        }
        peopleByCompanyCache = PeopleByCompanyCacheEntry(version: peopleVersion, map: map)
        return map
    }

    func contractsByCompany() -> [String: [ContractNode]] {
        if let cached = contractsByCompanyCache, cached.version == contractsVersion {
            return cached.map
        }
        var map: [String: [ContractNode]] = [:]
        for node in contracts {
            for id in Set(node.participants.filter { $0.kind == .company }.map(\.entityID)) {
                map[id, default: []].append(node)
            }
        }
        contractsByCompanyCache = ContractsByCompanyCacheEntry(version: contractsVersion, map: map)
        return map
    }

    func contractIndex() -> ContractIndex {
        if let cached = contractIndexCache, cached.version == contractsVersion {
            return cached
        }
        contractIndexBuilds += 1
        var byID: [String: ContractNode] = [:]
        var childCounts: [String: ContractChildCounts] = [:]
        func walk(_ nodes: [ContractNode]) {
            for node in nodes {
                if byID[node.id] == nil {
                    byID[node.id] = node
                    childCounts[node.id] = ContractChildCounts(
                        documents: node.children.filter { $0.kind.isDocument }.count,
                        epics: node.children.filter { $0.kind == .epic }.count,
                        amendments: node.children.filter { $0.kind == .amendment }.count
                    )
                }
                walk(node.children)
            }
        }
        walk(contracts)
        let index = ContractIndex(version: contractsVersion, byID: byID, childCounts: childCounts)
        contractIndexCache = index
        return index
    }

    public func contractChildCounts(_ id: String) -> ContractChildCounts {
        contractIndex().childCounts[id] ?? ContractChildCounts(documents: 0, epics: 0)
    }

    func branchOptionsCacheValue() -> [TaskBranchKind: [String]] {
        if let cached = branchOptionsCache,
           cached.companiesVersion == companiesVersion,
           cached.contractsVersion == contractsVersion,
           cached.treeVersion == treeVersion {
            return cached.options
        }
        branchOptionsBuilds += 1
        var options: [TaskBranchKind: [String]] = [:]
        options[.customer] = companies.filter { $0.kind == .customer }.map(\.name)
        options[.contract] = contracts.map(\.title)
        options[.project] = treeIndex().flat.filter { $0.kind == .project }.map(\.name)
        options[.custom] = []
        branchOptionsCache = BranchOptionsCacheEntry(
            companiesVersion: companiesVersion,
            contractsVersion: contractsVersion,
            treeVersion: treeVersion,
            options: options
        )
        return options
    }

    public var customerOptions: [String] {
        if let cached = customerOptionsCache,
           cached.companiesVersion == companiesVersion,
           cached.peopleVersion == peopleVersion {
            return cached.names
        }
        customerOptionsBuilds += 1
        var names = branchOptions(for: .customer)
        for name in customerPeople.map(\.name) where !names.contains(name) {
            names.append(name)
        }
        customerOptionsCache = CustomerOptionsCacheEntry(
            companiesVersion: companiesVersion,
            peopleVersion: peopleVersion,
            names: names
        )
        return names
    }

    func customerPeopleSlice() -> [Person] {
        if let cached = customerPeopleCache, cached.version == peopleVersion {
            return cached.people
        }
        let slice = people.filter { $0.kind == .customer }
        customerPeopleCache = PeopleSliceCacheEntry(version: peopleVersion, people: slice)
        return slice
    }

    func responsiblePeopleSlice() -> [Person] {
        if let cached = responsiblePeopleCache, cached.version == peopleVersion {
            return cached.people
        }
        // Ответственного выбираем из любых контактов: синхронизированные из
        // «Контактов» люди по умолчанию имеют тип «Другое», и раньше они не
        // попадали в список.
        let slice = people
        responsiblePeopleCache = PeopleSliceCacheEntry(version: peopleVersion, people: slice)
        return slice
    }

    public var responsiblePersonNames: [String] {
        if let cached = responsibleNamesCache, cached.version == peopleVersion {
            return cached.names
        }
        var seen = Set<String>()
        let names = responsiblePeople.map(\.name).filter { !$0.isEmpty && seen.insert($0).inserted }
        responsibleNamesCache = NamesCacheEntry(version: peopleVersion, names: names)
        return names
    }

    func moneyDerived() -> MoneyDerived {
        let key = MoneyRatesKey(hours: hours, client: clientRate, internalRate: internalRate)
        if let cached = moneyDerivedCache, cached.key == key {
            return cached
        }
        moneyDerivedBuilds += 1
        let parsedHours = Money.parse(hours)
        let parsedClient = Money.parse(clientRate)
        let parsedInternal = Money.parse(internalRate)
        let derived = MoneyDerived(
            key: key,
            hoursLine: Money.hoursLine(parsedHours),
            costLine: Money.cost(client: parsedClient, hours: parsedHours),
            marginLine: Money.margin(client: parsedClient, internalRate: parsedInternal, hours: parsedHours)
        )
        moneyDerivedCache = derived
        return derived
    }
}
