import AppKit
import PDFKit
import CoreText

@main struct PDFRegionImageRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.setFillColor(NSColor.systemRed.cgColor)
        context.fill(CGRect(x: 80, y: 500, width: 300, height: 100))
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 80, y: 400, width: 300, height: 100))
        context.textPosition = CGPoint(x: 100, y: 560)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "TOP: original PDF",
            attributes: [.font: NSFont.systemFont(ofSize: 18)])), context)
        context.endPDFPage()
        context.closePDF()
        let document = PDFDocument(data: data as Data)!, page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 950),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3500, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1000, height: 950))
        window.contentView = view
        view.document = document
        view.scaleFactor = 1
        window.orderFront(nil)
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let region = PDFRegionSelection(page: page, bounds: CGRect(x: 80, y: 400, width: 300, height: 200))
        let snapshot = PDFRegionSnapshot.capture(region, in: view)!
        precondition(snapshot.pointSize == CGSize(width: 300, height: 200))
        view.scaleFactor = 1.25
        view.layoutDocumentView()
        precondition(PDFRegionSnapshot.capture(region, in: view)?.pointSize == snapshot.pointSize,
                     "A captured image's original size must be independent of viewing zoom")
        view.scaleFactor = 1
        view.layoutDocumentView()
        let bitmap = NSBitmapImageRep(cgImage: snapshot.cgImage!)
        let top = bitmap.colorAt(x: 20, y: 20)!.usingColorSpace(.deviceRGB)!
        let bottom = bitmap.colorAt(x: 20, y: bitmap.pixelsHigh - 20)!.usingColorSpace(.deviceRGB)!
        precondition(top.redComponent > 0.7 && bottom.blueComponent > 0.7, "Capture must retain the PDF's upright orientation")
        try snapshot.png.write(to: URL(fileURLWithPath: "/tmp/Paper-region-capture.png"))
        let mark = PDFAnnotation(bounds: CGRect(x: 120, y: 480, width: 100, height: 60), forType: .square, withProperties: nil)
        mark.interiorColor = .systemGreen
        mark.color = .systemGreen
        page.addAnnotation(mark)
        let annotated = PDFRegionSnapshot.capture(region, in: view)!
        let annotatedPixels = NSBitmapImageRep(cgImage: annotated.cgImage!)
        let green = annotatedPixels.colorAt(x: 160, y: 160)!.usingColorSpace(.deviceRGB)!
        precondition(green.greenComponent > 0.5 && green.greenComponent > green.redComponent, "Captures must include saved annotations")
        page.removeAnnotation(mark)
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        view.regionCopyPasteboard = clipboard
        precondition(snapshot.copy(to: clipboard))
        precondition(clipboard.data(forType: .png) != nil && clipboard.data(forType: .tiff) != nil)
        precondition(PDFRegionSnapshot.read(from: clipboard)?.snapshot.pointSize == snapshot.pointSize)
        precondition(PDFRegionSnapshot.read(from: clipboard)?.sizeSpace == .page)
        var modified = 0
        view.onDocumentModified = { modified += 1 }
        func undo() {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "z",
                charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
        }
        window.makeFirstResponder(view)
        let insertion = view.convert(CGPoint(x: 185, y: 590), from: page)
        precondition(view.pasteClipboard(at: insertion))
        precondition(page.annotations.last is PaperImageAnnotation)
        let pasted = view.convert(page.annotations.last!.bounds, from: page)
        precondition(abs(pasted.minX - insertion.x) < 0.01 && abs(pasted.maxY - insertion.y) < 0.01)
        undo()
        view.scaleFactor = 1.5
        view.layoutDocumentView()
        let zoomedAnchor = view.convert(CGPoint(x: 185, y: 590), from: page)
        precondition(view.pasteClipboard(at: zoomedAnchor))
        precondition(abs(view.convert(page.annotations.last!.bounds, from: page).width - 450) < 0.1)
        undo()
        clipboard.clearContents()
        clipboard.setData(snapshot.png, forType: .png)
        let external = PDFRegionSnapshot.read(from: clipboard)
        precondition(external?.sizeSpace == .view && external?.snapshot.pointSize == snapshot.pointSize)
        precondition(view.pasteClipboard(at: zoomedAnchor))
        let externalBounds = view.convert(page.annotations.last!.bounds, from: page)
        precondition(abs(externalBounds.width - 300) < 0.1 && abs(externalBounds.height - 200) < 0.1,
                     "Retina screenshots must keep their logical size at paste time, even at a non-default PDF zoom")
        undo()
        view.scaleFactor = 1
        view.layoutDocumentView()
        for tool in [AnnotationTool.browse, .pen, .eraser, .highlighter, .textBox, .areaSnapshot] {
            view.selectedAnnotationTool = tool
            precondition(view.insertImage(snapshot, at: view.convert(CGPoint(x: 200, y: 250), from: page)))
            precondition(page.annotations.last is PaperImageAnnotation)
            undo()
            precondition(page.annotations.isEmpty, "Image insertion must undo in every tool mode")
        }
        clipboard.clearContents()
        let quote = String(repeating: "A wrapped sentence. ", count: 8)
        clipboard.setString(quote, forType: .string)
        for tool in [AnnotationTool.browse, .pen, .eraser, .highlighter, .textBox, .areaSnapshot] {
            view.selectedAnnotationTool = tool
            precondition(view.pasteClipboard(at: view.convert(CGPoint(x: 608, y: 25), from: page)))
            let annotation = page.annotations.last as! PaperTextAnnotation
            precondition(annotation.contents == quote && annotation.bounds.width <= 204.01 && annotation.bounds.height > 35)
            precondition(annotation.bounds.maxX <= 604.01 && annotation.bounds.minY >= 7.99)
            undo()
            precondition(page.annotations.isEmpty)
        }
        view.selectedAnnotationTool = .browse
        precondition(view.insertImage(snapshot, at: insertion))
        let editableImage = page.annotations.last as! PaperImageAnnotation
        let original = editableImage.bounds
        func event(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, at: CGPoint(x: original.midX, y: original.midY), clicks: 2))
        view.mouseUp(with: event(.leftMouseUp, at: CGPoint(x: original.midX, y: original.midY)))
        view.mouseDown(with: event(.leftMouseDown, at: CGPoint(x: original.maxX, y: original.maxY)))
        let expanded = CGPoint(x: original.maxX + 30, y: original.maxY + 20)
        view.mouseDragged(with: event(.leftMouseDragged, at: expanded))
        precondition(editableImage.bounds == original, "Image bounds must remain fixed during the preview")
        view.mouseUp(with: event(.leftMouseUp, at: expanded))
        precondition(abs(editableImage.bounds.width - 330) < 0.01 && abs(editableImage.bounds.height - 220) < 0.01)
        undo()
        precondition(editableImage.bounds == original)
        let middle = CGPoint(x: original.midX, y: original.midY)
        let moved = CGPoint(x: middle.x + 16, y: middle.y + 12)
        view.mouseDown(with: event(.leftMouseDown, at: middle))
        view.mouseDragged(with: event(.leftMouseDragged, at: moved))
        view.mouseUp(with: event(.leftMouseUp, at: moved))
        precondition(editableImage.bounds == original, "A finalized image must not move when dragged")
        view.mouseDown(with: event(.leftMouseDown, at: middle, clicks: 2))
        view.mouseUp(with: event(.leftMouseUp, at: middle))
        view.mouseDown(with: event(.leftMouseDown, at: middle))
        view.mouseDragged(with: event(.leftMouseDragged, at: moved))
        view.mouseUp(with: event(.leftMouseUp, at: moved))
        precondition(abs(editableImage.bounds.minX - original.minX - 16) < 0.01)
        undo()
        let deletion = view.menu(for: event(.rightMouseDown, at: middle))!.items[0]
        precondition(deletion.title == "删除" && NSApp.sendAction(deletion.action!, to: deletion.target, from: deletion))
        precondition(page.annotations.isEmpty)
        undo()
        precondition(page.annotations.first === editableImage)
        undo()
        let generalCount = NSPasteboard.general.changeCount
        var payload = snapshot
        payload.dragAnchor = CGPoint(x: 0.2, y: 0.8)
        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        dragBoard.writeObjects([payload.pasteboardItem()!])
        let dropPoint = view.convert(CGPoint(x: 300, y: 300), from: page)
        let drag = ImageDraggingInfo(pasteboard: dragBoard, location: view.convert(dropPoint, to: nil), window: window)
        precondition(view.draggingEntered(drag) == .copy && view.prepareForDragOperation(drag))
        precondition(view.performDragOperation(drag))
        let placed = view.convert(page.annotations.last!.bounds, from: page)
        precondition(abs((placed.minX + placed.width * 0.2) - dropPoint.x) < 0.1)
        precondition(abs((placed.minY + placed.height * 0.8) - dropPoint.y) < 0.1)
        precondition(NSPasteboard.general.changeCount == generalCount, "Preview drag must not overwrite the system clipboard")
        undo()
        precondition(modified >= 12)
        for rotation in [0, 90, 180, 270] {
            page.rotation = rotation
            view.layoutDocumentView()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
            let rotated = PDFRegionSnapshot.capture(region, in: view)!
            let expected = view.convert(region.bounds, from: page).size
            precondition(abs(rotated.pointSize.width - expected.width) < 0.1)
            precondition(view.insertImage(snapshot, at: view.convert(CGPoint(x: 250, y: 250), from: page)))
            let image = page.annotations.last!
            let inserted = PDFRegionSnapshot.capture(PDFRegionSelection(page: page, bounds: image.bounds), in: view)!
            let pixels = NSBitmapImageRep(cgImage: inserted.cgImage!)
            let insertedTop = pixels.colorAt(x: 20, y: 20)!.usingColorSpace(.deviceRGB)!
            let insertedBottom = pixels.colorAt(x: 20, y: pixels.pixelsHigh - 20)!.usingColorSpace(.deviceRGB)!
            precondition(insertedTop.redComponent > 0.7 && insertedBottom.blueComponent > 0.7,
                "An image placed on a rotated page must remain upright: \(rotation)")
            undo()
        }
        page.rotation = 0
        view.layoutDocumentView()
        precondition(view.insertImage(snapshot, at: view.convert(CGPoint(x: 240, y: 240), from: page)))
        let saved = document.dataRepresentation()!
        let cgDocument = CGPDFDocument(CGDataProvider(data: saved as CFData)!)!
        var annots: CGPDFArrayRef?, dictionary: CGPDFDictionaryRef?, appearance: CGPDFDictionaryRef?, stream: CGPDFStreamRef?
        CGPDFDictionaryGetArray(cgDocument.page(at: 1)!.dictionary!, "Annots", &annots)
        precondition(annots != nil)
        CGPDFArrayGetDictionary(annots!, 0, &dictionary)
        CGPDFDictionaryGetDictionary(dictionary!, "AP", &appearance)
        precondition(appearance != nil, "Saved images need a portable PDF appearance, not only private app metadata")
        CGPDFDictionaryGetStream(appearance!, "N", &stream)
        precondition(stream != nil)
        let reopened = PDFDocument(data: saved)!
        let nativePreview = reopened.page(at: 0)!.thumbnail(of: CGSize(width: 612, height: 792), for: .mediaBox)
        let nativePixels = NSBitmapImageRep(cgImage: nativePreview.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        let center = page.annotations.last!.bounds
        let visibleBlue = nativePixels.colorAt(x: Int(center.midX), y: Int(792 - center.minY - center.height * 0.25))!.usingColorSpace(.deviceRGB)!
        precondition(visibleBlue.blueComponent > 0.7, "Images must display in ordinary PDF readers without restoring private metadata")
        PaperImageAnnotation.restoreAnnotations(in: reopened)
        precondition(reopened.page(at: 0)!.annotations[0] is PaperImageAnnotation)
        let reopenedImage = reopened.page(at: 0)!.annotations[0]
        precondition(PaperImageAnnotation.readSnapshot(from: reopenedImage)?.png == snapshot.png)
        // Standard image formats should still work after other applications discard private clipboard data.
        clipboard.clearContents()
        clipboard.setData(snapshot.png, forType: .png)
        precondition(PDFRegionSnapshot.read(from: clipboard) != nil)
        window.orderOut(nil)
        print("PASS: zoom-independent capture, image/text clipboard insertion and undo in every tool, image resize/move/delete undo, rotated-page placement and portable PDF export")
    }
}

final class ImageDraggingInfo: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingLocation: NSPoint
    let draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    init(pasteboard: NSPasteboard, location: NSPoint, window: NSWindow) {
        draggingPasteboard = pasteboard
        draggingLocation = location
        draggingDestinationWindow = window
    }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func resetSpringLoading() {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?,
        classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
