import Foundation

public enum Section: String, CaseIterable, Identifiable, Sendable {
    case today
    case tasks
    /// Новые задачи, пришедшие из «Напоминаний» и ещё не разобранные.
    case triage
    case contracts
    case companies
    case people
    case analytics
    case setup
    case calendar
    case mail
    case notes
    case artifacts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: deskLocalized("Сегодня")
        case .tasks: deskLocalized("Задачи")
        case .triage: deskLocalized("Разобрать")
        case .contracts: deskLocalized("Проекты")
        case .companies: deskLocalized("Компании")
        case .analytics: deskLocalized("Статистика")
        case .setup: deskLocalized("Настройки")
        case .calendar: deskLocalized("Календарь")
        case .mail: deskLocalized("Почта")
        case .notes: deskLocalized("Заметки")
        case .artifacts: deskLocalized("Артефакты")
        case .people: deskLocalized("Контакты")
        }
    }

    /// «Сегодня» и «Настройки» — основа приложения, их нельзя скрыть.
    public var canHide: Bool {
        self != .today && self != .setup
    }

    public var mark: String {
        switch self {
        case .today: "Сг"
        case .tasks: "Зд"
        case .triage: "Рз"
        case .contracts: "Дг"
        case .companies: "Км"
        case .analytics: "Ан"
        case .setup: "Нс"
        case .calendar: "Кл"
        case .mail: "Пч"
        case .notes: "Зм"
        case .artifacts: "Аф"
        case .people: "Лд"
        }
    }
}

public enum TaskLayout: String, CaseIterable, Identifiable, Sendable {
    case matrix
    case tree
    case board

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tree: deskLocalized("Дерево")
        case .board: deskLocalized("Доска")
        case .matrix: deskLocalized("Матрица")
        }
    }
}

public struct Place: Equatable, Sendable {
    public var section: Section
    public var taskLayout: TaskLayout
    public var cardID: String?

    public init(section: Section, taskLayout: TaskLayout, cardID: String?) {
        self.section = section
        self.taskLayout = taskLayout
        self.cardID = cardID
    }
}

public enum WorkColumn: String, CaseIterable, Identifiable, Sendable {
    case new
    case back
    case work
    case wait
    case done

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .new: deskLocalized("Новые")
        case .back: deskLocalized("Вернулись")
        case .work: deskLocalized("В работе")
        case .wait: deskLocalized("Ожидание ответа")
        case .done: deskLocalized("Закрыты")
        }
    }

    public var emptyHint: String {
        switch self {
        case .new: deskLocalized("Свежее, ещё не взятое.")
        case .back: deskLocalized("Вернулись к вам. Перенесите, когда решите.")
        case .work: deskLocalized("Задачи, которые делаем мы. Перенесите сюда карточку.")
        case .wait: deskLocalized("Задачи, где ждём ответа.")
        case .done: deskLocalized("Бросьте сюда карточку — закроется.")
        }
    }
}

public enum TaskBranchKind: String, CaseIterable, Identifiable, Sendable {
    case customer
    case contract
    case project
    case custom

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .customer: deskLocalized("Заказчик")
        case .contract: deskLocalized("Договор")
        case .project: deskLocalized("Проект")
        case .custom: deskLocalized("Своя")
        }
    }
}

public struct TaskBranch: Equatable, Sendable {
    public var kind: TaskBranchKind
    public var name: String

    public init(kind: TaskBranchKind, name: String) {
        self.kind = kind
        self.name = name
    }

    public var line: String {
        switch kind {
        case .custom: name
        default: "\(kind.label): \(name)"
        }
    }
}

public struct TaskMail: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    public var line: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? id : name
    }
}

/// Ключ ссылки задачи на письмо.
///
/// Формат канонического ключа (`linkKey`):
/// - `rfc:<нормализованный Message-ID>` — угловые скобки и пробелы по краям убраны;
/// - `app:<account>|<mailbox>|<appID>` — части percent-encoded (всё, кроме
///   `A-Z a-z 0-9 - . _ ~`), поэтому `|` и `%` внутри частей не ломают разбор.
///
/// При записи в файл весь ключ целиком кодируется `encode(_:)` и идёт первым
/// токеном строки списка `letters:`; при чтении ключ декодируется обратно.
public enum MailLinkKey {
    public static let rfcPrefix = "rfc:"
    public static let appPrefix = "app:"

