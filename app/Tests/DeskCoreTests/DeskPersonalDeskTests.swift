import Testing
@testable import DeskCore

@MainActor
struct DeskPersonalDeskTests {
    @Test func hiddenSectionsAreSavedAndRedirectToToday() throws {
        let store = TestDeskStore(.empty)
        let model = DeskModel.opening(store: store)
        model.show(section: .tasks)
        #expect(model.place.section == .tasks)

        model.setSectionVisible(.tasks, false)
        #expect(!model.isSectionVisible(.tasks))
        #expect(model.place.section == .today)
        #expect(store.snapshot.settings.hiddenSections == [.tasks])

        model.show(section: .tasks)
        #expect(model.place.section == .today)

        // Сегодня и настройки скрыть нельзя.
        model.setSectionVisible(.today, false)
        model.setSectionVisible(.setup, false)
        #expect(model.isSectionVisible(.today))
        #expect(model.isSectionVisible(.setup))

        model.setSectionVisible(.tasks, true)
        #expect(model.isSectionVisible(.tasks))
        #expect(store.snapshot.settings.hiddenSections.isEmpty)
        model.show(section: .tasks)
        #expect(model.place.section == .tasks)
    }

    @Test func sectionTitlesAreUniversalAndHaveHints() {
        #expect(Section.analytics.title == "Статистика")
        #expect(Section.setup.title == "Настройки")
        #expect(TaskLayout.tree.title == "Дерево задач")
        for section in Section.allCases {
            #expect(!section.hint.isEmpty)
        }
        #expect(!Section.today.canHide)
        #expect(!Section.setup.canHide)
        #expect(Section.tasks.canHide)
    }

    @Test func avatarsSurviveProfileEditsAndCanBeCleared() throws {
        let store = TestDeskStore(.empty)
        let model = DeskModel.opening(store: store)
        let companyID = try #require(model.addCompany(name: "Компания", kind: .customer, email: "info@example.com"))
        model.setCompanyAvatar(companyID, avatar: "company-1.png")
        #expect(model.companies.first?.avatar == "company-1.png")
        model.updateCompany(companyID, name: "Компания 2", kind: .customer, email: "info@example.com", phone: nil, note: nil)
        #expect(model.companies.first?.avatar == "company-1.png")
        model.setCompanyAvatar(companyID, avatar: nil)
        #expect(model.companies.first?.avatar == nil)

        let personID = try #require(model.addPerson(name: "Человек", kind: .personal, email: "person@example.com", companyID: companyID))
        model.setPersonAvatar(personID, avatar: "person-1.png")
        #expect(model.people.first?.avatar == "person-1.png")
        model.updatePerson(personID, name: "Человек 2", kind: .personal, email: "person@example.com", phone: nil, note: nil, companyID: companyID)
        #expect(model.people.first?.avatar == "person-1.png")
        model.setPersonAvatar(personID, avatar: "  ")
        #expect(model.people.first?.avatar == nil)
    }

    @Test func invalidEmailIsRejectedByValidation() {
        #expect(DeskValidation.emailError("123") != nil)
        #expect(DeskValidation.emailError("name@example.com") == nil)
        #expect(DeskValidation.phoneError("abc") != nil)
        #expect(DeskValidation.phoneError("+7 999 123-45-67") == nil)
    }

