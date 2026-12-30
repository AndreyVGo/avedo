import Foundation
import Testing
@testable import AvedoCore

struct UpdateAppcastTests {
    private let package = CachedUpdatePackage(
        shortVersion: "0.4.0",
        buildVersion: "7",
        minimumSystemVersion: "13.0",
        hardwareRequirements: "arm64",
        contentLength: 1234,
        edSignature: "c2lnbmF0dXJl",
        archiveName: "update-0.4.0-7.zip",
        notes: "### English\nUpdated."
    )

    @Test func appcastCarriesVersionSignatureAndSize() throws {
        let xml = UpdateAppcastBuilder.xml(
            package: package,
            enclosureURL: "http://127.0.0.1:9000/token/update-0.4.0-7.zip"
        )
        let document = try XMLDocument(data: Data(xml.utf8), options: [])
        let item = try #require(try document.nodes(forXPath: "//item").first)
        #expect(try item.nodes(forXPath: "sparkle:version").first?.stringValue == "7")
        #expect(try item.nodes(forXPath: "sparkle:shortVersionString").first?.stringValue == "0.4.0")
        #expect(try item.nodes(forXPath: "sparkle:minimumSystemVersion").first?.stringValue == "13.0")
        #expect(try item.nodes(forXPath: "sparkle:hardwareRequirements").first?.stringValue == "arm64")
        let enclosure = try #require(try item.nodes(forXPath: "enclosure").first as? XMLElement)
        #expect(enclosure.attribute(forName: "length")?.stringValue == "1234")
        #expect(enclosure.attribute(forName: "sparkle:edSignature")?.stringValue == "c2lnbmF0dXJl")
        #expect(enclosure.attribute(forName: "url")?.stringValue?.contains("/token/") == true)
        #expect(try item.nodes(forXPath: "description").first?.stringValue?.contains("Updated.") == true)
    }

    @Test func appcastEscapesURLAndCDATA() throws {
        let special = CachedUpdatePackage(
            shortVersion: "0.4.0",
            buildVersion: "7",
            contentLength: 1,
            edSignature: "a&b",
            archiveName: "update.zip",
            notes: "text ]]> tail"
        )
        let xml = UpdateAppcastBuilder.xml(
            package: special,
            enclosureURL: "http://127.0.0.1:1/a?b=1&c=2"
        )
        let document = try XMLDocument(data: Data(xml.utf8), options: [])
        let enclosure = try #require(try document.nodes(forXPath: "//item/enclosure").first as? XMLElement)
        #expect(enclosure.attribute(forName: "sparkle:edSignature")?.stringValue == "a&b")
        #expect(enclosure.attribute(forName: "url")?.stringValue == "http://127.0.0.1:1/a?b=1&c=2")
        #expect(xml.contains("]]&gt; tail"))
    }

    @Test func packageRoundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(package)
        let decoded = try JSONDecoder().decode(CachedUpdatePackage.self, from: data)
        #expect(decoded == package)
    }
}
