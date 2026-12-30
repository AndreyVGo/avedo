import Foundation

public struct AvedoMailbox: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var account: String
    public var name: String
    public var inbox: Bool
    public var unread: Int

    public init(id: String, account: String, name: String, inbox: Bool, unread: Int = 0) {
        self.id = id
        self.account = account
        self.name = name
        self.inbox = inbox
        self.unread = unread
    }
}

public struct AvedoLetter: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var mailboxID: String
    public var messageID: String
    public var subject: String
    public var sender: String
    public var received: Date
    public var read: Bool
    public var flagged: Bool
    public var flagIndex: Int
    /// Нормализованный RFC Message-ID письма (без угловых скобок), не путать с messageID (appID Mail.app).
    public var rfcID: String?

    public init(
        id: String,
        mailboxID: String,
        messageID: String,
        subject: String,
        sender: String,
        received: Date,
        read: Bool,
        flagged: Bool,
        flagIndex: Int = -1,
        rfcID: String? = nil
    ) {
        self.id = id
        self.mailboxID = mailboxID
        self.messageID = messageID
        self.subject = subject
        self.sender = sender
        self.received = received
        self.read = read
        self.flagged = flagged
        self.flagIndex = flagIndex
        self.rfcID = rfcID
    }
}

/// Единая нормализация RFC Message-ID.
/// Правила: обрезать пробелы и переводы строк по краям, снять охватывающие угловые скобки
/// `<...>` (повторно, если они вложены), пустую строку и `<>` считать отсутствием значения.
/// Регистр сохраняется: RFC 5322 считает Message-ID регистрозависимым, а связь между письмами
/// строится по точному значению после снятия обёртки.
public enum MailRFCID {
    public static func normalized(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        while text.hasPrefix("<"), text.hasSuffix(">"), text.count >= 2 {
            let start = text.index(after: text.startIndex)
            let end = text.index(before: text.endIndex)
            guard start < end else { return nil }
            text = String(text[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

public struct AvedoAttachment: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var mime: String
    public var size: Int
    public var downloaded: Bool
    public var index: Int

    public init(id: String, name: String, mime: String, size: Int, downloaded: Bool, index: Int = 0) {
        self.id = id
        self.name = name
        self.mime = mime
        self.size = size
        self.downloaded = downloaded
        self.index = index
    }
}

public struct AvedoLetterBody: Equatable, Sendable {
    public var letter: AvedoLetter
    public var body: String
    public var attachments: [AvedoAttachment]
    /// `true`, если хранилище вернуло список вложений — даже пустой.
    /// `false` — список не получен, и число вложений считается неизвестным, а не нулевым.
    public var attachmentsKnown: Bool

    public init(
        letter: AvedoLetter,
        body: String,
        attachments: [AvedoAttachment] = [],
        attachmentsKnown: Bool? = nil
    ) {
        self.letter = letter
        self.body = body
        self.attachments = attachments
        self.attachmentsKnown = attachmentsKnown ?? !attachments.isEmpty
    }
}

public struct AvedoOutgoing: Equatable, Identifiable, Sendable {
    public var id: String
    public var subject: String
    public var body: String
    public var to: String
    public var cc: String
    public var bcc: String
    public var kind: String
    public var sender: String

    public init(
        id: String,
        subject: String,
        body: String,
        to: String = "",
        cc: String = "",
        bcc: String = "",
        kind: String = "compose",
        sender: String = ""
    ) {
        self.id = id
        self.subject = subject
        self.body = body
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.kind = kind
        self.sender = sender
    }

    public var isForward: Bool { kind == "forward" }
}

public enum MailAddress {
    public static func address(from sender: String) -> String {
        let trimmed = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = trimmed.firstIndex(of: "<"), let end = trimmed.firstIndex(of: ">"), start < end {
            let inner = trimmed[trimmed.index(after: start) ..< end]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty { return inner.lowercased() }
        }
        return trimmed.lowercased()
    }
}

public enum MailSnippet {
    public static func make(from body: String, limit: Int = 120) -> String {
        let collapsed = body
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        if collapsed.count <= limit { return collapsed }
        return String(collapsed.prefix(limit)) + "…"
    }
}

public struct AvedoSignature: Equatable, Identifiable, Sendable {
    public var name: String
    public var content: String

    public var id: String { name }

    public init(name: String, content: String) {
        self.name = name
        self.content = content
    }
}

public struct AvedoSender: Codable, Equatable, Hashable, Sendable {
    public var account: String
    public var address: String

    public init(account: String, address: String) {
        self.account = account
        self.address = address
    }

    public var title: String {
        account.isEmpty ? address : "\(address) · \(account)"
    }
}

public struct MailPicture: Codable, Equatable, Sendable {
    public var mailboxes: [AvedoMailbox]
    public var letters: [AvedoLetter]
    public var mailboxID: String?
    public var senders: [AvedoSender]

    public init(
        mailboxes: [AvedoMailbox],
        letters: [AvedoLetter],
        mailboxID: String?,
        senders: [AvedoSender] = []
    ) {
        self.mailboxes = mailboxes
        self.letters = letters
        self.mailboxID = mailboxID
        self.senders = senders
    }
}

public struct MailFilter: Equatable, Sendable {
    public enum Period: String, CaseIterable, Equatable, Sendable {
        case today
        case week

        public var title: String {
            switch self {
            case .today: deskLocalized("Сегодня")
            case .week: deskLocalized("Последние 7 дней")
            }
        }
    }

    public enum SortOrder: String, CaseIterable, Equatable, Sendable {
        case newest
        case oldest
        case sender
        case subject

        public var title: String {
            switch self {
            case .newest: deskLocalized("Сначала новые")
            case .oldest: deskLocalized("Сначала старые")
            case .sender: deskLocalized("По отправителю")
            case .subject: deskLocalized("По теме")
            }
        }
    }

    public enum Scope: String, CaseIterable, Equatable, Sendable {
        case all
        case sender
        case subject
        case body

        public var title: String {
            switch self {
            case .all: deskLocalized("Везде")
            case .sender: deskLocalized("Отправитель")
            case .subject: deskLocalized("Тема")
            case .body: deskLocalized("Текст письма")
            }
        }

        public var shortTitle: String {
            switch self {
            case .all: deskLocalized("Везде")
            case .sender: deskLocalized("От")
            case .subject: deskLocalized("Тема")
            case .body: deskLocalized("Текст")
            }
        }
    }

    public var query: String
    public var scope: Scope
    public var unreadOnly: Bool
    public var flaggedOnly: Bool
    public var linkedOnly: Bool
    public var period: Period?
    public var sort: SortOrder

    public init(
        query: String = "",
        scope: Scope = .all,
        unreadOnly: Bool = false,
        flaggedOnly: Bool = false,
        linkedOnly: Bool = false,
        period: Period? = nil,
        sort: SortOrder = .newest
    ) {
        self.query = query
        self.scope = scope
        self.unreadOnly = unreadOnly
        self.flaggedOnly = flaggedOnly
        self.linkedOnly = linkedOnly
        self.period = period
        self.sort = sort
    }

    public var hasQuickFilter: Bool {
        unreadOnly || flaggedOnly || linkedOnly || period != nil
    }

    public var isActive: Bool {
        hasQuickFilter || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public mutating func reset() {
        query = ""
        scope = .all
        unreadOnly = false
        flaggedOnly = false
        linkedOnly = false
        period = nil
        sort = .newest
    }

    public static func matches(
        query: String,
        scope: Scope,
        subject: String,
        sender: String,
        body: String = ""
    ) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if needle.isEmpty { return true }
        return matchesNormalized(
            needle: needle,
            scope: scope,
            subject: subject,
            sender: sender,
            body: body
        )
    }

    static func matchesNormalized(
        needle: String,
        scope: Scope,
        subject: String,
        sender: String,
        body: @autoclosure () -> String = ""
    ) -> Bool {
        switch scope {
        case .subject:
            return subject.lowercased().contains(needle)
        case .sender:
            return sender.lowercased().contains(needle)
        case .body:
            return body().lowercased().contains(needle)
        case .all:
            return subject.lowercased().contains(needle)
                || sender.lowercased().contains(needle)
                || body().lowercased().contains(needle)
        }
    }

    public func apply(
        to letters: [AvedoLetter],
        now: Date = Date(),
        calendar: Calendar = .current,
        bodies: [String: String] = [:],
        linkedKeys: Set<String> = []
    ) -> [AvedoLetter] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let startOfToday = calendar.startOfDay(for: now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: startOfToday) ?? startOfToday
        let filtered = letters.filter { letter in
            if unreadOnly && letter.read { return false }
            if flaggedOnly && !letter.flagged { return false }
            if linkedOnly && !MailLetterLinks.isLinked(letter, keys: linkedKeys) { return false }
            switch period {
            case .today:
                if letter.received < startOfToday { return false }
            case .week:
                if letter.received < weekStart { return false }
            case .none:
                break
            }
            if needle.isEmpty { return true }
            return Self.matchesNormalized(
                needle: needle,
                scope: scope,
                subject: letter.subject,
                sender: letter.sender,
                body: bodies[letter.id] ?? ""
            )
        }
        switch sort {
        case .newest:
            return filtered
        case .oldest:
            return filtered.reversed()
        case .sender:
            return filtered.sorted {
                let left = $0.sender.lowercased()
                let right = $1.sender.lowercased()
                if left != right { return left < right }
                return $0.received > $1.received
            }
        case .subject:
            return filtered.sorted {
                let left = $0.subject.lowercased()
                let right = $1.subject.lowercased()
                if left != right { return left < right }
                return $0.received > $1.received
            }
        }
    }
}

public struct MailThread: Identifiable, Equatable, Sendable {
    public var id: String
    public var subject: String
    public var letters: [AvedoLetter]
    public var unread: Int
    public var flagged: Bool

    public init(id: String, subject: String, letters: [AvedoLetter]) {
        self.id = id
        self.subject = subject
        self.letters = letters
        self.unread = letters.filter { !$0.read }.count
        self.flagged = letters.contains { $0.flagged }
    }

    public var latest: AvedoLetter {
        letters.max { $0.received < $1.received } ?? letters[0]
    }
}

public enum MailThreads {
    private static let prefixes = ["re:", "fwd:", "fw:", "ответ:", "пересл:", "перес:", "aw:", "wg:"]

    public static func normalize(_ subject: String) -> String {
        var text = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = true
        while changed {
            changed = false
            let lower = text.lowercased()
            for prefix in prefixes where lower.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
                break
            }
        }
        return text.isEmpty ? "(без темы)" : text.lowercased()
    }

    public static func group(_ letters: [AvedoLetter]) -> [MailThread] {
        var order: [String] = []
        var buckets: [String: [AvedoLetter]] = [:]
        for letter in letters {
            let key = normalize(letter.subject)
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = []
            }
            buckets[key, default: []].append(letter)
        }
        return order.map { key in
            let items = buckets[key] ?? []
            let latest = items.max { $0.received < $1.received } ?? items.first
            let title = latest?.subject ?? ""
            return MailThread(id: key, subject: title.isEmpty ? "Без темы" : title, letters: items)
        }
    }
}

public struct MailIndexEntry: Codable, Equatable, Sendable {
    public var subject: String
    public var sender: String
    public var received: Double
    public var mailboxID: String
    public var messageID: String
    public var body: String
    /// RFC Message-ID письма. Необязательное поле: старый mail-index.json без ключа читается как nil.
    public var rfcID: String?
    /// Признак «прочитано» на момент индексации или открытия письма.
    /// `nil` — неизвестно (старая запись без ключа), а не «не прочитано».
    public var read: Bool?
    /// Признак «помечено» на момент индексации или открытия письма; `nil` — неизвестно.
    public var flagged: Bool?
    /// Число вложений из уже прочитанного письма; `nil` — список вложений не получен.
    public var attachmentCount: Int?

