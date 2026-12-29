import Darwin
import Foundation

enum MCPLocalAPIServerError: Error, LocalizedError {
    case socketPathTooLong
    case socketFailed(Int32)
    case bindFailed(Int32)
    case listenFailed(Int32)
    case tokenFailed

    var errorDescription: String? {
        switch self {
        case .socketPathTooLong:
            deskLocalized("Слишком длинный путь локального сокета MCP.")
        case .socketFailed, .bindFailed, .listenFailed:
            deskLocalized("Не удалось открыть локальный сокет MCP.")
        case .tokenFailed:
            deskLocalized("Не удалось сохранить токен MCP.")
        }
    }
}

/// Локальный read-only endpoint Avedo на Unix domain socket.
/// Слушает только `mcp.sock` в каталоге Application Support (0600),
/// проверяет владельца соединения (getpeereid) и ключ доступа из `mcp.auth` (0600).
/// Бизнес-логика — в замыкании `handler`, которое вызывает модель на главном акторе.
final class MCPLocalAPIServer: @unchecked Sendable {
    let directory: URL
    let socketURL: URL
    let tokenURL: URL
    var handler: (@Sendable (MCPAPIRequest) async -> MCPAPIOutcome)?

    private let lock = NSLock()
    private var token = ""
    private var source: DispatchSourceRead?
    private var started = false
    private let acceptQueue = DispatchQueue(label: "avedo.mcp.accept")
    private let clientQueue = DispatchQueue(
        label: "avedo.mcp.client",
        qos: .utility,
        attributes: .concurrent
    )
    private let tokenGenerator: () -> String

