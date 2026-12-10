import AppKit
import CoreText
import PDFKit

final class RtexPDFRenderer {
    private struct Font {
        var face: CTFont?
        var units: CGFloat = 1000
        var outlines: [String: String] = [:]
        var paths: [Int: CGPath] = [:]
    }
    private var fonts: [Int: Font] = [:]
    private var baseline: PDFDocument?
    private var layout: Int?
    private let selectionFace = CTFontCreateWithName("Helvetica" as CFString, 100, nil)

    func render(layout: Int, base: Data?, patches: [RtexPagePatch], fonts resources: [RtexFontData]) -> PDFDocument? {
        let next: PDFDocument
        if let base {
            guard let document = PDFDocument(data: base), document.pageCount > 0, document.pageCount <= 2000 else { return nil }
            next = document
        } else {
            guard self.layout == layout, let baseline else { return nil }
            next = baseline
        }
        for resource in resources where (0..<20_000).contains(resource.id) {
            if resource.kind == "sfnt", let data = resource.data, let provider = CGDataProvider(data: data as CFData),
               let face = CGFont(provider), face.unitsPerEm > 0 {
                let units = CGFloat(face.unitsPerEm)
                fonts[resource.id] = Font(face: CTFontCreateWithGraphicsFont(face, units, nil, nil), units: units)
            } else if resource.kind == "type1", let outlines = resource.glyphs, let units = resource.upem, units > 0 {
                fonts[resource.id] = Font(units: units, outlines: outlines)
            }
        }
        guard patches.allSatisfy({ $0.page > 0 && $0.page <= next.pageCount }) else { return nil }
        if patches.isEmpty, let copy = next.copy() as? PDFDocument {
            self.layout = layout
            baseline = next
            return copy
        }
        // Do not mutate the cached base: every frame is a snapshot relative to it.
        let output = PDFDocument()
        let byPage = Dictionary(patches.map { ($0.page, $0) }, uniquingKeysWith: { _, new in new })
        // Keep unchanged pages (and their links) as native PDFPage copies.
        for index in 0..<next.pageCount {
            let patch = byPage[index + 1]
            guard let page = next.page(at: index) else { return nil }
            if let patch {
                guard let replacement = draw(patch, over: page) else { return nil }
                output.insert(replacement, at: index)
            } else if let copy = page.copy() as? PDFPage {
                output.insert(copy, at: index)
            } else {
                return nil
            }
        }
        self.layout = layout
        baseline = next
        return output
    }

    private func canDraw(_ ink: RtexInk) -> Bool {
        ink.glyphs.allSatisfy {
            if let font = fonts[$0.font] {
                if let index = $0.index, let face = font.face {
                    return index > 0 && index < CTFontGetGlyphCount(face)
                }
                return font.outlines[String($0.code)] != nil || $0.text.trimmingCharacters(in: .whitespaces).isEmpty
            }
            return false
        }
    }

    private func draw(_ patch: RtexPagePatch, over page: PDFPage) -> PDFPage? {
        guard page.rotation == 0, canDraw(patch.overlay),
              (patch.whole.map(canDraw) ?? true),
              let data = CFDataCreateMutable(nil, 0), let consumer = CGDataConsumer(data: data) else {
            return page.copy() as? PDFPage
        }
        var box = page.bounds(for: .mediaBox)
        guard let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        context.beginPDFPage(nil)
        if let whole = patch.whole {
            draw(whole, in: context, box: box)
        } else {
            guard let reference = page.pageRef else { return nil }
            context.saveGState()
            let clip = CGMutablePath()
            clip.addRect(box)
            for rect in patch.erase where rect.count == 4 {
                clip.addRect(CGRect(x: box.minX + rect[0], y: box.maxY - rect[1] - rect[3], width: rect[2], height: rect[3]))
            }
            context.addPath(clip)
            context.clip(using: .evenOdd)
            context.drawPDFPage(reference)
            context.restoreGState()
        }
        draw(patch.overlay, in: context, box: box)
        context.endPDFPage()
        context.closePDF()
        guard let result = PDFDocument(data: data as Data)?.page(at: 0) else { return nil }
        for annotation in page.annotations where annotation.type == "Link" {
            if let copy = annotation.copy() as? PDFAnnotation { result.addAnnotation(copy) }
        }
        return result
    }

    private func draw(_ ink: RtexInk, in context: CGContext, box: CGRect) {
        for rule in ink.rules where rule.width > 0 && rule.height > 0 {
            context.setFillColor(color(rule.color))
            context.fill(CGRect(x: box.minX + rule.x, y: box.maxY - rule.y - rule.height,
                                width: rule.width, height: rule.height))
        }
        for glyph in ink.glyphs where glyph.size > 0 {
            let x = box.minX + glyph.x, y = box.maxY - glyph.y
            guard let font = fonts[glyph.font] else { continue }
            let path: CGPath?
            if let face = font.face, let index = glyph.index, index > 0, index <= Int(UInt16.max) {
                if let cached = font.paths[index] { path = cached }
                else {
                    path = CTFontCreatePathForGlyph(face, CGGlyph(index), nil)
                    fonts[glyph.font]?.paths[index] = path
                }
            } else {
                path = outline(font: glyph.font, code: glyph.code)
            }
            if let path {
                let scale = glyph.size / font.units
                var transform = CGAffineTransform(a: scale * glyph.stretch, b: 0, c: scale * glyph.shear, d: scale, tx: x, ty: y)
                if let adjusted = path.copy(using: &transform) {
                    context.setFillColor(color(glyph.color))
                    context.addPath(adjusted)
                    context.fillPath()
                }
            }
            // Outlines keep TeX's appearance. A positioned Unicode text layer
            // keeps currently rendered characters selectable in PDFKit.
            if !glyph.text.isEmpty {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: glyph.text,
                    attributes: [NSAttributedString.Key(kCTFontAttributeName as String): selectionFace]))
                let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                context.saveGState()
                context.translateBy(x: x, y: y)
                context.scaleBy(x: max(0.005, glyph.width / max(1, advance)), y: glyph.size / 100)
                context.textMatrix = .identity
                context.textPosition = .zero
                context.setTextDrawingMode(.invisible)
                CTLineDraw(line, context)
                context.restoreGState()
            }
        }
    }

    private func outline(font id: Int, code: Int) -> CGPath? {
        guard let font = fonts[id] else { return nil }
        if let path = font.paths[code] { return path }
        guard let description = font.outlines[String(code)] else { return nil }
        var tokens = description.split(whereSeparator: \.isWhitespace)[...]
        let path = CGMutablePath()
        func number() -> CGFloat? {
            guard let token = tokens.popFirst(), let number = Double(token), number.isFinite else { return nil }
            return CGFloat(number)
        }
        func point() -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return CGPoint(x: x, y: y)
        }
        while let token = tokens.popFirst() {
            if token == "Z" { path.closeSubpath(); continue }
            guard let x = Double(token.dropFirst()), x.isFinite, let y = number() else { return nil }
            let p = CGPoint(x: x, y: y)
            switch token.first {
            case "M": path.move(to: p)
            case "L": path.addLine(to: p)
            case "C":
                guard let second = point(), let end = point() else { return nil }
                path.addCurve(to: end, control1: p, control2: second)
            default: return nil
            }
        }
        fonts[id]?.paths[code] = path
        return path
    }

    private func color(_ parts: [CGFloat]) -> CGColor {
        guard parts.count == 3 else { return NSColor.black.cgColor }
        return CGColor(red: parts[0], green: parts[1], blue: parts[2], alpha: 1)
    }
}
