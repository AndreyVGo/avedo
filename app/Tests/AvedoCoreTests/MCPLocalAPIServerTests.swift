import Darwin
import Foundation
import Testing
@testable import AvedoCore

private func makeDirectory(prefix: String) throws -> URL {
    let suffix = String(UInt32.random(in: 0 ..< UInt32.max), radix: 16)
    let url = URL(fileURLWithPath: "/tmp/\(prefix)-\(suffix)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func sendLine(_ line: String, to directory: URL) throws -> [String: Any] {
    let socketURL = directory.appendingPathComponent("mcp.sock")
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw NSError(domain: "test", code: Int(errno)) }
    defer { close(fd) }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = socketURL.path.utf8CString
    let capacity = MemoryLayout.size(ofValue: addr.sun_path)
    withUnsafeMutablePointer(to: &addr.sun_path) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
            pathBytes.withUnsafeBufferPointer { source in
                memset(destination, 0, capacity)
                memcpy(destination, source.baseAddress!, pathBytes.count)
            }
        }
    }
    let connected = withUnsafePointer(to: &addr) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
            connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard connected == 0 else { throw NSError(domain: "test", code: Int(errno)) }
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    let payload = Data((line + "\n").utf8)
    _ = payload.withUnsafeBytes { raw in
        Darwin.send(fd, raw.baseAddress, payload.count, 0)
    }
    var response = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while true {
        let count = recv(fd, &buffer, buffer.count, 0)
        if count <= 0 { break }
        if let newline = buffer[0 ..< count].firstIndex(of: 0x0A) {
            response.append(buffer, count: newline)
            break
        }
        response.append(buffer, count: count)
    }
    guard let object = try JSONSerialization.jsonObject(with: response) as? [String: Any] else {
        throw NSError(domain: "test", code: 2)
    }
    return object
}

private func errorPayload(_ response: [String: Any]) -> [String: Any] {
    response["error"] as? [String: Any] ?? [:]
}

struct MCPLocalAPIServerTests {
    private let token = String(repeating: "a", count: 64)

    @Test func startIsIdempotentAndReportsPathAndTokenErrors() throws {
        let longDirectory = URL(
            fileURLWithPath: "/tmp/" + String(repeating: "x", count: 140),
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: longDirectory) }
        let longServer = MCPLocalAPIServer(directory: longDirectory, tokenGenerator: { self.token })
        do {
            try longServer.start()
            Issue.record("ожидалась ошибка длины пути сокета")
        } catch let error as MCPLocalAPIServerError {
            if case .socketPathTooLong = error {
                #expect(error.errorDescription?.contains("Слишком длинный путь") == true)
            } else {
                Issue.record("неожиданная ошибка: \(error)")
            }
        }
        #expect(!FileManager.default.fileExists(atPath: longDirectory.appendingPathComponent("mcp.auth").path))

        let tokenDirectory = try makeDirectory(prefix: "avmp")
        defer { try? FileManager.default.removeItem(at: tokenDirectory) }
        try FileManager.default.createDirectory(
            at: tokenDirectory.appendingPathComponent("mcp.auth"),
            withIntermediateDirectories: true
        )
        let tokenServer = MCPLocalAPIServer(directory: tokenDirectory, tokenGenerator: { self.token })
        do {
            try tokenServer.start()
            Issue.record("ожидалась ошибка записи токена")
        } catch let error as MCPLocalAPIServerError {
            if case .tokenFailed = error {
                #expect(error.errorDescription?.contains("Не удалось сохранить токен") == true)
            } else {
                Issue.record("неожиданная ошибка: \(error)")
            }
        }
        #expect(!tokenServer.isRunning)

