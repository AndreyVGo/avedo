import AvedoCore
import AvedoData
import Foundation
import Testing

@Suite(.serialized)
struct EmbeddingClientTests {
    final class StubURLProtocol: URLProtocol {
        nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
        private static let lock = NSLock()

        static func setHandler(_ handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
            lock.lock()
            self.handler = handler
            lock.unlock()
        }

        static func clear() {
            lock.lock()
            handler = nil
            lock.unlock()
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            Self.lock.lock()
            let handler = Self.handler
            Self.lock.unlock()
            do {
                let (response, data) = try handler?(request) ?? {
                    throw EmbeddingClientError.invalidResponse
                }()
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private func makeClient() -> EmbeddingHTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return EmbeddingHTTPClient(session: URLSession(configuration: configuration))
    }

    private func response(_ request: URLRequest, status: Int = 200, json: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(json.utf8))
    }

    private func body(_ request: URLRequest) -> [String: Any] {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            var collected = Data()
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                collected.append(buffer, count: count)
            }
            stream.close()
            data = collected
        }
        return (try? JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any]) ?? [:]
    }

    @Test func ollamaUsesNativeEmbedEndpointWithoutAuthorization() async throws {
        defer { StubURLProtocol.clear() }
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:11434/api/embed")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let payload = self.body(request)
            #expect(payload["model"] as? String == "bge-m3")
            let inputs = payload["input"] as? [String]
            #expect(inputs?.count == 1)
            #expect(inputs?.first?.isEmpty == false)
            return self.response(request, json: #"{"embeddings":[[0.1,0.2,0.3]]}"#)
        }
        let result = try await makeClient().probe(configuration: EmbeddingConfiguration(
            provider: .ollama,
            baseURL: "http://127.0.0.1:11434",
            model: "bge-m3"
        ))
        #expect(result.dimension == 3)
        #expect(result.model == "bge-m3")
    }

    @Test func lmStudioUsesOpenAICompatibleEndpointAndOptionalKey() async throws {
        defer { StubURLProtocol.clear() }
        let authFixture = ["fixture", "value"].joined(separator: "-")
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:1234/v1/embeddings")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(authFixture)")
            let payload = self.body(request)
            #expect(payload["model"] as? String == "text-embedding-nomic-embed-text-v1.5")
            return self.response(request, json: #"{"data":[{"index":0,"embedding":[1.0,2.0]}]}"#)
        }
        let result = try await makeClient().probe(configuration: EmbeddingConfiguration(
            provider: .lmStudio,
            baseURL: "http://127.0.0.1:1234/v1",
            model: "text-embedding-nomic-embed-text-v1.5",
            apiKey: authFixture
        ))
        #expect(result.dimension == 2)
    }

    @Test func openAIRequiresKeyAndSendsBearer() async throws {
        defer { StubURLProtocol.clear() }
        let client = makeClient()
        await #expect(throws: EmbeddingClientError.incomplete("Для выбранного провайдера нужен ключ API")) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .openAI,
                baseURL: "https://api.openai.com/v1",
                model: "text-embedding-3-small"
            ))
        }
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/embeddings")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
            return self.response(request, json: #"{"data":[{"index":1,"embedding":[0.4]},{"index":0,"embedding":[0.3]}]}"#)
        }
        let vectors = try await client.embed(["a", "b"], configuration: EmbeddingConfiguration(
            provider: .openAI,
            baseURL: "https://api.openai.com/v1",
            model: "text-embedding-3-small",
            apiKey: "sk-test"
        ))
        #expect(vectors == [[0.3], [0.4]])
    }

    @Test func apiProtocolRequiresKeyOnlyForHostedOpenAI() async throws {
        defer { StubURLProtocol.clear() }
        let client = makeClient()
        await #expect(throws: EmbeddingClientError.incomplete("Для выбранного провайдера нужен ключ API")) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .api,
                baseURL: "https://api.openai.com/v1",
                model: "text-embedding-3-small"
            ))
        }
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:11434/v1/embeddings")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let payload = self.body(request)
            #expect(payload["model"] as? String == "bge-m3")
            #expect(payload["input_type"] == nil)
            return self.response(request, json: #"{"data":[{"index":0,"embedding":[0.7,0.8]}]}"#)
        }
        let vectors = try await client.embed(["a"], configuration: EmbeddingConfiguration(
            provider: .api,
            baseURL: "http://127.0.0.1:11434/v1",
            model: "bge-m3"
        ))
        #expect(vectors == [[0.7, 0.8]])
    }

    @Test func legacyOpenAIProviderAtCustomAddressWorksWithoutKey() async throws {
        defer { StubURLProtocol.clear() }
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "https://proxy.example.com/v1/embeddings")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return self.response(request, json: #"{"data":[{"index":0,"embedding":[0.1]}]}"#)
        }
        let vectors = try await makeClient().embed(["x"], configuration: EmbeddingConfiguration(
            provider: .openAI,
            baseURL: "https://proxy.example.com/v1",
            model: "text-embedding-3-small"
        ))
        #expect(vectors == [[0.1]])
    }

    @Test func voyageSendsInputTypeAndReportsHTTPError() async throws {
        defer { StubURLProtocol.clear() }
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "https://api.voyageai.com/v1/embeddings")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer vk-test")
            let payload = self.body(request)
            #expect(payload["input_type"] as? String == "query")
            return self.response(request, status: 401, json: #"{"error":{"message":"invalid api key"}}"#)
        }
        await #expect(throws: EmbeddingClientError.http(401, "invalid api key")) {
            _ = try await makeClient().embed(["x"], configuration: EmbeddingConfiguration(
                provider: .voyage,
                baseURL: "https://api.voyageai.com/v1",
                model: "voyage-4-lite",
                apiKey: "vk-test"
            ), inputType: .query)
        }
    }

    @Test func baseURLAlreadyContainingEndpointIsNotDuplicated() async throws {
        defer { StubURLProtocol.clear() }
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:11434/api/embed")
            return self.response(request, json: #"{"embeddings":[[0.5]]}"#)
        }
        _ = try await makeClient().embed(["x"], configuration: EmbeddingConfiguration(
            provider: .ollama,
            baseURL: "http://127.0.0.1:11434/api/embed/",
            model: "bge-m3"
        ))
    }

    @Test func emptyInputReturnsEmptyWithoutNetworkCall() async throws {
        defer { StubURLProtocol.clear() }
        StubURLProtocol.setHandler { _ in
            Issue.record("сеть не должна вызываться для пустого входа")
            throw EmbeddingClientError.invalidResponse
        }
        let vectors = try await makeClient().embed([], configuration: EmbeddingConfiguration(
            provider: .ollama,
            baseURL: "http://127.0.0.1:11434",
            model: "bge-m3"
        ))
        #expect(vectors.isEmpty)
    }

    @Test func missingAddressOrModelIsIncomplete() async {
        let client = makeClient()
        await #expect(throws: EmbeddingClientError.incomplete("Укажите адрес сервиса и имя модели")) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .ollama,
                baseURL: "   ",
                model: "bge-m3"
            ))
        }
        await #expect(throws: EmbeddingClientError.incomplete("Укажите адрес сервиса и имя модели")) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .ollama,
                baseURL: "http://127.0.0.1:11434",
                model: ""
            ))
        }
    }

    @Test func invalidAddressAndSchemeAreRejected() async {
        let client = makeClient()
        await #expect(throws: EmbeddingClientError.invalidURL("не адрес")) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .openAI,
                baseURL: "не адрес",
                model: "m",
                apiKey: "k"
            ))
        }
        await #expect(throws: EmbeddingClientError.invalidURL("ftp://example.com/v1")) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .openAI,
                baseURL: "ftp://example.com/v1",
                model: "m",
                apiKey: "k"
            ))
        }
    }

    @Test func ollamaAcceptsAPIBaseAndSingleEmbeddingShape() async throws {
        defer { StubURLProtocol.clear() }
        StubURLProtocol.setHandler { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:11434/api/embed")
            return self.response(request, json: #"{"embedding":[1,2,3]}"#)
        }
        let vectors = try await makeClient().embed(["x"], configuration: EmbeddingConfiguration(
            provider: .ollama,
            baseURL: "http://127.0.0.1:11434/api",
            model: "bge-m3"
        ))
        #expect(vectors == [[1, 2, 3]])
    }

    @Test func emptyVectorsAreReportedForOllamaAndOpenAI() async throws {
        defer { StubURLProtocol.clear() }
        let client = makeClient()
        StubURLProtocol.setHandler { request in
            self.response(request, json: #"{"embeddings":[[]]}"#)
        }
        await #expect(throws: EmbeddingClientError.emptyEmbedding) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .ollama,
                baseURL: "http://127.0.0.1:11434",
                model: "bge-m3"
            ))
        }

        StubURLProtocol.setHandler { request in
            self.response(request, json: #"{"data":[]}"#)
        }
        await #expect(throws: EmbeddingClientError.emptyEmbedding) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .openAI,
                baseURL: "https://api.openai.com/v1",
                model: "text-embedding-3-small",
                apiKey: "k"
            ))
        }
    }

    @Test func malformedOrUnexpectedResponseIsInvalidResponse() async throws {
        defer { StubURLProtocol.clear() }
        let client = makeClient()
        for json in ["not json", #"{"nope":1}"#] {
            StubURLProtocol.setHandler { request in self.response(request, json: json) }
            await #expect(throws: EmbeddingClientError.invalidResponse) {
                _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                    provider: .openAI,
                    baseURL: "https://api.openai.com/v1",
                    model: "m",
                    apiKey: "k"
                ))
            }
        }
        StubURLProtocol.setHandler { request in
            self.response(request, json: #"{"data":[{"index":0}]}"#)
        }
        await #expect(throws: EmbeddingClientError.emptyEmbedding) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .openAI,
                baseURL: "https://api.openai.com/v1",
                model: "m",
                apiKey: "k"
            ))
        }
    }

    @Test func httpErrorsKeepJsonMessageAndPlainText() async throws {
        defer { StubURLProtocol.clear() }
        let client = makeClient()
        let cases: [(Int, String, String)] = [
            (500, #"{"error":"boom"}"#, "boom"),
            (503, #"{"message":"overloaded"}"#, "overloaded"),
            (400, "raw failure", "raw failure"),
        ]
        for (status, body, message) in cases {
            StubURLProtocol.setHandler { request in self.response(request, status: status, json: body) }
            await #expect(throws: EmbeddingClientError.http(status, message)) {
                _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                    provider: .openAI,
                    baseURL: "https://api.openai.com/v1",
                    model: "m",
                    apiKey: "k"
                ))
            }
        }
    }

    @Test func transportFailureIsReported() async {
        defer { StubURLProtocol.clear() }
        StubURLProtocol.setHandler { _ in throw URLError(.cannotConnectToHost) }
        do {
            _ = try await makeClient().embed(["x"], configuration: EmbeddingConfiguration(
                provider: .ollama,
                baseURL: "http://127.0.0.1:11434",
                model: "bge-m3"
            ))
            Issue.record("ожидалась ошибка транспорта")
        } catch let error as EmbeddingClientError {
            if case .transport = error {
                // Ожидаемо: сеть недоступна.
            } else {
                Issue.record("неожиданная ошибка: \(error)")
            }
        } catch {
            Issue.record("неожиданная ошибка: \(error)")
        }
    }

    @Test func voyageRequiresKeyAndErrorDescriptionsAreReadable() async {
        let client = makeClient()
        await #expect(throws: EmbeddingClientError.incomplete("Для выбранного провайдера нужен ключ API")) {
            _ = try await client.embed(["x"], configuration: EmbeddingConfiguration(
                provider: .voyage,
                baseURL: "https://api.voyageai.com/v1",
                model: "voyage-4-lite"
            ))
        }
        #expect(EmbeddingClientError.invalidURL("x").errorDescription?.contains("x") == true)
        #expect(EmbeddingClientError.http(500, "").errorDescription == "Сервис ответил кодом 500")
        #expect(EmbeddingClientError.http(500, "boom").errorDescription == "Сервис ответил кодом 500: boom")
        #expect(EmbeddingClientError.invalidResponse.errorDescription != nil)
        #expect(EmbeddingClientError.emptyEmbedding.errorDescription != nil)
        #expect(EmbeddingClientError.transport("offline").errorDescription?.contains("offline") == true)
    }
}
