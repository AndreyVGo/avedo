import Foundation

/// Версии источников без собственных счётчиков: любое присвоение или
/// мутация увеличивает токен. Кэш фактов сравнивает только числа, а не
/// словари и массивы по значению: на 2000+ записях чтение остаётся O(1).
struct AnalyticsSourceTokens: Equatable {
    var taskFields = 0
    var artifacts = 0
    var calendarDays = 0
    var reminders = 0
    var mailIndex = 0
    var notesIndex = 0
}

/// Полная версия данных, из которых строятся факты: версии моделей и токены
/// источников. Прямое присваивание источника в тестах проходит через `didSet`
/// и увеличивает токен, поэтому изменение не теряется.
struct AnalyticsFactsVersion: Equatable {
    var cards = 0
    var people = 0
    var companies = 0
    var contracts = 0
    var sources = AnalyticsSourceTokens()
}

/// Кэш фактов: пересобирается только при смене версии данных стола.
struct AnalyticsFactsCache {
    let version: AnalyticsFactsVersion
    let facts: AnalyticsFacts
}

/// Число строк отчёта для списка: одна запись кэша на отчёт.
/// Периоды в условиях зависят от текущего дня, поэтому день входит в ключ.
struct AnalyticsRowCountCacheEntry {
    let version: AnalyticsFactsVersion
    let report: AnalyticsReport
    let day: Date
    let rows: Int
}

/// Снимок входов сборки фактов: один список полей для синхронного чтения
/// и фоновой предзагрузки, чтобы они не разошлись при новом источнике.
struct AnalyticsFactsInputs {
    let cards: [WorkCard]
    let projects: [ContractNode]
    let companies: [Company]
    let people: [Person]
    let artifacts: ArtifactsMap
    let taskFields: [TaskFieldDefinition]
    let calendarDays: [Date: CalendarDay]
    let reminders: RemindersListSnapshot?
    let mailIndex: [String: MailIndexEntry]
    let notesIndex: [String: NotesIndexEntry]

    func build(calendar: Calendar = .current) -> AnalyticsFacts {
        AnalyticsFactsBuilder.build(
            cards: cards,
            projects: projects,
            companies: companies,
            people: people,
            artifacts: artifacts,
            taskFields: taskFields,
            calendarDays: calendarDays,
            reminders: reminders,
            mailIndex: mailIndex,
            notesIndex: notesIndex,
            calendar: calendar
        )
    }
}

/// Построение плоских фактов из текущих моделей. Ничего не читает с диска.
public enum AnalyticsFactsBuilder {
    public static func build(
        cards: [WorkCard],
        projects: [ContractNode],
        companies: [Company],
        people: [Person],
        artifacts: ArtifactsMap,
        taskFields: [TaskFieldDefinition],
        calendarDays: [Date: CalendarDay] = [:],
        reminders: RemindersListSnapshot? = nil,
        mailIndex: [String: MailIndexEntry] = [:],
        notesIndex: [String: NotesIndexEntry] = [:],
        calendar: Calendar = .current
    ) -> AnalyticsFacts {
        AnalyticsFacts(
            tasks: taskRecords(cards, taskFields: taskFields),
            projects: projectRecords(projects, companies: companies, people: people),
            companies: companyRecords(companies, people: people, contracts: projects),
            people: personRecords(people, companies: companies),
            artifacts: artifactRecords(artifacts, calendar: calendar),
            calendarEvents: calendarEventRecords(calendarDays, calendar: calendar),
            reminders: reminderRecords(reminders, calendar: calendar),
            mail: mailRecords(mailIndex, calendar: calendar),
            notes: noteRecords(notesIndex, calendar: calendar)
        )
    }

    // MARK: - Задачи