    public struct Parts: Equatable, Sendable {
        public var rfcID: String?
        public var account: String
        public var mailbox: String
        public var appID: String

        public init(rfcID: String? = nil, account: String = "", mailbox: String = "", appID: String = "") {
            self.rfcID = rfcID
            self.account = account
            self.mailbox = mailbox
            self.appID = appID
        }
    }

    /// Убирает `< >` и пробелы по краям; пустое значение → nil.
    public static func normalizedRFC(_ raw: String) -> String? {
        MailRFCID.normalized(raw)
    }

    public static func encode(_ value: String) -> String {
        var result = ""
        for byte in value.utf8 {
            if isUnreserved(byte) {
                result.unicodeScalars.append(UnicodeScalar(byte))
            } else {
                result += String(format: "%%%02X", byte)
            }
        }
        return result
    }

    public static func decode(_ value: String) -> String? {
        guard value.contains("%") else { return value }
        return value.removingPercentEncoding
    }

    public static func composite(account: String, mailbox: String, appID: String) -> String {
        "\(appPrefix)\(encode(account))|\(encode(mailbox))|\(encode(appID))"
    }

    /// Разбирает канонический ключ. Неизвестный или битый ключ → nil.
    public static func parse(_ key: String) -> Parts? {
        let text = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix(rfcPrefix) {
            guard let rfc = normalizedRFC(String(text.dropFirst(rfcPrefix.count))) else { return nil }
            return Parts(rfcID: rfc)
        }
        if text.hasPrefix(appPrefix) {
            let rest = String(text.dropFirst(appPrefix.count))
            let raw = rest.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard raw.count == 3 else { return nil }
            guard let account = decode(raw[0]), let mailbox = decode(raw[1]), let appID = decode(raw[2]),
                  !appID.isEmpty else { return nil }
            return Parts(account: account, mailbox: mailbox, appID: appID)
        }
        return nil
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a") ... UInt8(ascii: "z"),
             UInt8(ascii: "A") ... UInt8(ascii: "Z"),
             UInt8(ascii: "0") ... UInt8(ascii: "9"):
            return true
        case UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
            return true
        default:
            return false
        }
    }
}

/// Ссылка карточки задачи на письмо: только ключ и тема, без отправителя,
/// даты и тела.
public struct TaskLetterLink: Equatable, Sendable, Identifiable {
    public var rfcID: String?
    public var account: String
    public var mailbox: String
    public var appID: String
    public var subject: String

    public init(
        rfcID: String? = nil,
        account: String = "",
        mailbox: String = "",
        appID: String = "",
        subject: String = ""
    ) {
        self.rfcID = rfcID.flatMap { MailLinkKey.normalizedRFC($0) }
        self.account = account
        self.mailbox = mailbox
        self.appID = appID
        self.subject = subject
    }

    /// Восстанавливает ссылку из сохранённого канонического ключа.
    /// Неизвестный или битый ключ оставляет поля пустыми; такие ключи
    /// парсер файла пропускает.
    public init(key: String, subject: String) {
        if let parts = MailLinkKey.parse(key) {
            rfcID = parts.rfcID
            account = parts.account
            mailbox = parts.mailbox
            appID = parts.appID
        } else {
            rfcID = nil
            account = ""
            mailbox = ""
            appID = ""
        }
        self.subject = subject
    }

    public var linkKey: String {
        if let rfc = rfcID.flatMap({ MailLinkKey.normalizedRFC($0) }) {
            return MailLinkKey.rfcPrefix + rfc
        }
        return MailLinkKey.composite(account: account, mailbox: mailbox, appID: appID)
    }

    public var id: String { linkKey }

    public var line: String {
        let name = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? linkKey : name
    }
}

/// Ссылка карточки задачи на заметку: только ключ заметки и заголовок,
/// без текста, даты, отправителя и вложений.
public struct TaskNoteLink: Equatable, Sendable, Identifiable {
    public var noteID: String
    public var title: String

    public init(noteID: String, title: String = "") {
        self.noteID = noteID
        self.title = title
    }

    public var id: String { noteID }

    public var line: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? noteID : name
    }
}

