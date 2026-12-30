import Foundation

extension AvedoModel {
    // MARK: - Ссылка из письма

    /// Ссылка на письмо для поля `letters:`. Синтетическая сводная папка
    /// «Непрочитанные» в ссылку не попадает: берётся реальный ящик письма,
    /// а если его нет — возвращается nil.
    public func letterLink(for letter: AvedoLetter) -> TaskLetterLink? {
        guard let box = realLetterBox(for: letter) else { return nil }
        let rfc = MailRFCID.normalized(letter.rfcID)
        if rfc == nil && box.appID.isEmpty { return nil }
        return TaskLetterLink(
            rfcID: rfc,
            account: box.account,
            mailbox: box.mailbox,
            appID: box.appID,
            subject: MailLetterLinks.normalizedSubject(letter.subject)
        )
    }

    private func realLetterBox(for letter: AvedoLetter) -> (account: String, mailbox: String, appID: String)? {
        let appID = MailLetterLinks.appID(of: letter)
        if let box = MailLetterLinks.realMailbox(of: letter) {
            return (box.account, box.mailbox, appID)
        }
        if let entry = mailIndexEntries[letter.id],
           let box = MailLetterLinks.realMailbox(entry.mailboxID) {
            return (box.account, box.name, appID)
        }
        if let rfc = MailRFCID.normalized(letter.rfcID),
           let record = mailIndexDerived().byRFCRealMailbox[rfc],
           let box = MailLetterLinks.realMailbox(record.entry.mailboxID) {
            return (box.account, box.name, appID)
        }
        return nil
    }

    /// Ключ письма: `rfc:` при наличии RFC-номера, иначе составной ключ по реальному ящику.
    public func letterLinkKey(for letter: AvedoLetter) -> String? {
        if let rfc = MailRFCID.normalized(letter.rfcID) {
            return MailLinkKey.rfcPrefix + rfc
        }
        if let box = MailLetterLinks.realMailbox(of: letter) {
            let appID = MailLetterLinks.appID(of: letter)
            if !appID.isEmpty {
                return MailLinkKey.composite(account: box.account, mailbox: box.mailbox, appID: appID)
            }
        }
        return nil
    }

    // MARK: - Привязка и отвязка

    @discardableResult
    public func bindLetter(_ cardID: String, letter: AvedoLetter) -> Bool {
        guard let link = letterLink(for: letter) else { return false }
        return bindLetterLink(cardID, link: link)
    }

    @discardableResult
    public func bindLetterLink(_ cardID: String, link: TaskLetterLink) -> Bool {
        guard let current = card(cardID) else { return false }
        var clean = link
        clean.subject = MailLetterLinks.normalizedSubject(link.subject)
        guard clean.account != MailIdentity.smartUnreadAccount else { return false }
        if clean.rfcID == nil {
            guard !clean.account.isEmpty, !clean.mailbox.isEmpty, !clean.appID.isEmpty else { return false }
        }
        guard MailLinkKey.parse(clean.linkKey) != nil else { return false }
        if current.letters.contains(where: { $0.linkKey == clean.linkKey }) { return true }
        if clean.subject.isEmpty, let entry = indexEntry(for: clean) {
            clean.subject = MailLetterLinks.normalizedSubject(entry.subject)
        }
        return updateCard(cardID) { $0.letters.append(clean) }
    }

    public func unbindLetter(_ cardID: String, key: String) {
        updateCard(cardID) { $0.letters.removeAll { $0.linkKey == key } }
    }

    // MARK: - Задача из письма

    @discardableResult
    public func createTask(fromMail letter: AvedoLetter) -> String? {
        let subject = MailLetterLinks.normalizedSubject(letter.subject)
        guard let title = trimmedNonEmpty(subject) else { return nil }
        guard let link = letterLink(for: letter) else { return nil }
        let id = nextID(prefix: "local", taken: Set(cards.map(\.id)))
        cards.append(
            WorkCard(
                id: id,
                title: title,
                column: .new,
                quadrant: 4,
                letters: [link]
            )
        )
        query = ""
        show(layout: .board)
        open(id)
        return id
    }

    // MARK: - Связанные задачи и связанные письма

    public func linkedCards(for letter: AvedoLetter) -> [WorkCard] {
        let keys = MailLetterLinks.keys(for: letter)
        guard !keys.isEmpty else { return [] }
        let map = cardsByLetterLinkKey()
        var indices: [Int] = []
        for key in keys {
            indices.append(contentsOf: map[key] ?? [])
        }
        return cardsAt(indices)
    }

