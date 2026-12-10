import Foundation

nonisolated struct OCRHTTPResponse: Sendable {
    let data: Data
    let statusCode: Int
}

nonisolated protocol OCRHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> OCRHTTPResponse
}

final class OCRRedirectBlocker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    nonisolated override init() { super.init() }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void) {
        // Never forward a user's credential to a redirect destination.
        completionHandler(nil)
    }
}

actor URLSessionOCRTransport: OCRHTTPTransport {
    nonisolated static let maximumResponseBytes = 2_000_000
    private let session: URLSession

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 90
        configuration.httpMaximumConnectionsPerHost = 1
        session = URLSession(configuration: configuration, delegate: OCRRedirectBlocker(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func send(_ request: URLRequest) async throws -> OCRHTTPResponse {
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse else { throw OCRRecognitionError.invalidResponse }
        guard response.expectedContentLength <= Self.maximumResponseBytes else {
            throw OCRRecognitionError.responseTooLarge
        }
        var data = Data()
        data.reserveCapacity(Int(max(0, min(response.expectedContentLength, 64_000))))
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < Self.maximumResponseBytes else { throw OCRRecognitionError.responseTooLarge }
            data.append(byte)
        }
        return OCRHTTPResponse(data: data, statusCode: http.statusCode)
    }
}
