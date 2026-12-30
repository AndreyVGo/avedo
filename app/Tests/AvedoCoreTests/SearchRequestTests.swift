import Foundation
import Testing
@testable import AvedoCore

struct SearchURLTests {
    @Test func parsesSearchQueryWithPercentEncoding() {
        #expect(SearchURL.query(from: URL(string: "avedo://search?q=hello%20world")!) == "hello world")
        #expect(
            SearchURL.query(from: URL(string: "avedo://search?q=%D0%B4%D0%BE%D0%B3%D0%BE%D0%B2%D0%BE%D1%80")!)
                == "договор"
        )
        #expect(SearchURL.query(from: URL(string: "avedo://search?q=%D0%BF%D0%BB%D0%B0%D0%BD%20%D0%B8%20%D1%81%D1%80%D0%BE%D0%BA")!)
            == "план и срок")
    }

    @Test func emptyQueryOpensSearchWithoutText() {
        #expect(SearchURL.query(from: URL(string: "avedo://search")!) == "")
        #expect(SearchURL.query(from: URL(string: "avedo://search?q=")!) == "")
        #expect(SearchURL.query(from: URL(string: "avedo://search?q=%20%20")!) == "")
    }

    @Test func ignoresOtherSchemesHostsAndBrokenURLs() {
        #expect(SearchURL.query(from: URL(string: "https://search?q=x")!) == nil)
        #expect(SearchURL.query(from: URL(string: "avedo://other?q=x")!) == nil)
        #expect(SearchURL.query(from: URL(string: "avedo://")!) == nil)
        #expect(SearchURL.query(from: URL(string: "other://search?q=x")!) == nil)
        // Foundation нормализует некорректный процент в %25; разбор не падает
        // и оставляет запрос как текст.
        if let normalized = URL(string: "avedo://search?q=%ZZ") {
            #expect(SearchURL.query(from: normalized) == "%ZZ")
        }
    }
}

@MainActor
struct SearchRequestBridgeTests {
    @Test func pendingQueryWaitsForAttachAndIsConsumedOnce() {
        let bridge = SearchRequestBridge(defaults: nil)
        var received: [String] = []
        bridge.submit("договор")
        #expect(bridge.hasPending)
        #expect(received.isEmpty)

        bridge.attach { received.append($0) }
        #expect(received == ["договор"])
        #expect(!bridge.hasPending)
        #expect(bridge.takePending() == nil)
    }

    @Test func attachedBridgeDeliversImmediatelyAndReplacesQuery() {
        let bridge = SearchRequestBridge(defaults: nil)
        var received: [String] = []
        bridge.attach { received.append($0) }

        bridge.submit("первый")
        bridge.submit("второй")
        bridge.submit("")
        #expect(received == ["первый", "второй", ""])
        #expect(!bridge.hasPending)
    }

    @Test func defaultsHoldQueryForLaunchFromShortcuts() {
        let suite = "avedo.search.bridge.test.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("нет UserDefaults suite")
            return
        }
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let bridge = SearchRequestBridge(defaults: defaults)
        bridge.submit("из запуска")
        #expect(defaults.string(forKey: SearchRequestBridge.defaultsKey) == "из запуска")

        let launched = SearchRequestBridge(defaults: defaults)
        var received: [String] = []
        launched.attach { received.append($0) }
        #expect(received == ["из запуска"])
        #expect(defaults.string(forKey: SearchRequestBridge.defaultsKey) == nil)
    }

    @Test func detachKeepsPendingForNextAttach() {
        let bridge = SearchRequestBridge(defaults: nil)
        var received: [String] = []
        bridge.attach { received.append($0) }
        bridge.detach()
        bridge.submit("снова")
        #expect(received.isEmpty)
        bridge.attach { received.append($0) }
        #expect(received == ["снова"])
    }

    @Test func queryWaitsForTheMainWindowBeforeDelivery() {
        let bridge = SearchRequestBridge(defaults: nil)
        var received: [String] = []
        var pendingCompletion: (() -> Void)?
        var opens = 0
        bridge.activate = { completion in
            opens += 1
            pendingCompletion = completion
        }
        bridge.attach { received.append($0) }

        bridge.submit("договор")
        #expect(opens == 1)
        #expect(received.isEmpty)
        #expect(bridge.hasPending)

        pendingCompletion?()
        #expect(received == ["договор"])
        #expect(!bridge.hasPending)
    }

    @Test func newestQueryWinsWhileTheWindowOpens() {
        let bridge = SearchRequestBridge(defaults: nil)
        var received: [String] = []
        var completions: [() -> Void] = []
        bridge.activate = { completions.append($0) }
        bridge.attach { received.append($0) }

        bridge.submit("первый")
        bridge.submit("второй")
        #expect(completions.count == 1)
        #expect(received.isEmpty)

        completions.first?()
        #expect(received == ["второй"])
        #expect(!bridge.hasPending)
    }

    @Test func repeatedQueryWhileWindowIsOpenUpdatesThePanelEachTime() {
        let bridge = SearchRequestBridge(defaults: nil)
        var received: [String] = []
        bridge.activate = { completion in completion() }
        bridge.attach { received.append($0) }

        bridge.submit("первый")
        bridge.submit("второй")
        #expect(received == ["первый", "второй"])
    }

    @Test func emptyQueryWaitsForTheWindowAndOpensAnEmptyField() {
        let bridge = SearchRequestBridge(defaults: nil)
        var received: [String] = []
        var pendingCompletion: (() -> Void)?
        bridge.activate = { pendingCompletion = $0 }
        bridge.attach { received.append($0) }

        bridge.submit("")
        #expect(received.isEmpty)
        pendingCompletion?()
        #expect(received == [""])
    }

    @Test func pendingQueryWaitsForAttachAndThenForTheWindow() {
        let bridge = SearchRequestBridge(defaults: nil)
        var pendingCompletion: (() -> Void)?
        bridge.activate = { pendingCompletion = $0 }
        bridge.submit("из запуска")

        var received: [String] = []
        bridge.attach { received.append($0) }
        #expect(received.isEmpty)
        pendingCompletion?()
        #expect(received == ["из запуска"])
    }
}
