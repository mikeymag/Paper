import AppKit
import PDFKit
import SwiftUI

@MainActor private final class HostingProbe {
    var view: TrackingPDFView?
    var updates = 0
    var styleChanges = 0
    var selectTool: ((AnnotationTool) -> Void)?
}

private struct EditorHost: View {
    let probe: HostingProbe
    let document: PDFDocument
    @State private var style = TextBoxStyle.defaultStyle
    @State private var colors = TextBoxStyle.defaultColorSlots
    @State private var selectedColor = 0
    @State private var fontSize: CGFloat = 12
    @State private var tool = AnnotationTool.textBox

    var body: some View {
        ZStack(alignment: .top) {
            EditorBridge(probe: probe, document: document, style: style, tool: tool, onStyle: { newStyle in
                probe.styleChanges += 1
                if style.fontSize != newStyle.fontSize || !style.color.isEqual(newStyle.color) || style.fill != newStyle.fill { style = newStyle }
                if fontSize != newStyle.fontSize { fontSize = newStyle.fontSize }
                if let index = colors.firstIndex(where: { $0.isEqual(newStyle.color) }) {
                    if selectedColor != index { selectedColor = index }
                } else if !colors[selectedColor].isEqual(newStyle.color) { colors[selectedColor] = newStyle.color }
            })
            AnnotationOptionsBarView(
                selectedAnnotationTool: tool,
                penStyle: .constant(.defaultPen), penColorSlots: .constant(AnnotationStyle.defaultPenColorSlots),
                penLineWidths: .constant(AnnotationStyle.defaultPenLineWidths), highlighterStyle: .constant(.defaultHighlighter),
                highlighterColorSlots: .constant(AnnotationStyle.defaultHighlighterColorSlots),
                highlighterLineWidths: .constant(AnnotationStyle.defaultHighlighterLineWidths),
                selectedHighlighterColorIndex: .constant(0), selectedHighlighterLineWidthIndex: .constant(0),
                selectedHighlighterMode: .constant(.freehand), highlighterOpacity: .constant(0.35),
                textBoxStyle: $style, textBoxColorSlots: $colors, selectedTextBoxColorIndex: $selectedColor,
                textBoxFontSize: $fontSize,
                applyTextFormatting: { action in
                    NotificationCenter.default.post(name: .paperFormatTextAnnotation, object: document, userInfo: ["action": action])
                },
                selectedPenColorIndex: .constant(0), selectedPenLineWidthIndex: .constant(0),
                selectedPenMode: .constant(.freehand), selectedGeometricShape: .constant(.rectangle),
                eraserStyle: .constant(.defaultStyle), eraserDiameters: .constant(EraserStyle.defaultDiameters),
                selectedEraserDiameterIndex: .constant(0), onSettingsChanged: {}, suppressNextPDFClick: {}
            )
        }
        .onAppear { probe.selectTool = { tool = $0 } }
    }
}

private struct EditorBridge: NSViewRepresentable {
    let probe: HostingProbe
    let document: PDFDocument
    let style: TextBoxStyle
    let tool: AnnotationTool
    let onStyle: (TextBoxStyle) -> Void

    func makeNSView(context: Context) -> TrackingPDFView {
        let view = TrackingPDFView()
        view.document = document
        view.autoScales = true
        probe.view = view
        return view
    }

    func updateNSView(_ view: TrackingPDFView, context: Context) {
        probe.updates += 1
        view.selectedAnnotationTool = tool
        view.textBoxStyle = style
        view.onTextStyleChanged = onStyle
    }
}

