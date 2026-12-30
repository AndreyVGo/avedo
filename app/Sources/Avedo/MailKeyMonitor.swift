import AppKit
import SwiftUI

/// Совместимая с macOS 13 замена `onKeyPress` для списка почты:
/// локальный монитор клавиш активен только пока ключевое окно — окно Avedo
/// и фокус не находится в текстовом поле.
struct MailKeyMonitor: NSViewRepresentable {
    var onKey: (NSEvent) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var onKey: ((NSEvent) -> Bool)?
        var monitor: Any?
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onKey = onKey
        guard coordinator.monitor == nil else { return }
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak coordinator, weak nsView] event in
            guard let coordinator,
                  let nsView,
                  nsView.window?.isKeyWindow == true else {
                return event
            }
            if nsView.window?.firstResponder is NSTextView {
                return event
            }
            return coordinator.onKey?(event) == true ? nil : event
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor {
            NSEvent.removeMonitor(monitor)
            coordinator.monitor = nil
        }
        coordinator.onKey = nil
    }
}
