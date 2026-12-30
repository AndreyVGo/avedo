import Foundation

/// Напоминание Apple Reminders в объёме, который переносится в задачу Avedo.
/// `identifier` — `EKReminder.calendarItemIdentifier`; для нового напоминания пустой.
public struct AvedoReminder: Equatable, Identifiable, Sendable {
    public var identifier: String
    public var title: String
    public var notes: String
    public var completed: Bool
    /// Приоритет Apple Reminders: 0 — нет, 1 — высокий, 5 — средний, 9 — низкий.
    public var priority: Int
    /// Срок напоминания без времени (начало дня) из `EKReminder.dueDateComponents`.
    /// Только для чтения и статистики: синхронизация не записывает срок обратно в EventKit,
    /// поэтому изменение одного `due` не переносится в «Напоминания» и не затирает его.
    public var due: Date?

    public init(
        identifier: String = "",
        title: String,
        notes: String = "",
        completed: Bool = false,
        priority: Int = 0,
        due: Date? = nil
    ) {
        self.identifier = identifier
        self.title = title
        self.notes = notes
        self.completed = completed
        self.priority = priority
        self.due = due
    }

    public var id: String { identifier }
}

/// Соответствие приоритета напоминания и квадранта задачи.
/// Квадрант 1 → 1 (высокий), 2 → 5 (средний), 3 → 9 (низкий), 4 → 0 (нет).
/// Обратно: 1...4 → 1, 5 → 2, 6...9 → 3, 0 → 4.
public enum RemindersPriority {
    public static let none = 0
    public static let high = 1
    public static let medium = 5
    public static let low = 9

    public static func priority(forQuadrant quadrant: Int) -> Int {
        switch quadrant {
        case 1: high
        case 2: medium
        case 3: low
        default: none
        }
    }

    public static func quadrant(forPriority priority: Int) -> Int {
        switch normalized(priority) {
        case high: 1
        case medium: 2
        case low: 3
        default: 4
        }
    }

    /// Приводит произвольный приоритет 0...9 к четырём значениям Apple.
    public static func normalized(_ priority: Int) -> Int {
        if priority <= 0 { return none }
        if priority < medium { return high }
        if priority == medium { return medium }
        return low
    }
}

/// Снимок списка «Avedo» из «Напоминаний».
public struct RemindersListSnapshot: Equatable, Sendable {
    public var listIdentifier: String
    public var listTitle: String
    public var calendarIdentifier: String
    public var reminders: [AvedoReminder]
    /// Список лежит в локальном хранилище EventKit и не синхронизируется с телефоном.
    public var sourceIsLocal: Bool

    public init(
        listIdentifier: String,
        listTitle: String,
        calendarIdentifier: String,
        reminders: [AvedoReminder],
        sourceIsLocal: Bool = false
    ) {
        self.listIdentifier = listIdentifier
        self.listTitle = listTitle
        self.calendarIdentifier = calendarIdentifier
        self.reminders = reminders
        self.sourceIsLocal = sourceIsLocal
    }
}

/// Вид аккаунта EventKit, в котором создаётся список «Avedo».
public enum RemindersSourceKind: String, Equatable, Sendable {
    case local
    case iCloud
    case other
}

/// Источник EventKit в объёме выбора места для списка «Avedo».
public struct RemindersSourceInfo: Equatable, Sendable {
    public var identifier: String
    public var title: String
    public var kind: RemindersSourceKind
    /// В источнике уже есть хотя бы один список напоминаний.
    public var hasReminders: Bool

    public init(
        identifier: String,
        title: String,
        kind: RemindersSourceKind,
        hasReminders: Bool
    ) {
        self.identifier = identifier
        self.title = title
        self.kind = kind
        self.hasReminders = hasReminders
    }
}

/// Выбор источника для нового списка «Avedo»: iCloud, иначе локальный.
public enum RemindersListSource {
    /// Предпочитает iCloud, если в нём есть напоминания; иначе локальный источник,
    /// даже без готового списка напоминаний. Другие источники идут после локального.
    public static func choose(from sources: [RemindersSourceInfo]) -> RemindersSourceInfo? {
        let usable = sources.filter(\.hasReminders)
        if let iCloud = usable.first(where: { $0.kind == .iCloud }) {
            return iCloud
        }
        if let local = sources.first(where: { $0.kind == .local }) {
            return local
        }
        if let other = usable.first {
            return other
        }
        return sources.first(where: { $0.kind == .iCloud }) ?? sources.first
    }
}