    public init(
        subject: String,
        sender: String,
        received: Double,
        mailboxID: String,
        messageID: String,
        body: String,
        rfcID: String? = nil,
        read: Bool? = nil,
        flagged: Bool? = nil,
        attachmentCount: Int? = nil
    ) {
        self.subject = subject
        self.sender = sender
        self.received = received
        self.mailboxID = mailboxID
        self.messageID = messageID
        self.body = body
        self.rfcID = rfcID
        self.read = read
        self.flagged = flagged
        self.attachmentCount = attachmentCount
    }
}

enum MailIndex {
    static let limit = 2000
    static let keep = 1500
    /// Писем в одной пачке при индексации: публикации модели не чаще раза на пачку.
    static let batchSize = 25

    static func trimmed(_ entries: [String: MailIndexEntry]) -> [String: MailIndexEntry] {
        guard entries.count > limit else { return entries }
        let newest = entries.sorted { lhs, rhs in
            if lhs.value.received != rhs.value.received {
                return lhs.value.received > rhs.value.received
            }
            return lhs.key < rhs.key
        }
        var kept: [String: MailIndexEntry] = [:]
        kept.reserveCapacity(keep)
        for item in newest.prefix(keep) {
            kept[item.key] = item.value
        }
        return kept
    }
}

public enum MailLink: Equatable, Sendable {
    case notConnected
    case connected(MailPicture)
}

/// Причина, по которой раздел «Почта» не показывает письма.
/// В отличие от `MailLink.notConnected` причина показывается владельцу дословно.
public enum MailIssue: Equatable, Sendable {
    /// Mail.app не запущен, Avedo не смог поднять его в фоне.
    case notRunning
    /// Пользователь или система запретили Avedo управлять «Почтой» (TCC, -1743).
    case automationDenied
    /// Разрешение ещё не выдано и требует подтверждения (TCC, -1744).
    case consentRequired
    /// osascript не ответил за отведённое время.
    case timedOut
    /// «Почта» ответила, но аккаунтов в ней нет.
    case noAccounts
    /// Прочий сбой: текст для владельца.
    case failed(String)

