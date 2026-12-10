import AppKit
import PDFKit

final class OCRRecognitionController {
    enum State: Equatable {
        case idle, recognizing, copied
        case failed(String, needsSettings: Bool)
    }

    private(set) var state: State = .idle
    var isRecognizing: Bool { state == .recognizing }
    private weak var host: PDFView?
    private let service: any OCRRecognizing
    private let vault: any OCRCredentialVault
    private let configuration: () -> OCRConfiguration
    private let pasteboard: NSPasteboard
    private let onOpenSettings: () -> Void
    private var task: Task<Void, Never>?
    private var dismissalTask: Task<Void, Never>?
    private var generation = UUID()
    private var statusView: OCRRecognitionStatusView?

    init(host: PDFView, service: any OCRRecognizing = SimpleTeXOCRService(),
         vault: any OCRCredentialVault = KeychainOCRCredentialVault(),
         configuration: @escaping () -> OCRConfiguration = { OCRConfiguration.load() },
         pasteboard: NSPasteboard = .general, onOpenSettings: @escaping () -> Void = {}) {
        self.host = host
        self.service = service
        self.vault = vault
        self.configuration = configuration
        self.pasteboard = pasteboard
        self.onOpenSettings = onOpenSettings
    }

    deinit { task?.cancel(); dismissalTask?.cancel() }

    func recognize(_ snapshot: PDFRegionSnapshot) {
        guard !isRecognizing, let document = host?.document else { return }
        cancel()
        let config = configuration()
        guard config.provider == .simpletex else {
            setState(.failed(OCRRecognitionError.unsupportedProvider.localizedDescription, needsSettings: true))
            return
        }
        guard snapshot.isValid else {
            setState(.failed(OCRRecognitionError.invalidImage.localizedDescription, needsSettings: false))
            return
        }
        let token = generation
        setState(.recognizing)
        task = Task { [weak self, weak document, service, vault] in
            do {
                let key = try await vault.read(for: config.provider) ?? ""
                try Task.checkCancellation()
                let text = try await service.recognize(png: snapshot.png, configuration: config, apiKey: key)
                try Task.checkCancellation()
                guard let self, self.generation == token else { return }
                guard let document, self.host?.document === document, self.host?.window?.isVisible == true else {
                    self.cancel()
                    return
                }
                let item = NSPasteboardItem()
                guard item.setString(text, forType: .string) else { throw OCRRecognitionError.clipboard }
                self.pasteboard.clearContents()
                guard self.pasteboard.writeObjects([item]) else { throw OCRRecognitionError.clipboard }
                self.task = nil
                self.setState(.copied)
                self.dismissalTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    guard !Task.isCancelled, let self, self.generation == token else { return }
                    self.setState(.idle)
                }
            } catch is CancellationError {
                guard let self, self.generation == token else { return }
                self.cancel()
            } catch {
                guard let self, self.generation == token else { return }
                self.task = nil
                if let error = error as? OCRRecognitionError {
                    self.setState(.failed(error.localizedDescription, needsSettings: error.needsSettings))
                } else if let error = error as? OCRCredentialError {
                    self.setState(.failed(error.localizedDescription, needsSettings: true))
                } else {
                    self.setState(.failed(OCRRecognitionError.network.localizedDescription, needsSettings: false))
                }
            }
        }
    }

    func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        dismissalTask?.cancel()
        dismissalTask = nil
        setState(.idle)
    }

    func hitTest(at point: CGPoint) -> NSView? {
        guard let host, let statusView else { return nil }
        let local = statusView.convert(point, from: host)
        guard statusView.bounds.contains(local) else { return nil }
        return statusView.hitTest(statusView.convert(local, to: statusView.superview))
    }

    func layoutStatus() {
        guard let host, let statusView else { return }
        let width = min(320, max(0, host.bounds.width - 28))
        let height: CGFloat
        switch state {
        case .failed(_, let needsSettings): height = needsSettings ? 140 : 110
        default: height = 56
        }
        statusView.frame = CGRect(x: host.bounds.maxX - width - 14,
            y: host.isFlipped ? host.bounds.minY + 14 : host.bounds.maxY - height - 14,
            width: width, height: height)
    }

    private func setState(_ state: State) {
        self.state = state
        guard state != .idle, let host else {
            statusView?.removeFromSuperview()
            statusView = nil
            return
        }
        if statusView == nil {
            let view = OCRRecognitionStatusView(close: { [weak self] in self?.cancel() }, settings: { [weak self] in
                guard let self else { return }
                self.cancel()
                self.onOpenSettings()
            })
            host.addSubview(view, positioned: .above, relativeTo: nil)
            statusView = view
        }
        statusView?.update(state)
        layoutStatus()
    }
}

private final class OCRRecognitionStatusView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let closeButton: NSButton
    private let settingsButton: NSButton
    private let closeAction: () -> Void
    private let settingsAction: () -> Void

    init(close: @escaping () -> Void, settings: @escaping () -> Void) {
        closeAction = close
        settingsAction = settings
        closeButton = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭")!, target: nil, action: nil)
        settingsButton = NSButton(title: "OCR API 设置", target: nil, action: nil)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        updateColors()
        titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
        detailLabel.font = .systemFont(ofSize: 13)
        detailLabel.maximumNumberOfLines = 4
        spinner.style = .spinning
        spinner.controlSize = .small
        closeButton.isBordered = false
        closeButton.target = self
        closeButton.action = #selector(closePressed)
        settingsButton.bezelStyle = .rounded
        settingsButton.target = self
        settingsButton.action = #selector(settingsPressed)
        for view in [titleLabel, detailLabel, spinner, closeButton, settingsButton] { addSubview(view) }
    }
    required init?(coder: NSCoder) { nil }

    func update(_ state: OCRRecognitionController.State) {
        spinner.isHidden = state != .recognizing
        detailLabel.isHidden = true
        settingsButton.isHidden = true
        closeButton.toolTip = state == .recognizing ? "取消识别" : "关闭"
        if state == .recognizing { spinner.startAnimation(nil) }
        else { spinner.stopAnimation(nil) }
        switch state {
        case .idle: break
        case .recognizing: titleLabel.stringValue = "SimpleTeX · 正在识别"
        case .copied: titleLabel.stringValue = "识别完成，已复制"
        case .failed(let message, let needsSettings):
            titleLabel.stringValue = "OCR 未完成"
            detailLabel.stringValue = message
            detailLabel.isHidden = false
            settingsButton.isHidden = !needsSettings
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        spinner.frame = CGRect(x: 14, y: bounds.height - 36, width: 16, height: 16)
        let titleX: CGFloat = spinner.isHidden ? 14 : 38
        titleLabel.frame = CGRect(x: titleX, y: bounds.height - 36, width: max(0, bounds.width - titleX - 42), height: 20)
        closeButton.frame = CGRect(x: bounds.width - 34, y: bounds.height - 38, width: 22, height: 22)
        detailLabel.frame = CGRect(x: 14, y: settingsButton.isHidden ? 14 : 43,
            width: max(0, bounds.width - 28), height: 54)
        settingsButton.sizeToFit()
        settingsButton.setFrameOrigin(CGPoint(x: 12, y: 10))
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateColors() }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
    @objc private func closePressed() { closeAction() }
    @objc private func settingsPressed() { settingsAction() }
}
