import Testing
@testable import AvedoCore

struct AvedoValidationTests {
    @Test func acceptsTypicalEmailsAndEmptyOptional() {
        #expect(AvedoValidation.isValidEmail(""))
        #expect(AvedoValidation.isValidEmail("  "))
        #expect(AvedoValidation.isValidEmail("name@example.com"))
        #expect(AvedoValidation.isValidEmail("a.b+tag@sub.example.ru"))
        #expect(AvedoValidation.emailError("") == nil)
    }

    @Test func rejectsNumbersAndBrokenEmails() {
        #expect(!AvedoValidation.isValidEmail("12345"))
        #expect(!AvedoValidation.isValidEmail("name@"))
        #expect(!AvedoValidation.isValidEmail("@example.com"))
        #expect(!AvedoValidation.isValidEmail("name@example"))
        #expect(!AvedoValidation.isValidEmail("name@example."))
        #expect(!AvedoValidation.isValidEmail("name @example.com"))
        #expect(!AvedoValidation.isValidEmail("a@@example.com"))
        #expect(AvedoValidation.emailError("123") == "Почта должна быть в формате name@example.com")
        #expect(AvedoValidation.emailError(" ", required: true) == "Впишите почту")
    }

    @Test func phoneAllowsFormattedNumbersOnly() {
        #expect(AvedoValidation.phoneError("") == nil)
        #expect(AvedoValidation.phoneError("+7 (999) 123-45-67") == nil)
        #expect(AvedoValidation.phoneError("123") == "В телефоне должно быть не меньше пяти цифр")
        #expect(AvedoValidation.phoneError("позвонить") != nil)
    }
}
