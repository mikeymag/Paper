import AppKit
import PDFKit
import QuartzCore

struct AnnotationDrawingItem {
    let page: PDFPage
    let path: CGPath
    let color: NSColor
    let lineWidth: CGFloat
    let fillsPath: Bool
    var dashPattern: [NSNumber]? = nil

    static func stroke(on page: PDFPage, points: [CGPoint], color: NSColor, lineWidth: CGFloat) -> Self {
        let path = CGMutablePath()
        if let first = points.first {
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            if points.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) }
        }
        return Self(page: page, path: path, color: color, lineWidth: lineWidth, fillsPath: false)
    }

    static func highlight(on page: PDFPage, rect: CGRect, color: NSColor) -> Self {
        Self(page: page, path: CGPath(rect: rect, transform: nil), color: color, lineWidth: 0, fillsPath: true)
    }

}

// Live and finalized annotations share one presentation. PDFKit still owns their saved data.
final class AnnotationDrawingOverlay: NSView {
    private weak var pdfView: PDFView?
    private var activeItems: [AnnotationDrawingItem] = []
    private var activeLayers: [CAShapeLayer] = []
    private var handleItems: [AnnotationDrawingItem] = []
    private var handleLayers: [CAShapeLayer] = []
    private var presentations: [ObjectIdentifier: Presentation] = [:]
    private var managedPages: [ObjectIdentifier: (page: PDFPage, displaysAnnotations: Bool)] = [:]
    private weak var managedDocument: PDFDocument?
    private var isSynchronizing = false
    private var isDetaching = false
    private var viewportSyncPending = false

    var hasActiveDrawing: Bool { !activeItems.isEmpty }
    var finalizedPresentationCount: Int { presentations.count }

