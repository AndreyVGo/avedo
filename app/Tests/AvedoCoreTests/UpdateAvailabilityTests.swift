import Foundation
import Testing
@testable import AvedoCore

struct UpdateAvailabilityTests {
    @Test func enabledByDefault() {
        #expect(UpdateAvailability.isEnabled(arguments: ["Avedo"], environment: [:]))
    }

    @Test func renderDirDisablesUpdates() {
        #expect(!UpdateAvailability.isEnabled(arguments: ["Avedo", "--render-dir", "/tmp/shots"], environment: [:]))
    }

    @Test func environmentFlagDisablesUpdates() {
        #expect(!UpdateAvailability.isEnabled(arguments: ["Avedo"], environment: ["AVEDO_UPDATE_DISABLED": "1"]))
        #expect(!UpdateAvailability.isEnabled(arguments: ["Avedo"], environment: ["AVEDO_UPDATE_DISABLED": "true"]))
    }

    @Test func falseLikeValuesKeepUpdatesEnabled() {
        for value in ["", "0", "false", "no", " 0 "] {
            #expect(UpdateAvailability.isEnabled(arguments: ["Avedo"], environment: ["AVEDO_UPDATE_DISABLED": value]))
        }
    }
}
