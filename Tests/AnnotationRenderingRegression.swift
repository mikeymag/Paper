import AppKit
import CoreText
import PDFKit
import QuartzCore

@main struct AnnotationRenderingRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let pdfData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: pdfData)!, mediaBox: &mediaBox, nil)!
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 80, y: 550)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(
            string: "Highlight this line without a black border.",
            attributes: [.font: NSFont.systemFont(ofSize: 20)])), context)
        context.endPDFPage()
        context.closePDF()
        let document = PDFDocument(data: pdfData as Data)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 1000),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        window.contentView = view
        view.document = document
        view.scaleFactor = 1.2
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()

        func mouse(_ point: CGPoint, type: NSEvent.EventType, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
        }
        func undo() {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
        }
        func drag(from start: CGPoint, to end: CGPoint, steps: Int = 20, expectsAnnotation: Bool = true) {
            view.mouseDown(with: mouse(start, type: .leftMouseDown))
            for step in 1...steps {
                let fraction = CGFloat(step) / CGFloat(steps)
                let point = CGPoint(x: start.x + (end.x - start.x) * fraction,
                                    y: start.y + (end.y - start.y) * fraction)
                view.mouseDragged(with: mouse(point, type: .leftMouseDragged))
                if expectsAnnotation {
                    if view.selectedAnnotationTool == .eraser {
                        precondition(!page.annotations.isEmpty)
                    } else {
                        let overlay = view.subviews.compactMap { $0 as? AnnotationDrawingOverlay }.first!
                        precondition(overlay.hasActiveDrawing, "Each drag event must update the live drawing layer")
                    }
                }
            }
            view.mouseUp(with: mouse(end, type: .leftMouseUp))
        }
        func render(_ annotation: PaperTextAnnotation, scale: CGFloat, name: String) throws -> Int {
            let rect = annotation.bounds.insetBy(dx: -4, dy: -4)
            let context = CGContext(data: nil, width: Int(ceil(rect.width * scale)), height: Int(ceil(rect.height * scale)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -rect.minX, y: -rect.minY)
            annotation.draw(with: .cropBox, in: context)
            let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
            try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-\(name).png"))
            var darkPixels = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    let color = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                    if color.redComponent < 0.25 && color.greenComponent < 0.25 && color.blueComponent < 0.25 { darkPixels += 1 }
                }
            }
            return darkPixels
        }

        // Finishing on the first click must not reopen an empty editor on the second click.
        view.selectedAnnotationTool = .textBox
        view.textBoxStyle = TextBoxStyle(color: .black, fontSize: 18)
        view.mouseDown(with: mouse(CGPoint(x: 80, y: 670), type: .leftMouseDown, clicks: 2))
        let editor = window.firstResponder as! NSTextView
        let text = "Sharp text: ABC123\n中文文字：编辑结束后也应清晰。"
        editor.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        let editorSize = editor.superview!.bounds.size
        let finishPoint = CGPoint(x: 500, y: 300)
        view.mouseDown(with: mouse(finishPoint, type: .leftMouseDown))
        precondition(!editor.isEditable && !editor.isSelectable && window.firstResponder !== editor,
                     "A single outside click must finalize text without replacing its displayed glyphs")
        view.mouseDown(with: mouse(finishPoint, type: .leftMouseDown, clicks: 2))
        precondition(!(window.firstResponder is NSTextView), "The second finishing click must not start a new editor")
        let annotation = page.annotations.first as! PaperTextAnnotation
        precondition(annotation.contents == text && annotation.textFontSize == 18)
        precondition(annotation.bounds.size == editorSize, "Finalizing must keep the editor's text geometry")
        let pixels2 = try render(annotation, scale: 2, name: "text-finalized-2x")
        let pixels4 = try render(annotation, scale: 4, name: "text-finalized-4x")
        precondition(pixels2 > 500 && pixels4 > pixels2 * 3, "Final text must render real glyphs at the requested resolution")
        let data = document.dataRepresentation()!
        let cgDocument = CGPDFDocument(CGDataProvider(data: data as CFData)!)!
        var annotations: CGPDFArrayRef?
        CGPDFDictionaryGetArray(cgDocument.page(at: 1)!.dictionary!, "Annots", &annotations)
        var dict: CGPDFDictionaryRef?
        CGPDFArrayGetDictionary(annotations!, 0, &dict)
        var ap: CGPDFDictionaryRef?
        CGPDFDictionaryGetDictionary(dict!, "AP", &ap)
        var stream: CGPDFStreamRef?
        CGPDFDictionaryGetStream(ap!, "N", &stream)
        var format = CGPDFDataFormat.raw
        let appearance = CGPDFStreamCopyData(stream!, &format)! as Data
        let operators = String(data: appearance, encoding: .isoLatin1)!
        precondition(operators.contains("BT") && operators.contains("TJ") && !operators.contains(" Do"),
                     "Text must be saved as vector glyphs, not a scaled bitmap")
        undo()
        precondition(page.annotations.isEmpty, "Undo must remove finalized text")

        let startTime = ProcessInfo.processInfo.systemUptime
        var worstGesture: TimeInterval = 0
        for tool in [AnnotationTool.pen, .highlighter] {
            view.selectedAnnotationTool = tool
            view.penMode = .freehand
            view.highlighterMode = .freehand
            view.penStyle = AnnotationStyle(color: .systemRed, lineWidth: 4)
            view.highlighterStyle = AnnotationStyle(color: NSColor.systemYellow.withAlphaComponent(0.35), lineWidth: 18)
            for index in 0..<10 {
                let begin = ProcessInfo.processInfo.systemUptime
                drag(from: CGPoint(x: 80, y: 430 - index * 3), to: CGPoint(x: 300, y: 450 - index * 3), steps: 60)
                worstGesture = max(worstGesture, ProcessInfo.processInfo.systemUptime - begin)
                let ink = page.annotations.last!
                precondition(ink.type == "Ink" && ink.bounds.width < 250 && ink.bounds.height < 50,
                             "Ink must cover only its trajectory, not the whole page")
                precondition(ink.paths!.first!.bounds.width > 200, "Stroke points must survive local-coordinate conversion")
                if index == 0 {
                    let exportedDocument = PDFDocument(data: document.dataRepresentation()!)!
                    let exportedPage = exportedDocument.page(at: 0)!
                    let rendered = exportedPage.thumbnail(of: CGSize(width: 1224, height: 1584), for: .cropBox)
                    let bitmap = NSBitmapImageRep(data: rendered.tiffRepresentation!)!
                    let path = "/tmp/Paper-\(tool.rawValue)-rendered.png"
                    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
                    var coloredPixels = 0
                    for y in 670..<750 {
                        for x in 155..<610 {
                            let color = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                            if color.redComponent > 0.7 && color.blueComponent < 0.85 { coloredPixels += 1 }
                        }
                    }
                    precondition(coloredPixels > 500, "Pen/highlighter ink must render at its actual PDF position")
                }
                undo()
                precondition(page.annotations.isEmpty, "Undo must remove the latest stroke")
            }
        }

        // Pause straightening, including removal of the old curved extent.
        view.selectedAnnotationTool = .pen
        view.mouseDown(with: mouse(CGPoint(x: 100, y: 400), type: .leftMouseDown))
        view.mouseDragged(with: mouse(CGPoint(x: 170, y: 470), type: .leftMouseDragged))
        view.mouseDragged(with: mouse(CGPoint(x: 300, y: 400), type: .leftMouseDragged))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.55))
        let preview = view.subviews.compactMap { $0 as? AnnotationDrawingOverlay }.first!
        precondition(page.annotations.isEmpty && (preview.layer!.sublayers!.last as! CAShapeLayer).path!.boundingBox.height < 1,
                     "A pause must straighten the live path without rewriting the PDF")
        view.mouseUp(with: mouse(CGPoint(x: 300, y: 400), type: .leftMouseUp))
        undo()
        precondition(page.annotations.isEmpty)

        for shape in [GeometricShape.rectangle, .triangle, .ellipse, .arrow] {
            view.penMode = .geometricShape
            view.selectedGeometricShape = shape
            drag(from: CGPoint(x: 100, y: 400), to: CGPoint(x: 300, y: 470))
            precondition(page.annotations.contains { $0.type == "Ink" }, "Each geometric tool must produce ink immediately")
            undo()
            precondition(page.annotations.isEmpty, "Undo must remove both the shape and editing handles")
        }

        // Both eraser modes share one undo group for each mouse gesture.
        for mode in [EraserMode.partial, .wholeStroke] {
            view.penMode = .freehand
            drag(from: CGPoint(x: 100, y: 400), to: CGPoint(x: 400, y: 400))
            let original = page.annotations.last!
            view.selectedAnnotationTool = .eraser
            view.eraserStyle = EraserStyle(diameter: 12, mode: mode)
            drag(from: CGPoint(x: 220, y: 400), to: CGPoint(x: 250, y: 400), steps: 10, expectsAnnotation: mode == .partial)
            if mode == .partial { precondition(page.annotations.count == 2, "Partial erasing must retain both ends") }
            else { precondition(page.annotations.isEmpty, "Whole-stroke erasing must remove the stroke") }
            undo()
            precondition(page.annotations.count == 1 && page.annotations.first === original,
                         "One undo must restore the entire eraser gesture")
            undo()
            precondition(page.annotations.isEmpty)
            view.selectedAnnotationTool = .pen
        }

        view.selectedAnnotationTool = .highlighter
        view.highlighterMode = .textUnderline
        drag(from: CGPoint(x: 83, y: 555), to: CGPoint(x: 315, y: 555))
        let highlight = page.annotations.last!
        precondition(highlight.type == "Highlight" && highlight.quadrilateralPoints?.count == 4,
                     "Text highlighting must use native markup rather than a stroked rectangle")
        precondition(highlight.border == nil || highlight.border!.lineWidth == 0, "A highlight must not have a black border")
        let highlightData = document.dataRepresentation()!
        let saved = PDFDocument(data: highlightData)!.page(at: 0)!.annotations.last!
        precondition(saved.type == "Highlight" && saved.quadrilateralPoints?.count == 4,
                     "Native highlighting must remain portable after saving")
        precondition(saved.contents == nil && saved.popup == nil && !PaperInkMetadata.read(from: saved).isEmpty,
                     "Highlighter metadata must not create note icons")
        view.selectedAnnotationTool = .eraser
        view.eraserStyle = EraserStyle(diameter: 12, mode: .partial)
        drag(from: CGPoint(x: 200, y: 555), to: CGPoint(x: 210, y: 555), steps: 4)
        precondition(page.annotations.count == 2 && page.annotations.allSatisfy { $0.type == "Highlight" },
                     "Partial erasing must retain borderless highlight segments")
        undo()
        precondition(page.annotations.count == 1 && page.annotations.first === highlight)
        undo()
        precondition(page.annotations.isEmpty)

        // Old BodhiPDF rectangle highlights are migrated, unrelated rectangles are untouched.
        let old = PDFAnnotation(bounds: CGRect(x: 100, y: 400, width: 200, height: 20), forType: .square, withProperties: nil)
        old.color = .clear
        old.interiorColor = NSColor.systemYellow.withAlphaComponent(0.35)
        old.border = PDFBorder()
        old.border!.lineWidth = 0
        old.contents = "SimplePDFReaderInk|20|100,410;300,410"
        let unrelated = PDFAnnotation(bounds: old.bounds.offsetBy(dx: 0, dy: -50), forType: .square, withProperties: nil)
        page.addAnnotation(old)
        page.addAnnotation(unrelated)
        view.rebuildTrackedInkStrokes()
        precondition(page.annotations.contains { $0.type == "Highlight" } && page.annotations.contains { $0 === unrelated })
        try highlightData.write(to: URL(fileURLWithPath: "/tmp/Paper-rendering-regression.pdf"))
        print("PASS: single/double-click finalizing, 2x/4x vector text, 1,200 drawing events, all four shapes, pause straightening, both erasers, native highlights, persistence and undo")
        print("Gesture stress elapsed:", ProcessInfo.processInfo.systemUptime - startTime, "seconds; worst 60-event gesture:", worstGesture)
    }
}
