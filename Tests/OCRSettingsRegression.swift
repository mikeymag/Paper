import AppKit
import SwiftUI

enum TestVaultError: LocalizedError {
    case denied
    var errorDescription: String? { "Test credential access denied" }
}

actor TestOCRCredentialVault: OCRCredentialVault {
    private var keys: [OCRProvider: String] = [.simpletex: "test-simpletex-key", .mathpix: "test-mathpix-key",
        .openai: "test-openai-key", .gemini: "test-gemini-key"]
    private var denyReads = false
    private var denyWrites = false
    func setReadFailure(_ value: Bool) { denyReads = value }
    func setWriteFailure(_ value: Bool) { denyWrites = value }
    func values() -> [OCRProvider: String] { keys }
    func read(for provider: OCRProvider) throws -> String? {
        Thread.sleep(forTimeInterval: 0.025)
        if denyReads { throw TestVaultError.denied }
        return keys[provider]
    }
    func apply(_ changes: [OCRProvider: String]) throws {
        if denyWrites { throw TestVaultError.denied }
        for (provider, value) in changes { keys[provider] = value.isEmpty ? nil : value }
    }
}

@main struct OCRSettingsRegression {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let suite = "Paper-OCR-test-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let vault = TestOCRCredentialVault()
        let model = OCRSettingsModel(defaults: defaults, vault: vault)
        func wait(_ predicate: () -> Bool) async throws {
            let deadline = Date(timeIntervalSinceNow: 8)
            while !predicate(), Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
            precondition(predicate(), "Timed out waiting for asynchronous credential operation")
        }
        precondition(model.configuration == OCRConfiguration())
        model.beginEditing()
        try await wait { !model.isLoadingKey }
        precondition(model.apiKey == "test-simpletex-key" && model.canEditKey && !model.revealsKey)
        model.apiKey = "  edited-simpletex-key  "
        model.selectProvider(.mathpix)
        try await wait { !model.isLoadingKey }
        precondition(model.apiKey == "test-mathpix-key")
        model.apiKey = ""
        model.selectProvider(.simpletex)
        precondition(model.apiKey == "  edited-simpletex-key  ", "Provider switches must retain unsaved drafts separately")
        model.selectProvider(.mathpix)
        model.selectFormat(.display)
        model.selectRecognitionMode(.document)
        var saved = false
        model.save { saved = true }
        try await wait { saved }
        let keys = await vault.values()
        precondition(keys[.simpletex] == "edited-simpletex-key" && keys[.mathpix] == nil && keys[.openai] == "test-openai-key")
        let stored = OCRSettingsModel.loadConfiguration(from: defaults)
        precondition(stored.provider == .mathpix && stored.formulaFormat == .display && stored.recognitionMode == .document)
        let preferenceData = defaults.data(forKey: OCRSettingsModel.defaultsKey)!
        let preferenceText = String(data: preferenceData, encoding: .utf8)!
        precondition(!preferenceText.contains("edited-simpletex-key") && !preferenceText.contains("apiKey"), "Secrets must never be written to preferences")
        precondition(model.apiKey.isEmpty && !model.revealsKey)
        model.beginEditing()
        try await wait { !model.isLoadingKey }
        model.selectProvider(.gemini)
        try await wait { !model.isLoadingKey }
        model.apiKey = "unsaved-secret"
        model.revealsKey = true
        model.selectSection(.format)
        precondition(!model.revealsKey)
        model.selectFormat(.bare)
        model.discardDrafts()
        model.beginEditing()
        try await wait { !model.isLoadingKey }
        precondition(model.configuration == stored && model.apiKey.isEmpty, "Cancel must retain the saved configuration and clear secrets")
        model.selectProvider(.simpletex)
        model.selectProvider(.gemini)
        model.selectProvider(.openai)
        try await wait { !model.isLoadingKey }
        precondition(model.configuration.provider == .openai && model.apiKey == "test-openai-key", "Stale credential reads must not overwrite a newly selected provider")
        model.apiKey = "invalid\nkey"
        model.save { preconditionFailure("Invalid credentials must not save") }
        precondition(model.errorMessage != nil && !model.isSaving)
        model.apiKey = "replacement-openai"
        await vault.setWriteFailure(true)
        model.save { preconditionFailure("Failed credential writes must not save preferences") }
        try await wait { !model.isSaving }
        precondition(model.errorMessage != nil && model.apiKey == "replacement-openai")
        precondition(OCRSettingsModel.loadConfiguration(from: defaults) == stored)
        await vault.setWriteFailure(false)
        await vault.setReadFailure(true)
        model.beginEditing()
        try await wait { !model.isLoadingKey }
        precondition(!model.canEditKey && model.errorMessage != nil)
        await vault.setReadFailure(false)
        model.retryKeyLoad()
        try await wait { !model.isLoadingKey }
        precondition(model.canEditKey && model.errorMessage == nil)