    public static func taskRecords(
        _ cards: [WorkCard],
        taskFields: [TaskFieldDefinition]
    ) -> [AnalyticsRecord] {
        cards.map { card in
            var values: [String: AnalyticsValue] = [:]

            func put(_ key: String, _ value: AnalyticsValue) {
                if !value.isEmpty { values[key] = value }
            }

            put("id", .text(card.id))
            put("title", .text(card.title))
            put("column", .reference(id: card.column.rawValue, title: card.column.title))
            put("quadrant", .reference(id: "\(card.quadrant)", title: "\(card.quadrant)"))
            put("who", .text((card.who ?? "").trimmingCharacters(in: .whitespacesAndNewlines)))
            values["comments"] = .number(Double(card.comments))
            put("description", .text(card.description))
            if let closed = card.closed.flatMap(AnalyticsDate.init(iso:)) {
                values["closed"] = .date(closed)
            }

            let branches = card.branches.compactMap { branch -> AnalyticsReference? in
                let name = branch.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return nil }
                let key = branch.kind == .custom ? name : "\(branch.kind.rawValue):\(name)"
                let title = branch.kind == .custom ? name : "\(branch.kind.label): \(name)"
                return AnalyticsReference(id: key, title: title)
            }
            put("branches", .multiReference(branches))

            put(
                "letters",
                .multiReference(
                    card.letters.map { AnalyticsReference(id: $0.linkKey, title: $0.line) }
                )
            )
            put(
                "notes",
                .multiReference(
                    card.notes.map { AnalyticsReference(id: $0.noteID, title: $0.line) }
                )
            )
            put(
                "artifacts",
                .multiReference(
                    card.artifacts.map { AnalyticsReference(id: $0.id, title: $0.line) }
                )
            )

            for definition in taskFields {
                guard let value = customValue(card.customFields[definition.id], kind: definition.kind) else {
                    continue
                }
                values[AnalyticsCatalog.taskFieldID(definition.id)] = value
            }

            return AnalyticsRecord(id: card.id, values: values)
        }
    }

    static func customValue(_ raw: String?, kind: TaskCustomFieldKind) -> AnalyticsValue? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        switch kind {
        case .text, .longText, .link, .email, .phone:
            return .text(text)
        case .number:
            guard let number = AnalyticsEngine.parseNumber(text) else { return nil }
            return .number(number)
        case .date:
            guard let date = AnalyticsDate(iso: text) else { return nil }
            return .date(date)
        case .choice:
            return .reference(id: text, title: text)
        case .checkbox:
            switch text.lowercased() {
            case "1", "true": return .bool(true)
            case "0", "false": return .bool(false)
            default: return nil
            }
        }
    }

    // MARK: - Проекты

    public static func projectRecords(
        _ contracts: [ContractNode],
        companies: [Company],
        people: [Person]
    ) -> [AnalyticsRecord] {
        var companyNames: [String: String] = [:]
        for company in companies { companyNames[company.id] = company.name }
        var personNames: [String: String] = [:]
        for person in people { personNames[person.id] = person.name }
        var result: [AnalyticsRecord] = []

        func participantReference(_ participant: ProjectParticipant) -> AnalyticsReference {
            let name: String
            switch participant.kind {
            case .company:
                name = companyNames[participant.entityID] ?? participant.entityID
            case .person:
                name = personNames[participant.entityID] ?? participant.entityID
            }
            return AnalyticsReference(
                id: "\(participant.kind.rawValue):\(participant.entityID)",
                title: name
            )
        }

        func childCounts(_ node: ContractNode) -> (documents: Int, epics: Int) {
            var documents = 0
            var epics = 0
            for child in node.children {
                if child.kind.isDocument { documents += 1 }
                if child.kind == .epic { epics += 1 }
                let nested = childCounts(child)
                documents += nested.documents
                epics += nested.epics
            }
            return (documents, epics)
        }

        func walk(_ node: ContractNode, root: ContractNode) {
            var values: [String: AnalyticsValue] = [:]

            values["id"] = .text(node.id)
            if !node.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                values["title"] = .text(node.title)
            }
            values["kind"] = .reference(id: node.kind.rawValue, title: node.kind.title)
            values["project"] = .reference(id: root.id, title: root.title)

            let participants = node.participants.map(participantReference)
            if !participants.isEmpty {
                values["participants"] = .multiReference(participants)
            }
            let customers = node.participants
                .filter { $0.role == .customer }
                .map(participantReference)
            if !customers.isEmpty {
                values["customers"] = .multiReference(customers)
            }

            let counts = childCounts(node)
            values["documents"] = .number(Double(counts.documents))
            values["epics"] = .number(Double(counts.epics))
            values["participantsCount"] = .number(Double(node.participants.count))

            if !node.artifacts.isEmpty {
                values["artifacts"] = .multiReference(
                    node.artifacts.map { AnalyticsReference(id: $0.id, title: $0.line) }
                )
            }

            result.append(AnalyticsRecord(id: node.id, values: values))
            for child in node.children {
                walk(child, root: root)
            }
        }

        for root in contracts {
            walk(root, root: root)
        }
        return result
    }

    // MARK: - Компании

    public static func companyRecords(
        _ companies: [Company],
        people: [Person],
        contracts: [ContractNode]
    ) -> [AnalyticsRecord] {
        companies.map { company in
            var values: [String: AnalyticsValue] = [:]

            values["id"] = .text(company.id)
            if !company.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                values["name"] = .text(company.name)
            }
            values["kind"] = .reference(id: company.kind.rawValue, title: company.kind.title)
            putText(company.email, for: "email", into: &values)
            putText(company.phone, for: "phone", into: &values)
            putText(company.note, for: "note", into: &values)
            values["hasAvatar"] = .bool(!(company.avatar ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            values["peopleCount"] = .number(Double(people.filter { $0.companyID == company.id }.count))
            values["projectsCount"] = .number(Double(projectCount(contracts, companyID: company.id)))

            return AnalyticsRecord(id: company.id, values: values)
        }
    }

    private static func projectCount(_ contracts: [ContractNode], companyID: String) -> Int {
        func contains(_ node: ContractNode) -> Bool {
            if node.participants.contains(where: { $0.kind == .company && $0.entityID == companyID }) {
                return true
            }
            return node.children.contains { contains($0) }
        }
        return contracts.filter { contains($0) }.count
    }

    // MARK: - Люди

    public static func personRecords(
        _ people: [Person],
        companies: [Company]
    ) -> [AnalyticsRecord] {
        var companyNames: [String: String] = [:]
        for company in companies { companyNames[company.id] = company.name }
        return people.map { person in
            var values: [String: AnalyticsValue] = [:]

            values["id"] = .text(person.id)
            if !person.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                values["name"] = .text(person.name)
            }
            values["kind"] = .reference(id: person.kind.rawValue, title: person.kind.title)
            putText(person.email, for: "email", into: &values)
            putText(person.phone, for: "phone", into: &values)
            putText(person.note, for: "note", into: &values)
            if let companyID = person.companyID?.trimmingCharacters(in: .whitespacesAndNewlines),
               !companyID.isEmpty {
                values["company"] = .reference(
                    id: companyID,
                    title: companyNames[companyID] ?? companyID
                )
            }
            values["hasAvatar"] = .bool(!(person.avatar ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            return AnalyticsRecord(id: person.id, values: values)
        }
    }

    // MARK: - Артефакты

    public static func artifactRecords(
        _ artifacts: ArtifactsMap,
        calendar: Calendar = .current
    ) -> [AnalyticsRecord] {
        artifacts.entries.values
            .sorted { $0.id < $1.id }
            .map { record in
                var values: [String: AnalyticsValue] = [:]

                values["id"] = .text(record.id)
                if !record.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    values["title"] = .text(record.title)
                }
                putText(record.kind, for: "kind", into: &values)
                if let size = record.size {
                    values["size"] = .number(Double(size))
                }
                values["added"] = .date(
                    AnalyticsDate(date: Date(timeIntervalSince1970: record.added), calendar: calendar)
                )
                if let modified = record.modified {
                    values["modified"] = .date(
                        AnalyticsDate(date: Date(timeIntervalSince1970: modified), calendar: calendar)
                    )
                }

                return AnalyticsRecord(id: record.id, values: values)
            }
    }

    // MARK: - Календарь

    /// События уже загруженных дней календаря. Дни идут в порядке даты, повтор
    /// одного события в разных днях схлопывается по `AvedoEvent.id`.
    /// Ничего не загружает: пустой кэш дней даёт пустой набор.
    public static func calendarEventRecords(
        _ days: [Date: CalendarDay],
        calendar: Calendar = .current
    ) -> [AnalyticsRecord] {
        var seen = Set<String>()
        var events: [AvedoEvent] = []
        for day in days.keys.sorted() {
            for event in days[day]?.events ?? [] where seen.insert(event.id).inserted {
                events.append(event)
            }
        }
        return events.map { event in
            var values: [String: AnalyticsValue] = [:]

            values["id"] = .text(event.id)
            putText(event.title, for: "title", into: &values)
            let calendarID = event.calendarID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !calendarID.isEmpty {
                let calendarTitle = event.calendarTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                values["calendar"] = .reference(
                    id: calendarID,
                    title: calendarTitle.isEmpty ? calendarID : calendarTitle
                )
            }
            values["starts"] = .date(AnalyticsDate(date: event.starts, calendar: calendar))
            values["ends"] = .date(AnalyticsDate(date: event.ends, calendar: calendar))
            values["allDay"] = .bool(event.allDay)
            // Часы считаются только у встреч со временем: у события «весь день»
            // длительность не отражает занятость, поэтому значение пустое.
            if !event.allDay, let hours = eventHours(event) {
                values["hours"] = .number(hours)
            }

            return AnalyticsRecord(id: event.id, values: values)
        }
    }

    static func eventHours(_ event: AvedoEvent) -> Double? {
        let seconds = event.ends.timeIntervalSince(event.starts)
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds / 3600
    }

    // MARK: - Напоминания

    /// Напоминания из последнего прочитанного списка «Avedo»: название, заметка,
    /// выполнение, нормализованный приоритет и срок (только дата). Записей без
    /// идентификатора и повторов по идентификатору нет. Без срока поле пустое:
    /// это «неизвестно», а не сегодняшний день.
    public static func reminderRecords(
        _ snapshot: RemindersListSnapshot?,
        calendar: Calendar = .current
    ) -> [AnalyticsRecord] {
        guard let snapshot else { return [] }
        var seen = Set<String>()
        var records: [AnalyticsRecord] = []
        records.reserveCapacity(snapshot.reminders.count)
        for reminder in snapshot.reminders {
            let identifier = reminder.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !identifier.isEmpty, seen.insert(identifier).inserted else { continue }

            var values: [String: AnalyticsValue] = [:]
            values["id"] = .text(identifier)
            putText(reminder.title, for: "title", into: &values)
            putText(reminder.notes, for: "notes", into: &values)
            values["completed"] = .bool(reminder.completed)
            let priority = RemindersPriority.normalized(reminder.priority)
            values["priority"] = .reference(
                id: "\(priority)",
                title: AnalyticsCatalog.reminderPriorityTitle(priority)
            )
            if let due = reminder.due {
                values["due"] = .date(AnalyticsDate(date: due, calendar: calendar))
            }

            records.append(AnalyticsRecord(id: identifier, values: values))
        }
        return records
    }

    // MARK: - Почта

    /// Письма из локального индекса: тема, отправитель, дата, ящик, аккаунт,
    /// снимок флагов «прочитано»/«помечено» и число вложений. Записей с пустым
    /// ключом нет, порядок — сначала новые. Ничего не загружает.
    ///
    /// У записей старого формата флагов и вложений нет: в фактах этих полей тоже нет,
    /// а не ложные нули. Статистика читает только уже записанный снимок.
    public static func mailRecords(
        _ index: [String: MailIndexEntry],
        calendar: Calendar = .current
    ) -> [AnalyticsRecord] {
        index
            .map { (id: $0.key.trimmingCharacters(in: .whitespacesAndNewlines), entry: $0.value) }
            .filter { !$0.id.isEmpty }
            .sorted { lhs, rhs in
                if lhs.entry.received != rhs.entry.received {
                    return lhs.entry.received > rhs.entry.received
                }
                return lhs.id < rhs.id
            }
            .map { item in
                let entry = item.entry
                var values: [String: AnalyticsValue] = [:]

                values["id"] = .text(item.id)
                putText(entry.subject, for: "subject", into: &values)
                putText(entry.sender, for: "sender", into: &values)
                if let received = analyticsDate(epochSeconds: entry.received, calendar: calendar) {
                    values["received"] = .date(received)
                }
                // Ящик в индексе — `аккаунт\u{1}имя`. Синтетическая папка
                // «Непрочитанные» в факты не попадает: у неё нет реального ящика.
                if let box = MailLetterLinks.realMailbox(entry.mailboxID) {
                    let name = box.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let account = box.account.trimmingCharacters(in: .whitespacesAndNewlines)
                    values["mailbox"] = .reference(
                        id: entry.mailboxID,
                        title: name.isEmpty ? account : name
                    )
                    putText(account, for: "account", into: &values)
                }
                // Флаги и вложения записаны при индексации или открытии письма.
                // У старых записей их нет — это «неизвестно», а не «ложь» или ноль.
                if let read = entry.read {
                    values["read"] = .bool(read)
                }
                if let flagged = entry.flagged {
                    values["flagged"] = .bool(flagged)
                }
                if let attachments = entry.attachmentCount, attachments >= 0 {
                    values["attachments"] = .number(Double(attachments))
                }

                return AnalyticsRecord(id: item.id, values: values)
            }
    }

    // MARK: - Заметки

    /// Заметки из локального индекса: заголовок, папка, аккаунт, даты,
    /// число вложений и защита. Записей с пустым ключом нет, порядок — сначала изменённые.
    /// Вложений, которых индекс не знает (старые записи), в фактах нет.
    public static func noteRecords(
        _ index: [String: NotesIndexEntry],
        calendar: Calendar = .current
    ) -> [AnalyticsRecord] {
        index
            .map { (id: $0.key.trimmingCharacters(in: .whitespacesAndNewlines), entry: $0.value) }
            .filter { !$0.id.isEmpty }
            .sorted { lhs, rhs in
                if lhs.entry.modified != rhs.entry.modified {
                    return lhs.entry.modified > rhs.entry.modified
                }
                return lhs.id < rhs.id
            }
            .map { item in
                let entry = item.entry
                var values: [String: AnalyticsValue] = [:]

                values["id"] = .text(item.id)
                putText(entry.title, for: "title", into: &values)

                let folderID = entry.folderID.trimmingCharacters(in: .whitespacesAndNewlines)
                let folderName = entry.folderName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !folderID.isEmpty || !folderName.isEmpty {
                    values["folder"] = .reference(
                        id: folderID.isEmpty ? folderName : folderID,
                        title: folderName.isEmpty ? folderID : folderName
                    )
                }

                putText(entry.account, for: "account", into: &values)
                if let created = analyticsDate(epochSeconds: entry.created, calendar: calendar) {
                    values["created"] = .date(created)
                }
                if let modified = analyticsDate(epochSeconds: entry.modified, calendar: calendar) {
                    values["modified"] = .date(modified)
                }
                if let attachments = entry.attachments, attachments >= 0 {
                    values["attachments"] = .number(Double(attachments))
                }
                values["protected"] = .bool(entry.protected)

                return AnalyticsRecord(id: item.id, values: values)
            }
    }

    /// Дата индекса из секунд Unix. Ноль и мусор означают «дата неизвестна». 
    static func analyticsDate(epochSeconds: Double, calendar: Calendar) -> AnalyticsDate? {
        guard epochSeconds.isFinite, epochSeconds > 0 else { return nil }
        return AnalyticsDate(date: Date(timeIntervalSince1970: epochSeconds), calendar: calendar)
    }

    private static func putText(
        _ raw: String?,
        for key: String,
        into values: inout [String: AnalyticsValue]
    ) {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return
        }
        values[key] = .text(text)
    }
}

