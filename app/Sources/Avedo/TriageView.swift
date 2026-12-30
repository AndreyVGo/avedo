import AppKit
import AvedoCore
import SwiftUI

/// Раздел «Разобрать»: новые задачи из «Напоминаний», которым нужен родитель.
struct TriageView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var searchText = ""

    var body: some View {
        let cards = model.triageCards()
        let visible = visibleCards(cards)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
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
        .padding(.horizontal, AvedoSpacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func visibleCards(_ cards: [WorkCard]) -> [WorkCard] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return cards.filter { card in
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
    @ObservedObject var model: AvedoModel
    var card: WorkCard

    var body: some View {
        let destinations = model.treeDestinations(for: card.id)
        HStack(alignment: .center, spacing: 10) {
            Button {
                model.move(card.id, to: card.column == .done ? .work : .done)
            } label: {
                Image(systemName: card.column == .done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(card.column == .done ? "Вернуть в работу" : "Закрыть задачу")
            .accessibilityLabel(card.column == .done ? "Вернуть в работу" : "Закрыть задачу")
            .accessibilityIdentifier("triage-status-\(card.id)")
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
                    statusActions
                    Button("Оставить без привязки") { model.triageMoveToRoot(card.id) }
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
            statusActions
            parentActions(destinations: destinations)
            Button("Оставить без привязки") { model.triageMoveToRoot(card.id) }
                .accessibilityIdentifier("triage-root-\(card.id)")
        }
    }

    @ViewBuilder
    private var statusActions: some View {
        Menu("Статус") {
            ForEach(WorkColumn.allCases) { column in
                Button {
                    model.move(card.id, to: column)
                } label: {
                    HStack {
                        Text(verbatim: column.title)
                        if card.column == column {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("triage-status-menu-\(card.id)")
    }

    private var metaRow: some View {
        HStack(spacing: 6) {
            if let branch = card.branches.first {
                TaskMetaChip(icon: "folder", text: branch.name)
            }
            if let who = card.who?.trimmingCharacters(in: .whitespacesAndNewlines), !who.isEmpty {
                TaskMetaChip(icon: nil, text: who)
            }
            if !card.letters.isEmpty {
                TaskCountIcon(symbol: "envelope", count: card.letters.count)
            }
            if !card.notes.isEmpty {
                TaskCountIcon(symbol: "note.text", count: card.notes.count)
            }
            if !card.artifacts.isEmpty {
                TaskCountIcon(symbol: "paperclip", count: card.artifacts.count)
            }
            if card.comments > 0 {
                TaskCountIcon(symbol: "bubble.left", count: card.comments)
            }
            HStack(spacing: 4) {
                Circle()
                    .fill(TaskStyle.columnColor(card.column))
                    .frame(width: 6, height: 6)
                Text(verbatim: card.column.title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            TaskQuadrantBadge(quadrant: card.quadrant)
        }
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
}
