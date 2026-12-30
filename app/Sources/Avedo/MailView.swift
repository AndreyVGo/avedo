import AppKit
import AvedoCore
import SwiftUI

struct MailView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var subject = ""
    @AvedoState private var bodyText = ""
    @AvedoState private var toText = ""
    @AvedoState private var ccText = ""
    @AvedoState private var bccText = ""
    @AvedoState private var senderText = ""
    @AvedoState private var draftID: String?
    @AvedoState var filter = MailFilter()
    @AvedoState var searchText = ""
    @AvedoState var dropAccount: String?
    @AvedoState var selectedIDs: Set<String> = []
    @AvedoState var selectionAnchor: String?
    @AvedoState private var attachNote = ""
    @AvedoState var expandedThreads: Set<String> = []
    @AvedoState var showBlocked = false
    @AvedoState var searchAllMailboxes = false
    @AvedoState private var showsTaskPicker = false

    var body: some View {
        Group {
            switch model.mailLink {
            case .notConnected:
                if model.mailChecking {
                    VStack(spacing: 12) {
                        ProgressView("Проверяю «Почту»…")
                            .controlSize(.small)
                            .accessibilityIdentifier("mail-checking")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 12) {
                        AvedoPlaceholder(
                            title: disconnectedTitle,
                            systemImage: disconnectedSymbol,
                            message: disconnectedMessage
                        )
                        .accessibilityIdentifier("mail-disconnected")
                        HStack(spacing: 8) {
                            Button("Проверить снова") {
                                model.recheckMail()
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("mail-refresh")
                            Button("Открыть Почту") {
                                MailApp.open()
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("mail-open-app")
                            if model.mailIssue == .noAccounts {
                                Button("Интернет-аккаунты…") {
                                    MailApp.openInternetAccounts()
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("mail-open-accounts")
                            } else if model.mailIssue?.needsAutomationSettings ?? true {
                                Button("Настройки автоматизации") {
                                    MailApp.openAutomationSettings()
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("mail-open-automation")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .connected(let picture):
                VStack(alignment: .leading, spacing: 0) {
                    if let issue = model.mailIssue, issue.isConnectionFailure {
                        connectionBanner(issue)
                            .padding(.bottom, 8)
                    }
                    if let note = model.mailNote {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(Color(nsColor: .systemRed))
                            .accessibilityIdentifier("mail-note")
                            .padding(.bottom, 8)
                    }
                    if picture.mailboxes.isEmpty {
                        noAccountsView
                    } else {
                        HStack(alignment: .top, spacing: 0) {
                            mailboxList(picture)
                            Divider()
                            letterList(picture)
                            Divider()
                            detail
                        }
                        .background(
                            Color(nsColor: .textBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
                .padding(.horizontal, AvedoSpacing.page)
                .padding(.top, 2)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .focusable()
                .background(MailKeyMonitor(onKey: handleKeyPress))
                .onChange(of: model.outgoing?.id) { id in
                    adopt(model.outgoing, id: id)
                }
                .onAppear {
                    adopt(model.outgoing, id: model.outgoing?.id)
                }
                .task(id: mailSemanticKey) {
                    model.requestSemanticMailSearch(
                        query: searchAllMailboxes ? filter.query : "",
                        scope: filter.scope,
                        linkedOnly: filter.linkedOnly
                    )
                }
                .task(id: draftToken) {
                    guard draftID != nil else { return }
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    model.setOutgoing(
                        subject: subject,
                        body: bodyText,
                        to: toText,
                        cc: ccText,
                        bcc: bccText,
                        sender: senderText
                    )
                }
            }
        }
        .task {
            model.loadMail()
        }
    }

    /// Заголовок и текст экрана без подключения: причина берётся из модели.
    private var disconnectedTitle: String {
        model.mailIssue?.title ?? "Почта не подключена"
    }

    private var disconnectedMessage: String {
        model.mailIssue?.message
            ?? "Разрешите Avedo управлять «Почтой»: Системные настройки → Конфиденциальность и безопасность → Автоматизация → Avedo → Почта."
    }

    private var disconnectedSymbol: String {
        switch model.mailIssue {
        case .notRunning?:
            return "moon.zzz"
        case .automationDenied?, .consentRequired?:
            return "lock.shield"
        case .timedOut?:
            return "clock.badge.exclamationmark"
        case .noAccounts?:
            return "tray"
        default:
            return "envelope.badge.shield.half.filled"
        }
    }

    /// Письма уже показаны, но обновить их не удалось: причина и время последней загрузки.
    private func connectionBanner(_ issue: MailIssue) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(.callout.weight(.medium))
                Text(issue.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let loaded = model.mailLastLoaded {
                    Text("Показаны данные на \(loaded.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button("Повторить") {
                model.recheckMail()
            }
            .buttonStyle(.bordered)
            .disabled(model.mailChecking)
            if issue.needsAutomationSettings {
                Button("Настройки автоматизации") {
                    MailApp.openAutomationSettings()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
        .accessibilityIdentifier("mail-issue")
    }

    /// «Почта» запущена и отвечает, но аккаунтов в ней нет.
    private var noAccountsView: some View {
        VStack(spacing: 12) {
            AvedoPlaceholder(
                title: MailIssue.noAccounts.title,
                systemImage: "tray",
                message: MailIssue.noAccounts.message
            )
            .accessibilityIdentifier("mail-no-accounts")
            HStack(spacing: 8) {
                Button("Проверить снова") {
                    model.recheckMail()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.mailChecking)
                Button("Интернет-аккаунты…") {
                    MailApp.openInternetAccounts()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("mail-open-accounts")
                Button("Открыть Почту") {
                    MailApp.open()
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var folderToolbar: some View {
        HStack(spacing: 2) {
            iconButton("Обновить", symbol: "arrow.clockwise", id: "mail-refresh", bordered: false, size: 15) {
                model.loadMail(force: true)
            }
            iconButton("Новое письмо", symbol: "square.and.pencil", id: "mail-new", bordered: false, size: 15) {
                model.composeLetter()
            }
            iconButton("Отметить все прочитанными", symbol: "envelope.open", id: "mail-mark-all-read", bordered: false, size: 15) {
                model.markAllRead()
            }
            .disabled(!hasUnreadInMailbox)
            .help(hasUnreadInMailbox ? "Отметить все письма в ящике прочитанными" : "В ящике нет непрочитанных писем")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 3)
    }

    var currentLetters: [AvedoLetter] {
        model.mailProjection(
            filter: filter,
            showBlocked: showBlocked,
            searchAllMailboxes: searchAllMailboxes
        ).letters
    }

    private var mailSemanticKey: String {
        "\(filter.query)|\(filter.scope.rawValue)|\(filter.linkedOnly)|\(searchAllMailboxes)"
    }

    private func moveSelection(_ delta: Int) {
        let letters = currentLetters
        guard !letters.isEmpty else { return }
        let index: Int
        if let id = model.selectedLetterID, let found = letters.firstIndex(where: { $0.id == id }) {
            index = min(max(found + delta, 0), letters.count - 1)
        } else {
            index = delta >= 0 ? 0 : letters.count - 1
        }
        let id = letters[index].id
        selectionAnchor = id
        selectedIDs = []
        model.openLetter(id)
    }

    /// Обработка клавиш списка почты без macOS 14-only `onKeyPress`.
    private func handleKeyPress(_ event: NSEvent) -> Bool {
        if !event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            return false
        }
        switch event.keyCode {
        case 125:
            moveSelection(1)
            return true
        case 126:
            moveSelection(-1)
            return true
        case 51, 117:
            deleteSelected()
            return true
        default:
            break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "j":
            moveSelection(1)
            return true
        case "k":
            moveSelection(-1)
            return true
        case "r":
            replyToSelected(forward: false, all: false)
            return true
        case "a":
            replyToSelected(forward: false, all: true)
            return true
        case "f":
            replyToSelected(forward: true, all: false)
            return true
        case "u":
            toggleSelectedRead()
            return true
        case "l":
            toggleSelectedFlag()
            return true
        default:
            return false
        }
    }

    private var keyTargetIDs: [String] {
        if !selectedIDs.isEmpty { return Array(selectedIDs) }
        if let id = model.selectedLetterID { return [id] }
        return []
    }

    private func replyToSelected(forward: Bool, all: Bool) {
        guard let id = model.selectedLetterID else { return }
        if forward {
            model.forwardLetter(id)
        } else if all {
            model.replyAllToLetter(id)
        } else {
            model.replyToLetter(id)
        }
    }

    private func toggleSelectedRead() {
        let ids = keyTargetIDs
        guard !ids.isEmpty else { return }
        let letters = currentLetters
        let byID = Dictionary(letters.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let anyUnread = ids.contains { id in
            byID[id]?.read == false
        }
        model.setRead(ids, read: anyUnread)
    }

    private func toggleSelectedFlag() {
        let ids = keyTargetIDs
        guard !ids.isEmpty else { return }
        let letters = currentLetters
        let byID = Dictionary(letters.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let allFlagged = ids.allSatisfy { id in
            byID[id]?.flagged == true
        }
        model.setFlagged(ids, flagged: !allFlagged)
    }

    private func deleteSelected() {
        let ids = keyTargetIDs
        guard !ids.isEmpty else { return }
        model.deleteLetters(ids)
        selectedIDs = []
    }

    private var hasUnreadInMailbox: Bool {
        if case .connected(let picture) = model.mailLink {
            return picture.letters.contains { !$0.read }
        }
        return false
    }

    @ViewBuilder
    private var detail: some View {
        if let outgoing = model.outgoing {
            VStack(alignment: .leading, spacing: 8) {
                if !model.mailSenders.isEmpty {
                    HStack(spacing: 8) {
                        Text("От")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Picker("От", selection: $senderText) {
                            Text("По умолчанию").tag("")
                            ForEach(model.mailSenders, id: \.self) { sender in
                                Text(sender.title).tag(sender.address)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 360, alignment: .leading)
                        .accessibilityIdentifier("mail-from")
                        Spacer(minLength: 0)
                    }
                }
                TextField("Кому", text: $toText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("mail-to")
                HStack(spacing: 8) {
                    TextField("Копия", text: $ccText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("mail-cc")
                    TextField("Скрытая копия", text: $bccText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("mail-bcc")
                }
                TextField("Тема", text: $subject)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("mail-subject")
                if outgoing.isForward {
                    EmptyView()
                } else {
                    TextEditor(text: $bodyText)
                        .font(.body)
                        .accessibilityIdentifier("mail-body")
                }
                HStack {
                    Button("Отправить") {
                        model.sendOutgoing(
                            subject: subject,
                            body: bodyText,
                            to: toText,
                            cc: ccText,
                            bcc: bccText,
                            sender: senderText
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        toText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || model.pendingSend?.id == outgoing.id
                    )
                    .help(toText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Укажите получателя в поле «Кому»"
                        : "Отправить письмо через «Почту»")
                    .accessibilityIdentifier("mail-send")
                    Button {
                        pickAttachments()
                    } label: {
                        Label("Прикрепить", systemImage: "paperclip")
                    }
                    .buttonStyle(.bordered)
                    .help("Прикрепить файл к письму")
                    .accessibilityIdentifier("mail-attach")
                    if !outgoing.isForward && !model.mailSignatures.isEmpty {
                        Menu {
                            ForEach(model.mailSignatures) { signature in
                                Button(signature.name) {
                                    insertSignature(signature)
                                }
                            }
                        } label: {
                            Label("Подпись", systemImage: "signature")
                        }
                        .help("Вставить подпись из «Почты»")
                        .accessibilityIdentifier("mail-signature")
                    }
                    Spacer(minLength: 0)
                }
                if let pending = model.pendingSend, pending.id == outgoing.id {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Отправка через пару секунд…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("Отменить отправку") {
                            model.cancelPendingSend()
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("mail-undo-send")
                    }
                    .accessibilityIdentifier("mail-sending-banner")
                }
                if !attachNote.isEmpty {
                    Text(attachNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("mail-attach-note")
                }
                Text("Черновик лежит в «Почте».")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("mail-draft-\(outgoing.id)")
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if let letter = model.letterBody {
            VStack(alignment: .leading, spacing: 0) {
                readerHeader(letter.letter)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(letter.body)
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("mail-letter-body")
                        if !letter.attachments.isEmpty {
                            attachmentsBlock(letter.attachments, letterID: letter.letter.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if model.mailLetterLoading {
            VStack(alignment: .leading, spacing: 8) {
                if let waiting = model.selectedMailLetter {
                    Text(waiting.subject.isEmpty ? "Без темы" : waiting.subject)
                        .font(.title2)
                        .foregroundStyle(Color(nsColor: .labelColor))
                    Text(waiting.sender)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Загружаю письмо…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityIdentifier("mail-letter-loading")
        } else {
            VStack(spacing: 8) {
                Image(systemName: "envelope.open")
                    .font(.system(size: 26))
                    .foregroundStyle(.tertiary)
                Text("Выберите письмо")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("mail-choose")
        }
    }

    private func readerHeader(_ letter: AvedoLetter) -> some View {
        let boxes = mailboxBoxes(excluding: model.mailMailboxID)
        return VStack(alignment: .leading, spacing: 8) {
            Text(letter.subject.isEmpty ? "Без темы" : letter.subject)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(3)
                .foregroundStyle(Color(nsColor: .labelColor))
                .accessibilityIdentifier("mail-letter-subject")
            HStack(alignment: .center, spacing: 9) {
                Text(verbatim: readerInitials(letter.sender))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(Color.accentColor.opacity(0.13), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(letter.sender)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(letter.received.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                HStack(spacing: 1) {
                    actionIcons(letter, boxes: boxes)
                }
            }
            HStack(spacing: 6) {
                linkedTasksRow(letter)
                Spacer(minLength: 0)
                toTasksButton(letter)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private func readerInitials(_ sender: String) -> String {
        let name = sender.split(separator: "<").first.map(String.init) ?? sender
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "," }).filter { !$0.isEmpty }
        let letters = parts.prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
        return letters.isEmpty ? String(sender.prefix(1)).uppercased() : letters
    }

    private func attachmentsBlock(_ items: [AvedoAttachment], letterID: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items) { item in
                HStack(spacing: 7) {
                    Image(systemName: item.downloaded ? "paperclip" : "icloud.and.arrow.down")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(item.name)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text(attachmentSize(item.size))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 4)
                    Button {
                        openAttachment(item, letterID: letterID)
                    } label: {
                        Image(systemName: "eye")
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .help("Открыть вложение")
                    .accessibilityLabel("Открыть вложение \(item.name)")
                    .accessibilityIdentifier("mail-attachment-open-\(item.id)")
                    Button {
                        saveAttachmentAs(item, letterID: letterID)
                    } label: {
                        Image(systemName: "arrow.down.to.line")
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .help("Сохранить вложение…")
                    .accessibilityLabel("Сохранить вложение \(item.name)")
                    .accessibilityIdentifier("mail-attachment-save-\(item.id)")
                }
                .accessibilityIdentifier("mail-attachment-\(item.id)")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
        )
    }

    private func openAttachment(_ item: AvedoAttachment, letterID: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AvedoAttachments", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = item.name.replacingOccurrences(of: "/", with: "_")
        let url = dir.appendingPathComponent(safeName.isEmpty ? "attachment-\(item.index)" : safeName)
        try? FileManager.default.removeItem(at: url)
        model.saveAttachment(item, letterID: letterID, to: url) { ok in
            if ok { NSWorkspace.shared.open(url) }
        }
    }

    private func saveAttachmentAs(_ item: AvedoAttachment, letterID: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = item.name
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                model.saveAttachment(item, letterID: letterID, to: url) { _ in }
            }
        }
    }

    let flagColors: [(name: String, color: Color)] = [
        ("Красный", .red),
        ("Оранжевый", .orange),
        ("Жёлтый", .yellow),
        ("Зелёный", .green),
        ("Синий", .blue),
        ("Фиолетовый", .purple),
        ("Серый", .gray)
    ]

    func flagColorName(_ index: Int) -> String {
        flagColors.indices.contains(index) ? flagColors[index].name : "Флажок"
    }

    func flagColor(_ index: Int) -> Color {
        guard flagColors.indices.contains(index) else { return .orange }
        return flagColors[index].color
    }

    @ViewBuilder
    func flagMenu(ids: [String], current: Int) -> some View {
        ForEach(flagColors.indices, id: \.self) { index in
            Button {
                model.setFlagColor(ids, index: index)
            } label: {
                Label(
                    flagColorName(index),
                    systemImage: current == index ? "checkmark.circle.fill" : "flag"
                )
            }
        }
        Divider()
        Button("Снять флажок") {
            model.setFlagColor(ids, index: -1)
        }
        .disabled(current < 0)
    }

    @ViewBuilder
    func letterContextMenu(
        _ letter: AvedoLetter,
        boxes: [AvedoMailbox]? = nil,
        withReplies: Bool = false
    ) -> some View {
        Button(letter.read ? "Отметить непрочитанным" : "Отметить прочитанным") {
            model.toggleRead(letter.id)
        }
        Menu("Флажок") {
            flagMenu(ids: [letter.id], current: letter.flagIndex)
        }
        if withReplies {
            Button("Ответить всем") {
                model.replyAllToLetter(letter.id)
            }
            Button("Переслать") {
                model.forwardLetter(letter.id)
            }
        }
        if boxes != nil {
            Button("В архив") {
                model.archiveLetter(letter.id)
            }
            Button("В спам") {
                model.junkLetter(letter.id)
            }
        }
        if model.isBlockedSender(letter.sender) {
            Button("Разблокировать отправителя") {
                model.unblockSender(letter.sender)
            }
        } else {
            Button("Заблокировать отправителя") {
                model.blockSender(of: letter.id)
            }
        }
        if let boxes {
            Menu("Переместить") {
                if boxes.isEmpty {
                    Button("Других ящиков нет") {}
                        .disabled(true)
                } else {
                    ForEach(boxes) { box in
                        Button(box.account.isEmpty ? box.name : "\(box.name) · \(box.account)") {
                            model.moveLetter(letter.id, to: box.id)
                        }
                    }
                }
            }
            .disabled(boxes.isEmpty)
        }
        Divider()
        Button("Удалить", role: .destructive) {
            model.deleteLetter(letter.id)
        }
    }

    private func attachmentSize(_ bytes: Int) -> String {
        if bytes >= 1_048_576 {
            return String(format: "%.1f МБ", Double(bytes) / 1_048_576)
        }
        if bytes >= 1024 {
            return String(format: "%.0f КБ", Double(bytes) / 1024)
        }
        return deskLocalized("\(bytes) Б")
    }

    @ViewBuilder
    private func actionIcons(_ letter: AvedoLetter, boxes: [AvedoMailbox]) -> some View {
        iconButton("Ответить", symbol: "arrowshape.turn.up.left", id: "mail-reply", bordered: false, size: 16) {
            model.replyToLetter(letter.id)
        }
        iconButton("Ответить всем", symbol: "arrowshape.turn.up.left.2", id: "mail-reply-all", bordered: false, size: 16) {
            model.replyAllToLetter(letter.id)
        }
        iconButton("Переслать", symbol: "arrowshape.turn.up.right", id: "mail-forward", bordered: false, size: 16) {
            model.forwardLetter(letter.id)
        }
        Menu {
            letterContextMenu(letter, boxes: boxes)
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: 18, height: 18)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Пометки, перемещение, удаление")
        .accessibilityLabel("Действия с письмом")
        .accessibilityIdentifier("mail-letter-menu")
    }

    private func toTasksButton(_ letter: AvedoLetter) -> some View {
        Button("К задачам") {
            showsTaskPicker.toggle()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
        .help("Привязать письмо к задаче или создать задачу из письма")
        .accessibilityIdentifier("mail-to-tasks")
        .popover(isPresented: $showsTaskPicker, arrowEdge: .bottom) {
            MailTaskPicker(model: model, letter: letter, isPresented: $showsTaskPicker)
        }
    }

    @ViewBuilder
    private func linkedTasksRow(_ letter: AvedoLetter) -> some View {
        let cards = model.linkedCards(for: letter)
        if !cards.isEmpty {
            HStack(spacing: 5) {
                Image(systemName: "link")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                ForEach(cards) { card in
                    Button {
                        model.open(card.id)
                    } label: {
                        Text(card.title)
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                    .buttonStyle(.link)
                    .help("Открыть задачу «\(card.title)»")
                    .accessibilityIdentifier("mail-linked-task-\(card.id)")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .accessibilityIdentifier("mail-linked-tasks-row")
        }
    }

    @ViewBuilder
    func iconButton(
        _ help: String,
        symbol: String,
        id: String,
        bordered: Bool = true,
        size: CGFloat = 18,
        action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Image(systemName: symbol)
                .frame(width: size, height: size)
        }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityIdentifier(id)
        if bordered {
            button.buttonStyle(.bordered)
        } else {
            button.buttonStyle(.borderless)
        }
    }

    func mailboxBoxes(excluding id: String?) -> [AvedoMailbox] {
        guard case .connected(let picture) = model.mailLink else { return [] }
        return picture.mailboxes.filter { $0.id != id }
    }

    private var draftToken: String {
        "\(draftID ?? "")\u{1}\(subject)\u{1}\(bodyText)\u{1}\(toText)\u{1}\(ccText)\u{1}\(bccText)\u{1}\(senderText)"
    }

    private func insertSignature(_ signature: AvedoSignature) {
        let text = signature.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !bodyText.contains(text) else { return }
        bodyText = bodyText.isEmpty ? text : bodyText + "\n\n" + text
    }

    private func pickAttachments() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in
                for url in urls {
                    model.attachFile(url) { ok in
                        attachNote = ok
                            ? "Прикреплено: \(url.lastPathComponent)"
                            : "Не удалось прикрепить \(url.lastPathComponent)"
                    }
                }
            }
        }
    }

    private func adopt(_ outgoing: AvedoOutgoing?, id: String?) {
        guard draftID != id else { return }
        draftID = id
        subject = outgoing?.subject ?? ""
        bodyText = outgoing?.body ?? ""
        toText = outgoing?.to ?? ""
        ccText = outgoing?.cc ?? ""
        bccText = outgoing?.bcc ?? ""
        senderText = outgoing?.sender ?? ""
    }
}

/// Поповер «К задачам» в читалке письма: поиск задач, привязка/отвязка,
/// подсказки с причиной и создание задачи из письма.
struct MailTaskPicker: View {
    @ObservedObject var model: AvedoModel
    var letter: AvedoLetter
    @Binding var isPresented: Bool
    @AvedoState private var query = ""
    @AvedoState private var suggestions: [TaskSuggestion] = []
    @AvedoState private var suggestedCards: [String: WorkCard] = [:]
    @AvedoState private var linkedIDs: Set<String> = []
    @AvedoState private var canBindLetter = false

    private struct SuggestionKey: Equatable {
        var letterID: String
        var subject: String
        var sender: String
        var mailboxID: String
        var messageID: String
        var rfcID: String?
        var cardsVersion: Int
        var peopleVersion: Int
        var companiesVersion: Int
        var contractsVersion: Int
        var treeVersion: Int
    }

    private var suggestionKey: SuggestionKey {
        SuggestionKey(
            letterID: letter.id,
            subject: letter.subject,
            sender: letter.sender,
            mailboxID: letter.mailboxID,
            messageID: letter.messageID,
            rfcID: letter.rfcID,
            cardsVersion: model.cardsVersion,
            peopleVersion: model.peopleVersion,
            companiesVersion: model.companiesVersion,
            contractsVersion: model.contractsVersion,
            treeVersion: model.treeVersion
        )
    }

    private var trimmedSubject: String {
        letter.subject.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func letterKeys() -> Set<String> {
        MailLetterLinks.keys(for: letter)
    }

    private func unbindKey(for card: WorkCard) -> String? {
        let keys = letterKeys()
        if let match = card.letters.first(where: { keys.contains($0.linkKey) }) {
            return match.linkKey
        }
        return model.letterLinkKey(for: letter)
    }

    var body: some View {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cards = model.cards.filter {
            needle.isEmpty || $0.title.lowercased().contains(needle)
        }
        let linked = linkedIDs
        let canBind = canBindLetter
        VStack(alignment: .leading, spacing: 8) {
            Text("К задачам")
                .font(.headline)
            TextField("Поиск по названию задач", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("mail-task-search")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if !suggestions.isEmpty {
                        Text("Подсказки")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("mail-task-suggestions")
                        ForEach(suggestions) { suggestion in
                            if let card = suggestedCards[suggestion.id] {
                                suggestionRow(card: card, suggestion: suggestion)
                            }
                        }
                        Divider()
                    }
                    if cards.isEmpty {
                        Text(needle.isEmpty ? "Задач нет" : "Задачи не найдены")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .accessibilityIdentifier("mail-task-empty")
                    } else {
                        ForEach(cards) { card in
                            taskRow(card, linked: linked.contains(card.id))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack(spacing: 8) {
                Button("Создать задачу из письма") {
                    if model.createTask(fromMail: letter) != nil {
                        isPresented = false
                    }
                }
                .buttonStyle(.bordered)
                .disabled(trimmedSubject.isEmpty || !canBind)
                .help(trimmedSubject.isEmpty
                    ? "У письма нет темы — задачу не создать"
                    : (!canBind ? "Письмо без реального ящика — задачу не создать" : "Создать задачу с названием из темы письма"))
                .accessibilityIdentifier("mail-task-create")
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(width: 420, height: 440)
        .task(id: suggestionKey) {
            let linked = Set(model.linkedCards(for: letter).map(\.id))
            linkedIDs = linked
            canBindLetter = model.letterLink(for: letter) != nil
            let found = TaskSuggestions.suggest(
                letter: letter,
                cards: model.cards,
                people: model.people,
                companies: model.companies,
                contracts: model.contracts,
                tree: model.tree,
                linkedKeys: linked,
                limit: 5
            )
            suggestions = found
            let byID = Dictionary(model.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var cardsForSuggestions: [String: WorkCard] = [:]
            for suggestion in found {
                if let card = byID[suggestion.id] {
                    cardsForSuggestions[suggestion.id] = card
                }
            }
            suggestedCards = cardsForSuggestions
        }
    }

    private func taskRow(_ card: WorkCard, linked: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(card.column.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if linked {
                Label("Связана", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("mail-task-linked-\(card.id)")
                Button("Снять") {
                    if let key = unbindKey(for: card) {
                        model.unbindLetter(card.id, key: key)
                    }
                }
                .buttonStyle(.bordered)
                .help("Снять связь письма с задачей")
                .accessibilityIdentifier("mail-task-unbind-\(card.id)")
            } else {
                Button("Привязать") {
                    model.bindLetter(card.id, letter: letter)
                }
                .buttonStyle(.bordered)
                .disabled(!canBindLetter)
                .help(canBindLetter ? "Привязать письмо к задаче" : "Письмо без реального ящика — привязать нельзя")
                .accessibilityIdentifier("mail-task-bind-\(card.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-task-row-\(card.id)")
    }

    private func suggestionRow(card: WorkCard, suggestion: TaskSuggestion) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title)
                    .lineLimit(1)
                Text(suggestion.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Button("Привязать") {
                model.bindLetter(card.id, letter: letter)
            }
            .buttonStyle(.bordered)
            .disabled(!canBindLetter)
            .help(canBindLetter ? "Привязать письмо к задаче" : "Письмо без реального ящика — привязать нельзя")
            .accessibilityIdentifier("mail-task-suggest-bind-\(card.id)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-task-suggest-\(card.id)")
    }
}
