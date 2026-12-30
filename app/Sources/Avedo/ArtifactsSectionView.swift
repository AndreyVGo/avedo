import AppKit
import AvedoCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Подписи и иконки артефактов

enum ArtifactDisplay {
    /// Системная SF Symbol по типу файла (UTType или расширение).
    static func iconSymbol(kind: String?, path: String) -> String {
        let resolved = contentType(kind: kind, path: path)
        guard let resolved else { return "doc" }
        if resolved.conforms(to: .folder) { return "folder" }
        if resolved.conforms(to: .image) { return "photo" }
        if resolved.conforms(to: .pdf) { return "doc.richtext" }
        if resolved.conforms(to: .movie) || resolved.conforms(to: .video) { return "film" }
        if resolved.conforms(to: .audio) { return "music.note" }
        if resolved.conforms(to: .spreadsheet) { return "tablecells" }
        if resolved.conforms(to: .presentation) { return "rectangle.on.rectangle" }
        if resolved.conforms(to: .archive) || resolved.conforms(to: .zip) { return "doc.zipper" }
        if resolved.conforms(to: .sourceCode) { return "chevron.left.forwardslash.chevron.right" }
        if resolved.conforms(to: .plainText) || resolved.conforms(to: .text) { return "doc.text" }
        return "doc"
    }

    static func kindLabel(kind: String?, path: String) -> String? {
        contentType(kind: kind, path: path)?.localizedDescription
    }

    static func isDirectory(kind: String?, path: String) -> Bool {
        if kind == UTType.folder.identifier { return true }
        if let resolved = contentType(kind: kind, path: path), resolved.conforms(to: .folder) {
            return true
        }
        return false
    }

    static func sizeText(_ size: Int64?) -> String? {
        guard let size, size >= 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    /// Подпись типа файла: «PDF», «Папка», «Изображение JPEG».
    static func typeLabel(kind: String?, path: String, title: String = "") -> String? {
        let label = contentType(kind: kind, path: path, title: title)?.localizedDescription
        if let label, !label.isEmpty { return label }
        if let ext = Self.extensionName(path: path, title: title) {
            return ext.uppercased()
        }
        return nil
    }

    /// Строка метаданных по полям записи: «PDF · 180 КБ», «Папка».
    static func metaText(kind: String?, path: String, title: String, size: Int64?) -> String {
        if isDirectory(kind: kind, path: path) { return deskLocalized("Папка") }
        var parts: [String] = []
        if let label = typeLabel(kind: kind, path: path, title: title), !label.isEmpty {
            parts.append(label)
        }
        if let sizeText = sizeText(size) {
            parts.append(sizeText)
        }
        return parts.joined(separator: " · ")
    }

    /// Строка метаданных: «PDF · 180 КБ», «Папка», «PNG».
    static func metaText(record: ArtifactRecord?) -> String {
        guard let record else { return "" }
        return metaText(kind: record.kind, path: record.path, title: record.title, size: record.size)
    }

    /// Системный цвет категории файла для плитки значка.
    static func tint(kind: String?, path: String, title: String = "") -> Color {
        guard let type = contentType(kind: kind, path: path, title: title) else {
            return Color(nsColor: .systemOrange)
        }
        if type.conforms(to: .folder) { return Color(nsColor: .systemOrange) }
        if type.conforms(to: .pdf) { return Color(nsColor: .systemRed) }
        if type.conforms(to: .spreadsheet) { return Color(nsColor: .systemGreen) }
        if type.conforms(to: .image) { return Color(nsColor: .systemPurple) }
        if type.conforms(to: .plainText) || type.conforms(to: .text) { return Color(nsColor: .systemBlue) }
        return Color(nsColor: .systemOrange)
    }

    private static func extensionName(path: String, title: String) -> String? {
        let pathExtension = (path as NSString).pathExtension
        if !pathExtension.isEmpty { return pathExtension }
        let titleExtension = (title as NSString).pathExtension
        return titleExtension.isEmpty ? nil : titleExtension
    }

    private static func contentType(kind: String?, path: String, title: String = "") -> UTType? {
        if let kind, !kind.isEmpty, let type = UTType(kind) { return type }
        let ext = (path as NSString).pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) { return type }
        let titleExtension = (title as NSString).pathExtension
        if !titleExtension.isEmpty, let type = UTType(filenameExtension: titleExtension) { return type }
        return nil
    }
}

