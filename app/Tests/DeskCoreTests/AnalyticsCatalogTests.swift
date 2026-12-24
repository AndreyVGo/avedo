import Foundation
import Testing
@testable import DeskCore

struct AnalyticsCatalogTests {
    @Test func catalogHasFiveSourcesWithUniqueFields() {
        let sources = AnalyticsCatalog.sources()
        #expect(sources.map(\.id) == [
            AnalyticsSourceID.tasks,
            AnalyticsSourceID.projects,
            AnalyticsSourceID.companies,
            AnalyticsSourceID.people,
            AnalyticsSourceID.artifacts,
        ])
        #expect(AnalyticsCatalog.validationProblems().isEmpty)
        for source in sources {
            #expect(!source.title.isEmpty)
            let ids = source.fields.map(\.id)
            #expect(Set(ids).count == ids.count)
            for field in source.fields {
                #expect(!field.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(AnalyticsCatalog.isValidID(field.id))
                #expect(AnalyticsFieldFormat.allCases.contains(field.format))
            }
        }
    }

    @Test func tasksSourceDescribesExistingFields() {
        let tasks = AnalyticsCatalog.source(AnalyticsSourceID.tasks)
        #expect(tasks != nil)
        #expect(tasks?.field("column")?.type == .choice)
        #expect(tasks?.field("column")?.options.map(\.value) == ["new", "back", "work", "wait", "done"])
        #expect(tasks?.field("quadrant")?.options.map(\.value) == ["1", "2", "3", "4"])
        #expect(tasks?.field("comments")?.type == .number)
        #expect(tasks?.field("closed")?.type == .date)
        #expect(tasks?.field("branches")?.type == .multiReference)
        #expect(tasks?.field("artifacts")?.type == .multiReference)
        for id in ["id", "title", "column", "quadrant", "who", "comments", "description", "closed", "branches", "letters", "notes", "artifacts"] {
            #expect(tasks?.field(id) != nil, "нет поля \(id)")
        }
    }

    @Test func projectCompanyAndPersonFieldsExist() {
        let projects = AnalyticsCatalog.source(AnalyticsSourceID.projects)
        #expect(projects?.field("kind")?.options.map(\.value) == ContractNodeKind.allCases.map(\.rawValue))
        #expect(projects?.field("participants")?.type == .multiReference)
        #expect(projects?.field("customers")?.type == .multiReference)
        #expect(projects?.field("documents")?.type == .number)
        #expect(projects?.field("epics")?.type == .number)

        let companies = AnalyticsCatalog.source(AnalyticsSourceID.companies)
        #expect(companies?.field("kind")?.options.map(\.value) == CompanyKind.allCases.map(\.rawValue))
        #expect(companies?.field("peopleCount")?.type == .number)

        let people = AnalyticsCatalog.source(AnalyticsSourceID.people)
        #expect(people?.field("kind")?.options.map(\.value) == PersonKind.allCases.map(\.rawValue))
        #expect(people?.field("company")?.type == .reference)
    }

    @Test func artifactFieldsUseFormattingMetadata() {
        let artifacts = AnalyticsCatalog.source(AnalyticsSourceID.artifacts)
        let size = artifacts?.field("size")
        #expect(size?.type == .number)
        #expect(size?.format == .bytes)
        #expect(artifacts?.field("added")?.type == .date)
        #expect(artifacts?.field("modified")?.type == .date)
    }

    @Test func dynamicTaskFieldsMapEveryCustomKind() {
        let fields = [
            TaskFieldDefinition(id: "F-t", title: "Текст", kind: .text),
            TaskFieldDefinition(id: "F-lt", title: "Длинный", kind: .longText),
            TaskFieldDefinition(id: "F-n", title: "Число", kind: .number),
            TaskFieldDefinition(id: "F-d", title: "Дата", kind: .date),
            TaskFieldDefinition(id: "F-c", title: "Выбор", kind: .choice, options: ["Да", "Нет", "Да"]),
            TaskFieldDefinition(id: "F-b", title: "Флажок", kind: .checkbox),
            TaskFieldDefinition(id: "F-u", title: "Ссылка", kind: .link),
            TaskFieldDefinition(id: "F-e", title: "Почта", kind: .email),
            TaskFieldDefinition(id: "F-p", title: "Телефон", kind: .phone),
        ]

        let descriptors = fields.compactMap { AnalyticsCatalog.taskFieldDescriptor($0) }
        #expect(descriptors.count == fields.count)
        #expect(AnalyticsCatalog.validationProblems(taskFields: fields).isEmpty)

        let map = Dictionary(uniqueKeysWithValues: descriptors.map { ($0.id, $0) })
        #expect(map["custom.F-t"]?.type == .text)
        #expect(map["custom.F-lt"]?.type == .text)
        #expect(map["custom.F-n"]?.type == .number)
        #expect(map["custom.F-d"]?.type == .date)
        #expect(map["custom.F-c"]?.type == .choice)
        #expect(map["custom.F-c"]?.options.map(\.value) == ["Да", "Нет"])
        #expect(map["custom.F-b"]?.type == .bool)
        #expect(map["custom.F-u"]?.type == .text)
        #expect(map["custom.F-e"]?.type == .text)
        #expect(map["custom.F-p"]?.type == .text)
        #expect(map["custom.F-c"]?.title == "Выбор")
    }

    @Test func dynamicFieldsDoNotCollideWithBuiltIns() {
        let fields = [
            TaskFieldDefinition(id: "title", title: "Своё название", kind: .text),
            TaskFieldDefinition(id: "closed", title: "Своя дата", kind: .date),
        ]
        let tasks = AnalyticsCatalog.source(AnalyticsSourceID.tasks, taskFields: fields)
        #expect(tasks?.field("title")?.title == "Название")
        #expect(tasks?.field("custom.title")?.title == "Своё название")
        #expect(tasks?.field("closed")?.type == .date)
        #expect(tasks?.field("custom.closed")?.type == .date)
        #expect(AnalyticsCatalog.validationProblems(taskFields: fields).isEmpty)
    }

    @Test func incompleteCustomFieldsAreSkippedAndReported() {
        #expect(AnalyticsCatalog.taskFieldDescriptor(
            TaskFieldDefinition(id: "  ", title: "Пусто", kind: .text)
        ) == nil)
        #expect(AnalyticsCatalog.taskFieldDescriptor(
            TaskFieldDefinition(id: "F-1", title: "   ", kind: .text)
        ) == nil)

        let problems = AnalyticsCatalog.validationProblems(taskFields: [
            TaskFieldDefinition(id: "F-1", title: "Без вариантов", kind: .choice, options: []),
            TaskFieldDefinition(id: "F-1", title: "Дубль", kind: .text),
        ])
        #expect(problems.contains { $0.contains("Нет вариантов выбора") })
        #expect(problems.contains { $0.contains("Повтор пользовательского поля") })
    }

    @Test func unknownSourceAndFieldAreSafe() {
        #expect(AnalyticsCatalog.source("payments") == nil)
        #expect(AnalyticsCatalog.fields(for: "payments").isEmpty)
        #expect(AnalyticsCatalog.field("nope", in: AnalyticsSourceID.tasks) == nil)
        #expect(AnalyticsCatalog.fieldMap(for: "payments").isEmpty)
    }

    @Test func fieldMapMatchesFieldList() {
        let fields = AnalyticsCatalog.fields(for: AnalyticsSourceID.tasks)
        let map = AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.tasks)
        #expect(map.count == fields.count)
        #expect(map["title"]?.id == "title")
    }
}