// MARK: - Модель

extension AvedoModel {
    /// Факты по всем локальным источникам. Кэш обновляется по версиям данных:
    /// карточки, контакты, компании, проекты и токены источников — поля задач,
    /// реестр артефактов, уже загруженные дни календаря, снимок напоминаний,
    /// локальные индексы почты и заметок.
    /// Токены увеличиваются при любом присвоении источника, поэтому изменение
    /// не теряется даже при прямой записи; значения источников при чтении не
    /// сравниваются.
    /// Загрузок не запускает: календарь, напоминания, почта и заметки берутся
    /// из уже прочитанных данных, а пустой индекс даёт пустой набор.
    public var analyticsFacts: AnalyticsFacts {
        let version = analyticsFactsVersion
        if let cache = analyticsFactsCache, cache.version == version {
            return cache.facts
        }
        AvedoPerf.mark("analytics.facts.begin")
        let facts = analyticsFactsInputs().build()
        AvedoPerf.mark("analytics.facts.end tasks=\(facts.tasks.count)")
        analyticsFactsBuilds += 1
        analyticsFactsCache = AnalyticsFactsCache(version: version, facts: facts)
        return facts
    }

    /// Заранее собирает факты аналитики в фоне после первого экрана, чтобы первый
    /// вход в «Статистику» не ждал построения по всем источникам.
    public func prefetchAnalytics() {
        let version = analyticsFactsVersion
        if let cache = analyticsFactsCache, cache.version == version { return }
        let inputs = analyticsFactsInputs()
        Task.detached(priority: .utility) { [weak self] in
            let facts = inputs.build()
            await MainActor.run { [weak self] in
                guard let self, self.analyticsFactsVersion == version else { return }
                if let cache = self.analyticsFactsCache, cache.version == version { return }
                self.analyticsFactsBuilds += 1
                self.analyticsFactsCache = AnalyticsFactsCache(version: version, facts: facts)
                AvedoPerf.mark("analytics.facts.prefetched")
            }
        }
    }

