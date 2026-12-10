import AppKit
import PDFKit

enum TextAnnotationChange {
    case added(PDFPage, PDFAnnotation)
    case changed(PDFPage, PaperTextAnnotation, TextAnnotationSnapshot)
    case moved(PDFPage, PDFAnnotation, CGRect)
    case removed(PDFPage, PDFAnnotation)
}

final class TextAnnotationController: NSObject, NSTextViewDelegate {
    private weak var pdfView: PDFView?
    var defaultStyle: TextBoxStyle = .defaultStyle
    var renderer: any TextAnnotationRendering = LiteralTextAnnotationRenderer()
    var onChange: ((TextAnnotationChange) -> Void)?
    var onTextChanged: (() -> Void)?
    var onStyleChanged: ((TextBoxStyle) -> Void)?

    private var session: EditingSession?
    private var movement: Movement?
    private var outsideClickMonitor: Any?
    private var undoKeyMonitor: Any?
    private var isLayingOutEditor = false
    private var publishedStyle: TextBoxStyle?
    private var finishClick: (time: TimeInterval, point: CGPoint)?

    var isMoving: Bool { movement != nil }
    var isEditing: Bool { session != nil }

    func hasFinalizedText(at viewPoint: CGPoint) -> Bool {
        finalizedText(at: viewPoint) != nil
    }

    func finalizedText(at viewPoint: CGPoint) -> PDFAnnotation? {
        guard session == nil, let pdfView,
              let page = pdfView.page(for: viewPoint, nearest: false) else { return nil }
        return textAnnotation(at: pdfView.convert(viewPoint, to: page), on: page)
    }

    @discardableResult func beginMovingFinalizedText(with event: NSEvent) -> Bool {
        guard session == nil, event.clickCount == 1, let pdfView else { return false }
        let point = pdfView.convert(event.locationInWindow, from: nil)
        guard hasFinalizedText(at: point) else { return false }
        beginMovement(at: point)
        return movement != nil
    }

    @discardableResult func cancelMovementForUndo() -> Bool {
        guard let movement else { return false }
        self.movement = nil
        if movement.previewBounds != movement.originalBounds {
            movement.annotation.bounds = movement.originalBounds
            (pdfView as? TrackingPDFView)?.clearAnnotationGeometryPreview(movement.annotation)
            redrawPDF(on: movement.page)
        }
        return true
    }

    init(pdfView: PDFView) {
        self.pdfView = pdfView
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(finishForDocument(_:)),
            name: .paperFinishTextEditing, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(viewportDidChange),
            name: .PDFViewScaleChanged, object: pdfView
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(formatForDocument(_:)),
            name: .paperFormatTextAnnotation, object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let undoKeyMonitor { NSEvent.removeMonitor(undoKeyMonitor) }
    }

    func hitTestEditor(at viewPoint: CGPoint) -> NSView? {
        guard let session,
              session.host.superview != nil else { return nil }
        let localPoint = session.host.convert(viewPoint, from: pdfView)
        guard session.host.bounds.contains(localPoint) else { return nil }
        return session.editor
    }

    func mouseDown(with event: NSEvent) {
        guard let pdfView else { return }
        let viewPoint = pdfView.convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.command) {
            beginMovement(at: viewPoint)
            return
        }