        let mixed = OCRRecognizedContent(segments: [.text("Given "), .formula("a^2+b^2=c^2"),
            .text(", consider\n"), .formula("\\sum_{i=1}^{n}i"), .text(". 原文保持不变。")])
        precondition(mixed.formatted(using: .bare) == "Given a^2+b^2=c^2, consider\n\\sum_{i=1}^{n}i. 原文保持不变。")
        precondition(mixed.formatted(using: .inline) == "Given $a^2+b^2=c^2$, consider\n$\\sum_{i=1}^{n}i$. 原文保持不变。")
        precondition(mixed.formatted(using: .display) == "Given \\[a^2+b^2=c^2\\], consider\n\\[\\sum_{i=1}^{n}i\\]. 原文保持不变。")
        precondition(OCRFormulaFormat.inline.wrap("").isEmpty)
        model.discardDrafts()
        let controller = OCRSettingsWindowController(model: model)
        controller.showSettings()
        let window = controller.window!
        if let visibleFrame = NSScreen.main?.visibleFrame {
            precondition(visibleFrame.contains(window.frame), "Settings must open inside the visible screen")
            precondition(abs(visibleFrame.midX - window.frame.midX) < 1 && abs(visibleFrame.midY - window.frame.midY) < 1,
                         "Settings without a parent must open in the screen center")
        }
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        try await wait { !model.isLoadingKey }
        model.apiKey = "window-draft"
        controller.showSettings()
        precondition(model.apiKey == "window-draft", "Showing an open window must not discard edits")
        model.selectProvider(.simpletex)
        try await wait { !model.isLoadingKey }
        for size in [CGSize(width: 680, height: 408), CGSize(width: 760, height: 460), CGSize(width: 1000, height: 600)] {
            window.setContentSize(size)
            window.appearance = NSAppearance(named: .aqua)
            for section in OCRSettingsSection.allCases {
                model.selectSection(section)
                window.contentView!.layoutSubtreeIfNeeded()
                try await Task.sleep(nanoseconds: 100_000_000)
                let host = window.contentView!
                precondition(abs(host.bounds.width - size.width) < 1 && abs(host.bounds.height - size.height) < 1)
                let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: bitmap)
                precondition(bitmap.pixelsWide >= Int(size.width) && bitmap.pixelsHigh >= Int(size.height))
                try bitmap.representation(using: .png, properties: [:])!.write(to:
                    URL(fileURLWithPath: "/tmp/Paper-ocr-\(section.title)-\(Int(size.width)).png"))
            }
        }
        controller.close()
        precondition(model.apiKey.isEmpty && !model.revealsKey && !window.isVisible,
                     "Closing settings must remove unsaved secrets from the model")
        controller.showSettings()
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        try await wait { !model.isLoadingKey }
        precondition(model.configuration == stored && model.apiKey.isEmpty,
                     "Reopening must restore saved preferences instead of the canceled window draft")
        controller.close()
        print("PASS: isolated provider credentials, async switching, save/cancel and reopen, secure preferences, credential failure handling, mixed text/formula formatting, window lifecycle and three layout sizes")
    }
}
