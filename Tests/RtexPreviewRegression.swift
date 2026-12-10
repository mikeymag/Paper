import AppKit
import PDFKit

@main struct RtexPreviewRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let source = PDFDocument()
        let image = NSImage(size: NSSize(width: 300, height: 250))
        image.lockFocus()
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 300, height: 250).fill()
        image.unlockFocus()
        source.insert(PDFPage(image: image)!, at: 0)
        let data = source.dataRepresentation()!
        let renderer = RtexPDFRenderer()
        let font = RtexFontData(id: 0, kind: "type1", data: nil, upem: 1000, glyphs: [
            "65": "M0 0 L560 0 L560 800 L0 800 Z"
        ])
        let glyphs = Array("ABC").enumerated().map { n, c in
            RtexGlyph(x: CGFloat(50 + n * 13), y: 85, size: 20, width: 13, text: String(c),
                      font: 0, code: 65, index: nil, stretch: 1, shear: 0, color: [0, 0, 0])
        }
        let ink = RtexInk(glyphs: glyphs, rules: [])
        let patch = RtexPagePatch(page: 1, whole: ink, erase: [[50, 60, 40, 28]], overlay: RtexInk(glyphs: [], rules: []))
        let first = renderer.render(layout: 7, base: data, patches: [patch], fonts: [font])!
        let page = first.page(at: 0)!
        precondition(page.string?.contains("ABC") == true, "Live glyphs must be selectable PDF text: \(String(describing: page.string))")
        precondition(page.selection(for: NSRange(location: 0, length: 3))?.string == "ABC")

        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 500, height: 400))
        view.document = first
        view.showRealtimeCaret(RtexCaret(page: 1, x: 55, y: 85, size: 20), reveal: true)
        let marker = view.subviews.compactMap { $0 as? SyncLocationMarker }.first!
        precondition(marker.page === page && marker.point.x == 55)
        let line = marker.layer!.sublayers!.first!
        precondition(line.animation(forKey: "caret")?.repeatCount == .infinity)
        page.addAnnotation(PDFAnnotation(bounds: CGRect(x: 75, y: 81, width: 15, height: 18), forType: .square, withProperties: nil))
        let next = renderer.render(layout: 7, base: nil, patches: [patch], fonts: [])!
        precondition(next.page(at: 0)?.annotations.isEmpty == true, "Live annotations do not carry across snapshots")
        view.reloadPreservingViewport(next)
        precondition(!view.subviews.contains { $0 is SyncLocationMarker })
        precondition(renderer.render(layout: 8, base: nil, patches: [], fonts: []) == nil)
        print("PASS: native selectable rtex page, persistent blinking caret, independent snapshots and temporary annotations")
    }
}
