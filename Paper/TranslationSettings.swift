import Security
import SwiftUI

actor TranslationCredentialStore {
    static let shared = TranslationCredentialStore()
    private let service: String

    init(service: String = "com.paper.translation-api.v2") { self.service = service }

    func credentials(for provider: TranslationProvider) async throws -> TranslationCredentials? {
        try load()[provider.rawValue]
    }

    func load() throws -> [String: TranslationCredentials] {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [:] }
        guard status == errSecSuccess else { throw OCRCredentialError.keychain(status) }
        guard let data = result as? Data else { throw OCRCredentialError.invalidData }
        return try JSONDecoder().decode([String: TranslationCredentials].self, from: data)
    }

    func save(_ credentials: [String: TranslationCredentials]) throws {
        if credentials.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw OCRCredentialError.keychain(status)
            }
            return
        }
        let value = try JSONEncoder().encode(credentials)
        let request = query
        let updated = SecItemUpdate(request as CFDictionary, [kSecValueData as String: value] as CFDictionary)
        if updated == errSecItemNotFound {
            var item = request
            item[kSecValueData as String] = value
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw OCRCredentialError.keychain(added) }
        } else if updated != errSecSuccess {
            throw OCRCredentialError.keychain(updated)
        }
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "profiles",
         kSecAttrSynchronizable as String: false]
    }
}

enum TranslationPreferences {
    static let activeProviderKey = "Paper.Translation.ActiveProvider.v2"

    static var activeProvider: TranslationProvider? {
        UserDefaults.standard.string(forKey: activeProviderKey).flatMap(TranslationProvider.init(rawValue:))
    }
}

final class TranslationSettingsWindow: NSWindowController {
    static let shared = TranslationSettingsWindow()

    private init() {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 510, height: 340),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "翻译 API"
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.fullScreenAuxiliary]
        super.init(window: panel)
    }

    required init?(coder: NSCoder) { nil }

    func present(relativeTo parent: NSWindow?) {
        guard let window else { return }
        if !window.isVisible {
            let controller = NSHostingController(rootView: TranslationSettingsView(close: { [weak self] in
                self?.close()
            }))
            controller.sizingOptions = []
            window.contentViewController = controller
            window.setContentSize(CGSize(width: 510, height: 305))
            if let parent {
                let size = window.frame.size
                var origin = CGPoint(x: parent.frame.midX - size.width / 2, y: parent.frame.midY - size.height / 2)
                if let screen = parent.screen?.visibleFrame {
                    origin.x = max(screen.minX, min(origin.x, screen.maxX - size.width))
                    origin.y = max(screen.minY, min(origin.y, screen.maxY - size.height))
                }
                window.setFrameOrigin(origin)
            } else {
                window.center()
            }
        }
        window.makeKeyAndOrderFront(nil)
    }
}

private struct TranslationSettingsView: View {
    let close: () -> Void
    @State private var activeProvider = TranslationPreferences.activeProvider
    @State private var editingProvider = TranslationPreferences.activeProvider ?? .baiduText
    @State private var drafts: [String: TranslationCredentials] = [:]
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Form {
                Picker("启用的接口", selection: $activeProvider) {
                    Text("全部关闭").tag(nil as TranslationProvider?)
                    ForEach(TranslationProvider.allCases) { Text($0.title).tag(Optional($0)) }
                }
                .onChange(of: activeProvider) { _, newValue in
                    if let newValue { editingProvider = newValue }
                }

                Picker("编辑接口", selection: $editingProvider) {
                    ForEach(TranslationProvider.allCases) { Text($0.title).tag($0) }
                }
                if editingProvider == .baiduText {
                    TextField("APP ID", text: field(\.appID))
                        .textContentType(.username)
                }
                SecureField(editingProvider == .baiduText ? "密钥" : "API Key", text: field(\.apiKey))
                Link("在百度查看凭据", destination: editingProvider.credentialURL)
            }
            .disabled(!loaded || saving)

            Text("点选「翻译」时，Paper 会把选中的文字发送给启用的接口。密钥保存在 macOS 钥匙串。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("取消", action: close).keyboardShortcut(.cancelAction).disabled(saving)
                Button("保存", action: save).keyboardShortcut(.defaultAction).disabled(!loaded || saving)
            }
        }
        .padding(24)
        .frame(width: 510, height: 305)
        .task { await load() }
        .alert("翻译 API", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            if !loaded { Button("重试") { Task { await load() } } }
            Button("确定", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func field(_ key: WritableKeyPath<TranslationCredentials, String>) -> Binding<String> {
        let provider = editingProvider.rawValue
        return Binding(get: { drafts[provider]?[keyPath: key] ?? "" }, set: {
            drafts[provider, default: TranslationCredentials()][keyPath: key] = $0
        })
    }

    private func load() async {
        do {
            drafts = try await TranslationCredentialStore.shared.load()
            loaded = true
        } catch {
            self.error = (error as? OCRCredentialError)?.localizedDescription ?? "无法读取翻译凭据。"
        }
    }

    private func save() {
        let credentials = drafts.mapValues {
            TranslationCredentials(appID: $0.appID.trimmingCharacters(in: .whitespacesAndNewlines),
                                   apiKey: $0.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
        }.filter { !$0.value.appID.isEmpty || !$0.value.apiKey.isEmpty }
        if let activeProvider, credentials[activeProvider.rawValue]?.isComplete(for: activeProvider) != true {
            error = "请补全「\(activeProvider.title)」的凭据，或选择全部关闭。"
            return
        }
        guard credentials.values.allSatisfy({
            ($0.appID.isEmpty || $0.appID.utf8.allSatisfy { (48...57).contains($0) }) &&
            $0.appID.utf8.count <= 64 && $0.apiKey.utf8.count <= 8192 &&
            $0.apiKey.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        }) else {
            error = "APP ID 应为数字，密钥不能包含空格或换行。"
            return
        }
        let enabled = activeProvider?.rawValue
        saving = true
        Task {
            do {
                try await TranslationCredentialStore.shared.save(credentials)
                UserDefaults.standard.set(enabled, forKey: TranslationPreferences.activeProviderKey)
                close()
            } catch {
                self.error = (error as? OCRCredentialError)?.localizedDescription ?? "无法保存翻译凭据。"
            }
            saving = false
        }
    }
}