    public func linkedCards(for link: TaskLetterLink) -> [WorkCard] {
        let map = cardsByLetterLinkKey()
        return cardsAt(map[link.linkKey] ?? [])
    }

    private func cardsByLetterLinkKey() -> [String: [Int]] {
        if mailCardsByLinkKeyVersion == cardsVersion, let cached = mailCardsByLinkKeyCache {
            return cached
        }
        var map: [String: [Int]] = [:]
        for (index, card) in cards.enumerated() {
            for link in card.letters {
                map[link.linkKey, default: []].append(index)
            }
        }
        mailCardsByLinkKeyCache = map
        mailCardsByLinkKeyVersion = cardsVersion
        return map
    }

    private func cardsAt(_ indices: [Int]) -> [WorkCard] {
        guard !indices.isEmpty else { return [] }
        var seen = Set<Int>()
        let unique = indices.filter { seen.insert($0).inserted }.sorted()
        return unique.compactMap { cards.indices.contains($0) ? cards[$0] : nil }
    }

    public func linkedLetterKeys() -> Set<String> {
        if mailLinkedKeysVersion == cardsVersion, let cached = mailLinkedKeysCache {
            return cached
        }
        var keys = Set<String>()
        for card in cards {
            for link in card.letters {
                keys.insert(link.linkKey)
            }
        }
        mailLinkedKeysCache = keys
        mailLinkedKeysVersion = cardsVersion
        return keys
    }

    public func isLetterLinked(_ letter: AvedoLetter) -> Bool {
        MailLetterLinks.isLinked(letter, keys: linkedLetterKeys())
    }

    public func isLetterLinked(_ link: TaskLetterLink) -> Bool {
        linkedLetterKeys().contains(link.linkKey)
    }

    // MARK: - Локальный индекс

    public func indexEntry(for link: TaskLetterLink) -> MailIndexEntry? {
        indexMatch(for: link)?.entry
    }

    private func mailIndexDerived() -> MailIndexDerived {
        if let cached = mailIndexDerivedCache, cached.version == mailIndexVersion {
            return cached
        }
        var byRFC: [String: MailIndexRecord] = [:]
        var byRFCRealMailbox: [String: MailIndexRecord] = [:]
        var byMailboxMessage: [MailIndexMailboxKey: MailIndexRecord] = [:]

        func better(_ candidate: MailIndexRecord, than current: MailIndexRecord) -> Bool {
            if candidate.entry.received != current.entry.received {
                return candidate.entry.received > current.entry.received
            }
            return candidate.id < current.id
        }

        func betterRealMailbox(_ candidate: MailIndexRecord, than current: MailIndexRecord) -> Bool {
            if candidate.entry.received != current.entry.received {
                return candidate.entry.received > current.entry.received
            }
            if candidate.entry.messageID != current.entry.messageID {
                return candidate.entry.messageID < current.entry.messageID
            }
            return candidate.id < current.id
        }

        for (id, entry) in mailIndexEntries {
            let record = MailIndexRecord(id: id, entry: entry)
            if let rfc = MailRFCID.normalized(entry.rfcID) {
                if let current = byRFC[rfc] {
                    if better(record, than: current) { byRFC[rfc] = record }
                } else {
                    byRFC[rfc] = record
                }
                if MailLetterLinks.realMailbox(entry.mailboxID) != nil {
                    if let current = byRFCRealMailbox[rfc] {
                        if betterRealMailbox(record, than: current) { byRFCRealMailbox[rfc] = record }
                    } else {
                        byRFCRealMailbox[rfc] = record
                    }
                }
            }
            let key = MailIndexMailboxKey(mailboxID: entry.mailboxID, messageID: entry.messageID)
            if let current = byMailboxMessage[key] {
                if better(record, than: current) { byMailboxMessage[key] = record }
            } else {
                byMailboxMessage[key] = record
            }
        }

        let sorted = mailIndexEntries.sorted { lhs, rhs in
            if lhs.value.received != rhs.value.received {
                return lhs.value.received > rhs.value.received
            }
            return lhs.key < rhs.key
        }
        var pickerEntries: [MailPickerEntry] = []
        pickerEntries.reserveCapacity(sorted.count)
        for (id, entry) in sorted {
            pickerEntries.append(MailPickerEntry(
                id: id,
                subjectLower: entry.subject.lowercased(),
                senderLower: entry.sender.lowercased(),
                link: pickerLink(id: id, entry: entry)
            ))
        }
        let derived = MailIndexDerived(
            version: mailIndexVersion,
            byRFC: byRFC,
            byRFCRealMailbox: byRFCRealMailbox,
            byMailboxMessage: byMailboxMessage,
            pickerEntries: pickerEntries
        )
        mailIndexDerivedCache = derived
        return derived
    }