    public var title: String {
        switch self {
        case .notRunning: deskLocalized("Почта не запущена")
        case .automationDenied: deskLocalized("Нет доступа к «Почте»")
        case .consentRequired: deskLocalized("Нужно подтвердить доступ к «Почте»")
        case .timedOut: deskLocalized("«Почта» не ответила вовремя")
        case .noAccounts: deskLocalized("В «Почте» нет аккаунтов")
        case .failed: deskLocalized("Не удалось прочитать почту")
        }
    }

    public var message: String {
        switch self {
        case .notRunning:
            return deskLocalized("Avedo откроет «Почту» в фоне и повторит чтение. Если не помогло — откройте «Почту» вручную и нажмите «Проверить снова».")
        case .automationDenied:
            return deskLocalized("Разрешите Avedo управлять «Почтой»: Системные настройки → Конфиденциальность и безопасность → Автоматизация → Avedo → Почта.")
        case .consentRequired:
            return deskLocalized("Нажмите «Проверить снова» и подтвердите запрос macOS на доступ к «Почте».")
        case .timedOut:
            return deskLocalized("Ящик большой или «Почта» ещё синхронизируется. Повторите проверку позже.")
        case .noAccounts:
            return deskLocalized("Добавьте почтовый аккаунт в macOS — после этого ящики появятся в разделе «Почта».")
        case .failed(let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty
                ? deskLocalized("Повторите проверку. Если ошибка повторяется, откройте «Почту» вручную.")
                : trimmed
        }
    }

    /// Нужно ли предлагать кнопку «Настройки автоматизации».
    public var needsAutomationSettings: Bool {
        switch self {
        case .automationDenied, .consentRequired: true
        case .notRunning, .timedOut, .noAccounts, .failed: false
        }
    }

    /// Относится ли причина к подключению (а не к пустой «Почте»).
    public var isConnectionFailure: Bool {
        switch self {
        case .noAccounts: false
        case .notRunning, .automationDenied, .consentRequired, .timedOut, .failed: true
        }
    }
}

/// Результат чтения почты: либо снимок, либо причина, почему его нет.
public enum MailLoadResult: Equatable, Sendable {
    case picture(MailPicture)
    case failure(MailIssue)

