import Foundation

/// Контакт из адресной книги нативного приложения «Контакты» в объёме переноса.
/// `identifier` — `CNContact.identifier`; для нового контакта пуст.
public struct AvedoContact: Equatable, Identifiable, Sendable {
    public var identifier: String
    public var name: String
    public var email: String
    public var phone: String
    /// Поле «Организация» контакта (CNContactOrganizationNameKey).
    public var organization: String

    public init(
        identifier: String = "",
        name: String,
        email: String = "",
        phone: String = "",
        organization: String = ""
    ) {
        self.identifier = identifier
        self.name = name
        self.email = email
        self.phone = phone
        self.organization = organization
    }

    public var id: String { identifier }
}

/// Снимок адресной книги «Контактов».
public struct ContactsSnapshot: Equatable, Sendable {
    public var contacts: [AvedoContact]

    public init(contacts: [AvedoContact]) {
        self.contacts = contacts
    }
}

/// Итог чтения адресной книги: данные, отказ в доступе или ошибка.
public enum ContactsLoadResult: Equatable, Sendable {
    case loaded(ContactsSnapshot)
    case denied
    case failed(String)
}

public enum ContactsAccessState: Equatable, Sendable {
    case notDetermined
    case granted
    case denied
}

/// Причина запуска синхронизации.
public enum ContactsSyncReason: Equatable, Sendable {
    case localChange
    case peopleSection
    case storeChanged
    case appActivated
    case fallbackTimer
    case manual
}

/// Одна запись маппинга человека Avedo на контакт «Контактов».
public struct ContactsMappingEntry: Codable, Equatable, Sendable {
    public var personID: String
    public var contactIdentifier: String
    public var lastSyncedName: String
    public var lastSyncedEmail: String
    public var lastSyncedPhone: String
    public var lastSyncedAt: Double
    public var lastSyncedOrganization: String

    public init(
        personID: String,
        contactIdentifier: String,
        lastSyncedName: String,
        lastSyncedEmail: String,
        lastSyncedPhone: String,
        lastSyncedAt: Double,
        lastSyncedOrganization: String = ""
    ) {
        self.personID = personID
        self.contactIdentifier = contactIdentifier
        self.lastSyncedName = lastSyncedName
        self.lastSyncedEmail = lastSyncedEmail
        self.lastSyncedPhone = lastSyncedPhone
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncedOrganization = lastSyncedOrganization
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        personID = try container.decodeIfPresent(String.self, forKey: .personID) ?? ""
        contactIdentifier = try container.decodeIfPresent(String.self, forKey: .contactIdentifier) ?? ""
        lastSyncedName = try container.decodeIfPresent(String.self, forKey: .lastSyncedName) ?? ""
        lastSyncedEmail = try container.decodeIfPresent(String.self, forKey: .lastSyncedEmail) ?? ""
        lastSyncedPhone = try container.decodeIfPresent(String.self, forKey: .lastSyncedPhone) ?? ""
        lastSyncedAt = try container.decodeIfPresent(Double.self, forKey: .lastSyncedAt) ?? 0
        lastSyncedOrganization = try container.decodeIfPresent(String.self, forKey: .lastSyncedOrganization) ?? ""
    }
}

