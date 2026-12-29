import AppKit
import DeskCore
import SwiftUI

/// Раздел «Разобрать»: новые задачи из «Напоминаний», которым нужен родитель.
struct TriageView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var filter: Filter = .all
    @DeskState private var searchText = ""

    private enum Filter: String, CaseIterable, Identifiable {
        case all
        case open
        case closed

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: deskLocalized("Все")
            case .open: deskLocalized("Новые")
            case .closed: deskLocalized("Закрытые")
            }
        }
    }

    var body: some View {
        let cards = model.triageCards()
        let openCount = cards.filter { $0.column != .done }.count
        let closedCount = cards.count - openCount
        let visible = visibleCards(cards)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Picker("Фильтр очереди", selection: $filter) {
                    Text("\(Filter.all.title) \(cards.count)").tag(Filter.all)
                    Text("\(Filter.open.title) \(openCount)").tag(Filter.open)
                    Text("\(Filter.closed.title) \(closedCount)").tag(Filter.closed)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 268)
                .accessibilityLabel("Фильтр очереди")
                .accessibilityIdentifier("triage-filter")
                Spacer(minLength: 8)
                searchField
            }
            .padding(.top, 2)
            .padding(.bottom, 12)

            if cards.isEmpty {
                emptyState(
                    title: deskLocalized("Разобрать нечего"),
                    systemImage: "tray",
                    identifier: "triage-empty"
                )
            } else if visible.isEmpty {
                emptyState(
                    title: deskLocalized("Ничего не найдено"),
                    systemImage: "magnifyingglass",
                    identifier: "triage-filter-empty"
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(visible) { card in
                            TriageRow(model: model, card: card)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, DeskSpacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func visibleCards(_ cards: [WorkCard]) -> [WorkCard] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return cards.filter { card in
            switch filter {
            case .all: break
            case .open: if card.column == .done { return false }
            case .closed: if card.column != .done { return false }
            }
            guard !query.isEmpty else { return true }
            if card.title.lowercased().contains(query) { return true }
            if let branch = card.branches.first?.name.lowercased(), branch.contains(query) { return true }
            if let who = card.who?.lowercased(), who.contains(query) { return true }
            return false
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("Поиск в очереди", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityIdentifier("triage-search")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Очистить поиск")
                .accessibilityIdentifier("triage-search-clear")
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 220, height: 26)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
        )
    }

    private func emptyState(title: String, systemImage: String, identifier: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text(verbatim: title)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(identifier)
    }
}

private struct TriageRow: View {
    @ObservedObject var model: DeskModel
    var card: WorkCard

    var body: some View {
        let destinations = model.treeDestinations(for: card.id)
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: card.column == .done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    model.open(card.id)
                } label: {
                    Text(verbatim: card.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(card.title)
                .accessibilityIdentifier("triage-\(card.id)")
                metaRow
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Menu {
                    parentActions(destinations: destinations)
                } label: {
                    HStack(spacing: 4) {
                        Text("Родитель")
                            .font(.system(size: 11.5))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(destinations.isEmpty)
                .help("Сделать подзадачей")
                .accessibilityLabel("Сделать подзадачей")
                .accessibilityIdentifier("triage-subtask-\(card.id)")
                Menu {
                    Button("Открыть задачу") { model.open(card.id) }
                    Button("В корень") { model.triageMoveToRoot(card.id) }
                        .accessibilityIdentifier("triage-root-\(card.id)")
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13))
                        .frame(width: 26, height: 26)
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Действия с задачей")
                .accessibilityIdentifier("triage-menu-\(card.id)")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .opacity(card.column == .done ? 0.78 : 1)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.04), radius: 1, x: 0, y: 1)
        .contextMenu {
            Button("Открыть задачу") { model.open(card.id) }
            parentActions(destinations: destinations)
            Button("В корень") { model.triageMoveToRoot(card.id) }
                .accessibilityIdentifier("triage-root-\(card.id)")
        }
    }

    private var metaRow: some View {
        HStack(spacing: 6) {
            if let branch = card.branches.first {
                chip(icon: "folder", text: branch.name)
            }
            if let who = card.who?.trimmingCharacters(in: .whitespacesAndNewlines), !who.isEmpty {
                chip(icon: nil, text: who)
            }
            if !card.letters.isEmpty {
                countIcon("envelope", card.letters.count)
            }
            if !card.notes.isEmpty {
                countIcon("note.text", card.notes.count)
            }
            if !card.artifacts.isEmpty {
                countIcon("paperclip", card.artifacts.count)
            }
            if card.comments > 0 {
                countIcon("bubble.left", card.comments)
            }
            HStack(spacing: 4) {
                Circle()
                    .fill(taskColumnColor(card.column))
                    .frame(width: 6, height: 6)
                Text(verbatim: card.column.title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            quadrantBadge
        }
    }

    private var quadrantBadge: some View {
        let pair = quadrantColors(card.quadrant)
        return Text("Q\(card.quadrant)")
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(pair.foreground)
            .padding(.horizontal, 4)
            .frame(height: 17)
            .background(pair.background, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func chip(icon: String?, text: String) -> some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10))
            }
            Text(verbatim: text)
                .lineLimit(1)
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .frame(height: 18)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private func countIcon(_ symbol: String, _ count: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 10))
            Text("\(count)")
                .font(.system(size: 10.5))
        }
        .foregroundStyle(.tertiary)
    }

    @ViewBuilder
    private func parentActions(destinations: [TreeDestination]) -> some View {
        if destinations.isEmpty {
            Button("Нет доступных родителей") {}
                .disabled(true)
        } else {
            ForEach(destinations) { destination in
                Button(destination.title) {
                    model.triageMakeSubtask(card.id, of: destination.id)
                }
            }
        }
    }

    private func taskColumnColor(_ column: WorkColumn) -> Color {
        switch column {
        case .new: Color(nsColor: .secondaryLabelColor)
        case .back: Color(nsColor: .systemOrange)
        case .work: Color(nsColor: .systemGreen)
        case .wait: Color(nsColor: .systemBlue)
        case .done: Color(nsColor: .tertiaryLabelColor)
        }
    }

    private func quadrantColors(_ quadrant: Int) -> (foreground: Color, background: Color) {
        switch quadrant {
        case 1:
            (Color(nsColor: .systemOrange), Color(nsColor: .systemOrange).opacity(0.12))
        case 2:
            (Color(nsColor: .systemPurple), Color(nsColor: .systemPurple).opacity(0.12))
        case 3:
            (Color(nsColor: .systemTeal), Color(nsColor: .systemTeal).opacity(0.11))
        default:
            (Color(nsColor: .secondaryLabelColor), Color.primary.opacity(0.05))
        }
    }
}
