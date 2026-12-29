import DeskCore
import SwiftUI

struct SidebarView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var waitingExpanded = false

    private static let primarySections: [DeskCore.Section] = [.today, .tasks, .mail, .calendar]
    private static let directorySections: [DeskCore.Section] = [.contracts, .companies, .people]
    private static let serviceSections: [DeskCore.Section] = [.analytics, .setup]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                sectionGroup("Основное") {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 6),
                            GridItem(.flexible(), spacing: 6),
                        ],
                        spacing: 6
                    ) {
                        ForEach(Self.primarySections.filter { model.isSectionVisible($0) }) { section in
                            sectionRow(section)
                        }
                    }
                    .padding(.horizontal, 2)
                    if model.isSectionVisible(.triage) {
                        sectionRow(.triage)
                            .padding(.horizontal, 2)
                    }
                }
                if model.isSectionVisible(.notes) || model.isSectionVisible(.artifacts) {
                    sectionGroup("Знания") {
                        if model.isSectionVisible(.notes) {
                            sectionRow(.notes)
                        }
                        if model.isSectionVisible(.artifacts) {
                            sectionRow(.artifacts)
                        }
                    }
                }
                let visibleDirectories = Self.directorySections.filter { model.isSectionVisible($0) }
                if !visibleDirectories.isEmpty {
                    sectionGroup("Справочники") {
                        ForEach(visibleDirectories) { section in
                            sectionRow(section)
                        }
                    }
                }
                let visibleService = Self.serviceSections.filter { model.isSectionVisible($0) }
                if !visibleService.isEmpty {
                    sectionGroup("Служебное") {
                        ForEach(visibleService) { section in
                            sectionRow(section)
                        }
                    }
                }
                Divider()
                waitingGroup
                if let note = model.storageNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                        .accessibilityIdentifier("storage-note")
                }
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Разделы")
    }

    private func sectionGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(title))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            content()
        }
    }

    private func sectionRow(_ section: DeskCore.Section) -> some View {
        SidebarSectionButton(
            section: section,
            badge: SidebarStats.badge(model: model, section: section),
            selected: model.place.section == section
        ) {
            model.show(section: section)
        }
    }

    private var waitingGroup: some View {
        let items = model.waiting
        return VStack(alignment: .leading, spacing: 2) {
            if !items.isEmpty {
                Button {
                    waitingExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: waitingExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 12, height: 12)
                        Text("Ждут вас")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(verbatim: "\(items.count)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(nsColor: .labelColor).opacity(0.08), in: Capsule())
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ждут вас")
                .accessibilityValue("\(items.count)")
                .accessibilityIdentifier("sidebar-waiting-toggle")
            }
            if waitingExpanded {
                ForEach(items) { item in
                    waitingRow(item)
                }
            }
        }
    }

    private func waitingRow(_ item: WaitingItem) -> some View {
        let selected = model.place.cardID == item.id
        return Button {
            model.open(item.id)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: waitingSymbol(item))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.title)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.accentColor : Color(nsColor: .labelColor))
                        .multilineTextAlignment(.leading)
                    Text(waitingKicker(item))
                        .font(.caption)
                        .foregroundStyle(selected ? Color.accentColor.opacity(0.85) : Color.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selected ? Color.accentColor.opacity(0.16) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
        }
        .buttonStyle(.plain)
        .help(item.id)
        .accessibilityLabel(item.title)
        .accessibilityIdentifier("waiting-\(item.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func waitingSymbol(_ item: WaitingItem) -> String {
        if let decision = model.decision(item.id) {
            if model.answers[decision.id] == nil, decision.blocked {
                return "exclamationmark.circle"
            }
            return "questionmark.circle"
        }
        return "checklist"
    }

    private func waitingKicker(_ item: WaitingItem) -> String {
        if let card = model.card(item.id) {
            return card.column.title
        }
        if let decision = model.decision(item.id) {
            return model.answers[decision.id] == nil ? decision.kind : "Решено"
        }
        return item.id
    }
}

private struct SidebarSectionButton: View {
    let section: DeskCore.Section
    let badge: Int?
    let selected: Bool
    let action: () -> Void

    @DeskState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: Self.symbol(section))
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 16)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                Text(section.title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
                Spacer(minLength: 2)
                if let badge {
                    Text("\(badge)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(badgeBackground, in: Capsule())
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(section.title)
        .accessibilityIdentifier("section-\(section.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var rowBackground: Color {
        if selected { return Color.accentColor.opacity(0.16) }
        if hovering { return Color(nsColor: .labelColor).opacity(0.07) }
        return .clear
    }

    private var badgeBackground: Color {
        if selected { return Color.accentColor.opacity(0.14) }
        return Color(nsColor: .labelColor).opacity(0.08)
    }

    private static func symbol(_ section: DeskCore.Section) -> String {
        switch section {
        case .today: "sun.max"
        case .tasks: "checklist"
        case .triage: "tray"
        case .contracts: "doc.text"
        case .companies: "building.2"
        case .people: "person.2"
        case .analytics: "chart.bar"
        case .setup: "gearshape"
        case .calendar: "calendar"
        case .mail: "envelope"
        case .notes: "note.text"
        case .artifacts: "paperclip"
        }
    }
}

@MainActor
private enum SidebarStats {
    static func badge(model: DeskModel, section: DeskCore.Section) -> Int? {
        switch section {
        case .tasks:
            let active = model.visibleColumns
                .filter { $0 != .done }
                .reduce(0) { $0 + model.boardCards(in: $1).count }
            return active > 0 ? active : nil
        case .triage:
            let waiting = model.triageCount
            return waiting > 0 ? waiting : nil
        case .mail:
            guard case .connected(let picture) = model.mailLink else { return nil }
            let unread = picture.mailboxes
                .filter { $0.inbox && $0.account != MailIdentity.smartUnreadAccount }
                .reduce(0) { $0 + $1.unread }
            return unread > 0 ? unread : nil
        case .calendar:
            guard case .connected(let day) = model.calendarLink else { return nil }
            return day.events.isEmpty ? nil : day.events.count
        default:
            return nil
        }
    }
}
