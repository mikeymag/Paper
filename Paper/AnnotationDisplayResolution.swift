import AppKit
import QuartzCore

enum AnnotationDisplayResolution {
    static func update(in documentView: NSView) {
        guard let root = documentView.layer, documentView.window != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        update(root, relativeTo: root, in: documentView)
        CATransaction.commit()
    }

    private static func update(_ layer: CALayer, relativeTo root: CALayer, in view: NSView) {
        // View backings and PDF page images already manage their own resolution.
        // Direct-drawing layers need the full page-to-screen scale, not just 1x.
        if type(of: layer) != CALayer.self, !(layer is CATiledLayer),
           !(layer.delegate is NSView), !hasImageContents(layer) {
            let origin = view.convertToBacking(root.convert(CGPoint.zero, from: layer))
            let x = view.convertToBacking(root.convert(CGPoint(x: 1, y: 0), from: layer))
            let y = view.convertToBacking(root.convert(CGPoint(x: 0, y: 1), from: layer))
            let scale = max(hypot(x.x - origin.x, x.y - origin.y), hypot(y.x - origin.x, y.y - origin.y))
            if scale.isFinite, scale > 0, abs(layer.contentsScale - scale) > 0.01 {
                layer.contentsScale = scale
                layer.setNeedsDisplay()
            }
        }
        for child in layer.sublayers ?? [] { update(child, relativeTo: root, in: view) }
    }

    private static func hasImageContents(_ layer: CALayer) -> Bool {
        guard let contents = layer.contents else { return false }
        return CFGetTypeID(contents as CFTypeRef) == CGImage.typeID
    }
}
