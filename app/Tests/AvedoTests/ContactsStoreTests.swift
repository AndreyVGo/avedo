import Contacts
import AvedoCore
import Testing
@testable import Avedo

@MainActor
struct ContactsStoreTests {
    @Test func readsNameEmailPhoneAndOrganization() {
        let contact = CNMutableContact()
        contact.givenName = "Иван"
        contact.middleName = "Петрович"
        contact.familyName = "Петров"
        contact.organizationName = "ООО «Пример»"
        contact.emailAddresses = [
            CNLabeledValue(label: CNLabelWork, value: "ivan@example.ru" as NSString),
        ]
        contact.phoneNumbers = [
            CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: "+7 900 1")),
        ]

        let row = ContactsStore.deskContact(from: contact)
        #expect(row.name == "Иван Петрович Петров")
        #expect(row.email == "ivan@example.ru")
        #expect(row.phone == "+7 900 1")
        #expect(row.organization == "ООО «Пример»")
    }

    @Test func applyWritesOrganizationToContact() {
        let mutable = CNMutableContact()
        mutable.givenName = "Иван"
        ContactsStore.apply(
            AvedoContact(name: "Иван", email: "ivan@example.ru", phone: "+7 900 1", organization: "ООО «Пример»"),
            to: mutable
        )
        #expect(mutable.organizationName == "ООО «Пример»")
        #expect((mutable.emailAddresses.first?.value as String?) == "ivan@example.ru")
    }

    @Test func organizationFallsBackToNameAndEmptyFieldsAreEmpty() {
        let contact = CNMutableContact()
        contact.organizationName = "ООО «Пример»"

        let row = ContactsStore.deskContact(from: contact)
        #expect(row.name == "ООО «Пример»")
        #expect(row.email.isEmpty)
        #expect(row.phone.isEmpty)
    }
}
