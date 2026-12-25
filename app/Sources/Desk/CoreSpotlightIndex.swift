import AppKit
@preconcurrency import CoreSpotlight
import DeskCore
import Foundation
import UniformTypeIdentifiers

/// Тонкий адаптер системного индекса. Сеть не используется; все ошибки
/// возвращаются вызывающему и не роняют приложение.
@MainActor
final class CoreSpotlightIndex: SpotlightIndexing {
    nonisolated private static let batchSize = 100

    private let index: CSSearchableIndex

    init(index: CSSearchableIndex? = nil) {
        self.index = index ?? CSSearchableIndex(name: "com.avedo.mac.items")
    }

    var isAvailable: Bool { CSSearchableIndex.isIndexingAvailable() }

    func index(_ items: [SpotlightItem]) async -> Error? {
        guard !items.isEmpty else { return nil }
        let objects = items.map(Self.searchableItem)
        return await withCheckedContinuation { continuation in
            Self.indexItems(objects, in: index) { error in
                continuation.resume(returning: error)
            }
        }
    }

    func delete(identifiers: [String]) async -> Error? {
        guard !identifiers.isEmpty else { return nil }
        return await withCheckedContinuation { continuation in
            Self.deleteIdentifiers(identifiers, in: index) { error in
                continuation.resume(returning: error)
            }
        }
    }

    func deleteDomain() async -> Error? {
        await withCheckedContinuation { continuation in
            index.deleteSearchableItems(
                withDomainIdentifiers: [SpotlightIndexPlan.domainIdentifier]
            ) { error in
                continuation.resume(returning: error)
            }
        }
    }

    // MARK: - Пакеты

    nonisolated private static func indexItems(
        _ objects: [CSSearchableItem],
        in index: CSSearchableIndex,
        completion: @escaping (Error?) -> Void
    ) {
        guard !objects.isEmpty else {
            completion(nil)
            return
        }
        let batch = Array(objects.prefix(batchSize))
        let rest = Array(objects.dropFirst(batchSize))
        index.indexSearchableItems(batch) { error in
            if let error {
                completion(error)
                return
            }
            indexItems(rest, in: index, completion: completion)
        }
    }

    nonisolated private static func deleteIdentifiers(
        _ identifiers: [String],
        in index: CSSearchableIndex,
        completion: @escaping (Error?) -> Void
    ) {
        guard !identifiers.isEmpty else {
            completion(nil)
            return
        }
        let batch = Array(identifiers.prefix(batchSize))
        let rest = Array(identifiers.dropFirst(batchSize))
        index.deleteSearchableItems(withIdentifiers: batch) { error in
            if let error {
                completion(error)
                return
            }
            deleteIdentifiers(rest, in: index, completion: completion)
        }
    }

    // MARK: - Элемент

    nonisolated private static func searchableItem(_ item: SpotlightItem) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: contentType(for: item.kind))
        attributes.title = item.title
        attributes.contentDescription = item.summary.isEmpty ? nil : item.summary
        attributes.identifier = item.id
        attributes.kind = item.kind.title
        return CSSearchableItem(
            uniqueIdentifier: item.id,
            domainIdentifier: SpotlightIndexPlan.domainIdentifier,
            attributeSet: attributes
        )
    }

    nonisolated private static func contentType(for kind: SpotlightItemKind) -> UTType {
        switch kind {
        case .mail: .emailMessage
        case .task, .note: .text
        }
    }
}

/// Открывает элементы Avedo из системного Spotlight и ставит ссылку в
/// очередь, если приложение запущено ещё до готовности модели.
@MainActor
final class SpotlightDeepLinkRouter {
    private weak var model: DeskModel?
    private let queue = SpotlightDeepLinkQueue()

    func attach(model: DeskModel) {
        self.model = model
        for target in queue.takeAll() {
            deliver(target)
        }
    }

    @discardableResult
    func handle(_ activity: NSUserActivity) -> Bool {
        guard activity.activityType == CSSearchableItemActionType else { return false }
        let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
        return handle(identifier: identifier)
    }

    @discardableResult
    func handle(identifier: String?) -> Bool {
        guard let target = SpotlightDeepLink.parse(identifier) else {
            NSLog("Avedo Spotlight: неизвестная ссылка")
            return true
        }
        activateMainWindow()
        guard model != nil else {
            queue.enqueue(target)
            return true
        }
        deliver(target)
        return true
    }

    private func deliver(_ target: SpotlightDeepLinkTarget) {
        guard let model else {
            queue.enqueue(target)
            return
        }
        Task { @MainActor in
            if await model.openSpotlightTarget(target) {
                return
            }
            presentMissing()
        }
    }

    func activateMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        let windows = NSApp.windows.filter { $0.canBecomeMain && !($0 is NSPanel) }
        if let window = NSApp.mainWindow ?? windows.first {
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func presentMissing() {
        let alert = NSAlert()
        alert.messageText = "Spotlight"
        alert.informativeText = deskLocalized("Элемент не найден.")
        alert.addButton(withTitle: deskLocalized("ОК"))
        alert.runModal()
    }
}
