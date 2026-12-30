import AvedoData
import Foundation
import Testing

struct ChannelExecutableTests {
    @Test func resolvedLooksInHomeLocalBinAndNeedsAnExecutableFile() throws {
        let home = try makeFolder("desk-channel")
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(ChannelExecutable.resolved(home: home) == nil)

        let bin = home.appendingPathComponent(".local/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let wk = bin.appendingPathComponent("wk")
        try Data("#!/bin/sh\n".utf8).write(to: wk)
        #expect(ChannelExecutable.resolved(home: home) == nil)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wk.path)
        let found = try #require(ChannelExecutable.resolved(home: home))
        #expect(URL(fileURLWithPath: found).standardizedFileURL.path == wk.standardizedFileURL.path)
    }
}