    @Test func customTaskFieldsAreGlobalValidatedAndRemoved() throws {
        let store = TestDeskStore(.empty)
        let model = DeskModel.opening(store: store)
        let cardID = try #require(model.createTask(named: "Задача", column: .work))
        let otherCardID = try #require(model.createTask(named: "Другая", column: .new))
        let budget = try #require(model.addTaskField(title: "Бюджет", kind: .number))
        let stage = try #require(model.addTaskField(
            title: "Этап",
            kind: .choice,
            options: ["Первый", " Второй ", "Первый"]
        ))
        let link = try #require(model.addTaskField(title: "Ссылка", kind: .link))
        let mail = try #require(model.addTaskField(title: "Почта", kind: .email))
        #expect(model.taskFields.map(\.title) == ["Бюджет", "Этап", "Ссылка", "Почта"])
        #expect(model.taskFields[1].options == ["Первый", "Второй"])
        #expect(store.snapshot.settings.taskFields.map(\.title) == ["Бюджет", "Этап", "Ссылка", "Почта"])
        #expect(model.addTaskField(title: "  ", kind: .text) == nil)
        #expect(model.addTaskField(title: "Выбор", kind: .choice, options: []) == nil)

        #expect(model.setTaskFieldValue(cardID, fieldID: budget, value: "120000"))
        #expect(!model.setTaskFieldValue(cardID, fieldID: budget, value: "не число"))
        #expect(model.card(cardID)?.customFields[budget] == "120000")
        #expect(model.setTaskFieldValue(cardID, fieldID: stage, value: "Второй"))
        #expect(!model.setTaskFieldValue(cardID, fieldID: stage, value: "Третий"))
        #expect(!model.setTaskFieldValue(cardID, fieldID: link, value: "example.com"))
        #expect(model.setTaskFieldValue(cardID, fieldID: link, value: "https://example.com/page"))
        #expect(!model.setTaskFieldValue(cardID, fieldID: mail, value: "123"))
        #expect(model.setTaskFieldValue(cardID, fieldID: mail, value: "name@example.com"))
        #expect(model.card(cardID)?.customFields == [
            budget: "120000",
            stage: "Второй",
            link: "https://example.com/page",
            mail: "name@example.com",
        ])
        #expect(model.setTaskFieldValue(cardID, fieldID: stage, value: ""))
        #expect(model.card(cardID)?.customFields[stage] == nil)

        // Другая задача видит то же поле, но своё значение.
        #expect(model.setTaskFieldValue(otherCardID, fieldID: budget, value: "500"))
        #expect(model.taskFieldUsageCount(budget) == 2)
        model.removeTaskField(budget)
        #expect(model.taskFields.map(\.id) == [stage, link, mail])
        #expect(model.card(cardID)?.customFields[budget] == nil)
        #expect(model.card(otherCardID)?.customFields[budget] == nil)
        #expect(model.taskFieldUsageCount(budget) == 0)
        #expect(!model.setTaskFieldValue(cardID, fieldID: budget, value: "999"))
    }

    @Test func fieldValidationMatchesDeclaredType() {
        let date = TaskFieldDefinition(id: "F-d", title: "Дата", kind: .date)
        #expect(date.validationError(for: "2026-02-28") == nil)
        #expect(date.validationError(for: "2026-02-30") != nil)
        #expect(date.validationError(for: "28.02.2026") != nil)

        let number = TaskFieldDefinition(id: "F-n", title: "Число", kind: .number)
        #expect(number.validationError(for: "120000") == nil)
        #expect(number.validationError(for: "12,5") == nil)
        #expect(number.validationError(for: "12a") != nil)

        let link = TaskFieldDefinition(id: "F-l", title: "Ссылка", kind: .link)
        #expect(link.validationError(for: "https://example.com/a") == nil)
        #expect(link.validationError(for: "example.com") != nil)
        #expect(link.validationError(for: "javascript:alert(1)") != nil)

        let phone = TaskFieldDefinition(id: "F-p", title: "Телефон", kind: .phone)
        #expect(phone.validationError(for: "+7 999 123-45-67") == nil)
        #expect(phone.validationError(for: "abc") != nil)

        let email = TaskFieldDefinition(id: "F-e", title: "Почта", kind: .email)
        #expect(email.validationError(for: "name@example.com") == nil)
        #expect(email.validationError(for: "123") != nil)

        let flag = TaskFieldDefinition(id: "F-c", title: "Флажок", kind: .checkbox)
        #expect(flag.validationError(for: "1") == nil)
        #expect(flag.validationError(for: "0") == nil)
        #expect(flag.validationError(for: "да") != nil)
    }

    @Test func matrixDoesNotShowClosedTasksEvenWhenClosedAreVisible() {
        var snapshot = DeskSnapshot.empty
        snapshot.settings.showClosed = true
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Открытая", column: .work, quadrant: 1),
            WorkCard(id: "T-2", title: "Закрытая", column: .done, quadrant: 1),
        ]
        let model = DeskModel.opening(store: TestDeskStore(snapshot))
        #expect(model.matrixCards(in: 1).map(\.id) == ["T-1"])
    }
}
