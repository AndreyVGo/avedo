import Darwin
import Foundation

/// Пути локального API Avedo. По умолчанию —
/// `~/Library/Application Support/Avedo/{mcp.sock,mcp.auth}`;
/// `AVEDO_MCP_DIR` переопределяет каталог для тестов и отладки.
public struct MCPPaths: Sendable, Equatable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var socketURL: URL {
        directory.appendingPathComponent(MCPWireProtocol.socketFileName)
    }

    public var credentialURL: URL {
        directory.appendingPathComponent(MCPWireProtocol.authFileName)
    }

    public static func defaultDirectory(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("Avedo", isDirectory: true)
    }

    public static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> MCPPaths {
        if let raw = environment["AVEDO_MCP_DIR"], !raw.isEmpty {
            return MCPPaths(directory: URL(fileURLWithPath: raw, isDirectory: true))
        }
        return MCPPaths(directory: defaultDirectory())
    }
}

/// Ошибки локального API, приведённые к понятным текстам для MCP-клиента.
public enum MCPClientError: Error, LocalizedError, Equatable, Sendable {
    /// Сокета нет или Avedo не запущен / MCP выключен.
    case unavailable
    /// Файл токена или сокета принадлежит другому пользователю либо открыт для группы/всех.
    case insecure(String)
    /// Avedo отклонил токен.
    case unauthorized
    /// Ответ не соответствует версии/формату протокола.
    case invalidResponse(String)
    /// Таймаут соединения или чтения.
    case timeout
    /// Инструмент вернул структурированную ошибку.
    case remote(code: String, message: String)
    /// Ошибка ввода-вывода.
    case io(String)

    public var code: String {
        switch self {
        case .unavailable: "avedo_unavailable"
        case .insecure: "avedo_insecure"
        case .unauthorized: "avedo_unauthorized"
        case .invalidResponse: "avedo_invalid_response"
        case .timeout: "avedo_timeout"
        case .remote(let code, _): code
        case .io: "avedo_io"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            "Avedo недоступен: откройте Avedo и включите MCP-сервер в «Настройки → Интеграции»."
        case .insecure(let reason):
            "Локальный сокет Avedo небезопасен: \(reason)."
        case .unauthorized:
            "Avedo отклонил токен MCP. Включите MCP-сервер в Avedo заново."
        case .invalidResponse(let reason):
            "Некорректный ответ локального API Avedo: \(reason)."
        case .timeout:
            "Avedo не ответил вовремя."
        case .remote(_, let message):
            message
        case .io(let reason):
            "Ошибка связи с Avedo: \(reason)."
        }
    }
}

/// Синхронный клиент локального API Avedo поверх Unix domain socket.
/// Одно подключение — один запрос и одна строка ответа.
public struct MCPLocalAPIClient: Sendable {
    public let paths: MCPPaths
    public let timeout: TimeInterval

    public init(paths: MCPPaths = .resolve(), timeout: TimeInterval = MCPWireProtocol.defaultTimeout) {
        self.paths = paths
        self.timeout = timeout
    }

    public func ping() throws -> MCPJSONValue {
        let response = try send(
            method: MCPWireProtocol.methodPing,
            tool: nil,
            arguments: .object([:])
        )
        return response.result ?? .object([:])
    }

    public func call(tool: String, arguments: MCPJSONValue = .object([:])) throws -> MCPJSONValue {
        let response = try send(
            method: MCPWireProtocol.methodCall,
            tool: tool,
            arguments: arguments
        )
        return response.result ?? .null
    }

    public func call(tool: String, argumentsJSON: Data) throws -> MCPJSONValue {
        let arguments = try MCPJSONValue(jsonData: argumentsJSON)
        return try call(tool: tool, arguments: arguments)
    }

    private func send(method: String, tool: String?, arguments: MCPJSONValue) throws -> MCPWireResponse {
        let token = try readToken()
        try validateSocket()
        let request = MCPWireRequest(
            id: UUID().uuidString.lowercased(),
            method: method,
            auth: token,
            tool: tool,
            arguments: arguments
        )
        let line = try MCPWireCoding.line(request)
        guard line.count <= MCPWireProtocol.maxLineBytes else {
            throw MCPClientError.invalidResponse("запрос слишком большой")
        }
        let fd = try connectSocket()
        defer { close(fd) }
        setTimeouts(fd)
        try writeAll(fd, data: line)
        let reply = try readLine(fd)
        let response: MCPWireResponse
        do {
            response = try MCPWireCoding.decodeLine(reply, as: MCPWireResponse.self)
        } catch {
            throw MCPClientError.invalidResponse("ответ не JSON-RPC Avedo")
        }
        guard response.id == request.id else {
            throw MCPClientError.invalidResponse("чужой идентификатор ответа")
        }
        guard response.version == MCPWireProtocol.version else {
            throw MCPClientError.invalidResponse("неизвестная версия \(response.version)")
        }
        guard response.ok else {
            let payload = response.error ?? MCPWireErrorPayload(code: "avedo_error", message: "Avedo вернул ошибку.")
            if payload.code == "unauthorized" {
                throw MCPClientError.unauthorized
            }
            throw MCPClientError.remote(code: payload.code, message: payload.message)
        }
        return response
    }

