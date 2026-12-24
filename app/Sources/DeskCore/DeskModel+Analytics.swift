import Foundation

/// Кэш фактов: пересчитывается только при изменении данных стола.
struct AnalyticsFactsCache {
    let cardsVersion: Int
    let peopleVersion: Int
    let companiesVersion: Int
    let contractsVersion: Int
    let artifacts: ArtifactsMap
    let taskFields: [TaskFieldDefinition]
    let calendarDays: [Date: CalendarDay]
    let reminders: RemindersListSnapshot?
    let facts: AnalyticsFacts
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
        calendar: Calendar = .current
    ) -> AnalyticsFacts {
        AnalyticsFacts(
            tasks: taskRecords(cards, taskFields: taskFields),
            projects: projectRecords(projects, companies: companies, people: people),
            companies: companyRecords(companies, people: people, contracts: projects),
            people: personRecords(people, companies: companies),
            artifacts: artifactRecords(artifacts, calendar: calendar),
            calendarEvents: calendarEventRecords(calendarDays, calendar: calendar),
            reminders: reminderRecords(reminders)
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
    /// одного события в разных днях схлопывается по `DeskEvent.id`.
    /// Ничего не загружает: пустой кэш дней даёт пустой набор.
    public static func calendarEventRecords(
        _ days: [Date: CalendarDay],
        calendar: Calendar = .current
    ) -> [AnalyticsRecord] {
        var seen = Set<String>()
        var events: [DeskEvent] = []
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

    static func eventHours(_ event: DeskEvent) -> Double? {
        let seconds = event.ends.timeIntervalSince(event.starts)
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds / 3600
    }

    // MARK: - Напоминания

    /// Напоминания из последнего прочитанного списка «Avedo».
    /// Записей без идентификатора и повторов по идентификатору нет.
    /// Сроков и дат в модели напоминания нет, поэтому полей срока здесь тоже нет.
    public static func reminderRecords(_ snapshot: RemindersListSnapshot?) -> [AnalyticsRecord] {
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

            records.append(AnalyticsRecord(id: identifier, values: values))
        }
        return records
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

extension DeskModel {
    /// Факты по всем локальным источникам. Кэш обновляется по версиям данных:
    /// карточки, контакты, компании, проекты, реестр артефактов, поля задач,
    /// уже загруженные дни календаря и снимок напоминаний.
    /// Загрузок не запускает: календарь и напоминания берутся из уже прочитанных данных.
    public var analyticsFacts: AnalyticsFacts {
        if let cache = analyticsFactsCache,
           cache.cardsVersion == cardsVersion,
           cache.peopleVersion == peopleVersion,
           cache.companiesVersion == companiesVersion,
           cache.contractsVersion == contractsVersion,
           cache.artifacts == artifactsMap,
           cache.taskFields == taskFields,
           cache.calendarDays == calendarDays,
           cache.reminders == remindersSnapshot {
            return cache.facts
        }
        let facts = AnalyticsFactsBuilder.build(
            cards: cards,
            projects: contracts,
            companies: companies,
            people: people,
            artifacts: artifactsMap,
            taskFields: taskFields,
            calendarDays: calendarDays,
            reminders: remindersSnapshot
        )
        analyticsFactsBuilds += 1
        analyticsFactsCache = AnalyticsFactsCache(
            cardsVersion: cardsVersion,
            peopleVersion: peopleVersion,
            companiesVersion: companiesVersion,
            contractsVersion: contractsVersion,
            artifacts: artifactsMap,
            taskFields: taskFields,
            calendarDays: calendarDays,
            reminders: remindersSnapshot,
            facts: facts
        )
        return facts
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
        AnalyticsEngine.evaluate(
            report: report,
            facts: analyticsFacts,
            taskFields: taskFields,
            limit: limit,
            calendar: calendar,
            now: now
        )
    }
}
