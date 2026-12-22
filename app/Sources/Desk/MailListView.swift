import AppKit
import DeskCore
import SwiftUI
import UniformTypeIdentifiers

extension MailView {
    var filterMenu: some View {
        Menu {
            Button {
                filter.unreadOnly.toggle()
            } label: {
                Label("Непрочитанные", systemImage: filter.unreadOnly ? "checkmark.circle.fill" : "circle")
            }
            Button {
                filter.flaggedOnly.toggle()
            } label: {
                Label("С флажком", systemImage: filter.flaggedOnly ? "checkmark.circle.fill" : "circle")
            }
            Button {
                filter.linkedOnly.toggle()
            } label: {
                Label("Связанные с задачами", systemImage: filter.linkedOnly ? "checkmark.circle.fill" : "circle")
            }
            Divider()
            ForEach(MailFilter.Period.allCases, id: \.rawValue) { period in
                Button {
                    filter.period = filter.period == period ? nil : period
                } label: {
                    Label(period.title, systemImage: filter.period == period ? "checkmark.circle.fill" : "circle")
                }
            }
            if !model.mailBlockedSenders.isEmpty {
                Button {
                    showBlocked.toggle()
                } label: {
                    Label("Показать заблокированных", systemImage: showBlocked ? "checkmark.circle.fill" : "circle")
                }
            }
            Button {
                searchAllMailboxes.toggle()
            } label: {
                Label("Искать во всех ящиках (индекс)", systemImage: searchAllMailboxes ? "checkmark.circle.fill" : "circle")
            }
            Button {
                if model.mailIndexRunning {
                    model.stopMailIndexing()
                } else {
                    model.startMailIndexing()
                }
            } label: {
                MailIndexActionLabel(progress: model.mailIndexProgress)
            }
            Divider()
            Text("Сортировка")
            ForEach(MailFilter.SortOrder.allCases, id: \.rawValue) { order in
                Button {
                    filter.sort = order
                } label: {
                    Label(order.title, systemImage: filter.sort == order ? "checkmark.circle.fill" : "circle")
                }
            }
            if filter.isActive {
                Divider()
                Button("Сбросить фильтр") {
                    filter.reset()
                    searchText = ""
                }
            }
        } label: {
            Image(systemName: filter.hasQuickFilter
                ? "line.3.horizontal.decrease.circle.fill"
                : "line.3.horizontal.decrease.circle")
                .frame(width: 18, height: 18)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Быстрый фильтр: непрочитанные, с флажком, связанные с задачами, сегодня, последние 7 дней")
        .accessibilityLabel("Быстрый фильтр")
        .accessibilityIdentifier("mail-filter")
    }

    var searchField: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(MailFilter.Scope.allCases, id: \.rawValue) { scope in
                    Button {
                        filter.scope = scope
                    } label: {
                        Label(scope.title, systemImage: filter.scope == scope ? "checkmark.circle.fill" : "circle")
                    }
                }
            } label: {
                Text(filter.scope.shortTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Где искать: везде, отправитель, тема")
            .accessibilityIdentifier("mail-search-scope")
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Поиск по почте", text: $searchText)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("mail-search")
                .task(id: searchText) {
                    if searchText == filter.query { return }
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled, searchText != filter.query else { return }
                    filter.query = searchText
                }
                .onChange(of: filter.query) { _, value in
                    if searchText != value { searchText = value }
                }
                .onAppear {
                    if searchText != filter.query { searchText = filter.query }
                }
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    filter.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("mail-search-clear")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: 280)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
    }

    func visibleLetters(_ picture: MailPicture) -> [DeskLetter] {
        model.mailProjection(
            filter: filter,
            showBlocked: showBlocked,
            searchAllMailboxes: false
        ).letters
    }

    /// Единый набор писем для списка и клавиатурной навигации:
    /// поиск по всем ящикам (индекс) или видимый список текущего ящика.
    func listedLetters(_ picture: MailPicture) -> [DeskLetter] {
        model.mailProjection(
            filter: filter,
            showBlocked: showBlocked,
            searchAllMailboxes: searchAllMailboxes
        ).letters
    }

