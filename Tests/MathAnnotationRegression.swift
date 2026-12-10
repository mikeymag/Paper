import AppKit
import PDFKit

@main struct MathAnnotationRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        var completed = false
        var failure: Error?
        Task { @MainActor in
            do { try await exercise() } catch { failure = error }
            completed = true
        }
        let deadline = Date(timeIntervalSinceNow: 120)
        while !completed && Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        precondition(completed, "Math regression timed out")
        if let failure { throw failure }
    }

    @MainActor static func exercise() async throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Paper/MathResources.bundle/Contents/Resources")
        let renderer = MathFormulaRenderer(resourceURL: resources)
        MathFormulaRenderer.shared = renderer
        let style = TextBoxStyle(color: .black, fontSize: 20)
        func source(_ value: String) -> NSAttributedString {
            LiteralTextAnnotationRenderer().render(value, style: style)
        }
        func formulas(_ text: NSAttributedString) -> [(NSRange, MathTextAttachment)] {
            var values: [(NSRange, MathTextAttachment)] = []
            text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                if let formula = value as? MathTextAttachment { values.append((range, formula)) }
            }
            return values
        }
        let input = "中文 **bold** and *italic*: $K_{i=1}$, $\\frac{a}{b}$ next.\n\\[\\sum_{i=1}^{n} i^2 = \\frac{n(n+1)(2n+1)}{6}\\]\nEnd"
        let rendered = try await TextMarkup.render(source(input), fontSize: 20, maximumWidth: 500, renderer: renderer)
        precondition(formulas(rendered).count == 3)
        precondition(TextMarkup.restoreSource(rendered).string == input, "Cmd+K must preserve TeX delimiters and Markdown")
        let escaped = #"Literal \$5, `code`, [link](url), <tag>, ~~text~~, - item"#
        let literal = try await TextMarkup.render(source(escaped), fontSize: 20, maximumWidth: 500, renderer: renderer)
        precondition(literal.string == escaped, "Unsupported Markdown must stay literal")
        let matrix = try await TextMarkup.render(source(#"Before\[\begin{pmatrix}a&b\\c&d\end{pmatrix}\]After"#),
            fontSize: 20, maximumWidth: 500, renderer: renderer)
        precondition(matrix.string == "Before\n\u{fffc}\nAfter")
        precondition(TextMarkup.restoreSource(matrix).string == #"Before\[\begin{pmatrix}a&b\\c&d\end{pmatrix}\]After"#)
        do {
            _ = try await TextMarkup.render(source(#"Keep $\unknownPaperCommand{x}$ unchanged"#), fontSize: 20,
                maximumWidth: 500, renderer: renderer)
            preconditionFailure("Invalid TeX must not silently replace the source")
        } catch { print("PASS: invalid TeX rejected without touching source") }

        let small = formulas(rendered)[0].1
        func raster(_ formula: MathTextAttachment, name: String) throws -> CGImage {
            let context = CGContext(data: nil, width: Int(ceil(formula.size.width * 3)), height: Int(ceil(formula.size.height * 3)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.scaleBy(x: 3, y: 3)
            formula.draw(in: context, rect: CGRect(origin: .zero, size: formula.size))
            let image = context.makeImage()!
            let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
            var painted = 0
            for y in 0..<context.height {
                for x in 0..<context.width where pixels[y * context.bytesPerRow + x * 4 + 3] > 20 { painted += 1 }
            }
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                .write(to: URL(fileURLWithPath: "/tmp/Paper-math-\(name).png"))
            try formula.asset.pdf.write(to: URL(fileURLWithPath: "/tmp/Paper-math-\(name).pdf"))
            print("FORMULA PIXELS", name, painted, "of", context.width * context.height, "PDF bytes", formula.asset.pdf.count)
            fflush(stdout)
            precondition(painted > 20 && painted < context.width * context.height / 2,
                         "Formula tint must paint glyphs, never a solid background rectangle")
            return image
        }
        _ = try raster(small, name: "black")
        _ = try raster(small.restyled(fontSize: 40, color: .systemRed, maximumWidth: 500), name: "red")
        for index in 0..<3 {
            let cold = MathFormulaRenderer(resourceURL: resources)
            let asset = try await cold.render(#"K_{i=1}"#, display: false)
            let formula = MathTextAttachment(source: "$K_{i=1}$", display: false, asset: asset,
                fontSize: 20, color: .black, maximumWidth: 500)
            _ = try raster(formula, name: "cold-\(index)")
        }
        let vectorData = NSMutableData()
        var vectorBox = CGRect(x: 0, y: 0, width: 200, height: 100)
        let vectorContext = CGContext(consumer: CGDataConsumer(data: vectorData)!, mediaBox: &vectorBox, nil)!
        vectorContext.beginPDFPage(nil)
        small.restyled(fontSize: 40, color: .systemRed, maximumWidth: 500).drawForExport(in: vectorContext,
            rect: CGRect(x: 10, y: 10, width: small.size.width * 2, height: small.size.height * 2))
        vectorContext.endPDFPage(); vectorContext.closePDF()
        try (vectorData as Data).write(to: URL(fileURLWithPath: "/tmp/Paper-math-vector-tint.pdf"))
        let vectorDocument = PDFDocument(data: vectorData as Data)!
        let vectorImage = vectorDocument.page(at: 0)!.thumbnail(of: CGSize(width: 600, height: 300), for: .mediaBox)
        let vectorBitmap = NSBitmapImageRep(data: vectorImage.tiffRepresentation!)!
        var redPixels = 0
        for y in 0..<vectorBitmap.pixelsHigh {
            for x in 0..<vectorBitmap.pixelsWide {
                let color = vectorBitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                if color.redComponent > 0.7 && color.greenComponent < 0.4 && color.blueComponent < 0.4 { redPixels += 1 }
            }
        }
        precondition(redPixels > 100 && redPixels < 10_000, "PDF export must contain red glyphs, not a rectangle")
        try vectorBitmap.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "/tmp/Paper-math-vector-tint.png"))
        let content = try TextAnnotationContent(rendered)
        let persisted = TextAnnotationContent.restore(rtf: content.rtf, formulas: content.formulas, styles: content.styles,
            fontSize: 20, maximumWidth: 500)!
        precondition(formulas(persisted).count == 3 && TextMarkup.restoreSource(persisted).string == input,
                     "Formulas and Markdown must survive persistence")
        let boldIndex = (rendered.string as NSString).range(of: "bold").location
        let boldFont = rendered.attribute(.font, at: boldIndex, effectiveRange: nil) as! NSFont
        precondition(NSFontManager.shared.traits(of: boldFont).contains(.boldFontMask))
        print("PASS: offline KaTeX, nested scripts, fractions, display math, matrix, literal syntax, transparent vector tint and metadata")

        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let pdf = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        pdf.beginPDFPage(nil); pdf.endPDFPage(); pdf.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 1000),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        window.contentView = view
        view.document = document
        view.scaleFactor = 1.25
        view.selectedAnnotationTool = .textBox
        view.textBoxStyle = style
        window.orderFront(nil)
        view.layoutDocumentView(); view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        func mouse(_ point: CGPoint, type: NSEvent.EventType = .leftMouseDown, clicks: Int = 2) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: clicks, pressure: 1)!
        }
        func key(_ value: String, shift: Bool = false) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.command, .shift] : .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: value,
                charactersIgnoringModifiers: value, isARepeat: false, keyCode: value == "k" ? 40 : 6)!
        }
        view.mouseDown(with: mouse(CGPoint(x: 80, y: 680)))
        let editor = window.firstResponder as! TextAnnotationTextView
        editor.insertText(input, replacementRange: NSRange(location: 0, length: 0))
        editor.keyDown(with: key("k"))
        let textFill = TextAnnotationFill(color: .systemYellow, opacity: 0.1)
        view.applyTextFormatting(.fillColor(textFill.color))
        view.applyTextFormatting(.fillOpacity(textFill.opacity))
        for _ in 0..<500 {
            if TextMarkup.isRendered(editor.attributedString()) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(formulas(editor.attributedString()).count == 3, "Cmd+K must convert every formula")
        view.keyDown(with: key("z"))
        precondition(editor.string == input, "Undo conversion must recover all original source")
        precondition(editor.annotationFill == textFill, "Formula undo keeps later background edits")
        view.keyDown(with: key("z", shift: true))
        precondition(formulas(editor.attributedString()).count == 3, "Redo must recover rendered formulas")
        editor.setSelectedRange(formulas(editor.attributedString())[0].0)
        view.applyTextFormatting(.color(.systemBlue))
        let blue = formulas(editor.attributedString())[0].1
        precondition(blue.color.isEqual(NSColor.systemBlue) && formulas(editor.attributedString())[1].1.color.isEqual(NSColor.black))
        view.keyDown(with: key("z"))
        precondition(formulas(editor.attributedString())[0].1.color.isEqual(NSColor.black), "Color undo must restore immutable formula")
        let sizeBefore = formulas(editor.attributedString())[0].1.size
        view.applyTextFormatting(.changeFontSize(1))
        let enlarged = formulas(editor.attributedString())[0].1
        precondition(abs(enlarged.size.height / sizeBefore.height - 1.05) < 0.001 && enlarged.fontSize == 21)
        let resizedBold = editor.textStorage!.attribute(.font, at: boldIndex, effectiveRange: nil) as! NSFont
        precondition(NSFontManager.shared.traits(of: resizedBold).contains(.boldFontMask), "Resizing must retain Markdown traits")
        view.keyDown(with: key("z"))
        precondition(formulas(editor.attributedString())[0].1.fontSize == 20)
        let started = ProcessInfo.processInfo.systemUptime
        for _ in 0..<30 {
            view.applyTextFormatting(.changeFontSize(1)); view.applyTextFormatting(.changeFontSize(-1))
            view.applyTextFormatting(.color(.systemRed)); view.applyTextFormatting(.color(.black))
        }
        print("FORMATTING SECONDS", ProcessInfo.processInfo.systemUptime - started)
        editor.setSelectedRange(formulas(editor.attributedString())[0].0)
        view.applyTextFormatting(.color(.systemBlue))
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        window.makeFirstResponder(view)
        let host = editor.superview as! TextAnnotationHost
        precondition(host.showsEditingOutline && host.fill == textFill)
        host.showsEditingOutline = false
        func capture(_ name: String) throws -> Data {
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let context = CGContext(data: nil, width: bitmap.pixelsWide, height: bitmap.pixelsHigh, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let rect = CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
            context.setFillColor(NSColor.white.cgColor); context.fill(rect); context.draw(bitmap.cgImage!, in: rect)
            try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
                .write(to: URL(fileURLWithPath: "/tmp/Paper-math-\(name).png"))
            return Data(bytes: bitmap.bitmapData!, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        }
        let pixels = try capture("editing")
        let editorFrame = editor.frame
        view.finishTextAnnotationEditing()
        precondition(editor.superview === host && editor.frame == editorFrame)
        let finalizedPixels = try capture("finalized")
        precondition(finalizedPixels == pixels, "Finalizing formulas must preserve the exact glyph bitmap")
        let annotation = page.annotations.first as! PaperTextAnnotation
        let originalBounds = annotation.bounds
        let originalText = annotation.attributedText
        let point = CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)
        view.mouseDown(with: mouse(point, clicks: 1))
        view.mouseDragged(with: mouse(CGPoint(x: point.x + 25, y: point.y - 15), type: .leftMouseDragged, clicks: 1))
        view.mouseUp(with: mouse(CGPoint(x: point.x + 25, y: point.y - 15), type: .leftMouseUp, clicks: 1))
        precondition(abs(annotation.bounds.minX - originalBounds.minX - 25) < 0.01 &&
            annotation.attributedText.isEqual(to: originalText) && !editor.isEditable,
            "Dragging must move one complete paragraph, not edit or split its formulas")
        view.keyDown(with: key("z"))
        precondition(annotation.bounds == originalBounds)
        let savedData = document.dataRepresentation()!
        try savedData.write(to: URL(fileURLWithPath: "/tmp/Paper-math-export.pdf"))
        let reopened = PDFDocument(data: savedData)!
        let saved = reopened.page(at: 0)!.annotations.first!
        precondition(saved.hasAppearanceStream)
        let payload = PaperTextAnnotation.readPayload(from: saved)!
        precondition(payload.fill == textFill, "Background and formulas persist together")
        precondition(formulas(payload.text).count == 3 && TextMarkup.restoreSource(payload.text).string == input)
        precondition(formulas(payload.text)[0].1.color.isEqual(NSColor.systemBlue), "Formula color must survive PDF save/reopen")
        let thumbnail = reopened.page(at: 0)!.thumbnail(of: CGSize(width: 1224, height: 1584), for: .cropBox)
        let savedBitmap = NSBitmapImageRep(data: thumbnail.tiffRepresentation!)!
        try savedBitmap.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "/tmp/Paper-math-export.png"))
        let bitmapScale = CGFloat(savedBitmap.pixelsWide) / 612
        let savedLayout = TextAnnotationLayout(text: annotation.attributedText, maximumWidth: annotation.layoutWidth, fontSize: 20)
        for (range, _) in formulas(annotation.attributedText) {
            let glyphs = savedLayout.manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = savedLayout.manager.boundingRect(forGlyphRange: glyphs, in: savedLayout.container)
            let left = Int((annotation.bounds.minX + TextAnnotationLayout.inset + rect.minX) * bitmapScale) + 2
            let top = Int((792 - annotation.bounds.maxY + TextAnnotationLayout.inset + rect.minY) * bitmapScale) + 2
            let right = min(savedBitmap.pixelsWide, left + Int(rect.width * bitmapScale) - 4)
            let bottom = min(savedBitmap.pixelsHigh, top + Int(rect.height * bitmapScale) - 4)
            var painted = 0
            for y in top..<bottom {
                for x in left..<right {
                    let color = savedBitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                    if min(color.redComponent, color.greenComponent, color.blueComponent) < 0.7 { painted += 1 }
                }
            }
            print("EXPORTED GLYPHS", range, rect, left, top, right, bottom, "painted", painted, "scale", bitmapScale)
            fflush(stdout)
            precondition(painted > 30 && painted < (right - left) * (bottom - top) / 2,
                         "Every exported formula must have visible glyphs at its native layout position")
        }
        try savedBitmap.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "/tmp/Paper-math-export.png"))
        PaperTextAnnotation.restoreAnnotations(in: reopened)
        precondition(reopened.page(at: 0)!.annotations.first is PaperTextAnnotation)

        view.mouseDown(with: mouse(point))
        let editing = window.firstResponder as! TextAnnotationTextView
        precondition(editing.string == input, "Reopening must immediately restore the editable TeX")
        editing.keyDown(with: key("k"))
        editing.insertText(" NEW", replacementRange: NSRange(location: editing.string.utf16.count, length: 0))
        try await Task.sleep(for: .milliseconds(200))
        precondition(editing.string == input + " NEW", "Typing during async rendering must never be overwritten")
        view.finishTextAnnotationEditing()
        await FinalTextRendering.wait(for: document)
        precondition(formulas(annotation.attributedText).count == 3 && annotation.sourceText?.string == input + " NEW")
        view.mouseDown(with: mouse(CGPoint(x: 95, y: 460)))
        let listEditor = window.firstResponder as! TextAnnotationTextView
        let listSource = "- **Bold** and $m^2$\n3. *Italic*\n4 next\n\\[\\frac{a}{b}\\]\n$\\unknownPaperCommand{x}$"
        listEditor.insertText(listSource, replacementRange: NSRange(location: 0, length: 0))
        view.finishTextAnnotationEditing()
        await FinalTextRendering.wait(for: document)
        let list = page.annotations.last as! PaperTextAnnotation
        precondition(list.sourceText?.string == listSource)
        precondition(list.attributedText.string.hasPrefix("•  Bold and "))
        precondition(list.attributedText.string.contains("3.  Italic\n4.  next"))
        precondition(formulas(list.attributedText).count == 2)
        precondition(list.attributedText.string.contains("$\\unknownPaperCommand{x}$"))
        precondition(formulas(list.attributedText).last?.1.display == true)
        func checkCentered(_ text: NSAttributedString, width: CGFloat) {
            let layout = TextAnnotationLayout(text: text, maximumWidth: width, fontSize: list.textFontSize)
            let display = formulas(text).last!.0
            let glyphs = layout.manager.glyphRange(forCharacterRange: display, actualCharacterRange: nil)
            let rect = layout.manager.boundingRect(forGlyphRange: glyphs, in: layout.container)
            precondition(abs(rect.midX + TextAnnotationLayout.inset - layout.size.width / 2) < 1.5,
                         "A centered formula needs equal gutters: \(rect), box \(layout.size), text \(text.string)")
        }
        checkCentered(list.attributedText, width: list.layoutWidth)
        let savedList = PDFDocument(data: document.dataRepresentation()!)!.page(at: 0)!.annotations.last!
        let savedListPayload = PaperTextAnnotation.readPayload(from: savedList)!
        precondition(savedListPayload.source?.string == listSource)
        checkCentered(savedListPayload.text, width: savedListPayload.layoutWidth)
        view.mouseDown(with: mouse(CGPoint(x: list.bounds.midX, y: list.bounds.midY)))
        let restoredEditor = window.firstResponder as! TextAnnotationTextView
        precondition(restoredEditor.string == listSource)
        view.finishTextAnnotationEditing()
        precondition(list.attributedText.string.hasPrefix("•  Bold and "))
        view.prepareForDocumentChange()
        window.orderOut(nil)
        print("PASS: Cmd+K toggle/undo/redo, single-formula color and undo, size/bold preservation, rapid formatting, identical handoff pixels, whole-paragraph move/undo, PDF save/reopen and stale-result cancellation")
    }
}
