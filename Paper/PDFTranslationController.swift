import PDFKit
import SwiftUI

final class PDFTranslationController: NSObject, NSPopoverDelegate {
    private weak var host: PDFView?
    private let service: any TextTranslating
    private let activeProvider: () -> TranslationProvider?
    private let credentials: (TranslationProvider) async throws -> TranslationCredentials?
    private var request: Task<Void, Never>?
    private var popover: NSPopover?
    private var anchor: CGRect = .zero
    private var generation = UUID()

    init(host: PDFView, service: any TextTranslating = BaiduTranslationService(),
         activeProvider: @escaping () -> TranslationProvider? = { TranslationPreferences.activeProvider },
         credentials: @escaping (TranslationProvider) async throws -> TranslationCredentials? = {
             try await TranslationCredentialStore.shared.credentials(for: $0)
         }) {
        self.host = host
        self.service = service
        self.activeProvider = activeProvider
        self.credentials = credentials
    }

    deinit { request?.cancel() }

    func target(at point: CGPoint) -> (text: String, anchor: CGRect)? {
        guard let host, host.bounds.contains(point),
              let document = host.document, let page = host.page(for: point, nearest: false),
              let selection = host.currentSelection, let text = selection.string,
              text.rangeOfCharacter(from: .letters) != nil else { return nil }
        let pagePoint = host.convert(point, to: page)
        let lines = selection.selectionsByLine().compactMap { line -> CGRect? in
            guard line.pages.contains(where: { $0 === page }), page.document === document else { return nil }
            let rect = line.bounds(for: page)
            return rect.isEmpty ? nil : rect
        }
        guard lines.contains(where: { $0.insetBy(dx: -3, dy: -3).contains(pagePoint) }) else { return nil }
        let selectionRect = lines.map { host.convert($0, from: page) }.reduce(CGRect.null) { $0.union($1) }
        let visibleAnchor = selectionRect.intersection(host.visibleRect)
        guard !visibleAnchor.isEmpty else { return nil }
        return (text, visibleAnchor)
    }

    func translate(_ text: String, at rect: CGRect) {
        dismiss()
        guard let host, let document = host.document, host.window != nil else { return }
        anchor = rect
        guard let provider = activeProvider() else {
            show(title: "翻译", message: "请先在「翻译 API」中启用一个接口。", offersSettings: true)
            return
        }
        let token = generation
        show(message: nil)
        request = Task { [weak self, weak document, service, credentials] in
            do {
                guard let key = try await credentials(provider) else { throw TranslationError.credentials }
                try Task.checkCancellation()
                let result = try await service.translate(text, provider: provider, credentials: key)
                guard let self, self.generation == token, !Task.isCancelled else { return }
                guard let document, self.host?.document === document, self.activeProvider() == provider else {
                    self.dismiss()
                    return
                }
                self.request = nil
                self.show(message: result)
            } catch {
                guard let self, self.generation == token, !Task.isCancelled else { return }
                guard let document, self.host?.document === document, self.activeProvider() == provider else {
                    self.dismiss()
                    return
                }
                self.request = nil
                let message = (error as? TranslationError)?.localizedDescription
                    ?? (error as? OCRCredentialError)?.localizedDescription ?? TranslationError.network.localizedDescription
                self.show(title: "翻译未完成", message: message, offersSettings: true)
            }
        }
    }

    func dismiss() {
        generation = UUID()
        request?.cancel()
        request = nil
        let previous = popover
        popover = nil
        previous?.close()
    }

    func popoverDidClose(_ notification: Notification) {
        guard notification.object as? NSPopover === popover else { return }
        popover = nil
        dismiss()
    }

    private func show(title: String? = nil, message: String?, offersSettings: Bool = false) {
        guard let host, host.window != nil else { dismiss(); return }
        let popup: NSPopover
        if let popover { popup = popover }
        else {
            popup = NSPopover()
            popup.behavior = .transient
            popup.animates = false
            popup.delegate = self
            popover = popup
        }
        let width = min(380, max(240, host.bounds.width - 24))
        let textHeight = message.map {
            ceil(($0 as NSString).boundingRect(with: CGSize(width: width - 32, height: 10_000),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.systemFont(ofSize: 16)]).height)
        } ?? 23
        let height = min(220, max(28, textHeight + 6))
        let content = TranslationPopup(title: title, message: message, textHeight: height,
                                       openSettings: offersSettings ? { [weak self, weak host] in
            let parent = host?.window
            self?.dismiss()
            TranslationSettingsWindow.shared.present(relativeTo: parent)
        } : nil)
        let totalHeight = height + (offersSettings ? 84 : 24)
        popup.contentViewController = NSHostingController(rootView: content.frame(width: width, height: totalHeight))
        popup.contentSize = CGSize(width: width, height: totalHeight)
        if !popup.isShown {
            popup.show(relativeTo: anchor, of: host, preferredEdge: .maxY)
        }
    }
}

private struct TranslationPopup: View {
    let title: String?
    let message: String?
    let textHeight: CGFloat
    let openSettings: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary) }
            if let message {
                ScrollView {
                    Text(message).font(.system(size: 16)).foregroundStyle(Color(nsColor: .labelColor))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: textHeight)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在翻译…").font(.system(size: 14))
                }
                .frame(height: textHeight)
            }
            if let openSettings { Button("翻译 API 设置", action: openSettings) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