// MARK: - Секция «Артефакты»

/// Общая секция «Артефакты» для окна задачи и договора/узла договора.
/// Только системные компоненты SwiftUI/AppKit; привязка и снятие — через замыкания.
struct ArtifactsSectionView: View {
    @ObservedObject var model: AvedoModel
    var links: [ArtifactLink]
    var notice: String?
    var showsTitle: Bool = true
    var bind: (ArtifactLink) -> Void
    var unbind: (String) -> Void

    @AvedoState private var showsPicker = false
    @AvedoState private var isDropTargeted = false
    @AvedoState private var localNotice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsTitle {
                HStack(spacing: 6) {
                    Text("Артефакты")
                        .font(.headline)
                    if !links.isEmpty {
                        Text("\(links.count)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 4)
                }
            }
            if links.isEmpty {
                Text("Артефактов пока нет.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("artifacts-empty")
            } else {
                ForEach(links) { link in
                    artifactRow(link)
                }
            }
            if let text = localNotice ?? notice {
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("artifacts-notice")
            }
            addButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(
            isDropTargeted ? Color.accentColor.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("artifacts-section")
        .onAppear {
            model.loadArtifactsMapIfNeeded()
        }
    }

    // MARK: - Кнопка и пикер

    private var addButton: some View {
        Button {
            localNotice = nil
            model.artifactsNotice = nil
            showsPicker = true
        } label: {
            Label("Добавить артефакт", systemImage: "plus")
        }
        .buttonStyle(.bordered)
        .help("Найти файл через Spotlight, выбрать в Finder или взять выделение Finder")
        .accessibilityIdentifier("artifact-add")
        .popover(isPresented: $showsPicker, arrowEdge: .bottom) {
            ArtifactPickerView(
                model: model,
                existingIDs: Set(links.map(\.id)),
                bind: bind,
                onClose: { showsPicker = false }
            )
        }
    }

    // MARK: - Строка артефакта

    private func artifactRow(_ link: ArtifactLink) -> some View {
        let record = model.artifactRecord(for: link)
        let available = artifactAvailable(link, record: record)
        let title = displayTitle(link, record: record)
        let kind = record?.kind
        let path = record?.path ?? ""
        let meta = available ? ArtifactDisplay.metaText(record: record) : ""
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: ArtifactDisplay.iconSymbol(kind: kind, path: path))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("artifact-title-\(link.id)")
                if !available {
                    Text("Файл не найден")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("artifact-missing-\(link.id)")
                } else if !meta.isEmpty {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                if available {
                    iconButton(
                        "arrow.up.forward.square",
                        label: "Открыть",
                        help: "Открыть файл",
                        identifier: "artifact-open-\(link.id)"
                    ) {
                        open(link)
                    }
                    iconButton(
                        "folder",
                        label: "Показать в Finder",
                        help: "Показать в Finder",
                        identifier: "artifact-reveal-\(link.id)"
                    ) {
                        reveal(link)
                    }
                } else {
                    iconButton(
                        "arrow.triangle.2.circlepath",
                        label: "Найти заново",
                        help: "Найти файл заново",
                        identifier: "artifact-find-again-\(link.id)"
                    ) {
                        findAgain(link)
                    }
                }
                iconButton(
                    "minus.circle",
                    label: "Снять",
                    help: "Снять связь; файл и запись реестра остаются",
                    identifier: "artifact-remove-\(link.id)"
                ) {
                    localNotice = nil
                    unbind(link.id)
                }
            }
            .fixedSize()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("artifact-row-\(link.id)")
    }

    private func iconButton(
        _ symbol: String,
        label: String,
        help: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func displayTitle(_ link: ArtifactLink, record: ArtifactRecord?) -> String {
        let title = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        if let recordTitle = record?.title.trimmingCharacters(in: .whitespacesAndNewlines), !recordTitle.isEmpty {
            return recordTitle
        }
        return link.id
    }

    /// Проверка наличия без тяжёлого разрешения закладки на каждый рендер:
    /// быстрый путь по сохранённому пути, закладка — только если путь не сработал.
    private func artifactAvailable(_ link: ArtifactLink, record: ArtifactRecord?) -> Bool {
        guard let record else { return false }
        if !record.path.isEmpty, FileManager.default.fileExists(atPath: record.path) {
            return true
        }
        if let bookmark = record.bookmark, !bookmark.isEmpty {
            return model.artifactExists(link)
        }
        return false
    }

    // MARK: - Действия

    private func open(_ link: ArtifactLink) {
        localNotice = nil
        guard let url = model.artifactURL(for: link) else { return }
        if !ArtifactActions.open(url) {
            localNotice = "Не удалось открыть файл: \(link.line)"
        }
    }

    private func reveal(_ link: ArtifactLink) {
        localNotice = nil
        guard let url = model.artifactURL(for: link) else { return }
        if !ArtifactActions.revealInFinder(url) {
            localNotice = "Не удалось показать в Finder: \(link.line)"
        }
    }

    private func findAgain(_ link: ArtifactLink) {
        localNotice = nil
        model.artifactsNotice = nil
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.message = "Выберите файл или папку для артефакта «\(link.line)»"
        panel.prompt = "Выбрать"
        let current = link
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let newLink = model.addArtifact(url: url) else { return }
                if newLink.id != current.id {
                    bind(newLink)
                    unbind(current.id)
                } else {
                    bind(newLink)
                }
            }
        }
    }

    // MARK: - Drag & drop

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let candidates = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !candidates.isEmpty else { return false }
        let box = DropURLCollector()
        let group = DispatchGroup()
        for provider in candidates {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                var resolved: URL?
                if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolved = url
                } else if let url = item as? NSURL {
                    resolved = url as URL
                } else if let text = item as? String {
                    resolved = URL(string: text)
                }
                if let resolved, resolved.isFileURL {
                    box.append(resolved)
                }
            }
        }
        group.notify(queue: .main) {
            let urls = box.take()
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                accept(urls)
            }
        }
        return true
    }

    private func accept(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        let added = model.addArtifacts(urls: files)
        for link in added {
            bind(link)
        }
    }
}

