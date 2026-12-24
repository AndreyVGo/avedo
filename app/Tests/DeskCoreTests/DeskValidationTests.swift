import Testing
@testable import DeskCore

struct DeskValidationTests {
    @Test func acceptsTypicalEmailsAndEmptyOptional() {
        #expect(DeskValidation.isValidEmail(""))
        #expect(DeskValidation.isValidEmail("  "))
        #expect(DeskValidation.isValidEmail("name@example.com"))
        #expect(DeskValidation.isValidEmail("a.b+tag@sub.example.ru"))
        #expect(DeskValidation.emailError("") == nil)
    }

    @Test func rejectsNumbersAndBrokenEmails() {
        #expect(!DeskValidation.isValidEmail("12345"))
        #expect(!DeskValidation.isValidEmail("name@"))
        #expect(!DeskValidation.isValidEmail("@example.com"))
        #expect(!DeskValidation.isValidEmail("name@example"))
        #expect(!DeskValidation.isValidEmail("name@example."))
        #expect(!DeskValidation.isValidEmail("name @example.com"))
        #expect(!DeskValidation.isValidEmail("a@@example.com"))
        #expect(DeskValidation.emailError("123") == "Почта должна быть в формате name@example.com")
        #expect(DeskValidation.emailError(" ", required: true) == "Впишите почту")
    }

    @Test func phoneAllowsFormattedNumbersOnly() {
        #expect(DeskValidation.phoneError("") == nil)
        #expect(DeskValidation.phoneError("+7 (999) 123-45-67") == nil)
        #expect(DeskValidation.phoneError("123") == "В телефоне должно быть не меньше пяти цифр")
        #expect(DeskValidation.phoneError("позвонить") != nil)
    }
}
