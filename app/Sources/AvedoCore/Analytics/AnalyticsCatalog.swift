import Foundation

// MARK: - Идентификаторы источников

public enum AnalyticsSourceID {
    public static let tasks = "tasks"
    public static let projects = "projects"
    public static let companies = "companies"
    public static let people = "people"
    public static let artifacts = "artifacts"
    public static let calendarEvents = "calendarEvents"
    public static let reminders = "reminders"
    public static let mail = "mail"
    public static let notes = "notes"
}

// MARK: - Дескрипторы каталога

public struct AnalyticsChoiceOption: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var value: String
    public var title: String

    public var id: String { value }

    public init(value: String, title: String) {
        self.value = value
        self.title = title
    }
}

public struct AnalyticsFieldDescriptor: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var type: AnalyticsFieldType
    public var format: AnalyticsFieldFormat
    public var options: [AnalyticsChoiceOption]
    public var unit: String?

    public init(
        id: String,
        title: String,
        type: AnalyticsFieldType,
        format: AnalyticsFieldFormat? = nil,
        options: [AnalyticsChoiceOption] = [],
        unit: String? = nil
    ) {
        self.id = id
        self.title = title
        self.type = type
        self.format = format ?? type.defaultFormat
        self.options = options
        self.unit = unit
    }

    /// Допустимые операторы условия.
    public var operators: [AnalyticsOperator] {
        type.operators
    }

    /// Допустимые агрегации.
    public var measures: [AnalyticsMeasure] {
        type.measures
    }

    public var isFilterable: Bool { true }
    public var isGroupable: Bool { true }
    public var isSortable: Bool { true }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case type
        case format
        case options
        case unit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        type = try container.decode(AnalyticsFieldType.self, forKey: .type)
        format = try container.decodeIfPresent(AnalyticsFieldFormat.self, forKey: .format) ?? type.defaultFormat
        options = try container.decodeIfPresent([AnalyticsChoiceOption].self, forKey: .options) ?? []
        unit = try container.decodeIfPresent(String.self, forKey: .unit)
    }
}

public struct AnalyticsSourceDescriptor: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var fields: [AnalyticsFieldDescriptor]

    public init(id: String, title: String, fields: [AnalyticsFieldDescriptor]) {
        self.id = id
        self.title = title
        self.fields = fields
    }

    public func field(_ id: String) -> AnalyticsFieldDescriptor? {
        fields.first { $0.id == id }
    }

    public var fieldMap: [String: AnalyticsFieldDescriptor] {
        fields.reduce(into: [:]) { result, field in
            result[field.id] = field
        }
    }
}

// MARK: - Реестр

public enum AnalyticsCatalog {
    /// Динамические поля задач получают префикс, чтобы не пересекаться со встроенными.
    public static func taskFieldID(_ definitionID: String) -> String {
        "custom.\(definitionID)"
    }

    /// Источники без пользовательских полей задач.
    public static var baseSources: [AnalyticsSourceDescriptor] {
        [
            tasksSource,
            projectsSource,
            companiesSource,
            peopleSource,
            artifactsSource,
            calendarEventsSource,
            remindersSource,
            mailSource,
            notesSource,
        ]
    }

    /// Полный реестр: встроенные источники и динамические поля задач.
    public static func sources(taskFields: [TaskFieldDefinition] = []) -> [AnalyticsSourceDescriptor] {
        baseSources.map { source in
            guard source.id == AnalyticsSourceID.tasks else { return source }
            var fields = source.fields
            var seen = Set(fields.map(\.id))
            for definition in taskFields {
                guard let descriptor = taskFieldDescriptor(definition),
                      seen.insert(descriptor.id).inserted else { continue }
                fields.append(descriptor)
            }
            return AnalyticsSourceDescriptor(id: source.id, title: source.title, fields: fields)
        }
    }

    public static func source(
        _ id: String,
        taskFields: [TaskFieldDefinition] = []
    ) -> AnalyticsSourceDescriptor? {
        sources(taskFields: taskFields).first { $0.id == id }
    }

    public static func fields(
        for source: String,
        taskFields: [TaskFieldDefinition] = []
    ) -> [AnalyticsFieldDescriptor] {
        self.source(source, taskFields: taskFields)?.fields ?? []
    }

    public static func fieldMap(
        for source: String,
        taskFields: [TaskFieldDefinition] = []
    ) -> [String: AnalyticsFieldDescriptor] {
        self.source(source, taskFields: taskFields)?.fieldMap ?? [:]
    }

    public static func field(
        _ fieldID: String,
        in source: String,
        taskFields: [TaskFieldDefinition] = []
    ) -> AnalyticsFieldDescriptor? {
        self.source(source, taskFields: taskFields)?.field(fieldID)
    }

