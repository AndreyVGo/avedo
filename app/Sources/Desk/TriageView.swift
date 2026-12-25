import DeskCore
import SwiftUI

/// Раздел «Разобрать»: новые задачи из «Напоминаний», которым нужен родитель.
struct TriageView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        let cards = model.triageCards()
        Group {
            if cards.isEmpty {
                DeskPlaceholder(
                    title: "Новых задач нет",
                    systemImage: "tray",
                    message: "Напоминания из списка «Avedo» появятся здесь."
                )
                .accessibilityIdentifier("triage-empty")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(cards) { card in
                            TriageRow(model: model, card: card)
                            Divider()
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct TriageRow: View {
    @ObservedObject var model: DeskModel
    var card: WorkCard

    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.open(card.id)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: card.column == .done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                    Text(card.title)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(card.column.title)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(card.title)
            .accessibilityIdentifier("triage-\(card.id)")

            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 18, height: 18)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Действия с задачей")
            .accessibilityIdentifier("triage-menu-\(card.id)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contextMenu {
            actions
        }
    }

    @ViewBuilder
    private var actions: some View {
        let destinations = model.treeDestinations(for: card.id)
        if destinations.isEmpty {
            Button("Сделать подзадачей") {}
                .disabled(true)
        } else {
            Menu("Сделать подзадачей") {
                ForEach(destinations) { destination in
                    Button(destination.title) {
                        model.triageMakeSubtask(card.id, of: destination.id)
                    }
                }
            }
            .accessibilityIdentifier("triage-subtask-\(card.id)")
        }
        Button("В корень") {
            model.triageMoveToRoot(card.id)
        }
        .accessibilityIdentifier("triage-root-\(card.id)")
    }
}
