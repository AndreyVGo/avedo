import DeskCore
import SwiftUI

struct CompaniesView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var filter: CompanyKind?
    @DeskState private var editor: CompanyEditor?
    @DeskState private var page: Company?

    var body: some View {
        let companies = rows
        let counts = model.companyCounts()
        return DirectoryScaffold(
            items: companies,
            controls: { controls },
            header: { headerRow },
            row: { company in
                row(
                    company,
                    peopleCount: counts.people[company.id] ?? 0,
                    contractCount: counts.contracts[company.id] ?? 0
                )
            },
            empty: { emptyState }
        )
        .sheet(item: $editor) { draft in
            CompanyForm(model: model, company: draft.company)
        }
        .sheet(item: $page) { company in
            CompanyPage(model: model, company: company)
        }
    }

    private var rows: [Company] {
        model.companies(of: filter)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Тип", selection: $filter) {
                Text("Все").tag(CompanyKind?.none)
                ForEach(CompanyKind.allCases) { kind in
                    Text(kind.pluralTitle).tag(Optional(kind))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)
            .accessibilityLabel("Тип компании")
            .accessibilityIdentifier("companies-filter")
            Spacer(minLength: 8)
            Button("+ Компания") {
                editor = CompanyEditor(company: nil)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("company-add")
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Компания")
            DirectoryHeaderCell("Контакты", width: 170)
            DirectoryHeaderCell("Контактов", width: 48, alignment: .trailing)
            DirectoryHeaderCell("Проектов", width: 60, alignment: .trailing)
            DirectoryHeaderCell("", width: 24, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var emptyState: some View {
        DirectoryEmptyState(
            title: filter == nil ? "Компаний пока нет" : "Здесь пусто",
            systemImage: "building.2",
            description: filter == nil
                ? "Нажмите «+ Компания», чтобы добавить."
                : "Нет компаний этого типа."
        )
    }

    private func row(_ company: Company, peopleCount: Int, contractCount: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(company.name)
                        .lineLimit(1)
                    Text(company.kind.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                        .fixedSize()
                }
                if let note = company.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let email = company.email {
                    Text(email)
                        .font(.callout)
                        .lineLimit(1)
                }
                if let phone = company.phone {
                    Text(phone)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if company.email == nil && company.phone == nil {
                    Text("—")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 170, alignment: .leading)
            Text("\(peopleCount)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
            Text("\(contractCount)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            EllipsisMenu(label: "Действия с \(company.name)", identifier: "company-menu-\(company.id)") {
                Button("Карточка компании") {
                    page = company
                }
                Button("Изменить") {
                    editor = CompanyEditor(company: company)
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deleteCompany(company.id)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { page = company }
        .help("Открыть карточку компании")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("company-\(company.id)")
    }
}

private struct CompanyEditor: Identifiable {
    let id = UUID()
    let company: Company?
}

private struct CompanyForm: View {
    @ObservedObject var model: DeskModel
    let company: Company?
    @Environment(\.dismiss) private var dismiss
    @DeskState private var name: String
    @DeskState private var kind: CompanyKind
    @DeskState private var email: String
    @DeskState private var phone: String
    @DeskState private var note: String

    init(model: DeskModel, company: Company?) {
        self.model = model
        self.company = company
        _name = DeskState(initialValue: company?.name ?? "")
        _kind = DeskState(initialValue: company?.kind ?? .customer)
        _email = DeskState(initialValue: company?.email ?? "")
        _phone = DeskState(initialValue: company?.phone ?? "")
        _note = DeskState(initialValue: company?.note ?? "")
    }

    var body: some View {
        Form {
            Section("Компания") {
                CompanyFieldsForm.content(
                    name: $name,
                    kind: $kind,
                    email: $email,
                    phone: $phone,
                    note: $note,
                    prefix: "company-form",
                    noteLines: 3 ... 6
                )
            }
            HStack {
                Button("Отмена", role: .cancel) {
                    dismiss()
                }
                Spacer()
                Button(company == nil ? "Добавить" : "Сохранить") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Впишите название компании"
                    : "Сохранить компанию")
                .accessibilityIdentifier("company-form-save")
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 360)
    }

    private func save() {
        if let company {
            model.updateCompany(company.id, name: name, kind: kind, email: email, phone: phone, note: note)
        } else {
            model.addCompany(name: name, kind: kind, email: email, phone: phone, note: note)
        }
        dismiss()
    }
}

private struct CompanyPage: View {
    @ObservedObject var model: DeskModel
    var company: Company
    @Environment(\.dismiss) private var dismiss
    @DeskState private var name: String
    @DeskState private var kind: CompanyKind
    @DeskState private var email: String
    @DeskState private var phone: String
    @DeskState private var note: String

    init(model: DeskModel, company: Company) {
        self.model = model
        self.company = company
        _name = DeskState(initialValue: company.name)
        _kind = DeskState(initialValue: company.kind)
        _email = DeskState(initialValue: company.email ?? "")
        _phone = DeskState(initialValue: company.phone ?? "")
        _note = DeskState(initialValue: company.note ?? "")
    }

    private var changed: Bool {
        name != company.name
            || kind != company.kind
            || email != (company.email ?? "")
            || phone != (company.phone ?? "")
            || note != (company.note ?? "")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let people = model.people(ofCompany: company.id)
        let contracts = model.contracts(ofCompany: company.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(company.name)
                    .font(.title2.bold())
                Text(company.kind.title)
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
                    ? "Впишите название компании"
                    : (changed ? "Сохранить изменения компании" : "Изменений нет"))
                .accessibilityIdentifier("company-page-save")
                Button("Закрыть") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            Form {
                Section("Компания") {
                    CompanyFieldsForm.content(
                        name: $name,
                        kind: $kind,
                        email: $email,
                        phone: $phone,
                        note: $note,
                        prefix: "company-page",
                        noteLines: 2 ... 4
                    )
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 240)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                PanelBox(title: "Контакты", count: people.count) {
                    if people.isEmpty {
                        Text("Контактов компании пока нет.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(people) { person in
                        HStack(spacing: 8) {
                            Image(systemName: "person")
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                            Text(person.name)
                            Spacer(minLength: 8)
                            Text(person.kind.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                PanelBox(title: "Проекты", count: contracts.count) {
                    if contracts.isEmpty {
                        Text("Проектов с этой компанией пока нет.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(contracts) { node in
                        let counts = model.contractChildCounts(node.id)
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(node.title)
                                Text("доп. соглашений: \(counts.amendments) · эпиков: \(counts.epics)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 560, alignment: .topLeading)
        .accessibilityIdentifier("company-page-\(company.id)")
    }

    private func save() {
        model.updateCompany(company.id, name: name, kind: kind, email: email, phone: phone, note: note)
    }
}
