import Foundation
import Security

protocol OCRCredentialVault: Actor {
    func read(for provider: OCRProvider) throws -> String?
    func apply(_ changes: [OCRProvider: String]) throws
}

enum OCRCredentialError: LocalizedError {
    case keychain(OSStatus)
    case invalidData
    case rollbackFailed

    var errorDescription: String? {
        switch self {
        case .keychain(let status):
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "错误代码 \(status)"
            return "无法访问 macOS 钥匙串。\n\(detail)"
        case .invalidData: return "钥匙串中的 API key 无法读取，原有密钥未被替换。"
        case .rollbackFailed: return "保存密钥失败，部分密钥未能还原。请检查各提供商的 API key。"
        }
    }
}

actor KeychainOCRCredentialVault: OCRCredentialVault {
    private let service: String

    // Do not import credentials saved by the development builds.
    init(service: String = "com.paper.ocr-api.v2") { self.service = service }

    func read(for provider: OCRProvider) throws -> String? {
        var query = query(for: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw OCRCredentialError.keychain(status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else { throw OCRCredentialError.invalidData }
        return key
    }

    func apply(_ changes: [OCRProvider: String]) throws {
        let providers = OCRProvider.allCases.filter { changes[$0] != nil }
        var originals: [OCRProvider: String] = [:]
        for provider in providers { originals[provider] = try read(for: provider) ?? "" }
        var applied: [OCRProvider] = []
        do {
            for provider in providers {
                try write(changes[provider]!, for: provider)
                applied.append(provider)
            }
        } catch {
            var rollbackFailed = false
            for provider in applied.reversed() {
                do { try write(originals[provider] ?? "", for: provider) }
                catch { rollbackFailed = true }
            }
            if rollbackFailed { throw OCRCredentialError.rollbackFailed }
            throw error
        }
    }

    private func query(for provider: OCRProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: provider.rawValue,
         kSecAttrSynchronizable as String: false]
    }

    private func write(_ key: String, for provider: OCRProvider) throws {
        let query = query(for: provider)
        if key.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw OCRCredentialError.keychain(status) }
            return
        }
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw OCRCredentialError.keychain(added) }
        } else if status != errSecSuccess { throw OCRCredentialError.keychain(status) }
    }
}
