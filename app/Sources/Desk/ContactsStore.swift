import DeskCore
@preconcurrency import Contacts

private let contactKeys: [CNKeyDescriptor] = [
    CNContactIdentifierKey as CNKeyDescriptor,
    CNContactGivenNameKey as CNKeyDescriptor,
    CNContactFamilyNameKey as CNKeyDescriptor,
    CNContactMiddleNameKey as CNKeyDescriptor,
    CNContactOrganizationNameKey as CNKeyDescriptor,
    CNContactEmailAddressesKey as CNKeyDescriptor,
    CNContactPhoneNumbersKey as CNKeyDescriptor,
]

@MainActor
final class ContactsStore: ContactsStoring {
    private struct StoreBox: @unchecked Sendable {
        let store: CNContactStore
    }

    private var storeInstance: CNContactStore?
    private var requesting = false
    private var changeObserver: NSObjectProtocol?
    private var changeHandler: (@MainActor () -> Void)?
    private let queue = DispatchQueue(label: "com.avedo.mac.contacts", qos: .userInitiated)

    deinit {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
    }

    private func contactStore() -> CNContactStore {
        if let storeInstance { return storeInstance }
        let created = CNContactStore()
        storeInstance = created
        return created
    }

    var accessState: ContactsAccessState {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized:
            return .granted
        case .notDetermined:
            return .notDetermined
        default:
            return .denied
        }
    }

    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void) {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized:
            update(true)
        case .notDetermined:
            guard !requesting else {
                update(false)
                return
            }
            requesting = true
            contactStore().requestAccess(for: .contacts) { [weak self] granted, _ in
                Task { @MainActor in
                    self?.requesting = false
                    update(granted)
                }
            }
        default:
            update(false)
        }
    }

    func startObservingChanges(_ handler: @escaping @MainActor () -> Void) {
        changeHandler = handler
        guard changeObserver == nil else { return }
        changeObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.CNContactStoreDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.changeHandler?()
            }
        }
    }

    func stopObservingChanges() {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
            self.changeObserver = nil
        }
        changeHandler = nil
    }

    func loadGroup(
        named name: String,
        identifier: String?,
        update: @escaping @MainActor (ContactsLoadResult) -> Void
    ) {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized:
            fetchGroup(name: name, identifier: identifier, update: update)
        case .notDetermined:
            guard !requesting else {
                update(.failed("Запрос доступа к «Контактам» уже открыт."))
                return
            }
            requesting = true
            contactStore().requestAccess(for: .contacts) { [weak self] granted, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.requesting = false
                    if granted {
                        self.fetchGroup(name: name, identifier: identifier, update: update)
                    } else {
                        update(.denied)
                    }
                }
            }
        default:
            update(.denied)
        }
    }

    private func fetchGroup(
        name: String,
        identifier: String?,
        update: @escaping @MainActor (ContactsLoadResult) -> Void
    ) {
        let box = StoreBox(store: contactStore())
        queue.async {
            let result = Self.loadGroup(name: name, identifier: identifier, store: box.store)
            Task { @MainActor in
                update(result)
            }
        }
    }

    func create(
        _ contact: DeskContact,
        inGroup groupIdentifier: String,
        update: @escaping @MainActor (DeskContact?, String?) -> Void
    ) {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else {
            update(nil, "Нет доступа к «Контактам».")
            return
        }
        let box = StoreBox(store: contactStore())
        queue.async {
            let result = Self.create(contact, inGroup: groupIdentifier, store: box.store)
            Task { @MainActor in
                update(result.0, result.1)
            }
        }
    }

    func update(_ contact: DeskContact, update: @escaping @MainActor (Bool, String?) -> Void) {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else {
            update(false, "Нет доступа к «Контактам».")
            return
        }
        let box = StoreBox(store: contactStore())
        queue.async {
            let result = Self.update(contact, store: box.store)
            Task { @MainActor in
                update(result.0, result.1)
            }
        }
    }

    func remove(
        identifier: String,
        fromGroup groupIdentifier: String,
        update: @escaping @MainActor (Bool, String?) -> Void
    ) {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else {
            update(false, "Нет доступа к «Контактам».")
            return
        }
        let box = StoreBox(store: contactStore())
        queue.async {
            let result = Self.remove(identifier: identifier, fromGroup: groupIdentifier, store: box.store)
            Task { @MainActor in
                update(result.0, result.1)
            }
        }
    }

    // MARK: - Фоновая работа с CNContactStore (последовательная очередь)

    private nonisolated static func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func findGroup(
        identifier: String?,
        name: String,
        store: CNContactStore
    ) -> CNGroup? {
        if let identifier, !identifier.isEmpty,
           let found = try? store.groups(matching: CNGroup.predicateForGroups(withIdentifiers: [identifier])).first {
            return found
        }
        if let groups = try? store.groups(matching: nil),
           let found = groups.first(where: { $0.name == name }) {
            return found
        }
        return nil
    }

    private nonisolated static func ensureGroup(named name: String, store: CNContactStore) -> CNGroup? {
        if let existing = findGroup(identifier: nil, name: name, store: store) {
            return existing
        }
        let group = CNMutableGroup()
        group.name = name
        let request = CNSaveRequest()
        request.add(group, toContainerWithIdentifier: nil)
        do {
            try store.execute(request)
        } catch {
            return nil
        }
        if !group.identifier.isEmpty {
            return group
        }
        return findGroup(identifier: nil, name: name, store: store)
    }

    private nonisolated static func loadGroup(
        name: String,
        identifier: String?,
        store: CNContactStore
    ) -> ContactsLoadResult {
        // Синхронизируются все контакты адресной книги, как в «Календаре» и «Почте»:
        // пользователь ожидает видеть в «Людях» свои существующие контакты.
        let request = CNContactFetchRequest(keysToFetch: contactKeys)
        var contacts: [DeskContact] = []
        do {
            try store.enumerateContacts(with: request) { contact, _ in
                contacts.append(deskContact(from: contact))
            }
        } catch {
            return .failed(error.localizedDescription)
        }
        return .loaded(ContactsGroupSnapshot(
            groupIdentifier: identifier ?? "",
            groupName: name,
            contacts: contacts.sorted { $0.identifier < $1.identifier }
        ))
    }

    nonisolated static func deskContact(from contact: CNContact) -> DeskContact {
        // CNContactFormatter требует CNContactDisplayNameOrderKey и бросает NSException
        // без него, валя всё приложение. Собираем имя сами из доступных полей.
        let composed = [contact.givenName, contact.middleName, contact.familyName]
            .map(clean)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let name = [composed, clean(contact.organizationName)]
            .first { !$0.isEmpty } ?? ""
        let email = clean((contact.emailAddresses.first?.value as String?) ?? "")
        let phone = clean(contact.phoneNumbers.first?.value.stringValue ?? "")
        let organization = clean(contact.organizationName)
        return DeskContact(
            identifier: contact.identifier,
            name: name,
            email: email,
            phone: phone,
            organization: organization
        )
    }

    nonisolated static func apply(_ contact: DeskContact, to mutable: CNMutableContact) {
        let parts = clean(contact.name).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if parts.count <= 1 {
            mutable.givenName = parts.first ?? ""
            mutable.familyName = ""
        } else {
            mutable.givenName = parts[0]
            mutable.familyName = parts.dropFirst().joined(separator: " ")
        }
        mutable.organizationName = clean(contact.organization)
        let email = clean(contact.email)
        if email.isEmpty {
            mutable.emailAddresses = Array(mutable.emailAddresses.dropFirst())
        } else {
            let label = mutable.emailAddresses.first?.label ?? CNLabelWork
            let tail = Array(mutable.emailAddresses.dropFirst())
            mutable.emailAddresses = [CNLabeledValue(label: label, value: email as NSString)] + tail
        }
        let phone = clean(contact.phone)
        if phone.isEmpty {
            mutable.phoneNumbers = Array(mutable.phoneNumbers.dropFirst())
        } else {
            let label = mutable.phoneNumbers.first?.label ?? CNLabelPhoneNumberMobile
            let tail = Array(mutable.phoneNumbers.dropFirst())
            mutable.phoneNumbers = [CNLabeledValue(label: label, value: CNPhoneNumber(stringValue: phone))] + tail
        }
    }

    private nonisolated static func create(
        _ contact: DeskContact,
        inGroup groupIdentifier: String,
        store: CNContactStore
    ) -> (DeskContact?, String?) {
        _ = groupIdentifier
        let mutable = CNMutableContact()
        apply(contact, to: mutable)
        let request = CNSaveRequest()
        request.add(mutable, toContainerWithIdentifier: nil)
        do {
            try store.execute(request)
        } catch {
            return (nil, error.localizedDescription)
        }
        guard !mutable.identifier.isEmpty else { return (nil, "контакт не сохранился") }
        return (
            DeskContact(
                identifier: mutable.identifier,
                name: clean(contact.name),
                email: clean(contact.email),
                phone: clean(contact.phone),
                organization: clean(contact.organization)
            ),
            nil
        )
    }

    private nonisolated static func update(_ contact: DeskContact, store: CNContactStore) -> (Bool, String?) {
        guard !contact.identifier.isEmpty else { return (false, "контакт без идентификатора") }
        guard let existing = try? store.unifiedContact(withIdentifier: contact.identifier, keysToFetch: contactKeys) else {
            return (false, "контакт не найден в «Контактах»")
        }
        guard let mutable = existing.mutableCopy() as? CNMutableContact else {
            return (false, "не удалось изменить контакт")
        }
        apply(contact, to: mutable)
        let request = CNSaveRequest()
        request.update(mutable)
        do {
            try store.execute(request)
            return (true, nil)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    private nonisolated static func remove(
        identifier: String,
        fromGroup groupIdentifier: String,
        store: CNContactStore
    ) -> (Bool, String?) {
        _ = groupIdentifier
        guard !identifier.isEmpty else { return (true, nil) }
        guard let existing = try? store.unifiedContact(
            withIdentifier: identifier,
            keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor]
        ) else {
            return (true, nil)
        }
        let request = CNSaveRequest()
        guard let mutable = existing.mutableCopy() as? CNMutableContact else {
            return (false, "не удалось удалить контакт")
        }
        request.delete(mutable)
        do {
            try store.execute(request)
            return (true, nil)
        } catch {
            return (false, error.localizedDescription)
        }
    }
}