        if session != nil {
            finishEditing()
            finishClick = (event.timestamp, event.locationInWindow)
            return
        }
        if event.clickCount == 1 {
            beginMovingFinalizedText(with: event)
            return
        }
        guard event.clickCount == 2 else { return }
        if let finishClick, event.timestamp >= finishClick.time,
           event.timestamp - finishClick.time <= NSEvent.doubleClickInterval,
           hypot(event.locationInWindow.x - finishClick.point.x, event.locationInWindow.y - finishClick.point.y) <= 4 { return }
        finishClick = nil
        guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
        let pagePoint = pdfView.convert(viewPoint, to: page)
        let annotation = textAnnotation(at: pagePoint, on: page)
        beginEditing(on: page, at: pagePoint, annotation: annotation)
    }

    func mouseDragged(with event: NSEvent) {
        guard let pdfView, var movement else { return }
        let viewPoint = pdfView.convert(event.locationInWindow, from: nil)
        if !movement.didDrag {
            guard hypot(viewPoint.x - movement.startViewPoint.x, viewPoint.y - movement.startViewPoint.y) >= 3 else { return }
            movement.didDrag = true
            self.movement = movement
        }
        let pagePoint = pdfView.convert(viewPoint, to: movement.page)
        let crop = movement.page.bounds(for: pdfView.displayBox)
        var rect = movement.originalBounds.offsetBy(
            dx: pagePoint.x - movement.startPoint.x,
            dy: pagePoint.y - movement.startPoint.y
        )
        rect.origin.x = min(max(rect.minX, crop.minX), max(crop.minX, crop.maxX - rect.width))
        rect.origin.y = min(max(rect.minY, crop.minY), max(crop.minY, crop.maxY - rect.height))
        guard movement.previewBounds != rect else { return }
        movement.previewBounds = rect
        self.movement = movement
        if let view = pdfView as? TrackingPDFView, movement.annotation is PaperTextAnnotation {
            view.previewAnnotationGeometry(movement.annotation, on: movement.page, bounds: rect)
        } else {
            movement.annotation.bounds = rect
            redrawPDF(on: movement.page)
        }
        NSCursor.closedHand.set()
    }

    func mouseUp(with event: NSEvent) {
        guard movement != nil else { return }
        mouseDragged(with: event)
        finishMovement()
        if let pdfView {
            cursor(at: pdfView.convert(event.locationInWindow, from: nil), commandPressed: false).set()
        }
    }

    func apply(_ action: TextAnnotationFormattingAction) {
        guard let session, let storage = session.editor.textStorage else { return }
        let editor = session.editor
        let selection = editor.selectedRange()
        let range: NSRange
        let key: NSAttributedString.Key
        let value: Any
        let newFontSize: CGFloat?
        switch action {
        case .none:
            return
        case .beginColorChange:
            endColorChange()
            editor.breakUndoCoalescing()
            session.colorChangeSnapshot = editor.editingState
            return
        case .endColorChange:
            endColorChange()
            return
        case .fillColor(let color):
            applyFill(TextAnnotationFill(color: color, opacity: editor.annotationFill.clampedOpacity))
            return
        case .fillOpacity(let opacity):
            applyFill(TextAnnotationFill(color: editor.annotationFill.color, opacity: opacity))
            return
        case .changeFontSize(let step):
            endColorChange()
            let size = TextBoxStyle.clampedFontSize(session.fontSize + CGFloat(step))
            guard size != session.fontSize else { return }
            range = NSRange(location: 0, length: storage.length)
            key = .font
            value = NSFont.systemFont(ofSize: size)
            newFontSize = size
        case .color(let color):
            range = selection.length > 0 ? selection : NSRange(location: 0, length: storage.length)
            key = .foregroundColor
            value = color
            newFontSize = nil
            var differs = (editor.typingAttributes[key] as? NSColor)?.isEqual(color) != true
            storage.enumerateAttribute(key, in: range) { current, _, stop in
                if (current as? NSColor)?.isEqual(color) != true { differs = true; stop.pointee = true }
            }
            guard differs else { return }
        }
        cancelMarkupRendering()
        editor.breakUndoCoalescing()
        let previous = session.colorChangeSnapshot == nil ? editor.editingState : nil
        storage.beginEditing()
        if let newFontSize {
            TextMarkup.resizeFonts(in: storage, to: newFontSize)
        } else { storage.addAttribute(key, value: value, range: range) }
        TextMarkup.restyleFormulas(in: storage, maximumWidth: session.maximumWidth - TextAnnotationLayout.inset * 2)
        storage.endEditing()
        editor.setSelectedRange(selection)
        var typing = TextMarkup.typingAttributes(editor.typingAttributes)
        if let newFontSize, let font = typing[.font] as? NSFont {
            typing[.font] = NSFontManager.shared.convert(font, toSize: newFontSize)
        } else { typing[key] = value }
        editor.typingAttributes = typing
        if let previous { editor.recordRestoration(previous) }
        session.skipMeasurement = newFontSize == nil
        editor.didChangeText()
        session.skipMeasurement = false
    }

    private func applyFill(_ fill: TextAnnotationFill) {
        guard let session, session.editor.annotationFill != fill else { return }
        let editor = session.editor
        editor.breakUndoCoalescing()
        let previous = session.colorChangeSnapshot == nil ? editor.editingState : nil
        editor.annotationFill = fill
        if let previous { editor.recordRestoration(previous) }
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        (view as? TextAnnotationTextView)?.editingUndoManager
    }

    @discardableResult func undoEditing(redo: Bool = false) -> Bool {
        guard let editor = session?.editor else { return false }
        cancelMarkupRendering()
        endColorChange()
        editor.breakUndoCoalescing()
        let manager = editor.editingUndoManager
        if redo { if manager.canRedo { manager.redo() } }
        else { if manager.canUndo { manager.undo() } }
        return true
    }

    func textDidChange(_ notification: Notification) {
        guard let session, notification.object as? NSTextView === session.editor else { return }
        cancelMarkupRendering()
        session.editor.typingAttributes = TextMarkup.typingAttributes(session.editor.typingAttributes)
        if let font = session.editor.typingAttributes[.font] as? NSFont {
            session.fontSize = font.pointSize
        }
        if !session.skipMeasurement { session.needsMeasurement = true }
        layoutEditor()
        onTextChanged?()
        publishStyle()
    }

    func layoutEditor() {
        guard !isLayingOutEditor, let pdfView, let session,
              let manager = session.editor.layoutManager,
              let container = session.editor.textContainer else { return }
        isLayingOutEditor = true
        defer { isLayingOutEditor = false }
        // Measure with the editor's existing layout; scrolling and colors do not reflow text.
        if session.needsMeasurement {
            manager.ensureLayout(for: container)
            var size = TextAnnotationLayout.measuredSize(manager: manager, container: container,
                                                        maximumWidth: session.maximumWidth, fontSize: session.fontSize)
            session.host.decorationSize = size
            size.width = max(size.width, min(32, session.maximumWidth))
            session.size = size
            session.needsMeasurement = false
        }
        let size = session.size
        let bounds = CGRect(x: session.topLeft.x, y: session.topLeft.y - size.height,
                            width: size.width, height: size.height)
        TextAnnotationPresentation.place(host: session.host, editor: session.editor, bounds: bounds,
                                        size: size, on: session.page, in: pdfView)
    }

    func finishEditing() {
        finishMovement()
        guard let session else { return }
        cancelMarkupRendering()
        endColorChange()
        session.editor.unmarkText()
        let text = NSAttributedString(attributedString: session.editor.attributedString())
        let original = session.originalAnnotation
        self.session = nil
        removeOutsideClickMonitor()
        if let undoKeyMonitor { NSEvent.removeMonitor(undoKeyMonitor) }
        undoKeyMonitor = nil
        publishedStyle = nil
        if let pdfView, pdfView.window?.firstResponder === session.editor {
            pdfView.window?.makeFirstResponder(pdfView)
        }
        session.editor.delegate = nil
        session.editor.onFillChanged = nil
        session.host.showsEditingOutline = false
        session.editor.editingUndoManager.removeAllActions()
        original?.shouldDisplay = true

        var finalized: PaperTextAnnotation?
        let isEmpty = text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty {
            if let original {
                session.page.removeAnnotation(original)
                onChange?(.removed(session.page, original))
            }
        } else if let before = session.originalSnapshot, let original,
                  (before.sourceText ?? TextMarkup.restoreSource(before.text)).isEqual(to: text),
                  before.fontSize == session.fontSize,
                  before.fill == session.editor.annotationFill {
            original.shouldDisplay = true
            finalized = original as? PaperTextAnnotation
        } else {
            let annotation: PaperTextAnnotation
            if let original = original as? PaperTextAnnotation {
                annotation = original
                session.page.removeAnnotation(original)
                annotation.update(text: text, topLeft: session.topLeft,
                                  maximumWidth: session.maximumWidth, fontSize: session.fontSize,
                                  fill: session.editor.annotationFill)
            } else {
                annotation = PaperTextAnnotation(
                    text: text, topLeft: session.topLeft,
                    maximumWidth: session.maximumWidth, fontSize: session.fontSize,
                    fill: session.editor.annotationFill
                )
                if let original { session.page.removeAnnotation(original) }
            }
            session.page.addAnnotation(annotation)
            finalized = annotation
            if let before = session.originalSnapshot {
                onChange?(.changed(session.page, annotation, before))
            } else {
                onChange?(.added(session.page, annotation))
            }
        }
        if let finalized, let view = pdfView as? TrackingPDFView {
            if !session.editor.attributedString().isEqual(to: finalized.attributedText) {
                session.editor.textStorage?.setAttributedString(finalized.attributedText)
            }
            view.commitTextAnnotationPresentation(finalized, host: session.host, editor: session.editor)
        } else {
            session.host.removeFromSuperview()
        }
        redrawPDF(on: session.page)
        if let finalized, finalized.sourceText == nil, !TextMarkup.isRendered(text), TextMarkup.needsRendering(text) {
            scheduleFinalRendering(text, for: finalized, on: session.page)
        }
    }

    private func scheduleFinalRendering(_ source: NSAttributedString, for annotation: PaperTextAnnotation, on page: PDFPage) {
        guard let document = page.document else { return }
        let revision = annotation.contentRevision
        let originalWidth = annotation.layoutWidth
        let size = annotation.textFontSize
        let rightEdge = page.bounds(for: pdfView?.displayBox ?? .cropBox).maxX
        let availableWidth = max(originalWidth, rightEdge - annotation.bounds.minX)
        let width = source.string.contains("\\[") ? availableWidth : originalWidth
        let key = ObjectIdentifier(annotation)
        FinalTextRendering.start(key: key, document: document) { [weak self, weak annotation, weak page] in
            guard let text = try? await TextMarkup.render(source, fontSize: size,
                maximumWidth: width - TextAnnotationLayout.inset * 2, finalized: true),
                  !Task.isCancelled, let annotation, let page, annotation.page === page,
                  annotation.contentRevision == revision, annotation.shouldDisplay,
                  !text.isEqual(to: source) else { return }
            let rendered = NSMutableAttributedString(attributedString: text)
            let finalWidth = TextAnnotationLayout.centerDisplayFormulas(in: rendered, fontSize: size,
                                                                       textWidth: originalWidth, availableWidth: width)
            annotation.update(text: rendered, topLeft: CGPoint(x: annotation.bounds.minX, y: annotation.bounds.maxY),
                              maximumWidth: finalWidth, fontSize: size, source: source)
            if self?.pdfView?.document === page.document { self?.redrawPDF(on: page) }
        }
    }

    func cursor(at viewPoint: CGPoint, commandPressed: Bool) -> NSCursor {
        if movement != nil { return .closedHand }
        guard session == nil || commandPressed, let pdfView,
              let page = pdfView.page(for: viewPoint, nearest: false) else { return .iBeam }
        if hitTestEditor(at: viewPoint) != nil || textAnnotation(at: pdfView.convert(viewPoint, to: page), on: page) != nil {
            return .openHand
        }
        return .iBeam
    }

    private func beginEditing(on page: PDFPage, at point: CGPoint, annotation: PDFAnnotation?) {
        guard let pdfView else { return }
        let snapshot = annotation.map { TextAnnotationSnapshot(annotation: $0) }
        let fontSize = snapshot?.fontSize ?? defaultStyle.fontSize
        let topLeft: CGPoint
        if let snapshot {
            topLeft = CGPoint(x: snapshot.bounds.minX, y: snapshot.bounds.maxY)
        } else {
            // Anchor the middle of the insertion caret, not the padded editor's corner.
            let font = NSFont.systemFont(ofSize: fontSize)
            let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
            topLeft = CGPoint(x: point.x - TextAnnotationLayout.inset,
                              y: point.y + TextAnnotationLayout.inset + lineHeight / 2)
        }
        let maximumWidth = snapshot?.layoutWidth ?? max(12, page.bounds(for: pdfView.displayBox).maxX - topLeft.x)
        let editor = TextAnnotationPresentation.makeEditor(maximumWidth: maximumWidth)
        let host = TextAnnotationHost(frame: .zero)
        editor.annotationFill = snapshot?.fill ?? defaultStyle.fill
        host.fill = editor.annotationFill
        host.showsEditingOutline = true
        editor.onFillChanged = { [weak self, weak host, weak editor] in
            guard let self, let editor else { return }
            host?.fill = editor.annotationFill
            self.onTextChanged?()
            self.publishStyle()
        }
        editor.delegate = self
        editor.isEditable = true
        editor.isSelectable = true
        editor.typingAttributes = TextAnnotationLayout.attributes(for: TextBoxStyle(color: defaultStyle.color, fontSize: fontSize))
        let source = snapshot.map { $0.sourceText ?? TextMarkup.restoreSource($0.text) }
            ?? renderer.render("", style: defaultStyle)
        editor.textStorage?.setAttributedString(source)
        if source.length > 0 {
            editor.typingAttributes = TextMarkup.typingAttributes(source.attributes(at: source.length - 1, effectiveRange: nil))
        }
        editor.onCommandMouseDown = { [weak self] event in self?.mouseDown(with: event) }
        editor.onCommandMouseDragged = { [weak self] event in self?.mouseDragged(with: event) }
        editor.onCommandMouseUp = { [weak self] event in self?.mouseUp(with: event) }
        editor.onFinishEditing = { [weak self] in self?.finishEditing() }
        editor.onToggleMarkup = { [weak self] in self?.toggleMarkup() }
        host.addSubview(editor)
        session = EditingSession(page: page, topLeft: topLeft, maximumWidth: maximumWidth,
                                 fontSize: fontSize, host: host, editor: editor,
                                 originalAnnotation: annotation, originalSnapshot: snapshot)
        annotation?.shouldDisplay = false
        pdfView.addSubview(host)
        layoutEditor()
        pdfView.window?.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        installOutsideClickMonitor()
        installUndoKeyMonitor()
        publishStyle()
        redrawPDF(on: page)
    }

    private func beginMovement(at viewPoint: CGPoint) {
        guard let pdfView else { return }
        // Finalizing first preserves pending text and formatting without entering edit mode.
        let editingPage = session?.page
        let editingBounds = session.map { $0.host.convert($0.host.bounds, to: pdfView) }
        finishEditing()
        let page = editingBounds?.contains(viewPoint) == true ? editingPage : pdfView.page(for: viewPoint, nearest: false)
        guard let page,
              let annotation = textAnnotation(at: pdfView.convert(viewPoint, to: page), on: page) else { return }
        movement = Movement(page: page, annotation: annotation,
                            startPoint: pdfView.convert(viewPoint, to: page), startViewPoint: viewPoint,
                            originalBounds: annotation.bounds, previewBounds: annotation.bounds)
        pdfView.window?.makeFirstResponder(pdfView)
        NSCursor.closedHand.set()
    }

    private func finishMovement() {
        guard let movement else { return }
        self.movement = nil
        commitMovement(movement)
    }

    private func commitMovement(_ movement: Movement) {
        movement.annotation.bounds = movement.previewBounds
        (pdfView as? TrackingPDFView)?.clearAnnotationGeometryPreview(movement.annotation)
        guard movement.originalBounds != movement.previewBounds else { return }
        redrawPDF(on: movement.page)
        onChange?(.moved(movement.page, movement.annotation, movement.originalBounds))
    }

    private func textAnnotation(at point: CGPoint, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.reversed().first { annotation in
            guard annotation.type == "FreeText", annotation.shouldDisplay,
                  annotation.bounds.contains(point) else { return false }
            if annotation is PaperTextAnnotation { return annotation.bounds.contains(point) }
            let snapshot = TextAnnotationSnapshot(annotation: annotation)
            let size = TextAnnotationLayout(text: snapshot.text, maximumWidth: snapshot.layoutWidth,
                                            fontSize: snapshot.fontSize).size
            let textBounds = CGRect(x: annotation.bounds.minX, y: annotation.bounds.maxY - size.height,
                                    width: size.width, height: size.height)
            return textBounds.intersection(annotation.bounds).contains(point)
        }
    }

    private func publishStyle() {
        guard let session else { return }
        let color = session.editor.typingAttributes[.foregroundColor] as? NSColor ?? .black
        let style = TextBoxStyle(color: color, fontSize: session.fontSize, fill: session.editor.annotationFill)
        guard publishedStyle?.fontSize != style.fontSize || publishedStyle?.color.isEqual(style.color) != true ||
              publishedStyle?.fill != style.fill else { return }
        publishedStyle = style
        onStyleChanged?(style)
    }

    private func endColorChange() {
        guard let session, let previous = session.colorChangeSnapshot else { return }
        session.colorChangeSnapshot = nil
        let current = session.editor.editingState
        if previous.fill != current.fill || !previous.text.isEqual(to: current.text) ||
            !NSDictionary(dictionary: previous.typingAttributes).isEqual(to: current.typingAttributes) {
            session.editor.recordRestoration(previous)
        }
    }

    private func redrawPDF(on page: PDFPage? = nil) {
        guard let pdfView else { return }
        if let view = pdfView as? TrackingPDFView {
            for page in page.map({ [$0] }) ?? pdfView.visiblePages { view.refreshAnnotationDisplay(on: page) }
        } else {
            if let page { pdfView.annotationsChanged(on: page) }
            pdfView.needsDisplay = true
            pdfView.documentView?.needsDisplay = true
        }
    }

    private func installOutsideClickMonitor() {
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let pdfView = self.pdfView,
                  self.session != nil,
                  event.window === pdfView.window else { return event }
            let viewPoint = pdfView.convert(event.locationInWindow, from: nil)
            if self.hitTestEditor(at: viewPoint) == nil {
                if let content = pdfView.window?.contentView,
                   TextAnnotationFormattingRegionView.contains(event.locationInWindow, in: content) { return event }
                let content = pdfView.window?.contentView
                let hit = content?.hitTest(content?.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
                self.finishEditing()
                self.finishClick = (event.timestamp, event.locationInWindow)
                if hit === pdfView { return nil }
            }
            return event
        }
    }

    private func removeOutsideClickMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    private func installUndoKeyMonitor() {
        undoKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let session = self.session, let window = self.pdfView?.window,
                  event.window === window || event.window?.parent === window,
                  event.modifierFlags.intersection([.command, .control, .option]) == .command else { return event }
            // Search fields and other text inputs keep their own undo history.
            if let textView = event.window?.firstResponder as? NSTextView, textView !== session.editor { return event }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "z": self.undoEditing(redo: event.modifierFlags.contains(.shift)); return nil
            case "k" where !event.modifierFlags.contains(.shift): self.toggleMarkup(); return nil
            default: return event
            }
        }
    }

    private func cancelMarkupRendering() {
        session?.renderTask?.cancel()
        session?.renderTask = nil
        session?.renderGeneration += 1
    }

    func toggleMarkup() {
        guard let session else { return }
        if session.renderTask != nil { cancelMarkupRendering(); return }
        endColorChange()
        let editor = session.editor
        editor.unmarkText()
        editor.breakUndoCoalescing()
        let before = editor.editingState
        if TextMarkup.isRendered(before.text) {
            replaceMarkup(TextMarkup.restoreSource(before.text), before: before, in: session)
            return
        }
        session.renderGeneration += 1
        let generation = session.renderGeneration
        session.renderTask = Task { [weak self, weak session] in
            guard let self, let session else { return }
            do {
                let rendered = try await TextMarkup.render(before.text, fontSize: session.fontSize,
                    maximumWidth: session.maximumWidth - TextAnnotationLayout.inset * 2)
                try Task.checkCancellation()
                guard self.session === session, session.renderGeneration == generation,
                      session.editor.attributedString().isEqual(to: before.text) else { return }
                session.renderTask = nil
                if !rendered.isEqual(to: before.text) { self.replaceMarkup(rendered, before: before, in: session) }
            } catch {
                guard !Task.isCancelled, self.session === session, session.renderGeneration == generation else { return }
                session.renderTask = nil
                let alert = NSAlert()
                alert.messageText = "公式无法渲染"
                alert.informativeText = "原始文字已保留。\n" + error.localizedDescription
                if let window = self.pdfView?.window { alert.beginSheetModal(for: window, completionHandler: nil) }
            }
        }
    }

    private func replaceMarkup(_ text: NSAttributedString, before: TextAnnotationTextView.EditingState, in session: EditingSession) {
        let editor = session.editor
        editor.textStorage?.setAttributedString(text)
        let cursor = before.selection.location == before.text.length ? text.length : min(before.selection.location, text.length)
        editor.setSelectedRange(NSRange(location: cursor, length: 0))
        editor.typingAttributes = TextMarkup.typingAttributes(before.typingAttributes)
        // Background changes may finish while the asynchronous formula renderer is running.
        var restoration = before
        restoration.fill = editor.annotationFill
        editor.recordRestoration(restoration)
        editor.didChangeText()
    }

    @objc private func formatForDocument(_ notification: Notification) {
        guard let document = notification.object as? PDFDocument, document === pdfView?.document,
              let action = notification.userInfo?["action"] as? TextAnnotationFormattingAction else { return }
        apply(action)
    }

    @objc private func finishForDocument(_ notification: Notification) {
        guard let document = notification.object as? PDFDocument,
              document === pdfView?.document else { return }
        finishEditing()
    }

    @objc private func viewportDidChange() {
        layoutEditor()
    }

    private final class EditingSession {
        let page: PDFPage
        let topLeft: CGPoint
        let maximumWidth: CGFloat
        var fontSize: CGFloat
        let host: TextAnnotationHost
        let editor: TextAnnotationTextView
        let originalAnnotation: PDFAnnotation?
        let originalSnapshot: TextAnnotationSnapshot?
        var size: CGSize = .zero
        var needsMeasurement = true
        var skipMeasurement = false
        var colorChangeSnapshot: TextAnnotationTextView.EditingState?
        var renderTask: Task<Void, Never>?
        var renderGeneration = 0

        init(page: PDFPage, topLeft: CGPoint, maximumWidth: CGFloat, fontSize: CGFloat,
             host: TextAnnotationHost, editor: TextAnnotationTextView, originalAnnotation: PDFAnnotation?,
             originalSnapshot: TextAnnotationSnapshot?) {
            self.page = page
            self.topLeft = topLeft
            self.maximumWidth = maximumWidth
            self.fontSize = fontSize
            self.host = host
            self.editor = editor
            self.originalAnnotation = originalAnnotation
            self.originalSnapshot = originalSnapshot
        }
    }

    private struct Movement {
        let page: PDFPage
        let annotation: PDFAnnotation
        let startPoint: CGPoint
        let startViewPoint: CGPoint
        let originalBounds: CGRect
        var previewBounds: CGRect
        var didDrag = false
    }

}

