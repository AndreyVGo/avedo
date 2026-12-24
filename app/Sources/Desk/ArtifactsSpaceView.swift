import AppKit
import DeskCore
import SwiftUI

/// Раздел «Артефакты»: дерево областей слева и плоский список справа.
/// Связи только производные — по компаниям, проектам и задачам.
struct ArtifactsSpaceView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var scope: ArtifactScope = .all
    @DeskState private var query = ""
    @DeskState private var typeFilter: ArtifactTypeFilter = .all
    @DeskState private var collapsed: Set<String> = []
    @DeskState private var selectedID: String?
    @DeskState private var notice: String?

    var body: some View {
        let snapshot = model.artifactSpace
        Group {
            if snapshot.entries.isEmpty {
                DeskPlaceholder(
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
                    HStack(alignment: .top, spacing: 0) {
                        treePane(snapshot)
                            .frame(width: 208)
                        Divider()
                        detailPane(snapshot)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            model.loadArtifactsMapIfNeeded()
        }
        .onChange(of: query) { _ in
            notice = nil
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

    // MARK: - Дерево областей

    private func treePane(_ snapshot: ArtifactSpace) -> some View {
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
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("artifacts-tree")
    }

    // MARK: - Плоский список

    private func detailPane(_ snapshot: ArtifactSpace) -> some View {
        let entries = snapshot.entries(for: scope, query: query, type: typeFilter)
        let titleSub = titleAndSub(snapshot, visible: entries.count)
        return VStack(alignment: .leading, spacing: 0) {
            topbar
            VStack(alignment: .leading, spacing: 3) {
                Text(titleSub.title)
                    .font(.system(size: 19, weight: .bold))
                    .lineLimit(1)
                    .accessibilityIdentifier("artifacts-title")
                Text(titleSub.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("artifacts-subtitle")
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 6)
            if entries.isEmpty {
                let isFiltered = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || typeFilter != .all
                DeskPlaceholder(
                    title: isFiltered ? "Ничего не найдено" : "В этой области пока нет артефактов",
                    systemImage: isFiltered ? "magnifyingglass" : "paperclip",
                    message: isFiltered ? "Измените запрос или фильтр типа." : "Выберите другую область слева."
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier(isFiltered ? "artifacts-list-empty" : "artifacts-area-empty")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups(for: entries)) { group in
                            if let title = group.title {
                                Text(title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .textCase(.uppercase)
                                    .padding(.horizontal, 8)
                                    .padding(.top, 12)
                                    .padding(.bottom, 4)
                            }
                            ForEach(group.entries) { entry in
                                artifactRow(entry, snapshot: snapshot)
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("artifacts-list")
            }
        }
    }

    private var topbar: some View {
        HStack(spacing: 8) {
            searchField
            typeMenu
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Поиск по названию, компании или проекту", text: $query)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("artifacts-search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Очистить поиск")
                .accessibilityIdentifier("artifacts-search-clear")
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 28)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
    }

    private var typeMenu: some View {
        Menu {
            ForEach(ArtifactTypeFilter.allCases) { filter in
                Button {
                    typeFilter = filter
                    notice = nil
                } label: {
                    if typeFilter == filter {
                        Label(filter.title, systemImage: "checkmark")
                    } else {
                        Text(filter.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("Тип: \(typeFilter.title)")
                    .font(.system(size: 12))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Фильтр по типу файла")
        .accessibilityLabel("Фильтр по типу")
        .accessibilityIdentifier("artifacts-type-filter")
    }

    private func artifactRow(_ entry: ArtifactSpace.Entry, snapshot: ArtifactSpace) -> some View {
        let record = model.artifactsMap.entries[entry.id]
        let available = entry.isAvailable
        let contexts = snapshot.contexts(for: entry, in: scope)
        let typeText = available ? ArtifactDisplay.metaText(record: record) : ""
        let contextText = contextText(for: contexts, scope: scope)
        let meta = [typeText, contextText].filter { !$0.isEmpty }.joined(separator: " · ")
        let isSelected = selectedID == entry.id
        let label = available
            ? (meta.isEmpty ? entry.title : "\(entry.title), \(meta)")
            : "\(entry.title), файл не найден"
        return HStack(spacing: 9) {
            Image(systemName: ArtifactDisplay.iconSymbol(kind: record?.kind ?? entry.kind, path: record?.path ?? entry.path))
                .font(.system(size: 15))
                .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color(nsColor: .labelColor))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("artifacts-row-title-\(entry.id)")
                if available {
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.white.opacity(0.82) : Color.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                } else {
                    Text("Файл не найден")
                        .font(.caption)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.red)
                        .accessibilityIdentifier("artifacts-missing-\(entry.id)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(
            isSelected ? Color(nsColor: .selectedContentBackgroundColor) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if available { open(entry) }
        }
        .onTapGesture {
            selectedID = entry.id
        }
        .contextMenu {
            if available {
                Button("Открыть") { open(entry) }
                Button("Показать в Finder") { reveal(entry) }
            } else {
                Button("Файл не найден") {}
                    .disabled(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityAction(named: Text("Открыть")) {
            if available { open(entry) }
        }
        .accessibilityAction(named: Text("Показать в Finder")) {
            if available { reveal(entry) }
        }
        .accessibilityIdentifier("artifacts-row-\(entry.id)")
    }

    // MARK: - Данные строки

    private func contextText(for contexts: [ArtifactSpace.Context], scope: ArtifactScope) -> String {
        guard !contexts.isEmpty else { return "Не привязан" }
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
                if !task.isEmpty { parts.append("Задача \(task)") }
            }
        }
        if contexts.count > 1 {
            parts.append("ещё \(contexts.count - 1)")
        }
        return parts.joined(separator: " / ")
    }

    private func titleAndSub(_ snapshot: ArtifactSpace, visible: Int) -> (title: String, subtitle: String) {
        let total = entriesCount(in: scope, snapshot: snapshot)
        let countText = visible == total
            ? "\(total) \(Plural.word(total, one: "артефакт", few: "артефакта", many: "артефактов"))"
            : "\(visible) из \(total)"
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
        guard stamp > 0 else { return "Ранее" }
        let date = Date(timeIntervalSince1970: stamp)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Сегодня" }
        if calendar.isDateInYesterday(date) { return "Вчера" }
        return deskLocalized("Ранее")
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

    private func open(_ entry: ArtifactSpace.Entry) {
        notice = nil
        guard let url = model.artifactsMap.resolve(id: entry.id) else {
            notice = "Не удалось открыть файл: \(entry.title)"
            return
        }
        if !ArtifactActions.open(url) {
            notice = "Не удалось открыть файл: \(entry.title)"
        }
    }

    private func reveal(_ entry: ArtifactSpace.Entry) {
        notice = nil
        guard let url = model.artifactsMap.resolve(id: entry.id) else {
            notice = "Не удалось показать в Finder: \(entry.title)"
            return
        }
        if !ArtifactActions.revealInFinder(url) {
            notice = "Не удалось показать в Finder: \(entry.title)"
        }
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
    @DeskState private var hovering = false

    var body: some View {
        HStack(spacing: 3) {
            if hasChildren {
                Button(action: onToggle) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(selected ? Color.white.opacity(0.9) : Color.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 14, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Свернуть" : "Развернуть")
                .accessibilityIdentifier("\(identifier)-toggle")
            } else {
                Color.clear
                    .frame(width: 14, height: 26)
            }
            Button(action: onSelect) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 13))
                        .foregroundStyle(selected ? Color.white.opacity(0.9) : Color.secondary)
                        .frame(width: 15)
                    Text(title)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.white : Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(title)
                    Spacer(minLength: 2)
                    Text("\(count)")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                }
                .padding(.trailing, 5)
                .frame(height: 26)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(background, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(count)")
            .accessibilityIdentifier(identifier)
        }
        .padding(.leading, CGFloat(depth) * 12)
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if selected { return Color(nsColor: .selectedContentBackgroundColor) }
        if hovering { return Color(nsColor: .labelColor).opacity(0.07) }
        return .clear
    }
}