/// Локальный маппинг людей Avedo на контакты адресной книги
/// (Application Support/Avedo/contacts-map.json).
public struct ContactsMapping: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let fileName = "contacts-map.json"

    public var version: Int
    public var entries: [String: ContactsMappingEntry]

    public init(
        version: Int = ContactsMapping.currentVersion,
        entries: [String: ContactsMappingEntry] = [:]
    ) {
        self.version = version
        self.entries = entries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        entries = try container.decodeIfPresent([String: ContactsMappingEntry].self, forKey: .entries) ?? [:]
    }

    public var isEmpty: Bool {
        entries.isEmpty
    }

    public func entry(forContact identifier: String) -> ContactsMappingEntry? {
        guard !identifier.isEmpty else { return nil }
        return entries.values.first { $0.contactIdentifier == identifier }
    }

    public mutating func upsert(_ entry: ContactsMappingEntry) {
        entries[entry.personID] = entry
    }

    public mutating func remove(personID: String) {
        entries.removeValue(forKey: personID)
    }

    /// Убирает записи без человека или контакта и дубли контактов.
    public func normalized() -> ContactsMapping {
        var result = self
        result.version = Self.currentVersion
        var seenContacts = Set<String>()
        var clean: [String: ContactsMappingEntry] = [:]
        for key in entries.keys.sorted() {
            guard var entry = entries[key] else { continue }
            entry.personID = key
            guard !entry.personID.isEmpty, !entry.contactIdentifier.isEmpty else { continue }
            guard seenContacts.insert(entry.contactIdentifier).inserted else { continue }
            clean[entry.personID] = entry
        }
        result.entries = clean
        return result
    }

    /// Загрузка маппинга. Отсутствующий, битый или более новый файл — пустой маппинг.
    public static func load(from url: URL?) -> ContactsMapping {
        guard let url,
              let data = try? Data(contentsOf: url),
              !data.isEmpty,
              let decoded = try? JSONDecoder().decode(ContactsMapping.self, from: data) else {
            return ContactsMapping()
        }
        guard decoded.version <= currentVersion else { return ContactsMapping() }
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

/// Изменение локальных полей человека по данным контакта.
public struct ContactsPersonChange: Equatable, Sendable {
    public var personID: String
    public var name: String?
    public var email: String?
    public var phone: String?
    /// Название организации из контакта: пустая строка снимает компанию.
    public var organization: String?

    public init(
        personID: String,
        name: String? = nil,
        email: String? = nil,
        phone: String? = nil,
        organization: String? = nil
    ) {
        self.personID = personID
        self.name = name
        self.email = email
        self.phone = phone
        self.organization = organization
    }

    public var hasChanges: Bool {
        name != nil || email != nil || phone != nil || organization != nil
    }
}

/// Новый человек, созданный из контакта «Контактов».
public struct ContactsNewPerson: Equatable, Sendable {
    public var person: Person
    public var entry: ContactsMappingEntry
    /// Название организации контакта; компания создаётся или находится в модели.
    public var organization: String

    public init(person: Person, entry: ContactsMappingEntry, organization: String = "") {
        self.person = person
        self.entry = entry
        self.organization = organization
    }
}

/// Действие плана синхронизации.
public enum ContactsAction: Equatable, Sendable {
    case applyToPerson(ContactsPersonChange)
    case updateContact(personID: String, contact: AvedoContact)
    case createContact(personID: String, contact: AvedoContact, isRecreate: Bool)
    case removeContact(personID: String, identifier: String)
    case createPerson(ContactsNewPerson)
}

public struct ContactsConflict: Equatable, Sendable {
    public var personID: String
    public var field: String
    public var deskValue: String
    public var contactValue: String

    public init(personID: String, field: String, deskValue: String, contactValue: String) {
        self.personID = personID
        self.field = field
        self.deskValue = deskValue
        self.contactValue = contactValue
    }
}

public struct ContactsSyncPlan: Equatable, Sendable {
    public var actions: [ContactsAction]
    /// Желаемые записи маппинга по personID. Для createContact contactIdentifier пуст
    /// и заполняется моделью по идентификатору созданного контакта.
    public var entries: [String: ContactsMappingEntry]
    /// Записи маппинга, которые надо убрать (человек удалён в Avedo).
    public var dropPersonIDs: Set<String>
    public var conflicts: [ContactsConflict]

    public init(
        actions: [ContactsAction],
        entries: [String: ContactsMappingEntry],
        dropPersonIDs: Set<String>,
        conflicts: [ContactsConflict]
    ) {
        self.actions = actions
        self.entries = entries
        self.dropPersonIDs = dropPersonIDs
        self.conflicts = conflicts
    }

    public var isEmpty: Bool {
        actions.isEmpty
    }
}

public struct ContactsSyncOutcome: Equatable, Sendable {
    public var createdContacts: Int
    public var recreatedContacts: Int
    public var updatedContacts: Int
    public var removedContacts: Int
    public var createdPeople: Int
    public var updatedPeople: Int
    public var createdCompanies: Int
    public var conflicts: Int
    public var failures: Int

    public init(
        createdContacts: Int = 0,
        recreatedContacts: Int = 0,
        updatedContacts: Int = 0,
        removedContacts: Int = 0,
        createdPeople: Int = 0,
        updatedPeople: Int = 0,
        createdCompanies: Int = 0,
        conflicts: Int = 0,
        failures: Int = 0
    ) {
        self.createdContacts = createdContacts
        self.recreatedContacts = recreatedContacts
        self.updatedContacts = updatedContacts
        self.removedContacts = removedContacts
        self.createdPeople = createdPeople
        self.updatedPeople = updatedPeople
        self.createdCompanies = createdCompanies
        self.conflicts = conflicts
        self.failures = failures
    }

    public var isEmpty: Bool {
        createdContacts == 0
            && recreatedContacts == 0
            && updatedContacts == 0
            && removedContacts == 0
            && createdPeople == 0
            && updatedPeople == 0
            && createdCompanies == 0
            && conflicts == 0
            && failures == 0
    }

    public var summary: String {
        var parts: [String] = []
        if createdContacts > 0 { parts.append("создано контактов: \(createdContacts)") }
        if recreatedContacts > 0 { parts.append("восстановлено контактов: \(recreatedContacts)") }
        if updatedContacts > 0 { parts.append("обновлено контактов: \(updatedContacts)") }
        if removedContacts > 0 { parts.append("удалено контактов: \(removedContacts)") }
        if createdPeople > 0 { parts.append("создано людей: \(createdPeople)") }
        if updatedPeople > 0 { parts.append("обновлено людей: \(updatedPeople)") }
        if createdCompanies > 0 { parts.append("создано компаний: \(createdCompanies)") }
        if conflicts > 0 { parts.append("спорных полей: \(conflicts), побеждает Avedo") }
        if failures > 0 { parts.append("ошибок записи: \(failures)") }
        if parts.isEmpty { return "Всё уже синхронизировано." }
        return "Синхронизация: " + parts.joined(separator: ", ") + "."
    }
}

public enum ContactsStatus: Equatable, Sendable {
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

/// Чистый планировщик двусторонней синхронизации людей Avedo
/// с адресной книгой «Контактов».
public enum ContactsSync {
    private enum Decision: Equatable {
        case same
        case write
        case apply
        case conflict
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedEmail(_ value: String) -> String {
        trimmed(value).lowercased()
    }

    private static func decide(base: String, desk: String, contact: String, email: Bool = false) -> Decision {
        let b = email ? normalizedEmail(base) : trimmed(base)
        let d = email ? normalizedEmail(desk) : trimmed(desk)
        let c = email ? normalizedEmail(contact) : trimmed(contact)
        if d == c { return .same }
        if d == b { return .apply }
        if c == b { return .write }
        return .conflict
    }

    /// Строит план операций и новый маппинг.
    /// Avedo — канон существования: удалённый человек удаляет связанный контакт;
    /// пропавший контакт пересоздаётся; новый контакт в адресной книге создаёт
    /// человека с типом `.other`; конфликт решается в пользу Avedo.
    public static func plan(
        people: [Person],
        companies: [Company],
        mapping: ContactsMapping,
        snapshot: ContactsSnapshot,
        now: Date = Date(),
        newPersonID: (Set<String>) -> String
    ) -> ContactsSyncPlan {
        let stamp = now.timeIntervalSince1970
        var actions: [ContactsAction] = []
        var entries: [String: ContactsMappingEntry] = [:]
        var dropPersonIDs: Set<String> = []
        var conflicts: [ContactsConflict] = []

        var companyNameByID: [String: String] = [:]
        for company in companies where companyNameByID[company.id] == nil {
            companyNameByID[company.id] = company.name
        }

        var contactByID: [String: AvedoContact] = [:]
        for contact in snapshot.contacts where !contact.identifier.isEmpty {
            if contactByID[contact.identifier] == nil {
                contactByID[contact.identifier] = contact
            }
        }
        let claimedContactIDs = Set(mapping.entries.values.map(\.contactIdentifier).filter { !$0.isEmpty })
        let personIDs = Set(people.map(\.id))
        var takenPersonIDs = personIDs

        for person in people.sorted(by: { $0.id < $1.id }) {
            let deskName = trimmed(person.name)
            let deskEmail = trimmed(person.email ?? "")
            let deskPhone = trimmed(person.phone ?? "")
            let deskOrganization = person.companyID.flatMap { companyNameByID[$0] } ?? ""

            guard let entry = mapping.entries[person.id] else {
                let outgoing = AvedoContact(
                    identifier: "",
                    name: deskName,
                    email: deskEmail,
                    phone: deskPhone,
                    organization: deskOrganization
                )
                actions.append(.createContact(personID: person.id, contact: outgoing, isRecreate: false))
                entries[person.id] = ContactsMappingEntry(
                    personID: person.id,
                    contactIdentifier: "",
                    lastSyncedName: deskName,
                    lastSyncedEmail: deskEmail,
                    lastSyncedPhone: deskPhone,
                    lastSyncedAt: stamp,
                    lastSyncedOrganization: deskOrganization
                )
                continue
            }

            guard let contact = contactByID[entry.contactIdentifier] else {
                let outgoing = AvedoContact(
                    identifier: "",
                    name: deskName,
                    email: deskEmail,
                    phone: deskPhone,
                    organization: deskOrganization
                )
                actions.append(.createContact(personID: person.id, contact: outgoing, isRecreate: true))
                entries[person.id] = ContactsMappingEntry(
                    personID: person.id,
                    contactIdentifier: "",
                    lastSyncedName: deskName,
                    lastSyncedEmail: deskEmail,
                    lastSyncedPhone: deskPhone,
                    lastSyncedAt: stamp,
                    lastSyncedOrganization: deskOrganization
                )
                continue
            }

            let contactName = trimmed(contact.name)
            let contactEmail = trimmed(contact.email)
            let contactPhone = trimmed(contact.phone)
            let contactOrganization = trimmed(contact.organization)

            let nameDecision = decide(base: entry.lastSyncedName, desk: deskName, contact: contactName)
            let emailDecision = decide(base: entry.lastSyncedEmail, desk: deskEmail, contact: contactEmail, email: true)
            let phoneDecision = decide(base: entry.lastSyncedPhone, desk: deskPhone, contact: contactPhone)
            // Организация сравнивается без учёта регистра: иначе «АО ДиМ» и «АО ДИМ»
            // считались бы разными и контакт перезаписывался бы каждый проход.
            let organizationDecision = decide(
                base: entry.lastSyncedOrganization,
                desk: deskOrganization,
                contact: contactOrganization,
                email: true
            )

            if nameDecision == .conflict {
                conflicts.append(ContactsConflict(personID: person.id, field: "name", deskValue: deskName, contactValue: contactName))
            }
            if emailDecision == .conflict {
                conflicts.append(ContactsConflict(personID: person.id, field: "email", deskValue: deskEmail, contactValue: contactEmail))
            }
            if phoneDecision == .conflict {
                conflicts.append(ContactsConflict(personID: person.id, field: "phone", deskValue: deskPhone, contactValue: contactPhone))
            }
            if organizationDecision == .conflict {
                conflicts.append(ContactsConflict(personID: person.id, field: "organization", deskValue: deskOrganization, contactValue: contactOrganization))
            }

            var change = ContactsPersonChange(personID: person.id)
            if nameDecision == .apply { change.name = contactName }
            if emailDecision == .apply { change.email = contactEmail }
            if phoneDecision == .apply { change.phone = contactPhone }
            if organizationDecision == .apply { change.organization = contactOrganization }
            if change.hasChanges {
                actions.append(.applyToPerson(change))
            }

            let finalName = nameDecision == .apply ? contactName : deskName
            let finalEmail = emailDecision == .apply ? contactEmail : deskEmail
            let finalPhone = phoneDecision == .apply ? contactPhone : deskPhone
            let finalOrganization = organizationDecision == .apply ? contactOrganization : deskOrganization
            let finalContact = AvedoContact(
                identifier: contact.identifier,
                name: finalName,
                email: finalEmail,
                phone: finalPhone,
                organization: finalOrganization
            )
            if decide(base: contactName, desk: finalName, contact: contactName) == .write
                || decide(base: contactEmail, desk: finalEmail, contact: contactEmail, email: true) == .write
                || decide(base: contactPhone, desk: finalPhone, contact: contactPhone) == .write
                || decide(base: contactOrganization, desk: finalOrganization, contact: contactOrganization, email: true) == .write {
                actions.append(.updateContact(personID: person.id, contact: finalContact))
            }
            entries[person.id] = ContactsMappingEntry(
                personID: person.id,
                contactIdentifier: contact.identifier,
                lastSyncedName: finalName,
                lastSyncedEmail: finalEmail,
                lastSyncedPhone: finalPhone,
                lastSyncedAt: stamp,
                lastSyncedOrganization: finalOrganization
            )
        }

        for contact in snapshot.contacts.sorted(by: { $0.identifier < $1.identifier }) {
            guard !contact.identifier.isEmpty, !claimedContactIDs.contains(contact.identifier) else { continue }
            let contactName = trimmed(contact.name)
            let contactEmail = trimmed(contact.email)
            let contactPhone = trimmed(contact.phone)
            let contactOrganization = trimmed(contact.organization)
            let personName: String
            if !contactName.isEmpty {
                personName = contactName
            } else if !contactEmail.isEmpty {
                personName = contactEmail
            } else if !contactPhone.isEmpty {
                personName = contactPhone
            } else {
                continue
            }
            let id = newPersonID(takenPersonIDs)
            takenPersonIDs.insert(id)
            let person = Person(
                id: id,
                name: personName,
                kind: .other,
                email: contactEmail.isEmpty ? nil : contactEmail,
                phone: contactPhone.isEmpty ? nil : contactPhone,
                note: nil,
                companyID: nil
            )
            let entry = ContactsMappingEntry(
                personID: id,
                contactIdentifier: contact.identifier,
                lastSyncedName: contactName,
                lastSyncedEmail: contactEmail,
                lastSyncedPhone: contactPhone,
                lastSyncedAt: stamp,
                lastSyncedOrganization: contactOrganization
            )
            entries[id] = entry
            actions.append(.createPerson(ContactsNewPerson(person: person, entry: entry, organization: contactOrganization)))
        }

        for personID in mapping.entries.keys.sorted() where !personIDs.contains(personID) {
            dropPersonIDs.insert(personID)
            if let entry = mapping.entries[personID],
               !entry.contactIdentifier.isEmpty,
               contactByID[entry.contactIdentifier] != nil {
                actions.append(.removeContact(personID: personID, identifier: entry.contactIdentifier))
            }
        }

        return ContactsSyncPlan(
            actions: actions,
            entries: entries,
            dropPersonIDs: dropPersonIDs,
            conflicts: conflicts
        )
    }
}

/// Хранилище «Контактов»: чтение адресной книги и операции над контактами.
/// Само по себе ничего не читает и не запрашивает доступ; автосинхронизация
/// вызывает его только по триггерам и при уже выданном доступе.
@MainActor
public protocol ContactsStoring: AnyObject {
    var accessState: ContactsAccessState { get }

    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void)

    func loadContacts(update: @escaping @MainActor (ContactsLoadResult) -> Void)

    func create(
        _ contact: AvedoContact,
        update: @escaping @MainActor (AvedoContact?, String?) -> Void
    )

    func update(_ contact: AvedoContact, update: @escaping @MainActor (Bool, String?) -> Void)

    func remove(
        identifier: String,
        update: @escaping @MainActor (Bool, String?) -> Void
    )

    func startObservingChanges(_ handler: @escaping @MainActor () -> Void)

    func stopObservingChanges()
}

public extension ContactsStoring {
    var accessState: ContactsAccessState { .granted }

    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void) {
        update(true)
    }

    func startObservingChanges(_ handler: @escaping @MainActor () -> Void) {}

    func stopObservingChanges() {}
}