    init(pdfView: PDFView) {
        self.pdfView = pdfView
        super.init(frame: pdfView.bounds)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.masksToBounds = true
        for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(viewportDidChange), name: name, object: pdfView)
        }
    }

    required init?(coder: NSCoder) { nil }
    deinit { NotificationCenter.default.removeObserver(self) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    @objc private func viewportDidChange() {
        layoutDrawing()
        scheduleViewportSynchronization()
    }

    private func scheduleViewportSynchronization() {
        guard !viewportSyncPending else { return }
        viewportSyncPending = true
        // PDFKit publishes navigation before finishing its visible-page layout.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.viewportSyncPending = false
            self.layoutDrawing()
        }
    }

    func manageDocument(_ document: PDFDocument) {
        guard managedDocument !== document else { return }
        discardAll()
        managedDocument = document
        for index in 0..<document.pageCount {
            if let page = document.page(at: index) { manage(page) }
        }
        scheduleViewportSynchronization()
    }

    func manage(_ page: PDFPage) {
        let key = ObjectIdentifier(page)
        guard managedPages[key] == nil else { return }
        managedPages[key] = (page, page.displaysAnnotations)
        page.displaysAnnotations = false
        pdfView?.annotationsChanged(on: page)
    }

    func update(_ items: [AnnotationDrawingItem]) {
        activeItems = items
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        resizeLayers(&activeLayers, to: items.count)
        activeLayers.forEach { $0.zPosition = CGFloat(presentations.count + 1) }
        updateLayers(activeLayers, with: items)
        CATransaction.commit()
    }

    func updateGeometricHandles(_ items: [AnnotationDrawingItem]) {
        handleItems = items
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        resizeLayers(&handleLayers, to: items.count)
        handleLayers.forEach { $0.zPosition = CGFloat(presentations.count + 2) }
        updateLayers(handleLayers, with: items)
        CATransaction.commit()
    }

    private func resizeLayers(_ layers: inout [CAShapeLayer], to count: Int) {
        while layers.count > count { layers.removeLast().removeFromSuperlayer() }
        while layers.count < count {
            let shape = CAShapeLayer()
            shape.lineCap = .round
            shape.lineJoin = .round
            layer?.addSublayer(shape)
            layers.append(shape)
        }
    }

    func commit(to annotations: [PDFAnnotation]) {
        guard annotations.count == activeItems.count else {
            discardActive()
            synchronizeAnnotations()
            return
        }
        for (annotation, pair) in zip(annotations, zip(activeItems, activeLayers)) {
            let key = ObjectIdentifier(annotation)
            presentations.removeValue(forKey: key)?.remove()
            presentations[key] = Presentation(annotation: annotation, item: pair.0, shape: pair.1)
        }
        activeItems = []
        activeLayers = []
    }

    func commitText(_ annotation: PaperTextAnnotation, host: NSView, editor: NSTextView) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let key = ObjectIdentifier(annotation)
        presentations.removeValue(forKey: key)?.remove()
        // Keep the same NSTextView, geometry and glyph layout when the caret disappears.
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.isEditable = false
        editor.isSelectable = false
        (host as? TextAnnotationHost)?.showsEditingOutline = false
        (host as? TextAnnotationHost)?.fill = annotation.fill
        (host as? TextAnnotationHost)?.decorationSize = annotation.bounds.size
        presentations[key] = Presentation(annotation: annotation, host: host, editor: editor)
        CATransaction.commit()
    }

    func discardActive() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        activeLayers.forEach { $0.removeFromSuperlayer() }
        activeItems = []
        activeLayers = []
        CATransaction.commit()
    }

    func discardAll() {
        isDetaching = true
        defer { isDetaching = false }
        discardActive()
        updateGeometricHandles([])
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        presentations.values.forEach { $0.remove() }
        presentations = [:]
        for state in managedPages.values { state.page.displaysAnnotations = state.displaysAnnotations }
        managedPages = [:]
        managedDocument = nil
        CATransaction.commit()
    }

    func synchronizeAnnotations() {
        guard !isSynchronizing, !isDetaching, let pdfView, let managedDocument,
              managedDocument === pdfView.document else { return }
        isSynchronizing = true
        defer { isSynchronizing = false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var visible = Set<ObjectIdentifier>()
        var order: CGFloat = 0
        for page in pdfView.visiblePages {
            manage(page)
            let originallyVisible = managedPages[ObjectIdentifier(page)]?.displaysAnnotations ?? true
            guard originallyVisible else { continue }
            for annotation in page.annotations where annotation.shouldDisplay {
                let rect = annotation.bounds
                guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
                      rect.width >= 0, rect.height >= 0 else { continue }
                let key = ObjectIdentifier(annotation)
                visible.insert(key)
                if let presentation = presentations[key] {
                    presentation.refreshTextIfNeeded()
                } else {
                    let presentation: Presentation
                    if let text = annotation as? PaperTextAnnotation {
                        let editor = TextAnnotationPresentation.makeEditor(maximumWidth: text.layoutWidth)
                        editor.textStorage?.setAttributedString(text.attributedText)
                        editor.isEditable = false
                        editor.isSelectable = false
                        let host = TextAnnotationHost(frame: .zero)
                        host.fill = text.fill
                        host.decorationSize = text.bounds.size
                        host.addSubview(editor)
                        pdfView.addSubview(host)
                        presentation = Presentation(annotation: text, host: host, editor: editor)
                    } else if let item = drawingItem(for: annotation, on: page) {
                        let shape = CAShapeLayer()
                        shape.lineCap = .round
                        shape.lineJoin = .round
                        layer?.addSublayer(shape)
                        presentation = Presentation(annotation: annotation, item: item, shape: shape)
                    } else {
                        let native = AnnotationPresentationLayer(annotation: annotation, box: pdfView.displayBox)
                        layer?.addSublayer(native)
                        presentation = Presentation(annotation: annotation, native: native)
                    }
                    presentations[key] = presentation
                }
                order += 1
                presentations[key]?.displayLayer?.zPosition = order
            }
        }
        for key in Array(presentations.keys) where !visible.contains(key) {
            presentations.removeValue(forKey: key)?.remove()
        }
        activeLayers.forEach { $0.zPosition = order + 1 }
        handleLayers.forEach { $0.zPosition = order + 2 }
        updateLayers(handleLayers, with: handleItems)
        updatePresentationGeometry()
        CATransaction.commit()
    }

    func layoutDrawing() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateLayers(activeLayers, with: activeItems)
        synchronizeAnnotations()
        CATransaction.commit()
    }

    private func drawingItem(for annotation: PDFAnnotation, on page: PDFPage) -> AnnotationDrawingItem? {
        guard PaperInkMetadata.read(from: annotation).hasPrefix("SimplePDFReaderInk|") else { return nil }
        if annotation.type == "Highlight" {
            return .highlight(on: page, rect: annotation.bounds, color: annotation.color)
        }
        guard annotation.type == "Ink", let paths = annotation.paths else { return nil }
        let path = CGMutablePath()
        let translation = CGAffineTransform(translationX: annotation.bounds.minX, y: annotation.bounds.minY)
        for bezier in paths { path.addPath(bezier.cgPath, transform: translation) }
        return AnnotationDrawingItem(page: page, path: path, color: annotation.color,
                                     lineWidth: annotation.border?.lineWidth ?? 1, fillsPath: false)
    }

    private func updatePresentationGeometry() {
        guard let pdfView else { return }
        for presentation in presentations.values {
            guard let page = presentation.annotation.page else { continue }
            if let shape = presentation.shape, let item = presentation.item {
                let placement = ShapePlacement(origin: pdfView.convert(.zero, from: page),
                    right: pdfView.convert(CGPoint(x: 1, y: 0), from: page),
                    top: pdfView.convert(CGPoint(x: 0, y: 1), from: page), bounds: bounds,
                    backingScale: window?.backingScaleFactor ?? 2)
                if presentation.placement != placement {
                    updateLayers([shape], with: [item])
                    presentation.placement = placement
                }
            } else if presentation.host != nil {
                placeText(presentation, on: page, in: pdfView)
            } else {
                placeNative(presentation, on: page, in: pdfView)
            }
        }
    }

    private func placeNative(_ presentation: Presentation, on page: PDFPage, in pdfView: PDFView) {
        guard let native = presentation.native else { return }
        let rect = presentation.annotation.bounds.insetBy(dx: -4, dy: -4)
        let bounds = presentation.annotation.bounds
        let proposed = presentation.previewBounds ?? bounds
        let sx = bounds.width > 0 ? proposed.width / bounds.width : 1
        let sy = bounds.height > 0 ? proposed.height / bounds.height : 1
        let targetOrigin = CGPoint(x: proposed.minX - 4 * sx, y: proposed.minY - 4 * sy)
        let origin = convert(pdfView.convert(rect.origin, from: page), from: pdfView)
        let right = convert(pdfView.convert(CGPoint(x: rect.minX + 1, y: rect.minY), from: page), from: pdfView)
        let top = convert(pdfView.convert(CGPoint(x: rect.minX, y: rect.minY + 1), from: page), from: pdfView)
        let transform = CGAffineTransform(a: right.x - origin.x, b: right.y - origin.y,
                                         c: top.x - origin.x, d: top.y - origin.y, tx: 0, ty: 0)
        let scale = hypot(transform.a, transform.b) * (window?.backingScaleFactor ?? 2)
        if native.pageBounds != rect || native.box != pdfView.displayBox || abs(native.contentsScale - scale) > 0.01 {
            native.pageBounds = rect
            native.box = pdfView.displayBox
            native.bounds = CGRect(origin: .zero, size: rect.size)
            native.contentsScale = scale
            native.setNeedsDisplay()
        }
        native.anchorPoint = .zero
        native.position = convert(pdfView.convert(targetOrigin, from: page), from: pdfView)
        native.setAffineTransform(CGAffineTransform(a: transform.a * sx, b: transform.b * sx,
                                                    c: transform.c * sy, d: transform.d * sy, tx: 0, ty: 0))
    }

    @discardableResult
    func previewAnnotationGeometry(_ annotation: PDFAnnotation, on page: PDFPage, bounds: CGRect) -> Bool {
        guard let pdfView, let presentation = presentations[ObjectIdentifier(annotation)],
              presentation.host != nil || annotation is PaperImageAnnotation else { return false }
        presentation.previewBounds = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if presentation.host != nil { placeText(presentation, on: page, in: pdfView) }
        else { placeNative(presentation, on: page, in: pdfView) }
        CATransaction.commit()
        return true
    }

    func clearAnnotationGeometryPreview(_ annotation: PDFAnnotation) {
        guard let pdfView, let page = annotation.page,
              let presentation = presentations[ObjectIdentifier(annotation)],
              presentation.previewBounds != nil else { return }
        presentation.previewBounds = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if presentation.host != nil { placeText(presentation, on: page, in: pdfView) }
        else { placeNative(presentation, on: page, in: pdfView) }
        CATransaction.commit()
    }

    private func placeText(_ presentation: Presentation, on page: PDFPage, in pdfView: PDFView) {
        guard let host = presentation.host, let editor = presentation.editor else { return }
        let rect = presentation.previewBounds ?? presentation.annotation.bounds
        let maximumWidth = (presentation.annotation as? PaperTextAnnotation)?.layoutWidth ?? rect.width
        let size = CGSize(width: max(rect.width, min(32, maximumWidth)), height: rect.height)
        TextAnnotationPresentation.place(host: host, editor: editor, bounds: rect, size: size, on: page, in: pdfView)
    }

    private func updateLayers(_ layers: [CAShapeLayer], with items: [AnnotationDrawingItem]) {
        guard let pdfView else { return }
        let backingScale = window?.backingScaleFactor ?? 2
        for (shape, item) in zip(layers, items) {
            let origin = convert(pdfView.convert(CGPoint.zero, from: item.page), from: pdfView)
            let right = convert(pdfView.convert(CGPoint(x: 1, y: 0), from: item.page), from: pdfView)
            let top = convert(pdfView.convert(CGPoint(x: 0, y: 1), from: item.page), from: pdfView)
            var transform = CGAffineTransform(a: right.x - origin.x, b: right.y - origin.y,
                c: top.x - origin.x, d: top.y - origin.y, tx: origin.x, ty: origin.y)
            shape.frame = bounds
            shape.contentsScale = backingScale
            shape.path = item.path.copy(using: &transform)
            shape.lineWidth = item.lineWidth * hypot(transform.a, transform.b)
            shape.lineDashPattern = item.dashPattern
            shape.strokeColor = item.fillsPath ? nil : item.color.cgColor
            shape.fillColor = item.fillsPath ? item.color.cgColor : nil
        }
    }

    private final class Presentation {
        let annotation: PDFAnnotation
        var item: AnnotationDrawingItem?
        var shape: CAShapeLayer?
        var native: AnnotationPresentationLayer?
        var host: NSView?
        var editor: NSTextView?
        private var textSnapshot: NSAttributedString?
        var placement: ShapePlacement?
        var previewBounds: CGRect?

        var displayLayer: CALayer? { shape ?? native }

        init(annotation: PDFAnnotation, item: AnnotationDrawingItem? = nil, shape: CAShapeLayer? = nil,
             native: AnnotationPresentationLayer? = nil, host: NSView? = nil, editor: NSTextView? = nil) {
            self.annotation = annotation
            self.item = item
            self.shape = shape
            self.native = native
            self.host = host
            self.editor = editor
            textSnapshot = (annotation as? PaperTextAnnotation)?.attributedText
        }

        func refreshTextIfNeeded() {
            guard let text = annotation as? PaperTextAnnotation, let editor else { return }
            (host as? TextAnnotationHost)?.fill = text.fill
            (host as? TextAnnotationHost)?.decorationSize = text.bounds.size
            guard textSnapshot?.isEqual(to: text.attributedText) != true else { return }
            editor.textContainer?.containerSize.width = max(text.layoutWidth - TextAnnotationLayout.inset * 2, 1)
            editor.textStorage?.setAttributedString(text.attributedText)
            textSnapshot = text.attributedText
        }

        func remove() {
            shape?.removeFromSuperlayer()
            native?.removeFromSuperlayer()
            host?.removeFromSuperview()
        }
    }

    private struct ShapePlacement: Equatable {
        let origin: CGPoint
        let right: CGPoint
        let top: CGPoint
        let bounds: CGRect
        let backingScale: CGFloat
    }
}