/// Итог чтения списка: доступ, ошибка или данные.
public enum RemindersLoadResult: Equatable, Sendable {
    case loaded(RemindersListSnapshot)
    case denied
    case failed(String)
}

/// Одна запись маппинга карточки Avedo на напоминание.
public struct RemindersMappingEntry: Codable, Equatable, Sendable {
    public var cardID: String
    public var reminderIdentifier: String
    public var calendarIdentifier: String
    public var lastSyncedTitle: String
    public var lastSyncedDescription: String
    public var lastSyncedCompleted: Bool
    public var lastSyncedPriority: Int
    /// Последняя не-done колонка карточки: на неё карточка возвращается при снятии «выполнено».
    public var lastSyncedColumn: String
    public var lastSyncedAt: Double

    public init(
        cardID: String,
        reminderIdentifier: String,
        calendarIdentifier: String,
        lastSyncedTitle: String,
        lastSyncedDescription: String,
        lastSyncedCompleted: Bool,
        lastSyncedPriority: Int,
        lastSyncedColumn: String,
        lastSyncedAt: Double
    ) {
        self.cardID = cardID
        self.reminderIdentifier = reminderIdentifier
        self.calendarIdentifier = calendarIdentifier
        self.lastSyncedTitle = lastSyncedTitle
        self.lastSyncedDescription = lastSyncedDescription
        self.lastSyncedCompleted = lastSyncedCompleted
        self.lastSyncedPriority = lastSyncedPriority
        self.lastSyncedColumn = lastSyncedColumn
        self.lastSyncedAt = lastSyncedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cardID = try container.decodeIfPresent(String.self, forKey: .cardID) ?? ""
        reminderIdentifier = try container.decodeIfPresent(String.self, forKey: .reminderIdentifier) ?? ""
        calendarIdentifier = try container.decodeIfPresent(String.self, forKey: .calendarIdentifier) ?? ""
        lastSyncedTitle = try container.decodeIfPresent(String.self, forKey: .lastSyncedTitle) ?? ""
        lastSyncedDescription = try container.decodeIfPresent(String.self, forKey: .lastSyncedDescription) ?? ""
        lastSyncedCompleted = try container.decodeIfPresent(Bool.self, forKey: .lastSyncedCompleted) ?? false
        lastSyncedPriority = try container.decodeIfPresent(Int.self, forKey: .lastSyncedPriority) ?? 0
        lastSyncedColumn = try container.decodeIfPresent(String.self, forKey: .lastSyncedColumn) ?? ""
        lastSyncedAt = try container.decodeIfPresent(Double.self, forKey: .lastSyncedAt) ?? 0
    }
}

