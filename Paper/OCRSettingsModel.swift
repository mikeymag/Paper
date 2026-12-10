import Foundation
import Combine

enum OCRSettingsSection: CaseIterable {
    case api, format
    var title: String { self == .api ? "API" : "格式" }
    var symbol: String { self == .api ? "key" : "curlybraces" }
}

final class OCRSettingsModel: ObservableObject {
    static let defaultsKey = OCRConfiguration.defaultsKey
    @Published private(set) var configuration: OCRConfiguration
    @Published private(set) var selectedSection: OCRSettingsSection = .api
    @Published var apiKey = ""
    @Published var revealsKey = false
    @Published private(set) var isLoadingKey = false
    @Published private(set) var isSaving = false
    @Published var errorMessage: String?
    private let defaults: UserDefaults
    private let vault: any OCRCredentialVault
    private var originals: [OCRProvider: String] = [:]
    private var drafts: [OCRProvider: String] = [:]
    private var generation = UUID()
    private var loadTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, vault: any OCRCredentialVault = KeychainOCRCredentialVault()) {
        self.defaults = defaults
        self.vault = vault
        configuration = Self.loadConfiguration(from: defaults)
    }

    static func loadConfiguration(from defaults: UserDefaults = .standard) -> OCRConfiguration {
        OCRConfiguration.load(from: defaults)
    }

    func beginEditing() {
        guard !isSaving else { return }
        discardDrafts()
        configuration = Self.loadConfiguration(from: defaults)
        selectedSection = .api
        loadKey()
    }

    func discardDrafts() {
        guard !isSaving else { return }
        generation = UUID()
        loadTask?.cancel()
        loadTask = nil
        originals.removeAll()
        drafts.removeAll()
        apiKey = ""
        revealsKey = false
        isLoadingKey = false
        errorMessage = nil
    }

    func selectSection(_ section: OCRSettingsSection) {
        guard !isSaving else { return }
        selectedSection = section
        revealsKey = false
    }

    func selectProvider(_ provider: OCRProvider) {
        guard !isSaving, provider != configuration.provider else { return }
        retainCurrentDraft()
        configuration.provider = provider
        revealsKey = false
        errorMessage = nil
        loadKey()
    }

    func selectFormat(_ format: OCRFormulaFormat) {
        guard !isSaving else { return }
        configuration.formulaFormat = format
    }

    func selectRecognitionMode(_ mode: OCRRecognitionMode) {
        guard !isSaving else { return }
        configuration.recognitionMode = mode
    }

    var canEditKey: Bool { !isLoadingKey && originals[configuration.provider] != nil }

    func retryKeyLoad() {
        guard !isSaving else { return }
        errorMessage = nil
        loadKey()
    }

    private func retainCurrentDraft() {
        guard !isLoadingKey, originals[configuration.provider] != nil else { return }
        drafts[configuration.provider] = apiKey
    }

    private func loadKey() {
        generation = UUID()
        let token = generation, provider = configuration.provider
        loadTask?.cancel()
        apiKey = ""
        if let draft = drafts[provider] { apiKey = draft; isLoadingKey = false; return }
        isLoadingKey = true
        loadTask = Task { [weak self, vault] in
            do {
                let key = try await vault.read(for: provider) ?? ""
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.originals[provider] = key
                self.drafts[provider] = key
                self.apiKey = key
                self.isLoadingKey = false
            } catch {
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.isLoadingKey = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func save(onSuccess: @escaping () -> Void) {
        guard !isSaving, !isLoadingKey else { return }
        retainCurrentDraft()
        var changes: [OCRProvider: String] = [:]
        for (provider, value) in drafts {
            let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard key.utf8.count <= 8192, key.rangeOfCharacter(from: .newlines) == nil else {
                errorMessage = "API key 不能包含换行，且长度不能超过 8192 字节。"
                return
            }
            if key != originals[provider] { changes[provider] = key }
        }
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        isSaving = true
        errorMessage = nil
        Task { [weak self, vault] in
            do {
                try await vault.apply(changes)
                guard let self else { return }
                self.defaults.set(data, forKey: Self.defaultsKey)
                self.isSaving = false
                self.discardDrafts()
                onSuccess()
            } catch {
                guard let self else { return }
                self.isSaving = false
                self.errorMessage = error.localizedDescription
            }
        }
    }
}
