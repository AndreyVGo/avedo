import Foundation

private let deskArchiveNames: Set<String> = ["archive", "архив"]
private let deskJunkNames: Set<String> = ["junk", "спам", "нежелательная почта", "spam"]

extension DeskModel {
    public func loadMail(force: Bool = false) {
        guard place.section == .mail else { return }
        if !force, mailChecking { return }
        startMailLoad(force: force, origin: .mailSection)
    }

    /// Заранее читает текущий ящик, пока открыт другой раздел (например, «Сегодня»),
    /// чтобы при переходе в «Почту» показать готовые данные без ожидания.
    public func prefetchMail() {
        guard place.section != .mail, !mailChecking else { return }
        guard mailStore != nil else { return }
        loadMailIndexIfNeeded()
        let mailboxID = mailMailboxID
        if cachedMailPicture(for: mailboxID) != nil { return }
        startMailLoad(force: false, origin: .prefetch)
    }

    /// Повторная проверка подключения из настроек и с экрана «Почта не подключена».
    /// Не зависит от открытого раздела: сначала проверяет доступ, потом читает ящик.
    public func recheckMail() {
        guard !mailChecking else { return }
        guard let mailStore else {
            mailIssue = .failed("")
            return
        }
        mailChecking = true
        mailStore.probe { [weak self] issue in
            guard let self else { return }
            guard let issue else {
                self.mailIssue = nil
                self.startMailLoad(force: true, origin: .status)
                return
            }
            self.mailIssue = issue
            self.mailChecking = false
        }
    }

    /// Сводка для настроек: подключение, аккаунты, ящики, непрочитанные, время загрузки.
    public var mailStatus: MailStatus {
        var status = MailStatus(
            issue: mailIssue,
            lastLoaded: mailLastLoaded,
            checking: mailChecking
        )
        if case .connected(let picture) = mailLink {
            let real = picture.mailboxes.filter { $0.account != MailIdentity.smartUnreadAccount }
            status.connected = !real.isEmpty
            status.accounts = orderedMailAccounts().count
            status.mailboxes = real.count
            status.unread = real.filter(\.inbox).reduce(0) { $0 + $1.unread }
            if status.issue == .noAccounts, status.connected {
                status.issue = nil
            }
        }
        return status
    }

    private func cachedMailPicture(for mailboxID: String?) -> MailPicture? {
        let key = MailPictureCacheKey(mailboxID: mailboxID)
        guard let entry = mailPictureCache[key] else { return nil }
        let age = mailCacheNow().timeIntervalSince(entry.loadedAt)
        guard age >= 0, age < mailCacheTTL else {
            removeCachedMailPicture(mailboxID: mailboxID)
            return nil
        }
        return entry.picture
    }

    private func storeMailPicture(_ picture: MailPicture, requestedMailboxID: String?) {
        let entry = MailPictureCacheEntry(picture: picture, loadedAt: mailCacheNow())
        putCachedMailPicture(entry, mailboxID: requestedMailboxID)
        if let resolved = picture.mailboxID, resolved != requestedMailboxID {
            putCachedMailPicture(entry, mailboxID: resolved)
        }
    }

    private func putCachedMailPicture(_ entry: MailPictureCacheEntry, mailboxID: String?) {
        let key = MailPictureCacheKey(mailboxID: mailboxID)
        if mailPictureCache[key] == nil {
            mailPictureCacheOrder.append(key)
        }
        mailPictureCache[key] = entry
        while mailPictureCacheOrder.count > 8 {
            let evicted = mailPictureCacheOrder.removeFirst()
            mailPictureCache.removeValue(forKey: evicted)
        }
    }

    private struct MailCacheFile: Codable {
        var picture: MailPicture
        var loadedAt: Double
    }

    private enum MailCachePolicy {
        static let maxAge: TimeInterval = 7 * 24 * 3600
    }

    private var mailCacheURL: URL? {
        if let mailCacheFileURL { return mailCacheFileURL }
        guard let store, (store as? any StoreDirectoryProviding) != nil else { return nil }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("mail-cache.json")
    }

    private func readMailCache(for mailboxID: String?) -> MailCacheFile? {
        guard let url = mailCacheURL,
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(MailCacheFile.self, from: data) else { return nil }
        let age = mailCacheNow().timeIntervalSince1970 - file.loadedAt
        guard age >= 0, age <= MailCachePolicy.maxAge else { return nil }
        if let mailboxID, file.picture.mailboxID != mailboxID { return nil }
        return file
    }

    private func writeMailCache(_ picture: MailPicture, at date: Date) {
        guard let url = mailCacheURL,
              let data = try? JSONEncoder().encode(MailCacheFile(
                  picture: picture,
                  loadedAt: date.timeIntervalSince1970
              )) else { return }
        DeskCacheFile.write(data, to: url)
    }