/// Локальный маппинг задач Avedo на список «Avedo» в «Напоминаниях»
/// (Application Support/Avedo/reminders-map.json).
public struct RemindersMapping: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let defaultListTitle = "Avedo"
    public static let fileName = "reminders-map.json"

    public var version: Int
    public var listIdentifier: String
    public var listTitle: String
    public var calendarIdentifier: String
    /// Список создан в локальном источнике и не попадёт на телефон.
    public var listIsLocal: Bool
    public var entries: [String: RemindersMappingEntry]

    public init(
        version: Int = RemindersMapping.currentVersion,
        listIdentifier: String = "",
        listTitle: String = RemindersMapping.defaultListTitle,
        calendarIdentifier: String = "",
        listIsLocal: Bool = false,
        entries: [String: RemindersMappingEntry] = [:]
    ) {
        self.version = version
        self.listIdentifier = listIdentifier
        self.listTitle = listTitle
        self.calendarIdentifier = calendarIdentifier
        self.listIsLocal = listIsLocal
        self.entries = entries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        listIdentifier = try container.decodeIfPresent(String.self, forKey: .listIdentifier) ?? ""
        listTitle = try container.decodeIfPresent(String.self, forKey: .listTitle) ?? Self.defaultListTitle
        calendarIdentifier = try container.decodeIfPresent(String.self, forKey: .calendarIdentifier) ?? ""
        listIsLocal = try container.decodeIfPresent(Bool.self, forKey: .listIsLocal) ?? false
        entries = try container.decodeIfPresent([String: RemindersMappingEntry].self, forKey: .entries) ?? [:]
    }

    public var isEmpty: Bool {
        listIdentifier.isEmpty && entries.isEmpty
    }

    public func entry(forReminder identifier: String) -> RemindersMappingEntry? {
        guard !identifier.isEmpty else { return nil }
        return entries.values.first { $0.reminderIdentifier == identifier }
    }

    public mutating func upsert(_ entry: RemindersMappingEntry) {
        entries[entry.cardID] = entry
    }

    public mutating func remove(cardID: String) {
        entries.removeValue(forKey: cardID)
    }

    /// Убирает записи без карточки или напоминания и дубли напоминаний.
    public func normalized() -> RemindersMapping {
        var result = self
        result.version = Self.currentVersion
        var seenReminders = Set<String>()
        var clean: [String: RemindersMappingEntry] = [:]
        for key in entries.keys.sorted() {
            guard var entry = entries[key] else { continue }
            entry.cardID = key
            guard !entry.cardID.isEmpty, !entry.reminderIdentifier.isEmpty else { continue }
            if entry.lastSyncedColumn.isEmpty || entry.lastSyncedColumn == WorkColumn.done.rawValue {
                entry.lastSyncedColumn = WorkColumn.new.rawValue
            }
            guard seenReminders.insert(entry.reminderIdentifier).inserted else { continue }
            clean[entry.cardID] = entry
        }
        result.entries = clean
        return result
    }

    /// Загрузка маппинга. Отсутствующий, битый или более новый файл — пустой маппинг.
    public static func load(from url: URL?) -> RemindersMapping {
        guard let url,
              let data = try? Data(contentsOf: url),
              !data.isEmpty,
              let decoded = try? JSONDecoder().decode(RemindersMapping.self, from: data) else {
            return RemindersMapping()
        }
        guard decoded.version <= currentVersion else { return RemindersMapping() }
        return decoded.normalized()
    }

    /// Атомарная запись маппинга. Без URL файл не трогается.
    public func save(to url: URL?) {
        guard let url else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: url, options: .atomic)
        } catch {
            // Маппинг — вспомогательный файл: ошибка записи не должна ронять приложение.
        }
    }
}

/// Изменение карточки по данным напоминания.
public struct RemindersCardChange: Equatable, Sendable {
    public var cardID: String
    public var title: String?
    public var description: String?
    public var quadrant: Int?
    public var completed: Bool?
    public var reopenColumn: WorkColumn?

    public init(
        cardID: String,
        title: String? = nil,
        description: String? = nil,
        quadrant: Int? = nil,
        completed: Bool? = nil,
        reopenColumn: WorkColumn? = nil
    ) {
        self.cardID = cardID
        self.title = title
        self.description = description
        self.quadrant = quadrant
        self.completed = completed
        self.reopenColumn = reopenColumn
    }
}

/// Новая карточка, созданная из напоминания списка «Avedo».
public struct RemindersNewCard: Equatable, Sendable {
    public var card: WorkCard
    public var entry: RemindersMappingEntry

    public init(card: WorkCard, entry: RemindersMappingEntry) {
        self.card = card
        self.entry = entry
    }
}

public struct RemindersConflict: Equatable, Sendable {
    public var cardID: String
    public var field: String
    public var deskValue: String
    public var reminderValue: String

    public init(cardID: String, field: String, deskValue: String, reminderValue: String) {
        self.cardID = cardID
        self.field = field
        self.deskValue = deskValue
        self.reminderValue = reminderValue
    }
}

/// Действие плана синхронизации. Локальные действия (карточки и маппинг)
/// выполняет модель, обращения к «Напоминаниям» — хранилище.
public enum RemindersAction: Equatable, Sendable {
    case applyToCard(RemindersCardChange)
    case updateReminder(cardID: String, reminder: AvedoReminder)
    case createReminder(cardID: String, reminder: AvedoReminder, isRecreate: Bool)
    case removeReminder(cardID: String, identifier: String)
    case createCard(RemindersNewCard)
}

public struct RemindersSyncPlan: Equatable, Sendable {
    public var actions: [RemindersAction]
    /// Желаемые записи маппинга по cardID. Для createReminder `reminderIdentifier` пуст
    /// и заполняется моделью по идентификатору созданного напоминания.
    public var entries: [String: RemindersMappingEntry]
    /// Карточки, чьи записи маппинга надо убрать (карточка удалена в Avedo).
    public var dropCardIDs: Set<String>
    public var conflicts: [RemindersConflict]