    /// Описание пользовательского поля задачи. Пустые id и названия пропускаются.
    public static func taskFieldDescriptor(_ definition: TaskFieldDefinition) -> AnalyticsFieldDescriptor? {
        let id = definition.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = definition.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !title.isEmpty else { return nil }

        switch definition.kind {
        case .text, .longText, .link, .email, .phone:
            return AnalyticsFieldDescriptor(
                id: taskFieldID(id),
                title: title,
                type: .text
            )
        case .number:
            return AnalyticsFieldDescriptor(
                id: taskFieldID(id),
                title: title,
                type: .number
            )
        case .date:
            return AnalyticsFieldDescriptor(
                id: taskFieldID(id),
                title: title,
                type: .date
            )
        case .choice:
            var seen = Set<String>()
            let options = definition.options.compactMap { raw -> AnalyticsChoiceOption? in
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty, seen.insert(value).inserted else { return nil }
                return AnalyticsChoiceOption(value: value, title: value)
            }
            return AnalyticsFieldDescriptor(
                id: taskFieldID(id),
                title: title,
                type: .choice,
                options: options
            )
        case .checkbox:
            return AnalyticsFieldDescriptor(
                id: taskFieldID(id),
                title: title,
                type: .bool
            )
        }
    }

    // MARK: - Встроенные источники