    public var picture: MailPicture? {
        if case .picture(let picture) = self { return picture }
        return nil
    }

    public var failure: MailIssue? {
        if case .failure(let issue) = self { return issue }
        return nil
    }
}

/// Состояние подключения почты для раздела «Настройки» → «Интеграции».
public struct MailStatus: Equatable, Sendable {
    public var connected: Bool
    public var issue: MailIssue?
    public var accounts: Int
    public var mailboxes: Int
    public var unread: Int
    public var lastLoaded: Date?
    public var checking: Bool

    public init(
        connected: Bool = false,
        issue: MailIssue? = nil,
        accounts: Int = 0,
        mailboxes: Int = 0,
        unread: Int = 0,
        lastLoaded: Date? = nil,
        checking: Bool = false
    ) {
        self.connected = connected
        self.issue = issue
        self.accounts = accounts
        self.mailboxes = mailboxes
        self.unread = unread
        self.lastLoaded = lastLoaded
        self.checking = checking
    }
}

/// Единый расчёт ключей новой связи письма с задачей и предикат связанности.
/// Legacy-переписка `mail:` сюда не относится: её id — документ поиска, а не письмо Mail.app.
public enum MailLetterLinks {
    /// Реальный ящик из идентификатора; синтетическая сводная папка «Непрочитанные» отклоняется.
    public static func realMailbox(_ mailboxID: String?) -> (account: String, name: String)? {
        guard let raw = mailboxID, !raw.isEmpty,
              let parts = MailIdentity.splitMailbox(raw),
              !parts.account.isEmpty,
              parts.account != MailIdentity.smartUnreadAccount else { return nil }
        return (parts.account, parts.name)
    }

