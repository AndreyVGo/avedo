import Foundation

public enum EmbeddingProvider: String, Equatable, Hashable, Sendable, CaseIterable {
    case api
    case ollama
    case lmStudio = "lmstudio"
    case openAI = "openai"
    case voyage = "voyage"

    public var title: String {
        switch self {
        case .api: deskLocalized("OpenAI-совместимый API")
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .openAI: "OpenAI"
        case .voyage: deskLocalized("Voyage AI (Anthropic)")
        }
    }
}

public struct EmbeddingChoice: Equatable, Sendable {
    public var provider: EmbeddingProvider
    public var name: String
    /// Базовый адрес сервиса; пустой означает адрес по умолчанию для провайдера.
    public var baseURL: String

    public init(provider: EmbeddingProvider = .api, name: String = "", baseURL: String = "") {
        self.provider = provider
        self.name = name
        self.baseURL = baseURL
    }

    public var isDefault: Bool {
        provider == .api && name.isEmpty && baseURL.isEmpty
    }

    /// Адрес, который ввёл пользователь. Значения по умолчанию не подставляются:
    /// у пользователей могут быть свои адреса и модели.
    public var resolvedBaseURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Имя модели, которое ввёл пользователь; без автозаполнения.
    public var resolvedModel: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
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

public struct AvedoSettings: Equatable, Sendable {
    public var showManage: Bool
    public var showProject: Bool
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
    /// Разделы, скрытые владельцем в настройках. «Сегодня» и «Настройки» не скрываются.
    public var hiddenSections: Set<Section>
    /// Пользовательские поля задач, общие для всех задач стола.
    public var taskFields: [TaskFieldDefinition]
    /// Старое `tree.json` уже перенесено в карточки задач. Повторный перенос не нужен.
    public var legacyTreeMigrated: Bool
    /// Avedo показывает задачи, заметки и письма в системном Spotlight.
    /// По умолчанию выключено; при выключении домен удаляется.
    public var spotlightEnabled: Bool
    /// Локальный MCP-сервер Avedo. По умолчанию выключен; сокет создаётся
    /// только при включённом тумблере.
    public var mcpEnabled: Bool
    /// Разрешение MCP-инструментам создавать и менять задачи. По умолчанию
    /// выключено; доступно только при включённом MCP-сервере.
    public var mcpAllowTaskWrites: Bool

    public init(
        showManage: Bool,
        showProject: Bool,
        showClosed: Bool,
        place: Place,
        expanded: Set<String>,
        commands: [AgentCommand] = [],
        embedding: EmbeddingChoice = EmbeddingChoice(),
        mailAccountOrder: [String] = [],
        mailMailboxOrder: [String] = [],
        mailCollapsedAccounts: [String] = [],
        mailFavoriteMailboxes: [String] = [],
        mailBlockedSenders: [String] = [],
        hiddenSections: Set<Section> = [],
        taskFields: [TaskFieldDefinition] = [],
        legacyTreeMigrated: Bool = false,
        spotlightEnabled: Bool = false,
        mcpEnabled: Bool = false,
        mcpAllowTaskWrites: Bool = false
    ) {
        self.showManage = showManage
        self.showProject = showProject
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
        self.hiddenSections = hiddenSections
        self.taskFields = taskFields
        self.legacyTreeMigrated = legacyTreeMigrated
        self.spotlightEnabled = spotlightEnabled
        self.mcpEnabled = mcpEnabled
        self.mcpAllowTaskWrites = mcpAllowTaskWrites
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
        case .employee: deskLocalized("Сотрудник")
        case .contractor: deskLocalized("Подрядчик")
        case .vendor: deskLocalized("Вендор")
        case .customer: deskLocalized("Заказчик")
        case .personal: deskLocalized("Личный")
        case .other: deskLocalized("Другое")
        }
    }

