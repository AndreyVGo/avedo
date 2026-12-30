import AppKit
import AvedoCore
import SwiftUI

private enum ArtifactsText {
    static var isEnglish: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true
    }

    static func artifactCount(_ count: Int) -> String {
        "\(count) " + Plural.word(count, one: "артефакт", few: "артефакта", many: "артефактов")
    }

    static func missingCount(_ count: Int) -> String {
        if isEnglish {
            let key = count == 1 ? "%d файл не найден" : "%d файлов не найдены"
            return String(format: deskLocalized(key), count)
        }
        let tail = count % 100
        let key: String
        if (11 ... 14).contains(tail) {
            key = "%d файлов не найдены"
        } else {
            switch count % 10 {
            case 1: key = "%d файл не найден"
            case 2, 3, 4: key = "%d файла не найдены"
            default: key = "%d файлов не найдены"
            }
        }
        return String(format: deskLocalized(key), count)
    }
}

/// Раздел «Артефакты»: дерево областей слева, компактный список и панель сведений.
/// Связи только производные — по компаниям, проектам и задачам.
struct ArtifactsSpaceView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var scope: ArtifactScope = .all
    @AvedoState private var query = ""
    @AvedoState private var typeFilter: ArtifactTypeFilter = .all
    @AvedoState private var availability: ArtifactAvailabilityFilter = .all
    @AvedoState private var collapsed: Set<String> = []
    @AvedoState private var selectedID: String?
    @AvedoState private var notice: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        let snapshot = model.artifactSpace
        Group {
            if snapshot.entries.isEmpty {
                AvedoPlaceholder(
                    title: "Артефактов пока нет",
                    systemImage: "paperclip"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("artifacts-empty")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if let notice {
                        noticeBanner(notice)
                    }
                    toolbar(snapshot)
                    GeometryReader { geometry in
                        workspace(snapshot, width: geometry.size.width)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(MailKeyMonitor { event in
            handleKey(event)
        })
        .onAppear {
            model.loadArtifactsMapIfNeeded()
        }
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .accessibilityIdentifier("artifacts-notice")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Тулбар

    private func toolbar(_ snapshot: ArtifactSpace) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: ArtifactsText.artifactCount(snapshot.allCount))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            if snapshot.missingCount > 0 {
                Button {
                    showMissing()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 10))
                        Text(verbatim: ArtifactsText.missingCount(snapshot.missingCount))
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(Color(nsColor: .systemRed))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(deskLocalized("Показать пропавшие файлы"))
                .accessibilityIdentifier("artifacts-missing-jump")
            }
            Spacer(minLength: 4)
            searchField
            typeMenu
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("Поиск по названию, компании или проекту", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($searchFocused)
                .accessibilityIdentifier("artifacts-search")
                .onExitCommand {
                    searchFocused = false
                }
                .onChange(of: query) { _ in
                    notice = nil
                    selectedID = nil
                }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Очистить поиск")
                .accessibilityLabel("Очистить поиск")
                .accessibilityIdentifier("artifacts-search-clear")
            }
        }
        .padding(.horizontal, 8)
        .frame(minWidth: 160, maxWidth: 320)
        .frame(height: 28)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
        )
        .help("Поиск по названию, компании или проекту")
    }

    private var typeMenu: some View {
        Menu {
            ForEach(ArtifactTypeFilter.allCases) { filter in
                Button {
                    typeFilter = filter
                    selectedID = nil
                    notice = nil
                } label: {
                    if typeFilter == filter {
                        Label(filter.title, systemImage: "checkmark")
                    } else {
                        Text(verbatim: filter.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: "\(deskLocalized("Тип")): \(typeFilter.title)")
                    .font(.system(size: 12))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Фильтр по типу файла")
        .accessibilityLabel("Фильтр по типу")
        .accessibilityIdentifier("artifacts-type-filter")
    }

    // MARK: - Рабочая область

    private func workspace(_ snapshot: ArtifactSpace, width: CGFloat) -> some View {
        let showsInspector = width >= 760
        let treeWidth: CGFloat = width < 640 ? 190 : 232
        return HStack(alignment: .top, spacing: 0) {
            treePane(snapshot)
                .frame(width: treeWidth)
            Divider()
            listPane(snapshot)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if showsInspector {
                Divider()
                inspectorPane(snapshot)
                    .frame(width: 286)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Дерево областей

    private func treePane(_ snapshot: ArtifactSpace) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: deskLocalized("Области"))
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)
                .padding(.horizontal, 12)
                .frame(height: 32, alignment: .leading)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ArtifactsTreeRow(
                        title: "Все артефакты",
                        icon: "paperclip",
                        depth: 0,
                        count: snapshot.allCount,
                        selected: scope == .all,
                        hasChildren: false,
                        expanded: false,
                        onToggle: {},
                        onSelect: { select(.all) },
                        identifier: "artifacts-scope-all"
                    )
                    ArtifactsTreeRow(
                        title: "Без привязки",
                        icon: "doc",
                        depth: 0,
                        count: snapshot.uncategorizedCount,
                        selected: scope == .unlinked,
                        hasChildren: false,
                        expanded: false,
                        onToggle: {},
                        onSelect: { select(.unlinked) },
                        identifier: "artifacts-scope-unlinked"
                    )
                    ArtifactsTreeRow(
                        title: "Компании",
                        icon: "building.2",
                        depth: 0,
                        count: snapshot.companiesCount,
                        selected: scope == .companies,
                        hasChildren: !snapshot.companies.isEmpty,
                        expanded: !collapsed.contains(ArtifactScope.companies.key),
                        onToggle: { toggle(ArtifactScope.companies.key) },
                        onSelect: { select(.companies) },
                        identifier: "artifacts-scope-companies"
                    )
                    if !collapsed.contains(ArtifactScope.companies.key) {
                        ForEach(snapshot.companies) { company in
                            ArtifactsTreeRow(
                                title: company.name,
                                icon: "building.2",
                                depth: 1,
                                count: company.count,
                                selected: scope == .company(company.id),
                                hasChildren: !company.projects.isEmpty,
                                expanded: !collapsed.contains(ArtifactScope.company(company.id).key),
                                onToggle: { toggle(ArtifactScope.company(company.id).key) },
                                onSelect: { select(.company(company.id)) },
                                identifier: "artifacts-scope-company-\(company.id)"
                            )
                            if !collapsed.contains(ArtifactScope.company(company.id).key) {
                                ForEach(company.projects) { project in
                                    ArtifactsTreeRow(
                                        title: project.title,
                                        icon: "folder",
                                        depth: 2,
                                        count: project.count,
                                        selected: scope == .project(project.id),
                                        hasChildren: false,
                                        expanded: false,
                                        onToggle: {},
                                        onSelect: { select(.project(project.id)) },
                                        identifier: "artifacts-scope-project-\(project.id)"
                                    )
                                }
                            }
                        }
                    }
                    if !snapshot.unownedProjects.isEmpty {
                        ArtifactsTreeRow(
                            title: "Проекты без компании",
                            icon: "folder",
                            depth: 0,
                            count: snapshot.unownedProjectsCount,
                            selected: scope == .unownedProjects,
                            hasChildren: true,
                            expanded: !collapsed.contains(ArtifactScope.unownedProjects.key),
                            onToggle: { toggle(ArtifactScope.unownedProjects.key) },
                            onSelect: { select(.unownedProjects) },
                            identifier: "artifacts-scope-unowned-projects"
                        )
                        if !collapsed.contains(ArtifactScope.unownedProjects.key) {
                            ForEach(snapshot.unownedProjects) { project in
                                ArtifactsTreeRow(
                                    title: project.title,
                                    icon: "folder",
                                    depth: 1,
                                    count: project.count,
                                    selected: scope == .project(project.id),
                                    hasChildren: false,
                                    expanded: false,
                                    onToggle: {},
                                    onSelect: { select(.project(project.id)) },
                                    identifier: "artifacts-scope-project-\(project.id)"
                                )
                            }
                        }
                    }
                    ArtifactsTreeRow(
                        title: "Задачи",
                        icon: "checklist",
                        depth: 0,
                        count: snapshot.tasksCount,
                        selected: scope == .tasks,
                        hasChildren: !snapshot.tasks.isEmpty,
                        expanded: !collapsed.contains(ArtifactScope.tasks.key),
                        onToggle: { toggle(ArtifactScope.tasks.key) },
                        onSelect: { select(.tasks) },
                        identifier: "artifacts-scope-tasks"
                    )
                    if !collapsed.contains(ArtifactScope.tasks.key) {
                        ForEach(snapshot.tasks) { task in
                            ArtifactsTreeRow(
                                title: task.title.isEmpty ? task.id : "\(task.id) · \(task.title)",
                                icon: "doc.text",
                                depth: 1,
                                count: task.count,
                                selected: scope == .task(task.id),
                                hasChildren: false,
                                expanded: false,
                                onToggle: {},
                                onSelect: { select(.task(task.id)) },
                                identifier: "artifacts-scope-task-\(task.id)"
                            )
                        }
                    }
                }
                .padding(.horizontal, 5)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("artifacts-tree")
    }

    // MARK: - Список

    private func listPane(_ snapshot: ArtifactSpace) -> some View {
        let entries = snapshot.entries(
            for: scope,
            query: query,
            type: typeFilter,
            availability: availability
        )
        let titleSub = titleAndSub(snapshot, visible: entries.count)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(titleSub.title)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(1)
                    .accessibilityIdentifier("artifacts-title")
                Text(titleSub.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("artifacts-subtitle")
                availabilityFilter(snapshot)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 9)
            .overlay(alignment: .bottom) {
                Divider()
            }
            if entries.isEmpty {
                let isFiltered = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || typeFilter != .all
                    || availability != .all
                AvedoPlaceholder(
                    title: isFiltered ? "Ничего не найдено" : "В этой области пока нет артефактов",
                    systemImage: isFiltered ? "magnifyingglass" : "paperclip",
                    message: isFiltered ? "Измените запрос, тип или фильтр доступности." : "Выберите другую область слева."
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier(isFiltered ? "artifacts-list-empty" : "artifacts-area-empty")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            ForEach(groups(for: entries)) { group in
                                Section {
                                    ForEach(group.entries) { entry in
                                        entryRow(entry, snapshot: snapshot)
                                            .id(entry.id)
                                    }
                                } header: {
                                    groupHeader(group.title)
                                }
                            }
                        }
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: selectedID) { id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.12)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
                .accessibilityIdentifier("artifacts-list")
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func availabilityFilter(_ snapshot: ArtifactSpace) -> some View {
        let counts = snapshot.availabilityCounts(for: scope, query: query, type: typeFilter)
        return Picker("Фильтр доступности", selection: $availability) {
            ForEach(ArtifactAvailabilityFilter.allCases) { filter in
                Text(verbatim: "\(filter.title) \(count(for: filter, counts: counts))")
                    .tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 320)
        .onChange(of: availability) { _ in
            selectedID = nil
            notice = nil
        }
        .accessibilityLabel("Фильтр доступности")
        .accessibilityIdentifier("artifacts-availability-filter")
    }

    private func count(
        for filter: ArtifactAvailabilityFilter,
        counts: (all: Int, available: Int, missing: Int)
    ) -> Int {
        switch filter {
        case .all: counts.all
        case .available: counts.available
        case .missing: counts.missing
        }
    }

    @ViewBuilder
    private func groupHeader(_ title: String?) -> some View {
        if let title {
            Text(verbatim: title)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private func entryRow(_ entry: ArtifactSpace.Entry, snapshot: ArtifactSpace) -> some View {
        let contexts = snapshot.contexts(for: entry, in: scope)
        let available = entry.isAvailable
        let contextText = contextText(for: contexts, scope: scope)
        let meta = metaText(entry, contextText: contextText, available: available)
        let label = available
            ? (meta.isEmpty ? entry.title : "\(entry.title), \(meta)")
            : "\(entry.title), \(deskLocalized("Файл не найден"))"
        return ArtifactsEntryRow(
            entry: entry,
            contextText: contextText,
            dateText: rowDateText(entry),
            query: query,
            selected: selectedID == entry.id,
            accessibilityLabel: label,
            onSelect: { selectedID = entry.id },
            onOpen: { if available { open(entry) } },
            onReveal: { if available { reveal(entry) } }
        )
        .contextMenu {
            if available {
                Button("Открыть") { open(entry) }
                Button("Показать в Finder") { reveal(entry) }
            } else {
                Button("Файл не найден") {}
                    .disabled(true)
            }
        }
        .accessibilityAction(named: Text("Открыть")) {
            if available { open(entry) }
        }
        .accessibilityAction(named: Text("Показать в Finder")) {
            if available { reveal(entry) }
        }
        .accessibilityIdentifier("artifacts-row-\(entry.id)")
    }

    private func metaText(_ entry: ArtifactSpace.Entry, contextText: String, available: Bool) -> String {
        let typeMeta = ArtifactDisplay.metaText(
            kind: entry.kind,
            path: entry.path,
            title: entry.title,
            size: entry.size
        )
        let unlinked = deskLocalized("Не привязан")
        let contextPart = (available || contextText != unlinked) ? contextText : ""
        if available {
            return [typeMeta, contextText].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return [typeMeta, contextPart].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Панель сведений

    private func inspectorPane(_ snapshot: ArtifactSpace) -> some View {
        let entries = snapshot.entries(
            for: scope,
            query: query,
            type: typeFilter,
            availability: availability
        )
        let selected = entries.first { $0.id == selectedID }
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: deskLocalized("Сведения об артефакте"))
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)
                .padding(.horizontal, 14)
                .frame(height: 32, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) {
                    Divider()
                }
            ScrollView {
                if let entry = selected {
                    inspectorContent(entry)
                } else {
                    inspectorEmpty(snapshot)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("artifacts-inspector")
    }

    private func inspectorEmpty(_ snapshot: ArtifactSpace) -> some View {
        VStack(spacing: 7) {
            Image(systemName: "info.circle")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text(verbatim: deskLocalized("Выберите артефакт"))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            if snapshot.missingCount > 0 {
                Button {
                    showMissing()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(nsColor: .systemRed))
                        Text(verbatim: ArtifactsText.missingCount(snapshot.missingCount))
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Color(nsColor: .systemRed).opacity(0.11),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color(nsColor: .systemRed).opacity(0.22), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .accessibilityIdentifier("artifacts-missing-summary")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 40)
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityIdentifier("artifacts-inspector-empty")
    }

    private func inspectorContent(_ entry: ArtifactSpace.Entry) -> some View {
        let available = entry.isAvailable
        let typeText = ArtifactDisplay.typeLabel(kind: entry.kind, path: entry.path, title: entry.title) ?? "—"
        let sizeText = ArtifactDisplay.sizeText(entry.size) ?? "—"
        let pathText = abbreviatedPath(entry.path)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 11) {
                let tint = available
                    ? ArtifactDisplay.tint(kind: entry.kind, path: entry.path, title: entry.title)
                    : Color(nsColor: .systemRed)
                Image(systemName: ArtifactDisplay.iconSymbol(kind: entry.kind, path: entry.path))
                    .font(.system(size: 22))
                    .foregroundStyle(available ? tint : tint.opacity(0.75))
                    .frame(width: 44, height: 44)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: entry.title)
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("artifacts-inspector-title")
                    let subtitle = [typeText, entry.size.map { ArtifactDisplay.sizeText($0) ?? "" } ?? ""]
                        .filter { !$0.isEmpty && $0 != "—" }
                        .joined(separator: " · ")
                    if !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    statusPill(available: available)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, 12)

            VStack(spacing: 6) {
                Button {
                    open(entry)
                } label: {
                    Label {
                        Text(verbatim: deskLocalized("Открыть"))
                    } icon: {
                        Image(systemName: "arrow.up.forward.square")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!available)
                .accessibilityIdentifier("artifacts-inspector-open")
                Button {
                    reveal(entry)
                } label: {
                    Label {
                        Text(verbatim: deskLocalized("Показать в Finder"))
                    } icon: {
                        Image(systemName: "folder")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!available)
                .accessibilityIdentifier("artifacts-inspector-reveal")
            }
            .padding(.bottom, 14)

            if !available {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .systemRed))
                    Text(verbatim: deskLocalized("Файл не найден"))
                        .font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(
                    Color(nsColor: .systemRed).opacity(0.11),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color(nsColor: .systemRed).opacity(0.22), lineWidth: 0.5)
                )
                .padding(.bottom, 14)
            }

            inspectorSection("Сведения") {
                VStack(alignment: .leading, spacing: 5) {
                    keyValue("Тип", typeText)
                    keyValue("Размер", sizeText)
                    keyValue("Изменён", modifiedText(entry))
                    keyValue("Добавлен", addedText(entry))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: deskLocalized("Путь"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    Text(verbatim: pathText)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 9)
            }

            inspectorSection("Связи") {
                if entry.contexts.isEmpty {
                    Text(verbatim: deskLocalized("Не привязан"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(entry.contexts.enumerated()), id: \.offset) { index, context in
                            if index > 0 {
                                Divider()
                            }
                            contextRow(context)
                                .padding(.vertical, 5)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusPill(available: Bool) -> some View {
        let color = available ? Color(nsColor: .systemGreen) : Color(nsColor: .systemRed)
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(verbatim: deskLocalized(available ? "Доступен" : "Файл не найден"))
                .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func keyValue(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: deskLocalized(label))
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .frame(width: 74, alignment: .leading)
            Text(verbatim: value)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func contextRow(_ context: ArtifactSpace.Context) -> some View {
        let isTask = context.taskID != nil
        let icon = isTask ? "checklist" : (context.companyID != nil ? "building.2" : "folder")
        let main: String
        let sub: String?
        if let taskID = context.taskID {
            main = "\(deskLocalized("Задача")) \(taskID)"
            let title = context.taskTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            sub = title.isEmpty ? nil : title
        } else {
            let parts = [context.companyName, context.projectTitle].compactMap { value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            main = parts.isEmpty ? deskLocalized("Без названия") : parts.joined(separator: " · ")
            let node = context.nodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            sub = node.isEmpty ? nil : node
        }
        return HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 13, height: 13)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: main)
                    .font(.system(size: 11.5, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                if let sub {
                    Text(verbatim: sub)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func inspectorSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: deskLocalized(title))
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)
            content()
        }
        .padding(.top, 11)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    // MARK: - Данные строки

    private func contextText(for contexts: [ArtifactSpace.Context], scope: ArtifactScope) -> String {
        guard !contexts.isEmpty else { return deskLocalized("Не привязан") }
        let first: ArtifactSpace.Context
        if case .project = scope, let nodeContext = contexts.first(where: { $0.nodeTitle != nil }) {
            first = nodeContext
        } else {
            first = contexts[0]
        }
        var parts: [String] = []
        switch scope {
        case .project:
            if let node = first.nodeTitle, !node.isEmpty {
                parts.append(node)
            }
        case .company:
            if let project = first.projectTitle, !project.isEmpty { parts.append(project) }
            if let node = first.nodeTitle, !node.isEmpty { parts.append(node) }
        case .task:
            let title = first.taskTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !title.isEmpty {
                parts.append(title)
            } else if let id = first.taskID, !id.isEmpty {
                parts.append(id)
            }
        default:
            if let company = first.companyName, !company.isEmpty { parts.append(company) }
            if let project = first.projectTitle, !project.isEmpty { parts.append(project) }
            if let node = first.nodeTitle, !node.isEmpty { parts.append(node) }
            if let taskID = first.taskID {
                let task = [taskID, first.taskTitle ?? ""]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !task.isEmpty { parts.append("\(deskLocalized("Задача")) \(task)") }
            }
        }
        if contexts.count > 1 {
            parts.append("\(deskLocalized("ещё")) \(contexts.count - 1)")
        }
        return parts.joined(separator: " / ")
    }

    private func titleAndSub(_ snapshot: ArtifactSpace, visible: Int) -> (title: String, subtitle: String) {
        let total = entriesCount(in: scope, snapshot: snapshot)
        let countText = visible == total
            ? ArtifactsText.artifactCount(total)
            : "\(visible) \(deskLocalized("из")) \(total)"
        switch scope {
        case .all:
            return ("Все артефакты", "\(countText) · сначала новые")
        case .unlinked:
            return ("Без привязки", "\(countText) · нет связи с задачей или проектом")
        case .companies:
            return ("Компании", "\(countText) · все компании и проекты")
        case .unownedProjects:
            return ("Проекты без компании", "\(countText) · без заказчика")
        case .tasks:
            return ("Задачи", "\(countText) · привязаны к задачам")
        case .company(let id):
            let company = snapshot.companies.first { $0.id == id }
            let projects = company?.projects.count ?? 0
            let suffix = projects > 0
                ? " · \(projects) \(Plural.word(projects, one: "проект", few: "проекта", many: "проектов"))"
                : ""
            return (company?.name ?? "Компания", "Компания · \(countText)\(suffix)")
        case .project(let id):
            let project = snapshot.companies.flatMap(\.projects).first { $0.id == id }
                ?? snapshot.unownedProjects.first { $0.id == id }
            let companyName = project?.companyID.flatMap { companyID in
                snapshot.companies.first { $0.id == companyID }?.name
            }
            let sub = [companyName, countText].compactMap { $0 }.joined(separator: " · ")
            return (project?.title ?? "Проект", sub)
        case .task(let id):
            let task = snapshot.tasks.first { $0.id == id }
            let title = task.map { $0.title.isEmpty ? $0.id : "\($0.id) · \($0.title)" } ?? id
            return (title, "Задача · \(countText)")
        }
    }

    private func entriesCount(in scope: ArtifactScope, snapshot: ArtifactSpace) -> Int {
        switch scope {
        case .all:
            return snapshot.allCount
        case .unlinked:
            return snapshot.uncategorizedCount
        case .companies:
            return snapshot.companiesCount
        case .unownedProjects:
            return snapshot.unownedProjectsCount
        case .tasks:
            return snapshot.tasksCount
        case .company(let id):
            return snapshot.companies.first { $0.id == id }?.count ?? 0
        case .project(let id):
            return snapshot.companies.flatMap(\.projects).first { $0.id == id }?.count
                ?? snapshot.unownedProjects.first { $0.id == id }?.count ?? 0
        case .task(let id):
            return snapshot.tasks.first { $0.id == id }?.count ?? 0
        }
    }

    private struct EntryGroup: Identifiable {
        let id: String
        let title: String?
        let entries: [ArtifactSpace.Entry]
    }

    private func groups(for entries: [ArtifactSpace.Entry]) -> [EntryGroup] {
        guard usesDateGroups else {
            return entries.isEmpty ? [] : [EntryGroup(id: "all", title: nil, entries: entries)]
        }
        var result: [EntryGroup] = []
        var currentTitle: String?
        var currentEntries: [ArtifactSpace.Entry] = []
        for entry in entries {
            let label = dateLabel(entry)
            if currentTitle == label {
                currentEntries.append(entry)
            } else {
                if let currentTitle, !currentEntries.isEmpty {
                    result.append(EntryGroup(id: currentTitle, title: currentTitle, entries: currentEntries))
                }
                currentTitle = label
                currentEntries = [entry]
            }
        }
        if let currentTitle, !currentEntries.isEmpty {
            result.append(EntryGroup(id: currentTitle, title: currentTitle, entries: currentEntries))
        }
        return result
    }

    private var usesDateGroups: Bool {
        switch scope {
        case .all, .unlinked, .companies, .unownedProjects, .tasks:
            return true
        case .company, .project, .task:
            return false
        }
    }

    private func dateLabel(_ entry: ArtifactSpace.Entry) -> String {
        let stamp = entry.modified ?? entry.added
        guard stamp > 0 else { return deskLocalized("Ранее") }
        let date = Date(timeIntervalSince1970: stamp)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return deskLocalized("Сегодня") }
        if calendar.isDateInYesterday(date) { return deskLocalized("Вчера") }
        return deskLocalized("Ранее")
    }

    private func rowDateText(_ entry: ArtifactSpace.Entry) -> String {
        let stamp = entry.modified ?? (entry.added > 0 ? entry.added : nil)
        guard let stamp, stamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: stamp)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(AvedoDateText.time)
        }
        if calendar.isDateInYesterday(date) {
            return deskLocalized("Вчера")
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        return sameYear
            ? date.formatted(.dateTime.day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    private func modifiedText(_ entry: ArtifactSpace.Entry) -> String {
        let stamp = entry.modified ?? (entry.added > 0 ? entry.added : nil)
        guard let stamp, stamp > 0 else { return "—" }
        let date = Date(timeIntervalSince1970: stamp)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return String(format: deskLocalized("Сегодня, %@"), date.formatted(AvedoDateText.time))
        }
        if calendar.isDateInYesterday(date) {
            return deskLocalized("Вчера")
        }
        return date.formatted(AvedoDateText.dateTime)
    }

    private func addedText(_ entry: ArtifactSpace.Entry) -> String {
        guard entry.added > 0 else { return "—" }
        let date = Date(timeIntervalSince1970: entry.added)
        let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: Date())
        return sameYear
            ? date.formatted(.dateTime.day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    private func abbreviatedPath(_ path: String) -> String {
        guard !path.isEmpty else { return "—" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    // MARK: - Действия

    private func select(_ newScope: ArtifactScope) {
        scope = newScope
        selectedID = nil
        notice = nil
    }

    private func toggle(_ key: String) {
        if collapsed.contains(key) {
            collapsed.remove(key)
        } else {
            collapsed.insert(key)
        }
    }

    private func showMissing() {
        scope = .all
        availability = .missing
        typeFilter = .all
        query = ""
        selectedID = nil
        notice = nil
    }

    private func open(_ entry: ArtifactSpace.Entry) {
        notice = nil
        guard entry.isAvailable, let url = model.artifactsMap.resolve(id: entry.id) else {
            notice = "Не удалось открыть файл: \(entry.title)"
            return
        }
        if !ArtifactActions.open(url) {
            notice = "Не удалось открыть файл: \(entry.title)"
        }
    }

    private func reveal(_ entry: ArtifactSpace.Entry) {
        notice = nil
        guard entry.isAvailable, let url = model.artifactsMap.resolve(id: entry.id) else {
            notice = "Не удалось показать в Finder: \(entry.title)"
            return
        }
        if !ArtifactActions.revealInFinder(url) {
            notice = "Не удалось показать в Finder: \(entry.title)"
        }
    }

    // MARK: - Клавиатура

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        let snapshot = model.artifactSpace
        let entries = snapshot.entries(
            for: scope,
            query: query,
            type: typeFilter,
            availability: availability
        )
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "f" {
            searchFocused = true
            return true
        }
        if modifiers.isEmpty, event.keyCode == 53 {
            if searchFocused {
                searchFocused = false
                return true
            }
            return false
        }
        if modifiers.isEmpty, event.charactersIgnoringModifiers == "/" {
            searchFocused = true
            return true
        }
        guard modifiers.isEmpty else { return false }
        switch event.keyCode {
        case 125, 126:
            moveSelection(event.keyCode == 125 ? 1 : -1, entries: entries)
            return true
        case 36, 76:
            guard let id = selectedID,
                  let entry = entries.first(where: { $0.id == id }),
                  entry.isAvailable else {
                return false
            }
            open(entry)
            return true
        default:
            return false
        }
    }

    private func moveSelection(_ delta: Int, entries: [ArtifactSpace.Entry]) {
        guard !entries.isEmpty else { return }
        if let id = selectedID, let index = entries.firstIndex(where: { $0.id == id }) {
            let next = min(max(index + delta, 0), entries.count - 1)
            selectedID = entries[next].id
        } else {
            selectedID = delta >= 0 ? entries.first?.id : entries.last?.id
        }
    }
}

// MARK: - Строка списка

private struct ArtifactsEntryRow: View {
    let entry: ArtifactSpace.Entry
    let contextText: String
    let dateText: String
    let query: String
    let selected: Bool
    let accessibilityLabel: String
    let onSelect: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void
    @AvedoState private var hovering = false

    private var available: Bool { entry.isAvailable }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                iconTile
                VStack(alignment: .leading, spacing: 1) {
                    Text(highlighted(entry.title, query: query))
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityIdentifier("artifacts-row-title-\(entry.id)")
                    metaLine
                }
                Spacer(minLength: 4)
                Text(verbatim: dateText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(width: 48, alignment: .trailing)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if available { onOpen() }
            }
            .onTapGesture {
                onSelect()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityLabel)
            rowActions
        }
        .padding(.leading, 10)
        .padding(.trailing, 7)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .leading)
        .background(rowBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor).opacity(0.4))
                .frame(height: 0.5)
        }
        .overlay(alignment: .leading) {
            if selected {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: 3)
            }
        }
        .onHover { hovering = $0 }
    }

    private var rowBackground: Color {
        if selected { return Color.accentColor.opacity(0.13) }
        if hovering { return Color.primary.opacity(0.045) }
        return .clear
    }

    private var iconTile: some View {
        let tint = available
            ? ArtifactDisplay.tint(kind: entry.kind, path: entry.path, title: entry.title)
            : Color(nsColor: .systemRed)
        return Image(systemName: ArtifactDisplay.iconSymbol(kind: entry.kind, path: entry.path))
            .font(.system(size: 14))
            .foregroundStyle(available ? tint : tint.opacity(0.75))
            .frame(width: 24, height: 24)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    @ViewBuilder
    private var metaLine: some View {
        let typeMeta = ArtifactDisplay.metaText(
            kind: entry.kind,
            path: entry.path,
            title: entry.title,
            size: entry.size
        )
        if available {
            let meta = [typeMeta, contextText].filter { !$0.isEmpty }.joined(separator: " · ")
            Text(highlighted(meta, query: query))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        } else {
            let unlinked = deskLocalized("Не привязан")
            let contextPart = contextText == unlinked ? "" : contextText
            let rest = [typeMeta, contextPart].filter { !$0.isEmpty }.joined(separator: " · ")
            HStack(spacing: 3) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(nsColor: .systemRed))
                Text(verbatim: deskLocalized("Файл не найден"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .accessibilityIdentifier("artifacts-missing-\(entry.id)")
                if !rest.isEmpty {
                    Text(verbatim: "·")
                        .foregroundStyle(.tertiary)
                    Text(highlighted(rest, query: query))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 10.5))
            .lineLimit(1)
            .truncationMode(.tail)
        }
    }

    private var rowActions: some View {
        HStack(spacing: 1) {
            rowButton(
                "arrow.up.forward.square",
                label: "Открыть",
                identifier: "artifacts-row-open-\(entry.id)",
                action: onOpen
            )
            rowButton(
                "folder",
                label: "Показать в Finder",
                identifier: "artifacts-row-reveal-\(entry.id)",
                action: onReveal
            )
        }
        .opacity(hovering || selected ? 1 : 0.62)
    }

    private func rowButton(
        _ symbol: String,
        label: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
        .disabled(!available)
        .opacity(available ? 1 : 0.28)
        .help(available ? deskLocalized(label) : deskLocalized("Файл не найден"))
        .accessibilityLabel(deskLocalized(label))
        .accessibilityIdentifier(identifier)
    }

    private func highlighted(_ text: String, query: String) -> AttributedString {
        var result = AttributedString(text)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return result }
        let tokens = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
        for token in tokens {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let range = text.range(
                    of: token,
                    options: [.caseInsensitive, .diacriticInsensitive],
                    range: searchStart..<text.endIndex
                  ) {
                if let attributedRange = Range(range, in: result) {
                    result[attributedRange].backgroundColor = Color.yellow.opacity(0.35)
                }
                searchStart = range.upperBound
            }
        }
        return result
    }
}

// MARK: - Строка дерева

private struct ArtifactsTreeRow: View {
    let title: String
    let icon: String
    let depth: Int
    let count: Int
    let selected: Bool
    let hasChildren: Bool
    let expanded: Bool
    let onToggle: () -> Void
    let onSelect: () -> Void
    let identifier: String
    @AvedoState private var hovering = false

    var body: some View {
        HStack(spacing: 3) {
            if hasChildren {
                Button(action: onToggle) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 14, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Свернуть" : "Развернуть")
                .accessibilityIdentifier("\(identifier)-toggle")
            } else {
                Color.clear
                    .frame(width: 14, height: 24)
            }
            Button(action: onSelect) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 12.5))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        .frame(width: 15)
                    Text(title)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(title)
                    Spacer(minLength: 2)
                    Text("\(count)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(selected ? Color.accentColor : Color(nsColor: .tertiaryLabelColor))
                }
                .padding(.trailing, 5)
                .frame(height: 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(count)")
            .accessibilityIdentifier(identifier)
        }
        .padding(.leading, 5 + CGFloat(depth) * 12)
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if selected { return Color.accentColor.opacity(0.13) }
        if hovering { return Color.primary.opacity(0.05) }
        return .clear
    }
}
