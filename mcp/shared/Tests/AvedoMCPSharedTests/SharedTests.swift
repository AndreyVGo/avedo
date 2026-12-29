import Darwin
import Foundation
import Testing
@testable import AvedoMCPShared

private func tempDirectory() throws -> URL {
    // Короткий путь: sun_path в sockaddr_un ограничен 104 байтами.
    let suffix = String(UInt32.random(in: 0..<UInt32.max), radix: 16)
    let url = URL(fileURLWithPath: "/tmp/avms-\(suffix)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func writeFile(_ data: Data, to url: URL, mode: mode_t) throws {
    let fd = open(url.path, O_CREAT | O_TRUNC | O_WRONLY, mode)
    guard fd >= 0 else { throw NSError(domain: "test", code: Int(errno)) }
    defer { close(fd) }
    _ = fchmod(fd, mode)
    try data.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        var offset = 0
        while offset < data.count {
            let written = write(fd, base.advanced(by: offset), data.count - offset)
            guard written > 0 else { throw NSError(domain: "test", code: Int(errno)) }
            offset += written
        }
    }
}

/// Минимальный сервер на временном сокете: принимает одно подключение,
/// читает строку запроса и отвечает тем же `id` с заданным результатом.
private final class FakeSocketServer: @unchecked Sendable {
    let directory: URL
    let socketURL: URL
    let token: String
    let ok: Bool
    let result: MCPJSONValue?
    let error: MCPWireErrorPayload?
    private let finished = DispatchSemaphore(value: 0)
    private(set) var received: MCPWireRequest?

    init(
        directory: URL,
        token: String,
        ok: Bool = true,
        result: MCPJSONValue? = nil,
        error: MCPWireErrorPayload? = nil
    ) {
        self.directory = directory
        self.socketURL = directory.appendingPathComponent(MCPWireProtocol.socketFileName)
        self.token = token
        self.ok = ok
        self.result = result
        self.error = error
    }

    func start() throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw NSError(domain: "test", code: Int(errno)) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = socketURL.path.utf8CString
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= capacity else { throw NSError(domain: "test", code: 1) }
        withUnsafeMutablePointer(to: &addr.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
                pathBytes.withUnsafeBufferPointer { source in
                    memset(destination, 0, capacity)
                    memcpy(destination, source.baseAddress!, pathBytes.count)
                }
            }
        }
        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            throw NSError(domain: "test", code: Int(errno))
        }
        _ = chmod(socketURL.path, 0o600)
        guard listen(fd, 4) == 0 else {
            close(fd)
            throw NSError(domain: "test", code: Int(errno))
        }
        let authURL = directory.appendingPathComponent(MCPWireProtocol.authFileName)
        try writeFile(Data(token.utf8), to: authURL, mode: 0o600)
        let box = self
        Thread.detachNewThread {
            defer { close(fd) }
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            defer { close(client) }
            var request = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = recv(client, &buffer, buffer.count, 0)
                if count <= 0 { break }
                request.append(buffer, count: count)
                if request.contains(0x0A) { break }
            }
            if let newline = request.firstIndex(of: 0x0A) {
                request = request[..<newline]
            }
            do {
                let decoded = try MCPWireCoding.decodeLine(request, as: MCPWireRequest.self)
                box.received = decoded
                let response = MCPWireResponse(
                    id: decoded.id,
                    ok: box.ok,
                    result: box.ok ? (box.result ?? .object([:])) : nil,
                    error: box.ok ? nil : box.error
                )
                let payload = try MCPWireCoding.line(response)
                _ = payload.withUnsafeBytes { raw in
                    send(client, raw.baseAddress, payload.count, 0)
                }
            } catch {
                // Тест сам проверит отсутствие ответа по ошибке клиента.
            }
            box.finished.signal()
        }
    }

    func waitForClient() {
        _ = finished.wait(timeout: .now() + 3)
    }
}