    public static func realMailboxID(_ mailboxID: String?) -> String? {
        guard let box = realMailbox(mailboxID) else { return nil }
        return MailIdentity.mailbox(account: box.account, name: box.name)
    }

    /// Реальный аккаунт и ящик письма. Для письма из «Непрочитанных» берётся
    /// реальный ящик из `mailboxID`; синтетический аккаунт не возвращается.
    public static func realMailbox(of letter: AvedoLetter) -> (account: String, mailbox: String)? {
        if let parts = MailIdentity.splitLetter(letter.id),
           !parts.account.isEmpty,
           parts.account != MailIdentity.smartUnreadAccount {
            return (parts.account, parts.name)
        }
        if let box = realMailbox(letter.mailboxID) {
            return (box.account, box.name)
        }
        return nil
    }

    public static func appID(of letter: AvedoLetter) -> String {
        if let parts = MailIdentity.splitLetter(letter.id), !parts.messageID.isEmpty {
            return parts.messageID
        }
        return letter.messageID
    }

    /// Тема для файла задачи: пробелы и переводы строк схлопнуты, края обрезаны.
    public static func normalizedSubject(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Основной ключ письма: `rfc:` при наличии RFC-номера, иначе `app:account|mailbox|appID`.
    public static func key(for letter: AvedoLetter) -> String? {
        if let rfc = MailRFCID.normalized(letter.rfcID) {
            return MailLinkKey.rfcPrefix + rfc
        }
        guard let box = realMailbox(of: letter) else { return nil }
        let appID = appID(of: letter)
        guard !appID.isEmpty else { return nil }
        return MailLinkKey.composite(account: box.account, mailbox: box.mailbox, appID: appID)
    }

    /// Все возможные ключи письма: RFC-ключ и составной ключ по реальному ящику.
    public static func keys(for letter: AvedoLetter) -> Set<String> {
        var keys = Set<String>()
        if let rfc = MailRFCID.normalized(letter.rfcID) {
            keys.insert(MailLinkKey.rfcPrefix + rfc)
        }
        if let box = realMailbox(of: letter) {
            let appID = appID(of: letter)
            if !appID.isEmpty {
                keys.insert(MailLinkKey.composite(account: box.account, mailbox: box.mailbox, appID: appID))
            }
        }
        return keys
    }

    public static func isLinked(_ letter: AvedoLetter, keys: Set<String>) -> Bool {
        guard !keys.isEmpty else { return false }
        return !self.keys(for: letter).isDisjoint(with: keys)
    }
}

public enum MailIdentity {
    public static let separator = "\u{1}"
    public static let smartUnreadAccount = "__smart_unread__"
    public static let smartUnreadName = "Непрочитанные"
    public static var smartUnreadID: String {
        mailbox(account: smartUnreadAccount, name: smartUnreadName)
    }

    public static func mailbox(account: String, name: String) -> String {
        clean(account) + separator + clean(name)
    }

    public static func letter(mailboxID: String, messageID: String) -> String {
        mailboxID + separator + clean(messageID)
    }

