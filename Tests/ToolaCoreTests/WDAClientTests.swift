import Foundation
import XCTest
@testable import ToolaCore

final class WDAClientTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.reset()
        super.tearDown()
    }

    func testURLSessionWDAClientIncludesRequestAndUnderlyingErrorInFailureDescription() throws {
        StubURLProtocol.result = .failure(URLError(.cannotConnectToHost), response: nil, data: nil)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let client = URLSessionWDAClient(urlSession: URLSession(configuration: configuration))

        XCTAssertThrowsError(
            try client.request(method: "GET", baseURL: "http://127.0.0.1:8100", path: "/status", body: nil as String?)
        ) { error in
            let description = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            XCTAssertTrue(description.contains("WDA request failed: GET http://127.0.0.1:8100/status"), description)
            XCTAssertTrue(description.contains("NSURLErrorDomain"), description)
            XCTAssertTrue(description.contains("-1004"), description)
        }
    }

    func testURLSessionWDAClientAppliesPerRequestTimeout() throws {
        StubURLProtocol.result = .failure(URLError(.timedOut), response: nil, data: nil)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let client = URLSessionWDAClient(urlSession: URLSession(configuration: configuration))

        _ = try? client.request(
            method: "POST",
            baseURL: "http://127.0.0.1:8100",
            path: "/session/abc/element",
            body: #"{"using":"name","value":"Missing"}"#,
            timeout: 2.5
        )

        XCTAssertEqual(StubURLProtocol.capturedRequest?.timeoutInterval, 2.5)
    }

    func testWDARequestDiagnosticErrorIncludesHTTPMetadataAndBodyPrefix() throws {
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:8100/status"))
        let response = try XCTUnwrap(HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: [
                "Content-Type": "text/html",
                "Content-Length": "2048"
            ]
        ))
        let error = WDARequestDiagnosticError(
            method: "GET",
            url: url,
            response: response,
            data: Data("<html>not WDA status</html>".utf8),
            underlyingError: URLError(.dataLengthExceedsMaximum)
        )

        let description = try XCTUnwrap(error.errorDescription)
        XCTAssertTrue(description.contains("WDA request failed: GET http://127.0.0.1:8100/status"), description)
        XCTAssertTrue(description.contains("status=200"), description)
        XCTAssertTrue(description.contains("content-type=text/html"), description)
        XCTAssertTrue(description.contains("content-length=2048"), description)
        XCTAssertTrue(description.contains("body-prefix=<html>not WDA status</html>"), description)
        XCTAssertTrue(description.contains("NSURLErrorDomain"), description)
        XCTAssertTrue(description.contains("-1103"), description)
    }

    func testURLSessionWDAClientAddsRawDiagnosticSampleWhenURLSessionProvidesNoResponse() throws {
        StubURLProtocol.result = .failure(URLError(.dataLengthExceedsMaximum), response: nil, data: nil)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let client = URLSessionWDAClient(
            urlSession: URLSession(configuration: configuration),
            diagnosticSampler: StubDiagnosticSampler(sample: WDAHTTPRawDiagnostic(
                statusLine: "HTTP/1.1 200 OK",
                headers: ["Content-Type: text/html", "Content-Length: 2097152"],
                bodyPrefix: "<html>not WDA status</html>",
                errorDescription: nil
            ))
        )

        XCTAssertThrowsError(
            try client.request(method: "GET", baseURL: "http://127.0.0.1:8100", path: "/status", body: nil as String?)
        ) { error in
            let description = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            XCTAssertTrue(description.contains("raw-status=HTTP/1.1 200 OK"), description)
            XCTAssertTrue(description.contains("raw-headers=Content-Type: text/html | Content-Length: 2097152"), description)
            XCTAssertTrue(description.contains("raw-body-prefix=<html>not WDA status</html>"), description)
        }
    }

    func testURLSessionWDAClientDoesNotRawSamplePlainConnectionFailure() throws {
        StubURLProtocol.result = .failure(URLError(.cannotConnectToHost), response: nil, data: nil)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let client = URLSessionWDAClient(
            urlSession: URLSession(configuration: configuration),
            diagnosticSampler: StubDiagnosticSampler(sample: WDAHTTPRawDiagnostic(
                statusLine: "HTTP/1.1 200 OK",
                headers: [],
                bodyPrefix: nil,
                errorDescription: nil
            ))
        )

        XCTAssertThrowsError(
            try client.request(method: "GET", baseURL: "http://127.0.0.1:8100", path: "/status", body: nil as String?)
        ) { error in
            let description = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            XCTAssertFalse(description.contains("raw-status="), description)
        }
    }
}

private struct StubDiagnosticSampler: WDAHTTPDiagnosticSampling {
    var sample: WDAHTTPRawDiagnostic?

    func sample(method: String, url: URL, body: String?) -> WDAHTTPRawDiagnostic? {
        sample
    }
}

private final class StubURLProtocol: URLProtocol {
    enum Result {
        case failure(Error, response: URLResponse?, data: Data?)
    }

    nonisolated(unsafe) static var result: Result?
    nonisolated(unsafe) static var capturedRequest: URLRequest?

    static func reset() {
        result = nil
        capturedRequest = nil
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.capturedRequest = request
        guard let result = Self.result else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }

        switch result {
        case let .failure(error, response, data):
            if let response {
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if let data {
                client?.urlProtocol(self, didLoad: data)
            }
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
