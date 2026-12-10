import CryptoKit
import Foundation

nonisolated enum TranslationProvider: String, CaseIterable, Identifiable, Sendable {
    case baiduText, baiduModel

    var id: Self { self }
    var title: String { self == .baiduText ? "百度通用文本翻译" : "百度大模型文本翻译" }
    var credentialURL: URL {
        URL(string: self == .baiduText
            ? "https://fanyi-api.baidu.com/manage/developer"
            : "https://fanyi-api.baidu.com/manage/apiKey")!
    }
}

nonisolated struct TranslationCredentials: Codable, Equatable, Sendable {
    var appID = ""
    var apiKey = ""

    func isComplete(for provider: TranslationProvider) -> Bool {
        !apiKey.isEmpty && (provider == .baiduModel || !appID.isEmpty)
    }
}

nonisolated enum TranslationError: LocalizedError {
    case credentials, empty, tooLong, invalidResponse, unauthorized, notEnabled
    case rateLimited, balance, invalidIP, timeout, network, service(Int)

    var errorDescription: String? {
        switch self {
        case .credentials: return "请在「翻译 API」中填写并启用对应接口。"
        case .empty: return "选中的内容没有可翻译的文字。"
        case .tooLong: return "所选文字超过 1000 字符，请缩小选区再试。"
        case .invalidResponse: return "百度返回了无法读取的译文，请重试。"
        case .unauthorized: return "百度翻译鉴权失败，请核对所选接口和对应的凭据。"
        case .notEnabled: return "百度尚未开通所选接口，请在百度翻译控制台确认服务状态。"
        case .rateLimited: return "翻译请求过于频繁，请稍后再试。"
        case .balance: return "百度账户的额度或余额不足。"
        case .invalidIP: return "当前网络不在百度控制台的 IP 白名单内。"
        case .timeout: return "翻译请求超时，请重试。"
        case .network: return "无法连接百度翻译，请检查网络后重试。"
        case .service(let code): return "百度翻译暂时无法完成请求（\(code)）。"
        }
    }
}

nonisolated struct TranslationInput {
    let text: String
    let source: String
    let target: String
    let isMixed: Bool

    init(_ selection: String) throws {
        text = selection.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard text.rangeOfCharacter(from: .letters) != nil else { throw TranslationError.empty }
        guard text.unicodeScalars.count <= 1_000 else { throw TranslationError.tooLong }
        let hasHan = text.range(of: #"\p{Han}"#, options: .regularExpression) != nil
        let hasLatin = text.range(of: #"\p{Latin}"#, options: .regularExpression) != nil
        isMixed = hasHan && hasLatin
        let toEnglish = hasHan && !hasLatin
        source = toEnglish ? "zh" : "en"
        target = toEnglish ? "en" : "zh"
    }
}

nonisolated protocol TextTranslating: Sendable {
    func translate(_ text: String, provider: TranslationProvider, credentials: TranslationCredentials) async throws -> String
}

nonisolated struct BaiduTranslationService: TextTranslating {
    private let transport: any OCRHTTPTransport

    init(transport: any OCRHTTPTransport = URLSessionOCRTransport()) { self.transport = transport }

    func translate(_ selection: String, provider: TranslationProvider, credentials: TranslationCredentials) async throws -> String {
        let input = try TranslationInput(selection)
        let request = try Self.makeRequest(input, provider: provider, credentials: credentials)
        do {
            let response = try await transport.send(request)
            try Task.checkCancellation()
            return try Self.decode(response)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TranslationError {
            throw error
        } catch let error as URLError where error.code == .timedOut {
            throw TranslationError.timeout
        } catch {
            throw TranslationError.network
        }
    }

    static func makeRequest(_ input: TranslationInput, provider: TranslationProvider,
                            credentials: TranslationCredentials, salt: String = UUID().uuidString) throws -> URLRequest {
        guard credentials.isComplete(for: provider),
              credentials.apiKey.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw TranslationError.credentials
        }
        let base = "https://fanyi-api.baidu.com"
        let path = provider == .baiduText ? "/api/trans/vip/translate" : "/ait/api/agent/text/translate"
        var request = URLRequest(url: URL(string: base + path)!, timeoutInterval: 18)
        request.httpMethod = "POST"
        var fields = ["q": input.text, "from": input.source, "to": input.target]
        if provider == .baiduModel {
            request.setValue("Bearer \(credentials.apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if input.isMixed { fields["reference"] = "保留已有中文，将英文内容翻译成简体中文。" }
            request.httpBody = try JSONEncoder().encode(fields)
        } else {
            let signatureInput = Data((credentials.appID + input.text + salt + credentials.apiKey).utf8)
            let digest = Insecure.MD5.hash(data: signatureInput).map { String(format: "%02x", $0) }.joined()
            fields["appid"] = credentials.appID
            fields["salt"] = salt
            fields["sign"] = digest
            let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            let body = fields.sorted(by: { $0.key < $1.key }).map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: unreserved)!)"
            }.joined(separator: "&")
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
        }
        return request
    }

    private struct Reply: Decodable {
        struct Segment: Decodable { let dst: String }
        struct Payload: Decodable {
            let trans_result: [Segment]?
            let translated: String?
        }
        let code: Int?
        let payload: Payload
        let data: Payload?

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            code = (try? fields.decode(Int.self, forKey: .errorCode))
                ?? (try? fields.decode(String.self, forKey: .errorCode)).flatMap(Int.init)
            payload = try Payload(from: decoder)
            data = try? fields.decodeIfPresent(Payload.self, forKey: .data)
        }

        private enum CodingKeys: String, CodingKey { case errorCode = "error_code", data }
    }

    static func decode(_ response: OCRHTTPResponse) throws -> String {
        if [401, 403].contains(response.statusCode) { throw TranslationError.unauthorized }
        if response.statusCode == 429 { throw TranslationError.rateLimited }
        guard (200..<300).contains(response.statusCode) else { throw TranslationError.service(response.statusCode) }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: response.data) else {
            throw TranslationError.invalidResponse
        }
        if let code = reply.code, code != 0, code != 52000 {
            switch code {
            case 52001: throw TranslationError.timeout
            case 52003, 58002, 90107: throw TranslationError.notEnabled
            case 54001: throw TranslationError.unauthorized
            case 54003, 54005: throw TranslationError.rateLimited
            case 54004: throw TranslationError.balance
            case 58000: throw TranslationError.invalidIP
            default: throw TranslationError.service(code)
            }
        }
        for payload in [reply.data, reply.payload].compactMap({ $0 }) {
            let value = (payload.trans_result?.map(\.dst).joined(separator: "\n") ?? payload.translated ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        throw TranslationError.invalidResponse
    }
}
