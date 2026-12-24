import Foundation

extension DeskSnapshot {
    public static func sample() -> DeskSnapshot {
        DeskSnapshot(
            cards: SampleData.cards,
            decisions: SampleData.decisions,
            answers: [:],
            tree: SampleData.tree,
            rates: Rates(hours: "", client: "", internalRate: ""),
            settings: DeskSettings(
                showManage: true,
                showProject: true,
                showMoney: true,
                showClosed: false,
                place: Place(section: .today, taskLayout: .board, cardID: "T-203"),
                expanded: ["desk", "PRJ-80", "PRJ-877", "PRJ-876"],
                mailAccountOrder: ["iCloud", "Example"],
                mailMailboxOrder: [MailIdentity.mailbox(account: "iCloud", name: "INBOX")],
                mailCollapsedAccounts: ["Google"],
                mailBlockedSenders: ["spam@example.com"]
            ),
            people: SampleData.people,
            companies: SampleData.companies,
            contracts: SampleData.contracts
        )
    }
}

enum SampleData {
    static let companies: [Company] = [
        Company(id: "company-customer", name: "АО «Заказчик»", kind: .customer, email: "office@client.example", phone: "+7 495 000-00-00"),
        Company(id: "company-vendor", name: "ООО «Вендор»", kind: .vendor, email: "support@vendor.example", phone: nil),
    ]

    static let people: [Person] = [
        Person(id: "person-ivan", name: "Иван Петров", kind: .employee, email: "ivan@example.ru", phone: "+7 900 000-11-22"),
        Person(id: "person-maria", name: "Мария Петрова", kind: .employee, email: "maria@example.ru", phone: "+7 900 000-33-44"),
        Person(id: "person-sergey", name: "Сергей Иванов", kind: .contractor, email: "s.ivanov@example.ru", phone: "+7 900 000-55-66", companyID: "company-vendor"),
        Person(id: "person-vendor", name: "ООО «Вендор»", kind: .vendor, email: "support@vendor.example", phone: nil, companyID: "company-vendor"),
        Person(id: "person-customer", name: "АО «Заказчик»", kind: .customer, email: "office@client.example", phone: "+7 495 000-00-00", companyID: "company-customer"),
    ]

    static let contracts: [ContractNode] = [
        ContractNode(id: "contract-D-001", kind: .contract, title: "Договор D-001", participants: [
            ProjectParticipant(kind: .company, entityID: "company-customer", role: .customer),
            ProjectParticipant(kind: .company, entityID: "company-vendor", role: .vendor),
            ProjectParticipant(kind: .person, entityID: "person-ivan", role: .employee),
            ProjectParticipant(kind: .person, entityID: "person-sergey", role: .contractor),
        ], children: [
            ContractNode(id: "contract-D-001-1", kind: .amendment, title: "Доп. соглашение № 1"),
            ContractNode(id: "contract-D-001-app1", kind: .appendix, title: "Приложение № 1"),
            ContractNode(id: "contract-D-001-work1", kind: .work, title: "Настройка рассылки уведомлений"),
            ContractNode(id: "contract-D-001-epic1", kind: .epic, title: "Проект: пилот"),
            ContractNode(id: "contract-D-001-epic2", kind: .epic, title: "Проект: тираж"),
        ]),
    ]

    static let cards: [WorkCard] = [
        WorkCard(id: "T-203", title: "Настройка рассылки уведомлений", column: .back, quadrant: 1, who: "Иван Петров", comments: 3),
        WorkCard(id: "T-158", title: "Тест темы письма (кодированная)", column: .new, quadrant: 1, who: "Иван Петров"),
        WorkCard(id: "T-202", title: "Сегодня, 26-го ноября, с 14:00 до 15:00", column: .new, quadrant: 3, who: "Иван Петров", comments: 1),
        WorkCard(id: "T-200", title: "Итоги учётного периода", column: .new, quadrant: 2, who: "Иван Петров", comments: 1),
        WorkCard(id: "T-199", title: "Electronic receipt", column: .new, quadrant: 2, who: "Иван Петров"),
        WorkCard(id: "T-162", title: "Рабочая почта подтверждена", column: .new, quadrant: 2, who: "Иван Петров"),
        WorkCard(id: "T-161", title: "Electronic receipt", column: .new, quadrant: 2, who: "Иван Петров"),
        WorkCard(id: "T-201", title: "Принято: Настройка рассылки уведомлений", column: .new, quadrant: 4, who: "Иван Петров", comments: 1),
        WorkCard(id: "T-182", title: "Запись на прием", column: .back, quadrant: 4),
        WorkCard(id: "T-198", title: "Ваш заказ успешно оплачен - 1091174195", column: .new, quadrant: 4),
        WorkCard(id: "T-197", title: "Под вопросом: Настройка рассылки уведомлений", column: .new, quadrant: 4),
    ]

    static let decisions: [Decision] = [
        Decision(id: "PRJ-109", group: .manage, kind: "Ответить", title: "Историю задачи хранить с релиза 1 или восстанавливать на дату?", options: ["С релиза 1", "Восстанавливать на дату", "Решить после выкладки"]),
        Decision(id: "PRJ-31", group: .manage, kind: "Ответить", title: "Двухфакторный вход и выгрузка данных остаются бесплатными всегда?", options: ["Да, всегда бесплатно", "Только на время релиза 1"]),
        Decision(id: "PRJ-1232", group: .money, kind: "Одобрить", title: "Считать деньги по ставке договора на дату списания?", options: ["Считать так", "Пока только часы, без денег"]),
        Decision(id: "PRJ-1557", group: .manage, kind: "Одобрить", title: "Сливать в чистой копии основной ветки, не останавливая очередь?", options: ["Да", "Останавливать очередь при конфликте"]),
        Decision(id: "PROV", group: .money, kind: "Деньги", title: "У провайдера пустой баланс. Сборку не возвращать в очередь, пока счёт пуст.", options: ["Оставить стоянку", "Пополню и напишу"], blocked: true),
    ]

    static let tree: [TreeNode] = [
        TreeNode(id: "desk", kind: .project, name: "desk", done: 40, total: 174, children: [
            TreeNode(id: "PRJ-80", kind: .epic, name: "Задачи: понятные уровни, управление и сортировка", done: 0, total: 11, children: [
                TreeNode(id: "PRJ-877", kind: .feature, name: "Доски и история задачи", done: 0, total: 2, children: [
                    TreeNode(id: "PRJ-109", kind: .task, name: "После Релиза 1: история задачи и восстановление на дату", flag: .ask, wait: "ждёт вашего ответа", ago: "1 дн"),
                ]),
                TreeNode(id: "PRJ-876", kind: .feature, name: "Фильтры списков", done: 0, total: 2, children: [
                    TreeNode(id: "PRJ-723", kind: .task, name: "QA6 C-08 — нет «ИЛИ» по нескольким квадрантам в фильтре задач", flag: .block, wait: "стоит: нет денег у провайдера", ago: "4 дн", parent: "PRJ-876"),
                ]),
            ]),
            TreeNode(id: "PRJ-81", kind: .epic, name: "Автоматизация разработки: меньше токенов, быстрее цикл", done: 80, total: 108),
            TreeNode(id: "PRJ-84", kind: .epic, name: "Корпоративная лента новостей"),
            TreeNode(id: "PRJ-85", kind: .epic, name: "Командные обсуждения и внешние участники"),
        ]),
    ]
}
