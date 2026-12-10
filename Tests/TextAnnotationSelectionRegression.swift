import AppKit
import CoreText
import PDFKit
import QuartzCore

@main struct TextAnnotationSelectionRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for _ in 0..<2 {
            context.beginPDFPage(nil)
            context.textPosition = CGPoint(x: 60, y: 720)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(
                string: "Ordinary PDF text selection remains available.",
                attributes: [.font: NSFont.systemFont(ofSize: 16)])), context)
            context.endPDFPage()
        }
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
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        window.orderFront(nil)
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        var modifications = 0
        view.onDocumentModified = { modifications += 1 }
        func mouse(_ point: CGPoint, _ type: NSEvent.EventType = .leftMouseDown, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: clicks,
                pressure: type == .leftMouseUp ? 0 : 1)!
        }
        func key(_ code: UInt16, characters: String, flags: NSEvent.ModifierFlags = []) {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code)!)
        }
        func undo() { key(6, characters: "z", flags: .command) }
        func create(_ text: String, at point: CGPoint) -> PaperTextAnnotation {
            view.selectedAnnotationTool = .textBox
            view.mouseDown(with: mouse(point, clicks: 2))
            let editor = window.firstResponder as! NSTextView
            editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            view.finishTextAnnotationEditing()
            return page.annotations.last as! PaperTextAnnotation
        }
        func drag(_ start: CGPoint, _ end: CGPoint) {
            view.mouseDown(with: mouse(start))
            view.mouseDragged(with: mouse(end, .leftMouseDragged))
            view.mouseUp(with: mouse(end, .leftMouseUp))
        }
        func center(_ annotation: PDFAnnotation) -> CGPoint {
            CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)
        }
        let first = create("Move this paragraph 中文\nSecond line", at: CGPoint(x: 100, y: 600))
        let original = TextAnnotationSnapshot(annotation: first)
        let probe = TextAnnotationController(pdfView: view)
        for tool in [AnnotationTool.textBox, .browse] {
            view.selectedAnnotationTool = tool
            let start = center(first)
            let point = view.convert(start, from: page)
            precondition(probe.cursor(at: point, commandPressed: false) === NSCursor.openHand,
                         "Hovering finalized text must offer dragging without Command")
            precondition(view.hitTest(view.convert(point, to: view.superview)) === view,
                         "Finalized text must route mouse input to the reader")
            let before = first.bounds
            let count = modifications
            drag(start, CGPoint(x: start.x + 0.3, y: start.y - 0.2))
            precondition(first.bounds == before && modifications == count, "Click jitter must not move text or create changes")
            view.mouseDown(with: mouse(start))
            precondition(!(window.firstResponder is NSTextView), "Pressing finalized text must not start editing")
            for sample in 1...30 {
                view.mouseDragged(with: mouse(CGPoint(x: start.x + CGFloat(sample), y: start.y - CGFloat(sample)), .leftMouseDragged))
                precondition(first.contents == original.text.string && first.attributedText.isEqual(to: original.text))
                precondition(first.bounds == before, "Dragging must keep PDFKit bounds fixed until mouse-up")
            }
            view.mouseUp(with: mouse(CGPoint(x: start.x + 30, y: start.y - 30), .leftMouseUp))
            precondition(abs(first.bounds.minX - before.minX - 30) < 0.001 && abs(first.bounds.minY - before.minY + 30) < 0.001)
            precondition(modifications == count + 1, "One drag must produce one undoable change")
            undo()
            precondition(first.bounds == before, "Undo must restore the original position")
        }
        // A double-click still opens the editor; dragging an active selection is not movement.
        view.selectedAnnotationTool = .textBox
        let editPoint = center(first)
        view.mouseDown(with: mouse(editPoint))
        view.mouseUp(with: mouse(editPoint, .leftMouseUp))
        view.mouseDown(with: mouse(editPoint, clicks: 2))
        let editor = window.firstResponder as! NSTextView
        precondition(editor.string == original.text.string && editor.isEditable)
        editor.setSelectedRange(NSRange(location: 0, length: 4))
        editor.insertText("Drag", replacementRange: editor.selectedRange())
        view.finishTextAnnotationEditing()
        undo()
        precondition(first.attributedText.isEqual(to: original.text))

        view.selectedAnnotationTool = .browse
        let start = center(first)
        drag(start, CGPoint(x: -100, y: -100))
        precondition(first.bounds.minX >= 0 && first.bounds.minY >= 0, "Movement must stay inside its original page")
        undo()
        precondition(first.bounds == original.bounds)
        view.mouseDown(with: mouse(start))
        view.mouseDragged(with: mouse(CGPoint(x: start.x + 40, y: start.y - 30), .leftMouseDragged))
        undo()
        view.mouseDragged(with: mouse(CGPoint(x: start.x + 80, y: start.y - 60), .leftMouseDragged))
        view.mouseUp(with: mouse(CGPoint(x: start.x + 80, y: start.y - 60), .leftMouseUp))
        precondition(first.bounds == original.bounds, "Undo during a drag must not resume movement on release")

        let second = create("Keep this other paragraph", at: CGPoint(x: 300, y: 500))
        view.selectedAnnotationTool = .browse
        NSApp.sendEvent(mouse(center(second)))
        NSApp.sendEvent(mouse(center(second), .leftMouseUp))
        NSApp.sendEvent(mouse(center(second), clicks: 2))
        precondition((window.firstResponder as? NSTextView)?.string == second.contents,
                     "Double-click must reopen text for editing in browse mode")
        let editLocation = view.convert(center(second), from: page)
        precondition(view.hitTest(view.convert(editLocation, to: view.superview)) === window.firstResponder)
        view.finishTextAnnotationEditing()
        for tool in [AnnotationTool.browse, .textBox, .pen, .highlighter, .eraser, .areaSnapshot] {
            view.selectedAnnotationTool = tool
            let menu = view.menu(for: mouse(center(first), .rightMouseDown))
            precondition(menu?.items.map(\.title) == ["删除"])
            let item = menu!.items[0]
            precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
            precondition(first.page == nil && second.page === page)
            undo()
            precondition(first.page === page && first.bounds == original.bounds)
        }
        view.selectedAnnotationTool = .browse
        let selectedText = document.findString("Ordinary PDF text selection remains available.").first!
        view.setCurrentSelection(selectedText, animate: false)
        view.mouseDown(with: mouse(CGPoint(x: 550, y: 525)))
        precondition(view.currentSelection?.string?.isEmpty != false, "One blank-area click must clear the PDF selection")
        view.mouseUp(with: mouse(CGPoint(x: 550, y: 525), .leftMouseUp))
        let beforeSelection = modifications
        drag(CGPoint(x: 80, y: 420), CGPoint(x: 530, y: 650))
        key(51, characters: "\u{7f}")
        precondition(modifications == beforeSelection && page.annotations.count == 2,
                     "Blank-area drags must not select or delete annotations")

        // Reloaded paragraphs must retain the same drag/delete behavior.
        let saved = PDFDocument(data: document.dataRepresentation()!)!
        view.prepareForDocumentChange()
        view.document = saved
        view.rebuildTrackedInkStrokes()
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        let restoredPage = saved.page(at: 0)!
        let restoredText = restoredPage.annotations.compactMap { $0 as? PaperTextAnnotation }.first { $0.contents == original.text.string }!
        let point = view.convert(center(restoredText), from: restoredPage)
        precondition(probe.hasFinalizedText(at: point), "Reloaded text must remain draggable")
        view.prepareForDocumentChange()
        window.orderOut(nil)
        print("PASS: no-modifier dragging in text/browse modes, hover routing, jitter protection, double-click editing, page clamping, undo during movement, menu deletion and undo, no blank-area selection, clean PDF saving and reloaded text")
    }
}
