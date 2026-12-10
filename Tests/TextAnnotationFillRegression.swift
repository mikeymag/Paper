import AppKit
import PDFKit

@main struct TextAnnotationFillRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "Paper.FillRegression.\(UUID().uuidString)")!
        defaults.set(["textAnnotationVersion": 2, "textBoxFontSize": 18], forKey: "AnnotationSettings")
        let store = AnnotationSettingsStore(defaults: defaults)
        precondition(store.load().textBoxStyle.fill == .transparent, "Old preferences keep transparent fills")
        let fill = TextAnnotationFill(color: .systemYellow, opacity: 0.35)
        store.save(penColorSlots: AnnotationStyle.defaultPenColorSlots, penLineWidths: AnnotationStyle.defaultPenLineWidths,
            selectedPenColorIndex: 0, selectedPenLineWidthIndex: 0, penMode: .freehand, selectedGeometricShape: .rectangle,
            highlighterColorSlots: AnnotationStyle.defaultHighlighterColorSlots,
            highlighterLineWidths: AnnotationStyle.defaultHighlighterLineWidths,
            selectedHighlighterColorIndex: 0, selectedHighlighterLineWidthIndex: 0, highlighterMode: .freehand,
            highlighterOpacity: 0.35, textBoxColorSlots: TextBoxStyle.defaultColorSlots, textBoxFontSize: 18,
            selectedTextBoxColorIndex: 0, eraserDiameters: EraserStyle.defaultDiameters,
            selectedEraserDiameterIndex: 0, eraserMode: .wholeStroke, textBoxFill: fill)
        precondition(store.load().textBoxStyle.fill == fill && store.load().textBoxFontSize == 18)
        defaults.removeObject(forKey: "AnnotationSettings")
        precondition(TextAnnotationFill(opacity: .nan).clampedOpacity == 0)

        let document = PDFDocument()
        let image = NSImage(size: CGSize(width: 612, height: 792), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill(); return true
        }
        let page = PDFPage(image: image)!
        document.insert(page, at: 0)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 850),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 900, height: 850))
        window.contentView = view
        view.document = document
        view.autoScales = true
        view.selectedAnnotationTool = .textBox
        window.orderFront(nil)
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        func settle(_ delay: Double = 0.03) { RunLoop.main.run(until: Date(timeIntervalSinceNow: delay)) }
        settle()
        func edit(at point: CGPoint) -> TextAnnotationTextView {
            view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown,
                location: view.convert(view.convert(point, from: page), to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 2, pressure: 1)!)
            return window.firstResponder as! TextAnnotationTextView
        }
        func shortcut(redo: Bool = false) {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: redo ? [.command, .shift] : [.command], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "z",
                charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
        }
        let editor = edit(at: CGPoint(x: 80, y: 650))
        let host = editor.superview as! TextAnnotationHost
        precondition(host.showsEditingOutline && host.fill == .transparent)
        editor.insertText("Text and formulas\n中文也可以编辑", replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        let originalSize = host.decorationSize!
        view.applyTextFormatting(.changeFontSize(1))
        precondition(host.decorationSize!.height > originalSize.height, "The outline follows font sizing")
        shortcut()
        precondition(host.decorationSize == originalSize)
        editor.setSelectedRange(NSRange(location: 0, length: 4))
        let beforeText = NSAttributedString(attributedString: editor.attributedString())
        let beforeFrame = editor.frame
        editor.editingUndoManager.removeAllActions()
        view.applyTextFormatting(.fillColor(.systemYellow))
        precondition(editor.annotationFill.color.isEqual(fill.color) && host.fill == editor.annotationFill)
        shortcut()
        precondition(host.fill == .transparent, "Fill color is undoable")
        shortcut(redo: true)
        precondition(host.fill.color.isEqual(fill.color))
        view.applyTextFormatting(.beginColorChange)
        for opacity in stride(from: CGFloat(0.01), through: 0.35, by: 0.01) {
            view.applyTextFormatting(.fillOpacity(opacity))
        }
        view.applyTextFormatting(.fillOpacity(0.35))
        view.applyTextFormatting(.endColorChange)
        precondition(editor.selectedRange() == NSRange(location: 0, length: 4) &&
                     editor.attributedString().isEqual(to: beforeText) && editor.frame == beforeFrame,
                     "Fill changes affect the paragraph without reflow or altering selected text")
        shortcut()
        precondition(host.fill.clampedOpacity == 0, "An opacity drag has one undo step")
        shortcut(redo: true)
        precondition(host.fill == fill)

        let start = ProcessInfo.processInfo.systemUptime
        view.applyTextFormatting(.beginColorChange)
        for index in 0..<1000 { view.applyTextFormatting(.fillOpacity(index.isMultiple(of: 2) ? 0.2 : 0.35)) }
        view.applyTextFormatting(.endColorChange)
        precondition(ProcessInfo.processInfo.systemUptime - start < 3, "Fill updates must not repeatedly lay out the PDF")
        precondition(editor.frame == beforeFrame)
        view.finishTextAnnotationEditing()
        let annotation = page.annotations.first as! PaperTextAnnotation
        precondition(annotation.fill == fill && !host.showsEditingOutline && host.superview === view)
        precondition(editor.superview === host && editor.frame == beforeFrame, "Finalization retains crisp native glyphs")

        let secondEditor = edit(at: CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY))
        let secondHost = secondEditor.superview as! TextAnnotationHost
        precondition(secondHost.showsEditingOutline && secondHost.fill == fill, "Reopening restores the fill and outline")
        view.applyTextFormatting(.fillOpacity(0.6))
        view.finishTextAnnotationEditing()
        precondition(annotation.fill.clampedOpacity == 0.6)
        shortcut()
        precondition(annotation.fill == fill, "Finalized background changes undo as a paragraph change")
        view.refreshAnnotationDisplay(on: page)
        let visibleHost = view.subviews.compactMap { $0 as? TextAnnotationHost }.first!
        precondition(visibleHost.fill == fill && !visibleHost.showsEditingOutline, "Undo refreshes an existing presentation")

        let exported = PDFDocument(data: document.dataRepresentation()!)!
        let saved = exported.page(at: 0)!.annotations.first!
        precondition(PaperTextAnnotation.readPayload(from: saved)!.fill == fill)
        PaperTextAnnotation.restoreAnnotations(in: exported)
        precondition((exported.page(at: 0)!.annotations.first as! PaperTextAnnotation).fill == fill)
        let key = PDFAnnotationKey(rawValue: "/BodhiPDFTextV1")
        let encoded = saved.value(forAnnotationKey: key) as! String
        var legacy = try JSONSerialization.jsonObject(with: Data(base64Encoded: encoded)!) as! [String: Any]
        legacy["version"] = 2
        legacy.removeValue(forKey: "fill")
        saved.setValue(try JSONSerialization.data(withJSONObject: legacy).base64EncodedString(), forAnnotationKey: key)
        precondition(PaperTextAnnotation.readPayload(from: saved)!.fill == .transparent,
                     "Existing annotations remain compatible")

        let canvas = CGContext(data: nil, width: 612, height: 792, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        annotation.draw(with: .mediaBox, in: canvas)
        let raster = NSBitmapImageRep(cgImage: canvas.makeImage()!)
        let sample = raster.colorAt(x: Int(annotation.bounds.minX) + 1, y: 792 - Int(annotation.bounds.maxY) + 1)!
        precondition(abs(sample.alphaComponent - fill.opacity) < 0.02, "Export paints the actual translucent fill")

        let notice = PDFRegionFavoriteNotice()
        notice.show(in: view, near: CGPoint(x: view.bounds.maxX, y: view.bounds.maxY))
        precondition(view.bounds.contains(notice.frame) && notice.hitTest(.zero) == nil)
        settle(1)
        notice.show(in: view, near: CGPoint(x: 200, y: 200))
        settle(1.2)
        precondition(notice.superview === view, "A repeated favorite resets the two-second timer")
        settle(0.9)
        precondition(notice.superview == nil, "The favorite notice dismisses automatically")

        // The real favorite action acknowledges successful storage, not just a click.
        view.selectedAnnotationTool = .areaSnapshot
        var completion: (() -> Void)?
        view.onRegionFavoriteCaptured = { snapshot, region, saved in
            precondition(snapshot.isValid && region.page === page)
            completion = saved
        }
        func regionMouse(_ point: CGPoint, type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(view.convert(point, from: page), to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 1)!
        }
        func favoriteButton(in parent: NSView) -> NSButton? {
            if let button = parent as? NSButton, button.title == "收藏" { return button }
            return parent.subviews.lazy.compactMap { favoriteButton(in: $0) }.first
        }
        func chooseFavorite() {
            view.mouseDown(with: regionMouse(CGPoint(x: 100, y: 400), type: .leftMouseDown))
            view.mouseDragged(with: regionMouse(CGPoint(x: 260, y: 330), type: .leftMouseDragged))
            view.mouseUp(with: regionMouse(CGPoint(x: 260, y: 330), type: .leftMouseUp))
            view.rightMouseDown(with: regionMouse(CGPoint(x: 160, y: 365), type: .rightMouseDown))
            favoriteButton(in: view)!.performClick(nil)
        }
        let frame = view.frame, scale = view.scaleFactor
        chooseFavorite()
        precondition(completion != nil && view.subviews.allSatisfy { !($0 is PDFRegionFavoriteNotice) })
        completion?()
        precondition(view.subviews.contains { $0 is PDFRegionFavoriteNotice } && view.frame == frame && view.scaleFactor == scale)
        view.prepareForDocumentChange()
        chooseFavorite()
        view.prepareForDocumentChange()
        view.document = PDFDocument()
        completion?()
        precondition(view.subviews.allSatisfy { !($0 is PDFRegionFavoriteNotice) }, "No stale favorite notice after switching documents")
        window.orderOut(nil)
        print("PASS: transparent defaults, persistence/migration/export, editing outline, grouped fill undo/redo, stable handoff, fast fill updates, and two-second favorite feedback")
    }
}