public enum TaskCustomFieldKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case text
    case longText
    case number
    case date
    case choice
    case checkbox
    case link
    case email
    case phone

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .text: deskLocalized("Текст")
        case .longText: deskLocalized("Длинный текст")
        case .number: deskLocalized("Число")
        case .date: deskLocalized("Дата")
        case .choice: deskLocalized("Выбор")
        case .checkbox: deskLocalized("Флажок")
        case .link: deskLocalized("Ссылка")
        case .email: deskLocalized("Почта")
        case .phone: deskLocalized("Телефон")
        }
    }

    public var symbol: String {
        switch self {
        case .text: "textformat"
        case .longText: "text.alignleft"
        case .number: "number"
        case .date: "calendar"
        case .choice: "list.bullet"
        case .checkbox: "checkmark.square"
        case .link: "link"
        case .email: "envelope"
        case .phone: "phone"
        }
    }
}

public struct TaskFieldDefinition: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var kind: TaskCustomFieldKind
    public var options: [String]

    public init(id: String, title: String, kind: TaskCustomFieldKind, options: [String] = []) {
        self.id = id
        self.title = title
        self.kind = kind
        self.options = options
    }

    /// Проверка значения по типу поля. Пустое значение допустимо: поле можно очистить.
    public func validationError(for raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        switch kind {
        case .text, .longText:
            return nil
        case .number:
            let normalized = value.replacingOccurrences(of: ",", with: ".")
            guard normalized.range(of: #"^[+-]?([0-9]+([.][0-9]+)?|[.][0-9]+)$"#, options: .regularExpression) != nil else {
                return deskLocalized("Введите число, например 120000 или 12.5")
            }
            return nil
        case .date:
            guard Self.isValidDate(value) else {
                return deskLocalized("Дата должна быть в формате ГГГГ-ММ-ДД")
            }
            return nil
        case .choice:
            return options.contains(value) ? nil : deskLocalized("Выберите вариант из списка")
        case .checkbox:
            return ["0", "1", "true", "false"].contains(value.lowercased()) ? nil : deskLocalized("Флажок должен быть включён или выключен")
        case .link:
            guard let url = URL(string: value),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host, !host.isEmpty else {
                return deskLocalized("Ссылка должна начинаться с http:// или https://")
            }
            return nil
        case .email:
            return AvedoValidation.emailError(value)
        case .phone:
            return AvedoValidation.phoneError(value)
        }
    }

    private static func isValidDate(_ value: String) -> Bool {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1900 ... 2200).contains(year) else {
            return false
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.calendar = Calendar(identifier: .gregorian)
        guard let date = components.date else { return false }
        let back = components.calendar!.dateComponents([.year, .month, .day], from: date)
        return back.year == year && back.month == month && back.day == day
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case kind
        case options
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        kind = try container.decode(TaskCustomFieldKind.self, forKey: .kind)
        options = try container.decodeIfPresent([String].self, forKey: .options) ?? []
    }
}

/// Комментарий в ленте задачи. Хранится в файле задачи отдельным полем
/// `commentEntries`, чтобы старые файлы с одним счётчиком `comments` читались
/// без изменений.
public struct TaskComment: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var author: String
    public var text: String
    /// Момент создания, секунды Unix.
    public var createdAt: Double

    public init(id: String, author: String, text: String, createdAt: Double) {
        self.id = id
        self.author = author
        self.text = text
        self.createdAt = createdAt
    }

    public var date: Date {
        Date(timeIntervalSince1970: createdAt)
    }
}