final class TextAnnotationFormattingRegionView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    private var arrowTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let arrowTracking { removeTrackingArea(arrowTracking) }
        let tracking = NSTrackingArea(rect: .zero,
            options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved, .cursorUpdate],
            owner: self, userInfo: nil)
        addTrackingArea(tracking)
        arrowTracking = tracking
    }

    override func mouseEntered(with event: NSEvent) { NSCursor.arrow.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.arrow.set() }
    override func cursorUpdate(with event: NSEvent) { NSCursor.arrow.set() }

    static func frames(in root: NSView, relativeTo target: NSView) -> [CGRect] {
        if let region = root as? TextAnnotationFormattingRegionView, !region.isHiddenOrHasHiddenAncestor {
            return [region.convert(region.bounds, to: target)]
        }
        return root.subviews.flatMap { frames(in: $0, relativeTo: target) }
    }

    static func contains(_ point: CGPoint, in view: NSView) -> Bool {
        if let region = view as? TextAnnotationFormattingRegionView,
           !region.isHiddenOrHasHiddenAncestor, region.bounds.contains(region.convert(point, from: nil)) { return true }
        return view.subviews.contains { contains(point, in: $0) }
    }
}

final class TextAnnotationTextView: NSTextView {
    let editingUndoManager = UndoManager()
    override var undoManager: UndoManager? { editingUndoManager }
    var onCommandMouseDown: ((NSEvent) -> Void)?
    var onCommandMouseDragged: ((NSEvent) -> Void)?
    var onCommandMouseUp: ((NSEvent) -> Void)?
    var onFinishEditing: (() -> Void)?
    var onToggleMarkup: (() -> Void)?
    var onFillChanged: (() -> Void)?
    var annotationFill: TextAnnotationFill = .transparent {
        didSet { if annotationFill != oldValue { onFillChanged?() } }
    }
    private var isCommandDragging = false

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            isCommandDragging = true
            onCommandMouseDown?(event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if isCommandDragging { onCommandMouseDragged?(event) } else { super.mouseDragged(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        if isCommandDragging {
            onCommandMouseUp?(event)
            isCommandDragging = false
        } else { super.mouseUp(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        var ancestor = superview
        while let view = ancestor {
            if let pdfView = view as? PDFView {
                pdfView.scrollWheel(with: event)
                return
            }
            ancestor = view.superview
        }
        super.scrollWheel(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if handlesMarkupShortcut(event) {
            onToggleMarkup?()
        } else if event.keyCode == 53 {
            onFinishEditing?()
        } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handlesMarkupShortcut(event) { onToggleMarkup?(); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func paste(_ sender: Any?) {
        var ancestor = superview
        while let view = ancestor {
            if let pdfView = view as? TrackingPDFView, pdfView.pasteImageFromClipboard() { return }
            ancestor = view.superview
        }
        super.paste(sender)
    }

    private func handlesMarkupShortcut(_ event: NSEvent) -> Bool {
        isEditable && event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command &&
        event.charactersIgnoringModifiers?.lowercased() == "k"
    }

    struct EditingState {
        let text: NSAttributedString
        let selection: NSRange
        let typingAttributes: [NSAttributedString.Key: Any]
        var fill: TextAnnotationFill = .transparent
    }

    var editingState: EditingState {
        EditingState(text: NSAttributedString(attributedString: attributedString()),
                     selection: selectedRange(), typingAttributes: typingAttributes, fill: annotationFill)
    }

    func recordRestoration(_ state: EditingState) {
        editingUndoManager.beginUndoGrouping()
        registerRestoration(state)
        editingUndoManager.endUndoGrouping()
    }

    func registerRestoration(_ state: EditingState) {
        editingUndoManager.registerUndo(withTarget: self) { editor in
            editor.registerRestoration(editor.editingState)
            let textChanged = !editor.attributedString().isEqual(to: state.text)
            let typingChanged = !NSDictionary(dictionary: editor.typingAttributes).isEqual(to: state.typingAttributes)
            if textChanged { editor.textStorage?.setAttributedString(state.text) }
            editor.setSelectedRange(state.selection)
            editor.typingAttributes = state.typingAttributes
            editor.annotationFill = state.fill
            if textChanged || typingChanged { editor.didChangeText() }
        }
    }
}
