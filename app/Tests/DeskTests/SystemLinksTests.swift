import DeskCore
import Foundation
import Testing
@testable import Desk

@MainActor
final class FakeMainWindowOpener: MainWindowOpening {
    private(set) var opens = 0
    var runsImmediately = true
    private var pending: [@MainActor () -> Void] = []

    func open(then completion: @escaping @MainActor () -> Void) {
        opens += 1
        if runsImmediately {
            completion()
        } else {
            pending.append(completion)
        }
    }

    func finish() {
        let actions = pending
        pending.removeAll()
        for action in actions { action() }
    }
}

@MainActor
final class FakeSpotlightOpener: SpotlightDeepLinkOpening {
    private(set) var opened: [SpotlightDeepLinkTarget] = []
    var result = true

    func openSpotlightTarget(_ target: SpotlightDeepLinkTarget) async -> Bool {
        opened.append(target)
        return result
    }
}

@MainActor
struct SpotlightDeepLinkRouterTests {
    @Test func waitsForClosedWindowBeforeOpeningItem() async {
        let window = FakeMainWindowOpener()
        window.runsImmediately = false
        var missing = 0
        let router = SpotlightDeepLinkRouter(
            windowOpener: window,
            presentMissing: { missing += 1 }
        )
        let opener = FakeSpotlightOpener()
        router.attach(model: opener)

        #expect(router.handle(identifier: "avedo.task.T-1"))
        #expect(window.opens == 1)
        #expect(opener.opened.isEmpty)

        window.finish()
        await router.waitForDelivery()
        #expect(opener.opened == [.task("T-1")])
        #expect(missing == 0)
    }

    @Test func queuesLinkUntilModelIsReadyAndOpensWindow() async {
        let window = FakeMainWindowOpener()
        let router = SpotlightDeepLinkRouter(windowOpener: window, presentMissing: {})
        #expect(router.handle(identifier: "avedo.mail.m1"))
        #expect(window.opens == 1)
        await router.waitForDelivery()

        let opener = FakeSpotlightOpener()
        router.attach(model: opener)
        await router.waitForDelivery()
        #expect(opener.opened == [.mail("m1")])
        #expect(window.opens == 2)
    }

    @Test func repeatedLinksAreDeliveredAfterTheWindowOpens() async {
        let window = FakeMainWindowOpener()
        window.runsImmediately = false
        let router = SpotlightDeepLinkRouter(windowOpener: window, presentMissing: {})
        let opener = FakeSpotlightOpener()
        router.attach(model: opener)

        router.handle(identifier: "avedo.task.T-1")
        router.handle(identifier: "avedo.note.n1")
        #expect(window.opens == 2)
        #expect(opener.opened.isEmpty)

        window.finish()
        await router.waitForDelivery()
        #expect(opener.opened.count == 2)
        #expect(opener.opened.contains(.task("T-1")))
        #expect(opener.opened.contains(.note("n1")))
    }

    @Test func missingItemShowsNoticeAfterTheWindowOpens() async {
        let window = FakeMainWindowOpener()
        window.runsImmediately = false
        var missing = 0
        let router = SpotlightDeepLinkRouter(
            windowOpener: window,
            presentMissing: { missing += 1 }
        )
        let opener = FakeSpotlightOpener()
        opener.result = false
        router.attach(model: opener)

        router.handle(identifier: "avedo.task.T-missing")
        #expect(missing == 0)
        window.finish()
        await router.waitForDelivery()
        #expect(opener.opened == [.task("T-missing")])
        #expect(missing == 1)
    }

    @Test func brokenIdentifierDoesNotOpenAWindow() {
        let window = FakeMainWindowOpener()
        let router = SpotlightDeepLinkRouter(windowOpener: window, presentMissing: {})
        #expect(router.handle(identifier: "com.avedo.mac.items"))
        #expect(window.opens == 0)
    }
}
