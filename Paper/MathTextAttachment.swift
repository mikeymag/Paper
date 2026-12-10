import AppKit
import CoreText

final class MathTextAttachment: NSTextAttachment {
    static let fontScale: CGFloat = 1.12
    static let baselineDrop: CGFloat = 1
    private static let mathAxisRatio: CGFloat = 0.25
    let source: String
    let display: Bool
    let asset: MathFormulaAsset
    let fontSize: CGFloat
    let color: NSColor
    let maximumWidth: CGFloat
    let leadingSpace: Bool
    let trailingSpace: Bool
    let size: CGSize
    let descent: CGFloat
    let leftPadding: CGFloat
    private let pdfDocument: CGPDFDocument?
    private var exportImage: CGImage?

    init(source: String, display: Bool, asset: MathFormulaAsset, fontSize: CGFloat, color: NSColor,
         maximumWidth: CGFloat, leadingSpace: Bool = true, trailingSpace: Bool = true, document: CGPDFDocument? = nil) {
        self.source = source; self.display = display; self.asset = asset
        self.fontSize = fontSize; self.color = color; self.maximumWidth = maximumWidth
        self.leadingSpace = leadingSpace; self.trailingSpace = trailingSpace
        let font = NSFont.systemFont(ofSize: fontSize)
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        leftPadding = !display && leadingSpace ? space : 0
        let rightPadding = !display && trailingSpace ? space : 0
        let scale = min(fontSize * Self.fontScale / MathFormulaAsset.referenceFontSize,
                        max(1, maximumWidth - leftPadding - rightPadding) / asset.width)
        size = CGSize(width: asset.width * scale + leftPadding + rightPadding, height: asset.height * scale)
        // AppKit rounds attachment frames to whole points. Align the math axis using that same height.
        let drawingScale = size.height.rounded(.down) / asset.height
        descent = ((asset.descent + MathFormulaAsset.referenceFontSize * Self.mathAxisRatio) * drawingScale -
                   font.capHeight / 2).rounded() + Self.baselineDrop
        pdfDocument = document ?? CGDataProvider(data: asset.pdf as CFData).flatMap { CGPDFDocument($0) }
        super.init(data: nil, ofType: nil)
        attachmentCell = MathAttachmentCell(formula: self)
    }

    required init?(coder: NSCoder) { nil }

    func restyled(fontSize: CGFloat, color: NSColor, maximumWidth: CGFloat) -> MathTextAttachment {
        MathTextAttachment(source: source, display: display, asset: asset, fontSize: fontSize, color: color,
                           maximumWidth: maximumWidth, leadingSpace: leadingSpace, trailingSpace: trailingSpace, document: pdfDocument)
    }

    func draw(in context: CGContext, rect: CGRect) {
        guard let page = pdfDocument?.page(at: 1) else { return }
        let target = drawingTarget(rect)
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        drawPage(page, in: context, target: target)
        context.setBlendMode(.sourceIn)
        context.setFillColor((color.usingColorSpace(.sRGB) ?? color).cgColor)
        context.fill(target)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    func drawForExport(in context: CGContext, rect: CGRect) {
        guard let page = pdfDocument?.page(at: 1) else { return }
        let target = drawingTarget(rect)
        let rgb = color.usingColorSpace(.sRGB) ?? .black
        context.saveGState()
        if rgb.redComponent == 0 && rgb.greenComponent == 0 && rgb.blueComponent == 0 {
            context.setAlpha(rgb.alphaComponent)
            drawPage(page, in: context, target: target)
        } else if let image = makeExportImage(page) {
            // PDFKit appearance recording does not preserve sourceIn or mask clips. Export colored glyphs at high resolution.
            context.draw(image, in: target)
        }
        context.restoreGState()
    }

    private func drawingTarget(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + leftPadding * rect.height / size.height, y: rect.minY,
               width: asset.width * rect.height / asset.height, height: rect.height)
    }

    private func drawPage(_ page: CGPDFPage, in context: CGContext, target: CGRect) {
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return }
        context.saveGState()
        context.translateBy(x: target.minX, y: target.minY)
        context.scaleBy(x: target.width / box.width, y: target.height / box.height)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        context.restoreGState()
    }

    private func makeExportImage(_ page: CGPDFPage) -> CGImage? {
        if let exportImage { return exportImage }
        let width = asset.width * size.height / asset.height, height = size.height
        let scale = min(8, 8192 / max(width, height), sqrt(8_000_000 / (width * height)))
        guard let context = CGContext(data: nil, width: max(1, Int(ceil(width * scale))),
            height: max(1, Int(ceil(height * scale))), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let target = CGRect(x: 0, y: 0, width: context.width, height: context.height)
        drawPage(page, in: context, target: target)
        context.setBlendMode(.sourceIn)
        context.setFillColor((color.usingColorSpace(.sRGB) ?? color).cgColor)
        context.fill(target)
        exportImage = context.makeImage()
        return exportImage
    }

    func coreTextDelegate() -> CTRunDelegate {
        let metrics = UnsafeMutablePointer<CGFloat>.allocate(capacity: 3)
        metrics.initialize(repeating: 0, count: 3)
        metrics[0] = max(0, size.height - descent); metrics[1] = max(0, descent); metrics[2] = size.width
        var callbacks = CTRunDelegateCallbacks(version: kCTRunDelegateVersion1,
            dealloc: { pointer in
                let metrics = pointer.assumingMemoryBound(to: CGFloat.self)
                metrics.deinitialize(count: 3); metrics.deallocate()
            }, getAscent: { $0.assumingMemoryBound(to: CGFloat.self)[0] },
            getDescent: { $0.assumingMemoryBound(to: CGFloat.self)[1] },
            getWidth: { $0.assumingMemoryBound(to: CGFloat.self)[2] })
        return CTRunDelegateCreate(&callbacks, metrics)!
    }

}

private final class MathAttachmentCell: NSTextAttachmentCell {
    private weak var formula: MathTextAttachment?
    private nonisolated let metricSize: CGSize
    private nonisolated let baselineOffset: CGPoint
    init(formula: MathTextAttachment) {
        self.formula = formula; metricSize = formula.size; baselineOffset = CGPoint(x: 0, y: -formula.descent)
        super.init(textCell: "")
    }
    required init(coder: NSCoder) { metricSize = .zero; baselineOffset = .zero; super.init(coder: coder) }
    override nonisolated func cellSize() -> NSSize { metricSize }
    override nonisolated func cellBaselineOffset() -> NSPoint { baselineOffset }
    override func wantsToTrackMouse() -> Bool { false }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        guard let context = NSGraphicsContext.current?.cgContext, let formula else { return }
        context.saveGState()
        if controlView?.isFlipped == true {
            context.translateBy(x: cellFrame.minX, y: cellFrame.maxY)
            context.scaleBy(x: 1, y: -1)
            formula.draw(in: context, rect: CGRect(origin: .zero, size: cellFrame.size))
        } else { formula.draw(in: context, rect: cellFrame) }
        context.restoreGState()
    }
}
