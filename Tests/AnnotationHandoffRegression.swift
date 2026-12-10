import AppKit
import PDFKit
import QuartzCore

@main struct AnnotationHandoffRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for _ in 0..<2 { context.beginPDFPage(nil); context.endPDFPage() }
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 1000),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        window.contentView = view
        view.document = document
        view.scaleFactor = 1.35
        window.orderFront(nil)
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        func wait() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15)) }
        wait()
        func mouse(_ point: CGPoint, _ type: NSEvent.EventType, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
        }
        func overlay() -> AnnotationDrawingOverlay {
            view.subviews.compactMap { $0 as? AnnotationDrawingOverlay }.first!
        }
        func pixels(_ layer: CALayer) -> Data {
            let context = CGContext(data: nil, width: 2000, height: 2000, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.scaleBy(x: 2, y: 2)
            layer.render(in: context)
            return Data(bytes: context.data!, count: context.bytesPerRow * context.height)
        }
        func undo() {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "z",
                charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
        }
        func descendants(_ layer: CALayer) -> [CALayer] {
            [layer] + (layer.sublayers ?? []).flatMap(descendants)
        }
        func assertNoNativeDuplicate() {
            let native = descendants(view.documentView!.layer!).filter {
                String(describing: type(of: $0)) == "PDFPageLayerAnnotationEffect"
            }
            precondition(native.allSatisfy(\.isHidden), "Native annotation effects must stay hidden")
        }

        for tool in [AnnotationTool.pen, .highlighter] {
            view.selectedAnnotationTool = tool
            view.penStyle = AnnotationStyle(color: .systemRed, lineWidth: 4)
            view.highlighterStyle = AnnotationStyle(color: NSColor.systemYellow.withAlphaComponent(0.35), lineWidth: 18)
            let start = CGPoint(x: 100.25, y: 400.35), end = CGPoint(x: 300.45, y: 450.65)
            view.mouseDown(with: mouse(start, .leftMouseDown))
            view.mouseDragged(with: mouse(end, .leftMouseDragged))
            let liveLayer = overlay().layer!.sublayers!.first!
            let before = pixels(overlay().layer!)
            precondition(before.contains { $0 != 0 }, "Live stroke must contain visible pixels")
            view.mouseUp(with: mouse(end, .leftMouseUp))
            precondition(overlay().layer!.sublayers!.first === liveLayer, "Mouse release must preserve the live layer")
            precondition(pixels(overlay().layer!) == before, "Release must not shift, clear or change stroke opacity")
            wait()
            precondition(pixels(overlay().layer!) == before, "Later page painting must not replace the stroke")
            assertNoNativeDuplicate()
            undo()
            precondition(page.annotations.isEmpty && overlay().finalizedPresentationCount == 0)
        }

        view.selectedAnnotationTool = .textBox
        view.mouseDown(with: mouse(CGPoint(x: 100.25, y: 550.35), .leftMouseDown, clicks: 2))
        let editor = window.firstResponder as! NSTextView
        editor.insertText("Clear handoff 中文\nSecond line", replacementRange: NSRange(location: NSNotFound, length: 0))
        let host = editor.superview as! TextAnnotationHost
        precondition(host.showsEditingOutline, "Editing has a dashed outline")
        // Compare only text presentation; the editing outline intentionally disappears.
        host.showsEditingOutline = false
        let placement = host.placement
        // Compare the glyph bitmap with the insertion caret already out of the way.
        window.makeFirstResponder(view)
        host.displayIfNeeded()
        func textPixels(_ label: String) -> Data {
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let raster = CGContext(data: nil, width: bitmap.pixelsWide, height: bitmap.pixelsHigh,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let rect = CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
            raster.setFillColor(NSColor.white.cgColor)
            raster.fill(rect)
            raster.draw(bitmap.cgImage!, in: rect)
            let opaque = NSBitmapImageRep(cgImage: raster.makeImage()!)
            try! opaque.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-handoff-\(label).png"))
            return Data(bytes: raster.data!, count: raster.bytesPerRow * raster.height)
        }
        let glyphs = textPixels("before")
        precondition(glyphs == textPixels("repeat"), "Control captures must be deterministic")
        let editorFrame = editor.frame
        view.finishTextAnnotationEditing()
        precondition(editor.superview === host && host.superview === view && host.placement == placement && editor.frame == editorFrame,
                     "Finalizing must retain the text view and exact placement")
        let finalGlyphs = textPixels("after")
        print("GLYPH DIFFERENCES", zip(glyphs, finalGlyphs).filter { $0 != $1 }.count, "of", glyphs.count)
        fflush(stdout)
        precondition(!editor.isEditable && !editor.isSelectable && finalGlyphs == glyphs,
                     "Only editing state may change, not displayed glyphs")
        wait()
        precondition(textPixels("later") == glyphs && host.placement == placement)
        assertNoNativeDuplicate()
        undo()
        precondition(page.annotations.isEmpty && host.superview == nil)

        let foreign = PDFAnnotation(bounds: CGRect(x: 100, y: 450, width: 90, height: 30), forType: .square, withProperties: nil)
        foreign.color = .systemRed
        foreign.interiorColor = .systemRed
        page.addAnnotation(foreign)
        let link = PDFAnnotation(bounds: CGRect(x: 100, y: 500, width: 70, height: 20), forType: .link, withProperties: nil)
        link.destination = PDFDestination(page: document.page(at: 1)!, at: CGPoint(x: 100, y: 600))
        page.addAnnotation(link)
        view.refreshAnnotationDisplay(on: page)
        for layer in overlay().layer!.sublayers ?? [] { layer.displayIfNeeded() }
        precondition(pixels(overlay().layer!).contains { $0 != 0 }, "Foreign annotations must still render")
        precondition(page.annotation(at: CGPoint(x: 130, y: 510)) === link && link.destination?.page === document.page(at: 1))
        let exported = PDFDocument(data: document.dataRepresentation()!)!
        precondition(exported.page(at: 0)!.displaysAnnotations && exported.page(at: 0)!.annotations.allSatisfy(\.shouldDisplay),
                     "Reader presentation must not write hidden flags into the PDF")
        view.prepareForDocumentChange()
        precondition(page.displaysAnnotations && document.page(at: 1)!.displaysAnnotations)
        view.document = exported
        view.rebuildTrackedInkStrokes()
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        wait()
        precondition(overlay().finalizedPresentationCount == 2, "Reopened foreign annotations must be presented")
        view.prepareForDocumentChange()
        window.orderOut(nil)
        print("PASS: identical stroke pixels at release and later painting; same text glyphs/view; undo cleanup; foreign annotations and links; portable save and restored page state")
    }
}
