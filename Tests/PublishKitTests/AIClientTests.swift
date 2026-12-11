import Foundation
import Testing
@testable import PublishKit

private final class AIProtocolStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        let status = request.value(forHTTPHeaderField: "Authorization") == "Bearer bad" ? 401 : 200
        let json = path.hasSuffix("models")
            ? #"{"data":[{"id":"b"},{"id":"a"},{"id":"a"}]}"#
            : #"{"choices":[{"message":{"content":"OK"}}]}"#
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

struct AIClientTests {
    @Test func validatesEndpoint() throws {
        for endpoint in ["http://example.com/v1", "https://user:pass@example.com", "https://example.com/v1?key=secret", "https://example.com/v1/chat/completions"] {
            #expect(throws: AIError.self) { try AIConfiguration(endpoint: endpoint).baseURL() }
        }
        #expect(try AIConfiguration(endpoint: "http://127.0.0.1:8080/v1").baseURL().port == 8080)
    }
    @Test func modelsAndCompletionUseCompatibleAPI() async throws {
        let session = URLSessionConfiguration.ephemeral
        session.protocolClasses = [AIProtocolStub.self]
        let client = AIClient(sessionConfiguration: session)
        let config = AIConfiguration(endpoint: "https://example.com/v1", model: "test")
        let models = try await client.models(configuration: config, key: "test")
        #expect(models == ["a", "b"])
        let answer = try await client.complete(configuration: config, key: "test", system: "test", text: "test")
        #expect(answer == "OK")
        do {
            _ = try await client.models(configuration: config, key: "bad")
            Issue.record("Expected HTTP rejection")
        } catch AIError.http(let status) { #expect(status == 401) }
    }
}
