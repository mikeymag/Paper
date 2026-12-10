import AppKit
import PDFKit
import QuartzCore

enum TextAnnotationPresentation {
    static func makeEditor(maximumWidth: CGFloat) -> TextAnnotationTextView {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(
            width: max(maximumWidth - TextAnnotationLayout.inset * 2, 1), height: 1_000_000
        ))
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        let editor = TextAnnotationTextView(frame: .zero, textContainer: container)
        editor.isRichText = true
        editor.allowsUndo = true
        editor.importsGraphics = false
        editor.drawsBackground = false
        editor.backgroundColor = .clear
        editor.insertionPointColor = .systemBlue
        editor.textContainerInset = CGSize(width: TextAnnotationLayout.inset, height: TextAnnotationLayout.inset)
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        return editor
    }

    static func place(host: NSView, editor: NSTextView, bounds: CGRect, size: CGSize,
                      on page: PDFPage, in pdfView: PDFView) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let origin = pdfView.convert(bounds.origin, from: page)
        let right = pdfView.convert(CGPoint(x: bounds.minX + size.width, y: bounds.minY), from: page)
        let top = pdfView.convert(CGPoint(x: bounds.minX, y: bounds.maxY), from: page)
        let frameSize = CGSize(width: hypot(right.x - origin.x, right.y - origin.y),
                               height: hypot(top.x - origin.x, top.y - origin.y))
        let angle = atan2(right.y - origin.y, right.x - origin.x) * 180 / .pi
        let placement = TextAnnotationHost.Placement(origin: origin, size: frameSize, angle: angle)
        let previous = (host as? TextAnnotationHost)?.placement
        let placementChanged = previous != placement
        if placementChanged {
            if previous?.angle != angle { host.frameRotation = angle }
            host.setFrameOrigin(origin)
            if previous?.size != frameSize { host.setFrameSize(frameSize) }
            (host as? TextAnnotationHost)?.placement = placement
        }
        if host.bounds.size != size { host.setBoundsSize(size) }
        // AppKit aligns child frames to backing pixels. Do not undo that alignment at commit.
        if (host as? TextAnnotationHost)?.layoutSize != size || previous?.size != frameSize {
            editor.frame = CGRect(origin: .zero, size: size)
            (host as? TextAnnotationHost)?.layoutSize = size
        }
        CATransaction.commit()
    }
}

final class TextAnnotationHost: NSView {
    struct Placement: Equatable {
        let origin: CGPoint
        let size: CGSize
        let angle: CGFloat
    }
    var placement: Placement?
    var layoutSize: CGSize?
    var decorationSize: CGSize? {
        didSet { if decorationSize != oldValue { needsDisplay = true } }
    }
    var fill: TextAnnotationFill = .transparent {
        didSet { if fill != oldValue { needsDisplay = true } }
    }
    var showsEditingOutline = false {
        didSet { if showsEditingOutline != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        let size = decorationSize ?? bounds.size
        let rect = CGRect(x: bounds.minX, y: bounds.maxY - size.height, width: size.width, height: size.height)
        if fill.clampedOpacity > 0 {
            fill.displayColor.setFill()
            rect.fill()
        }
        if showsEditingOutline {
            // Keep a one-screen-point outline even when the PDF is zoomed.
            let scale = max(convert(CGSize(width: 1, height: 1), to: superview).width, 0.01)
            let width = 1 / scale
            let path = NSBezierPath(rect: rect.insetBy(dx: width / 2, dy: width / 2))
            path.lineWidth = width
            path.setLineDash([3 / scale, 3 / scale], count: 2, phase: 0)
            NSColor(calibratedWhite: 0.72, alpha: 1).setStroke()
            path.stroke()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard (subviews.first as? NSTextView)?.isEditable == true else { return nil }
        return super.hitTest(point)
    }
}
