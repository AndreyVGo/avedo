import Foundation
import Testing
@testable import AvedoCore

@MainActor
final class FakeContacts: ContactsStoring {
    enum Gate {
        case ready
        case denied
        case notDetermined
    }

    var gate: Gate = .ready
    var failLoad = false
    var failCreate = false
    var failUpdate = false
    var failRemove = false
    var failRequest = false
    var holdLoad = false
    var failureReason: String? = "тестовая ошибка записи"

    var contacts: [AvedoContact] = []

    var requestCalls = 0
    var loadCalls = 0
    var createCalls = 0
    var updateCalls = 0
    var removeCalls = 0
    var createdContacts: [AvedoContact] = []
    var updatedContacts: [AvedoContact] = []
    var removedIdentifiers: [String] = []
    var changeHandler: (@MainActor () -> Void)?
    private var nextContact = 1
    private var pendingLoad: (@MainActor (ContactsLoadResult) -> Void)?

    var accessState: ContactsAccessState {
        switch gate {
        case .ready: .granted
        case .denied: .denied
        case .notDetermined: .notDetermined
        }
    }

    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void) {
        requestCalls += 1
        if failRequest || gate == .denied {
            gate = .denied
            update(false)
            return
        }
        gate = .ready
        update(true)
    }

    func loadContacts(update: @escaping @MainActor (ContactsLoadResult) -> Void) {
        loadCalls += 1
        if holdLoad {
            pendingLoad = update
            return
        }
        completeLoad(update: update)
    }

    func releaseLoad() {
        guard let pending = pendingLoad else { return }
        pendingLoad = nil
        completeLoad(update: pending)
    }

    private func completeLoad(
        update: @escaping @MainActor (ContactsLoadResult) -> Void
    ) {
        if failLoad {
            update(.failed("ошибка чтения"))
            return
        }
        if gate == .denied {
            update(.denied)
            return
        }
        if gate == .notDetermined {
            requestAccess { granted in
                if granted {
                    update(.loaded(ContactsSnapshot(contacts: self.contacts)))
                } else {
                    update(.denied)
                }
            }
            return
        }
        update(.loaded(ContactsSnapshot(contacts: contacts)))
    }

    func create(
        _ contact: AvedoContact,
        update: @escaping @MainActor (AvedoContact?, String?) -> Void
    ) {
        createCalls += 1
        if failCreate {
            update(nil, failureReason)
            return
        }
        let identifier = "contact-\(nextContact)"
        nextContact += 1
        var created = contact
        created.identifier = identifier
        contacts.append(created)
        createdContacts.append(created)
        update(created, nil)
    }

    func update(_ contact: AvedoContact, update: @escaping @MainActor (Bool, String?) -> Void) {
        updateCalls += 1
        if failUpdate {
            update(false, failureReason)
            return
        }
        if let index = contacts.firstIndex(where: { $0.identifier == contact.identifier }) {
            contacts[index] = contact
        }
        updatedContacts.append(contact)
        update(true, nil)
    }

    func remove(
        identifier: String,
        update: @escaping @MainActor (Bool, String?) -> Void
    ) {
        removeCalls += 1
        if failRemove {
            update(false, failureReason)
            return
        }
        contacts.removeAll { $0.identifier == identifier }
        removedIdentifiers.append(identifier)
        update(true, nil)
    }

    func startObservingChanges(_ handler: @escaping @MainActor () -> Void) {
        changeHandler = handler
    }

    func stopObservingChanges() {
        changeHandler = nil
    }

    func emitChange() {
        changeHandler?()
    }
}

@MainActor
struct ContactsTests {
    private func mappingURL() -> URL {
        testTempURL(prefix: "contacts-tests", filename: "contacts-map.json")
    }

