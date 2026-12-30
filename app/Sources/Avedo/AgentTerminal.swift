import AppKit
import SwiftUI

struct AgentTerminal: NSViewRepresentable {
    var text: String
    var onInput: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onInput: onInput)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let textView = scroll.documentView as? TerminalTextView else {
            let view = TerminalTextView()
            view.drawsBackground = true
            view.isRichText = false
            view.isEditable = true
            view.isSelectable = true
            view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            view.textContainerInset = NSSize(width: 4, height: 4)
            view.string = text
            view.onInput = context.coordinator.onInput
            scroll.documentView = view
            return scroll
        }
        textView.onInput = context.coordinator.onInput
        textView.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onInput = onInput
        guard let textView = scroll.documentView as? TerminalTextView else { return }
        textView.onInput = onInput
        guard textView.string != text else { return }
        textView.string = text
        textView.scrollToEndOfDocument(nil)
    }

    final class Coordinator {
        var onInput: (String) -> Void

        init(onInput: @escaping (String) -> Void) {
            self.onInput = onInput
        }
    }
}

private final class TerminalTextView: NSTextView {
    var onInput: ((String) -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }
        guard let chars = event.characters, !chars.isEmpty else { return }
        onInput?(chars.replacingOccurrences(of: "\r", with: "\n"))
    }
}