    private func indexMatch(for link: TaskLetterLink) -> (id: String, entry: MailIndexEntry)? {
        if let rfc = MailRFCID.normalized(link.rfcID) {
            if let best = mailIndexDerived().byRFC[rfc] {
                return (best.id, best.entry)
            }
        }
        guard !link.appID.isEmpty else { return nil }
        let rawMailbox = MailIdentity.mailbox(account: link.account, name: link.mailbox)
        guard let mailboxID = MailLetterLinks.realMailboxID(rawMailbox) else { return nil }
        let directID = MailIdentity.letter(mailboxID: mailboxID, messageID: link.appID)
        if let entry = mailIndexEntries[directID],
           entry.mailboxID == mailboxID,
           entry.messageID == link.appID {
            return (directID, entry)
        }
        let key = MailIndexMailboxKey(mailboxID: mailboxID, messageID: link.appID)
        if let best = mailIndexDerived().byMailboxMessage[key] {
            return (best.id, best.entry)
        }
        return nil
    }

    /// Пикер «Добавить письмо»: только локальный `mail-index.json`, без чтения Mail.app.
    public func pickerLetters(query: String) -> [TaskLetterLink] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cacheKey = MailPickerQueryKey(needle: needle, version: mailIndexVersion)
        if let cached = mailPickerCache[cacheKey] {
            touchMailPickerCache(cacheKey)
            return cached
        }
        var seen = Set<String>()
        var result: [TaskLetterLink] = []
        for item in mailIndexDerived().pickerEntries {
            if !needle.isEmpty {
                guard item.subjectLower.contains(needle) || item.senderLower.contains(needle) else { continue }
            }
            guard let link = item.link else { continue }
            guard seen.insert(link.linkKey).inserted else { continue }
            result.append(link)
        }
        rememberMailPicker(cacheKey, links: result)
        return result
    }

    private func touchMailPickerCache(_ key: MailPickerQueryKey) {
        guard let index = mailPickerCacheOrder.firstIndex(of: key),
              index != mailPickerCacheOrder.count - 1 else { return }
        mailPickerCacheOrder.remove(at: index)
        mailPickerCacheOrder.append(key)
    }

    private func rememberMailPicker(_ key: MailPickerQueryKey, links: [TaskLetterLink]) {
        if mailPickerCache[key] == nil {
            mailPickerCacheOrder.append(key)
        } else {
            touchMailPickerCache(key)
        }
        mailPickerCache[key] = links
        while mailPickerCacheOrder.count > MailPickerCache.limit {
            let evicted = mailPickerCacheOrder.removeFirst()
            mailPickerCache.removeValue(forKey: evicted)
        }
    }

    private func pickerLink(id: String, entry: MailIndexEntry) -> TaskLetterLink? {
        guard let parts = MailIdentity.splitLetter(id) else { return nil }
        var account = parts.account
        var mailbox = parts.name
        var appID = parts.messageID.isEmpty ? entry.messageID : parts.messageID
        if account.isEmpty || account == MailIdentity.smartUnreadAccount {
            guard let box = MailLetterLinks.realMailbox(entry.mailboxID) else { return nil }
            account = box.account
            mailbox = box.name
            appID = entry.messageID
        }
        guard !account.isEmpty, !mailbox.isEmpty, !appID.isEmpty else { return nil }
        let link = TaskLetterLink(
            rfcID: entry.rfcID,
            account: account,
            mailbox: mailbox,
            appID: appID,
            subject: MailLetterLinks.normalizedSubject(entry.subject)
        )
        guard MailLinkKey.parse(link.linkKey) != nil else { return nil }
        return link
    }

    // MARK: - Открытие письма из задачи

    /// Явное действие «Открыть в Почте»: переключает раздел, выбирает реальный ящик,
    /// делает одно чтение почты и открывает письмо. Связь при ошибке не удаляется.
    public func openLetterFromTask(_ link: TaskLetterLink, mailboxHint: String? = nil) {
        taskLetterNotice = nil
        guard let mailStore else {
            taskLetterNotice = "Почта не подключена"
            return
        }
        let hint = MailLetterLinks.realMailboxID(mailboxHint)
        let index = indexMatch(for: link)
        let targetMailbox = hint
            ?? index.flatMap { MailLetterLinks.realMailboxID($0.entry.mailboxID) }
            ?? linkMailboxID(link)

        if place.section != .mail {
            place.section = .mail
            resetScreenSelection()
            persist()
        }
        if let targetMailbox {
            if mailMailboxID != targetMailbox {
                knownMailIDs = nil
                stopMailIndexing()
                mailMailboxID = targetMailbox
                letterBody = nil
                selectedLetterID = nil
                outgoing = nil
            }
        } else if mailMailboxID == MailIdentity.smartUnreadID {
            mailMailboxID = nil
        }

        performMailLoad(force: true) { [weak self] picture in
            guard let self else { return }
            self.finishOpenLetterFromTask(link: link, picture: picture)
        }
    }

    private func linkMailboxID(_ link: TaskLetterLink) -> String? {
        guard !link.account.isEmpty,
              !link.mailbox.isEmpty,
              link.account != MailIdentity.smartUnreadAccount else { return nil }
        return MailIdentity.mailbox(account: link.account, name: link.mailbox)
    }

    private func finishOpenLetterFromTask(
        link: TaskLetterLink,
        picture: MailPicture?
    ) {
        guard place.section == .mail else { return }
        guard let picture else {
            taskLetterNotice = "Не удалось прочитать почту"
            return
        }
        if let letter = matchLoadedLetter(link, in: picture.letters) {
            taskLetterNotice = nil
            openLetter(letter.id)
            return
        }
        guard let match = indexMatch(for: link),
              let target = indexTarget(id: match.id, entry: match.entry) else {
            taskLetterNotice = "Письмо не найдено"
            return
        }
        if picture.mailboxID == target.mailboxID {
            taskLetterNotice = nil
            openLetterForTaskLink(target.letterID)
            return
        }
        // Письмо в индексе числится в другом реальном ящике — загружаем его и открываем по appID.
        knownMailIDs = nil
        stopMailIndexing()
        mailMailboxID = target.mailboxID
        letterBody = nil
        selectedLetterID = nil
        outgoing = nil
        performMailLoad(force: true) { [weak self] second in
            guard let self else { return }
            guard second != nil else {
                self.taskLetterNotice = "Не удалось прочитать почту"
                return
            }
            self.taskLetterNotice = nil
            self.openLetterForTaskLink(target.letterID)
        }
    }

    private func matchLoadedLetter(_ link: TaskLetterLink, in letters: [AvedoLetter]) -> AvedoLetter? {
        if let rfc = MailRFCID.normalized(link.rfcID),
           let found = letters.first(where: { MailRFCID.normalized($0.rfcID) == rfc }) {
            return found
        }
        guard !link.account.isEmpty,
              !link.mailbox.isEmpty,
              !link.appID.isEmpty,
              link.account != MailIdentity.smartUnreadAccount else { return nil }
        return letters.first { letter in
            guard let box = MailLetterLinks.realMailbox(of: letter) else { return false }
            return box.account == link.account
                && box.mailbox == link.mailbox
                && MailLetterLinks.appID(of: letter) == link.appID
        }
    }

    private func indexTarget(id: String, entry: MailIndexEntry) -> (letterID: String, mailboxID: String)? {
        if let box = MailLetterLinks.realMailbox(entry.mailboxID) {
            let mailboxID = MailIdentity.mailbox(account: box.account, name: box.name)
            let appID = entry.messageID.isEmpty
                ? (MailIdentity.splitLetter(id)?.messageID ?? "")
                : entry.messageID
            guard !appID.isEmpty else { return nil }
            return (MailIdentity.letter(mailboxID: mailboxID, messageID: appID), mailboxID)
        }
        guard let parts = MailIdentity.splitLetter(id),
              !parts.account.isEmpty,
              parts.account != MailIdentity.smartUnreadAccount else { return nil }
        let mailboxID = MailIdentity.mailbox(account: parts.account, name: parts.name)
        return (id, mailboxID)
    }

    private func openLetterForTaskLink(_ letterID: String) {
        openLetter(letterID) { [weak self] found in
            guard let self else { return }
            self.taskLetterNotice = found ? nil : "Письмо не найдено"
        }
    }
}
