import AppKit
import PDFKit

@main
struct TextAnnotationInteractionRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 800),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 900, height: 800))
        let content = NSView(frame: view.frame)
        window.contentView = content
        content.addSubview(view)
        let formattingRegion = TextAnnotationFormattingRegionView(frame: CGRect(x: 0, y: 750, width: 900, height: 50))
        content.addSubview(formattingRegion)
        let document = PDFDocument()
        let image = NSImage(size: CGSize(width: 612, height: 792), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        let page = PDFPage(image: image)!
        document.insert(page, at: 0)
        view.document = document
        view.autoScales = true
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        view.selectedAnnotationTool = .textBox
        let point = view.convert(view.convert(CGPoint(x: 80, y: 650), from: page), to: nil)
        let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                                      clickCount: 2, pressure: 1)!
        view.mouseDown(with: event)
        let editor = window.firstResponder as! NSTextView
        var stylePublications = 0
        view.onTextStyleChanged = { _ in stylePublications += 1 }

        func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005)) }
        func apply(_ action: TextAnnotationFormattingAction) {
            NotificationCenter.default.post(name: .paperFormatTextAnnotation, object: document, userInfo: ["action": action])
        }
        func shortcut(redo: Bool = false) {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: redo ? [.command, .shift] : .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "z",
                charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
        }
        func fontSize() -> CGFloat { (editor.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize }
        editor.insertText("ABCDE", replacementRange: NSRange(location: 0, length: 0))
        editor.breakUndoCoalescing()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        editor.deleteBackward(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        print("DELETE:", editor.string, "editor undo:", editor.undoManager!.canUndo,
              "window undo:", window.undoManager?.canUndo ?? false)
        editor.undoManager?.undo()
        print("UNDO DELETE:", editor.string)
        precondition(editor.string == "ABCDE", "Undo must restore a deleted character")

        editor.breakUndoCoalescing()
        view.applyTextFormatting(.changeFontSize(1))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        editor.undoManager?.undo()
        let font = editor.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
        precondition(font.pointSize == 12, "Undo must restore the previous font size")
        editor.undoManager?.redo()
        let redoneFont = editor.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
        precondition(redoneFont.pointSize == 13, "Redo must restore the font size change")

        editor.setSelectedRange(NSRange(location: 1, length: 2))
        view.applyTextFormatting(.color(.systemRed))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        editor.undoManager?.undo()
        let color = (editor.textStorage!.attribute(.foregroundColor, at: 1, effectiveRange: nil) as! NSColor).usingColorSpace(.deviceRGB)!
        precondition(color.redComponent == 0, "Undo must restore the previous selected-text color")

        // A toolbar can own focus while its changes still belong to the live editor.
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.undoManager?.removeAllActions()
        for _ in 0..<3 { apply(.changeFontSize(1)); settle() }
        precondition(fontSize() == 16)
        window.makeFirstResponder(view)
        for expected in [15, 14, 13] { shortcut(); settle(); precondition(fontSize() == CGFloat(expected)) }
        for expected in [14, 15, 16] { shortcut(redo: true); settle(); precondition(fontSize() == CGFloat(expected)) }
        precondition(page.annotations.isEmpty, "Editing undo must not finalize or delete an annotation")

        // A rapid second click in the formatting panel must not commit the paragraph.
        let toolbarPoint = formattingRegion.convert(CGPoint(x: 40, y: 25), to: nil)
        precondition(TextAnnotationFormattingRegionView.contains(toolbarPoint, in: content))
        NSApp.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown, location: toolbarPoint,
            modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber, context: nil,
            eventNumber: 3, clickCount: 2, pressure: 1)!)
        apply(.changeFontSize(1))
        precondition(fontSize() == 17 && editor.superview != nil, "Rapid toolbar clicks must keep editing active")
        settle()

        // Mixed native text edits and custom formatting share one ordered history.
        window.makeFirstResponder(editor)
        editor.undoManager?.removeAllActions()
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.deleteBackward(nil); settle()
        let deletedText = editor.string
        apply(.changeFontSize(1)); settle()
        apply(.color(.systemBlue)); settle()
        shortcut(); settle()
        precondition(editor.string == deletedText && fontSize() == 18, "Color undo must not undo a text deletion or a size change")
        shortcut(); settle()
        precondition(fontSize() == 17 && editor.string == deletedText)
        shortcut(); settle()
        precondition(editor.string == "ABCDE", "Deletion must remain undoable after formatting")
        shortcut(redo: true); settle()
        shortcut(redo: true); settle()
        shortcut(redo: true); settle()
        precondition(editor.string == deletedText && fontSize() == 18)

        let beforeDrag = NSAttributedString(attributedString: editor.attributedString())
        editor.undoManager?.removeAllActions()
        apply(.beginColorChange)
        for index in 1...80 {
            apply(.color(NSColor(deviceRed: CGFloat(index) / 80, green: 0.3, blue: 0.4, alpha: 1)))
            settle()
        }
        apply(.endColorChange); settle()
        shortcut(); settle()
        precondition(editor.attributedString().isEqual(to: beforeDrag), "One undo must restore the color before an entire picker drag")
        precondition(editor.undoManager?.canUndo == false, "Picker movement must create just one undo step")
        shortcut(redo: true); settle()
        let afterDrag = NSAttributedString(attributedString: editor.attributedString())
        precondition(!afterDrag.isEqual(to: beforeDrag))

        // Reapplying the same color must not add an undo step or publish style updates.
        editor.undoManager?.removeAllActions()
        let lastColor = editor.typingAttributes[.foregroundColor] as! NSColor
        let publications = stylePublications
        for _ in 0..<100 { apply(.color(lastColor)) }
        precondition(!editor.undoManager!.canUndo && publications == stylePublications)

        // Formatting notifications must never affect another PDF's editor.
        let unrelated = PDFDocument()
        NotificationCenter.default.post(name: .paperFormatTextAnnotation, object: unrelated,
                                        userInfo: ["action": TextAnnotationFormattingAction.changeFontSize(1)])
        precondition(fontSize() == 18)

        let start = ProcessInfo.processInfo.systemUptime
        for index in 0..<500 {
            view.applyTextFormatting(.changeFontSize(index.isMultiple(of: 2) ? 1 : -1))
            view.applyTextFormatting(.color(index.isMultiple(of: 2) ? .systemRed : .systemBlue))
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
        }
        print("PASS: deletion/formatting/mixed undo and redo, focus changes, rapid toolbar clicks, grouped picker undo, no-op/document isolation, and 1000 consecutive formatting operations in", ProcessInfo.processInfo.systemUptime - start, "seconds")
    }
}