struct ToolContractTests {
    @Test func catalogHasDeterministicOrderAndUniqueNames() throws {
        let names = AvedoMCPTools.toolNames
        #expect(names == [
            "avedo_search",
            "avedo_list_tasks",
            "avedo_get_task",
            "avedo_list_projects",
            "avedo_get_project",
            "avedo_list_companies",
            "avedo_get_company",
            "avedo_list_people",
            "avedo_get_person",
            "avedo_create_task",
            "avedo_update_task",
            "avedo_move_task",
            "avedo_delete_task",
        ])
        #expect(Set(names).count == names.count)
        for definition in AvedoMCPTools.catalog {
            let data = try #require(definition.inputSchemaJSON.data(using: .utf8))
            let schema = try JSONDecoder().decode(MCPJSONValue.self, from: data)
            guard case .object(let object) = schema else {
                Issue.record("схема \(definition.name) не объект")
                continue
            }
            guard case .string(let type) = object["type"] else {
                Issue.record("схема \(definition.name) без type")
                continue
            }
            #expect(type == "object")
            #expect(!definition.description.isEmpty)
            guard case .bool(let additional) = object["additionalProperties"] else {
                Issue.record("схема \(definition.name) без additionalProperties")
                continue
            }
            #expect(additional == false)
            #expect(definition.readOnly == !names.suffix(4).contains(definition.name))
        }
        #expect(names.count == 13)
        #expect(AvedoMCPTools.definition(named: "avedo_create_task")?.readOnly == false)
        #expect(AvedoMCPTools.definition(named: "avedo_update_task")?.readOnly == false)
        #expect(AvedoMCPTools.definition(named: "avedo_move_task")?.readOnly == false)
        #expect(AvedoMCPTools.definition(named: "avedo_delete_task")?.readOnly == false)
        #expect(AvedoMCPTools.definition(named: "avedo_get_task")?.readOnly == true)
        #expect(AvedoMCPTools.moveTaskToolName == "avedo_move_task")
        #expect(AvedoMCPTools.deleteTaskToolName == "avedo_delete_task")
    }

    @Test func writeToolSchemasDescribeRequiredFieldsAndBounds() throws {
        let create = try #require(AvedoMCPTools.definition(named: "avedo_create_task"))
        let update = try #require(AvedoMCPTools.definition(named: "avedo_update_task"))
        let createSchema = try schemaObject(create)
        let updateSchema = try schemaObject(update)
        let createRequired = try #require(createSchema["required"] as? [String])
        #expect(createRequired == ["title"])
        let updateRequired = try #require(updateSchema["required"] as? [String])
        #expect(updateRequired == ["id"])

        let createProps = try #require(createSchema["properties"] as? [String: Any])
        let title = try #require(createProps["title"] as? [String: Any])
        #expect(title["minLength"] as? Int == 1)
        #expect(title["maxLength"] as? Int == 200)
        #expect(Set(createProps.keys) == ["title", "description", "column", "quadrant", "parent_id", "who"])
        let column = try #require(createProps["column"] as? [String: Any])
        #expect(column["enum"] as? [String] == ["new", "back", "work", "wait", "done"])
        #expect(column["default"] as? String == "new")
        let quadrant = try #require(createProps["quadrant"] as? [String: Any])
        #expect(quadrant["minimum"] as? Int == 1)
        #expect(quadrant["maximum"] as? Int == 4)
        #expect(quadrant["default"] as? Int == 4)

        let updateProps = try #require(updateSchema["properties"] as? [String: Any])
        #expect(
            Set(updateProps.keys)
                == ["id", "title", "description", "column", "quadrant", "parent_id"]
        )
        let parent = try #require(updateProps["parent_id"] as? [String: Any])
        #expect(parent["type"] as? [String] == ["string", "null"])
        #expect(!updateProps.keys.contains("delete"))

        let move = try #require(AvedoMCPTools.definition(named: "avedo_move_task"))
        let delete = try #require(AvedoMCPTools.definition(named: "avedo_delete_task"))
        let moveSchema = try schemaObject(move)
        let deleteSchema = try schemaObject(delete)
        #expect(try #require(moveSchema["required"] as? [String]) == ["id"])
        #expect(try #require(deleteSchema["required"] as? [String]) == ["id"])
        let moveProps = try #require(moveSchema["properties"] as? [String: Any])
        #expect(Set(moveProps.keys) == ["id", "column", "quadrant", "parent_id"])
        let moveColumn = try #require(moveProps["column"] as? [String: Any])
        #expect(moveColumn["enum"] as? [String] == ["new", "back", "work", "wait", "done"])
        let moveQuadrant = try #require(moveProps["quadrant"] as? [String: Any])
        #expect(moveQuadrant["minimum"] as? Int == 1)
        #expect(moveQuadrant["maximum"] as? Int == 4)
        let moveParent = try #require(moveProps["parent_id"] as? [String: Any])
        #expect(moveParent["type"] as? [String] == ["string", "null"])
        let anyOf = try #require(moveSchema["anyOf"] as? [[String: Any]])
        #expect(anyOf.count == 3)
        #expect(moveSchema["minProperties"] as? Int == 2)
        #expect(moveSchema["additionalProperties"] as? Bool == false)
        let deleteProps = try #require(deleteSchema["properties"] as? [String: Any])
        #expect(Set(deleteProps.keys) == ["id"])
        #expect(deleteSchema["additionalProperties"] as? Bool == false)
        #expect(!deleteSchema.keys.contains("anyOf"))
    }

    private func schemaObject(_ definition: MCPToolDefinition) throws -> [String: Any] {
        let data = try #require(definition.inputSchemaJSON.data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func wireRequestAndResponseRoundTrip() throws {
        let request = MCPWireRequest(
            id: "abc",
            method: MCPWireProtocol.methodCall,
            auth: "secret",
            tool: "avedo_search",
            arguments: .object(["query": .string("договор")])
        )
        let line = try MCPWireCoding.line(request)
        #expect(line.last == 0x0A)
        let decoded = try MCPWireCoding.decodeLine(line.dropLast(), as: MCPWireRequest.self)
        #expect(decoded == request)

        let json = try MCPWireCoding.jsonData(
            MCPWireResponse(
                id: "abc",
                ok: false,
                error: MCPWireErrorPayload(code: "invalid_arguments", message: "bad")
            )
        )
        let text = String(decoding: json, as: UTF8.self)
        #expect(text.contains("\"v\":1"))
    }
}

