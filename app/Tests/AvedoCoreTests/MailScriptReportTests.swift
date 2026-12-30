import Foundation
import Testing
@testable import AvedoCore

struct MailScriptReportTests {
    @Test func notAuthorizedStderrBecomesDenied() {
        #expect(
            MailScriptFailure.classify(stderr: "execution error: Not authorized to send Apple events to Mail. (-1743)")
                == .automationDenied
        )
        #expect(MailScriptFailure.classify(stderr: "Error: errAEEventNotPermitted (-1743)") == .automationDenied)
    }

    @Test func missingMailStderrBecomesNotRunning() {
        #expect(MailScriptFailure.classify(stderr: "execution error: Application isn’t running. (-600)") == .notRunning)
        #expect(MailScriptFailure.classify(stderr: "procNotFound") == .notRunning)
        #expect(MailScriptFailure.classify(stderr: "Приложение «Почта» не запущено") == .notRunning)
    }

    @Test func consentStderrBecomesConsentRequired() {
        #expect(MailScriptFailure.classify(stderr: "errAEEventWouldRequireUserConsent (-1744)") == .consentRequired)
    }

    @Test func timeoutWinsOverStderr() {
        #expect(MailScriptFailure.classify(stderr: "Not authorized (-1743)", timedOut: true) == .timedOut)
    }

    @Test func unknownStderrKeepsFirstLine() {
        let failure = MailScriptFailure.classify(stderr: "\n  что-то пошло не так  \nвторая строка")
        #expect(failure == .failed("что-то пошло не так"))
        #expect(MailScriptFailure.classify(stderr: "   \n ") == nil)
    }

    @Test func reportKeepsExitCodeAndTrimsText() {
        let ok = MailScriptReport.success("  pong  ")
        #expect(ok.isSuccess)
        #expect(ok.trimmedText == "pong")
        #expect(ok.issue == nil)

        let failed = MailScriptReport.fail(.automationDenied, stderr: "-1743", exitCode: 1)
        #expect(!failed.isSuccess)
        #expect(failed.trimmedText == nil)
        #expect(failed.issue == .automationDenied)
        #expect(failed.exitCode == 1)
        #expect(failed.stderr == "-1743")
    }

    @Test func everyIssueExplainsItselfInRussian() {
        let issues: [MailIssue] = [
            .notRunning, .automationDenied, .consentRequired, .timedOut, .noAccounts, .failed(""),
        ]
        for issue in issues {
            #expect(!issue.title.isEmpty)
            #expect(!issue.message.isEmpty)
        }
        #expect(MailIssue.automationDenied.needsAutomationSettings)
        #expect(MailIssue.consentRequired.needsAutomationSettings)
        #expect(!MailIssue.notRunning.needsAutomationSettings)
        #expect(!MailIssue.noAccounts.isConnectionFailure)
        #expect(MailIssue.timedOut.isConnectionFailure)
    }

    @Test func failureConvertsBackToIssue() {
        #expect(MailScriptFailure(issue: .notRunning) == .notRunning)
        #expect(MailScriptFailure(issue: .automationDenied).issue == .automationDenied)
        #expect(MailScriptFailure(issue: .failed("текст")) == .failed("текст"))
    }
}
