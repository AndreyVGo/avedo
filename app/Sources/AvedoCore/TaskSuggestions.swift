import Foundation

/// Подсказка задачи к письму: идентификатор карточки, причина по-русски и вес.
/// Подсказка ничего не привязывает и не пишет в файл задачи.
public struct TaskSuggestion: Equatable, Sendable, Identifiable {
    public var id: String
    public var reason: String
    public var score: Int

    public init(id: String, reason: String, score: Int) {
        self.id = id
        self.reason = reason
        self.score = score
    }
}

/// Чистая функция автоподсказок задач к письму (шаг 6 #53).
///
/// Причины и веса:
/// - e-mail отправителя → `Person.email` → ответственный (`card.who`, вес 4)
///   и компания человека → задачи заказчика (ветка `.customer`, вес 3);
/// - пересечение значимых слов темы письма с названием/описанием задачи
///   (стоп-слова отброшены, порог: 2 слова или 1 слово длиной от 6 букв,
///   вес 2 за слово, но не больше 6);
/// - номер задачи, договора или узла дерева целым токеном темы
///   (только существующие, вес 3);
/// - та же нормализованная тема среди уже связанных писем карточки (вес 3).
///
/// Для карточки причины объединяются: `score` — сумма весов различных причин,
/// `reason` — причины по убыванию веса через ` · ` (главная первая).
/// Дубли по `id` карточки схлопываются, уже связанные карточки исключаются,
/// сортировка: `score` по убыванию, затем `id` по возрастанию.
public enum TaskSuggestions {
    static let weightResponsible = 4
    static let weightCustomer = 3
    static let weightNumber = 3
    static let weightSameSubject = 3
    static let weightWord = 2
    static let maxWordScore = 6

    static let stopWords: Set<String> = [
        "и", "в", "во", "на", "с", "со", "по", "для", "от", "до", "не", "что", "как",
        "это", "за", "из", "к", "ко", "о", "об", "про", "у", "при", "над", "под", "без",
        "же", "ли", "бы", "а", "но", "или", "если", "то", "так", "его", "ее", "её", "их",
        "он", "она", "они", "мы", "вы", "я", "ты", "этот", "эта", "эти", "тот", "та", "те",
        "весь", "вся", "все", "уже", "еще", "ещё", "будет", "есть", "нет", "надо", "нужно",
        "можно", "очень", "привет", "добрый", "день", "здравствуйте", "письмо", "письма",
        "ответ", "вопрос", "тема", "вам", "нас", "вас", "нам", "или", "чем", "тем", "том",
        "the", "a", "an", "of", "to", "in", "for", "and", "or", "re", "fwd", "fw", "on",
        "at", "by", "with", "from", "is", "are", "be", "this", "that", "it", "as", "your",
        "you", "we", "our", "hello", "hi", "dear", "please", "was", "were", "has", "have",
    ]

    public static func suggest(
        letter: AvedoLetter,
        cards: [WorkCard],
        people: [Person],
        companies: [Company],
        contracts: [ContractNode],
        tree: [TreeNode],
        linkedKeys: Set<String>,
        limit: Int = 5
    ) -> [TaskSuggestion] {
        guard limit > 0 else { return [] }

        let letterKeys = linkKeys(for: letter)
        var excluded = linkedKeys
        for card in cards where card.letters.contains(where: { letterKeys.contains($0.linkKey) }) {
            excluded.insert(card.id)
        }

        var contributions: [String: [Contribution]] = [:]

        func add(_ cardID: String, _ reason: String, _ weight: Int) {
            contributions[cardID, default: []].append(Contribution(reason: reason, weight: weight))
        }

        addSenderReasons(
            letter: letter, cards: cards, people: people, companies: companies, add: add
        )
        addWordReasons(letter: letter, cards: cards, add: add)
        addNumberReasons(
            letter: letter, cards: cards, contracts: contracts, tree: tree, add: add
        )
        addSameSubjectReasons(letter: letter, cards: cards, add: add)

        var result: [TaskSuggestion] = []
        for (cardID, items) in contributions where !excluded.contains(cardID) {
            var ordered: [Contribution] = []
            var indexByReason: [String: Int] = [:]
            for item in items {
                if let index = indexByReason[item.reason] {
                    if item.weight > ordered[index].weight {
                        ordered[index].weight = item.weight
                    }
                } else {
                    indexByReason[item.reason] = ordered.count
                    ordered.append(item)
                }
            }
            let sorted = ordered.enumerated().sorted { left, right in
                if left.element.weight != right.element.weight {
                    return left.element.weight > right.element.weight
                }
                return left.offset < right.offset
            }.map(\.element)
            let score = sorted.reduce(0) { $0 + $1.weight }
            let reason = sorted.map(\.reason).joined(separator: " · ")
            result.append(TaskSuggestion(id: cardID, reason: reason, score: score))
        }

        result.sort { left, right in
            if left.score != right.score { return left.score > right.score }
            return left.id < right.id
        }
        return Array(result.prefix(limit))
    }

