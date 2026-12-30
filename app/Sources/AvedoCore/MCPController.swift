import Combine
import Foundation

/// Держит локальный MCP-сервер в соответствии с тумблером `mcpEnabled`.
/// Выключенный MCP не создаёт ни сокета, ни файла токена.
@MainActor
public final class AvedoMCPController {
    public let directory: URL
    private weak var model: AvedoModel?
    private var server: MCPLocalAPIServer?
    private var subscription: AnyCancellable?

    public init(directory: URL = AvedoMCPController.defaultDirectory()) {
        self.directory = directory
    }

    public nonisolated static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("Avedo", isDirectory: true)
    }

    public func attach(model: AvedoModel, observe: Bool = true) {
        if self.model === model, subscription != nil { return }
        self.model = model
        if observe {
            subscription = model.$mcpEnabled
                .dropFirst()
                .sink { [weak self] enabled in
                    Task { @MainActor in
                        self?.apply(enabled: enabled)
                    }
                }
        }
        apply(enabled: model.mcpEnabled)
    }

    /// Останавливает сервер и убирает сокет/токен; вызывается при выходе.
    public func stop() {
        subscription?.cancel()
        subscription = nil
        stopServer()
        model?.setMCPStatus(.off)
    }

    public func detach() {
        stop()
        model = nil
    }

    private func apply(enabled: Bool) {
        if enabled {
            startServerIfNeeded()
        } else {
            stopServer()
            model?.setMCPStatus(.off)
        }
    }

    private func startServerIfNeeded() {
        if let server, server.isRunning { return }
        let server = MCPLocalAPIServer(directory: directory)
        server.handler = { [weak model] request in
            guard let model else {
                return .failure(
                    MCPWireErrorCode.unavailable,
                    deskLocalized("Avedo недоступен.")
                )
            }
            return await MainActor.run {
                model.mcpHandle(request)
            }
        }
        do {
            try server.start()
            self.server = server
            model?.setMCPStatus(.running)
        } catch {
            self.server = nil
            model?.setMCPStatus(.error(error.localizedDescription))
        }
    }

    private func stopServer() {
        server?.stop()
        server = nil
    }
}
