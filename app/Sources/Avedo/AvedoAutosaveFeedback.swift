import AvedoCore
import SwiftUI

/// Компактный статус автосохранения формы рядом с кнопкой закрытия:
/// «Сохранение…», «Сохранено» или «Не сохранено» с причиной и одним шагом
/// отмены. Длинных пояснений не добавляет.
struct AvedoAutosaveFeedback: View {
    var state: AvedoAutosaveState
    var canUndo: Bool
    var identifier: String
    var onUndo: () -> Void
    var showsUndo: Bool = true

    var body: some View {
        HStack(spacing: 8) {
            if state.isPending {
                ProgressView()
                    .controlSize(.small)
            }
            if let statusText {
                Text(LocalizedStringKey(statusText))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(identifier)-auto-status")
            }
            if let reason {
                Text(verbatim: reason)
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("\(identifier)-auto-error")
            }
            if showsUndo && (state != .idle || canUndo) {
                Button("Отменить", action: onUndo)
                    .buttonStyle(.borderless)
                    .disabled(!canUndo)
                    .accessibilityIdentifier("\(identifier)-auto-undo")
            }
        }
    }

    private var statusText: String? {
        switch state {
        case .idle:
            nil
        case .pending:
            "Сохранение…"
        case .saved:
            "Сохранено"
        case .invalid, .failed:
            "Не сохранено"
        }
    }

    private var reason: String? {
        state.reason
    }
}