    // MARK: - Причины

    private struct Contribution {
        var reason: String
        var weight: Int
    }

    private static func addSenderReasons(
        letter: AvedoLetter,
        cards: [WorkCard],
        people: [Person],
        companies: [Company],
        add: (String, String, Int) -> Void
    ) {
        let address = MailAddress.address(from: letter.sender)
        guard !address.isEmpty else { return }

        for person in people {
            guard let rawEmail = person.email?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawEmail.isEmpty,
                  rawEmail.lowercased() == address
            else { continue }

            let personName = trimmed(person.name)
            guard !personName.isEmpty else { continue }
            let loweredName = personName.lowercased()
            for card in cards {
                guard let who = card.who.map(trimmed), !who.isEmpty, who.lowercased() == loweredName
                else { continue }
                add(card.id, "Ответственный: \(personName)", weightResponsible)
            }

            guard let companyID = person.companyID,
                  let company = companies.first(where: { $0.id == companyID })
            else { continue }
            let companyName = trimmed(company.name)
            guard !companyName.isEmpty else { continue }
            let loweredCompany = companyName.lowercased()
            for card in cards {
                let isCustomer = card.branches.contains { branch in
                    branch.kind == .customer && trimmed(branch.name).lowercased() == loweredCompany
                }
                if isCustomer {
                    add(card.id, "Заказчик: \(companyName)", weightCustomer)
                }
            }
        }
    }

    private static func addWordReasons(
        letter: AvedoLetter,
        cards: [WorkCard],
        add: (String, String, Int) -> Void
    ) {
        let subjectWords = significantWords(from: letter.subject)
        guard !subjectWords.isEmpty else { return }

        for card in cards {
            let cardTokens = wordTokens(in: card.title + " " + card.description)
            guard !cardTokens.isEmpty else { continue }
            var matched: [String] = []
            for word in subjectWords where cardTokens.contains(where: { tokensMatch(word, $0) }) {
                matched.append(word)
            }
            guard !matched.isEmpty else { continue }
            let passesThreshold = matched.count >= 2
                || (matched.count == 1 && matched[0].count >= 6)
            guard passesThreshold else { continue }
            let score = min(matched.count * weightWord, maxWordScore)
            let shown = matched.prefix(4).joined(separator: ", ")
            add(card.id, "Совпадение слов: \(shown)", score)
        }
    }

    private static func addNumberReasons(
        letter: AvedoLetter,
        cards: [WorkCard],
        contracts: [ContractNode],
        tree: [TreeNode],
        add: (String, String, Int) -> Void
    ) {
        let tokens = identifierTokens(in: letter.subject)
        guard !tokens.isEmpty else { return }
        let tokenSet = Set(tokens.map { $0.lowercased() })

        // Карточки с совпавшим id.
        for card in cards where tokenSet.contains(card.id.lowercased()) {
            add(card.id, "Номер в письме: \(card.id)", weightNumber)
        }

        // Договоры: карточки с веткой .contract, указывающей на договор.
        for contract in flatten(contracts) where tokenSet.contains(contract.id.lowercased()) {
            let token = contract.id.lowercased()
            let title = trimmed(contract.title).lowercased()
            let id = trimmed(contract.id).lowercased()
            for card in cards {
                let matches = card.branches.contains { branch in
                    guard branch.kind == .contract else { return false }
                    let name = trimmed(branch.name).lowercased()
                    return name == id || (!title.isEmpty && name == title) || name.contains(token)
                }
                if matches {
                    add(card.id, "Номер в письме: \(contract.id)", weightNumber)
                }
            }
        }

        // Узлы дерева: карточки с веткой, называющей узел или его id.
        for node in flatten(tree) where tokenSet.contains(node.id.lowercased()) {
            let token = node.id.lowercased()
            let name = trimmed(node.name).lowercased()
            let id = trimmed(node.id).lowercased()
            for card in cards {
                let matches = card.branches.contains { branch in
                    let branchName = trimmed(branch.name).lowercased()
                    return branchName == id || (!name.isEmpty && branchName == name) || branchName.contains(token)
                }
                if matches {
                    add(card.id, "Номер в письме: \(node.id)", weightNumber)
                }
            }
        }
    }

    private static func addSameSubjectReasons(
        letter: AvedoLetter,
        cards: [WorkCard],
        add: (String, String, Int) -> Void
    ) {
        let normalized = MailThreads.normalize(letter.subject)
        guard !normalized.isEmpty, normalized != "(без темы)" else { return }
        for card in cards {
            let matches = card.letters.contains { link in
                let subject = trimmed(link.subject)
                guard !subject.isEmpty else { return false }
                return MailThreads.normalize(subject) == normalized
            }
            if matches {
                add(card.id, "Та же тема переписки", weightSameSubject)
            }
        }
    }