@main struct TextAnnotationHostingRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let document = PDFDocument()
        let image = NSImage(size: CGSize(width: 612, height: 792), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        let page = PDFPage(image: image)!
        document.insert(page, at: 0)
        let probe = HostingProbe()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 800),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: EditorHost(probe: probe, document: document))
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let view = probe.view!
        view.layoutDocumentView()
        let originalFrame = view.frame
        let originalScale = view.scaleFactor
        let originalPoint = view.convert(CGPoint(x: 80, y: 650), from: page)
        for tool in [AnnotationTool.browse, .pen, .eraser, .highlighter, .textBox] {
            probe.selectTool?(tool)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
            window.contentView?.layoutSubtreeIfNeeded()
            precondition(view.frame == originalFrame && view.scaleFactor == originalScale &&
                view.convert(CGPoint(x: 80, y: 650), from: page) == originalPoint,
                "Secondary menus must overlay without moving or resizing the PDF")
        }
        let location = view.convert(view.convert(CGPoint(x: 80, y: 650), from: page), to: nil)
        view.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [],
            timestamp: 1, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 2, pressure: 1)!)
        let editor = window.firstResponder as! NSTextView
        editor.insertText("A paragraph with several lines.\n中文文字也需要支持连续调整字号。", replacementRange: NSRange(location: 0, length: 0))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        print("HOST START", probe.updates, probe.styleChanges)
        fflush(stdout)

        func formattingRegion(in view: NSView) -> TextAnnotationFormattingRegionView? {
            if let region = view as? TextAnnotationFormattingRegionView { return region }
            for child in view.subviews {
                if let found = formattingRegion(in: child) { return found }
            }
            return nil
        }
        let region = formattingRegion(in: window.contentView!)!
        let buttonPoint = region.convert(CGPoint(x: region.bounds.maxX - 21.6 - 14.4 - 99.4, y: region.bounds.midY), to: nil)
        precondition(TextAnnotationFormattingRegionView.contains(buttonPoint, in: window.contentView!))
        for index in 1...12 {
            NSApp.postEvent(NSEvent.mouseEvent(with: .leftMouseUp,
                location: buttonPoint, modifierFlags: [], timestamp: Double(index) / 10 + 0.01,
                windowNumber: window.windowNumber, context: nil, eventNumber: index + 1, clickCount: 2, pressure: 0)!, atStart: true)
            NSApp.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown,
                location: buttonPoint, modifierFlags: [], timestamp: Double(index) / 10,
                windowNumber: window.windowNumber, context: nil, eventNumber: index + 1, clickCount: 2, pressure: 1)!)
            while let event = NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        precondition((editor.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize == 24,
                     "Each real toolbar click must apply exactly one font size step")
        precondition(editor.superview != nil, "Real toolbar double-clicks must not end editing")

        window.makeFirstResponder(view)
        for redo in [false, true] {
            for index in 1...12 {
                NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero,
                    modifierFlags: redo ? [.command, .shift] : .command, timestamp: 2,
                    windowNumber: window.windowNumber, context: nil, characters: "z",
                    charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
                let expected = redo ? 12 + index : 24 - index
                precondition((editor.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize == CGFloat(expected),
                             "Undo and redo must work after actual toolbar clicks, with focus outside the editor")
            }
        }

        let start = ProcessInfo.processInfo.systemUptime
        for index in 0..<100 {
            view.applyTextFormatting(.changeFontSize(index.isMultiple(of: 2) ? 1 : -1))
            view.applyTextFormatting(.color(index.isMultiple(of: 2) ? .systemRed : .systemBlue))
            view.applyTextFormatting(.fillOpacity(index.isMultiple(of: 2) ? 0.4 : 0))
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        let stableUpdates = probe.updates
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        precondition(probe.updates <= stableUpdates + 2, "Idle layout must settle without an update loop")
        view.applyTextFormatting(.fillColor(.systemYellow))
        view.applyTextFormatting(.fillOpacity(0.3))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        let content = window.contentView!
        let imageRep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: imageRep)
        try! imageRep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-text-fill-toolbar.png"))
        window.orderOut(nil)
        print("PASS: actual toolbar rapid clicks, keyboard undo/redo after focus changes, and hosted formatting stress", ProcessInfo.processInfo.systemUptime - start,
              "seconds; updates:", probe.updates, "style changes:", probe.styleChanges)
    }
}
