import Combine
import Foundation

/// Состояние автосохранения формы. Форма показывает его коротко рядом с
/// кнопкой закрытия, а причину недопустимого черновика — той же строкой.
public enum AvedoAutosaveState: Equatable, Sendable {
    /// Форму открыли, но менять ещё не начали.
    case idle
    /// Есть допустимые изменения, запись ждёт задержку.
    case pending
    /// Последнее допустимое состояние записано.
    case saved
    /// Черновик недопустим: запись не идёт, сохранённое не меняется.
    case invalid(String)
    /// Запись не удалась: сохранённое не меняется.
    case failed(String)

    /// Причина, которую стоит показать рядом со статусом.
    public var reason: String? {
        switch self {
        case .invalid(let reason), .failed(let reason):
            reason.isEmpty ? nil : reason
        default:
            nil
        }
    }

    public var isPending: Bool {
        if case .pending = self { return true }
        return false
    }

    public var isInvalid: Bool {
        if case .invalid = self { return true }
        return false
    }
}

/// Результат записи черновика. `undo` возвращает `true`, если форма
/// действительно вернула предыдущее состояние; форма решает, как откатить
/// собственные поля.
public struct AvedoAutosaveOutcome {
    public typealias Undo = @MainActor () -> Bool

    public let succeeded: Bool
    public let undo: Undo?
    public let failureReason: String?

    public init(succeeded: Bool, undo: Undo? = nil, failureReason: String? = nil) {
        self.succeeded = succeeded
        self.undo = undo
        self.failureReason = failureReason
    }

    public static func saved(undo: Undo? = nil) -> AvedoAutosaveOutcome {
        AvedoAutosaveOutcome(succeeded: true, undo: undo)
    }

    public static func failed(_ reason: String = "") -> AvedoAutosaveOutcome {
        AvedoAutosaveOutcome(succeeded: false, failureReason: reason)
    }
}

/// Один шаг отмены автосохранения формы: возвращает прежнее значение, только
/// если модель всё ещё содержит ровно то, что записала форма. Так отмена не
/// затирает чужие изменения, сделанные вне формы.
public struct AvedoAutosaveSnapshot<Value> {
    public let before: Value
    public let after: Value
    private let equals: (Value, Value) -> Bool

    public init(before: Value, after: Value, equals: @escaping (Value, Value) -> Bool) {
        self.before = before
        self.after = after
        self.equals = equals
    }

    /// Возвращает `before` через `restore`, если текущее значение всё ещё равно
    /// записанному. Возвращает `false`, если откатывать нечего или значение
    /// уже изменилось.
    @discardableResult
    public func undo(current: Value?, restore: (Value) -> Void) -> Bool {
        guard let current, equals(current, after) else { return false }
        restore(before)
        return true
    }
}

public extension AvedoAutosaveSnapshot where Value: Equatable {
    init(before: Value, after: Value) {
        self.init(before: before, after: after, equals: { $0 == $1 })
    }
}

/// Отложенное автосохранение формы: взводит таймер на `delay` после последнего
/// изменения, пишет только допустимый черновик, показывает короткий статус и
/// умеет один шаг отмены. Само по себе ничего не сохраняет: форма передаёт
/// проверку и запись, чтобы недописанный ввод не затирал сохранённое.
@MainActor
public final class AvedoAutosave: ObservableObject {
    public typealias Check = @MainActor () -> Bool
    public typealias Write = @MainActor () -> Void
    /// `nil` — черновик допустим; строка — причина отказа для показа в форме.
    public typealias Validation = @MainActor () -> String?
    public typealias NeedsSave = @MainActor () -> Bool
    public typealias Save = @MainActor () -> AvedoAutosaveOutcome

    public let delay: Duration

    @Published public private(set) var state: AvedoAutosaveState = .idle
    @Published public private(set) var canUndo = false

    private(set) var task: Task<Void, Never>?
    private var undoAction: AvedoAutosaveOutcome.Undo?

    public init(delay: Duration = .milliseconds(600)) {
        self.delay = delay
    }

    /// Есть ли отложенная запись.
    public var isScheduled: Bool { task != nil }

    /// Взводит таймер заново. Недопустимый черновик сразу показывает причину и
    /// ничего не пишет; допустимый без изменений отмечается как сохранённый.
    public func schedule(
        validation: @escaping Validation,
        needsSave: @escaping NeedsSave,
        save: @escaping Save
    ) {
        task?.cancel()
        task = nil
        if let reason = validation() {
            state = .invalid(reason)
            return
        }
        guard needsSave() else {
            if case .idle = state {} else { state = .saved }
            return
        }
        state = .pending
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self.task = nil
            self.perform(validation: validation, needsSave: needsSave, save: save)
        }
    }

    /// Отменяет таймер и сразу пишет допустимый черновик — для закрытия формы.
    /// Возвращает `false`, если черновик недопустим или запись не удалась:
    /// форма в этом случае не закрывается.
    @discardableResult
    public func flush(
        validation: Validation,
        needsSave: NeedsSave,
        save: Save
    ) -> Bool {
        task?.cancel()
        task = nil
        if let reason = validation() {
            state = .invalid(reason)
            return false
        }
        guard needsSave() else {
            if case .idle = state {} else { state = .saved }
            return true
        }
        return perform(validation: validation, needsSave: { true }, save: save)
    }

    /// Откатывает последнее автосохранение формы к предыдущему состоянию.
    /// Возвращает `false`, если откатывать нечего или модель уже изменилась.
    @discardableResult
    public func undo(failureReason: String = "") -> Bool {
        task?.cancel()
        task = nil
        guard let action = undoAction else { return false }
        undoAction = nil
        canUndo = false
        if action() {
            state = .saved
            return true
        }
        state = .failed(failureReason)
        return false
    }

    /// Разрывает удержание состояния формы после закрытия.
    public func clearUndo() {
        undoAction = nil
        canUndo = false
    }

    /// Отменяет отложенную запись без сохранения.
    public func cancel() {
        task?.cancel()
        task = nil
    }

    /// Ждёт отложенную запись: для тестов и последовательных форм.
    public func waitForScheduled() async {
        await task?.value
    }

    // MARK: - Совместимый API без статуса

    /// Старый вариант без статуса: пишет, когда `check` вернёт `true`.
    public func schedule(check: @escaping Check, write: @escaping Write) {
        schedule(
            validation: { check() ? nil : "" },
            needsSave: { true },
            save: { write(); return .saved() }
        )
    }

    /// Старый вариант досохранения при закрытии.
    public func flush(check: Check, write: Write) {
        flush(
            validation: { check() ? nil : "" },
            needsSave: { true },
            save: { write(); return .saved() }
        )
    }

    // MARK: - Запись

    @discardableResult
    private func perform(
        validation: Validation,
        needsSave: NeedsSave,
        save: Save
    ) -> Bool {
        if let reason = validation() {
            state = .invalid(reason)
            return false
        }
        guard needsSave() else {
            state = .saved
            return true
        }
        let outcome = save()
        guard outcome.succeeded else {
            state = .failed(outcome.failureReason ?? "")
            undoAction = nil
            canUndo = false
            return false
        }
        state = .saved
        undoAction = outcome.undo
        canUndo = undoAction != nil
        return true
    }
}