    private func removeMailCache() {
        guard let url = mailCacheURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Показывает снимок с диска, не заполняя известные id и не обновляя TTL.
    private func applyCachedMail(_ picture: MailPicture, loadedAt: Date) {
        mailLink = .connected(picture)
        mailMailboxID = picture.mailboxID
        mailNote = nil
        mailIssue = picture.mailboxes.isEmpty ? .noAccounts : nil
        mailLastLoaded = loadedAt
        mailChecking = false
        mailHydratedFromCache = true
    }

    private func removeCachedMailPicture(mailboxID: String?) {
        let key = MailPictureCacheKey(mailboxID: mailboxID)
        mailPictureCache.removeValue(forKey: key)
        mailPictureCacheOrder.removeAll { $0 == key }
    }

    private func invalidateCachedMailPicture(for mailboxID: String) {
        let keys = mailPictureCache.keys.filter { key in
            key.mailboxID == mailboxID || mailPictureCache[key]?.picture.mailboxID == mailboxID
        }
        for key in keys {
            mailPictureCache.removeValue(forKey: key)
            mailPictureCacheOrder.removeAll { $0 == key }
        }
    }

    private func patchCachedMailLetter(_ id: String, change: (inout DeskLetter) -> Void) {
        for key in mailPictureCacheOrder {
            guard var cached = mailPictureCache[key],
                  let index = cached.picture.letters.firstIndex(where: { $0.id == id }) else { continue }
            var picture = cached.picture
            change(&picture.letters[index])
            cached = MailPictureCacheEntry(picture: picture, loadedAt: cached.loadedAt)
            mailPictureCache[key] = cached
        }
    }

    private func dropCachedMailLetter(_ id: String) {
        for key in mailPictureCacheOrder {
            guard var cached = mailPictureCache[key],
                  cached.picture.letters.contains(where: { $0.id == id }) else { continue }
            var picture = cached.picture
            picture.letters.removeAll { $0.id == id }
            mailPictureCache[key] = MailPictureCacheEntry(picture: picture, loadedAt: cached.loadedAt)
        }
    }

    func performMailLoad(
        force: Bool = false,
        completion: (@MainActor (MailPicture?) -> Void)? = nil
    ) {
        guard place.section == .mail else { return }
        startMailLoad(force: force, origin: .mailSection, completion: completion)
    }

    private enum MailLoadOrigin {
        /// Чтение для раздела «Почта»: ответ применяется, только пока раздел открыт.
        case mailSection
        /// Чтение для настроек: раздел может быть любым.
        case status
        /// Фоновое чтение при запуске, пока открыт «Сегодня».
        case prefetch
    }

    /// Единый путь чтения почты: кеш, запрос в «Почту», применение результата.
    private func startMailLoad(
        force: Bool,
        origin: MailLoadOrigin,
        completion: (@MainActor (MailPicture?) -> Void)? = nil
    ) {
        guard let mailStore else {
            mailLink = .notConnected
            mailIssue = .failed("")
            mailChecking = false
            completion?(nil)
            return
        }
        loadMailIndexIfNeeded()
        DeskPerf.mark("mail.load.begin")
        let mailboxID = mailMailboxID
        if !force, let cached = cachedMailPicture(for: mailboxID) {
            mailLoadToken += 1
            mailLink = .connected(cached)
            mailMailboxID = cached.mailboxID
            mailNote = nil
            mailIssue = cached.mailboxes.isEmpty ? .noAccounts : nil
            mailChecking = false
            completion?(cached)
            return
        }
        if !force, let disk = readMailCache(for: mailboxID) {
            let loadedAt = Date(timeIntervalSince1970: disk.loadedAt)
            mailLoadToken += 1
            applyCachedMail(disk.picture, loadedAt: loadedAt)
            DeskPerf.mark("mail.cache.hydrated letters=\(disk.picture.letters.count)")
            let age = mailCacheNow().timeIntervalSince(loadedAt)
            if age >= 0, age < mailCacheTTL {
                completion?(disk.picture)
                return
            }
        }
        mailLoadToken += 1
        let token = mailLoadToken
        mailChecking = true
        mailStore.load(mailboxID: mailboxID) { [weak self] result in
            guard let self, self.mailLoadToken == token else { return }
            self.mailChecking = false
            if case .mailSection = origin, self.place.section != .mail { return }
            self.applyMailLoad(result, requestedMailboxID: mailboxID)
            DeskPerf.mark("mail.load.end letters=\(result.picture?.letters.count ?? -1)")
            completion?(result.picture)
        }
    }

    /// Применяет результат чтения. При сбое уже показанные письма не стираются:
    /// владелец видит причину и пометку, что данные устарели.
    private func applyMailLoad(_ result: MailLoadResult, requestedMailboxID: String?) {
        switch result {
        case .picture(let picture):
            let ids = Set(picture.letters.map(\.id))
            if let known = knownMailIDs, knownMailboxID == picture.mailboxID {
                let fresh = picture.letters.filter { !known.contains($0.id) && !$0.read }
                if !fresh.isEmpty {
                    mailArrived = fresh
                    mailArrivalToken += 1
                }
            }
            knownMailIDs = ids
            knownMailboxID = picture.mailboxID
            storeMailPicture(picture, requestedMailboxID: requestedMailboxID)
            writeMailCache(picture, at: mailCacheNow())
            mailHydratedFromCache = false
            mailLink = .connected(picture)
            mailMailboxID = picture.mailboxID
            mailNote = nil
            mailIssue = picture.mailboxes.isEmpty ? .noAccounts : nil
            mailLastLoaded = mailCacheNow()
            if mailAutoIndexEnabled, place.section == .mail {
                startMailIndexing()
            }
        case .failure(let issue):
            mailIssue = issue
            if issue.needsAutomationSettings, mailHydratedFromCache {
                mailLink = .notConnected
                mailLastLoaded = nil
                mailHydratedFromCache = false
                removeMailCache()
                letterBody = nil
                selectedLetterID = nil
                outgoing = nil
                return
            }
            guard case .connected = mailLink else {
                mailLink = .notConnected
                letterBody = nil
                selectedLetterID = nil
                outgoing = nil
                return
            }
        }
    }

    private func mailLetter(_ id: String) -> DeskLetter? {
        if let body = letterBody, body.letter.id == id { return body.letter }
        if case .connected(let picture) = mailLink {
            return picture.letters.first { $0.id == id }
        }
        return nil
    }

    private func patchMailLetter(_ id: String, change: (inout DeskLetter) -> Void) {
        if case .connected(var picture) = mailLink,
           let index = picture.letters.firstIndex(where: { $0.id == id }) {
            change(&picture.letters[index])
            mailLink = .connected(picture)
        }
        patchCachedMailLetter(id, change: change)
        if var cached = letterCache[id] {
            change(&cached.letter)
            letterCache[id] = cached
        }
        if var body = letterBody, body.letter.id == id {
            change(&body.letter)
            letterBody = body
        }
    }

    private func dropMailLetter(_ id: String) {
        if case .connected(var picture) = mailLink {
            picture.letters.removeAll { $0.id == id }
            mailLink = .connected(picture)
        }
        dropCachedMailLetter(id)
        letterCache.removeValue(forKey: id)
        letterCacheOrder.removeAll { $0 == id }
        if selectedLetterID == id {
            selectedLetterID = nil
            letterBody = nil
        }
    }

    private func performLetterAction(
        _ id: String,
        note: String? = nil,
        action: @escaping (@escaping @MainActor (Bool) -> Void) -> Void,
        onSuccess: @escaping @MainActor (DeskModel) -> Void
    ) {
        guard place.section == .mail else { return }
        action { [weak self] ok in
            guard let self, self.place.section == .mail else { return }
            guard ok else {
                if let note { self.mailNote = note }
                return
            }
            if note != nil { self.mailNote = nil }
            onSuccess(self)
        }
    }

    public func toggleRead(_ id: String) {
        guard place.section == .mail, let mailStore, let letter = mailLetter(id) else { return }
        let next = !letter.read
        performLetterAction(
            id,
            note: "Почта не подтвердила пометку «прочитано» — попробуйте ещё раз.",
            action: { done in mailStore.setRead(id, read: next, update: done) },
            onSuccess: { $0.patchMailLetter(id) { $0.read = next } }
        )
    }

    public func toggleFlag(_ id: String) {
        guard place.section == .mail, let mailStore, let letter = mailLetter(id) else { return }
        let next = !letter.flagged
        performLetterAction(
            id,
            note: "Почта не подтвердила флажок — попробуйте ещё раз.",
            action: { done in mailStore.setFlagged(id, flagged: next, update: done) },
            onSuccess: { $0.patchMailLetter(id) { $0.flagged = next } }
        )
    }

    public func deleteLetter(_ id: String) {
        guard place.section == .mail, let mailStore else { return }
        performLetterAction(
            id,
            note: "Почта не удалила письмо — попробуйте ещё раз.",
            action: { done in mailStore.remove(id, update: done) },
            onSuccess: { $0.dropMailLetter(id) }
        )
    }

    public func moveLetter(_ id: String, to mailboxID: String) {
        guard place.section == .mail, let mailStore, mailboxID != mailMailboxID else { return }
        performLetterAction(
            id,
            note: "Почта не перенесла письмо — попробуйте ещё раз.",
            action: { done in mailStore.move(id, to: mailboxID, update: done) },
            onSuccess: {
                $0.dropMailLetter(id)
                $0.invalidateCachedMailPicture(for: mailboxID)
            }
        )
    }

    private func openOutgoing(
        _ request: @escaping (@escaping @MainActor (DeskOutgoing?) -> Void) -> Void,
        after: @escaping @MainActor (DeskModel, DeskOutgoing) -> Void = { model, outgoing in
            model.outgoing = outgoing
        }
    ) {
        mailLetterToken += 1
        let token = mailLetterToken
        request { [weak self] outgoing in
            guard let self, self.mailLetterToken == token, self.place.section == .mail else { return }
            guard let outgoing else { return }
            after(self, outgoing)
        }
    }

    public func replyAllToLetter(_ id: String) {
        guard place.section == .mail, let mailStore else { return }
        openOutgoing { done in mailStore.replyAll(to: id, update: done) }
    }

    public func forwardLetter(_ id: String) {
        guard place.section == .mail, let mailStore else { return }
        openOutgoing { done in mailStore.forward(id, update: done) }
    }

    private var mailPictureBoxes: [DeskMailbox] {
        if case .connected(let picture) = mailLink { return picture.mailboxes }
        return []
    }

    public func orderedMailAccounts() -> [String] {
        var seen = Set<String>()
        var accounts: [String] = []
        for box in mailPictureBoxes where box.account != MailIdentity.smartUnreadAccount {
            if seen.insert(box.account).inserted {
                accounts.append(box.account)
            }
        }
        let available = Set(accounts)
        let stored = mailAccountOrder.filter { available.contains($0) }
        let storedSet = Set(stored)
        return stored + accounts.filter { !storedSet.contains($0) }
    }

    public func orderedMailboxes(account: String) -> [DeskMailbox] {
        let boxes = mailPictureBoxes.filter { $0.account == account }
        var byID: [String: DeskMailbox] = [:]
        for box in boxes where byID[box.id] == nil {
            byID[box.id] = box
        }
        var ordered: [DeskMailbox] = []
        var used = Set<String>()
        for id in mailMailboxOrder {
            guard !used.contains(id), let box = byID[id] else { continue }
            used.insert(id)
            ordered.append(box)
        }
        for box in boxes where !used.contains(box.id) {
            used.insert(box.id)
            ordered.append(box)
        }
        return ordered
    }

    public func moveMailAccount(_ account: String, before target: String) {
        var order = orderedMailAccounts()
        guard account != target,
              let from = order.firstIndex(of: account),
              order.contains(target) else { return }
        order.remove(at: from)
        guard let insertion = order.firstIndex(of: target) else { return }
        order.insert(account, at: insertion)
        mailAccountOrder = order
    }

    public func moveMailbox(_ id: String, before targetID: String) {
        guard id != targetID,
              let parts = MailIdentity.splitMailbox(id),
              let targetParts = MailIdentity.splitMailbox(targetID),
              parts.account == targetParts.account else { return }
        var order = orderedMailboxes(account: parts.account).map(\.id)
        guard let from = order.firstIndex(of: id), order.contains(targetID) else { return }
        order.remove(at: from)
        guard let insertion = order.firstIndex(of: targetID) else { return }
        order.insert(id, at: insertion)
        var full: [String] = []
        for account in orderedMailAccounts() {
            if account == parts.account {
                full.append(contentsOf: order)
            } else {
                full.append(contentsOf: orderedMailboxes(account: account).map(\.id))
            }
        }
        mailMailboxOrder = full
    }

    public func favoriteMailboxes() -> [DeskMailbox] {
        var byID: [String: DeskMailbox] = [:]
        for box in mailPictureBoxes where byID[box.id] == nil {
            byID[box.id] = box
        }
        var result: [DeskMailbox] = []
        var seen = Set<String>()
        for id in mailFavoriteMailboxes {
            guard seen.insert(id).inserted, let box = byID[id] else { continue }
            result.append(box)
        }
        return result
    }

    public func isFavoriteMailbox(_ id: String) -> Bool {
        mailFavoriteMailboxes.contains(id)
    }

    public func toggleFavoriteMailbox(_ id: String) {
        if mailFavoriteMailboxes.contains(id) {
            mailFavoriteMailboxes.removeAll { $0 == id }
        } else {
            mailFavoriteMailboxes.append(id)
        }
    }

    public func toggleMailAccountCollapsed(_ account: String) {
        if mailCollapsedAccounts.contains(account) {
            mailCollapsedAccounts.removeAll { $0 == account }
        } else {
            mailCollapsedAccounts.append(account)
        }
    }

    public func isMailAccountCollapsed(_ account: String) -> Bool {
        mailCollapsedAccounts.contains(account)
    }

    public func showMailbox(_ id: String) {
        guard place.section == .mail, mailMailboxID != id else { return }
        knownMailIDs = nil
        stopMailIndexing()
        mailMailboxID = id
        letterBody = nil
        selectedLetterID = nil
        loadMail()
    }

    public func openLetter(_ id: String, completion: (@MainActor (Bool) -> Void)? = nil) {
        guard place.section == .mail, let mailStore else {
            completion?(false)
            return
        }
        selectedLetterID = id
        if let cached = letterCache[id] {
            mailLetterToken += 1
            letterBody = cached
            outgoing = nil
            markReadOnOpen(id, store: mailStore)
            completion?(true)
            return
        }
        mailIndexPauses += 1
        letterBody = nil
        mailLetterToken += 1
        let token = mailLetterToken
        mailStore.letter(id) { [weak self] body in
            guard let self else { return }
            self.mailIndexPauses = max(0, self.mailIndexPauses - 1)
            guard self.mailLetterToken == token, self.place.section == .mail else { return }
            self.letterBody = body
            if body == nil, self.selectedLetterID == id {
                self.selectedLetterID = nil
            }
            if let body {
                self.rememberLetter(id, body)
                self.outgoing = nil
                self.markReadOnOpen(id, store: mailStore)
            }
            completion?(body != nil)
        }
    }

    private func markReadOnOpen(_ id: String, store: any MailStoring) {
        guard let letter = mailLetter(id), !letter.read else { return }
        performLetterAction(
            id,
            action: { done in store.setRead(id, read: true, update: done) },
            onSuccess: { $0.patchMailLetter(id) { $0.read = true } }
        )
    }

    public func setRead(_ ids: [String], read: Bool) {
        guard place.section == .mail, let mailStore else { return }
        for id in ids {
            performLetterAction(
                id,
                action: { done in mailStore.setRead(id, read: read, update: done) },
                onSuccess: { $0.patchMailLetter(id) { $0.read = read } }
            )
        }
    }

    public func setFlagColor(_ id: String, index: Int) {
        guard place.section == .mail, let mailStore else { return }
        performLetterAction(
            id,
            action: { done in mailStore.setFlagIndex(id, index: index, update: done) },
            onSuccess: { model in
                model.patchMailLetter(id) {
                    $0.flagged = index >= 0
                    $0.flagIndex = index
                }
            }
        )
    }

    public func setFlagColor(_ ids: [String], index: Int) {
        for id in ids { setFlagColor(id, index: index) }
    }

    public func setFlagged(_ ids: [String], flagged: Bool) {
        guard place.section == .mail, let mailStore else { return }
        for id in ids {
            performLetterAction(
                id,
                action: { done in mailStore.setFlagged(id, flagged: flagged, update: done) },
                onSuccess: { $0.patchMailLetter(id) { $0.flagged = flagged } }
            )
        }
    }

    public func deleteLetters(_ ids: [String]) {
        guard place.section == .mail, let mailStore else { return }
        for id in ids {
            performLetterAction(
                id,
                action: { done in mailStore.remove(id, update: done) },
                onSuccess: { $0.dropMailLetter(id) }
            )
        }
    }

    public func moveLetters(_ ids: [String], to mailboxID: String) {
        guard place.section == .mail, let mailStore, mailboxID != mailMailboxID else { return }
        for id in ids {
            performLetterAction(
                id,
                action: { done in mailStore.move(id, to: mailboxID, update: done) },
                onSuccess: {
                    $0.dropMailLetter(id)
                    $0.invalidateCachedMailPicture(for: mailboxID)
                }
            )
        }
    }

    private func specialMailbox(named names: Set<String>, for letterID: String) -> DeskMailbox? {
        guard case .connected(let picture) = mailLink,
              let letter = picture.letters.first(where: { $0.id == letterID }),
              let parts = MailIdentity.splitMailbox(letter.mailboxID) else { return nil }
        return picture.mailboxes.first { box in
            box.account == parts.account && names.contains(box.name.lowercased())
        }
    }

    public func archiveLetter(_ id: String) {
        guard let box = specialMailbox(named: deskArchiveNames, for: id) else {
            mailNote = "В этом аккаунте нет папки «Архив»."
            return
        }
        moveLetter(id, to: box.id)
    }

    public func junkLetter(_ id: String) {
        guard let box = specialMailbox(named: deskJunkNames, for: id) else {
            mailNote = "В этом аккаунте нет папки «Спам»."
            return
        }
        moveLetter(id, to: box.id)
    }

    public func archiveLetters(_ ids: [String]) {
        for id in ids { archiveLetter(id) }
    }

    public func junkLetters(_ ids: [String]) {
        for id in ids { junkLetter(id) }
    }

    public func saveAttachment(
        _ attachment: DeskAttachment,
        letterID: String,
        to url: URL,
        completion: @escaping @MainActor (Bool) -> Void
    ) {
        guard place.section == .mail, let mailStore else {
            completion(false)
            return
        }
        mailStore.saveAttachment(letterID: letterID, index: attachment.index, to: url.path) { [weak self] ok in
            if !ok { self?.mailNote = "Не удалось сохранить вложение «\(attachment.name)»." }
            completion(ok)
        }
    }

    public func attachFile(_ url: URL, completion: @escaping @MainActor (Bool) -> Void) {
        guard place.section == .mail, let mailStore, let outgoing else {
            completion(false)
            return
        }
        mailStore.attachFile(outgoingID: outgoing.id, path: url.path) { ok in
            completion(ok)
        }
    }

    public func isBlockedSender(_ sender: String) -> Bool {
        mailBlockedSenders.contains(MailAddress.address(from: sender))
    }

    public func blockSender(of letterID: String) {
        guard let letter = mailLetter(letterID) else { return }
        let address = MailAddress.address(from: letter.sender)
        guard !address.isEmpty else { return }
        if !mailBlockedSenders.contains(address) {
            mailBlockedSenders.append(address)
        }
        junkLetter(letterID)
    }

    public func unblockSender(_ sender: String) {
        let address = MailAddress.address(from: sender)
        mailBlockedSenders.removeAll { $0 == address }
    }

    public func markAllRead() {
        guard place.section == .mail, let mailStore, let mailboxID = mailMailboxID else { return }
        mailStore.markAllRead(mailboxID: mailboxID) { [weak self] ok in
            guard let self, ok, self.place.section == .mail else { return }
            self.mailNote = nil
            if case .connected(var picture) = self.mailLink {
                for index in picture.letters.indices {
                    picture.letters[index].read = true
                }
                self.mailLink = .connected(picture)
            }
            for key in self.mailPictureCacheOrder {
                guard var cached = self.mailPictureCache[key],
                      cached.picture.mailboxID == mailboxID else { continue }
                var picture = cached.picture
                for index in picture.letters.indices {
                    picture.letters[index].read = true
                }
                cached = MailPictureCacheEntry(picture: picture, loadedAt: cached.loadedAt)
                self.mailPictureCache[key] = cached
            }
            if var body = self.letterBody {
                body.letter.read = true
                self.letterBody = body
            }
            for (key, value) in self.letterCache {
                var copy = value
                copy.letter.read = true
                self.letterCache[key] = copy
            }
        }
    }

    private func rememberLetter(_ id: String, _ body: DeskLetterBody) {
        if letterCache[id] == nil {
            letterCacheOrder.append(id)
        }
        letterCache[id] = body
        while letterCacheOrder.count > 40, let oldest = letterCacheOrder.first {
            letterCacheOrder.removeFirst()
            letterCache.removeValue(forKey: oldest)
        }
        recordMailBody(
            letter: body.letter,
            body: body.body,
            attachments: body.attachmentsKnown ? body.attachments.count : nil
        )
    }

    public func mailSnippet(for id: String) -> String? {
        guard let text = mailBodies[id] else { return nil }
        if let cached = mailSnippetCache[id] {
            return cached.isEmpty ? nil : cached
        }
        let snippet = MailSnippet.make(from: text)
        mailSnippetCache[id] = snippet
        return snippet.isEmpty ? nil : snippet
    }

    private var mailBodiesFile: URL? {
        if let mailIndexFileURL { return mailIndexFileURL }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Avedo", isDirectory: true).appendingPathComponent("mail-index.json")
    }

    private var mailIndexPersisting: Bool {
        store != nil || mailIndexFileURL != nil
    }

    /// Есть ли что синхронно сбросить при завершении приложения.
    public var mailIndexNeedsFlush: Bool {
        guard mailIndexPersisting else { return false }
        return mailIndexDirty || mailIndexSaveTask != nil || mailIndexWriteInFlight > 0
    }

    nonisolated static func readMailIndexSnapshot(from file: URL) -> [String: MailIndexEntry]? {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let stored = try? JSONDecoder().decode([String: MailIndexEntry].self, from: data)
        else { return nil }
        return stored
    }

    /// Ленивая фоновая загрузка mail-index.json: чтение и JSONDecoder идут вне MainActor.
    /// Повторные вызовы во время загрузки не создают гонок и лишних чтений.
    func loadMailIndexIfNeeded() {
        guard mailIndexEntries.isEmpty, mailIndexPersisting, !mailIndexLoading else { return }
        guard let file = mailBodiesFile else { return }
        mailIndexLoading = true
        let reader = mailIndexReader ?? { url in DeskModel.readMailIndexSnapshot(from: url) }
        mailIndexLoadTask = Task { [weak self] in
            let stored = await Task.detached(priority: .userInitiated) {
                reader(file)
            }.value
            guard let self else { return }
            self.mailIndexLoading = false
            self.mailIndexLoadTask = nil
            guard !Task.isCancelled, let stored else { return }
            self.applyLoadedMailIndex(stored)
        }
    }

    /// Дожидается фоновой загрузки mail-index.json перед построением смыслового индекса.
    func ensureMailIndexLoaded() async {
        loadMailIndexIfNeeded()
        if let task = mailIndexLoadTask {
            await task.value
        }
    }

    /// Применяет прочитанный с диска индекс, не затирая записи, появившиеся пока шло декодирование.
    private func applyLoadedMailIndex(_ stored: [String: MailIndexEntry]) {
        guard !stored.isEmpty else { return }
        if mailIndexEntries.isEmpty {
            mailIndexEntries = stored
        } else {
            var merged = stored
            for (id, entry) in mailIndexEntries {
                merged[id] = entry
            }
            mailIndexEntries = merged
        }
        mailBodies = mailIndexEntries.mapValues(\.body)
        mailSnippetCache.removeAll(keepingCapacity: true)
        invalidateMailSearchCache()
    }

    nonisolated static func writeMailIndexSnapshot(_ entries: [String: MailIndexEntry], to file: URL) {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func saveMailIndex() {
        guard mailIndexPersisting, let file = mailBodiesFile else { return }
        Self.writeMailIndexSnapshot(mailIndexEntries, to: file)
        mailIndexDirty = false
    }

    func scheduleMailIndexSave() {
        guard mailIndexPersisting, mailBodiesFile != nil else { return }
        mailIndexSaveTask?.cancel()
        let delay = mailIndexDebounce
        mailIndexSaveTask = Task { [weak self] in
            let nanos = UInt64(max(delay, 0) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self else { return }
            self.mailIndexSaveTask = nil
            await self.writeMailIndex()
        }
    }

    func writeMailIndex() async {
        guard mailIndexPersisting, let file = mailBodiesFile else { return }
        if let previous = mailIndexWriteTask {
            await previous.value
        }
        let snapshot = mailIndexEntries
        mailIndexDirty = false
        let write = Task.detached(priority: .utility) {
            Self.writeMailIndexSnapshot(snapshot, to: file)
        }
        mailIndexWriteTask = write
        mailIndexWriteInFlight += 1
        await write.value
        mailIndexWriteInFlight = max(0, mailIndexWriteInFlight - 1)
    }

    public func flushMailIndex() async {
        mailIndexSaveTask?.cancel()
        mailIndexSaveTask = nil
        await writeMailIndex()
    }

    func recordMailBody(letter: DeskLetter, body: String, persist: Bool = true) {
        recordMailBody(letter: letter, body: body, attachments: nil, persist: persist)
    }

    /// То же, но с числом вложений из уже прочитанного письма. `nil` — список вложений
    /// не получен; тогда прежнее известное число в индексе сохраняется.
    @discardableResult
    func recordMailBody(
        letter: DeskLetter,
        body: String,
        attachments: Int?,
        persist: Bool = true
    ) -> Int {
        recordMailBodies(
            [(letter: letter, body: body, attachments: attachments)],
            persist: persist
        )
    }

    /// Записывает пачку тел писем в индекс, публикуя изменения модели один раз на пачку.
    /// Флаги чтения/пометки берутся из `DeskLetter`, число вложений — из уже прочитанного
    /// тела письма. Возвращает число записей, которые добавились или изменились.
    @discardableResult
    func recordMailBodies(
        _ items: [(letter: DeskLetter, body: String, attachments: Int?)],
        persist: Bool = true
    ) -> Int {
        guard !items.isEmpty else { return 0 }
        var entries = mailIndexEntries
        var bodies = mailBodies
        var changedIDs: [String] = []
        var changedCount = 0
        var bodiesChanged = false
        for item in items {
            let letter = item.letter
            let text = item.body.utf8.count <= 20_000 ? item.body : String(item.body.prefix(20_000))
            let previous = entries[letter.id]
            let entry = MailIndexEntry(
                subject: letter.subject,
                sender: letter.sender,
                received: letter.received.timeIntervalSince1970,
                mailboxID: letter.mailboxID,
                messageID: letter.messageID,
                body: text,
                rfcID: MailRFCID.normalized(letter.rfcID) ?? previous?.rfcID,
                read: letter.read,
                flagged: letter.flagged,
                attachmentCount: item.attachments ?? previous?.attachmentCount
            )
            if entries[letter.id] == entry {
                if bodies[letter.id] != text {
                    bodies[letter.id] = text
                    mailSnippetCache.removeValue(forKey: letter.id)
                    bodiesChanged = true
                }
                continue
            }
            bodies[letter.id] = text
            entries[letter.id] = entry
            changedIDs.append(letter.id)
            changedCount += 1
        }
        guard changedCount > 0 || bodiesChanged else { return 0 }
        var resetSnippets = false
        if changedCount > 0 {
            let trimmed = MailIndex.trimmed(entries)
            if trimmed.count != entries.count {
                entries = trimmed
                bodies = entries.mapValues(\.body)
                resetSnippets = true
            }
        }
        if changedCount > 0 {
            mailIndexEntries = entries
        }
        mailBodies = bodies
        if resetSnippets {
            mailSnippetCache.removeAll(keepingCapacity: true)
        } else if changedCount > 0 {
            for id in changedIDs {
                mailSnippetCache.removeValue(forKey: id)
            }
        }
        if changedCount > 0 {
            mailIndexDirty = true
            invalidateMailSearchCache()
            if persist {
                scheduleMailIndexSave()
            }
        }
        return changedCount
    }

    private func normalizedMailSearchEntries() -> [MailSearchNormalizedEntry] {
        if let cached = mailSearchNormalized, cached.version == mailIndexVersion {
            return cached.entries
        }
        var items: [MailSearchNormalizedEntry] = []
        items.reserveCapacity(mailIndexEntries.count)
        for (id, entry) in mailIndexEntries {
            items.append(MailSearchNormalizedEntry(
                id: id,
                entry: entry,
                subjectLower: entry.subject.lowercased(),
                senderLower: entry.sender.lowercased(),
                bodyLower: entry.body.lowercased()
            ))
        }
        mailSearchNormalized = MailSearchNormalized(version: mailIndexVersion, entries: items)
        return items
    }

    private static func normalizedMatch(
        needle: String,
        scope: MailFilter.Scope,
        subject: String,
        sender: String,
        body: String
    ) -> Bool {
        switch scope {
        case .subject:
            return subject.contains(needle)
        case .sender:
            return sender.contains(needle)
        case .body:
            return body.contains(needle)
        case .all:
            return subject.contains(needle) || sender.contains(needle) || body.contains(needle)
        }
    }

    public func mailProjection(
        filter: MailFilter,
        showBlocked: Bool,
        searchAllMailboxes: Bool
    ) -> MailProjection {
        guard case .connected(let picture) = mailLink else {
            return MailProjection(letters: [], threads: [], linkedLetterIDs: [], linkedThreads: [])
        }
        let now = Date()
        let key = MailProjectionKey(
            mailLinkVersion: mailLinkVersion,
            filter: filter,
            showBlocked: showBlocked,
            searchAllMailboxes: searchAllMailboxes,
            cardsVersion: cardsVersion,
            mailIndexVersion: mailIndexVersion,
            blockedSenders: mailBlockedSenders,
            dayStart: Calendar.current.startOfDay(for: now)
        )
        if let cached = mailProjectionCache, cached.key == key {
            return cached.value
        }
        let linkedKeys = linkedLetterKeys()
        let globalQuery = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let globalSearch = searchAllMailboxes && !globalQuery.isEmpty
        let letters: [DeskLetter]
        if globalSearch {
            letters = searchMailIndex(
                query: globalQuery,
                scope: filter.scope,
                linkedOnly: filter.linkedOnly,
                linkedKeys: linkedKeys
            )
        } else {
            let matched = filter.apply(
                to: picture.letters,
                now: now,
                bodies: mailBodies,
                linkedKeys: linkedKeys
            )
            if !showBlocked && !mailBlockedSenders.isEmpty {
                letters = matched.filter { !isBlockedSender($0.sender) }
            } else {
                letters = matched
            }
        }
        let threadPool = globalSearch ? letters : picture.letters
        var linkedLetterIDs = Set<String>()
        var linkedThreads = Set<String>()
        for letter in threadPool where MailLetterLinks.isLinked(letter, keys: linkedKeys) {
            linkedLetterIDs.insert(letter.id)
            linkedThreads.insert(MailThreads.normalize(letter.subject))
        }
        let value = MailProjection(
            letters: letters,
            threads: MailThreads.group(letters),
            linkedLetterIDs: linkedLetterIDs,
            linkedThreads: linkedThreads
        )
        mailProjectionCache = MailProjectionCacheEntry(key: key, value: value)
        return value
    }

    public func searchMailIndex(
        query: String,
        scope: MailFilter.Scope,
        linkedOnly: Bool = false,
        linkedKeys: Set<String>? = nil
    ) -> [DeskLetter] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let needle = trimmed.lowercased()
        let key = MailSearchKey(needle: needle, scope: scope, version: mailIndexVersion)
        let hits: [DeskLetter]
        if let cached = mailSearchCache[key] {
            touchMailSearchCache(key)
            hits = cached
        } else {
            var found: [DeskLetter] = []
            for item in normalizedMailSearchEntries() {
                guard Self.normalizedMatch(
                    needle: needle,
                    scope: scope,
                    subject: item.subjectLower,
                    sender: item.senderLower,
                    body: item.bodyLower
                ) else { continue }
                let entry = item.entry
                found.append(DeskLetter(
                    id: item.id,
                    mailboxID: entry.mailboxID,
                    messageID: entry.messageID,
                    subject: entry.subject,
                    sender: entry.sender,
                    received: Date(timeIntervalSince1970: entry.received),
                    read: true,
                    flagged: false,
                    flagIndex: -1,
                    rfcID: entry.rfcID
                ))
            }
            found.sort { $0.received > $1.received }
            rememberMailSearch(key, hits: found)
            hits = found
        }
        guard linkedOnly else { return mergedHits(hits, queryKey: mailSemanticKey(needle: needle, scope: scope, linkedOnly: linkedOnly)) }
        let keys = linkedKeys ?? linkedLetterKeys()
        return mergedHits(hits, queryKey: mailSemanticKey(needle: needle, scope: scope, linkedOnly: linkedOnly))
            .filter { MailLetterLinks.isLinked($0, keys: keys) }
    }

    private func mailSemanticKey(needle: String, scope: MailFilter.Scope, linkedOnly: Bool) -> String {
        "\(needle.lowercased())|\(scope.rawValue)|\(linkedOnly)"
    }

    /// Добавляет смысловые совпадения к словесным, не меняя кэш словесных результатов.
    private func mergedHits(_ hits: [DeskLetter], queryKey: String) -> [DeskLetter] {
        guard semanticMailQueryKey == queryKey, !semanticMailIDs.isEmpty else { return hits }
        var seen = Set(hits.map(\.id))
        var extras: [DeskLetter] = []
        for id in semanticMailIDs where seen.insert(id).inserted {
            guard let entry = mailIndexEntries[id] else { continue }
            extras.append(
                DeskLetter(
                    id: id,
                    mailboxID: entry.mailboxID,
                    messageID: entry.messageID,
                    subject: entry.subject,
                    sender: entry.sender,
                    received: Date(timeIntervalSince1970: entry.received),
                    read: true,
                    flagged: false,
                    flagIndex: -1,
                    rfcID: entry.rfcID
                )
            )
        }
        guard !extras.isEmpty else { return hits }
        extras.sort { $0.received > $1.received }
        return hits + extras
    }

    func invalidateMailSearchCache() {
        mailIndexVersion += 1
        mailSearchCache.removeAll(keepingCapacity: true)
        mailSearchCacheOrder.removeAll(keepingCapacity: true)
        mailSearchNormalized = nil
        mailIndexDerivedCache = nil
        mailPickerCache.removeAll(keepingCapacity: true)
        mailPickerCacheOrder.removeAll(keepingCapacity: true)
    }

    private func touchMailSearchCache(_ key: MailSearchKey) {
        guard let index = mailSearchCacheOrder.firstIndex(of: key),
              index != mailSearchCacheOrder.count - 1 else { return }
        mailSearchCacheOrder.remove(at: index)
        mailSearchCacheOrder.append(key)
    }

    private func rememberMailSearch(_ key: MailSearchKey, hits: [DeskLetter]) {
        if mailSearchCache[key] == nil {
            mailSearchCacheOrder.append(key)
        } else {
            touchMailSearchCache(key)
        }
        mailSearchCache[key] = hits
        while mailSearchCacheOrder.count > MailSearchCache.limit {
            let evicted = mailSearchCacheOrder.removeFirst()
            mailSearchCache.removeValue(forKey: evicted)
        }
    }

    public func startMailIndexing() {
        guard place.section == .mail, let mailStore, mailIndexPersisting else { return }
        guard case .connected(let picture) = mailLink, let mailboxID = picture.mailboxID else { return }
        mailIndexTask?.cancel()
        let pending = picture.letters.filter { mailIndexEntries[$0.id] == nil }
        mailIndexProgress.total = pending.count
        mailIndexProgress.done = 0
        guard !pending.isEmpty else { return }
        mailIndexProgress.running = true
        mailIndexTask = Task { [weak self] in
            var pendingSave = 0
            var dirty = false
            var batch: [(letter: DeskLetter, body: String, attachments: Int?)] = []
            for letter in pending {
                guard !Task.isCancelled else { break }
                guard let self else { break }
                while await MainActor.run(body: { self.mailIndexPauses > 0 && self.place.section == .mail }) {
                    if Task.isCancelled { break }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
                if Task.isCancelled { break }
                let active = await MainActor.run {
                    self.place.section == .mail && self.mailMailboxID == mailboxID
                }
                guard active else { break }
                let body = await withCheckedContinuation { (cont: CheckedContinuation<DeskLetterBody?, Never>) in
                    mailStore.indexLetter(letter.id) { loaded in
                        cont.resume(returning: loaded)
                    }
                }
                if Task.isCancelled { break }
                if let body {
                    // Свежее чтение письма точнее списка для флагов: не затираем
                    // состояние, если письмо открыли во время индексации.
                    var current = letter
                    current.read = body.letter.read
                    current.flagged = body.letter.flagged
                    batch.append((
                        letter: current,
                        body: body.body,
                        attachments: body.attachmentsKnown ? body.attachments.count : nil
                    ))
                }
                await MainActor.run {
                    self.mailIndexProgress.done += 1
                }
                if batch.count >= MailIndex.batchSize {
                    let items = batch
                    batch.removeAll(keepingCapacity: true)
                    let recorded = await MainActor.run {
                        self.place.section == .mail && self.mailMailboxID == mailboxID
                            ? self.recordMailBodies(items, persist: false)
                            : 0
                    }
                    if recorded > 0 {
                        pendingSave += recorded
                        dirty = true
                    }
                    if pendingSave >= 100 {
                        await self.writeMailIndex()
                        pendingSave = 0
                        dirty = false
                    }
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            if !batch.isEmpty {
                let items = batch
                batch.removeAll(keepingCapacity: true)
                if let self {
                    let recorded = await MainActor.run {
                        self.place.section == .mail && self.mailMailboxID == mailboxID
                            ? self.recordMailBodies(items, persist: false)
                            : 0
                    }
                    if recorded > 0 {
                        pendingSave += recorded
                        dirty = true
                    }
                }
            }
            if dirty {
                await self?.writeMailIndex()
            }
            let cancelled = Task.isCancelled
            await MainActor.run { [weak self] in
                guard !cancelled else { return }
                self?.mailIndexProgress.running = false
                self?.mailIndexProgress.total = 0
            }
        }
    }

    public func stopMailIndexing() {
        mailIndexTask?.cancel()
        mailIndexTask = nil
        mailIndexProgress.running = false
        mailIndexProgress.total = 0
    }

    public var mailSenders: [DeskSender] {
        if case .connected(let picture) = mailLink { return picture.senders }
        return []
    }

    public var mailUnreadTotal: Int {
        if case .connected(let picture) = mailLink {
            return picture.mailboxes.reduce(0) { $0 + $1.unread }
        }
        return 0
    }

    /// Непрочитанные письма подключённого ящика для сводки «Сегодня».
    public func todayUnreadLetters(limit: Int = 3) -> [DeskLetter] {
        guard case .connected(let picture) = mailLink, !picture.mailboxes.isEmpty else { return [] }
        return Array(picture.letters.filter { !$0.read }.prefix(max(limit, 0)))
    }

    public var mailLetterLoading: Bool {
        guard let selectedLetterID else { return false }
        return letterBody?.letter.id != selectedLetterID
    }

    public var selectedMailLetter: DeskLetter? {
        guard let selectedLetterID else { return nil }
        if let body = letterBody, body.letter.id == selectedLetterID {
            return body.letter
        }
        if case .connected(let picture) = mailLink {
            return picture.letters.first { $0.id == selectedLetterID }
        }
        return nil
    }

    public func replyToLetter(_ id: String) {
        guard place.section == .mail, let mailStore else { return }
        openOutgoing { done in mailStore.reply(to: id, update: done) }
    }

    public func composeLetter() {
        guard place.section == .mail, let mailStore else { return }
        openOutgoing({ done in mailStore.compose(update: done) }) { model, outgoing in
            model.outgoing = outgoing
            model.loadSignatures()
        }
    }

    public func loadSignatures() {
        guard place.section == .mail, mailSignatures.isEmpty, let mailStore else { return }
        mailStore.signatures { [weak self] list in
            self?.mailSignatures = list
        }
    }

    private func applyOutgoingEdits(
        _ next: inout DeskOutgoing,
        to: String?,
        cc: String?,
        bcc: String?,
        sender: String?
    ) {
        if let to { next.to = to }
        if let cc { next.cc = cc }
        if let bcc { next.bcc = bcc }
        if let sender { next.sender = sender }
    }

    private func writeOutgoing(
        _ next: DeskOutgoing,
        store: any MailStoring,
        after: @escaping @MainActor (DeskModel, DeskOutgoing) -> Void
    ) {
        outgoingToken += 1
        let token = outgoingToken
        store.write(next) { [weak self] saved in
            guard let self, self.outgoingToken == token, self.place.section == .mail else { return }
            guard let saved else { return }
            after(self, saved)
        }
    }

    public func setOutgoing(
        subject: String,
        body: String,
        to: String? = nil,
        cc: String? = nil,
        bcc: String? = nil,
        sender: String? = nil
    ) {
        guard place.section == .mail, let mailStore, var next = outgoing else { return }
        if next.subject == subject && next.body == body {
            if (to == nil || next.to == to) && (cc == nil || next.cc == cc) && (bcc == nil || next.bcc == bcc)
                && (sender == nil || next.sender == sender) {
                return
            }
        }
        next.subject = subject
        next.body = body
        applyOutgoingEdits(&next, to: to, cc: cc, bcc: bcc, sender: sender)
        writeOutgoing(next, store: mailStore) { model, saved in
            model.outgoing = saved
        }
    }

    public func sendOutgoing(
        subject: String,
        body: String,
        to: String? = nil,
        cc: String? = nil,
        bcc: String? = nil,
        sender: String? = nil
    ) {
        guard place.section == .mail, var next = outgoing, let mailStore else { return }
        next.subject = subject
        next.body = body
        applyOutgoingEdits(&next, to: to, cc: cc, bcc: bcc, sender: sender)
        writeOutgoing(next, store: mailStore) { model, saved in
            model.outgoing = saved
            model.scheduleSend(saved, store: mailStore)
        }
    }

    private func scheduleSend(_ saved: DeskOutgoing, store: any MailStoring) {
        sendTask?.cancel()
        sendTask = nil
        guard mailSendDelay > 0 else {
            deliverSend(saved, store: store)
            return
        }
        pendingSend = saved
        let delay = mailSendDelay
        sendTask = Task { [weak self] in
            let nanos = UInt64(max(delay, 0) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.pendingSend?.id == saved.id else { return }
                self.pendingSend = nil
                self.deliverSend(saved, store: store)
            }
        }
    }

    private func deliverSend(_ saved: DeskOutgoing, store: any MailStoring) {
        store.send(id: saved.id) { [weak self] sent in
            guard let self, sent, self.place.section == .mail else { return }
            self.outgoing = nil
            self.loadMail(force: true)
        }
    }

    public func cancelPendingSend() {
        guard let pending = pendingSend else { return }
        sendTask?.cancel()
        sendTask = nil
        pendingSend = nil
        outgoing = pending
    }

}
