import AppKit
import SwiftUI

final class OCRSettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = OCRSettingsWindowController()
    let model: OCRSettingsModel

    init(model: OCRSettingsModel = OCRSettingsModel()) {
        self.model = model
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 760, height: 460),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "OCR API"
        window.minSize = CGSize(width: 680, height: 430)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary]
        super.init(window: window)
        window.delegate = self
        window.contentView = NSHostingView(rootView: OCRSettingsView(model: model,
            save: { [weak self] in self?.saveAndClose() }, cancel: { [weak self] in self?.cancelAndClose() }))
    }
    required init?(coder: NSCoder) { nil }

    func showSettings(relativeTo parent: NSWindow? = nil) {
        guard let window else { return }
        if !window.isVisible {
            model.beginEditing()
            let screen = (parent?.screen ?? NSScreen.main)?.visibleFrame
            let reference = parent?.frame ?? screen
            if let reference {
                var origin = CGPoint(x: reference.midX - window.frame.width / 2, y: reference.midY - window.frame.height / 2)
                if let screen {
                    origin.x = max(screen.minX, min(origin.x, screen.maxX - window.frame.width))
                    origin.y = max(screen.minY, min(origin.y, screen.maxY - window.frame.height))
                }
                window.setFrameOrigin(origin)
            } else { window.center() }
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func saveAndClose() {
        window?.endEditing(for: nil)
        model.save { [weak self] in self?.close() }
    }

    private func cancelAndClose() {
        guard !model.isSaving else { return }
        close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !model.isSaving }

    func windowWillClose(_ notification: Notification) { model.discardDrafts() }
}