    public init(
        actions: [RemindersAction],
        entries: [String: RemindersMappingEntry],
        dropCardIDs: Set<String>,
        conflicts: [RemindersConflict]
    ) {
        self.actions = actions
        self.entries = entries
        self.dropCardIDs = dropCardIDs
        self.conflicts = conflicts
    }

    public var isEmpty: Bool {
        actions.isEmpty
    }
}

/// Итог одного прохода синхронизации.
public struct RemindersSyncOutcome: Equatable, Sendable {
    public var createdReminders: Int
    public var recreatedReminders: Int
    public var updatedReminders: Int
    public var removedReminders: Int
    public var createdCards: Int
    public var updatedCards: Int
    public var conflicts: Int
    public var failures: Int

    public init(
        createdReminders: Int = 0,
        recreatedReminders: Int = 0,
        updatedReminders: Int = 0,
        removedReminders: Int = 0,
        createdCards: Int = 0,
        updatedCards: Int = 0,
        conflicts: Int = 0,
        failures: Int = 0
    ) {
        self.createdReminders = createdReminders
        self.recreatedReminders = recreatedReminders
        self.updatedReminders = updatedReminders
        self.removedReminders = removedReminders
        self.createdCards = createdCards
        self.updatedCards = updatedCards
        self.conflicts = conflicts
        self.failures = failures
    }

    public var isEmpty: Bool {
        createdReminders == 0
            && recreatedReminders == 0
            && updatedReminders == 0
            && removedReminders == 0
            && createdCards == 0
            && updatedCards == 0
            && conflicts == 0
            && failures == 0
    }

    public var summary: String {
        var parts: [String] = []
        if createdReminders > 0 { parts.append("создано напоминаний: \(createdReminders)") }
        if recreatedReminders > 0 { parts.append("восстановлено напоминаний: \(recreatedReminders)") }
        if updatedReminders > 0 { parts.append("обновлено напоминаний: \(updatedReminders)") }
        if removedReminders > 0 { parts.append("удалено напоминаний: \(removedReminders)") }
        if createdCards > 0 { parts.append("создано карточек: \(createdCards)") }
        if updatedCards > 0 { parts.append("обновлено карточек: \(updatedCards)") }
        if conflicts > 0 { parts.append("спорных полей: \(conflicts), побеждает стол") }
        if failures > 0 { parts.append("ошибок записи: \(failures)") }
        if parts.isEmpty { return "Всё уже синхронизировано." }
        return "Синхронизация: " + parts.joined(separator: ", ") + "."
    }
}

public enum RemindersStatus: Equatable, Sendable {
    case idle
    case syncing
    case synced(Date)
    case denied
    case failed(String)

    public var isSyncing: Bool {
        if case .syncing = self { return true }
        return false
    }
}

/// Чистый планировщик двусторонней синхронизации.
///
/// Правила:
/// - карточка Avedo канон по существованию: все карточки (включая `.done`)
///   получают напоминание; удалённая карточка удаляет своё напоминание;
///   пропавшее напоминание пересоздаётся из карточки;
/// - поля сравниваются трёхсторонне (база — `lastSynced*`, Avedo и Reminder):
///   изменилось только в Avedo — пишем в Reminder; только в Reminder — применяем
///   к карточке; изменилось по-разному там и там — побеждает Avedo, спор
///   записывается в `conflicts`; одинаково — без записи;
/// - новое напоминание в списке «Avedo» без маппинга создаёт карточку.
public enum RemindersSync {
    private enum Decision: Equatable {
        case same
        case write
        case apply
        case conflict
    }

    private static func decide(base: String, desk: String, reminder: String) -> Decision {
        if desk == reminder { return .same }
        if desk == base { return .apply }
        if reminder == base { return .write }
        return .conflict
    }

    private static func decide(base: Bool, desk: Bool, reminder: Bool) -> Decision {
        if desk == reminder { return .same }
        if desk == base { return .apply }
        if reminder == base { return .write }
        return .conflict
    }

    private static func decide(base: Int, desk: Int, reminder: Int) -> Decision {
        if desk == reminder { return .same }
        if desk == base { return .apply }
        if reminder == base { return .write }
        return .conflict
    }

