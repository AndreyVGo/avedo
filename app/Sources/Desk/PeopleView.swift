import DeskCore
import SwiftUI

struct PeopleView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var filter: PersonKind?
    @DeskState private var editor: PersonEditor?
    @DeskState private var customerPage: Person?
    @DeskState private var visibleLimit = DeskPaging.listPageSize

    var body: some View {
        let page = model.personPage(kind: filter, offset: 0, limit: visibleLimit)
        let names = model.companyNamesMap()
        let counts = model.personCardCounts()
        return DirectoryScaffold(
            items: page.items,
            hasMore: page.hasMore,
            onLoadMore: { visibleLimit += DeskPaging.listPageSize },
            controls: { controls },
            header: { headerRow },
            row: { person in
                row(person, companyNames: names, cardCounts: counts)
            },
            empty: { emptyState }
        )
        .onChange(of: filter) { _ in
            visibleLimit = DeskPaging.listPageSize
        }
        .sheet(item: $editor) { draft in
            PersonForm(model: model, person: draft.person)
        }
        .sheet(item: $customerPage) { person in
            CustomerPage(model: model, person: person)
        }
        .onAppear {
            consumeOpenTarget()
            model.requestContactsAccessIfNeeded()
        }
        .onChange(of: model.openPersonID) { _ in consumeOpenTarget() }
    }

    private func consumeOpenTarget() {
        guard let id = model.takeOpenPersonID(),
              let person = model.people.first(where: { $0.id == id }) else { return }
        customerPage = person
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Тип", selection: $filter) {
                    Text("Все").tag(PersonKind?.none)
                    ForEach(PersonKind.allCases) { kind in
                        Text(kind.pluralTitle).tag(Optional(kind))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 480)
                .accessibilityLabel("Тип человека")
                .accessibilityIdentifier("people-filter")
                Spacer(minLength: 8)
                Button {
                    editor = PersonEditor(person: nil)
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 20, height: 16)
                }
                .buttonStyle(.borderedProminent)
                .help("Добавить человека")
                .accessibilityLabel("Добавить человека")
                .accessibilityIdentifier("person-add")
            }
            contactsHeader
        }
    }

    private var contactsNoticeIsError: Bool {
        switch model.contactsStatus {
        case .denied, .failed: true
        default: false
        }
    }

    private var contactsStatusText: String {
        switch model.contactsStatus {
        case .idle:
            return deskLocalized("Контакты: не синхронизировано")
        case .syncing:
            return deskLocalized("Контакты: синхронизация…")
        case .synced:
            return deskLocalized("Контакты: синхронизировано")
        case .denied:
            return deskLocalized("Контакты: нет доступа")
        case .failed:
            return deskLocalized("Контакты: ошибка синхронизации")
        }
    }

    private var contactsDetail: String? {
        if let notice = model.contactsNotice, !notice.isEmpty { return notice }
        return nil
    }

    @ViewBuilder
    private var contactsHeader: some View {
        if model.contactsHasStore, contactsNoticeIsError {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemRed))
                VStack(alignment: .leading, spacing: 2) {
                    Text(contactsStatusText)
                        .font(.callout)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .lineLimit(1)
                        .accessibilityIdentifier("people-contacts-status")
                    if let detail = contactsDetail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Color(nsColor: .systemRed))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("people-contacts-notice")
                    }
                }
                Button("Повторить") {
                    model.syncContacts()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.contactsSyncing)
                .help("Повторить синхронизацию с «Контактами»")
                .accessibilityIdentifier("people-contacts-retry")
                Spacer(minLength: 0)
                Menu {
                    Button("Синхронизировать сейчас") {
                        model.syncContacts()
                    }
                    .disabled(model.contactsSyncing)
                    .accessibilityIdentifier("people-contacts-sync-now")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 18, height: 18)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Действия синхронизации с «Контактами»")
                .accessibilityLabel("Синхронизация с Контактами")
                .accessibilityIdentifier("people-contacts-menu")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("people-contacts-header")
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                Color.clear.frame(width: 28, height: 1)
                DirectoryHeaderCell("Имя")
            }
            DirectoryHeaderCell("Тип", width: 88)
            DirectoryHeaderCell("Контакты", width: 170)
            DirectoryHeaderCell("Задач", width: 40, alignment: .trailing)
            DirectoryHeaderCell("", width: 24, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var emptyState: some View {
        DirectoryEmptyState(
            title: filter == nil ? "Контактов пока нет" : "Здесь пусто",
            systemImage: "person.2",
            description: filter == nil
                ? "Нажмите «+ Человек», чтобы добавить."
                : "Нет контактов этого типа."
        )
    }

    private func row(_ person: Person, companyNames: [String: String], cardCounts: [String: Int]) -> some View {
        HStack(alignment: .center, spacing: 12) {
            DeskAvatar(imageName: person.avatar, name: person.name, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                    .lineLimit(1)
                Text([person.companyID.flatMap { companyNames[$0] }, person.note]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(person.kind.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
                .frame(width: 88, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let email = person.email {
                    Text(email)
                        .font(.callout)
                }
                if let phone = person.phone {
                    Text(phone)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if person.email == nil && person.phone == nil {
                    Text("—")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 170, alignment: .leading)
            Text("\(cardCounts[person.id] ?? 0)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
            EllipsisMenu(label: "Действия с \(person.name)", identifier: "person-menu-\(person.id)") {
                if person.kind == .customer {
                    Button("Страница заказчика") {
                        customerPage = person
                    }
                    Divider()
                }
                Button("Изменить") {
                    editor = PersonEditor(person: person)
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deletePerson(person.id)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { customerPage = person }
        .help("Открыть карточку человека")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("person-\(person.id)")
    }
}

private struct CustomerPage: View {
    @ObservedObject var model: DeskModel
    var person: Person
    @Environment(\.dismiss) private var dismiss
    @DeskState private var name: String
    @DeskState private var kind: PersonKind
    @DeskState private var email: String
    @DeskState private var phone: String
    @DeskState private var note: String
    @DeskState private var companyID: String
    @DeskState private var avatarName: String?
    @StateObject private var autosave = DeskAutosave()

    init(model: DeskModel, person: Person) {
        self.model = model
        self.person = person
        _name = DeskState(initialValue: person.name)
        _kind = DeskState(initialValue: person.kind)
        _email = DeskState(initialValue: person.email ?? "")
        _phone = DeskState(initialValue: person.phone ?? "")
        _note = DeskState(initialValue: person.note ?? "")
        _companyID = DeskState(initialValue: person.companyID ?? "")
        _avatarName = DeskState(initialValue: person.avatar)
    }

    private var emailError: String? {
        DeskValidation.emailError(email)
    }

    private var phoneError: String? {
        DeskValidation.phoneError(phone)
    }

    private var validationReason: String? {
        if let emailError { return emailError }
        if let phoneError { return phoneError }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return deskLocalized("Впишите имя")
        }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    /// Изменение любого поля формы взводит автосохранение.
    private var draftKey: [String] {
        [name, kind.rawValue, email, phone, note, companyID]
    }

    private var storedDraftKey: [String]? {
        guard let stored = model.people.first(where: { $0.id == person.id }) else { return nil }
        return [
            stored.name,
            stored.kind.rawValue,
            stored.email ?? "",
            stored.phone ?? "",
            stored.note ?? "",
            stored.companyID ?? "",
        ]
    }

    private var needsSave: Bool {
        canSave && storedDraftKey != draftKey
    }

    var body: some View {
        let cards = model.cards(ofCustomer: person.name)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                DeskAvatar(imageName: avatarName, name: person.name, size: 44)
                Text(person.name)
                    .font(.title2.bold())
                Text(person.kind.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                Spacer(minLength: 8)
                Button(avatarName == nil ? "Фото…" : "Заменить фото…") {
                    uploadAvatar()
                }
                .buttonStyle(.bordered)
                .help("Загрузить локальное изображение для человека")
                if avatarName != nil {
                    Button("Убрать") {
                        avatarName = nil
                        model.setPersonAvatar(person.id, avatar: nil)
                    }
                    .buttonStyle(.bordered)
                }
                DeskAutosaveFeedback(
                    state: autosave.state,
                    canUndo: autosave.canUndo,
                    identifier: "person-page",
                    onUndo: { undo() }
                )
                Button("Закрыть") { close() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("person-page-close")
            }
            Form {
                Section("Человек") {
                    PersonFieldsForm.content(
                        model: model,
                        name: $name,
                        kind: $kind,
                        email: $email,
                        phone: $phone,
                        note: $note,
                        companyID: $companyID,
                        prefix: "person-page",
                        companyPlaceholder: "Не указана",
                        companyBeforeContacts: true,
                        noteLines: 2 ... 4,
                        emailError: emailError,
                        phoneError: phoneError
                    )
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 260)
            Divider()
            if person.kind == .customer {
                if cards.isEmpty {
                    DeskPlaceholder(
                        title: "Задач пока нет",
                        systemImage: "tray",
                        message: "Заказчик не указан ни в одной задаче."
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("Задачи: \(cards.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(cards) { card in
                                Button {
                                    dismiss()
                                    model.open(card.id)
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(card.column.title)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(card.title)
                                                .multilineTextAlignment(.leading)
                                        }
                                        Spacer(minLength: 8)
                                        Text(card.column.title)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("customer-card-\(card.id)")
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 560, alignment: .topLeading)
        .accessibilityIdentifier("customer-page-\(person.id)")
        .onChange(of: draftKey) { _ in schedule() }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    private func schedule() {
        autosave.schedule(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveNow() }
        )
    }

    private func saveNow() -> DeskAutosaveOutcome {
        guard validationReason == nil else { return .failed(validationReason ?? "") }
        guard let previous = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        model.updatePerson(
            person.id,
            name: name,
            kind: kind,
            email: email,
            phone: phone,
            note: note,
            companyID: companyID.isEmpty ? nil : companyID
        )
        guard let after = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        guard after != previous else { return .saved() }
        let snapshot = DeskAutosaveSnapshot(before: previous, after: after)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.people.first(where: { $0.id == person.id })) { saved in
                model.updatePerson(
                    saved.id,
                    name: saved.name,
                    kind: saved.kind,
                    email: saved.email,
                    phone: saved.phone,
                    note: saved.note,
                    companyID: saved.companyID
                )
            }
            if restored { apply(previous) }
            return restored
        })
    }

    private func apply(_ person: Person) {
        name = person.name
        kind = person.kind
        email = person.email ?? ""
        phone = person.phone ?? ""
        note = person.note ?? ""
        companyID = person.companyID ?? ""
    }

    private func undo() {
        autosave.undo(failureReason: deskLocalized("Не удалось отменить."))
    }

    private func flush() -> Bool {
        autosave.flush(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveNow() }
        )
    }

    private func close() {
        if flush() { dismiss() }
    }

    private func uploadAvatar() {
        guard let image = AvatarStore.chooseImage(),
              let filename = AvatarStore.save(image, prefix: "person", id: person.id) else { return }
        avatarName = filename
        model.setPersonAvatar(person.id, avatar: filename)
    }
}
private struct PersonEditor: Identifiable {
    let id = UUID()
    let person: Person?
}

private struct PersonForm: View {
    @ObservedObject var model: DeskModel
    let person: Person?
    @Environment(\.dismiss) private var dismiss
    @DeskState private var name: String
    @DeskState private var kind: PersonKind
    @DeskState private var email: String
    @DeskState private var phone: String
    @DeskState private var note: String
    @DeskState private var companyID: String
    @StateObject private var autosave = DeskAutosave()

    init(model: DeskModel, person: Person?) {
        self.model = model
        self.person = person
        _name = DeskState(initialValue: person?.name ?? "")
        _kind = DeskState(initialValue: person?.kind ?? .other)
        _email = DeskState(initialValue: person?.email ?? "")
        _phone = DeskState(initialValue: person?.phone ?? "")
        _note = DeskState(initialValue: person?.note ?? "")
        _companyID = DeskState(initialValue: person?.companyID ?? "")
    }

    private var emailError: String? {
        DeskValidation.emailError(email)
    }

    private var phoneError: String? {
        DeskValidation.phoneError(phone)
    }

    private var validationReason: String? {
        if let emailError { return emailError }
        if let phoneError { return phoneError }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return deskLocalized("Впишите имя")
        }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    /// Изменение любого поля формы взводит автосохранение.
    private var draftKey: [String] {
        [name, kind.rawValue, email, phone, note, companyID]
    }

    private var storedDraftKey: [String]? {
        guard let id = person?.id,
              let stored = model.people.first(where: { $0.id == id }) else { return nil }
        return [
            stored.name,
            stored.kind.rawValue,
            stored.email ?? "",
            stored.phone ?? "",
            stored.note ?? "",
            stored.companyID ?? "",
        ]
    }

    private var needsSave: Bool {
        person != nil && canSave && storedDraftKey != draftKey
    }

    var body: some View {
        Form {
            Section("Человек") {
                PersonFieldsForm.content(
                    model: model,
                    name: $name,
                    kind: $kind,
                    email: $email,
                    phone: $phone,
                    note: $note,
                    companyID: $companyID,
                    prefix: "person-form",
                    companyPlaceholder: "Без компании",
                    companyBeforeContacts: false,
                    noteLines: 3 ... 6,
                    emailError: emailError,
                    phoneError: phoneError
                )
            }
            HStack {
                if person == nil {
                    Button("Отмена", role: .cancel) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Добавить") {
                        add()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
                    .help(canSave ? "Добавить человека" : (emailError ?? phoneError ?? "Впишите имя"))
                    .accessibilityIdentifier("person-form-add")
                } else {
                    Spacer()
                    DeskAutosaveFeedback(
                        state: autosave.state,
                        canUndo: autosave.canUndo,
                        identifier: "person-form",
                        onUndo: { undo() }
                    )
                    Button("Закрыть") {
                        close()
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("person-form-close")
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 360)
        .onChange(of: draftKey) { _ in
            guard person != nil else { return }
            schedule()
        }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    private func add() {
        guard canSave else { return }
        model.addPerson(
            name: name,
            kind: kind,
            email: email,
            phone: phone,
            note: note,
            companyID: companyID.isEmpty ? nil : companyID
        )
        dismiss()
    }

    private func schedule() {
        autosave.schedule(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveExisting() }
        )
    }

    private func saveExisting() -> DeskAutosaveOutcome {
        guard let person, validationReason == nil else { return .failed(validationReason ?? "") }
        guard let previous = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        model.updatePerson(
            person.id,
            name: name,
            kind: kind,
            email: email,
            phone: phone,
            note: note,
            companyID: companyID.isEmpty ? nil : companyID
        )
        guard let after = model.people.first(where: { $0.id == person.id }) else { return .saved() }
        guard after != previous else { return .saved() }
        let snapshot = DeskAutosaveSnapshot(before: previous, after: after)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.people.first(where: { $0.id == person.id })) { saved in
                model.updatePerson(
                    saved.id,
                    name: saved.name,
                    kind: saved.kind,
                    email: saved.email,
                    phone: saved.phone,
                    note: saved.note,
                    companyID: saved.companyID
                )
            }
            if restored { apply(previous) }
            return restored
        })
    }

    private func apply(_ person: Person) {
        name = person.name
        kind = person.kind
        email = person.email ?? ""
        phone = person.phone ?? ""
        note = person.note ?? ""
        companyID = person.companyID ?? ""
    }

    private func undo() {
        autosave.undo(failureReason: deskLocalized("Не удалось отменить."))
    }

    private func flush() -> Bool {
        guard person != nil else { return true }
        return autosave.flush(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveExisting() }
        )
    }

    private func close() {
        if flush() { dismiss() }
    }
}