private final class DropURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        urls.append(url)
        lock.unlock()
    }

    func take() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}

// MARK: - Пикер «Добавить артефакт»

struct ArtifactPickerView: View {
    @ObservedObject var model: AvedoModel
    var existingIDs: Set<String>
    var bind: (ArtifactLink) -> Void
    var onClose: () -> Void

    @AvedoState private var query = ""
    @AvedoState private var queryDraft = ""
    @AvedoState private var actionNotice: String?
    @AvedoState private var finderBusy = false

    private struct PickerItem: Identifiable {
        var id: String
        var name: String
        var path: String
        var kind: String?
        var size: Int64?
        var url: URL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Поиск по имени в Документах, Загрузках и Рабочем столе")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("artifact-picker-note")
            TextField("Поиск по имени файла", text: $queryDraft)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("artifact-picker-search")
            results
            if let text = actionNotice ?? model.artifactsNotice {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("artifact-picker-notice")
            }
            Divider()
            HStack(spacing: 8) {
                Button("Выбрать в Finder…") {
                    chooseInFinder()
                }
                .buttonStyle(.bordered)
                .help("Выбрать файлы или папки системной панелью")
                .accessibilityIdentifier("artifact-picker-choose")
                Button("Взять из Finder") {
                    takeFromFinder()
                }
                .buttonStyle(.bordered)
                .disabled(finderBusy)
                .help("Взять файлы, выделенные в Finder; потребуется разрешение «Автоматизация → Avedo → Finder»")
                .accessibilityIdentifier("artifact-picker-finder")
                if finderBusy {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer(minLength: 4)
            }
        }
        .padding(12)
        .frame(width: 420)
        .onAppear {
            model.loadArtifactsMapIfNeeded()
            model.artifactsNotice = nil
            model.searchArtifacts(query: "")
        }
        .onDisappear {
            model.cancelArtifactSearch()
        }
        .task(id: queryDraft) {
            if queryDraft == query { return }
            try? await Task.sleep(for: .milliseconds(230))
            guard !Task.isCancelled else { return }
            query = queryDraft
            actionNotice = nil
            model.searchArtifacts(query: queryDraft)
        }
    }

