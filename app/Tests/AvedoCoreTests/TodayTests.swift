import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct TodayTests {
    @Test func priorityCardsKeepOnlyActiveReturnedAndFirstQuadrant() {
        let cards = [
            testCard("returned", title: "Вернулась", column: .back, quadrant: 4),
            testCard("first", title: "Первый квадрант", column: .new, quadrant: 1),
            testCard("both", title: "Вернулась и Q1", column: .back, quadrant: 1),
            testCard("regular", title: "Обычная", column: .work, quadrant: 2),
            testCard("doneQ1", title: "Закрытая Q1", column: .done, quadrant: 1),
            testCard("doneBack", title: "Закрытая вернувшаяся", column: .done, quadrant: 4),
        ]
        let model = AvedoModel(snapshot: testSnapshot(cards: cards), store: nil)
        #expect(model.todayPriorityCards().map(\.id) == ["returned", "first", "both"])
    }

    @Test func priorityCardsSkipDuplicates() {
        let cards = [
            testCard("dup", title: "Первая", column: .back, quadrant: 2),
            testCard("dup", title: "Дубль", column: .new, quadrant: 1),
        ]
        let model = AvedoModel(snapshot: testSnapshot(cards: cards), store: nil)
        #expect(model.todayPriorityCards().map(\.id) == ["dup"])
        #expect(model.todayPriorityCards().first?.title == "Первая")
    }

    @Test func openDecisionsSkipAnswered() {
        var snapshot = AvedoSnapshot.empty
        snapshot.decisions = [
            Decision(id: "D-1", group: .manage, kind: "Ответить", title: "Первый?", options: ["Да"]),
            Decision(id: "D-2", group: .manage, kind: "Ответить", title: "Второй?", options: ["Да"]),
            Decision(id: "D-3", group: .manage, kind: "Одобрить", title: "Третий?", options: ["Да"], blocked: true),
        ]
        snapshot.answers = ["D-2": "Да"]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        #expect(model.todayDecisions(in: .manage).map(\.id) == ["D-1", "D-2", "D-3"])
        #expect(model.todayOpenDecisions(in: .manage).map(\.id) == ["D-1", "D-3"])
    }

    @Test func unreadLettersComeOnlyFromConnectedMailboxAndRespectLimit() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        #expect(model.todayUnreadLetters().isEmpty)

        let box = testInbox()
        let letters = [
            testLetter(box: box, messageID: "1", subject: "Первое", read: false),
            testLetter(box: box, messageID: "2", subject: "Прочитанное", read: true),
            testLetter(box: box, messageID: "3", subject: "Второе", read: false),
            testLetter(box: box, messageID: "4", subject: "Третье", read: false),
            testLetter(box: box, messageID: "5", subject: "Четвёртое", read: false),
        ]
        model.mailLink = .connected(MailPicture(mailboxes: [box], letters: letters, mailboxID: box.id))
        #expect(model.todayUnreadLetters().map(\.subject) == ["Первое", "Второе", "Третье"])
        #expect(model.todayUnreadLetters(limit: 2).count == 2)
        #expect(model.todayUnreadLetters(limit: .max).count == 4)
    }
}
