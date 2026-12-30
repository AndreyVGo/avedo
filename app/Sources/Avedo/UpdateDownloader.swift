import Foundation

/// Загрузка архива обновления в файл во временном каталоге.
///
/// Sparkle не отдаёт скачанный архив после перезапуска, а его установка до
/// нажатия кнопки недопустима. Avedo скачивает архив сам, показывает прогресс
/// и сохраняет файл; установку затем выполняет Sparkle по локальной ленте.
final class UpdateDownloader: NSObject, URLSessionDownloadDelegate {
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var progressHandler: ((Int64, Int64) -> Void)?
    private var completionHandler: ((Result<URL, Error>) -> Void)?
    private var finished = false

    func start(
        url: URL,
        progress: @escaping (Int64, Int64) -> Void,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        cancel()
        finished = false
        progressHandler = progress
        completionHandler = completion
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 60 * 60
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
        self.session = session
        let task = session.downloadTask(with: url)
        self.task = task
        task.resume()
    }

    func cancel() {
        finished = true
        progressHandler = nil
        completionHandler = nil
        task?.cancel()
        task = nil
        session?.invalidateAndCancel()
        session = nil
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard !finished else { return }
        progressHandler?(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard !finished else { return }
        if let response = downloadTask.response as? HTTPURLResponse, response.statusCode != 200 {
            finish(.failure(URLError(.badServerResponse)))
            return
        }
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-update-\(UUID().uuidString).zip")
        do {
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: location, to: target)
            finish(.success(target))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard !finished else { return }
        if let error {
            finish(.failure(error))
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        let completion = completionHandler
        progressHandler = nil
        completionHandler = nil
        task = nil
        session?.finishTasksAndInvalidate()
        session = nil
        completion?(result)
    }
}