    @ViewBuilder
    private var results: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let recent = recentItems()
            if recent.isEmpty {
                emptyText("Недавних артефактов нет.")
                    .accessibilityIdentifier("artifact-picker-empty")
            } else {
                Text("Недавние")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                list(recent)
            }
        } else {
            if model.artifactsSearching {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Поиск…")
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("artifact-picker-searching")
            } else if let notice = model.artifactsSearchNotice {
                Text(notice)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("artifact-picker-search-notice")
            }
            let hits = hitItems()
            if hits.isEmpty {
                if !model.artifactsSearching && model.artifactsSearchNotice == nil {
                    emptyText("Файлы по запросу не найдены.")
                        .accessibilityIdentifier("artifact-picker-empty")
                }
            } else {
                list(hits)
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
    }

    private func list(_ items: [PickerItem]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    pickerRow(item)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: min(CGFloat(items.count) * 58 + 8, 260))
    }

    private func recentItems() -> [PickerItem] {
        model.recentArtifacts(limit: 20).map { record in
            PickerItem(
                id: record.id,
                name: record.title,
                path: record.path,
                kind: record.kind,
                size: record.size,
                url: URL(fileURLWithPath: record.path)
            )
        }
    }

    private func hitItems() -> [PickerItem] {
        model.artifactsSearchHits.map { hit in
            PickerItem(
                id: hit.path,
                name: hit.name,
                path: hit.path,
                kind: hit.kind,
                size: hit.size,
                url: hit.url
            )
        }
    }

    private func pickerRow(_ item: PickerItem) -> some View {
        let recordID = model.artifactsMap.artifact(for: item.url)?.id
        let linked = existingIDs.contains(item.id) || (recordID.map { existingIDs.contains($0) } ?? false)
        let meta = ArtifactDisplay.metaText(record: ArtifactRecord(
            id: item.id,
            title: item.name,
            path: item.path,
            kind: item.kind,
            size: item.size
        ))
        return Button {
            choose(item.url)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: ArtifactDisplay.iconSymbol(kind: item.kind, path: item.path))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(item.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if linked {
                    Text("Связано")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(linked ? "Артефакт уже связан" : "Привязать артефакт")
        .accessibilityIdentifier("artifact-picker-item-\(item.id)")
    }

    // MARK: - Выбор и добавление

    private func choose(_ url: URL) {
        actionNotice = nil
        guard let link = model.addArtifact(url: url) else { return }
        bind(link)
        onClose()
    }

    private func accept(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        let added = model.addArtifacts(urls: files)
        guard !added.isEmpty else { return }
        for link in added {
            bind(link)
        }
        onClose()
    }

    private func chooseInFinder() {
        actionNotice = nil
        model.artifactsNotice = nil
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.message = "Выберите файлы или папки для артефактов"
        panel.prompt = "Добавить"
        panel.begin { response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in
                accept(urls)
            }
        }
    }

    private func takeFromFinder() {
        actionNotice = nil
        model.artifactsNotice = nil
        finderBusy = true
        Task { @MainActor in
            let result = await FinderSelection.shared.selectedURLs(askPermission: true)
            finderBusy = false
            switch result {
            case .success(let urls):
                if urls.isEmpty {
                    actionNotice = deskLocalized("В Finder ничего не выбрано или нет открытого окна. Выделите файлы или папку и повторите, либо нажмите «Выбрать в Finder…».")
                } else {
                    accept(urls)
                }
            case .failure(let error):
                actionNotice = Self.message(for: error)
            }
        }
    }

    static func message(for error: FinderSelectionError) -> String {
        switch error {
        case .notAuthorized:
            return deskLocalized("Нет доступа к Finder: разрешите «Автоматизация → Avedo → Finder» в системных настройках или используйте «Выбрать в Finder…».")
        case .consentRequired:
            return deskLocalized("Нужно разрешение на управление Finder. Подтвердите запрос или используйте «Выбрать в Finder…».")
        case .finderNotRunning:
            return deskLocalized("Finder не запущен. Откройте Finder и выделите файлы или папку, либо нажмите «Выбрать в Finder…».")
        case .timedOut:
            return deskLocalized("Finder не ответил вовремя. Попробуйте «Выбрать в Finder…».")
        case .failed(let message):
            let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty
                ? "Не удалось взять выделение Finder. Попробуйте «Выбрать в Finder…»."
                : "Не удалось взять выделение Finder: \(text)"
        }
    }
}
