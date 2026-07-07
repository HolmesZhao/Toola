import Foundation

public protocol ToolaWDAClient: AnyObject {
    func request(method: String, baseURL: String, path: String, body: String?, timeout: TimeInterval?) throws -> String
}

public extension ToolaWDAClient {
    func request(method: String, baseURL: String, path: String, body: String?) throws -> String {
        try request(method: method, baseURL: baseURL, path: path, body: body, timeout: nil)
    }
}

public final class URLSessionWDAClient: ToolaWDAClient {
    public var baseURL: URL
    private let urlSession: URLSession
    private let diagnosticSampler: WDAHTTPDiagnosticSampling?

    public init(baseURL: URL = URL(string: "http://localhost:8100")!, urlSession: URLSession = .shared) {
        self.baseURL = baseURL
        self.urlSession = urlSession
        self.diagnosticSampler = RawWDAHTTPDiagnosticSampler()
    }

    init(
        baseURL: URL = URL(string: "http://localhost:8100")!,
        urlSession: URLSession = .shared,
        diagnosticSampler: WDAHTTPDiagnosticSampling?
    ) {
        self.baseURL = baseURL
        self.urlSession = urlSession
        self.diagnosticSampler = diagnosticSampler
    }

    public func request(method: String, baseURL: String, path: String, body: String?, timeout: TimeInterval?) throws -> String {
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard let requestBaseURL = URL(string: baseURL) else {
            throw RuntimeBridgeError.invalidURL(baseURL)
        }
        guard let url = URL(string: normalizedPath, relativeTo: requestBaseURL)?.absoluteURL else {
            throw RuntimeBridgeError.invalidURL("\(requestBaseURL.absoluteString)\(normalizedPath)")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.uppercased()
        if let timeout, timeout > 0 {
            request.timeoutInterval = timeout
        }
        if let body {
            request.httpBody = Data(body.utf8)
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }

        let semaphore = DispatchSemaphore(value: 0)
        let responseBox = WDAHTTPResponseBox()
        urlSession.dataTask(with: request) { data, response, error in
            responseBox.data = data
            responseBox.response = response as? HTTPURLResponse
            responseBox.error = error
            semaphore.signal()
        }.resume()
        semaphore.wait()

        if let responseError = responseBox.error {
            let rawDiagnostic = shouldSampleRawDiagnostic(error: responseError, response: responseBox.response)
                ? diagnosticSampler?.sample(method: request.httpMethod ?? method.uppercased(), url: url, body: body)
                : nil
            throw WDARequestDiagnosticError(
                method: request.httpMethod ?? method.uppercased(),
                url: url,
                response: responseBox.response,
                data: responseBox.data,
                rawDiagnostic: rawDiagnostic,
                underlyingError: responseError
            )
        }
        return String(data: responseBox.data ?? Data(), encoding: .utf8) ?? ""
    }

    private func shouldSampleRawDiagnostic(error: Error, response: HTTPURLResponse?) -> Bool {
        guard response == nil else { return false }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == URLError.Code.dataLengthExceedsMaximum.rawValue
    }
}

protocol WDAHTTPDiagnosticSampling {
    func sample(method: String, url: URL, body: String?) -> WDAHTTPRawDiagnostic?
}

struct WDAHTTPRawDiagnostic {
    var statusLine: String?
    var headers: [String]
    var bodyPrefix: String?
    var errorDescription: String?
}

struct WDARequestDiagnosticError: LocalizedError {
    var method: String
    var url: URL
    var response: HTTPURLResponse?
    var data: Data?
    var rawDiagnostic: WDAHTTPRawDiagnostic?
    var underlyingError: Error

    var errorDescription: String? {
        var parts = ["WDA request failed: \(method.uppercased()) \(url.absoluteString)"]
        if let response {
            parts.append("status=\(response.statusCode)")
            if let contentType = response.value(forHTTPHeaderField: "Content-Type"), !contentType.isEmpty {
                parts.append("content-type=\(contentType)")
            }
            if let contentLength = response.value(forHTTPHeaderField: "Content-Length"), !contentLength.isEmpty {
                parts.append("content-length=\(contentLength)")
            } else if response.expectedContentLength >= 0 {
                parts.append("content-length=\(response.expectedContentLength)")
            }
        }
        if let bodyPrefix = Self.bodyPrefix(from: data) {
            parts.append("body-prefix=\(bodyPrefix)")
        }
        if let rawDiagnostic {
            if let statusLine = rawDiagnostic.statusLine, !statusLine.isEmpty {
                parts.append("raw-status=\(statusLine)")
            }
            if !rawDiagnostic.headers.isEmpty {
                parts.append("raw-headers=\(rawDiagnostic.headers.prefix(8).joined(separator: " | "))")
            }
            if let bodyPrefix = rawDiagnostic.bodyPrefix, !bodyPrefix.isEmpty {
                parts.append("raw-body-prefix=\(bodyPrefix)")
            }
            if let errorDescription = rawDiagnostic.errorDescription, !errorDescription.isEmpty {
                parts.append("raw-error=\(errorDescription)")
            }
        }
        let nsError = underlyingError as NSError
        parts.append("underlying=\(nsError.domain)(\(nsError.code)): \(underlyingError.localizedDescription)")
        return parts.joined(separator: ", ")
    }

