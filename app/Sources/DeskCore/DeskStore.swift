import Foundation

public struct Rates: Equatable, Sendable {
    public var hours: String
    public var client: String
    public var internalRate: String

    public init(hours: String, client: String, internalRate: String) {
        self.hours = hours
        self.client = client
        self.internalRate = internalRate
    }
}

public enum EmbeddingProvider: String, Equatable, Hashable, Sendable, CaseIterable {
    case api
    case ollama

    public var title: String {
        switch self {
        case .api: "Внешний API"
        case .ollama: "Ollama"
        }
    }
}

public struct EmbeddingChoice: Equatable, Sendable {
    public var provider: EmbeddingProvider
    public var name: String

    public init(provider: EmbeddingProvider = .api, name: String = "") {
        self.provider = provider
        self.name = name
    }

    public var isDefault: Bool {
        provider == .api && name.isEmpty
    }
}

public struct AgentCommand: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var executable: String
    public var arguments: [String]
    public var oneShotFlags: [String]

    public init(
        id: String,
        title: String,
        executable: String,
        arguments: [String],
        oneShotFlags: [String] = []
    ) {
        self.id = id
        self.title = title
        self.executable = executable
        self.arguments = arguments
        self.oneShotFlags = oneShotFlags
    }
}

public struct DeskSettings: Equatable, Sendable {
    public var showManage: Bool
    public var showProject: Bool
    public var showMoney: Bool
    public var showClosed: Bool
    public var place: Place
    public var expanded: Set<String>
    public var commands: [AgentCommand]
    public var embedding: EmbeddingChoice
    public var mailAccountOrder: [String]
    public var mailMailboxOrder: [String]
    public var mailCollapsedAccounts: [String]
    public var mailFavoriteMailboxes: [String]
    public var mailBlockedSenders: [String]

    public init(
        showManage: Bool,
        showProject: Bool,
        showMoney: Bool,
        showClosed: Bool,
        place: Place,
        expanded: Set<String>,
        commands: [AgentCommand] = [],
        embedding: EmbeddingChoice = EmbeddingChoice(),
        mailAccountOrder: [String] = [],
        mailMailboxOrder: [String] = [],
        mailCollapsedAccounts: [String] = [],
        mailFavoriteMailboxes: [String] = [],
        mailBlockedSenders: [String] = []
    ) {
        self.showManage = showManage
        self.showProject = showProject
        self.showMoney = showMoney
        self.showClosed = showClosed
        self.place = place
        self.expanded = expanded
        self.commands = commands
        self.embedding = embedding
        self.mailAccountOrder = mailAccountOrder
        self.mailMailboxOrder = mailMailboxOrder
        self.mailCollapsedAccounts = mailCollapsedAccounts
        self.mailFavoriteMailboxes = mailFavoriteMailboxes
        self.mailBlockedSenders = mailBlockedSenders
    }
}

public enum PersonKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case employee
    case contractor
    case vendor
    case customer
    case personal
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .employee: "Сотрудник"
        case .contractor: "Подрядчик"
        case .vendor: "Вендор"
        case .customer: "Заказчик"
        case .personal: "Личный"
        case .other: "Другое"
        }
    }

    public var pluralTitle: String {
        switch self {
        case .employee: "Сотрудники"
        case .contractor: "Подрядчики"
        case .vendor: "Вендоры"
        case .customer: "Заказчики"
        case .personal: "Личные"
        case .other: "Другие"
        }
    }
}

public struct Person: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var kind: PersonKind
    public var email: String?
    public var phone: String?
    public var note: String?
    public var companyID: String?

    public init(
        id: String,
        name: String,
        kind: PersonKind,
        email: String? = nil,
        phone: String? = nil,
        note: String? = nil,
        companyID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.email = email
        self.phone = phone
        self.note = note
        self.companyID = companyID
    }
}

public enum CompanyKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case customer
    case contractor
    case vendor

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .customer: "Заказчик"
        case .contractor: "Подрядчик"
        case .vendor: "Вендор"
        }
    }

    public var pluralTitle: String {
        switch self {
        case .customer: "Заказчики"
        case .contractor: "Подрядчики"
        case .vendor: "Вендоры"
        }
    }
}

public struct Company: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var kind: CompanyKind
    public var email: String?
    public var phone: String?
    public var note: String?

    public init(
        id: String,
        name: String,
        kind: CompanyKind,
        email: String? = nil,
        phone: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.email = email
        self.phone = phone
        self.note = note
    }
}

