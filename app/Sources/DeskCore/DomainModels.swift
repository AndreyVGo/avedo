import Foundation

public enum Section: String, CaseIterable, Identifiable, Sendable {
    case today
    case tasks
    case contracts
    case companies
    case people
    case analytics
    case setup
    case calendar
    case mail
    case notes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: "Сегодня"
        case .tasks: "Задачи"
        case .contracts: "Проекты"
        case .companies: "Компании"
        case .analytics: "Аналитика"
        case .setup: "Настройка"
        case .calendar: "Календарь"
        case .mail: "Почта"
        case .notes: "Заметки"
        case .people: "Контакты"
        }
    }

    public var mark: String {
        switch self {
        case .today: "Сг"
        case .tasks: "Зд"
        case .contracts: "Дг"
        case .companies: "Км"
        case .analytics: "Ан"
        case .setup: "Нс"
        case .calendar: "Кл"
        case .mail: "Пч"
        case .notes: "Зм"
        case .people: "Лд"
        }
    }
}

public enum TaskLayout: String, CaseIterable, Identifiable, Sendable {
    case tree
    case board
    case matrix

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tree: "Депо"
        case .board: "Доска"
        case .matrix: "Матрица"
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
        case .new: "Новые"
        case .back: "Вернулись"
        case .work: "В работе"
        case .wait: "Ожидание ответа"
        case .done: "Закрыты"
        }
    }

    public var emptyHint: String {
        switch self {
        case .new: "Свежее, ещё не взятое."
        case .back: "Вернулись к вам. Перенесите, когда решите."
        case .work: "Задачи, которые делаем мы. Перенесите сюда карточку."
        case .wait: "Задачи, где ждём ответа."
        case .done: "Бросьте сюда карточку — закроется."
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
        case .customer: "Заказчик"
        case .contract: "Договор"
        case .project: "Проект"
        case .custom: "Своя"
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

public struct WorkCard: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var column: WorkColumn
    public var quadrant: Int
    public var who: String?
    public var comments: Int
    public var description: String
    public var branches: [TaskBranch]
    public var mail: [TaskMail]
    public var letters: [TaskLetterLink]
    public var notes: [TaskNoteLink]
    public var artifacts: [ArtifactLink]
    public var closed: String?

    public init(
        id: String,
        title: String,
        column: WorkColumn,
        quadrant: Int,
        who: String? = nil,
        comments: Int = 0,
        description: String = "",
        branches: [TaskBranch] = [],
        mail: [TaskMail] = [],
        letters: [TaskLetterLink] = [],
        notes: [TaskNoteLink] = [],
        artifacts: [ArtifactLink] = [],
        closed: String? = nil
    ) {
        self.id = id
        self.title = title
        self.column = column
        self.quadrant = quadrant
        self.who = who
        self.comments = comments
        self.description = description
        self.branches = branches
        self.mail = mail
        self.letters = letters
        self.notes = notes
        self.artifacts = artifacts
        self.closed = closed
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

public enum DecisionGroup: String, Sendable {
    case manage
    case money
}

public enum NodeKind: String, Sendable {
    case project
    case epic
    case feature
    case task

    public var title: String {
        switch self {
        case .project: "проект"
        case .epic: "эпик"
        case .feature: "фича"
        case .task: "задача"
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
        if total > 0 { return "\(done) из \(total)" }
        return "тихо"
    }
}

public struct TreeRow: Equatable, Identifiable, Sendable {
    public var node: TreeNode
    public var depth: Int
    public var hasChildren: Bool
    public var isOpen: Bool

    public var id: String { node.id }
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
    public var ids: [String]
    public var anchorID: String?

    public init(kind: ScreenKind? = nil, ids: [String] = [], anchorID: String? = nil) {
        self.kind = kind
        self.ids = ids
        self.anchorID = anchorID
    }

    public var isEmpty: Bool { ids.isEmpty }

    public func contains(_ id: String) -> Bool {
        ids.contains(id)
    }
}

public struct Quadrant: Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
}