    fileprivate static func bodyPrefix(from data: Data?) -> String? {
        guard let data, !data.isEmpty else { return nil }
        let limit = 512
        let prefixData = Data(data.prefix(limit))
        let text = String(data: prefixData, encoding: .utf8) ?? prefixData.map { String(format: "%02x", $0) }.joined()
        let normalized = text
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
        return data.count > limit ? "\(normalized)..." : normalized
    }
}

private struct RawWDAHTTPDiagnosticSampler: WDAHTTPDiagnosticSampling {
    private let byteLimit = 4096

    func sample(method: String, url: URL, body: String?) -> WDAHTTPRawDiagnostic? {
        guard url.scheme?.lowercased() == "http", let host = url.host else { return nil }
        let port = url.port ?? 80
        var inputStream: InputStream?
        var outputStream: OutputStream?
        Stream.getStreamsToHost(withName: host, port: port, inputStream: &inputStream, outputStream: &outputStream)
        guard let inputStream, let outputStream else {
            return WDAHTTPRawDiagnostic(statusLine: nil, headers: [], bodyPrefix: nil, errorDescription: "could not create streams")
        }

        inputStream.open()
        outputStream.open()
        defer {
            inputStream.close()
            outputStream.close()
        }

        let path = rawHTTPPath(for: url)
        let bodyData = body.map { Data($0.utf8) } ?? Data()
        var request = "\(method.uppercased()) \(path) HTTP/1.1\r\n"
        request += "Host: \(host):\(port)\r\n"
        request += "Connection: close\r\n"
        request += "Accept: */*\r\n"
        if !bodyData.isEmpty {
            request += "Content-Type: application/json; charset=utf-8\r\n"
            request += "Content-Length: \(bodyData.count)\r\n"
        }
        request += "\r\n"

        var requestData = Data(request.utf8)
        requestData.append(bodyData)
        let writeResult = requestData.withUnsafeBytes { buffer in
            outputStream.write(buffer.bindMemory(to: UInt8.self).baseAddress!, maxLength: requestData.count)
        }
        if writeResult <= 0 {
            return WDAHTTPRawDiagnostic(
                statusLine: nil,
                headers: [],
                bodyPrefix: nil,
                errorDescription: outputStream.streamError?.localizedDescription ?? "raw request write failed"
            )
        }

        var responseData = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        let deadline = Date().addingTimeInterval(1.5)
        while responseData.count < byteLimit && Date() < deadline {
            if inputStream.hasBytesAvailable {
                let readCount = inputStream.read(&buffer, maxLength: min(buffer.count, byteLimit - responseData.count))
                if readCount > 0 {
                    responseData.append(buffer, count: readCount)
                    continue
                }
                if readCount < 0 {
                    break
                }
            } else if inputStream.streamStatus == .atEnd || inputStream.streamStatus == .closed || inputStream.streamStatus == .error {
                break
            } else {
                Thread.sleep(forTimeInterval: 0.02)
            }
        }

        if responseData.isEmpty {
            return WDAHTTPRawDiagnostic(
                statusLine: nil,
                headers: [],
                bodyPrefix: nil,
                errorDescription: inputStream.streamError?.localizedDescription ?? "raw response was empty"
            )
        }
        return parseRawHTTPResponse(responseData)
    }

    private func rawHTTPPath(for url: URL) -> String {
        var path = url.path.isEmpty ? "/" : url.path
        if let query = url.query, !query.isEmpty {
            path += "?\(query)"
        }
        return path
    }

    private func parseRawHTTPResponse(_ data: Data) -> WDAHTTPRawDiagnostic {
        let separator = Data("\r\n\r\n".utf8)
        let headerData: Data
        let bodyData: Data
        if let range = data.range(of: separator) {
            headerData = data[..<range.lowerBound]
            bodyData = data[range.upperBound...]
        } else {
            headerData = data
            bodyData = Data()
        }
        let headerText = String(data: headerData, encoding: .utf8) ?? ""
        var lines = headerText.components(separatedBy: "\r\n")
        let statusLine = lines.isEmpty ? nil : lines.removeFirst()
        let bodyPrefix = WDARequestDiagnosticError.bodyPrefix(from: bodyData)
        return WDAHTTPRawDiagnostic(
            statusLine: statusLine,
            headers: lines,
            bodyPrefix: bodyPrefix,
            errorDescription: nil
        )
    }
}

private final class WDAHTTPResponseBox: @unchecked Sendable {
    var data: Data?
    var response: HTTPURLResponse?
    var error: Error?
}