    private static func nonDoneColumn(_ entry: RemindersMappingEntry) -> WorkColumn {
        if let column = WorkColumn(rawValue: entry.lastSyncedColumn), column != .done {
            return column
        }
        return .new
    }

    private static func sameState(_ lhs: RemindersMappingEntry, _ rhs: RemindersMappingEntry) -> Bool {
        lhs.cardID == rhs.cardID
            && lhs.reminderIdentifier == rhs.reminderIdentifier
            && lhs.calendarIdentifier == rhs.calendarIdentifier
            && lhs.lastSyncedTitle == rhs.lastSyncedTitle
            && lhs.lastSyncedDescription == rhs.lastSyncedDescription
            && lhs.lastSyncedCompleted == rhs.lastSyncedCompleted
            && lhs.lastSyncedPriority == rhs.lastSyncedPriority
            && lhs.lastSyncedColumn == rhs.lastSyncedColumn
    }

    public static func plan(
        cards: [WorkCard],
        mapping: RemindersMapping,
        list: RemindersListSnapshot,
        today: String,
        now: Date = Date(),
        newCardID: ((Set<String>) -> String)? = nil
    ) -> RemindersSyncPlan {
        let stamp = now.timeIntervalSince1970
        let calendarIdentifier = list.calendarIdentifier.isEmpty ? mapping.calendarIdentifier : list.calendarIdentifier
        var actions: [RemindersAction] = []
        var entries: [String: RemindersMappingEntry] = [:]
        var dropCardIDs: Set<String> = []
        var conflicts: [RemindersConflict] = []

        var reminderByID: [String: AvedoReminder] = [:]
        for reminder in list.reminders where !reminder.identifier.isEmpty {
            if reminderByID[reminder.identifier] == nil {
                reminderByID[reminder.identifier] = reminder
            }
        }
        let claimed = Set(mapping.entries.values.map(\.reminderIdentifier).filter { !$0.isEmpty })
        let cardIDs = Set(cards.map(\.id))

        for card in cards.sorted(by: { $0.id < $1.id }) {
            let deskTitle = card.title
            let deskDescription = card.description
            let deskCompleted = card.column == .done
            let deskPriority = RemindersPriority.priority(forQuadrant: card.quadrant)

            guard let entry = mapping.entries[card.id] else {
                let outgoing = AvedoReminder(
                    identifier: "",
                    title: deskTitle,
                    notes: deskDescription,
                    completed: deskCompleted,
                    priority: deskPriority
                )
                actions.append(.createReminder(cardID: card.id, reminder: outgoing, isRecreate: false))
                let lastColumn: WorkColumn = card.column == .done ? .new : card.column
                entries[card.id] = RemindersMappingEntry(
                    cardID: card.id,
                    reminderIdentifier: "",
                    calendarIdentifier: calendarIdentifier,
                    lastSyncedTitle: deskTitle,
                    lastSyncedDescription: deskDescription,
                    lastSyncedCompleted: deskCompleted,
                    lastSyncedPriority: deskPriority,
                    lastSyncedColumn: lastColumn.rawValue,
                    lastSyncedAt: stamp
                )
                continue
            }

            guard let reminder = reminderByID[entry.reminderIdentifier] else {
                let outgoing = AvedoReminder(
                    identifier: "",
                    title: deskTitle,
                    notes: deskDescription,
                    completed: deskCompleted,
                    priority: deskPriority
                )
                actions.append(.createReminder(cardID: card.id, reminder: outgoing, isRecreate: true))
                let lastColumn = card.column == .done ? nonDoneColumn(entry) : card.column
                entries[card.id] = RemindersMappingEntry(
                    cardID: card.id,
                    reminderIdentifier: "",
                    calendarIdentifier: calendarIdentifier,
                    lastSyncedTitle: deskTitle,
                    lastSyncedDescription: deskDescription,
                    lastSyncedCompleted: deskCompleted,
                    lastSyncedPriority: deskPriority,
                    lastSyncedColumn: lastColumn.rawValue,
                    lastSyncedAt: stamp
                )
                continue
            }

            let basePriority = RemindersPriority.normalized(entry.lastSyncedPriority)
            let reminderPriority = RemindersPriority.normalized(reminder.priority)
            let titleDecision = decide(base: entry.lastSyncedTitle, desk: deskTitle, reminder: reminder.title)
            let descriptionDecision = decide(
                base: entry.lastSyncedDescription,
                desk: deskDescription,
                reminder: reminder.notes
            )
            let priorityDecision = decide(base: basePriority, desk: deskPriority, reminder: reminderPriority)
            let completedDecision = decide(
                base: entry.lastSyncedCompleted,
                desk: deskCompleted,
                reminder: reminder.completed
            )

            if titleDecision == .conflict {
                conflicts.append(RemindersConflict(
                    cardID: card.id,
                    field: "title",
                    deskValue: deskTitle,
                    reminderValue: reminder.title
                ))
            }
            if descriptionDecision == .conflict {
                conflicts.append(RemindersConflict(
                    cardID: card.id,
                    field: "description",
                    deskValue: deskDescription,
                    reminderValue: reminder.notes
                ))
            }
            if priorityDecision == .conflict {
                conflicts.append(RemindersConflict(
                    cardID: card.id,
                    field: "priority",
                    deskValue: String(deskPriority),
                    reminderValue: String(reminderPriority)
                ))
            }
            if completedDecision == .conflict {
                conflicts.append(RemindersConflict(
                    cardID: card.id,
                    field: "completed",
                    deskValue: String(deskCompleted),
                    reminderValue: String(reminder.completed)
                ))
            }

            let reopenColumn = nonDoneColumn(entry)
            var change = RemindersCardChange(cardID: card.id)
            var changesCard = false
            if titleDecision == .apply {
                change.title = reminder.title
                changesCard = true
            }
            if descriptionDecision == .apply {
                change.description = reminder.notes
                changesCard = true
            }
            if priorityDecision == .apply {
                change.quadrant = RemindersPriority.quadrant(forPriority: reminder.priority)
                changesCard = true
            }
            if completedDecision == .apply {
                change.completed = reminder.completed
                if !reminder.completed {
                    change.reopenColumn = reopenColumn
                }
                changesCard = true
            }

            let finalTitle = titleDecision == .apply ? reminder.title : deskTitle
            let finalDescription = descriptionDecision == .apply ? reminder.notes : deskDescription
            let finalQuadrant = priorityDecision == .apply
                ? RemindersPriority.quadrant(forPriority: reminder.priority)
                : card.quadrant
            let finalCompleted = completedDecision == .apply ? reminder.completed : deskCompleted
            let finalColumn: WorkColumn = finalCompleted
                ? .done
                : (completedDecision == .apply ? reopenColumn : card.column)
            let finalPriority = RemindersPriority.priority(forQuadrant: finalQuadrant)

            let writes = [titleDecision, descriptionDecision, priorityDecision, completedDecision]
                .contains { $0 == .write || $0 == .conflict }

            if changesCard {
                actions.append(.applyToCard(change))
            }
            if writes {
                let outgoing = AvedoReminder(
                    identifier: reminder.identifier,
                    title: finalTitle,
                    notes: finalDescription,
                    completed: finalCompleted,
                    priority: finalPriority
                )
                actions.append(.updateReminder(cardID: card.id, reminder: outgoing))
            }

            let lastColumn = finalColumn == .done ? reopenColumn : finalColumn
            var desired = RemindersMappingEntry(
                cardID: card.id,
                reminderIdentifier: reminder.identifier,
                calendarIdentifier: calendarIdentifier,
                lastSyncedTitle: finalTitle,
                lastSyncedDescription: finalDescription,
                lastSyncedCompleted: finalCompleted,
                lastSyncedPriority: finalPriority,
                lastSyncedColumn: lastColumn.rawValue,
                lastSyncedAt: stamp
            )
            if sameState(desired, entry) {
                desired.lastSyncedAt = entry.lastSyncedAt
            }
            entries[card.id] = desired
        }

        for entry in mapping.entries.values.sorted(by: { $0.cardID < $1.cardID })
        where !cardIDs.contains(entry.cardID) {
            dropCardIDs.insert(entry.cardID)
            if reminderByID[entry.reminderIdentifier] != nil {
                actions.append(.removeReminder(cardID: entry.cardID, identifier: entry.reminderIdentifier))
            }
        }

        var taken = cardIDs
        let generator: (Set<String>) -> String = newCardID ?? { used in
            var id = "local-\(UUID().uuidString.lowercased())"
            while used.contains(id) {
                id = "local-\(UUID().uuidString.lowercased())"
            }
            return id
        }
        for reminder in list.reminders.sorted(by: { $0.identifier < $1.identifier }) {
            guard !reminder.identifier.isEmpty, !claimed.contains(reminder.identifier) else { continue }
            let id = generator(taken)
            taken.insert(id)
            let quadrant = RemindersPriority.quadrant(forPriority: reminder.priority)
            let completed = reminder.completed
            let card = WorkCard(
                id: id,
                title: reminder.title,
                column: completed ? .done : .new,
                quadrant: quadrant,
                needsTriage: true,
                description: reminder.notes,
                closed: completed ? today : nil
            )
            let entry = RemindersMappingEntry(
                cardID: id,
                reminderIdentifier: reminder.identifier,
                calendarIdentifier: calendarIdentifier,
                lastSyncedTitle: reminder.title,
                lastSyncedDescription: reminder.notes,
                lastSyncedCompleted: completed,
                lastSyncedPriority: RemindersPriority.priority(forQuadrant: quadrant),
                lastSyncedColumn: WorkColumn.new.rawValue,
                lastSyncedAt: stamp
            )
            actions.append(.createCard(RemindersNewCard(card: card, entry: entry)))
            entries[id] = entry
        }

        return RemindersSyncPlan(
            actions: actions,
            entries: entries,
            dropCardIDs: dropCardIDs,
            conflicts: conflicts
        )
    }
}