        let directory = try makeDirectory(prefix: "avmi")
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MCPLocalAPIServer(directory: directory, tokenGenerator: { self.token })
        try server.start()
        try server.start()
        #expect(server.isRunning)
        server.stop()
        #expect(!server.isRunning)
        server.stop()
        try server.start()
        #expect(server.isRunning)
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("mcp.sock").path))
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("mcp.auth").path))
    }

    @Test func protocolRejectsMalformedRequestsAndMissingHandler() async throws {
        let directory = try makeDirectory(prefix: "avmr")
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MCPLocalAPIServer(directory: directory, tokenGenerator: { self.token })
        try server.start()
        defer { server.stop() }
        #expect(try String(contentsOf: server.tokenURL, encoding: .utf8) == token)

        let responses = try await Task.detached {
            let empty = try sendLine("", to: directory)
            let notObject = try sendLine("[]", to: directory)
            let badVersion = try sendLine(#"{"v":2,"id":"v1","method":"ping","auth":"\#(self.token)"}"#, to: directory)
            let noMethod = try sendLine(#"{"v":1,"id":"m1","auth":"\#(self.token)"}"#, to: directory)
            let unknownMethod = try sendLine(#"{"v":1,"id":"m2","method":"other","auth":"\#(self.token)"}"#, to: directory)
            let noAuth = try sendLine(#"{"v":1,"id":"a1","method":"ping"}"#, to: directory)
            let noHandler = try sendLine(
                #"{"v":1,"id":"h1","method":"call","tool":"x","arguments":{"a":1},"auth":"\#(self.token)"}"#,
                to: directory
            )
            return (empty, notObject, badVersion, noMethod, unknownMethod, noAuth, noHandler)
        }.value

        #expect(responses.0["ok"] as? Bool == false)
        #expect(errorPayload(responses.0)["code"] as? String == MCPWireErrorCode.invalidRequest)
        #expect((errorPayload(responses.0)["message"] as? String)?.contains("Пустой или слишком большой") == true)

        #expect(errorPayload(responses.1)["code"] as? String == MCPWireErrorCode.invalidRequest)
        #expect((errorPayload(responses.1)["message"] as? String)?.contains("не является JSON-объектом") == true)

        #expect(responses.2["id"] as? String == "v1")
        #expect(errorPayload(responses.2)["code"] as? String == MCPWireErrorCode.versionUnsupported)

        #expect(errorPayload(responses.3)["code"] as? String == MCPWireErrorCode.invalidRequest)
        #expect((errorPayload(responses.3)["message"] as? String)?.contains("Не указан метод") == true)

        #expect(errorPayload(responses.4)["code"] as? String == MCPWireErrorCode.invalidRequest)
        #expect((errorPayload(responses.4)["message"] as? String)?.contains("Неизвестный метод") == true)

        #expect(errorPayload(responses.5)["code"] as? String == MCPWireErrorCode.unauthorized)

        #expect(responses.6["id"] as? String == "h1")
        #expect(errorPayload(responses.6)["code"] as? String == MCPWireErrorCode.internalError)
        #expect((errorPayload(responses.6)["message"] as? String)?.contains("не готов") == true)
    }

    @Test func handlerSupportsSuccessFailureAndOversizeResponse() async throws {
        let directory = try makeDirectory(prefix: "avmh")
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = MCPLocalAPIServer(directory: directory, tokenGenerator: { self.token })
        server.handler = { request in
            switch request.id {
            case "ok":
                return .ok(["echo": request.tool ?? "", "a": request.arguments["a"] ?? NSNull()])
            case "fail":
                return .failure(MCPWireErrorCode.unavailable, "Позже")
            case "big":
                return .ok(["payload": String(repeating: "x", count: MCPWireConstants.maxResponseBytes + 100)])
            default:
                return .failure(MCPWireErrorCode.notFound, "Неизвестно")
            }
        }
        try server.start()
        defer { server.stop() }

        let responses = try await Task.detached {
            let ok = try sendLine(
                #"{"v":1,"id":"ok","method":"call","tool":"avedo_get_task","arguments":{"a":1},"auth":"\#(self.token)"}"#,
                to: directory
            )
            let fail = try sendLine(
                #"{"v":1,"id":"fail","method":"call","tool":"x","auth":"\#(self.token)"}"#,
                to: directory
            )
            let big = try sendLine(
                #"{"v":1,"id":"big","method":"call","tool":"x","auth":"\#(self.token)"}"#,
                to: directory
            )
            return (ok, fail, big)
        }.value

        #expect(responses.0["ok"] as? Bool == true)
        let result = try #require(responses.0["result"] as? [String: Any])
        #expect(result["echo"] as? String == "avedo_get_task")
        #expect(result["a"] as? Int == 1)

        #expect(responses.1["id"] as? String == "fail")
        #expect(responses.1["ok"] as? Bool == false)
        #expect(errorPayload(responses.1)["code"] as? String == MCPWireErrorCode.unavailable)
        #expect(errorPayload(responses.1)["message"] as? String == "Позже")

        #expect(responses.2["ok"] as? Bool == false)
        #expect(errorPayload(responses.2)["code"] as? String == MCPWireErrorCode.internalError, "\(responses.2)")
        #expect((errorPayload(responses.2)["message"] as? String)?.contains("слишком большой") == true)
    }
}