    public static func splitMailbox(_ id: String) -> (account: String, name: String)? {
        let parts = id.split(separator: Character(separator), maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return (String(parts[0]), String(parts[1]))
    }

    public static func splitLetter(_ id: String) -> (account: String, name: String, messageID: String)? {
        let parts = id.split(separator: Character(separator), omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        return (String(parts[0]), String(parts[1]), String(parts[2]))
    }

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: separator, with: " ")
    }
}

@MainActor
public protocol MailStoring: AnyObject {
    func load(mailboxID: String?, update: @escaping @MainActor (MailLoadResult) -> Void)
    func letter(_ id: String, update: @escaping @MainActor (AvedoLetterBody?) -> Void)
    func indexLetter(_ id: String, update: @escaping @MainActor (AvedoLetterBody?) -> Void)
    func reply(to id: String, update: @escaping @MainActor (AvedoOutgoing?) -> Void)
    func replyAll(to id: String, update: @escaping @MainActor (AvedoOutgoing?) -> Void)
    func forward(_ id: String, update: @escaping @MainActor (AvedoOutgoing?) -> Void)
    func compose(update: @escaping @MainActor (AvedoOutgoing?) -> Void)
    func write(_ outgoing: AvedoOutgoing, update: @escaping @MainActor (AvedoOutgoing?) -> Void)
    func send(id: String, update: @escaping @MainActor (Bool) -> Void)
    func setRead(_ id: String, read: Bool, update: @escaping @MainActor (Bool) -> Void)
    func setFlagged(_ id: String, flagged: Bool, update: @escaping @MainActor (Bool) -> Void)
    func setFlagIndex(_ id: String, index: Int, update: @escaping @MainActor (Bool) -> Void)
    func remove(_ id: String, update: @escaping @MainActor (Bool) -> Void)
    func move(_ id: String, to mailboxID: String, update: @escaping @MainActor (Bool) -> Void)
    func markAllRead(mailboxID: String, update: @escaping @MainActor (Bool) -> Void)
    func saveAttachment(letterID: String, index: Int, to path: String, update: @escaping @MainActor (Bool) -> Void)
    func attachFile(outgoingID: String, path: String, update: @escaping @MainActor (Bool) -> Void)
    func signatures(update: @escaping @MainActor ([AvedoSignature]) -> Void)
}

public extension MailStoring {
    /// Индексация одного письма: тело и метаданные вложений из того же чтения.
    /// По умолчанию берётся из `letter`; хранилище может переопределить таймаут.
    func indexLetter(_ id: String, update: @escaping @MainActor (AvedoLetterBody?) -> Void) {
        letter(id, update: update)
    }

    /// Проверка подключения без чтения писем. `nil` — доступ есть.
    func probe(update: @escaping @MainActor (MailIssue?) -> Void) {
        update(nil)
    }
}

public enum MailExchange {
    public static func picture(from text: String) -> MailPicture? {
        guard let file = decode(PictureFile.self, from: text) else { return nil }
        let mailboxes = file.mailboxes.map(mailbox).sorted(by: mailboxOrder)
        let chosenFile = file.mailbox ?? file.mailboxes.first { $0.inbox } ?? file.mailboxes.first
        let chosenID: String?
        if let chosenFile, chosenFile.account == MailIdentity.smartUnreadAccount {
            chosenID = MailIdentity.smartUnreadID
        } else if let chosenFile {
            chosenID = mailboxes.first { $0.account == chosenFile.account && $0.name == chosenFile.name }?.id
        } else {
            chosenID = nil
        }
        let letters = file.letters.compactMap { letter($0, mailboxID: chosenID) }.sorted(by: letterOrder)
        let senders = (file.senders ?? []).map { AvedoSender(account: $0.account, address: $0.address) }
        return MailPicture(mailboxes: mailboxes, letters: letters, mailboxID: chosenID, senders: senders)
    }

    public static func letter(from text: String, mailboxID: String) -> AvedoLetterBody? {
        guard let file = decode(LetterFile.self, from: text), file.deleted != true else { return nil }
        guard let letter = letter(file, mailboxID: mailboxID), let body = file.body else { return nil }
        let attachmentFiles = file.attachments
        let attachments = (attachmentFiles ?? []).enumerated().map { index, item in
            AvedoAttachment(
                id: "\(letter.messageID)-\(index)",
                name: item.name.isEmpty ? "Вложение \(index + 1)" : item.name,
                mime: item.mime,
                size: item.size,
                downloaded: item.downloaded,
                index: index
            )
        }
        return AvedoLetterBody(
            letter: letter,
            body: body,
            attachments: attachments,
            attachmentsKnown: attachmentFiles != nil
        )
    }