    func mailboxList(_ picture: MailPicture) -> some View {
        let accounts = model.orderedMailAccounts()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                smartUnreadRow(picture)
                let favorites = model.favoriteMailboxes()
                if !favorites.isEmpty {
                    Text("Избранные")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                        .accessibilityIdentifier("mail-favorites")
                    ForEach(favorites) { box in
                        mailboxRow(box)
                    }
                    Divider()
                        .padding(.vertical, 4)
                }
                ForEach(accounts, id: \.self) { account in
                    VStack(alignment: .leading, spacing: 2) {
                        accountHeader(account)
                        if !model.isMailAccountCollapsed(account) {
                            ForEach(model.orderedMailboxes(account: account)) { box in
                                mailboxRow(box)
                            }
                        }
                    }
                    .padding(.bottom, 2)
                    .background(
                        dropAccount == account ? Color.accentColor.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                    .onDrop(
                        of: [.plainText],
                        isTargeted: Binding(
                            get: { dropAccount == account },
                            set: { targeted in
                                if targeted {
                                    dropAccount = account
                                } else if dropAccount == account {
                                    dropAccount = nil
                                }
                            }
                        )
                    ) { providers in
                        acceptDrop(providers, prefix: "account:") { payload in
                            let dragged = String(payload.dropFirst("account:".count))
                            model.moveMailAccount(dragged, before: account)
                            dropAccount = nil
                        }
                    }
                }
            }
            .padding(6)
        }
        .frame(width: 200)
        .background(Color(nsColor: .controlBackgroundColor))
        .accessibilityIdentifier("mail-boxes")
    }

    func smartUnreadRow(_ picture: MailPicture) -> some View {
        let active = model.mailMailboxID == MailIdentity.smartUnreadID
        let unread = picture.mailboxes
            .filter { $0.inbox && $0.account != MailIdentity.smartUnreadAccount }
            .reduce(0) { $0 + $1.unread }
        return HStack(spacing: 6) {
            Image(systemName: "envelope.badge")
                .foregroundStyle(active ? Color.accentColor : .secondary)
            Text("Непрочитанные")
                .foregroundStyle(Color(nsColor: .labelColor))
            Spacer(minLength: 4)
            if unread > 0 {
                Text("\(unread)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            active ? Color.accentColor.opacity(0.16) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.showMailbox(MailIdentity.smartUnreadID)
        }
        .help("Показать непрочитанные письма из всех входящих")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("mail-smart-unread")
    }

    @ViewBuilder
    func accountHeader(_ account: String) -> some View {
        if !account.isEmpty {
            HStack(spacing: 4) {
                Image(systemName: model.isMailAccountCollapsed(account) ? "chevron.right" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 10)
                Text(account)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                model.toggleMailAccountCollapsed(account)
            }
            .help(model.isMailAccountCollapsed(account)
                ? "Развернуть ящик «\(account)». Перетащите, чтобы изменить порядок аккаунтов."
                : "Свернуть ящик «\(account)». Перетащите, чтобы изменить порядок аккаунтов.")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("mail-account-\(account)")
            .onDrag {
                NSItemProvider(object: "account:\(account)" as NSString)
            }
            .contextMenu {
                let accounts = model.orderedMailAccounts()
                if let index = accounts.firstIndex(of: account) {
                    Button("Переместить выше") {
                        model.moveMailAccount(account, before: accounts[index - 1])
                    }
                    .disabled(index == 0)
                    Button("Переместить ниже") {
                        model.moveMailAccount(accounts[index + 1], before: account)
                    }
                    .disabled(index + 1 >= accounts.count)
                }
            }
        }
    }

    func mailboxRow(_ box: DeskMailbox) -> some View {
        let selected = box.id == model.mailMailboxID
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            if model.isFavoriteMailbox(box.id) {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("В избранном")
            }
            Text(box.name)
                .lineLimit(1)
                .foregroundStyle(Color(nsColor: .labelColor))
            Spacer(minLength: 4)
            if box.unread > 0 {
                Text("\(box.unread)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            selected ? Color.accentColor.opacity(0.16) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.showMailbox(box.id)
        }
        .help("Перетащите, чтобы изменить порядок папок")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("mail-box-\(box.name)")
        .onDrag {
            NSItemProvider(object: "mailbox:\(box.id)" as NSString)
        }
        .onDrop(of: [.plainText], isTargeted: nil) { providers in
            acceptDrop(providers, prefix: "mailbox:") { payload in
                let dragged = String(payload.dropFirst("mailbox:".count))
                model.moveMailbox(dragged, before: box.id)
            }
        }
        .contextMenu {
            Button(model.isFavoriteMailbox(box.id) ? "Убрать из избранного" : "Добавить в избранное") {
                model.toggleFavoriteMailbox(box.id)
            }
            let folders = model.orderedMailboxes(account: box.account)
            if let index = folders.firstIndex(where: { $0.id == box.id }) {
                Button("Переместить выше") {
                    model.moveMailbox(box.id, before: folders[index - 1].id)
                }
                .disabled(index == 0)
                Button("Переместить ниже") {
                    model.moveMailbox(folders[index + 1].id, before: box.id)
                }
                .disabled(index + 1 >= folders.count)
            }
        }
    }

    func acceptDrop(
        _ providers: [NSItemProvider],
        prefix: String,
        apply: @escaping @MainActor (String) -> Void
    ) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else {
            return false
        }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, text.hasPrefix(prefix) else { return }
            Task { @MainActor in
                apply(text)
            }
        }
        return true
    }

    func letterList(_ picture: MailPicture) -> some View {
        let globalQuery = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let globalSearch = searchAllMailboxes && !globalQuery.isEmpty
        let projection = model.mailProjection(
            filter: filter,
            showBlocked: showBlocked,
            searchAllMailboxes: searchAllMailboxes
        )
        let letters = projection.letters
        let linkedLetterIDs = projection.linkedLetterIDs
        let linkedThreads = projection.linkedThreads
        let threads = projection.threads
        return Group {
            if globalSearch && letters.isEmpty {
                Text("В индексе ничего не найдено")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(16)
                    .accessibilityIdentifier("mail-index-empty")
            } else if !globalSearch && picture.letters.isEmpty {
                Text("В этом ящике писем нет")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(16)
                    .accessibilityIdentifier("mail-empty")
            } else if letters.isEmpty {
                Text("По заданным условиям писем нет")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(16)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    MailIndexProgressBar(progress: model.mailIndexProgress) {
                        model.stopMailIndexing()
                    }
                    if !selectedIDs.isEmpty {
                        selectionBar(letters: letters)
                    } else if globalSearch {
                        Text("Найдено в индексе: \(letters.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("mail-index-count")
                    } else if filter.isActive {
                        Text("Найдено: \(letters.count) из \(picture.letters.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("mail-filter-count")
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(threads) { thread in
                                if thread.letters.count == 1 {
                                    letterListRow(
                                        thread.latest,
                                        in: letters,
                                        linked: linkedLetterIDs.contains(thread.latest.id)
                                    )
                                } else {
                                    threadHeader(thread, linked: linkedThreads.contains(thread.id))
                                    if expandedThreads.contains(thread.id) {
                                        ForEach(thread.letters) { letter in
                                            letterListRow(
                                                letter,
                                                in: letters,
                                                linked: linkedLetterIDs.contains(letter.id)
                                            )
                                            .padding(.leading, 12)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(6)
                    }
                    .frame(minWidth: 220, idealWidth: 250, maxWidth: 300)
                    .accessibilityIdentifier("mail-letters")
                }
            }
        }
        .onChange(of: model.mailMailboxID) { _, _ in
            selectedIDs = []
            selectionAnchor = nil
        }
    }

    func threadHeader(_ thread: MailThread, linked: Bool) -> some View {
        let expanded = expandedThreads.contains(thread.id)
        let latest = thread.latest
        return HStack(alignment: .top, spacing: 6) {
            Button {
                if expanded {
                    expandedThreads.remove(thread.id)
                } else {
                    expandedThreads.insert(thread.id)
                }
            } label: {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12, height: 16)
            }
            .buttonStyle(.plain)
            .help(expanded ? "Свернуть переписку" : "Развернуть переписку")
            .accessibilityLabel(expanded ? "Свернуть переписку" : "Развернуть переписку")
            .accessibilityIdentifier("mail-thread-toggle-\(thread.id)")

            letterSummary(
                subject: thread.subject,
                sender: latest.sender,
                received: latest.received,
                unread: thread.unread > 0,
                flagged: thread.flagged,
                flagIndex: latest.flagIndex,
                snippet: model.mailSnippet(for: latest.id),
                leadingDot: thread.unread > 0,
                count: thread.letters.count,
                linked: linked,
                linkedIdentifier: "thread-linked-\(thread.id)"
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            model.openLetter(latest.id)
        }
        .onTapGesture {
            if expanded {
                expandedThreads.remove(thread.id)
            } else {
                expandedThreads.insert(thread.id)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-thread-\(thread.id)")
    }

    func letterListRow(_ letter: DeskLetter, in letters: [DeskLetter], linked: Bool) -> some View {
        let opened = letter.id == model.selectedLetterID
        let picked = selectedIDs.contains(letter.id)
        return letterRow(letter, linked: linked, linkedIdentifier: "mail-linked-\(letter.id)")
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                picked
                    ? Color.accentColor.opacity(0.22)
                    : (opened ? Color.accentColor.opacity(0.14) : Color.clear),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                let flags = NSEvent.modifierFlags
                if flags.contains(.command) {
                    togglePicked(letter.id)
                } else if flags.contains(.shift), let anchor = selectionAnchor,
                          let from = letters.firstIndex(where: { $0.id == anchor }),
                          let to = letters.firstIndex(where: { $0.id == letter.id }) {
                    let low = min(from, to)
                    let high = max(from, to)
                    selectedIDs.formUnion(letters[low ... high].map(\.id))
                } else {
                    selectedIDs = []
                    selectionAnchor = letter.id
                    model.openLetter(letter.id)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mail-letter-\(letter.messageID)")
    }

    func togglePicked(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
        selectionAnchor = id
    }

    private func selectionFlagIndex(in letters: [DeskLetter]) -> Int {
        let flags = Dictionary(letters.map { ($0.id, $0.flagIndex) }, uniquingKeysWith: { first, _ in first })
        for id in selectedIDs {
            if let index = flags[id], index >= 0 {
                return index
            }
        }
        return -1
    }

    func selectionBar(letters: [DeskLetter]) -> some View {
        let ids = Array(selectedIDs)
        let boxes = mailboxBoxes(excluding: model.mailMailboxID)
        let currentFlag = selectionFlagIndex(in: letters)
        return HStack(spacing: 4) {
            Text("Выбрано: \(ids.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
            Spacer(minLength: 2)
            iconButton("Отметить прочитанными", symbol: "envelope.open", id: "mail-bulk-read", bordered: false, size: 16) {
                model.setRead(ids, read: true)
            }
            iconButton("Отметить непрочитанными", symbol: "envelope", id: "mail-bulk-unread", bordered: false, size: 16) {
                model.setRead(ids, read: false)
            }
            Menu {
                flagMenu(ids: ids, current: currentFlag)
            } label: {
                Image(systemName: "flag")
                    .frame(width: 16, height: 16)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Поставить флажок выбранным письмам")
            .accessibilityLabel("Флажок выбранным")
            .accessibilityIdentifier("mail-bulk-flag")
            Menu {
                if boxes.isEmpty {
                    Button("Других ящиков нет") {}
                        .disabled(true)
                } else {
                    ForEach(boxes) { box in
                        Button(box.account.isEmpty ? box.name : "\(box.name) · \(box.account)") {
                            model.moveLetters(ids, to: box.id)
                            selectedIDs = []
                        }
                    }
                }
            } label: {
                Image(systemName: "folder")
                    .frame(width: 16, height: 16)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(boxes.isEmpty)
            .help("Переместить выбранные письма")
            .accessibilityLabel("Переместить выбранные")
            .accessibilityIdentifier("mail-bulk-move")
            iconButton("Удалить выбранные", symbol: "trash", id: "mail-bulk-delete", bordered: false, size: 16) {
                model.deleteLetters(ids)
                selectedIDs = []
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .accessibilityIdentifier("mail-selection-bar")
    }

    @ViewBuilder
    func letterSummary(
        subject: String,
        sender: String,
        received: Date,
        unread: Bool,
        flagged: Bool,
        flagIndex: Int,
        snippet: String?,
        snippetIdentifier: String? = nil,
        leadingDot: Bool = false,
        count: Int? = nil,
        linked: Bool = false,
        linkedIdentifier: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if leadingDot {
                    Circle()
                        .fill(unread ? Color(nsColor: .systemBlue) : Color.clear)
                        .frame(width: 6, height: 6)
                }
                Text(subject)
                    .font(unread ? .body.weight(.semibold) : .body)
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(1)
                if flagged {
                    Image(systemName: "flag.fill")
                        .foregroundStyle(flagColor(flagIndex))
                        .accessibilityLabel("Помечено")
                }
                if linked {
                    Image(systemName: "link")
                        .foregroundStyle(.secondary)
                        .help("Связано с задачей")
                        .accessibilityLabel("Связано с задачей")
                        .accessibilityIdentifier(linkedIdentifier ?? "mail-linked")
                }
                if let count {
                    Spacer(minLength: 2)
                    Text("\(count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                        .accessibilityLabel("Писем в переписке: \(count)")
                }
            }
            Text(sender)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let snippet {
                if let snippetIdentifier {
                    Text(snippet)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier(snippetIdentifier)
                } else {
                    Text(snippet)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Text(received.formatted(date: .abbreviated, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    func letterRow(_ letter: DeskLetter, linked: Bool = false, linkedIdentifier: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle()
                .fill(letter.read ? Color.clear : Color(nsColor: .systemBlue))
                .frame(width: 6, height: 6)
                .padding(.top, 5)
            letterSummary(
                subject: letter.subject.isEmpty ? "Без темы" : letter.subject,
                sender: letter.sender,
                received: letter.received,
                unread: !letter.read,
                flagged: letter.flagged,
                flagIndex: letter.flagIndex,
                snippet: model.mailSnippet(for: letter.id),
                snippetIdentifier: "mail-snippet-\(letter.messageID)",
                linked: linked,
                linkedIdentifier: linkedIdentifier
            )
            Spacer(minLength: 0)
        }
        .contextMenu {
            letterContextMenu(letter, withReplies: true)
        }
    }

}

/// Наблюдает только прогресс индексации, чтобы тики не перерисовывали окно.
private struct MailIndexProgressBar: View {
    @ObservedObject var progress: MailIndexProgress
    let onStop: @MainActor () -> Void

    var body: some View {
        if progress.total > 0 {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("Индекс писем: \(progress.done) из \(progress.total)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("Стоп") {
                    onStop()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .accessibilityIdentifier("mail-index-stop")
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("mail-index-progress")
        }
    }
}

private struct MailIndexActionLabel: View {
    @ObservedObject var progress: MailIndexProgress

    var body: some View {
        Label(
            progress.running ? "Остановить индексацию" : "Индексировать ящик для поиска",
            systemImage: progress.running ? "stop.circle" : "arrow.down.circle"
        )
    }
}