    init(
        directory: URL,
        tokenGenerator: @escaping () -> String = MCPLocalAPIServer.randomToken
    ) {
        self.directory = directory
        self.socketURL = directory.appendingPathComponent(MCPWireConstants.socketFileName)
        self.tokenURL = directory.appendingPathComponent(MCPWireConstants.authFileName)
        self.tokenGenerator = tokenGenerator
    }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return started
    }

    static func randomToken() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<32).map { _ in
            String(format: "%02x", UInt8.random(in: 0...UInt8.max, using: &generator))
        }.joined()
    }

    // MARK: - Запуск и остановка

    func start() throws {
        lock.lock()
        if started {
            lock.unlock()
            return
        }
        lock.unlock()

        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let newToken = tokenGenerator()
        try writeToken(newToken)

        unlink(socketURL.path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            try? fileManager.removeItem(at: tokenURL)
            throw MCPLocalAPIServerError.socketFailed(errno)
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = socketURL.path.utf8CString
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= capacity else {
            close(fd)
            try? fileManager.removeItem(at: tokenURL)
            throw MCPLocalAPIServerError.socketPathTooLong
        }
        withUnsafeMutablePointer(to: &addr.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
                pathBytes.withUnsafeBufferPointer { source in
                    guard let base = source.baseAddress else { return }
                    memset(destination, 0, capacity)
                    memcpy(destination, base, pathBytes.count)
                }
            }
        }
        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            close(fd)
            try? fileManager.removeItem(at: tokenURL)
            throw MCPLocalAPIServerError.bindFailed(code)
        }
        chmod(socketURL.path, 0o600)
        guard listen(fd, 16) == 0 else {
            let code = errno
            close(fd)
            unlink(socketURL.path)
            try? fileManager.removeItem(at: tokenURL)
            throw MCPLocalAPIServerError.listenFailed(code)
        }
        // Неблокирующий accept: источник читаемости может сработать несколько раз.
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        let newSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: acceptQueue)
        newSource.setEventHandler { [weak self] in
            self?.acceptPending(listenFD: fd)
        }
        newSource.setCancelHandler {
            close(fd)
        }
        lock.lock()
        token = newToken
        source = newSource
        started = true
        lock.unlock()
        newSource.resume()
    }

    func stop() {
        lock.lock()
        let current = source
        source = nil
        started = false
        token = ""
        lock.unlock()
        current?.cancel()
        unlink(socketURL.path)
        try? FileManager.default.removeItem(at: tokenURL)
    }

    private func writeToken(_ value: String) throws {
        let path = tokenURL.path
        let fd = open(path, O_CREAT | O_TRUNC | O_WRONLY, 0o600)
        guard fd >= 0 else { throw MCPLocalAPIServerError.tokenFailed }
        defer { close(fd) }
        guard fchmod(fd, 0o600) == 0 else { throw MCPLocalAPIServerError.tokenFailed }
        let data = Data(value.utf8)
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < data.count {
                let written = Darwin.write(fd, base.advanced(by: offset), data.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw MCPLocalAPIServerError.tokenFailed
                }
                offset += written
            }
        }
    }

    // MARK: - Приём соединений

    private func acceptPending(listenFD: Int32) {
        while true {
            let client = accept(listenFD, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            clientQueue.async { [weak self] in
                self?.handleClient(client)
            }
        }
    }

    private func handleClient(_ fd: Int32) {
        var ownedByTask = false
        defer { if !ownedByTask { close(fd) } }
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            return
        }
        var timeout = timeval(
            tv_sec: MCPWireConstants.clientTimeoutSeconds,
            tv_usec: 0
        )
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

        guard let line = readRequestLine(fd) else {
            _ = respond(fd, data: MCPWireJSON.failure(
                id: "",
                code: MCPWireErrorCode.invalidRequest,
                message: deskLocalized("Пустой или слишком большой запрос.")
            ))
            return
        }
        guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else {
            _ = respond(fd, data: MCPWireJSON.failure(
                id: "",
                code: MCPWireErrorCode.invalidRequest,
                message: deskLocalized("Запрос не является JSON-объектом.")
            ))
            return
        }
        let id = (object["id"] as? String) ?? ""
        let version = MCPArgumentReader.integer(object["v"]) ?? -1
        guard version == MCPWireConstants.version else {
            _ = respond(fd, data: MCPWireJSON.failure(
                id: id,
                code: MCPWireErrorCode.versionUnsupported,
                message: deskLocalized("Неподдерживаемая версия протокола MCP API.")
            ))
            return
        }
        let receivedToken = (object["auth"] as? String) ?? ""
        lock.lock()
        let expectedToken = token
        lock.unlock()
        guard Self.constantTimeEquals(receivedToken, expectedToken) else {
            _ = respond(fd, data: MCPWireJSON.failure(
                id: id,
                code: MCPWireErrorCode.unauthorized,
                message: deskLocalized("Неверный токен MCP.")
            ))
            return
        }
        guard let method = object["method"] as? String else {
            _ = respond(fd, data: MCPWireJSON.failure(
                id: id,
                code: MCPWireErrorCode.invalidRequest,
                message: deskLocalized("Не указан метод MCP API.")
            ))
            return
        }
        if method == MCPWireConstants.methodPing {
            _ = respond(fd, data: MCPWireJSON.success(
                id: id,
                value: ["status": "ok", "version": MCPWireConstants.version]
            ))
            return
        }
        guard method == MCPWireConstants.methodCall else {
            _ = respond(fd, data: MCPWireJSON.failure(
                id: id,
                code: MCPWireErrorCode.invalidRequest,
                message: deskLocalized("Неизвестный метод MCP API.")
            ))
            return
        }
        let tool = object["tool"] as? String
        let arguments = (object["arguments"] as? [String: Any]) ?? [:]
        let request = MCPAPIRequest(
            version: version,
            id: id,
            method: method,
            tool: tool,
            arguments: arguments
        )
        let handler = self.handler
        let descriptor = fd
        ownedByTask = true
        Task {
            let outcome: MCPAPIOutcome
            if let handler {
                outcome = await handler(request)
            } else {
                outcome = .failure(
                    MCPWireErrorCode.internalError,
                    deskLocalized("MCP-сервер Avedo не готов.")
                )
            }
            let data: Data?
            if let code = outcome.errorCode {
                data = MCPWireJSON.failure(
                    id: id,
                    code: code,
                    message: outcome.errorMessage ?? deskLocalized("Ошибка MCP.")
                )
            } else {
                data = MCPWireJSON.success(id: id, value: outcome.result)
            }
            _ = self.respond(descriptor, data: data)
            close(descriptor)
        }
    }

    private func readRequestLine(_ fd: Int32) -> Data? {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return recv(fd, base, raw.count, 0)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { break }
            if let newline = buffer[0..<count].firstIndex(of: 0x0A) {
                result.append(buffer, count: newline)
                break
            }
            result.append(buffer, count: count)
            if result.count > MCPWireConstants.maxRequestBytes {
                return nil
            }
        }
        return result.isEmpty ? nil : result
    }

    @discardableResult
    private func respond(_ fd: Int32, data: Data?) -> Bool {
        guard var data else { return false }
        data.append(0x0A)
        guard data.count <= MCPWireConstants.maxResponseBytes else {
            let tooLarge = MCPWireJSON.failure(
                id: "",
                code: MCPWireErrorCode.internalError,
                message: deskLocalized("Ответ MCP слишком большой.")
            )
            return respond(fd, data: tooLarge)
        }
        var offset = 0
        var ok = true
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while offset < data.count {
                let written = Darwin.send(fd, base.advanced(by: offset), data.count - offset, 0)
                if written < 0 {
                    if errno == EINTR { continue }
                    ok = false
                    return
                }
                if written == 0 {
                    ok = false
                    return
                }
                offset += written
            }
        }
        return ok
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard !left.isEmpty, left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }
}
