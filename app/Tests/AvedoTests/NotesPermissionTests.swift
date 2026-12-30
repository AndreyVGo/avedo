import Foundation
import Testing
@testable import Avedo

struct NotesPermissionTests {
    @Test func notRunningTargetIsNotARefusal() {
        #expect(NotesScriptStore.consentAllows(OSStatus(noErr)))
        #expect(NotesScriptStore.consentAllows(OSStatus(procNotFound)))
        #expect(!NotesScriptStore.consentAllows(OSStatus(errAEEventNotPermitted)))
    }
}