    public var pluralTitle: String {
        switch self {
        case .employee: deskLocalized("Сотрудники")
        case .contractor: deskLocalized("Подрядчики")
        case .vendor: deskLocalized("Вендоры")
        case .customer: deskLocalized("Заказчики")
        case .personal: deskLocalized("Личные")
        case .other: deskLocalized("Другие")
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
    /// Имя локального файла аватара в `Application Support/Avedo/avatars`.
    public var avatar: String?

    public init(
        id: String,
        name: String,
        kind: PersonKind,
        email: String? = nil,
        phone: String? = nil,
        note: String? = nil,
        companyID: String? = nil,
        avatar: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.email = email
        self.phone = phone
        self.note = note
        self.companyID = companyID
        self.avatar = avatar
    }
}

public enum CompanyKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case customer
    case contractor
    case vendor
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .customer: deskLocalized("Заказчик")
        case .contractor: deskLocalized("Подрядчик")
        case .vendor: deskLocalized("Вендор")
        case .other: deskLocalized("Другое")
        }
    }

    public var pluralTitle: String {
        switch self {
        case .customer: deskLocalized("Заказчики")
        case .contractor: deskLocalized("Подрядчики")
        case .vendor: deskLocalized("Вендоры")
        case .other: deskLocalized("Другие")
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
    /// Имя локального файла аватара или логотипа компании.
    public var avatar: String?

    public init(
        id: String,
        name: String,
        kind: CompanyKind,
        email: String? = nil,
        phone: String? = nil,
        note: String? = nil,
        avatar: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.email = email
        self.phone = phone
        self.note = note
        self.avatar = avatar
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
        case .contract: deskLocalized("Договор")
        case .amendment: deskLocalized("Доп. соглашение")
        case .appendix: deskLocalized("Приложение")
        case .epic: deskLocalized("Эпик")
        case .work: deskLocalized("Рабочее задание")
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

public enum ProjectRole: String, Codable, CaseIterable, Identifiable, Sendable {
    case customer
    case vendor
    case contractor
    case employee
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .customer: deskLocalized("Заказчик")
        case .vendor: deskLocalized("Вендор")
        case .contractor: deskLocalized("Подрядчик")
        case .employee: deskLocalized("Сотрудник")
        case .other: deskLocalized("Другое")
        }
    }

    public static func allowed(for kind: ProjectParticipant.EntityKind) -> [ProjectRole] {
        switch kind {
        case .company: [.customer, .vendor, .contractor, .other]
        case .person: [.employee, .vendor, .contractor, .customer, .other]
        }
    }

    public static func defaultRole(for kind: CompanyKind) -> ProjectRole {
        switch kind {
        case .customer: .customer
        case .contractor: .contractor
        case .vendor: .vendor
        case .other: .other
        }
    }

    public static func defaultRole(for kind: PersonKind) -> ProjectRole {
        switch kind {
        case .employee: .employee
        case .contractor: .contractor
        case .vendor: .vendor
        case .customer: .customer
        case .personal, .other: .other
        }
    }
}

public struct ProjectParticipant: Codable, Equatable, Identifiable, Hashable, Sendable {
    public enum EntityKind: String, Codable, Sendable {
        case company
        case person
    }

    public var kind: EntityKind
    public var entityID: String
    public var role: ProjectRole

    public var id: String { "\(kind.rawValue):\(entityID)" }

    public init(kind: EntityKind, entityID: String, role: ProjectRole) {
        self.kind = kind
        self.entityID = entityID
        self.role = role
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case entityID = "id"
        case role
    }
}

public enum AvedoPaging {
    public static let listPageSize = 50
    public static let pickerPageSize = 30
}

public struct DirectoryPage<Item> {
    public let items: [Item]
    public let total: Int
    public let hasMore: Bool

    public init(items: [Item], total: Int, hasMore: Bool) {
        self.items = items
        self.total = total
        self.hasMore = hasMore
    }
}

public struct ContractNode: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: ContractNodeKind
    public var title: String
    /// Участники проекта с ролью в этом проекте; у проекта может не быть участников.
    public var participants: [ProjectParticipant]
    public var artifacts: [ArtifactLink]
    public var children: [ContractNode]

    /// Старый одиночный заказчик: чтение — первый заказчик-компания,
    /// запись — замена заказчика-компании среди участников.
    public var companyID: String? {
        get {
            participants.first { $0.kind == .company && $0.role == .customer }?.entityID
                ?? participants.first { $0.kind == .company }?.entityID
        }
        set {
            let others = participants.filter { !($0.kind == .company && $0.role == .customer) }
            if let newValue {
                participants = others + [ProjectParticipant(kind: .company, entityID: newValue, role: .customer)]
            } else {
                participants = others
            }
        }
    }

    public init(
        id: String,
        kind: ContractNodeKind,
        title: String,
        companyID: String? = nil,
        artifacts: [ArtifactLink] = [],
        participants: [ProjectParticipant] = [],
        children: [ContractNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.artifacts = artifacts
        self.participants = ContractNode.cleanedParticipants(participants)
        if let companyID,
           !self.participants.contains(where: { $0.kind == .company && $0.entityID == companyID }) {
            self.participants.append(
                ProjectParticipant(kind: .company, entityID: companyID, role: .customer)
            )
        }
        self.children = children
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case title
        case companyID
        case participants
        case artifacts
        case children
    }

    /// Чтение устойчиво к старому формату: поля `artifacts` может не быть,
    /// `companyID` превращается в участника-заказчика; невалидные элементы и дубли
    /// пропускаются. Не-массив проверяется хранилищем до декодирования.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        kind = try container.decode(ContractNodeKind.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        children = try container.decodeIfPresent([ContractNode].self, forKey: .children) ?? []
        if container.contains(.participants) {
            let raw = try container.decodeIfPresent([ProjectParticipant].self, forKey: .participants) ?? []
            participants = ContractNode.cleanedParticipants(raw)
        } else if let legacy = try container.decodeIfPresent(String.self, forKey: .companyID),
                  !legacy.isEmpty {
            participants = [ProjectParticipant(kind: .company, entityID: legacy, role: .customer)]
        } else {
            participants = []
        }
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
        if !participants.isEmpty {
            try container.encode(participants, forKey: .participants)
        }
        if !artifacts.isEmpty {
            try container.encode(artifacts, forKey: .artifacts)
        }
        try container.encode(children, forKey: .children)
    }

    static func cleanedParticipants(_ raw: [ProjectParticipant]) -> [ProjectParticipant] {
        var seen = Set<String>()
        var result: [ProjectParticipant] = []
        for participant in raw {
            guard !participant.entityID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  ProjectRole.allowed(for: participant.kind).contains(participant.role),
                  seen.insert(participant.id).inserted else { continue }
            result.append(participant)
        }
        return result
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

public struct AvedoSnapshot: Equatable, Sendable {
    public var cards: [WorkCard]
    public var decisions: [Decision]
    public var answers: [String: String]
    public var tree: [TreeNode]
    public var settings: AvedoSettings
    public var people: [Person]
    public var companies: [Company]
    public var contracts: [ContractNode]

    public init(
        cards: [WorkCard],
        decisions: [Decision],
        answers: [String: String],
        tree: [TreeNode],
        settings: AvedoSettings,
        people: [Person] = [],
        companies: [Company] = [],
        contracts: [ContractNode] = []
    ) {
        self.cards = cards
        self.decisions = decisions
        self.answers = answers
        self.tree = tree
        self.settings = settings
        self.people = people
        self.companies = companies
        self.contracts = contracts
    }

    public static let empty = AvedoSnapshot(
        cards: [],
        decisions: [],
        answers: [:],
        tree: [],
        settings: AvedoSettings(
            showManage: true,
            showProject: true,
            showClosed: false,
            place: Place(section: .today, taskLayout: .matrix, cardID: nil),
            expanded: []
        ),
        people: []
    )
}

/// Хранилище, у которого есть каталог Store на диске. Нужно для резервной
/// копии и восстановления без раскрытия `AvedoStoring`.
public protocol StoreDirectoryProviding: AnyObject {
    var directory: URL { get }
}

public protocol AvedoStoring: AnyObject {
    func load() throws -> AvedoSnapshot
    func save(_ snapshot: AvedoSnapshot) throws
    /// Сохраняет только настройки (settings.json), не трогая карточки,
    /// решения и справочники. Нужна для навигации и переключателей вида.
    func saveSettings(_ settings: AvedoSettings) throws
    /// Читает конфигурацию отчётов (analytics.json). Нет файла или он битый —
    /// пустая конфигурация, а не ошибка.
    func loadAnalytics() -> AnalyticsFile
    /// Сохраняет только конфигурацию отчётов (analytics.json).
    func saveAnalytics(_ file: AnalyticsFile) throws
    var agentWorkingDirectory: String? { get }
}

public extension AvedoStoring {
    /// Заглушка для хранилищ, которым не нужна раздельная запись настроек.
    func saveSettings(_ settings: AvedoSettings) throws {}
    /// Заглушка для хранилищ без файла отчётов.
    func loadAnalytics() -> AnalyticsFile { .empty }
    func saveAnalytics(_ file: AnalyticsFile) throws {}
}