public struct WorkCard: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var column: WorkColumn
    public var quadrant: Int
    /// Родительская задача в дереве задач. `nil` — задача в корне.
    public var parentID: String?
    /// Новая задача из «Напоминаний», которую владелец ещё не разобрал:
    /// подзадача или корень. `false` у старых карточек и задач, созданных в Avedo.
    public var needsTriage: Bool
    public var who: String?
    public var comments: Int
    public var description: String
    public var branches: [TaskBranch]
    public var mail: [TaskMail]
    public var letters: [TaskLetterLink]
    public var notes: [TaskNoteLink]
    public var artifacts: [ArtifactLink]
    public var closed: String?
    /// Значения пользовательских полей: id поля → значение. Определения полей общие и лежат в `AvedoSettings.taskFields`.
    public var customFields: [String: String]
    /// Лента комментариев задачи. `nil`-совместимое дополнение к счётчику `comments`.
    public var commentEntries: [TaskComment]

    public init(
        id: String,
        title: String,
        column: WorkColumn,
        quadrant: Int,
        parentID: String? = nil,
        needsTriage: Bool = false,
        who: String? = nil,
        comments: Int = 0,
        description: String = "",
        branches: [TaskBranch] = [],
        mail: [TaskMail] = [],
        letters: [TaskLetterLink] = [],
        notes: [TaskNoteLink] = [],
        artifacts: [ArtifactLink] = [],
        closed: String? = nil,
        customFields: [String: String] = [:],
        commentEntries: [TaskComment] = []
    ) {
        self.id = id
        self.title = title
        self.column = column
        self.quadrant = quadrant
        self.parentID = parentID
        self.needsTriage = needsTriage
        self.who = who
        self.comments = comments
        self.description = description
        self.branches = branches
        self.mail = mail
        self.letters = letters
        self.notes = notes
        self.artifacts = artifacts
        self.closed = closed
        self.customFields = customFields
        self.commentEntries = commentEntries
    }

    public mutating func place(in column: WorkColumn, closedOn day: String) {
        if column == .done {
            if self.column != .done {
                closed = day
            }
        } else {
            closed = nil
        }
        self.column = column
    }
}

public struct Decision: Equatable, Identifiable, Sendable {
    public var id: String
    public var group: DecisionGroup
    public var kind: String
    public var title: String
    public var options: [String]
    public var blocked: Bool

    public init(id: String, group: DecisionGroup, kind: String, title: String, options: [String], blocked: Bool = false) {
        self.id = id
        self.group = group
        self.kind = kind
        self.title = title
        self.options = options
        self.blocked = blocked
    }
}

public enum DecisionGroup: String, Sendable, Codable {
    case manage

    /// Legacy decision files stored the removed `money` group.
    /// Such decisions are read as `manage`; saving always writes `manage`.
    public init?(rawValue: String) {
        switch rawValue {
        case "manage", "money": self = .manage
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let group = DecisionGroup(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "неизвестная группа решения: \(raw)"
            )
        }
        self = group
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum NodeKind: String, Sendable {
    case project
    case epic
    case feature
    case task

    public var title: String {
        switch self {
        case .project: deskLocalized("проект")
        case .epic: deskLocalized("эпик")
        case .feature: deskLocalized("фича")
        case .task: deskLocalized("задача")
        }
    }
}

public enum NodeFlag: String, Sendable {
    case ask
    case block
}

public struct TreeNode: Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: NodeKind
    public var name: String
    public var done: Int
    public var total: Int
    public var flag: NodeFlag?
    public var wait: String?
    public var ago: String?
    public var parent: String?
    public var children: [TreeNode]

    public init(
        id: String,
        kind: NodeKind,
        name: String,
        done: Int = 0,
        total: Int = 0,
        flag: NodeFlag? = nil,
        wait: String? = nil,
        ago: String? = nil,
        parent: String? = nil,
        children: [TreeNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.done = done
        self.total = total
        self.flag = flag
        self.wait = wait
        self.ago = ago
        self.parent = parent
        self.children = children
    }

    public var composition: String {
        if let wait { return wait }
        if total > 0 { return String(format: deskLocalized("%d из %d"), done, total) }
        return deskLocalized("тихо")
    }
}

/// Строка дерева задач: настоящая карточка задачи, её глубина и состояние раскрытия.
public struct TreeRow: Equatable, Identifiable, Sendable {
    public var card: WorkCard
    public var depth: Int
    public var hasChildren: Bool
    public var isOpen: Bool

    public var id: String { card.id }
}

public struct TreeDestination: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
}

public struct WaitingItem: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
}

public enum Selection: Equatable, Sendable {
    case decision(String)
    case card(String)
    case node(String)
    case none
}

public enum ScreenKind: String, Equatable, Sendable {
    case card
    case node
}

public struct ScreenSelection: Equatable, Sendable {
    public var kind: ScreenKind?
    public private(set) var ids: [String]
    public var anchorID: String?
    private let idSet: Set<String>

    public init(kind: ScreenKind? = nil, ids: [String] = [], anchorID: String? = nil) {
        self.kind = kind
        self.ids = ids
        self.anchorID = anchorID
        self.idSet = Set(ids)
    }

    public var isEmpty: Bool { ids.isEmpty }

    public func contains(_ id: String) -> Bool {
        idSet.contains(id)
    }
}

public struct Quadrant: Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
}