    private struct SignatureFile: Decodable {
        var name: String
        var content: String
    }

    public static func signatures(from text: String) -> [AvedoSignature]? {
        guard let files = decode([SignatureFile].self, from: text) else { return nil }
        return files
            .map { AvedoSignature(name: $0.name, content: $0.content) }
            .filter { !$0.name.isEmpty || !$0.content.isEmpty }
    }

    public static func outgoing(from text: String) -> AvedoOutgoing? {
        guard let file = decode(OutgoingFile.self, from: text) else { return nil }
        let id = file.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return nil }
        return AvedoOutgoing(
            id: id,
            subject: file.subject,
            body: file.body,
            to: file.to ?? "",
            cc: file.cc ?? "",
            bcc: file.bcc ?? "",
            kind: file.kind ?? "compose",
            sender: file.sender ?? ""
        )
    }

    private static func mailbox(_ file: BoxFile) -> AvedoMailbox {
        AvedoMailbox(
            id: MailIdentity.mailbox(account: file.account, name: file.name),
            account: file.account,
            name: file.name,
            inbox: file.inbox,
            unread: file.unread ?? 0
        )
    }

    private static func letter(_ file: LetterFile, mailboxID: String?) -> AvedoLetter? {
        guard file.deleted != true else { return nil }
        let resolvedID: String?
        if let account = file.account, let mailbox = file.mailbox {
            resolvedID = MailIdentity.mailbox(account: account, name: mailbox)
        } else {
            resolvedID = mailboxID
        }
        guard let resolvedID else { return nil }
        let mailboxID = resolvedID
        let messageID = String(file.id)
        return AvedoLetter(
            id: MailIdentity.letter(mailboxID: mailboxID, messageID: messageID),
            mailboxID: mailboxID,
            messageID: messageID,
            subject: file.subject,
            sender: file.sender,
            received: Date(timeIntervalSince1970: TimeInterval(file.received)),
            read: file.read,
            flagged: file.flagged,
            flagIndex: file.flagIndex ?? (file.flagged ? 1 : -1),
            rfcID: MailRFCID.normalized(file.rfcID)
        )
    }

    private static func mailboxOrder(_ lhs: AvedoMailbox, _ rhs: AvedoMailbox) -> Bool {
        if lhs.account != rhs.account { return lhs.account < rhs.account }
        if lhs.inbox != rhs.inbox { return lhs.inbox }
        return lhs.name < rhs.name
    }

    private static func letterOrder(_ lhs: AvedoLetter, _ rhs: AvedoLetter) -> Bool {
        if lhs.received != rhs.received { return lhs.received > rhs.received }
        return lhs.messageID < rhs.messageID
    }

    private static func decode<T: Decodable>(_ type: T.Type, from text: String) -> T? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private struct PictureFile: Decodable {
        var mailboxes: [BoxFile]
        var mailbox: BoxFile?
        var letters: [LetterFile]
        var senders: [SenderFile]?
    }

    private struct SenderFile: Decodable {
        var account: String
        var address: String
    }

    private struct BoxFile: Decodable {
        var account: String
        var name: String
        var inbox: Bool
        var unread: Int?
    }

    private struct LetterFile: Decodable {
        var id: Int
        var subject: String
        var sender: String
        var received: Int
        var read: Bool
        var flagged: Bool
        var flagIndex: Int?
        var account: String?
        var mailbox: String?
        var deleted: Bool?
        var body: String?
        var attachments: [AttachmentFile]?
        var rfcID: String?

        enum CodingKeys: String, CodingKey {
            case id, subject, sender, received, read, flagged, flagIndex
            case account, mailbox, deleted, body, attachments, rfcID
        }
    }

    private struct AttachmentFile: Decodable {
        var name: String
        var mime: String
        var size: Int
        var downloaded: Bool
    }

    private struct OutgoingFile: Decodable {
        var id: String
        var subject: String
        var body: String
        var to: String?
        var cc: String?
        var bcc: String?
        var kind: String?
        var sender: String?
    }
}
