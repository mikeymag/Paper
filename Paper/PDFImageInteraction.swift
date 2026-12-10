import AppKit
import PDFKit

final class PDFImageInteraction {
    private weak var view: TrackingPDFView?
    private weak var editing: PaperImageAnnotation?
    private var gesture: Gesture?
    private let controls = ImageResizeControls()

    var isDragging: Bool { gesture != nil }

    private struct Gesture {
        let image: PaperImageAnnotation
        let page: PDFPage
        let original: CGRect
        let start: CGPoint
        let resize: (corner: CGPoint, opposite: CGPoint)?
        var preview: CGRect
    }

    init(view: TrackingPDFView) { self.view = view }

    func image(at point: CGPoint) -> PaperImageAnnotation? {
        guard let view, let page = view.page(for: point, nearest: false) else { return nil }
        let location = view.convert(point, to: page)
        return page.annotations.reversed().compactMap { $0 as? PaperImageAnnotation }.first {
            $0.shouldDisplay && $0.bounds.contains(location)
        }
    }

    func cursor(at point: CGPoint) -> NSCursor? {
        if let gesture { return gesture.resize == nil ? .closedHand : .crosshair }
        if handle(at: point) != nil { return .crosshair }
        guard let image = image(at: point) else { return nil }
        return editing === image ? .openHand : .arrow
    }

    func mouseDown(at point: CGPoint, clickCount: Int) -> Bool {
        guard let view else { return false }
        if let (corner, opposite) = handle(at: point), let editing, let page = editing.page {
            gesture = Gesture(image: editing, page: page, original: editing.bounds,
                              start: view.convert(point, to: page), resize: (corner, opposite), preview: editing.bounds)
            NSCursor.crosshair.set()
            return true
        }
        guard let image = image(at: point), let page = image.page else {
            endEditing()
            return false
        }
        if editing !== image { endEditing() }
        if clickCount == 2 {
            editing = image
            layout()
            NSCursor.openHand.set()
        } else if clickCount == 1, editing === image {
            gesture = Gesture(image: image, page: page, original: image.bounds,
                              start: view.convert(point, to: page), resize: nil, preview: image.bounds)
            NSCursor.closedHand.set()
        }
        return true
    }

    func mouseDragged(to point: CGPoint) {
        guard let view, var gesture else { return }
        let pageBounds = gesture.page.bounds(for: view.displayBox)
        let inset = pageBounds.insetBy(dx: 8, dy: 8)
        let crop = inset.contains(gesture.original) ? inset : pageBounds
        let location = view.convert(point, to: gesture.page)
        let shift = CGPoint(x: location.x - gesture.start.x, y: location.y - gesture.start.y)
        let rect: CGRect
        if let resize = gesture.resize {
            let fixed = resize.opposite
            let dx = resize.corner.x - fixed.x
            let dy = resize.corner.y - fixed.y
            let width = gesture.original.width
            let height = gesture.original.height
            let maxX = dx > 0 ? crop.maxX - fixed.x : fixed.x - crop.minX
            let maxY = dy > 0 ? crop.maxY - fixed.y : fixed.y - crop.minY
            let maximum = max(0.001, min(maxX / width, maxY / height))
            let minimum = min(maximum, 1, 12 / max(width, height))
            let projected = 1 + (shift.x * dx + shift.y * dy) / (dx * dx + dy * dy)
            let scale = max(minimum, min(projected, maximum))
            rect = CGRect(x: min(fixed.x, fixed.x + dx * scale), y: min(fixed.y, fixed.y + dy * scale),
                          width: width * scale, height: height * scale)
        } else {
            let x = gesture.original.minX + shift.x
            let y = gesture.original.minY + shift.y
            rect = CGRect(x: max(crop.minX, min(x, crop.maxX - gesture.original.width)),
                          y: max(crop.minY, min(y, crop.maxY - gesture.original.height)),
                          width: gesture.original.width, height: gesture.original.height)
        }
        guard rect != gesture.preview else { return }
        gesture.preview = rect
        self.gesture = gesture
        view.previewAnnotationGeometry(gesture.image, on: gesture.page, bounds: rect)
        layout()
    }

    func mouseUp(at point: CGPoint) {
        mouseDragged(to: point)
        finish()
        (cursor(at: point) ?? .arrow).set()
    }

    func finish() {
        guard let view, let gesture else { return }
        self.gesture = nil
        if gesture.preview != gesture.original, gesture.image.page === gesture.page {
            gesture.image.bounds = gesture.preview
            view.clearAnnotationGeometryPreview(gesture.image)
            view.commitImageGeometry(gesture.image, on: gesture.page, previous: gesture.original)
        } else {
            view.clearAnnotationGeometryPreview(gesture.image)
        }
        layout()
    }

    func endEditing() {
        finish()
        editing = nil
        controls.removeFromSuperview()
    }

    func layout() {
        guard let view, let editing, let page = editing.page, page.document === view.document else {
            controls.removeFromSuperview()
            return
        }
        let bounds = gesture?.preview ?? editing.bounds
        let rect = view.convert(bounds, from: page)
        if controls.superview == nil { view.addSubview(controls, positioned: .above, relativeTo: nil) }
        controls.frame = view.bounds
        controls.imageRect = rect
    }

    func handle(at point: CGPoint) -> (corner: CGPoint, opposite: CGPoint)? {
        guard let view, let editing, let page = editing.page else { return nil }
        let rect = editing.bounds
        let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                       CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        guard let index = corners.indices.min(by: {
            let a = view.convert(corners[$0], from: page), b = view.convert(corners[$1], from: page)
            return hypot(a.x - point.x, a.y - point.y) < hypot(b.x - point.x, b.y - point.y)
        }) else { return nil }
        let corner = view.convert(corners[index], from: page)
        guard hypot(corner.x - point.x, corner.y - point.y) <= 9 else { return nil }
        return (corners[index], corners[(index + 2) % 4])
    }
}

private final class ImageResizeControls: NSView {
    var imageRect = CGRect.zero { didSet { if imageRect != oldValue { needsDisplay = true } } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemBlue.setStroke()
        let outline = NSBezierPath(rect: imageRect)
        outline.setLineDash([4, 3], count: 2, phase: 0)
        outline.stroke()
        for x in [imageRect.minX, imageRect.maxX] {
            for y in [imageRect.minY, imageRect.maxY] {
                let circle = NSBezierPath(ovalIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
                NSColor.white.setFill()
                circle.fill()
                circle.stroke()
            }
        }
    }
}