    // MARK: - Ключи письма

    /// Возможные канонические ключи ссылки для письма.
    /// У письма с RFC-номером — rfc-ключ; иначе — составной ключ
    /// аккаунт/ящик/номер письма, собранный из `mailboxID`.
    static func linkKeys(for letter: AvedoLetter) -> Set<String> {
        var keys: Set<String> = []
        if let rfc = MailRFCID.normalized(letter.rfcID) {
            keys.insert(MailLinkKey.rfcPrefix + rfc)
        }
        if let parts = MailIdentity.splitMailbox(letter.mailboxID) {
            keys.insert(MailLinkKey.composite(account: parts.account, mailbox: parts.name, appID: letter.messageID))
            keys.insert(MailLinkKey.composite(account: parts.account, mailbox: letter.mailboxID, appID: letter.messageID))
        } else {
            keys.insert(MailLinkKey.composite(account: "", mailbox: letter.mailboxID, appID: letter.messageID))
        }
        return keys
    }

    // MARK: - Токены и слова

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Значимые слова темы в порядке появления, в нижнем регистре, без повторов.
    static func significantWords(from text: String) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for raw in rawWordTokens(text) {
            let lower = raw.lowercased()
            guard !seen.contains(lower) else { continue }
            guard isSignificant(lower: lower, raw: raw) else { continue }
            seen.insert(lower)
            result.append(lower)
        }
        return result
    }

    private static func isSignificant(lower: String, raw: String) -> Bool {
        guard lower.contains(where: { $0.isLetter }) else { return false }
        guard !stopWords.contains(lower) else { return false }
        if lower.count >= 4 { return true }
        if lower.count == 3 {
            let letters = raw.filter { $0.isLetter }
            return !letters.isEmpty && letters == letters.uppercased() && letters != letters.lowercased()
        }
        return false
    }

    private static func rawWordTokens(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        for character in text {
            if character.isLetter || character.isNumber {
                current.append(character)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// Токены карточки в нижнем регистре для сравнения слов.
    private static func wordTokens(in text: String) -> Set<String> {
        Set(rawWordTokens(text)
            .map { $0.lowercased() }
            .filter { $0.count >= 3 && $0.contains(where: { $0.isLetter }) })
    }

    /// Совпадение слов: точное или общий префикс не короче 5 букв.
    private static func tokensMatch(_ left: String, _ right: String) -> Bool {
        if left == right { return true }
        guard left.count >= 5, right.count >= 5 else { return false }
        var matched = 0
        var leftIndex = left.startIndex
        var rightIndex = right.startIndex
        while leftIndex < left.endIndex, rightIndex < right.endIndex {
            guard left[leftIndex] == right[rightIndex] else { break }
            matched += 1
            leftIndex = left.index(after: leftIndex)
            rightIndex = right.index(after: rightIndex)
        }
        return matched >= 5
    }

    /// Токены-идентификаторы темы: целые слова с допустимыми внутри `- _ . /`,
    /// краевая пунктуация срезается. Нужны для номера задачи/договора/эпика.
    static func identifierTokens(in text: String) -> [String] {
        var raw: [String] = []
        var current = ""
        func isAllowed(_ character: Character) -> Bool {
            character.isLetter || character.isNumber
                || character == "-" || character == "_" || character == "." || character == "/"
        }
        for character in text {
            if isAllowed(character) {
                current.append(character)
            } else if !current.isEmpty {
                raw.append(current)
                current = ""
            }
        }
        if !current.isEmpty { raw.append(current) }

        var result: [String] = []
        var seen: Set<String> = []
        for token in raw {
            let cleaned = trimEdgePunctuation(token)
            guard cleaned.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let lower = cleaned.lowercased()
            guard !seen.contains(lower) else { continue }
            seen.insert(lower)
            result.append(cleaned)
        }
        return result
    }

    private static func trimEdgePunctuation(_ token: String) -> String {
        var text = Substring(token)
        while let first = text.first, !(first.isLetter || first.isNumber) {
            text = text.dropFirst()
        }
        while let last = text.last, !(last.isLetter || last.isNumber) {
            text = text.dropLast()
        }
        return String(text)
    }

    private static func flatten(_ nodes: [ContractNode]) -> [ContractNode] {
        nodes.flatMap { [$0] + flatten($0.children) }
    }

    private static func flatten(_ nodes: [TreeNode]) -> [TreeNode] {
        nodes.flatMap { [$0] + flatten($0.children) }
    }
}