    private func makeModel(people: [Person] = [], contacts: FakeContacts) -> (AvedoModel, FakeContacts, URL) {
        let snapshot = testSnapshot(people: people)
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = testTempURL(prefix: "contacts-tests", filename: "contacts-map.json")
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)
        return (model, contacts, url)
    }

    @Test func mappingRoundTripAndBrokenFile() throws {
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(
            personID: "p1",
            contactIdentifier: "c1",
            lastSyncedName: "Иван",
            lastSyncedEmail: "ivan@example.ru",
            lastSyncedPhone: "+7 900 1",
            lastSyncedAt: 10
        )
        mapping.save(to: url)
        #expect(ContactsMapping.load(from: url) == mapping.normalized())

        try Data("не json".utf8).write(to: url)
        #expect(ContactsMapping.load(from: url) == ContactsMapping())
        #expect(ContactsMapping.load(from: nil) == ContactsMapping())

        // Старый файл с полями группы читается: записи сохраняются, лишние ключи игнорируются.
        let oldFormat = #"{"version":1,"groupIdentifier":"g1","groupName":"Avedo","entries":{"p1":{"personID":"p1","contactIdentifier":"c1","lastSyncedName":"Иван"}}}"#
        try Data(oldFormat.utf8).write(to: url)
        let loadedOld = ContactsMapping.load(from: url)
        #expect(loadedOld.entries["p1"]?.contactIdentifier == "c1")
        #expect(loadedOld.entries["p1"]?.lastSyncedName == "Иван")

        let duplicate = ContactsMapping(entries: [
            "a": ContactsMappingEntry(personID: "a", contactIdentifier: "same", lastSyncedName: "", lastSyncedEmail: "", lastSyncedPhone: "", lastSyncedAt: 0),
            "b": ContactsMappingEntry(personID: "b", contactIdentifier: "same", lastSyncedName: "", lastSyncedEmail: "", lastSyncedPhone: "", lastSyncedAt: 0),
            "c": ContactsMappingEntry(personID: "c", contactIdentifier: "", lastSyncedName: "", lastSyncedEmail: "", lastSyncedPhone: "", lastSyncedAt: 0),
        ])
        let normalized = duplicate.normalized()
        #expect(normalized.entries.count == 1)
        #expect(normalized.entries["a"] != nil)
    }

    @Test func personContactsPresenceFollowsMapping() {
        let url = mappingURL()
        let model = AvedoModel(snapshot: .empty, store: nil)
        model.contactsMapFileURL = url
        #expect(!model.isPersonInContacts("p1"))

        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(
            personID: "p1",
            contactIdentifier: "c1",
            lastSyncedName: "Иван",
            lastSyncedEmail: "",
            lastSyncedPhone: "",
            lastSyncedAt: 10
        )
        mapping.entries["p2"] = ContactsMappingEntry(
            personID: "p2",
            contactIdentifier: "",
            lastSyncedName: "Без контакта",
            lastSyncedEmail: "",
            lastSyncedPhone: "",
            lastSyncedAt: 10
        )
        mapping.save(to: url)
        #expect(model.isPersonInContacts("p1"))
        #expect(!model.isPersonInContacts("p2"))
        #expect(!model.isPersonInContacts("нет-такого"))
    }

    @Test func emptyAddressBookDoesNotRecreateMappedContacts() {
        let contacts = FakeContacts()
        contacts.contacts = []
        let person = Person(id: "p1", name: "Иван Петров", kind: .other, email: "ivan@example.ru", phone: "+7 900 1", note: nil, companyID: nil)
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [person]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(personID: "p1", contactIdentifier: "c1", lastSyncedName: "Иван Петров", lastSyncedEmail: "ivan@example.ru", lastSyncedPhone: "+7 900 1", lastSyncedAt: 1)
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()

        #expect(contacts.createCalls == 0)
        #expect(contacts.updateCalls == 0)
        #expect(contacts.removeCalls == 0)
        let expected = "Адресная книга пуста — синхронизация остановлена, чтобы не создать дубли."
        if case .failed(let message) = model.contactsStatus {
            #expect(message == expected)
        } else {
            Issue.record("ожидался статус ошибки")
        }
        #expect(model.contactsNotice == expected)
        #expect(model.people.count == 1)
    }

    @Test func localPersonCreatesContactAndKeepsLocalFields() {
        let person = Person(id: "p1", name: "Иван Петров", kind: .customer, email: "ivan@example.ru", phone: "+7 900 1", note: "заметка", companyID: "co1")
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [person]
        let contacts = FakeContacts()
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()
        #expect(contacts.createCalls == 1)
        #expect(contacts.createdContacts.first?.name == "Иван Петров")
        #expect(model.contactsStatus != .denied)
        #expect(model.contactsOutcome?.createdContacts == 1)
        let saved = ContactsMapping.load(from: url)
        #expect(saved.entries["p1"]?.contactIdentifier == "contact-1")
        let unchanged = model.people.first
        #expect(unchanged?.kind == .customer)
        #expect(unchanged?.companyID == "co1")
        #expect(unchanged?.note == "заметка")

        model.syncContacts()
        #expect(contacts.createCalls == 1)
        #expect(model.contactsOutcome?.isEmpty == true)
    }

    @Test func contactChangeAppliesToPerson() {
        let contacts = FakeContacts()
        contacts.contacts = [AvedoContact(identifier: "c1", name: "Иван Сидоров", email: "ivan@example.ru", phone: "+7 900 2")]
        let person = Person(id: "p1", name: "Иван Петров", kind: .contractor, email: "ivan@example.ru", phone: "+7 900 1", note: "локальная", companyID: "co1")
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [person]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(personID: "p1", contactIdentifier: "c1", lastSyncedName: "Иван Петров", lastSyncedEmail: "ivan@example.ru", lastSyncedPhone: "+7 900 1", lastSyncedAt: 1)
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()
        let updated = model.people.first
        #expect(updated?.name == "Иван Сидоров")
        #expect(updated?.phone == "+7 900 2")
        #expect(updated?.kind == .contractor)
        #expect(updated?.note == "локальная")
        #expect(updated?.companyID == "co1")
        #expect(contacts.updateCalls == 0)
    }

    @Test func conflictKeepsAvedoValueAndCounts() {
        let contacts = FakeContacts()
        contacts.contacts = [AvedoContact(identifier: "c1", name: "Из контактов", email: "", phone: "")]
        let person = Person(id: "p1", name: "Из Avedo", kind: .employee)
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [person]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(personID: "p1", contactIdentifier: "c1", lastSyncedName: "Старое", lastSyncedEmail: "", lastSyncedPhone: "", lastSyncedAt: 1)
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()
        #expect(model.people.first?.name == "Из Avedo")
        #expect(contacts.updatedContacts.first?.name == "Из Avedo")
        #expect(model.contactsOutcome?.conflicts == 1)
    }

    @Test func newContactInAddressBookCreatesPerson() {
        let contacts = FakeContacts()
        contacts.contacts = [AvedoContact(identifier: "c9", name: "Новый Контакт", email: "new@example.ru", phone: "+7 900 9")]
        let (model, _, url) = makeModel(contacts: contacts)

        model.syncContacts()
        let created = model.people.first
        #expect(created?.name == "Новый Контакт")
        #expect(created?.kind == .other)
        #expect(created?.email == "new@example.ru")
        #expect(created?.phone == "+7 900 9")
        #expect(created != nil)
        #expect(ContactsMapping.load(from: url).entries[created?.id ?? ""]?.contactIdentifier == "c9")
        #expect(model.contactsOutcome?.createdPeople == 1)
    }

    @Test func deletedPersonRemovesContact() {
        let contacts = FakeContacts()
        contacts.contacts = [AvedoContact(identifier: "c1", name: "Иван", email: "", phone: "")]
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [Person(id: "p1", name: "Иван", kind: .employee)]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(personID: "p1", contactIdentifier: "c1", lastSyncedName: "Иван", lastSyncedEmail: "", lastSyncedPhone: "", lastSyncedAt: 1)
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.deletePerson("p1")
        model.syncContacts()
        #expect(contacts.removedIdentifiers == ["c1"])
        #expect(ContactsMapping.load(from: url).entries["p1"] == nil)
        #expect(model.contactsOutcome?.removedContacts == 1)
    }

    @Test func accessRequestedOnlyWhenPeopleSectionOpens() {
        let contacts = FakeContacts()
        contacts.gate = .notDetermined
        let model = AvedoModel(snapshot: .empty, store: nil)
        model.contactsMapFileURL = mappingURL()
        model.use(contacts)

        model.show(section: .tasks)
        model.show(section: .companies)
        #expect(contacts.requestCalls == 0)
        #expect(contacts.loadCalls == 0)

        model.show(section: .people)
        #expect(contacts.requestCalls == 1)
        #expect(contacts.loadCalls == 1)
    }

    @Test func deniedAccessDoesNotReadOrWrite() {
        let contacts = FakeContacts()
        contacts.gate = .denied
        let model = AvedoModel(snapshot: .empty, store: nil)
        model.contactsMapFileURL = mappingURL()
        model.use(contacts)

        model.show(section: .people)
        #expect(model.contactsStatus == .denied)
        #expect(contacts.loadCalls == 0)
        #expect(contacts.createCalls == 0)
        #expect(model.contactsNotice?.contains("Нет доступа") == true)
    }

    @Test func storeFailureKeepsMappingAndAllowsRetry() {
        let contacts = FakeContacts()
        contacts.failUpdate = true
        let person = Person(id: "p1", name: "Иван Новый", kind: .employee, email: "", phone: "")
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [person]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(personID: "p1", contactIdentifier: "c1", lastSyncedName: "Иван", lastSyncedEmail: "", lastSyncedPhone: "", lastSyncedAt: 1)
        mapping.save(to: url)
        contacts.contacts = [AvedoContact(identifier: "c1", name: "Иван", email: "", phone: "")]
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()
        #expect(model.contactsOutcome?.failures == 1)
        if case .failed = model.contactsStatus {} else { Issue.record("ожидался статус ошибки") }
        #expect(model.contactsNotice?.contains("тестовая ошибка записи") == true)
        #expect(ContactsMapping.load(from: url).entries["p1"]?.lastSyncedName == "Иван")

        contacts.failUpdate = false
        model.syncContacts()
        #expect(contacts.updatedContacts.first?.name == "Иван Новый")
        #expect(ContactsMapping.load(from: url).entries["p1"]?.lastSyncedName == "Иван Новый")
    }

    @Test func localChangeTriggersDebouncedSync() async {
        let contacts = FakeContacts()
        let (model, fake, _) = makeModel(contacts: contacts)
        model.contactsAutoSyncEnabled = true
        model.contactsLocalDebounce = 0.01
        model.contactsSleep = { _ in }

        model.addPerson(name: "Новый человек", kind: .employee)
        let synced = await AgentProbe.waitUntil { fake.loadCalls == 1 }
        #expect(synced)
        #expect(fake.createCalls == 1)
    }

    @Test func organizationFromContactCreatesCompanyAndLinksPerson() {
        let contacts = FakeContacts()
        contacts.contacts = [
            AvedoContact(identifier: "c1", name: "Иван Петров", email: "ivan@example.ru", phone: "", organization: "ООО «Ромашка»"),
        ]
        let (model, _, url) = makeModel(contacts: contacts)

        model.syncContacts()
        let person = model.people.first
        let company = model.companies.first
        #expect(company?.name == "ООО «Ромашка»")
        #expect(company?.kind == .other)
        #expect(person?.companyID == company?.id)
        #expect(model.contactsOutcome?.createdCompanies == 1)
        #expect(ContactsMapping.load(from: url).entries[person?.id ?? ""]?.lastSyncedOrganization == "ООО «Ромашка»")
    }

    @Test func migrationFixesContactsCreatedVendorCompaniesOnce() {
        var snapshot = AvedoSnapshot.empty
        snapshot.companies = [
            Company(id: "co-contact", name: "ООО «Ромашка»", kind: .vendor),
            Company(id: "co-manual", name: "ООО «Ручной вендор»", kind: .vendor),
        ]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(
            personID: "p1",
            contactIdentifier: "c1",
            lastSyncedName: "Иван",
            lastSyncedEmail: "",
            lastSyncedPhone: "",
            lastSyncedAt: 1,
            lastSyncedOrganization: "ООО «Ромашка»"
        )
        mapping.save(to: url)
        model.contactsMapFileURL = url
        UserDefaults.standard.removeObject(forKey: "avedo.migration.contactsVendorCompanies")

        model.migrateContactsVendorCompaniesIfNeeded()

        #expect(model.company("co-contact")?.kind == .other)
        #expect(model.company("co-manual")?.kind == .vendor)
        #expect(UserDefaults.standard.bool(forKey: "avedo.migration.contactsVendorCompanies"))
    }

    @Test func organizationChangeInContactUpdatesPersonCompany() {
        let contacts = FakeContacts()
        contacts.contacts = [
            AvedoContact(identifier: "c1", name: "Иван Петров", organization: "ООО «Ромашка»"),
        ]
        var snapshot = AvedoSnapshot.empty
        snapshot.companies = [Company(id: "co-a", name: "ООО «Лютик»", kind: .customer)]
        snapshot.people = [Person(id: "p1", name: "Иван Петров", kind: .employee, companyID: "co-a")]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(
            personID: "p1",
            contactIdentifier: "c1",
            lastSyncedName: "Иван Петров",
            lastSyncedEmail: "",
            lastSyncedPhone: "",
            lastSyncedAt: 1,
            lastSyncedOrganization: "ООО «Лютик»"
        )
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()
        let linked = model.people.first?.companyID.flatMap { model.company($0) }
        #expect(linked?.name == "ООО «Ромашка»")
        #expect(contacts.updateCalls == 0)
        #expect(model.companies.contains { $0.name == "ООО «Лютик»" })
    }

    @Test func localCompanyChangeWritesOrganizationToContact() {
        let contacts = FakeContacts()
        contacts.contacts = [AvedoContact(identifier: "c1", name: "Иван", organization: "ООО «Лютик»")]
        var snapshot = AvedoSnapshot.empty
        snapshot.companies = [
            Company(id: "co-a", name: "ООО «Лютик»", kind: .customer),
            Company(id: "co-b", name: "ООО «Ромашка»", kind: .vendor),
        ]
        snapshot.people = [Person(id: "p1", name: "Иван", kind: .employee, companyID: "co-a")]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(
            personID: "p1",
            contactIdentifier: "c1",
            lastSyncedName: "Иван",
            lastSyncedEmail: "",
            lastSyncedPhone: "",
            lastSyncedAt: 1,
            lastSyncedOrganization: "ООО «Лютик»"
        )
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.updatePerson("p1", name: "Иван", kind: .employee, email: nil, phone: nil, note: nil, companyID: "co-b")
        model.syncContacts()
        #expect(contacts.updatedContacts.first?.organization == "ООО «Ромашка»")
        #expect(contacts.contacts.first?.organization == "ООО «Ромашка»")
        #expect(model.people.first?.companyID == "co-b")
    }

    @Test func organizationComparisonIgnoresCase() {
        let contacts = FakeContacts()
        contacts.contacts = [AvedoContact(identifier: "c1", name: "Иван", organization: "АО ДиМ")]
        var snapshot = AvedoSnapshot.empty
        snapshot.companies = [Company(id: "co-a", name: "АО ДИМ", kind: .customer)]
        snapshot.people = [Person(id: "p1", name: "Иван", kind: .personal, companyID: "co-a")]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(
            personID: "p1",
            contactIdentifier: "c1",
            lastSyncedName: "Иван",
            lastSyncedEmail: "",
            lastSyncedPhone: "",
            lastSyncedAt: 1,
            lastSyncedOrganization: "АО ДиМ"
        )
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()
        #expect(contacts.updateCalls == 0)
        #expect(model.contactsOutcome?.failures == 0)
        #expect(ContactsMapping.load(from: url).entries["p1"]?.lastSyncedOrganization == "АО ДИМ")
        #expect(model.people.first?.companyID == "co-a")
    }

    @Test func externalChangeTriggersSyncOnlyWithAccess() async {
        let contacts = FakeContacts()
        let (model, fake, _) = makeModel(contacts: contacts)
        model.contactsAutoSyncEnabled = true
        model.use(fake)
        model.contactsStoreChangeDebounce = 0.01
        model.contactsSleep = { _ in }

        fake.emitChange()
        let changed = await AgentProbe.waitUntil { fake.loadCalls == 1 }
        #expect(changed)
    }

    /// Пустая адресная книга — защитный guard домена: синхронизация
    /// останавливается, ничего не создаёт и не оставляет очередь на повтор.
    @Test func emptyAddressBookGuardLeavesNoQueuedSync() {
        let contacts = FakeContacts()
        contacts.contacts = []
        let person = Person(id: "p1", name: "Иван Петров", kind: .other, email: "ivan@example.ru", phone: "+7 900 1", note: nil, companyID: nil)
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [person]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let url = mappingURL()
        var mapping = ContactsMapping()
        mapping.entries["p1"] = ContactsMappingEntry(personID: "p1", contactIdentifier: "c1", lastSyncedName: "Иван Петров", lastSyncedEmail: "ivan@example.ru", lastSyncedPhone: "+7 900 1", lastSyncedAt: 1)
        mapping.save(to: url)
        model.contactsMapFileURL = url
        model.contactsAutoSyncEnabled = false
        model.contactsFallbackInterval = 0
        model.use(contacts)

        model.syncContacts()

        #expect(contacts.createCalls == 0)
        #expect(contacts.updateCalls == 0)
        #expect(contacts.removeCalls == 0)
        #expect(model.people.count == 1)
        #expect(model.contactsDriver.pendingReason == nil)
        #expect(model.contactsDriver.token == 1)
        if case .failed = model.contactsStatus {} else {
            Issue.record("ожидался статус ошибки")
        }
    }
}
