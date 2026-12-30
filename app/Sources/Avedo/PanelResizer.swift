import AppKit
import AvedoCore
import SwiftUI

/// Перетаскиваемая граница между панелями главного окна.
struct PanelResizer: View {
    var identifier: String
    var onDrag: (CGFloat) -> Void
    var onEnd: () -> Void
    var onReset: () -> Void
    @AvedoState private var hovering = false

    var body: some View {
        ZStack {
            Color(nsColor: .separatorColor)
                .frame(width: 1)
            Rectangle()
                .fill(hovering ? Color.accentColor.opacity(0.55) : Color.clear)
                .frame(width: 3)
        }
        .frame(width: 7)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .onDisappear {
            if hovering {
                NSCursor.pop()
                hovering = false
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    onDrag(value.translation.width)
                }
                .onEnded { _ in
                    onEnd()
                }
        )
        .onTapGesture(count: 2) {
            onReset()
        }
        .help(deskLocalized("Потяните, чтобы изменить ширину. Двойной клик — сбросить."))
        .accessibilityLabel(deskLocalized("Изменить ширину панели"))
        .accessibilityIdentifier(identifier)
    }
}