    private func analyticsFactsInputs() -> AnalyticsFactsInputs {
        AnalyticsFactsInputs(
            cards: cards,
            projects: contracts,
            companies: companies,
            people: people,
            artifacts: artifactsMap,
            taskFields: taskFields,
            calendarDays: calendarDays,
            reminders: remindersSnapshot,
            mailIndex: mailIndexEntries,
            notesIndex: notesIndexEntries
        )
    }

    public func analyticsRecords(for source: String) -> [AnalyticsRecord] {
        analyticsFacts.records(for: source) ?? []
    }

    /// Реестр источников с пользовательскими полями задач текущего стола.
    public var analyticsSources: [AnalyticsSourceDescriptor] {
        AnalyticsCatalog.sources(taskFields: taskFields)
    }

    /// Отчёт по текущим данным. Пустой источник или неизвестное поле дают
    /// пустой результат с состоянием, а не падение.
    public func analyticsTable(
        for report: AnalyticsReport,
        limit: Int? = nil,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> AnalyticsTable {
        AvedoPerf.mark("analytics.table.begin \(report.id)")
        let table = AnalyticsEngine.evaluate(
            report: report,
            facts: analyticsFacts,
            taskFields: taskFields,
            limit: limit,
            calendar: calendar,
            now: now
        )
        AvedoPerf.mark("analytics.table.end rows=\(table.rows.count)")
        return table
    }

    /// Число строк отчёта для списка. Считается один раз на версию фактов,
    /// конфигурацию отчёта и текущий день: список не пересчитывает таблицу
    /// при каждой перерисовке. Периоды в условиях зависят от дня, поэтому
    /// смена дня сбрасывает значение.
    public func analyticsRowCount(
        for report: AnalyticsReport,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> Int {
        let version = analyticsFactsVersion
        let day = calendar.startOfDay(for: now)
        if let entry = analyticsRowCountCache[report.id],
           entry.version == version,
           entry.report == report,
           entry.day == day {
            return entry.rows
        }
        let rows = AnalyticsEngine.rowCount(
            report: report,
            facts: analyticsFacts,
            taskFields: taskFields,
            calendar: calendar,
            now: now
        )
        analyticsRowCountBuilds += 1
        analyticsRowCountCache[report.id] = AnalyticsRowCountCacheEntry(
            version: version,
            report: report,
            day: day,
            rows: rows
        )
        return rows
    }

    // MARK: - Отчёты

    public func analyticsReport(_ id: String?) -> AnalyticsReport? {
        guard let id else { return nil }
        return analyticsReports.first { $0.id == id }
    }

    /// Активный отчёт; `nil` — раздел показывает список.
    public var analyticsSelectedReport: AnalyticsReport? {
        analyticsReport(analyticsSelectedReportID)
    }

    public func analyticsFields(for source: String) -> [AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fields(for: source, taskFields: taskFields)
    }

    public func analyticsFieldMap(for source: String) -> [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: source, taskFields: taskFields)
    }

    /// Название источника; неизвестный источник показывается своим id.
    public func analyticsSourceTitle(_ id: String) -> String {
        analyticsSources.first { $0.id == id }?.title ?? id
    }

    public func analyticsDefaultColumns(for source: String) -> [String] {
        AnalyticsReportDraft.defaultColumns(analyticsFields(for: source))
    }

    /// Новый отчёт с тремя колонками источника. Открывается сразу.
    @discardableResult
    public func createAnalyticsReport(
        source: String = AnalyticsSourceID.tasks,
        title: String? = nil
    ) -> AnalyticsReport {
        let report = AnalyticsReport(
            id: nextID(prefix: "report", taken: Set(analyticsReports.map(\.id))),
            title: title ?? deskLocalized("Новый отчёт"),
            source: source,
            columns: analyticsDefaultColumns(for: source)
        )
        var saved = report
        saved.modified = Date().timeIntervalSince1970
        analyticsReports.append(saved)
        analyticsSelectedReportID = saved.id
        persistAnalytics()
        return saved
    }

    /// Изменение отчёта. Время изменения ставится моделью, не редактором.
    public func updateAnalyticsReport(_ report: AnalyticsReport, undoKey: String? = nil) {
        guard let index = analyticsReports.firstIndex(where: { $0.id == report.id }) else { return }
        var next = report
        next.modified = Date().timeIntervalSince1970
        analyticsReports[index] = next
        persistAnalytics()
    }

    @discardableResult
    public func duplicateAnalyticsReport(_ id: String) -> AnalyticsReport? {
        guard var copy = analyticsReport(id) else { return nil }
        copy.id = nextID(prefix: "report", taken: Set(analyticsReports.map(\.id)))
        copy.title = String(format: deskLocalized("Копия: %@"), copy.title)
        copy.modified = Date().timeIntervalSince1970
        analyticsReports.append(copy)
        analyticsSelectedReportID = copy.id
        persistAnalytics()
        return copy
    }

    public func deleteAnalyticsReport(_ id: String) {
        guard analyticsReports.contains(where: { $0.id == id }) else { return }
        analyticsReports.removeAll { $0.id == id }
        analyticsRowCountCache.removeValue(forKey: id)
        if analyticsSelectedReportID == id {
            analyticsSelectedReportID = nil
        }
        persistAnalytics()
    }

    /// Активный отчёт. Неизвестный id снимает выбор.
    public func selectAnalyticsReport(_ id: String?) {
        let next = analyticsReport(id)?.id
        guard next != analyticsSelectedReportID else { return }
        analyticsSelectedReportID = next
        persistAnalytics()
    }

    // MARK: - Диаграммы

    public func analyticsChart(_ id: String?) -> AnalyticsChart? {
        guard let id else { return nil }
        return analyticsCharts.first { $0.id == id }
    }

    /// Диаграммы отчёта в порядке сохранения.
    public func analyticsCharts(forReport reportID: String) -> [AnalyticsChart] {
        analyticsCharts.filter { $0.report == reportID }
    }

    /// Новая диаграмма отчёта: группировка — первая колонка отчёта,
    /// значение — количество, лимит — по типу. В файл не пишется:
    /// диаграмма сохраняется через `saveAnalyticsChart`.
    public func createAnalyticsChart(
        reportID: String,
        kind: AnalyticsChartKind = .bars
    ) -> AnalyticsChart? {
        guard let report = analyticsReport(reportID) else { return nil }
        let columns = analyticsFieldMap(for: report.source)
        let groupBy = report.columns.first { columns[$0] != nil }
        return AnalyticsChart(
            id: nextID(prefix: "chart", taken: Set(analyticsCharts.map(\.id))),
            title: deskLocalized("Новая диаграмма"),
            report: reportID,
            kind: kind,
            groupBy: kind.needsGroupBy ? groupBy : nil,
            measure: .count,
            sort: .value,
            limit: kind.defaultLimit
        )
    }

    /// Сохраняет диаграмму: новую добавляет, существующую заменяет.
    /// Отчёты и данные не меняются.
    public func saveAnalyticsChart(_ chart: AnalyticsChart, undoKey: String? = nil) {
        if let index = analyticsCharts.firstIndex(where: { $0.id == chart.id }) {
            analyticsCharts[index] = chart
        } else {
            analyticsCharts.append(chart)
        }
        persistAnalytics()
    }

    public func deleteAnalyticsChart(_ id: String) {
        guard analyticsCharts.contains(where: { $0.id == id }) else { return }
        analyticsCharts.removeAll { $0.id == id }
        persistAnalytics()
    }

    /// Вычисленная диаграмма по текущему отчёту. Удалённый отчёт даёт
    /// «Нет отчёта.», удалённое поле — «Нет поля.», пустая выборка — «Нет данных.».
    public func analyticsChartResult(for chart: AnalyticsChart) -> AnalyticsChartResult {
        let report = analyticsReport(chart.report)
        let records = report.flatMap { analyticsFacts.records(for: $0.source) } ?? []
        let fields = report.map { analyticsFieldMap(for: $0.source) } ?? [:]
        return AnalyticsEngine.chart(
            chart,
            report: report,
            records: records,
            fields: fields
        )
    }

    // MARK: - Дашборды

    public func analyticsDashboard(_ id: String?) -> AnalyticsDashboard? {
        guard let id else { return nil }
        return analyticsDashboards.first { $0.id == id }
    }

    /// Активный дашборд; `nil` — раздел показывает список дашбордов.
    public var analyticsSelectedDashboard: AnalyticsDashboard? {
        analyticsDashboard(analyticsSelectedDashboardID)
    }

    public func analyticsWidgets(inDashboard id: String) -> [AnalyticsWidget] {
        analyticsDashboard(id)?.widgets ?? []
    }

    public func analyticsWidget(_ widgetID: String, inDashboard dashboardID: String) -> AnalyticsWidget? {
        analyticsWidgets(inDashboard: dashboardID).first { $0.id == widgetID }
    }

    /// Есть ли отчёт или диаграмма, на которую может смотреть виджет.
    public func analyticsWidgetSourceExists(_ source: AnalyticsWidgetSource) -> Bool {
        switch source.kind {
        case .report: analyticsReport(source.id) != nil
        case .chart: analyticsChart(source.id) != nil
        }
    }

    /// Новый дашборд открывается сразу.
    @discardableResult
    public func createAnalyticsDashboard(title: String? = nil) -> AnalyticsDashboard {
        let dashboard = AnalyticsDashboard(
            id: nextID(prefix: "dashboard", taken: Set(analyticsDashboards.map(\.id))),
            title: title ?? deskLocalized("Новый дашборд")
        )
        analyticsDashboards.append(dashboard)
        analyticsSelectedDashboardID = dashboard.id
        persistAnalytics()
        return dashboard
    }

    /// Изменение дашборда: название, виджеты и ключи будущих версий.
    public func updateAnalyticsDashboard(_ dashboard: AnalyticsDashboard, undoKey: String? = nil) {
        guard let index = analyticsDashboards.firstIndex(where: { $0.id == dashboard.id }) else { return }
        analyticsDashboards[index] = dashboard
        persistAnalytics()
    }

    @discardableResult
    public func duplicateAnalyticsDashboard(_ id: String) -> AnalyticsDashboard? {
        guard var copy = analyticsDashboard(id) else { return nil }
        copy.id = nextID(prefix: "dashboard", taken: Set(analyticsDashboards.map(\.id)))
        copy.title = String(format: deskLocalized("Копия: %@"), copy.title)
        var taken = Set(analyticsDashboards.flatMap { $0.widgets.map(\.id) })
        copy.widgets = copy.widgets.map { widget in
            var duplicated = widget
            duplicated.id = nextID(prefix: "widget", taken: taken)
            taken.insert(duplicated.id)
            return duplicated
        }
        analyticsDashboards.append(copy)
        analyticsSelectedDashboardID = copy.id
        persistAnalytics()
        return copy
    }

    public func deleteAnalyticsDashboard(_ id: String) {
        guard analyticsDashboards.contains(where: { $0.id == id }) else { return }
        analyticsDashboards.removeAll { $0.id == id }
        if analyticsSelectedDashboardID == id {
            analyticsSelectedDashboardID = nil
        }
        persistAnalytics()
    }

    /// Активный дашборд. Неизвестный id снимает выбор.
    public func selectAnalyticsDashboard(_ id: String?) {
        let next = analyticsDashboard(id)?.id
        guard next != analyticsSelectedDashboardID else { return }
        analyticsSelectedDashboardID = next
        persistAnalytics()
    }

    // MARK: - Виджеты

    func nextAnalyticsWidgetID() -> String {
        nextID(prefix: "widget", taken: Set(analyticsDashboards.flatMap { $0.widgets.map(\.id) }))
    }

    /// Виджет из существующего отчёта или диаграммы. Добавляется в конец.
    @discardableResult
    public func addAnalyticsWidget(
        _ source: AnalyticsWidgetSource,
        toDashboard dashboardID: String
    ) -> AnalyticsWidget? {
        guard let index = analyticsDashboards.firstIndex(where: { $0.id == dashboardID }),
              analyticsWidgetSourceExists(source) else {
            return nil
        }
        let widget = AnalyticsWidget(id: nextAnalyticsWidgetID(), source: source)
        analyticsDashboards[index].widgets.append(widget)
        persistAnalytics()
        return widget
    }

    /// Выбор из листа «Виджет»: без виджета добавляет новый, с виджетом меняет
    /// его источник. Несуществующий отчёт или диаграмма ничего не меняет.
    @discardableResult
    public func applyAnalyticsWidgetPick(
        _ source: AnalyticsWidgetSource,
        for widgetID: String?,
        inDashboard dashboardID: String
    ) -> AnalyticsWidget? {
        guard analyticsWidgetSourceExists(source) else { return nil }
        if let widgetID {
            setAnalyticsWidgetSource(source, for: widgetID, inDashboard: dashboardID)
            return analyticsWidget(widgetID, inDashboard: dashboardID)
        }
        return addAnalyticsWidget(source, toDashboard: dashboardID)
    }

    public func updateAnalyticsWidget(
        _ widget: AnalyticsWidget,
        inDashboard dashboardID: String,
        undoKey: String? = nil
    ) {
        guard let dashboardIndex = analyticsDashboards.firstIndex(where: { $0.id == dashboardID }),
              let widgetIndex = analyticsDashboards[dashboardIndex].widgets.firstIndex(where: { $0.id == widget.id })
        else { return }
        analyticsDashboards[dashboardIndex].widgets[widgetIndex] = widget
        persistAnalytics()
    }

    /// Смена источника виджета: отчёт или диаграмма задаются ссылкой.
    public func setAnalyticsWidgetSource(
        _ source: AnalyticsWidgetSource,
        for widgetID: String,
        inDashboard dashboardID: String
    ) {
        guard analyticsWidgetSourceExists(source),
              var widget = analyticsWidget(widgetID, inDashboard: dashboardID),
              widget.source != source
        else { return }
        widget.source = source
        updateAnalyticsWidget(widget, inDashboard: dashboardID)
    }

    public func setAnalyticsWidgetSpan(
        _ span: AnalyticsWidgetSpan,
        for widgetID: String,
        inDashboard dashboardID: String
    ) {
        guard var widget = analyticsWidget(widgetID, inDashboard: dashboardID),
              widget.span != span else { return }
        widget.span = span
        updateAnalyticsWidget(widget, inDashboard: dashboardID)
    }

    public func setAnalyticsWidgetHeight(
        _ height: AnalyticsWidgetHeight,
        for widgetID: String,
        inDashboard dashboardID: String
    ) {
        guard var widget = analyticsWidget(widgetID, inDashboard: dashboardID),
              widget.height != height else { return }
        widget.height = height
        updateAnalyticsWidget(widget, inDashboard: dashboardID)
    }

    /// Копия виджета встаёт сразу за оригиналом.
    @discardableResult
    public func duplicateAnalyticsWidget(
        _ widgetID: String,
        inDashboard dashboardID: String
    ) -> AnalyticsWidget? {
        guard let dashboardIndex = analyticsDashboards.firstIndex(where: { $0.id == dashboardID }),
              let widgetIndex = analyticsDashboards[dashboardIndex].widgets.firstIndex(where: { $0.id == widgetID })
        else { return nil }
        var copy = analyticsDashboards[dashboardIndex].widgets[widgetIndex]
        copy.id = nextAnalyticsWidgetID()
        analyticsDashboards[dashboardIndex].widgets.insert(copy, at: widgetIndex + 1)
        persistAnalytics()
        return copy
    }

    public func deleteAnalyticsWidget(_ widgetID: String, inDashboard dashboardID: String) {
        guard let dashboardIndex = analyticsDashboards.firstIndex(where: { $0.id == dashboardID }),
              analyticsDashboards[dashboardIndex].widgets.contains(where: { $0.id == widgetID })
        else { return }
        analyticsDashboards[dashboardIndex].widgets.removeAll { $0.id == widgetID }
        persistAnalytics()
    }

    /// Сдвиг виджета в порядке дашборда. За границей списка ничего не меняет.
    @discardableResult
    public func moveAnalyticsWidget(
        _ widgetID: String,
        inDashboard dashboardID: String,
        by offset: Int
    ) -> Bool {
        guard offset != 0,
              let dashboardIndex = analyticsDashboards.firstIndex(where: { $0.id == dashboardID }),
              let widgetIndex = analyticsDashboards[dashboardIndex].widgets.firstIndex(where: { $0.id == widgetID })
        else { return false }
        let target = widgetIndex + offset
        guard target >= 0, target < analyticsDashboards[dashboardIndex].widgets.count else { return false }
        let widget = analyticsDashboards[dashboardIndex].widgets.remove(at: widgetIndex)
        analyticsDashboards[dashboardIndex].widgets.insert(widget, at: target)
        persistAnalytics()
        return true
    }

    /// Данные виджета по текущему отчёту или диаграмме. Удалённый источник —
    /// «Нет отчёта.», удалённое поле — «Нет поля.», пустая выборка — «Нет данных.».
    public func analyticsWidgetResult(for widget: AnalyticsWidget) -> AnalyticsWidgetResult {
        switch widget.source.kind {
        case .report:
            guard let report = analyticsReport(widget.source.id) else {
                return AnalyticsWidgetResult(
                    id: widget.id,
                    source: widget.source,
                    title: widget.source.title,
                    status: .noReport
                )
            }
            let table = analyticsTable(for: report)
            return AnalyticsWidgetResult(
                id: widget.id,
                source: widget.source,
                title: report.title.isEmpty ? widget.source.title : report.title,
                status: AnalyticsWidgetStatus.table(table),
                table: table
            )
        case .chart:
            guard let chart = analyticsChart(widget.source.id) else {
                return AnalyticsWidgetResult(
                    id: widget.id,
                    source: widget.source,
                    title: widget.source.title,
                    status: .noReport
                )
            }
            let result = analyticsChartResult(for: chart)
            return AnalyticsWidgetResult(
                id: widget.id,
                source: widget.source,
                title: result.title.isEmpty ? chart.kind.title : result.title,
                status: AnalyticsWidgetStatus(result.status),
                chart: result
            )
        }
    }

    // MARK: - Запись

    /// Пишет только `analytics.json`; задачи, справочники и undo не затрагиваются.
    func persistAnalytics() {
        guard let store else { return }
        var extras = analyticsExtras
        // Диаграммы и дашборды незнакомого формата сохраняются как есть, пока
        // пользователь не изменил их: после первой правки источник истины — модель.
        if !analyticsCharts.isEmpty {
            extras["charts"] = nil
        }
        if !analyticsDashboards.isEmpty {
            extras["dashboards"] = nil
        }
        let file = AnalyticsFile(
            version: AnalyticsFile.currentVersion,
            selectedReport: analyticsSelectedReportID,
            reports: analyticsReports,
            charts: analyticsCharts,
            selectedDashboard: analyticsSelectedDashboardID,
            dashboards: analyticsDashboards,
            extras: extras
        )
        do {
            try store.saveAnalytics(file)
            if storageNote != nil { storageNote = nil }
        } catch {
            storageNote = "Не записалось: \(error)"
        }
    }
}
