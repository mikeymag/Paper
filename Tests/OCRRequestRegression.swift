import Foundation

actor OCRRequestStub: OCRHTTPTransport {
    private var response = OCRHTTPResponse(data: Data(), statusCode: 200)
    private var failure: URLError?
    private var requests: [URLRequest] = []
    func set(_ json: String, status: Int = 200) {
        response = OCRHTTPResponse(data: Data(json.utf8), statusCode: status)
        failure = nil
    }
    func setData(_ data: Data) { response = OCRHTTPResponse(data: data, statusCode: 200) }
    func setFailure(_ error: URLError) { failure = error }
    func recorded() -> [URLRequest] { requests }
    func send(_ request: URLRequest) async throws -> OCRHTTPResponse {
        requests.append(request)
        if let failure { throw failure }
        return response
    }
}

nonisolated final class OCRLocalURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        let headers = path == "/declared-large" ? ["Content-Length": "3000000"] : ["Content-Type": "application/json"]
        let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let data = path == "/stream-large" ? Data(repeating: 65, count: 2_000_001) : Data("{\"status\":true}".utf8)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct OCRRequestRegression {
    @MainActor static func main() async throws {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2nWQAAAAASUVORK5CYII=")!
        let stub = OCRRequestStub()
        let service = SimpleTeXOCRService(transport: stub)
        let latex = "\\sum_{i=1}^{n}i=\\frac{n(n+1)}{2}"
        let formulaJSON = String(decoding: try JSONSerialization.data(withJSONObject:
            ["status": true, "res": ["latex": latex, "conf": 0.95]]), as: UTF8.self)
        await stub.set(formulaJSON)
        for format in OCRFormulaFormat.allCases {
            let result = try await service.recognize(png: png, configuration: .init(formulaFormat: format), apiKey: " test-secret ")
            precondition(result == format.wrap(latex))
        }
        let requests = await stub.recorded()
        let request = requests[0]
        precondition(request.url?.absoluteString == "https://server.simpletex.cn/api/latex_ocr" && request.httpMethod == "POST")
        precondition(request.value(forHTTPHeaderField: "token") == "test-secret" && request.timeoutInterval == 60)
        let type = request.value(forHTTPHeaderField: "Content-Type")!
        let boundary = String(type.split(separator: "=").last!)
        let body = request.httpBody!
        precondition(body.starts(with: Data("--\(boundary)\r\n".utf8)) && body.suffix("--\(boundary)--\r\n".utf8.count) == Data("--\(boundary)--\r\n".utf8))
        precondition(body.range(of: png) != nil)
        precondition(String(decoding: body, as: UTF8.self).contains("name=\"file\"; filename=\"region.png\""))
        precondition(!String(decoding: body, as: UTF8.self).contains("test-secret"), "Credentials must be sent only in the authentication header")

        let content = "  定理 1\nGiven $a+b$,\nthen $c=d$.\n"
        let contentJSON = String(decoding: try JSONSerialization.data(withJSONObject:
            ["status": true, "res": ["content": content]]), as: UTF8.self)
        await stub.set(contentJSON)
        for format in OCRFormulaFormat.allCases {
            let result = try await service.recognize(png: png,
                configuration: .init(formulaFormat: format, recognitionMode: .document), apiKey: "test-secret")
            precondition(result == content, "Mixed output must preserve text and paragraph layout")
            let request = await stub.recorded().last!
            precondition(request.url?.path == "/api/simpletex_ocr")
            let body = String(decoding: request.httpBody!, as: UTF8.self)
            let wrappers = String(decoding: try JSONEncoder().encode(format.delimiters), as: UTF8.self)
            precondition(body.contains("name=\"rec_mode\"\r\n\r\ndocument\r\n"))
            for name in ["inline_formula_wrapper", "isolated_formula_wrapper"] {
                precondition(body.contains("name=\"\(name)\"\r\n\r\n\(wrappers)\r\n"))
            }
        }

        func expect(_ error: OCRRecognitionError, configuration: OCRConfiguration = .init(), key: String = "test-secret", image: Data? = nil) async throws {
            do {
                _ = try await service.recognize(png: image ?? png, configuration: configuration, apiKey: key)
                preconditionFailure("Expected OCR error \(error)")
            } catch let actual as OCRRecognitionError { precondition(actual == error) }
        }
        let before = await stub.recorded().count
        try await expect(.missingKey, key: " ")
        try await expect(.invalidKey, key: "a\nb")
        try await expect(.invalidKey, key: "中文密钥")
        try await expect(.unsupportedProvider, configuration: .init(provider: .mathpix))
        try await expect(.invalidImage, image: Data("not PNG".utf8))
        try await expect(.imageTooLarge, image: png + Data(repeating: 0, count: 10_000_001))
        let after = await stub.recorded().count
        precondition(after == before, "Invalid inputs must not consume API requests")
        for (status, error) in [(401, OCRRecognitionError.unauthorized), (403, .unauthorized), (402, .insufficientCredit),
                                (413, .imageTooLarge), (429, .rateLimited), (503, .serviceUnavailable), (302, .http(302)), (404, .http(404))] {
            await stub.set("not JSON", status: status)
            try await expect(error)
        }
        await stub.set("{\"status\":false,\"err_info\":{\"errType\":\"req_unauthorized\",\"message\":\"test-secret\"}}")
        try await expect(.unauthorized)
        precondition(!OCRRecognitionError.unauthorized.localizedDescription.contains("test-secret"))
        for (json, error) in [("not JSON", OCRRecognitionError.invalidResponse),
            ("{\"status\":true,\"res\":{}}", .invalidResponse),
            ("{\"status\":true,\"res\":{\"latex\":\"[EMPTY]\"}}", .emptyResult),
            ("{\"status\":true,\"res\":{\"latex\":\"[DOCIMG]\"}}", .documentImage)] {
            await stub.set(json)
            try await expect(error)
        }
        await stub.setData(Data(repeating: 65, count: 2_000_001))
        try await expect(.responseTooLarge)
        await stub.setFailure(URLError(.timedOut))
        try await expect(.timeout)
        await stub.setFailure(URLError(.notConnectedToInternet))
        try await expect(.network)
        await stub.setFailure(URLError(.cancelled))
        do { _ = try await service.recognize(png: png, configuration: .init(), apiKey: "test-secret"); preconditionFailure() }
        catch is CancellationError {}

        let legacy = try JSONDecoder().decode(OCRConfiguration.self, from: Data("{\"provider\":\"gemini\",\"formulaFormat\":\"display\"}".utf8))
        precondition(legacy.provider == .gemini && legacy.formulaFormat == .display && legacy.recognitionMode == .formula)

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [OCRLocalURLProtocol.self]
        let transport = URLSessionOCRTransport(configuration: sessionConfig)
        let wire = try await transport.send(URLRequest(url: URL(string: "https://ocr-regression.invalid/ok")!))
        precondition(wire.statusCode == 200 && String(decoding: wire.data, as: UTF8.self) == "{\"status\":true}")
        for path in ["declared-large", "stream-large"] {
            do { _ = try await transport.send(URLRequest(url: URL(string: "https://ocr-regression.invalid/\(path)")!)); preconditionFailure() }
            catch let error as OCRRecognitionError { precondition(error == .responseTooLarge) }
        }
        let original = URLRequest(url: URL(string: "https://ocr-regression.invalid/ok")!)
        let redirectResponse = HTTPURLResponse(url: original.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!
        let dormantTask = URLSession.shared.dataTask(with: original)
        var forwarded = true
        OCRRedirectBlocker().urlSession(URLSession.shared, task: dormantTask, willPerformHTTPRedirection: redirectResponse,
            newRequest: URLRequest(url: URL(string: "https://other-regression.invalid/forbidden")!), completionHandler: { forwarded = $0 != nil })
        dormantTask.cancel()
        precondition(!forwarded, "Redirects must not receive credentials or be followed")
        print("PASS: SimpleTeX multipart upload, formula/mixed formatting, settings migration, input validation, bounded HTTP transport, redirects, cancellation and provider/network errors; no real credentials or external OCR calls")
    }
}