    private static var tasksSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.tasks,
            title: deskLocalized("Задачи"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "title", title: deskLocalized("Название"), type: .text),
                AnalyticsFieldDescriptor(
                    id: "column",
                    title: deskLocalized("Колонка"),
                    type: .choice,
                    options: WorkColumn.allCases.map {
                        AnalyticsChoiceOption(value: $0.rawValue, title: $0.title)
                    }
                ),
                AnalyticsFieldDescriptor(
                    id: "quadrant",
                    title: deskLocalized("Квадрант"),
                    type: .choice,
                    options: (1 ... 4).map {
                        AnalyticsChoiceOption(value: "\($0)", title: "\($0)")
                    }
                ),
                AnalyticsFieldDescriptor(id: "who", title: deskLocalized("Ответственный"), type: .text),
                AnalyticsFieldDescriptor(id: "comments", title: deskLocalized("Комментарии"), type: .number),
                AnalyticsFieldDescriptor(id: "description", title: deskLocalized("Описание"), type: .text),
                AnalyticsFieldDescriptor(id: "closed", title: deskLocalized("Закрыта"), type: .date),
                AnalyticsFieldDescriptor(id: "branches", title: deskLocalized("Ветки"), type: .multiReference),
                AnalyticsFieldDescriptor(id: "letters", title: deskLocalized("Письма"), type: .multiReference),
                AnalyticsFieldDescriptor(id: "notes", title: deskLocalized("Заметки"), type: .multiReference),
                AnalyticsFieldDescriptor(id: "artifacts", title: deskLocalized("Артефакты"), type: .multiReference),
            ]
        )
    }

    private static var projectsSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.projects,
            title: deskLocalized("Проекты"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "title", title: deskLocalized("Название"), type: .text),
                AnalyticsFieldDescriptor(
                    id: "kind",
                    title: deskLocalized("Вид"),
                    type: .choice,
                    options: ContractNodeKind.allCases.map {
                        AnalyticsChoiceOption(value: $0.rawValue, title: $0.title)
                    }
                ),
                AnalyticsFieldDescriptor(id: "project", title: deskLocalized("Проект"), type: .reference),
                AnalyticsFieldDescriptor(id: "participants", title: deskLocalized("Участники"), type: .multiReference),
                AnalyticsFieldDescriptor(id: "customers", title: deskLocalized("Участник-заказчик"), type: .multiReference),
                AnalyticsFieldDescriptor(id: "documents", title: deskLocalized("Документы"), type: .number),
                AnalyticsFieldDescriptor(id: "epics", title: deskLocalized("Эпики"), type: .number),
                AnalyticsFieldDescriptor(
                    id: "participantsCount",
                    title: deskLocalized("Количество участников"),
                    type: .number
                ),
                AnalyticsFieldDescriptor(id: "artifacts", title: deskLocalized("Артефакты"), type: .multiReference),
            ]
        )
    }

    private static var companiesSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.companies,
            title: deskLocalized("Компании"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "name", title: deskLocalized("Название"), type: .text),
                AnalyticsFieldDescriptor(
                    id: "kind",
                    title: deskLocalized("Вид"),
                    type: .choice,
                    options: CompanyKind.allCases.map {
                        AnalyticsChoiceOption(value: $0.rawValue, title: $0.title)
                    }
                ),
                AnalyticsFieldDescriptor(id: "email", title: deskLocalized("Почта"), type: .text),
                AnalyticsFieldDescriptor(id: "phone", title: deskLocalized("Телефон"), type: .text),
                AnalyticsFieldDescriptor(id: "note", title: deskLocalized("Заметка"), type: .text),
                AnalyticsFieldDescriptor(id: "hasAvatar", title: deskLocalized("Аватар"), type: .bool),
                AnalyticsFieldDescriptor(id: "peopleCount", title: deskLocalized("Люди"), type: .number),
                AnalyticsFieldDescriptor(id: "projectsCount", title: deskLocalized("Проекты"), type: .number),
            ]
        )
    }

    private static var peopleSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.people,
            title: deskLocalized("Контакты"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "name", title: deskLocalized("Имя"), type: .text),
                AnalyticsFieldDescriptor(
                    id: "kind",
                    title: deskLocalized("Вид"),
                    type: .choice,
                    options: PersonKind.allCases.map {
                        AnalyticsChoiceOption(value: $0.rawValue, title: $0.title)
                    }
                ),
                AnalyticsFieldDescriptor(id: "email", title: deskLocalized("Почта"), type: .text),
                AnalyticsFieldDescriptor(id: "phone", title: deskLocalized("Телефон"), type: .text),
                AnalyticsFieldDescriptor(id: "note", title: deskLocalized("Заметка"), type: .text),
                AnalyticsFieldDescriptor(id: "company", title: deskLocalized("Компания"), type: .reference),
                AnalyticsFieldDescriptor(id: "hasAvatar", title: deskLocalized("Аватар"), type: .bool),
            ]
        )
    }

    private static var artifactsSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.artifacts,
            title: deskLocalized("Артефакты"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "title", title: deskLocalized("Название"), type: .text),
                AnalyticsFieldDescriptor(id: "kind", title: deskLocalized("Тип"), type: .text),
                AnalyticsFieldDescriptor(
                    id: "size",
                    title: deskLocalized("Размер"),
                    type: .number,
                    format: .bytes
                ),
                AnalyticsFieldDescriptor(id: "added", title: deskLocalized("Добавлен"), type: .date),
                AnalyticsFieldDescriptor(id: "modified", title: deskLocalized("Изменён"), type: .date),
            ]
        )
    }

    private static var calendarEventsSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.calendarEvents,
            title: deskLocalized("Календарь"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "title", title: deskLocalized("Название"), type: .text),
                AnalyticsFieldDescriptor(id: "calendar", title: deskLocalized("Календарь"), type: .reference),
                AnalyticsFieldDescriptor(id: "starts", title: deskLocalized("Начало"), type: .date),
                AnalyticsFieldDescriptor(id: "ends", title: deskLocalized("Конец"), type: .date),
                AnalyticsFieldDescriptor(id: "allDay", title: deskLocalized("Весь день"), type: .bool),
                AnalyticsFieldDescriptor(
                    id: "hours",
                    title: deskLocalized("Часы"),
                    type: .number,
                    unit: deskLocalized("ч")
                ),
            ]
        )
    }

    private static var remindersSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.reminders,
            title: deskLocalized("Напоминания"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "title", title: deskLocalized("Название"), type: .text),
                AnalyticsFieldDescriptor(id: "notes", title: deskLocalized("Заметки"), type: .text),
                AnalyticsFieldDescriptor(id: "completed", title: deskLocalized("Выполнено"), type: .bool),
                AnalyticsFieldDescriptor(
                    id: "priority",
                    title: deskLocalized("Приоритет"),
                    type: .choice,
                    options: reminderPriorityOptions
                ),
                AnalyticsFieldDescriptor(id: "due", title: deskLocalized("Срок"), type: .date),
            ]
        )
    }

    /// Письма из локального индекса `mail-index.json`.
    ///
    /// Индекс хранит тему, отправителя, дату получения, ящик, идентификатор, тело
    /// и снимок флагов «прочитано»/«помечено» и числа вложений. У записей старого
    /// формата этих полей нет: статистика считает их неизвестными, а не ложными.
    private static var mailSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.mail,
            title: deskLocalized("Почта"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "subject", title: deskLocalized("Тема"), type: .text),
                AnalyticsFieldDescriptor(id: "sender", title: deskLocalized("Отправитель"), type: .text),
                AnalyticsFieldDescriptor(id: "received", title: deskLocalized("Получено"), type: .date),
                AnalyticsFieldDescriptor(id: "mailbox", title: deskLocalized("Ящик"), type: .reference),
                AnalyticsFieldDescriptor(id: "account", title: deskLocalized("Аккаунт"), type: .text),
                AnalyticsFieldDescriptor(id: "read", title: deskLocalized("Прочитано"), type: .bool),
                AnalyticsFieldDescriptor(id: "flagged", title: deskLocalized("Помечено"), type: .bool),
                AnalyticsFieldDescriptor(id: "attachments", title: deskLocalized("Вложения"), type: .number),
            ]
        )
    }

    /// Заметки из локального индекса `notes-index.json`.
    ///
    /// Тело заметки в каталог не попадает: для отчётов оно не нужно, а объём
    /// индекса ограничен. Вложения — число из индекса; у старых записей его нет.
    private static var notesSource: AnalyticsSourceDescriptor {
        AnalyticsSourceDescriptor(
            id: AnalyticsSourceID.notes,
            title: deskLocalized("Заметки"),
            fields: [
                AnalyticsFieldDescriptor(id: "id", title: deskLocalized("ID"), type: .text),
                AnalyticsFieldDescriptor(id: "title", title: deskLocalized("Название"), type: .text),
                AnalyticsFieldDescriptor(id: "folder", title: deskLocalized("Папка"), type: .reference),
                AnalyticsFieldDescriptor(id: "account", title: deskLocalized("Аккаунт"), type: .text),
                AnalyticsFieldDescriptor(id: "created", title: deskLocalized("Создана"), type: .date),
                AnalyticsFieldDescriptor(id: "modified", title: deskLocalized("Изменена"), type: .date),
                AnalyticsFieldDescriptor(id: "attachments", title: deskLocalized("Вложения"), type: .number),
                AnalyticsFieldDescriptor(id: "protected", title: deskLocalized("Защищена"), type: .bool),
            ]
        )
    }

    // MARK: - Приоритет напоминаний

    /// Варианты приоритета напоминания в порядке срочности: высокий, средний, низкий, нет.
    /// Значения совпадают с `RemindersPriority`.
    public static var reminderPriorityOptions: [AnalyticsChoiceOption] {
        [
            AnalyticsChoiceOption(value: "\(RemindersPriority.high)", title: reminderPriorityTitle(RemindersPriority.high)),
            AnalyticsChoiceOption(value: "\(RemindersPriority.medium)", title: reminderPriorityTitle(RemindersPriority.medium)),
            AnalyticsChoiceOption(value: "\(RemindersPriority.low)", title: reminderPriorityTitle(RemindersPriority.low)),
            AnalyticsChoiceOption(value: "\(RemindersPriority.none)", title: reminderPriorityTitle(RemindersPriority.none)),
        ]
    }

    /// Подпись нормализованного приоритета напоминания.
    public static func reminderPriorityTitle(_ priority: Int) -> String {
        switch RemindersPriority.normalized(priority) {
        case RemindersPriority.high: deskLocalized("Высокий")
        case RemindersPriority.medium: deskLocalized("Средний")
        case RemindersPriority.low: deskLocalized("Низкий")
        default: deskLocalized("Нет")
        }
    }

    // MARK: - Проверка каталога

    /// Проблемы реестра: id, форматы, дубли, варианты выбора, динамические поля.
    /// Пустой список — каталог корректен.
    public static func validationProblems(taskFields: [TaskFieldDefinition] = []) -> [String] {
        var problems: [String] = []
        var sourceIDs = Set<String>()
        for source in sources(taskFields: taskFields) {
            if source.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems.append("Пустой id источника")
            }
            if !sourceIDs.insert(source.id).inserted {
                problems.append("Повтор источника: \(source.id)")
            }
            if source.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems.append("Пустое название источника: \(source.id)")
            }
            var fieldIDs = Set<String>()
            for field in source.fields {
                if field.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    problems.append("Пустой id поля: \(source.id)")
                } else if !isValidID(field.id) {
                    problems.append("Недопустимый id поля: \(source.id).\(field.id)")
                }
                if !fieldIDs.insert(field.id).inserted {
                    problems.append("Повтор поля: \(source.id).\(field.id)")
                }
                if field.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    problems.append("Пустое название поля: \(source.id).\(field.id)")
                }
                if field.type == .choice {
                    if field.options.isEmpty {
                        problems.append("Нет вариантов выбора: \(source.id).\(field.id)")
                    }
                    var optionValues = Set<String>()
                    for option in field.options {
                        if option.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            problems.append("Пустой вариант выбора: \(source.id).\(field.id)")
                        }
                        if !optionValues.insert(option.value).inserted {
                            problems.append("Повтор варианта: \(source.id).\(field.id).\(option.value)")
                        }
                    }
                }
            }
        }
        var customIDs = Set<String>()
        for definition in taskFields {
            guard let descriptor = taskFieldDescriptor(definition) else {
                problems.append("Неполное пользовательское поле задачи: \(definition.id)")
                continue
            }
            if !customIDs.insert(descriptor.id).inserted {
                problems.append("Повтор пользовательского поля: \(descriptor.id)")
            }
        }
        return problems
    }

    /// Id поля: латиница, цифры, точка, дефис, двоеточие и подчёркивание.
    static func isValidID(_ id: String) -> Bool {
        guard let first = id.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first),
              first.isASCII else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:-")
        return id.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