public extension WorkCard {
    mutating func applyRemindersChange(_ change: RemindersCardChange, today: String) {
        if let title = change.title { self.title = title }
        if let description = change.description { self.description = description }
        if let quadrant = change.quadrant { self.quadrant = quadrant }
        if let completed = change.completed {
            if completed {
                place(in: .done, closedOn: today)
            } else {
                let column: WorkColumn
                if let reopen = change.reopenColumn, reopen != .done {
                    column = reopen
                } else {
                    column = .new
                }
                place(in: column, closedOn: today)
            }
        }
    }
}

/// Доступ к «Напоминаниям» без запроса системного диалога.
public enum RemindersAccessState: Equatable, Sendable {
    case notDetermined
    case granted
    case denied
}

/// Причина запуска синхронизации (для отладки, тестов и троттлинга).
public enum RemindersSyncReason: Equatable, Sendable {
    case localChange
    case tasksSection
    case storeChanged
    case appActivated
    case fallbackTimer
    case manual
}

/// Хранилище «Напоминаний»: список «Avedo» и операции над напоминаниями.
/// Само по себе ничего не читает и не запрашивает доступ; автосинхронизация
/// вызывает его только по триггерам и при уже выданном доступе.
@MainActor
public protocol RemindersStoring: AnyObject {
    /// Находит список по идентификатору из маппинга или по имени, при отсутствии
    /// создаёт его и читает напоминания списка. Может запросить доступ.
    func loadList(
        named name: String,
        identifier: String?,
        update: @escaping @MainActor (RemindersLoadResult) -> Void
    )
    func create(
        _ reminder: AvedoReminder,
        inList listIdentifier: String,
        update: @escaping @MainActor (AvedoReminder?) -> Void
    )
    func update(_ reminder: AvedoReminder, update: @escaping @MainActor (Bool) -> Void)
    func remove(
        identifier: String,
        inList listIdentifier: String,
        update: @escaping @MainActor (Bool) -> Void
    )

    /// Текущий доступ без запроса диалога.
    /// По умолчанию считается, что доступ уже есть (старые подставные хранилища).
    var accessState: RemindersAccessState { get }

    /// Явный запрос полного доступа (системный диалог). По умолчанию — успех.
    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void)

    /// Подписка на внешние изменения хранилища (EKEventStoreChanged).
    /// Регистрация не читает данные и не запрашивает доступ.
    func startObservingStoreChanges(_ handler: @escaping @MainActor () -> Void)

    /// Отписка от изменений хранилища.
    func stopObservingStoreChanges()
}

public extension RemindersStoring {
    var accessState: RemindersAccessState { .granted }

    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void) {
        update(true)
    }

    func startObservingStoreChanges(_ handler: @escaping @MainActor () -> Void) {}

    func stopObservingStoreChanges() {}
}
