import AppKit

final class RegionFavoritePreviewController {
    private var panel: NSPanel?
    private var clickMonitor: Any?
    private var generation = UUID()

    deinit {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        panel?.close()
    }

    func open(_ item: RegionFavoriteItem, library: RegionFavoriteLibrary, anchor: CGRect, screen: NSScreen?) {
        close()
        let token = generation
        library.loadSnapshot(item) { [weak self] snapshot in
            guard let self, self.generation == token, let snapshot, let image = snapshot.image else { return }
            let available = (screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1000, height: 800)
            let scale = min(1, (available.width - 32) / snapshot.pointSize.width,
                            (available.height - 32) / snapshot.pointSize.height)
            let size = CGSize(width: snapshot.pointSize.width * scale + 8, height: snapshot.pointSize.height * scale + 8)
            var origin = CGPoint(x: anchor.maxX + 8, y: anchor.maxY - size.height)
            origin.x = max(available.minX + 8, min(origin.x, available.maxX - size.width - 8))
            origin.y = max(available.minY + 8, min(origin.y, available.maxY - size.height - 8))
            let panel = NSPanel(contentRect: CGRect(origin: origin, size: size),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.hasShadow = true
            panel.hidesOnDeactivate = true
            panel.backgroundColor = .clear
            panel.isOpaque = false
            let container = NSView(frame: CGRect(origin: .zero, size: size))
            container.wantsLayer = true
            container.layer?.backgroundColor = NSColor.white.cgColor
            container.layer?.cornerRadius = 5
            container.layer?.borderWidth = 1
            container.layer?.borderColor = NSColor.separatorColor.cgColor
            let content = RegionFavoritePreviewImage(frame: container.bounds.insetBy(dx: 4, dy: 4), snapshot: snapshot, image: image)
            container.addSubview(content)
            panel.contentView = container
            self.panel = panel
            panel.orderFront(nil)
            self.clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] event in
                if event.window !== panel { self?.close() }
                return event
            }
        }
    }

    func close() {
        generation = UUID()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor); self.clickMonitor = nil }
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
    }
}

final class RegionFavoritePreviewImage: NSView, NSDraggingSource {
    let snapshot: PDFRegionSnapshot
    private let image: NSImage
    private var grabPoint: CGPoint?
    private var didBeginDragging = false
    var copyPasteboard: NSPasteboard = .general

    init(frame: CGRect, snapshot: PDFRegionSnapshot, image: NSImage) {
        self.snapshot = snapshot
        self.image = image
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        didBeginDragging = false
        if event.clickCount == 2 {
            snapshot.copy(to: copyPasteboard)
            grabPoint = nil
        } else { grabPoint = convert(event.locationInWindow, from: nil) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didBeginDragging, let point = grabPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - point.x, current.y - point.y) >= 3 else { return }
        var payload = snapshot
        payload.dragAnchor = CGPoint(x: point.x / bounds.width, y: point.y / bounds.height)
        guard let item = payload.pasteboardItem() else { return }
        didBeginDragging = true
        let drag = NSDraggingItem(pasteboardWriter: item)
        drag.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
}