// Other PDFs' annotations retain PDFKit's drawing behavior without its delayed effect cache.
private final class AnnotationPresentationLayer: CALayer {
    let annotation: PDFAnnotation?
    var box: PDFDisplayBox
    var pageBounds = CGRect.zero

    init(annotation: PDFAnnotation, box: PDFDisplayBox) {
        self.annotation = annotation
        self.box = box
        super.init()
    }

    override init(layer: Any) {
        let source = layer as? AnnotationPresentationLayer
        annotation = source?.annotation
        box = source?.box ?? .cropBox
        pageBounds = source?.pageBounds ?? .zero
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(in context: CGContext) {
        guard let annotation else { return }
        context.saveGState()
        context.translateBy(x: -pageBounds.minX, y: -pageBounds.minY)
        annotation.draw(with: box, in: context)
        context.restoreGState()
    }
}

enum PaperInkMetadata {
    private static let key = PDFAnnotationKey(rawValue: "/BodhiPDFInkV1")

    static func read(from annotation: PDFAnnotation) -> String {
        annotation.value(forAnnotationKey: key) as? String ?? annotation.contents ?? ""
    }

    static func write(_ metadata: String, to annotation: PDFAnnotation) {
        annotation.setValue(metadata, forAnnotationKey: key)
    }

    static func removeLegacyNote(from annotation: PDFAnnotation) {
        guard let contents = annotation.contents, contents.hasPrefix("SimplePDFReaderInk|") else { return }
        write(contents, to: annotation)
        annotation.contents = nil
        if let popup = annotation.popup { popup.page?.removeAnnotation(popup) }
        annotation.popup = nil
    }
}
