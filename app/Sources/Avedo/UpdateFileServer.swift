import Foundation
import Network

/// Короткоживущий локальный HTTP-сервер для установки скачанного архива.
///
/// Сервер слушает только 127.0.0.1 и отдаёт два файла по случайному пути:
/// ленту appcast и уже скачанный ZIP. Запускается только на время установки,
/// чтобы Sparkle проверил EdDSA-подпись и поставил ту же самую версию без
/// повторной загрузки из сети.
final class UpdateFileServer {
    struct File {
        let data: Data
        let contentType: String
    }

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var files: [String: File] = [:]
    private var completedStart = false

    func start(completion: @escaping (Result<UInt16, Error>) -> Void) {
        stop()
        completedStart = false
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            completion(.failure(error))
            return
        }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self else { return }
            switch state {
            case .ready:
                guard !self.completedStart else { return }
                self.completedStart = true
                if let port = listener?.port?.rawValue {
                    completion(.success(port))
                } else {
                    completion(.failure(UpdateFileServerError.noPort))
                }
            case .failed(let error), .waiting(let error):
                guard !self.completedStart else { return }
                self.completedStart = true
                completion(.failure(error))
            case .cancelled:
                guard !self.completedStart else { return }
                self.completedStart = true
                completion(.failure(UpdateFileServerError.noPort))
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: .main)
    }

    /// Файлы задаются после запуска: в appcast уже известен фактический порт.
    func serve(_ files: [String: File]) {
        self.files = files
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for connection in connections.values {
            connection.cancel()
        }
        connections.removeAll()
        files.removeAll()
    }

    private func accept(_ connection: NWConnection) {
        connections[ObjectIdentifier(connection)] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .failed, .cancelled:
                self.connections.removeValue(forKey: ObjectIdentifier(connection))
            default:
                break
            }
        }
        connection.start(queue: .main)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self, weak connection] data, _, isComplete, error in
            guard let self, let connection else { return }
            var buffer = buffer
            if let data {
                buffer.append(data)
            }
            if let range = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(data: buffer[..<range.lowerBound], encoding: .utf8) ?? ""
                self.respond(to: header, on: connection)
            } else if buffer.count > 64 * 1024 || isComplete || error != nil {
                self.close(connection)
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private func respond(to header: String, on connection: NWConnection) {
        let firstLine = header.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            close(connection)
            return
        }
        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1])
        let absolutePath = URL(string: rawPath).flatMap { $0.scheme == nil ? nil : $0.path }
        let pathSource = absolutePath ?? rawPath
        let path = pathSource.split(separator: "?", maxSplits: 1).first.map(String.init) ?? pathSource
        guard method == "GET" || method == "HEAD", let file = files[path] else {
            send(
                status: "404 Not Found",
                body: Data(),
                contentType: "text/plain; charset=utf-8",
                headOnly: method == "HEAD",
                on: connection
            )
            return
        }
        send(
            status: "200 OK",
            body: file.data,
            contentType: file.contentType,
            headOnly: method == "HEAD",
            on: connection
        )
    }

    private func send(
        status: String,
        body: Data,
        contentType: String,
        headOnly: Bool,
        on connection: NWConnection
    ) {
        let header = "HTTP/1.1 \(status)\r\n"
            + "Content-Type: \(contentType)\r\n"
            + "Content-Length: \(body.count)\r\n"
            + "Cache-Control: no-store\r\n"
            + "Connection: close\r\n"
            + "\r\n"
        var response = Data(header.utf8)
        if !headOnly {
            response.append(body)
        }
        connection.send(content: response, completion: .contentProcessed { [weak self] _ in
            self?.close(connection)
        })
    }

    private func close(_ connection: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }
}

enum UpdateFileServerError: LocalizedError {
    case noPort

    var errorDescription: String? {
        switch self {
        case .noPort:
            return "локальный порт обновления не открылся"
        }
    }
}