public enum ContractNodeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case contract
    case amendment
    case appendix
    case epic
    case work

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .contract: "Договор"
        case .amendment: "Доп. соглашение"
        case .appendix: "Приложение"
        case .epic: "Эпик"
        case .work: "Рабочее задание"
        }
    }

    public var childKinds: [ContractNodeKind] {
        switch self {
        case .contract: [.amendment, .appendix, .work, .epic]
        default: []
        }
    }

    public var isDocument: Bool {
        switch self {
        case .contract, .epic: false
        case .amendment, .appendix, .work: true
        }
    }

    public static let documentKinds: [ContractNodeKind] = [.amendment, .appendix, .work]
}

public struct ContractNode: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: ContractNodeKind
    public var title: String
    public var companyID: String?
    public var artifacts: [ArtifactLink]
    public var children: [ContractNode]

    public init(
        id: String,
        kind: ContractNodeKind,
        title: String,
        companyID: String? = nil,
        artifacts: [ArtifactLink] = [],
        children: [ContractNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.companyID = companyID
        self.artifacts = artifacts
        self.children = children
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case title
        case companyID
        case artifacts
        case children
    }

    /// Чтение устойчиво к старому формату: поля `artifacts` может не быть,
    /// невалидные элементы и дубли пропускаются. Не-массив проверяется
    /// хранилищем до декодирования, чтобы дать понятную ошибку файла.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        kind = try container.decode(ContractNodeKind.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        companyID = try container.decodeIfPresent(String.self, forKey: .companyID)
        children = try container.decodeIfPresent([ContractNode].self, forKey: .children) ?? []
        if container.contains(.artifacts) {
            let raw = try container.decode([FailableArtifactLink].self, forKey: .artifacts)
            artifacts = ContractNode.cleanedArtifacts(raw.compactMap(\.value))
        } else {
            artifacts = []
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(companyID, forKey: .companyID)
        if !artifacts.isEmpty {
            try container.encode(artifacts, forKey: .artifacts)
        }
        try container.encode(children, forKey: .children)
    }

    static func cleanedArtifacts(_ raw: [ArtifactLinkDTO]) -> [ArtifactLink] {
        var seen = Set<String>()
        var result: [ArtifactLink] = []
        for item in raw {
            guard let rawID = item.id?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawID.isEmpty,
                  UUID(uuidString: rawID) != nil,
                  seen.insert(rawID).inserted else { continue }
            let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(ArtifactLink(id: rawID, title: title))
        }
        return result
    }
}

/// Элемент массива `artifacts` из `contracts.json`: читается мягко,
/// отсутствующие или нестроковые поля дают nil и отбрасываются.
struct ArtifactLinkDTO: Decodable {
    var id: String?
    var title: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case title
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try? container.decode(String.self, forKey: .id)
        title = try? container.decode(String.self, forKey: .title)
    }
}

/// Оборачивает элемент массива: битый или не-объект превращается в nil,
/// а не ломает чтение всего `contracts.json`.
private struct FailableArtifactLink: Decodable {
    let value: ArtifactLinkDTO?

    init(from decoder: Decoder) throws {
        value = try? ArtifactLinkDTO(from: decoder)
    }
}

public struct DeskSnapshot: Equatable, Sendable {
    public var cards: [WorkCard]
    public var decisions: [Decision]
    public var answers: [String: String]
    public var tree: [TreeNode]
    public var rates: Rates
    public var settings: DeskSettings
    public var people: [Person]
    public var companies: [Company]
    public var contracts: [ContractNode]

    public init(
        cards: [WorkCard],
        decisions: [Decision],
        answers: [String: String],
        tree: [TreeNode],
        rates: Rates,
        settings: DeskSettings,
        people: [Person] = [],
        companies: [Company] = [],
        contracts: [ContractNode] = []
    ) {
        self.cards = cards
        self.decisions = decisions
        self.answers = answers
        self.tree = tree
        self.rates = rates
        self.settings = settings
        self.people = people
        self.companies = companies
        self.contracts = contracts
    }

    public static let empty = DeskSnapshot(
        cards: [],
        decisions: [],
        answers: [:],
        tree: [],
        rates: Rates(hours: "", client: "", internalRate: ""),
        settings: DeskSettings(
            showManage: true,
            showProject: true,
            showMoney: true,
            showClosed: false,
            place: Place(section: .today, taskLayout: .board, cardID: nil),
            expanded: []
        ),
        people: []
    )
}

public protocol DeskStoring: AnyObject {
    func load() throws -> DeskSnapshot
    func save(_ snapshot: DeskSnapshot) throws
    /// Сохраняет только настройки (settings.json), не трогая карточки,
    /// решения и справочники. Нужна для навигации и переключателей вида.
    func saveSettings(_ settings: DeskSettings) throws
    var agentWorkingDirectory: String? { get }
}

public extension DeskStoring {
    /// Заглушка для хранилищ, которым не нужна раздельная запись настроек.
    func saveSettings(_ settings: DeskSettings) throws {}
}
