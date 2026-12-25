import Foundation

/// Отложенное автосохранение формы: взводит таймер на `delay` после последнего
/// изменения, пишет только допустимый черновик и умеет досохранить его при
/// закрытии. Само по себе ничего не сохраняет: форма передаёт проверку и запись,
/// чтобы недописанный ввод не затирал сохранённое.
@MainActor
public final class DeskAutosave {
    public typealias Check = @MainActor () -> Bool
    public typealias Write = @MainActor () -> Void

    public let delay: Duration
    private var task: Task<Void, Never>?

    public init(delay: Duration = .milliseconds(600)) {
        self.delay = delay
    }

    /// Есть ли отложенная запись.
    public var isScheduled: Bool { task != nil }

    /// Взводит таймер заново: через задержку вызовет `write`, если `check`
    /// к этому моменту вернёт `true`. Предыдущий таймер отменяется.
    public func schedule(check: @escaping Check, write: @escaping Write) {
        task?.cancel()
        task = Task { @MainActor in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            task = nil
            if check() { write() }
        }
    }

    /// Отменяет таймер и сразу пишет допустимый черновик — для закрытия формы.
    public func flush(check: Check, write: Write) {
        task?.cancel()
        task = nil
        if check() { write() }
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
}