    // MARK: - Файлы и проверки владельца

    private func readToken() throws -> String {
        var info = stat()
        guard stat(paths.credentialURL.path, &info) == 0 else {
            if errno == ENOENT {
                throw MCPClientError.unavailable
            }
            throw MCPClientError.io("не удалось прочитать токен")
        }
        guard (info.st_mode & S_IFMT) == S_IFREG else {
            throw MCPClientError.insecure("токен не является обычным файлом")
        }
        guard info.st_uid == getuid() else {
            throw MCPClientError.insecure("файл токена принадлежит другому пользователю")
        }
        guard (info.st_mode & 0o077) == 0 else {
            throw MCPClientError.insecure("файл токена доступен другим пользователям")
        }
        guard let data = try? Data(contentsOf: paths.credentialURL),
              let token = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            throw MCPClientError.insecure("файл токена пуст")
        }
        return token
    }

    private func validateSocket() throws {
        var info = stat()
        guard stat(paths.socketURL.path, &info) == 0 else {
            if errno == ENOENT {
                throw MCPClientError.unavailable
            }
            throw MCPClientError.io("не удалось проверить сокет")
        }
        guard (info.st_mode & S_IFMT) == S_IFSOCK else {
            throw MCPClientError.insecure("путь сокета не является сокетом")
        }
        guard info.st_uid == getuid() else {
            throw MCPClientError.insecure("сокет принадлежит другому пользователю")
        }
        guard (info.st_mode & 0o077) == 0 else {
            throw MCPClientError.insecure("сокет доступен другим пользователям")
        }
    }

    // MARK: - POSIX

    private func connectSocket() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw MCPClientError.io("не удалось создать сокет")
        }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = paths.socketURL.path.utf8CString
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= capacity else {
            close(fd)
            throw MCPClientError.io("слишком длинный путь сокета")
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
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(fd, sockaddrPointer, length)
            }
        }
        if result != 0 {
            let code = errno
            close(fd)
            if code == ENOENT || code == ECONNREFUSED {
                throw MCPClientError.unavailable
            }
            throw MCPClientError.io("не удалось подключиться к Avedo")
        }
        // Закрытый сокет сервера не должен убивать helper сигналом SIGPIPE.
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    private func setTimeouts(_ fd: Int32) {
        var timeoutValue = timeval(
            tv_sec: Int(timeout),
            tv_usec: Int32((timeout - floor(timeout)) * 1_000_000)
        )
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeoutValue, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeoutValue, socklen_t(MemoryLayout<timeval>.size))
    }

    private func writeAll(_ fd: Int32, data: Data) throws {
        var offset = 0
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while offset < data.count {
                let written = Darwin.send(fd, base.advanced(by: offset), data.count - offset, 0)
                if written < 0 {
                    if errno == EINTR { continue }
                    if errno == EAGAIN || errno == EWOULDBLOCK { throw MCPClientError.timeout }
                    throw MCPClientError.io("не удалось отправить запрос")
                }
                if written == 0 {
                    throw MCPClientError.unavailable
                }
                offset += written
            }
        }
    }

    private func readLine(_ fd: Int32) throws -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return recv(fd, base, raw.count, 0)
            }
            if count < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { throw MCPClientError.timeout }
                throw MCPClientError.io("не удалось прочитать ответ")
            }
            if count == 0 {
                break
            }
            if let newline = buffer[0..<count].firstIndex(of: 0x0A) {
                result.append(buffer, count: newline)
                break
            }
            result.append(buffer, count: count)
            if result.count > MCPWireProtocol.maxLineBytes {
                throw MCPClientError.invalidResponse("ответ слишком большой")
            }
        }
        guard !result.isEmpty else {
            throw MCPClientError.invalidResponse("пустой ответ")
        }
        return result
    }
}
