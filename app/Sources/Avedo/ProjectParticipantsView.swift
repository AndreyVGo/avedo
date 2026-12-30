import AvedoCore
import SwiftUI

/// Секция «Участники» в карточке проекта: компании и контакты с ролью
/// в этом проекте. Работает с черновиком карточки, который сохраняется сам.
struct ProjectParticipantsSection: View {
    @ObservedObject var model: AvedoModel
    @Binding var participants: [ProjectParticipant]
    @AvedoState private var showsPicker = false
    @AvedoState private var query = ""
    @AvedoState private var debouncedQuery = ""
    @AvedoState private var visibleLimit = AvedoPaging.pickerPageSize
    @AvedoState private var undo: ParticipantUndo?

    private struct ParticipantUndo: Equatable {
        let id = UUID()
        let message: String
        let snapshot: [ProjectParticipant]
    }

    var body: some View {
        PanelBox(title: "Участники", count: participants.isEmpty ? nil : participants.count) {
            VStack(alignment: .leading, spacing: 6) {
                if participants.isEmpty {
                    Text("Участников нет")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("project-participants-empty")
                } else {
                    header
                    if participants.count > 20 {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                participantRows
                            }
                        }
                        .frame(maxHeight: 320)
                        .accessibilityIdentifier("project-participants-scroll")
                    } else {
                        participantRows
                    }
                }
                Button {
                    query = ""
                    debouncedQuery = ""
                    visibleLimit = AvedoPaging.pickerPageSize
                    showsPicker = true
                } label: {
                    Label("Добавить участника", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("project-participants-add")
                .popover(isPresented: $showsPicker, arrowEdge: .bottom) {
                    picker
                }
                if let undo {
                    HStack(spacing: 8) {
                        Text(LocalizedStringKey(undo.message))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Вернуть") {
                            participants = undo.snapshot
                            self.undo = nil
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("project-participants-undo")
                    }
                    .padding(.top, 2)
                    .accessibilityIdentifier("project-participants-undo-bar")
                }
            }
        }
        .accessibilityIdentifier("project-participants")
        .task(id: undo?.id) {
            guard let current = undo else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if undo?.id == current.id {
                undo = nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Text("Участник")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Роль в проекте")
                .frame(width: 128, alignment: .leading)
            Spacer().frame(width: 22)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.top, 1)
    }

    @ViewBuilder
    private var participantRows: some View {
        ForEach(participants) { participant in
            participantRow(participant)
            if participant.id != participants.last?.id {
                Divider()
            }
        }
    }

    private func participantRow(_ participant: ProjectParticipant) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: participant.kind == .company ? "building.2" : "person")
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.projectParticipantName(participant) ?? "—")
                    .lineLimit(1)
                if participant.kind == .person {
                    Text(personSubtitle(participant.entityID))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Picker("Роль в проекте", selection: roleBinding(participant)) {
                ForEach(ProjectRole.allowed(for: participant.kind)) { role in
                    Text(role.title).tag(role)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 128, alignment: .leading)
            .accessibilityLabel("Роль в проекте")
            .accessibilityIdentifier("project-participant-role-\(participant.id)")

            Button {
                remove(participant.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help("Убрать участника из проекта")
            .accessibilityLabel("Убрать участника")
            .accessibilityIdentifier("project-participant-remove-\(participant.id)")
        }
        .padding(.vertical, 2)
    }

    private func roleBinding(_ participant: ProjectParticipant) -> Binding<ProjectRole> {
        Binding(
            get: { participants.first { $0.id == participant.id }?.role ?? participant.role },
            set: { newRole in
                guard let index = participants.firstIndex(where: { $0.id == participant.id }) else { return }
                participants[index].role = newRole
            }
        )
    }

    private func personSubtitle(_ id: String) -> String {
        guard let person = model.people.first(where: { $0.id == id }),
              let companyID = person.companyID,
              let company = model.company(companyID) else {
            return deskLocalized("Без компании")
        }
        return company.name
    }

    private func remove(_ id: String) {
        guard let participant = participants.first(where: { $0.id == id }) else { return }
        let snapshot = participants
        let message: String
        if participant.kind == .company {
            let name = model.company(participant.entityID)?.name ?? ""
            message = String(format: deskLocalized("Компания «%@» убрана"), name)
        } else if let person = model.people.first(where: { $0.id == participant.entityID }),
                  let companyID = person.companyID,
                  participants.contains(where: { $0.kind == .company && $0.entityID == companyID }) {
            message = deskLocalized("Контакт убран · компания осталась")
        } else {
            message = deskLocalized("Контакт убран")
        }
        participants.removeAll { $0.id == id }
        undo = ParticipantUndo(message: message, snapshot: snapshot)
    }

    // MARK: - Поповер выбора участников

    private var picker: some View {
        let companiesPage = model.companyPage(query: debouncedQuery, offset: 0, limit: visibleLimit)
        let peoplePage = model.personPage(query: debouncedQuery, offset: 0, limit: visibleLimit)
        let hasMore = companiesPage.hasMore || peoplePage.hasMore
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Найти компанию или контакт", text: $query)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("project-participant-search")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !companiesPage.items.isEmpty {
                        sectionTitle("Компании")
                        ForEach(companiesPage.items) { company in
                            companyOption(company)
                        }
                    }
                    if !peoplePage.items.isEmpty {
                        sectionTitle("Контакты")
                        ForEach(peoplePage.items) { person in
                            personOption(person)
                        }
                    }
                    if companiesPage.items.isEmpty && peoplePage.items.isEmpty {
                        Text("Ничего не найдено")
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .accessibilityIdentifier("project-participant-empty")
                    }
                    if hasMore {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                        .onAppear {
                            visibleLimit += AvedoPaging.pickerPageSize
                        }
                        .accessibilityIdentifier("project-participant-load-more")
                    }
                }
            }
            .frame(maxHeight: 292)
            Divider()
            HStack {
                Spacer()
                Button("Готово") { showsPicker = false }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("project-participant-done")
            }
            .padding(8)
        }
        .frame(width: 340)
        .task(id: query) {
            guard query != debouncedQuery else { return }
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            debouncedQuery = query
            visibleLimit = AvedoPaging.pickerPageSize
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 3)
    }

    private func companyOption(_ company: Company) -> some View {
        let selected = contains(kind: .company, id: company.id)
        return optionRow(
            selected: selected,
            name: company.name,
            subtitle: nil,
            kindTitle: company.kind.title,
            identifier: "project-participant-company-\(company.id)"
        ) {
            toggle(kind: .company, id: company.id, role: .defaultRole(for: company.kind))
        }
    }

    private func personOption(_ person: Person) -> some View {
        let selected = contains(kind: .person, id: person.id)
        let subtitle = person.companyID.flatMap { model.company($0)?.name } ?? deskLocalized("Без компании")
        return optionRow(
            selected: selected,
            name: person.name,
            subtitle: subtitle,
            kindTitle: person.kind.title,
            identifier: "project-participant-person-\(person.id)"
        ) {
            toggle(kind: .person, id: person.id, role: .defaultRole(for: person.kind))
        }
    }

    private func optionRow(
        selected: Bool,
        name: String,
        subtitle: String?,
        kindTitle: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(LocalizedStringKey(kindTitle))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(selected ? "selected" : "")
    }

    private func contains(kind: ProjectParticipant.EntityKind, id: String) -> Bool {
        participants.contains { $0.kind == kind && $0.entityID == id }
    }

    private func toggle(kind: ProjectParticipant.EntityKind, id: String, role: ProjectRole) {
        if contains(kind: kind, id: id) {
            guard let participant = participants.first(where: { $0.kind == kind && $0.entityID == id }) else { return }
            participants.removeAll { $0.id == participant.id }
            return
        }
        undo = nil
        participants.append(ProjectParticipant(kind: kind, entityID: id, role: role))
        if kind == .person,
           let person = model.people.first(where: { $0.id == id }),
           let companyID = person.companyID,
           let company = model.company(companyID),
           !contains(kind: .company, id: companyID) {
            participants.append(
                ProjectParticipant(kind: .company, entityID: companyID, role: .defaultRole(for: company.kind))
            )
        }
    }
}
