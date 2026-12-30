import Darwin
import Foundation
import Testing
@testable import AvedoCore

private func shortTempDirectory(prefix: String) throws -> URL {
    let suffix = String(UInt32.random(in: 0..<UInt32.max), radix: 16)
    let url = URL(fileURLWithPath: "/tmp/\(prefix)-\(suffix)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func statMode(_ url: URL) throws -> (mode: mode_t, uid: uid_t) {
    var info = stat()
    guard stat(url.path, &info) == 0 else {
        throw NSError(domain: "test", code: Int(errno))
    }
    return (info.st_mode, info.st_uid)
}

private func sendMCPLine(directory: URL, line: String) throws -> [String: Any] {
    let socketURL = directory.appendingPathComponent("mcp.sock")
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw NSError(domain: "test", code: Int(errno)) }
    defer { close(fd) }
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
        if let newline = buffer[0..<count].firstIndex(of: 0x0A) {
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

@MainActor
private func mcpModel() -> AvedoModel {
    var snapshot = AvedoSnapshot.empty
    snapshot.cards = [
        WorkCard(id: "T-1", title: "Задача MCP", column: .new, quadrant: 1),
    ]
    return AvedoModel(snapshot: snapshot, store: nil)
}

@MainActor
struct MCPLocalAPITests {
    @Test func disabledMCPCreatesNoSocketOrToken() async throws {
        let directory = try shortTempDirectory(prefix: "avap")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = mcpModel()
        let controller = AvedoMCPController(directory: directory)
        controller.attach(model: model)
        #expect(model.mcpStatus == .off)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("mcp.sock").path))
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("mcp.auth").path))
        controller.detach()
    }

    @Test func enablingStartsSocketChecksTokenAndStopsCleanly() async throws {
        let directory = try shortTempDirectory(prefix: "avap")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = mcpModel()
        let controller = AvedoMCPController(directory: directory)
        controller.attach(model: model)
        model.mcpEnabled = true
        let started = await waitUntil { model.mcpStatus == .running }
        #expect(started)

        let socketURL = directory.appendingPathComponent("mcp.sock")
        let socketInfo = try statMode(socketURL)
        let authURL = directory.appendingPathComponent("mcp.auth")
        let authInfo = try statMode(authURL)
        #expect(socketInfo.mode & 0o777 == 0o600)
        #expect(authInfo.mode & 0o777 == 0o600)
        #expect(socketInfo.uid == getuid())
        #expect(authInfo.uid == getuid())
        let auth = try String(contentsOf: authURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(auth.count == 64)

        let ping = try await Task.detached {
            try sendMCPLine(
                directory: directory,
                line: #"{"v":1,"id":"p1","method":"ping","auth":"\#(auth)"}"#
            )
        }.value
        #expect(ping["ok"] as? Bool == true, "\(ping)")
        #expect(ping["id"] as? String == "p1")

        let call = try await Task.detached {
            try sendMCPLine(
                directory: directory,
                line: #"{"v":1,"id":"c1","method":"call","tool":"avedo_get_task","arguments":{"id":"T-1"},"auth":"\#(auth)"}"#
            )
        }.value
        #expect(call["ok"] as? Bool == true)
        let result = try #require(call["result"] as? [String: Any])
        #expect(result["title"] as? String == "Задача MCP")

        let badToken = try await Task.detached {
            try sendMCPLine(
                directory: directory,
                line: #"{"v":1,"id":"b1","method":"ping","auth":"wrong"}"#
            )
        }.value
        #expect(badToken["ok"] as? Bool == false)
        let badError = try #require(badToken["error"] as? [String: Any])
        #expect(badError["code"] as? String == "unauthorized")

        let unknown = try await Task.detached {
            try sendMCPLine(
                directory: directory,
                line: #"{"v":1,"id":"u1","method":"call","tool":"avedo_run_command","arguments":{},"auth":"\#(auth)"}"#
            )
        }.value
        let unknownError = try #require(unknown["error"] as? [String: Any])
        #expect(unknownError["code"] as? String == "unknown_tool")

        model.mcpEnabled = false
        let stopped = await waitUntil {
            model.mcpStatus == .off
                && !FileManager.default.fileExists(atPath: socketURL.path)
                && !FileManager.default.fileExists(atPath: authURL.path)
        }
        #expect(stopped)
        controller.detach()
    }

    @Test func enabledAtAttachStartsImmediatelyAndStopRemovesFiles() async throws {
        let directory = try shortTempDirectory(prefix: "avap")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = mcpModel()
        model.mcpEnabled = true
        let controller = AvedoMCPController(directory: directory)
        controller.attach(model: model)
        #expect(model.mcpStatus == .running)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("mcp.sock").path))
        controller.stop()
        #expect(model.mcpStatus == .off)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("mcp.sock").path))
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("mcp.auth").path))
    }
}
