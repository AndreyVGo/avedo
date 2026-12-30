import Foundation
import Testing
@testable import Avedo

@MainActor
struct UpdateFileServerTests {
    @Test func servesFilesOverLoopback() async throws {
        let server = UpdateFileServer()
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            server.start { result in
                continuation.resume(with: result)
            }
        }
        defer { server.stop() }
        let token = UUID().uuidString
        server.serve([
            "/\(token)/file.txt": UpdateFileServer.File(
                data: Data("hello".utf8),
                contentType: "text/plain"
            )
        ])
        let url = try #require(URL(string: "http://127.0.0.1:\(port)/\(token)/file.txt"))
        let (data, response) = try await URLSession.shared.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(data: data, encoding: .utf8) == "hello")
    }

    @Test func unknownPathIsNotFound() async throws {
        let server = UpdateFileServer()
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            server.start { result in
                continuation.resume(with: result)
            }
        }
        defer { server.stop() }
        let url = try #require(URL(string: "http://127.0.0.1:\(port)/missing"))
        let (_, response) = try await URLSession.shared.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 404)
    }
}
