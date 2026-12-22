import DeskCore
import SwiftUI

struct PeopleView: View {
    @ObservedObject var model: DeskModel
    @State private var filter: PersonKind?
    @State private var editor: PersonEditor?
    @State private var customerPage: Person?

    var body: some View {
        let people = rows
        let names = model.companyNamesMap()
        let counts = model.personCardCounts()
        return DirectoryScaffold(
            items: people,
            controls: { controls },
            header: { headerRow },
            row: { person in
                row(person, companyNames: names, cardCounts: counts)
            },
            empty: { emptyState }
        )
        .sheet(item: $editor) { draft in
            PersonForm(model: model, person: draft.person)
        }
        .sheet(item: $customerPage) { person in
            CustomerPage(model: model, person: person)
        }
    }

    private var rows: [Person] {
        model.people(of: filter)
    }

    private var controls: some View {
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
            Button("+ Человек") {
                editor = PersonEditor(person: nil)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("person-add")
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Имя")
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
            title: filter == nil ? "Людей пока нет" : "Здесь пусто",
            systemImage: "person.2",
            description: filter == nil
                ? "Нажмите «+ Человек», чтобы добавить."
                : "Нет людей этого типа."
        )
    }

    private func row(_ person: Person, companyNames: [String: String], cardCounts: [String: Int]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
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
    @State private var name: String
    @State private var kind: PersonKind
    @State private var email: String
    @State private var phone: String
    @State private var note: String
    @State private var companyID: String

    init(model: DeskModel, person: Person) {
        self.model = model
        self.person = person
        _name = State(initialValue: person.name)
        _kind = State(initialValue: person.kind)
        _email = State(initialValue: person.email ?? "")
        _phone = State(initialValue: person.phone ?? "")
        _note = State(initialValue: person.note ?? "")
        _companyID = State(initialValue: person.companyID ?? "")
    }

    private var changed: Bool {
        name != person.name
            || kind != person.kind
            || email != (person.email ?? "")
            || phone != (person.phone ?? "")
            || note != (person.note ?? "")
            || companyID != (person.companyID ?? "")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let cards = model.cards(ofCustomer: person.name)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(person.name)
                    .font(.title2.bold())
                Text(person.kind.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                Spacer(minLength: 8)
                Button("Сохранить") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!changed || !canSave)
                .help(!canSave
                    ? "Впишите имя"
                    : (changed ? "Сохранить изменения" : "Изменений нет"))
                .accessibilityIdentifier("person-page-save")
                Button("Закрыть") { dismiss() }
                    .keyboardShortcut(.cancelAction)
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
                        noteLines: 2 ... 4
                    )
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 260)
            Divider()
            if person.kind == .customer {
                if cards.isEmpty {
                    ContentUnavailableView(
                        "Задач пока нет",
                        systemImage: "tray",
                        description: Text("Заказчик не указан ни в одной задаче.")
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
                                            Text(card.id)
                                                .font(.caption.monospaced())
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
    }

    private func save() {
        model.updatePerson(
            person.id,
            name: name,
            kind: kind,
            email: email,
            phone: phone,
            note: note,
            companyID: companyID.isEmpty ? nil : companyID
        )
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
    @State private var name: String
    @State private var kind: PersonKind
    @State private var email: String
    @State private var phone: String
    @State private var note: String
    @State private var companyID: String

    init(model: DeskModel, person: Person?) {
        self.model = model
        self.person = person
        _name = State(initialValue: person?.name ?? "")
        _kind = State(initialValue: person?.kind ?? .employee)
        _email = State(initialValue: person?.email ?? "")
        _phone = State(initialValue: person?.phone ?? "")
        _note = State(initialValue: person?.note ?? "")
        _companyID = State(initialValue: person?.companyID ?? "")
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
                    noteLines: 3 ... 6
                )
            }
            HStack {
                Button("Отмена", role: .cancel) {
                    dismiss()
                }
                Spacer()
                Button(person == nil ? "Добавить" : "Сохранить") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Впишите имя"
                    : "Сохранить человека")
                .accessibilityIdentifier("person-form-save")
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 360)
    }

    private func save() {
        if let person {
            model.updatePerson(
                person.id,
                name: name,
                kind: kind,
                email: email,
                phone: phone,
                note: note,
                companyID: companyID.isEmpty ? nil : companyID
            )
        } else {
            model.addPerson(
                name: name,
                kind: kind,
                email: email,
                phone: phone,
                note: note,
                companyID: companyID.isEmpty ? nil : companyID
            )
        }
        dismiss()
    }
}
