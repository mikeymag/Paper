import Foundation

nonisolated enum OCRRecognitionError: LocalizedError, Equatable {
    case missingKey, invalidKey, unsupportedProvider, invalidImage, imageTooLarge
    case unauthorized, insufficientCredit, rateLimited, serviceUnavailable, http(Int)
    case invalidResponse, emptyResult, documentImage, responseTooLarge, timeout, network, clipboard

    var needsSettings: Bool {
        self == .missingKey || self == .invalidKey || self == .unauthorized ||
        self == .unsupportedProvider || self == .documentImage
    }

    var errorDescription: String? {
        switch self {
        case .missingKey: return "请在 OCR API 设置中保存 SimpleTeX 的 UAT。"
        case .invalidKey: return "API key 格式无效，请检查是否包含换行或多余字符。"
        case .unsupportedProvider: return "当前已接通 SimpleTeX，请在 OCR API 设置中选择 SimpleTeX。"
        case .invalidImage: return "无法读取套索图片，请重新选择区域。"
        case .imageTooLarge: return "所选图片超过 10 MB，请缩小套索区域。"
        case .unauthorized: return "SimpleTeX 鉴权失败，请检查 UAT 是否正确、有效。"
        case .insufficientCredit: return "SimpleTeX 账户没有可用识别额度，请检查账户余额或资源包。"
        case .rateLimited: return "SimpleTeX 调用过于频繁，请稍后再次识别。"
        case .serviceUnavailable: return "SimpleTeX 暂时无法提供服务，请稍后再试。"
        case .http(let status): return "SimpleTeX 请求失败（HTTP \(status)），未修改剪贴板。"
        case .invalidResponse: return "SimpleTeX 返回的识别结果格式异常，未修改剪贴板。"
        case .emptyResult: return "所选区域中未识别出内容，请检查套索范围。"
        case .documentImage: return "区域中包含段落文字，请将识别内容切换为“文字与公式”。"
        case .responseTooLarge: return "识别结果过大，请缩小套索区域。"
        case .timeout: return "识别请求超时，请检查网络后再试。"
        case .network: return "无法连接 SimpleTeX，请检查网络后再试。"
        case .clipboard: return "已识别，但无法写入系统剪贴板，请再次尝试。"
        }
    }
}

nonisolated protocol OCRRecognizing: Sendable {
    func recognize(png: Data, configuration: OCRConfiguration, apiKey: String) async throws -> String
}

actor SimpleTeXOCRService: OCRRecognizing {
    nonisolated static let maximumImageBytes = 10_000_000
    private let transport: any OCRHTTPTransport

    init(transport: any OCRHTTPTransport = URLSessionOCRTransport()) { self.transport = transport }

    func recognize(png: Data, configuration: OCRConfiguration, apiKey: String) async throws -> String {
        try Task.checkCancellation()
        guard configuration.provider == .simpletex else { throw OCRRecognitionError.unsupportedProvider }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw OCRRecognitionError.missingKey }
        guard key.utf8.count <= 8192, key.unicodeScalars.allSatisfy({ $0.value >= 33 && $0.value <= 126 }) else {
            throw OCRRecognitionError.invalidKey
        }
        guard png.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { throw OCRRecognitionError.invalidImage }
        guard png.count <= Self.maximumImageBytes else { throw OCRRecognitionError.imageTooLarge }
        let request = try makeRequest(png: png, configuration: configuration, key: key)
        let response: OCRHTTPResponse
        do { response = try await transport.send(request) }
        catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw error.code == .timedOut ? OCRRecognitionError.timeout : OCRRecognitionError.network
        }
        try Task.checkCancellation()
        guard (200..<300).contains(response.statusCode) else { throw Self.httpError(response.statusCode) }
        guard response.data.count <= URLSessionOCRTransport.maximumResponseBytes else { throw OCRRecognitionError.responseTooLarge }
        guard let result = try? JSONDecoder().decode(Response.self, from: response.data) else { throw OCRRecognitionError.invalidResponse }
        guard result.status else { throw Self.providerError(result.errInfo?.errType) }
        let output: String
        if configuration.recognitionMode == .formula {
            guard let latex = result.res?.latex else { throw OCRRecognitionError.invalidResponse }
            let raw = latex.trimmingCharacters(in: .whitespacesAndNewlines)
            try Self.validateOutput(raw)
            output = configuration.formulaFormat.wrap(raw)
        } else {
            guard let content = result.res?.content ?? result.res?.markdown else { throw OCRRecognitionError.invalidResponse }
            try Self.validateOutput(content)
            output = content
        }
        return output
    }

    private func makeRequest(png: Data, configuration: OCRConfiguration, key: String) throws -> URLRequest {
        let path = configuration.recognitionMode == .formula ? "latex_ocr" : "simpletex_ocr"
        var request = URLRequest(url: URL(string: "https://server.simpletex.cn/api/\(path)")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue(key, forHTTPHeaderField: "token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let boundary = "Paper-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        func append(_ string: String) { body.append(contentsOf: string.utf8) }
        if configuration.recognitionMode == .document {
            let wrappers = String(decoding: try JSONEncoder().encode(configuration.formulaFormat.delimiters), as: UTF8.self)
            for (name, value) in [("rec_mode", "document"), ("inline_formula_wrapper", wrappers), ("isolated_formula_wrapper", wrappers)] {
                append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
            }
        }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"region.png\"\r\nContent-Type: image/png\r\n\r\n")
        body.append(png)
        append("\r\n--\(boundary)--\r\n")
        request.httpBody = body
        return request
    }

    nonisolated private static func validateOutput(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "[EMPTY]" else { throw OCRRecognitionError.emptyResult }
        guard trimmed != "[DOCIMG]" else { throw OCRRecognitionError.documentImage }
        guard value.utf8.count <= 250_000 else { throw OCRRecognitionError.responseTooLarge }
    }

    nonisolated private static func httpError(_ status: Int) -> OCRRecognitionError {
        switch status {
        case 401, 403: return .unauthorized
        case 402: return .insufficientCredit
        case 413: return .imageTooLarge
        case 429: return .rateLimited
        case 500...599: return .serviceUnavailable
        default: return .http(status)
        }
    }

    nonisolated private static func providerError(_ code: String?) -> OCRRecognitionError {
        switch code {
        case "req_unauthorized": return .unauthorized
        case "resource_no_valid": return .insufficientCredit
        case "exceed_max_qps", "exceed_max_ccy": return .rateLimited
        case "image_oversize": return .imageTooLarge
        case "image_missing", "image_proc_error": return .invalidImage
        default: return .serviceUnavailable
        }
    }

    nonisolated private struct Response: Decodable, Sendable {
        struct Result: Decodable, Sendable { let latex: String?; let content: String?; let markdown: String? }
        struct ErrorInfo: Decodable, Sendable { let errType: String? }
        let status: Bool
        let res: Result?
        let errInfo: ErrorInfo?
        private enum CodingKeys: String, CodingKey { case status, res; case errInfo = "err_info" }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            status = try values.decode(Bool.self, forKey: .status)
            res = status ? try values.decodeIfPresent(Result.self, forKey: .res) : nil
            errInfo = try? values.decodeIfPresent(ErrorInfo.self, forKey: .errInfo)
        }
    }
}