struct LocalAPIClientTests {
    @Test func missingSocketIsUnavailable() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let client = MCPLocalAPIClient(paths: MCPPaths(directory: directory))
        #expect(throws: MCPClientError.unavailable) {
            _ = try client.ping()
        }
    }

    @Test func insecureTokenPermissionsAreRejected() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let paths = MCPPaths(directory: directory)
        try writeFile(Data("auth".utf8), to: paths.credentialURL, mode: 0o644)
        let client = MCPLocalAPIClient(paths: paths)
        do {
            _ = try client.ping()
            Issue.record("ожидалась ошибка прав токена")
        } catch let error as MCPClientError {
            guard case .insecure = error else {
                Issue.record("неверная ошибка: \(error)")
                return
            }
        }
    }

    @Test func callProxiesToSocketAndSendsToken() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let auth = "test-auth"
        let server = FakeSocketServer(
            directory: directory,
            token: auth,
            result: .object(["status": .string("ok")])
        )
        try server.start()
        let client = MCPLocalAPIClient(paths: MCPPaths(directory: directory))
        let result = try client.call(
            tool: "avedo_search",
            arguments: .object(["query": .string("договор")])
        )
        #expect(result == .object(["status": .string("ok")]))
        server.waitForClient()
        #expect(server.received?.id.isEmpty == false)
        #expect(server.received?.auth == auth)
        #expect(server.received?.method == MCPWireProtocol.methodCall)
        #expect(server.received?.tool == "avedo_search")
        #expect(server.received?.arguments == .object(["query": .string("договор")]))
    }

    @Test func unauthorizedResponseMapsToClientError() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let auth = "test-auth"
        let server = FakeSocketServer(
            directory: directory,
            token: auth,
            ok: false,
            error: MCPWireErrorPayload(code: "unauthorized", message: "bad token")
        )
        try server.start()
        let client = MCPLocalAPIClient(paths: MCPPaths(directory: directory))
        #expect(throws: MCPClientError.unauthorized) {
            _ = try client.ping()
        }
        server.waitForClient()
    }
}
