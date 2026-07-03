//
//  PDFKitView.swift
//  SimplePDFReader
//

import SwiftUI
import PDFKit

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument

    @Binding var zoomCommand: ZoomCommand
    @Binding var pageCommand: PageCommand
    @Binding var searchNavigationCommand: SearchNavigationCommand

    @Binding var currentPageNumber: Int
    @Binding var totalPageCount: Int
    @Binding var suppressNextPenDrawingClick: Bool

    let selectedAnnotationTool: AnnotationTool
    let penStyle: AnnotationStyle
    let highlighterStyle: AnnotationStyle
    let penMode: PenMode
    let highlighterMode: PenMode
    let selectedGeometricShape: GeometricShape
    let eraserStyle: EraserStyle
    let textBoxStyle: TextBoxStyle
    let searchSelections: [PDFSelection]
    let onPDFBrowseInteraction: () -> Void
    let onDocumentModified: () -> Void
    let onPageChanged: (Int, Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = TrackingPDFView()

        pdfView.document = document
        pdfView.selectedAnnotationTool = selectedAnnotationTool
        pdfView.penStyle = penStyle
        pdfView.highlighterStyle = highlighterStyle
        pdfView.penMode = penMode
        pdfView.highlighterMode = highlighterMode
        pdfView.selectedGeometricShape = selectedGeometricShape
        pdfView.eraserStyle = eraserStyle
        pdfView.textBoxStyle = textBoxStyle
        pdfView.onPDFBrowseInteraction = onPDFBrowseInteraction
        pdfView.suppressNextPenDrawingClick = $suppressNextPenDrawingClick
        pdfView.onDocumentModified = onDocumentModified
        pdfView.onNavigationJump = { previousPageNumber, currentPageNumber in
            DispatchQueue.main.async {
                context.coordinator.parent?.onPageChanged(previousPageNumber, currentPageNumber)
            }
        }

        // 页面显示方式：连续纵向滚动
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = NSColor.windowBackgroundColor
        pdfView.rebuildTrackedInkStrokes()

        // 设置缩放范围
        pdfView.minScaleFactor = 0.10
        pdfView.maxScaleFactor = 8.00

        // 初始自动适应窗口
        pdfView.autoScales = true

        context.coordinator.pdfView = pdfView
        context.coordinator.parent = self
        context.coordinator.startObservingPageChanges()

        updatePageInfo(from: pdfView, context: context)

        return pdfView
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        context.coordinator.parent = self

        if pdfView.document !== document {
            pdfView.document = document
            pdfView.minScaleFactor = 0.10
            pdfView.maxScaleFactor = 8.00
            pdfView.autoScales = true
            context.coordinator.lastSearchHighlightSignature = "document-changed"

            if let trackingPDFView = pdfView as? TrackingPDFView {
                trackingPDFView.rebuildTrackedInkStrokes()
            }

            updatePageInfo(from: pdfView, context: context)
        }

        if let trackingPDFView = pdfView as? TrackingPDFView {
            trackingPDFView.selectedAnnotationTool = selectedAnnotationTool
            trackingPDFView.penStyle = penStyle
            trackingPDFView.highlighterStyle = highlighterStyle
            trackingPDFView.penMode = penMode
            trackingPDFView.highlighterMode = highlighterMode
            trackingPDFView.selectedGeometricShape = selectedGeometricShape
            trackingPDFView.eraserStyle = eraserStyle
            trackingPDFView.textBoxStyle = textBoxStyle
            trackingPDFView.onPDFBrowseInteraction = onPDFBrowseInteraction
            trackingPDFView.suppressNextPenDrawingClick = $suppressNextPenDrawingClick
            trackingPDFView.onDocumentModified = onDocumentModified
        }

        handleZoomCommand(pdfView, context: context)
        handlePageCommand(pdfView, context: context)
        handleSearchHighlights(pdfView, context: context)
        handleSearchNavigationCommand(pdfView, context: context)
    }

    private func handleZoomCommand(_ pdfView: PDFView, context: Context) {
        guard zoomCommand.id != context.coordinator.lastHandledZoomCommandID else {
            return
        }

        context.coordinator.lastHandledZoomCommandID = zoomCommand.id

        switch zoomCommand.action {
        case .none:
            break

        case .zoomIn:
            pdfView.autoScales = false
            let newScale = pdfView.scaleFactor * 1.1
            pdfView.scaleFactor = min(newScale, pdfView.maxScaleFactor)

        case .zoomOut:
            pdfView.autoScales = false
            let newScale = pdfView.scaleFactor / 1.1
            pdfView.scaleFactor = max(newScale, pdfView.minScaleFactor)

        case .fitWidth:
            pdfView.autoScales = true
        }

        updatePageInfo(from: pdfView, context: context)
    }

    private func handlePageCommand(_ pdfView: PDFView, context: Context) {
        guard pageCommand.id != context.coordinator.lastHandledPageCommandID else {
            return
        }

        context.coordinator.lastHandledPageCommandID = pageCommand.id

        switch pageCommand.action {
        case .none:
            break

        case .goToPage:
            let targetIndex = pageCommand.pageNumber - 1

            guard targetIndex >= 0,
                  targetIndex < document.pageCount,
                  let targetPage = document.page(at: targetIndex) else {
                return
            }

            if let trackingPDFView = pdfView as? TrackingPDFView {
                trackingPDFView.suppressesNextNavigationHistory = !pageCommand.recordsHistory
            }

            pdfView.go(to: targetPage)
            updatePageInfo(from: pdfView, context: context)
        }
    }

    private func handleSearchHighlights(_ pdfView: PDFView, context: Context) {
        let signature = searchSelections.compactMap { selection -> String? in
            guard let page = selection.pages.first,
                  let document = pdfView.document else {
                return nil
            }

            let pageIndex = document.index(for: page)
            guard pageIndex != NSNotFound else {
                return nil
            }

            let bounds = selection.bounds(for: page)
            return "\(pageIndex):\(bounds.origin.x.rounded()):\(bounds.origin.y.rounded()):\(bounds.width.rounded()):\(bounds.height.rounded())"
        }
        .joined(separator: "|")

        guard signature != context.coordinator.lastSearchHighlightSignature else {
            return
        }

        context.coordinator.lastSearchHighlightSignature = signature
        pdfView.highlightedSelections = searchSelections
    }

    private func handleSearchNavigationCommand(_ pdfView: PDFView, context: Context) {
        guard searchNavigationCommand.id != context.coordinator.lastHandledSearchNavigationCommandID else {
            return
        }

        context.coordinator.lastHandledSearchNavigationCommandID = searchNavigationCommand.id

        guard let selection = searchNavigationCommand.selection,
              let page = selection.pages.first else {
            return
        }

        let bounds = selection.bounds(for: page)
        let destinationPoint = CGPoint(x: bounds.midX, y: bounds.midY)
        let destination = PDFDestination(page: page, at: destinationPoint)
        pdfView.go(to: destination)
        pdfView.setCurrentSelection(selection, animate: false)
        pdfView.scrollSelectionToVisible(nil)
        updatePageInfo(from: pdfView, context: context)
    }

    private func updatePageInfo(from pdfView: PDFView, context: Context) {
        guard let document = pdfView.document else {
            DispatchQueue.main.async {
                self.currentPageNumber = 0
                self.totalPageCount = 0
            }
            return
        }

        let total = document.pageCount

        var current = 1
        if let currentPage = pdfView.currentPage {
            current = document.index(for: currentPage) + 1
        }

        DispatchQueue.main.async {
            self.currentPageNumber = current
            self.totalPageCount = total
        }
    }

    class Coordinator {
        weak var pdfView: PDFView?
        var parent: PDFKitView?

        var lastHandledZoomCommandID: Int = -1
        var lastHandledPageCommandID: Int = -1
        var lastHandledSearchNavigationCommandID: Int = -1
        var lastSearchHighlightSignature: String = ""

        private var isObserving: Bool = false

        func startObservingPageChanges() {
            guard let pdfView = pdfView, !isObserving else {
                return
            }

            NotificationCenter.default.addObserver(
                self,
                selector: #selector(pageChanged),
                name: Notification.Name.PDFViewPageChanged,
                object: pdfView
            )

            isObserving = true
        }

        @objc private func pageChanged() {
            guard let pdfView = pdfView,
                  let document = pdfView.document,
                  let currentPage = pdfView.currentPage else {
                return
            }

            let current = document.index(for: currentPage) + 1
            let total = document.pageCount

            DispatchQueue.main.async {
                self.parent?.currentPageNumber = current
                self.parent?.totalPageCount = total
            }
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }
}

final class TrackingPDFView: PDFView, NSTextViewDelegate {
    override var acceptsFirstResponder: Bool {
        true
    }

    var onNavigationJump: ((Int, Int) -> Void)?
    var onDocumentModified: (() -> Void)?
    var onPDFBrowseInteraction: (() -> Void)?
    var suppressesNextNavigationHistory: Bool = false
    var suppressNextPenDrawingClick: Binding<Bool>?
    var penStyle: AnnotationStyle = .defaultPen {
        didSet {
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var highlighterStyle: AnnotationStyle = .defaultHighlighter {
        didSet {
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var penMode: PenMode = .freehand {
        didSet {
            if oldValue != penMode {
                finishPenDrawing()
                cancelUnderlineDrawing()
                finishActiveGeometricRectangleEditing()
                finishActiveGeometricTriangleEditing()
                finishActiveGeometricEllipseEditing()
                finishActiveGeometricArrowEditing()
                clearSelection()
            }
        }
    }
    var highlighterMode: PenMode = .freehand {
        didSet {
            if oldValue != highlighterMode {
                finishPenDrawing()
                cancelUnderlineDrawing()
                clearSelection()
            }
        }
    }
    var selectedGeometricShape: GeometricShape = .rectangle
    var eraserStyle: EraserStyle = .defaultStyle {
        didSet {
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var textBoxStyle: TextBoxStyle = .defaultStyle {
        didSet {
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var selectedAnnotationTool: AnnotationTool = .browse {
        didSet {
            if oldValue != selectedAnnotationTool {
                suppressNextPenDrawingClick?.wrappedValue = false
                if oldValue == .pen || oldValue == .highlighter {
                    finishPenDrawing()
                    cancelUnderlineDrawing()
                }
                clearAnnotationSelection()
                finishTextInputIfNeeded()
            }

            if selectedAnnotationTool != .pen && selectedAnnotationTool != .highlighter {
                finishPenDrawing()
                cancelUnderlineDrawing()
                finishActiveGeometricRectangleEditing()
                finishActiveGeometricTriangleEditing()
                finishActiveGeometricEllipseEditing()
                finishActiveGeometricArrowEditing()
            }

            if oldValue == .eraser && selectedAnnotationTool != .eraser {
                finishEraserUndoGroup()
            }

            if isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox {
                clearSelection()
                updateAnnotationCursor()
            } else {
                NSCursor.arrow.set()
            }

            window?.invalidateCursorRects(for: self)
        }
    }

    private var isTrackingNavigation: Bool = false
    private var activePenPage: PDFPage?
    private var activePenPoints: [CGPoint] = []
    private var activePenAnnotation: PDFAnnotation?
    private var activePenStyle: AnnotationStyle?
    private var activeUnderlineDrag: (page: PDFPage, start: CGPoint, style: AnnotationStyle, tool: AnnotationTool)?
    private var activeUnderlinePreviewAnnotations: [(page: PDFPage, annotation: PDFAnnotation)] = []
    private var penTrackingArea: NSTrackingArea?
    private var straightenPenTimer: Timer?
    private var hasStraightenedActivePenPath: Bool = false
    private var hasStandardizedActivePenShape: Bool = false
    private let straightenPenDelay: TimeInterval = 0.5
    private let geometricShapeDelay: TimeInterval = 0.4
    private var annotationUndoStack: [AnnotationUndoAction] = []
    private var trackedInkStrokes: [ObjectIdentifier: TrackedInkStroke] = [:]
    private var activeEraserUndoGroup: EraserUndoGroup?
    private var activeGeometricRectangle: EditableGeometricRectangle?
    private var activeGeometricInteraction: GeometricRectangleInteraction?
    private var activeGeometricTriangle: EditableGeometricTriangle?
    private var activeTriangleInteraction: GeometricTriangleInteraction?
    private var activeGeometricEllipse: EditableGeometricEllipse?
    private var activeEllipseInteraction: GeometricEllipseInteraction?
    private var activeGeometricArrow: EditableGeometricArrow?
    private var activeArrowInteraction: GeometricArrowInteraction?
    private var activeTextBox: EditableTextBox?
    private var activeTextBoxInteraction: TextBoxInteraction?
    private var activeTextView: NSTextView?
    private var activeTextPage: PDFPage?
    private var activeTextOrigin: CGPoint?
    private var activeTextStyle: TextBoxStyle?
    private var activeTextMaxViewWidth: CGFloat?
    private var activeTextPageWidth: CGFloat?
    private var activeTextViewMaxY: CGFloat?
    private var activeTextLineCount: Int?
    private var activeEditingTextAnnotation: PDFAnnotation?
    private var activeEditingOriginalText: String?
    private var activeEditingOriginalRect: CGRect?
    private var activeEditingOriginalFontSize: CGFloat?
    private var browseSelectionStart: (page: PDFPage, point: CGPoint)?
    private var browseSelectionAnnotation: PDFAnnotation?
    private var selectedAnnotationStrokes: [TrackedInkStroke] = []
    private var selectedAnnotationOutlines: [PDFAnnotation] = []
    private var linkPreviewView: PDFLinkPreviewView?
    private var activeLinkPreviewKey: String?
    private var activeLinkPreviewDestination: PDFDestination?
    private var pendingLinkPreview: InternalLinkPreviewTarget?
    private var linkPreviewTimer: Timer?
    private weak var observedLinkPreviewClipView: NSClipView?
    private let linkPreviewDelay: TimeInterval = 0.7

    private var isAnnotationDrawingTool: Bool {
        selectedAnnotationTool == .pen || selectedAnnotationTool == .highlighter
    }

    private var activeInkStyle: AnnotationStyle {
        selectedAnnotationTool == .highlighter ? highlighterStyle : penStyle
    }

    private var activeDrawingMode: PenMode {
        selectedAnnotationTool == .highlighter ? highlighterMode : penMode
    }

    private func newAnnotationID() -> String {
        UUID().uuidString
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let penTrackingArea = penTrackingArea {
            removeTrackingArea(penTrackingArea)
        }

        let options: NSTrackingArea.Options = [
            .activeInKeyWindow,
            .inVisibleRect,
            .mouseEnteredAndExited,
            .mouseMoved,
            .cursorUpdate
        ]
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: options,
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        penTrackingArea = trackingArea
        suppressPDFToolTips(in: self)
        observeScrollViewForLinkPreviewDismissal()
    }

    deinit {
        if let observedLinkPreviewClipView {
            NotificationCenter.default.removeObserver(
                self,
                name: NSView.boundsDidChangeNotification,
                object: observedLinkPreviewClipView
            )
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if isAnnotationDrawingTool || selectedAnnotationTool == .eraser {
            return self
        }

        return super.hitTest(point)
    }

    override func go(to page: PDFPage) {
        hideLinkPreview()
        performTrackedNavigation(to: page) {
            super.go(to: page)
        }
    }

    override func go(to destination: PDFDestination) {
        hideLinkPreview()
        performTrackedNavigation(to: destination.page) {
            super.go(to: destination)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()

        if isAnnotationDrawingTool {
            addCursorRect(bounds, cursor: makePenCursor())
        } else if selectedAnnotationTool == .eraser {
            addCursorRect(bounds, cursor: makeEraserCursor())
        } else if selectedAnnotationTool == .textBox {
            addCursorRect(bounds, cursor: makeTextBoxCursor())
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.cursorUpdate(with: event)
            return
        }

        if activeLinkPreviewDestination != nil {
            NSCursor.arrow.set()
            return
        }

        updateAnnotationCursor()
    }

    func view(
        _ view: NSView,
        stringForToolTip tag: NSView.ToolTipTag,
        point: NSPoint,
        userData data: UnsafeMutableRawPointer?
    ) -> String {
        ""
    }

    override func mouseEntered(with event: NSEvent) {
        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.mouseEntered(with: event)
            suppressPDFToolTips(in: self)
            updateLinkPreview(with: event)
            return
        }

        suppressPDFToolTips(in: self)
        updateAnnotationCursor()
        updateLinkPreview(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        hideLinkPreview()

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.mouseExited(with: event)
            return
        }

        NSCursor.arrow.set()
    }

    override func mouseMoved(with event: NSEvent) {
        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox else {
            super.mouseMoved(with: event)
            suppressPDFToolTips(in: self)
            updateLinkPreview(with: event)
            return
        }

        suppressPDFToolTips(in: self)
        updateAnnotationCursor()
        updateLinkPreview(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        if handleActiveLinkPreviewClick(with: event) {
            return
        }

        hideLinkPreview()

        if selectedAnnotationTool == .textBox {
            handleTextBoxMouseDown(with: event)
            return
        }

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser else {
            onPDFBrowseInteraction?()

            if handleBrowseMouseDown(with: event) {
                return
            }

            super.mouseDown(with: event)
            return
        }

        clearSelection()
        updateAnnotationCursor()

        if suppressNextPenDrawingClick?.wrappedValue == true {
            suppressNextPenDrawingClick?.wrappedValue = false
            return
        }

        if isOverScroller(event) {
            return
        }

        if isAnnotationDrawingTool && activeDrawingMode == .freehand {
            startPenDrawing(with: event)
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseDown(with: event)
        } else if isAnnotationDrawingTool {
            startUnderlineDrawing(with: event)
        } else {
            beginEraserUndoGroup()
            eraseInkStrokes(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        hideLinkPreview()

        if selectedAnnotationTool == .textBox {
            handleTextBoxMouseDragged(with: event)
            return
        }

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser else {
            if handleBrowseMouseDragged(with: event) {
                return
            }

            super.mouseDragged(with: event)
            return
        }

        if isOverScroller(event) {
            return
        }

        updateAnnotationCursor()

        if isAnnotationDrawingTool && activeDrawingMode == .freehand {
            continuePenDrawing(with: event)
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseDragged(with: event)
        } else if isAnnotationDrawingTool {
            updateUnderlineDrawing(with: event)
        } else {
            eraseInkStrokes(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if activeLinkPreviewDestination != nil {
            return
        }

        if selectedAnnotationTool == .textBox {
            handleTextBoxMouseUp(with: event)
            return
        }

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser else {
            if handleBrowseMouseUp(with: event) {
                return
            }

            super.mouseUp(with: event)
            return
        }

        if isOverScroller(event) {
            return
        }

        updateAnnotationCursor()

        if isAnnotationDrawingTool && activeDrawingMode == .freehand {
            continuePenDrawing(with: event)
            finishPenDrawing()
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseUp(with: event)
        } else if isAnnotationDrawingTool {
            finishUnderlineDrawing(with: event)
        } else {
            eraseInkStrokes(with: event)
            finishEraserUndoGroup()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        hideLinkPreview()

        guard isAnnotationDrawingTool || selectedAnnotationTool == .eraser else {
            super.scrollWheel(with: event)
            return
        }

        if let internalScrollView = internalScrollView {
            internalScrollView.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
        updateAnnotationCursor()
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            undoLastAnnotation()
            return
        }

        if selectedAnnotationTool == .browse,
           (event.keyCode == 51 || event.keyCode == 117),
           !selectedAnnotationStrokes.isEmpty {
            deleteSelectedAnnotations()
            return
        }

        super.keyDown(with: event)
    }

    private func performTrackedNavigation(to targetPage: PDFPage?, action: () -> Void) {
        guard !isTrackingNavigation else {
            action()
            return
        }

        let previousPageNumber = currentPageNumber
        let targetPageNumber = pageNumber(for: targetPage)

        isTrackingNavigation = true
        action()
        isTrackingNavigation = false

        defer {
            suppressesNextNavigationHistory = false
        }

        guard !suppressesNextNavigationHistory,
              let previousPageNumber = previousPageNumber,
              let targetPageNumber = targetPageNumber,
              previousPageNumber != targetPageNumber else {
            return
        }

        onNavigationJump?(previousPageNumber, targetPageNumber)
    }

    private var currentPageNumber: Int? {
        pageNumber(for: currentPage)
    }

    private func pageNumber(for page: PDFPage?) -> Int? {
        guard let document = document,
              let page = page else {
            return nil
        }

        return document.index(for: page) + 1
    }

    private func updateLinkPreview(with event: NSEvent) {
        let viewPoint = convert(event.locationInWindow, from: nil)

        guard let target = internalLinkPreviewTarget(at: viewPoint) else {
            hideLinkPreview()
            return
        }

        if target.key == activeLinkPreviewKey {
            positionLinkPreview(near: viewPoint)
            if isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox {
                NSCursor.arrow.set()
            }
            return
        }

        if target.key == pendingLinkPreview?.key {
            pendingLinkPreview = target
            return
        }

        hideLinkPreview()
        pendingLinkPreview = target
        let timer = Timer(timeInterval: linkPreviewDelay, repeats: false) { [weak self] _ in
            self?.showPendingLinkPreview()
        }
        linkPreviewTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func internalLinkPreviewTarget(at viewPoint: CGPoint) -> InternalLinkPreviewTarget? {
        guard bounds.contains(viewPoint),
              let page = page(for: viewPoint, nearest: false),
              let document = document else {
            return nil
        }

        let pagePoint = convert(viewPoint, to: page)
        let matchingAnnotations = page.annotations.reversed().filter {
            $0.bounds.contains(pagePoint)
        }

        for annotation in matchingAnnotations {
            if let target = internalLinkPreviewTarget(
                for: annotation,
                viewPoint: viewPoint,
                document: document
            ) {
                return target
            }
        }

        return nil
    }

    private func showPendingLinkPreview() {
        guard let target = pendingLinkPreview else {
            return
        }

        guard let image = makeLinkPreviewImage(
            page: target.destinationPage,
            point: target.destinationPoint
        ) else {
            hideLinkPreview()
            return
        }

        showLinkPreview(
            image: image,
            target: target
        )
        if isAnnotationDrawingTool || selectedAnnotationTool == .eraser || selectedAnnotationTool == .textBox {
            NSCursor.arrow.set()
        }
    }

    private func internalLinkDestination(for annotation: PDFAnnotation) -> PDFDestination? {
        if let action = annotation.action as? PDFActionGoTo {
            return action.destination
        }

        if let destination = annotation.destination {
            return destination
        }

        return nil
    }

    private func internalLinkPreviewTarget(
        for annotation: PDFAnnotation,
        viewPoint: CGPoint,
        document: PDFDocument
    ) -> InternalLinkPreviewTarget? {
        if let destination = internalLinkDestination(for: annotation),
           let destinationPage = destination.page,
           document.index(for: destinationPage) != NSNotFound {
            return internalLinkPreviewTarget(
                destination: destination,
                page: destinationPage,
                point: destination.point,
                viewPoint: viewPoint
            )
        }

        if let remoteAction = annotation.action as? PDFActionRemoteGoTo,
           remoteActionTargetsCurrentDocument(remoteAction, document: document),
           let destinationPage = document.page(at: Int(remoteAction.pageIndex)) {
            let destinationPoint = normalizedLinkDestinationPoint(
                remoteAction.point,
                on: destinationPage
            )
            let destination = PDFDestination(page: destinationPage, at: destinationPoint)
            return internalLinkPreviewTarget(
                destination: destination,
                page: destinationPage,
                point: destinationPoint,
                viewPoint: viewPoint
            )
        }

        if let url = internalURL(for: annotation),
           urlTargetsCurrentDocument(url, document: document),
           let pageIndex = pageIndex(fromInternalURL: url),
           let destinationPage = document.page(at: pageIndex) {
            let pageBounds = destinationPage.bounds(for: .cropBox)
            let destinationPoint = CGPoint(
                x: pageBounds.minX + 18,
                y: pageBounds.maxY - 42
            )
            let destination = PDFDestination(page: destinationPage, at: destinationPoint)
            return internalLinkPreviewTarget(
                destination: destination,
                page: destinationPage,
                point: destinationPoint,
                viewPoint: viewPoint
            )
        }

        return nil
    }

    private func internalLinkPreviewTarget(
        destination: PDFDestination,
        page: PDFPage,
        point: CGPoint,
        viewPoint: CGPoint
    ) -> InternalLinkPreviewTarget {
        let destinationPoint = normalizedLinkDestinationPoint(point, on: page)
        let key = linkPreviewKey(
            for: page,
            point: destinationPoint
        )

        return InternalLinkPreviewTarget(
            key: key,
            destination: destination,
            destinationPage: page,
            destinationPoint: destinationPoint,
            viewPoint: viewPoint
        )
    }

    private func remoteActionTargetsCurrentDocument(_ action: PDFActionRemoteGoTo, document: PDFDocument) -> Bool {
        let actionURL = action.url

        guard actionURL.isFileURL,
              let documentURL = document.documentURL else {
            return false
        }

        return fileURLWithoutNavigationFragment(actionURL) == fileURLWithoutNavigationFragment(documentURL)
    }

    private func internalURL(for annotation: PDFAnnotation) -> URL? {
        if let action = annotation.action as? PDFActionURL,
           let url = action.url {
            return url
        }

        return annotation.url
    }

    private func urlTargetsCurrentDocument(_ url: URL, document: PDFDocument) -> Bool {
        if url.isFileURL,
           let documentURL = document.documentURL {
            return fileURLWithoutNavigationFragment(url) == fileURLWithoutNavigationFragment(documentURL)
        }

        return url.scheme == nil && (url.host == nil || url.host?.isEmpty == true)
    }

    private func pageIndex(fromInternalURL url: URL) -> Int? {
        let fragments = [
            url.fragment,
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.query
        ].compactMap { $0 }

        for fragment in fragments {
            let parts = fragment
                .replacingOccurrences(of: "&", with: " ")
                .replacingOccurrences(of: ";", with: " ")
                .split(separator: " ")

            for part in parts {
                let item = String(part)
                if item.lowercased().hasPrefix("page="),
                   let pageNumber = Int(item.dropFirst(5)),
                   pageNumber > 0 {
                    return pageNumber - 1
                }
            }
        }

        return nil
    }

    private func fileURLWithoutNavigationFragment(_ url: URL) -> URL {
        guard var components = URLComponents(url: url.standardizedFileURL, resolvingAgainstBaseURL: false) else {
            return url.standardizedFileURL
        }

        components.query = nil
        components.fragment = nil
        return components.url ?? url.standardizedFileURL
    }

    private func linkPreviewKey(for page: PDFPage, point: CGPoint) -> String {
        let pageIndex = document?.index(for: page) ?? -1
        return "\(pageIndex)-\(Int(point.x.rounded()))-\(Int(point.y.rounded()))"
    }

    private func normalizedLinkDestinationPoint(_ point: CGPoint, on page: PDFPage) -> CGPoint {
        let pageBounds = page.bounds(for: .cropBox)
        var normalizedPoint = point

        if !normalizedPoint.x.isFinite || normalizedPoint.x == kPDFDestinationUnspecifiedValue {
            normalizedPoint.x = pageBounds.minX + 18
        }
        if !normalizedPoint.y.isFinite || normalizedPoint.y == kPDFDestinationUnspecifiedValue {
            normalizedPoint.y = pageBounds.maxY - 42
        }

        normalizedPoint.x = min(max(normalizedPoint.x, pageBounds.minX), pageBounds.maxX)
        normalizedPoint.y = min(max(normalizedPoint.y, pageBounds.minY), pageBounds.maxY)
        return normalizedPoint
    }

    private func makeLinkPreviewImage(page: PDFPage, point: CGPoint) -> NSImage? {
        let pageBounds = page.bounds(for: .cropBox)
        let previewRegion = linkPreviewRegion(around: point, in: pageBounds)
        let imageSize = NSSize(width: 648, height: 238)
        let scale = min(
            imageSize.width / max(previewRegion.width, 1),
            imageSize.height / max(previewRegion.height, 1)
        )
        let pixelWidth = max(Int(imageSize.width.rounded()), 1)
        let pixelHeight = max(Int(imageSize.height.rounded()), 1)

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(origin: .zero, size: imageSize))
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -previewRegion.minX, y: -previewRegion.minY)
        page.draw(with: .cropBox, to: context)
        context.restoreGState()

        guard let cgImage = context.makeImage() else {
            return nil
        }

        return NSImage(cgImage: cgImage, size: imageSize)
    }

    private func linkPreviewRegion(around point: CGPoint, in pageBounds: CGRect) -> CGRect {
        let leftMargin: CGFloat = 6
        let aboveMargin: CGFloat = 0
        let width: CGFloat = 371
        let height: CGFloat = 68
        var region = CGRect(
            x: point.x - leftMargin,
            y: point.y - (height - aboveMargin) - 27,
            width: width,
            height: height
        )

        if region.minX < pageBounds.minX {
            region.origin.x = pageBounds.minX
        }
        if region.maxX > pageBounds.maxX {
            region.origin.x = pageBounds.maxX - region.width
        }
        if region.minY < pageBounds.minY {
            region.origin.y = pageBounds.minY
        }
        if region.maxY > pageBounds.maxY {
            region.origin.y = pageBounds.maxY - region.height
        }

        region.origin.x = max(pageBounds.minX, region.origin.x)
        region.origin.y = max(pageBounds.minY, region.origin.y)
        region.size.width = min(region.width, pageBounds.width)
        region.size.height = min(region.height, pageBounds.height)
        return region
    }

    private func showLinkPreview(image: NSImage, target: InternalLinkPreviewTarget) {
        let previewView = linkPreviewView ?? PDFLinkPreviewView(frame: .zero)
        if previewView.superview == nil {
            addSubview(previewView)
        }

        previewView.image = image
        linkPreviewView = previewView
        activeLinkPreviewKey = target.key
        activeLinkPreviewDestination = target.destination
        pendingLinkPreview = nil
        positionLinkPreview(near: target.viewPoint)
    }

    private func positionLinkPreview(near point: CGPoint) {
        guard let previewView = linkPreviewView else {
            return
        }

        let previewSize = previewView.fittingSize
        let horizontalPadding: CGFloat = 12
        let verticalGap: CGFloat = 14
        var origin = CGPoint(
            x: point.x - previewSize.width / 2,
            y: point.y + verticalGap
        )

        if origin.x < bounds.minX + horizontalPadding {
            origin.x = bounds.minX + horizontalPadding
        }
        if origin.x + previewSize.width > bounds.maxX - horizontalPadding {
            origin.x = bounds.maxX - horizontalPadding - previewSize.width
        }
        if origin.y + previewSize.height > bounds.maxY - horizontalPadding {
            origin.y = point.y - verticalGap - previewSize.height
        }
        if origin.y < bounds.minY + horizontalPadding {
            origin.y = bounds.minY + horizontalPadding
        }

        previewView.frame = CGRect(origin: origin, size: previewSize)
    }

    private func hideLinkPreview() {
        linkPreviewTimer?.invalidate()
        linkPreviewTimer = nil
        pendingLinkPreview = nil
        activeLinkPreviewKey = nil
        activeLinkPreviewDestination = nil
        linkPreviewView?.removeFromSuperview()
        linkPreviewView = nil
    }

    private func observeScrollViewForLinkPreviewDismissal() {
        guard let clipView = internalScrollView?.contentView,
              observedLinkPreviewClipView !== clipView else {
            return
        }

        if let observedLinkPreviewClipView {
            NotificationCenter.default.removeObserver(
                self,
                name: NSView.boundsDidChangeNotification,
                object: observedLinkPreviewClipView
            )
        }

        clipView.postsBoundsChangedNotifications = true
        observedLinkPreviewClipView = clipView
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(linkPreviewViewportDidChange),
            name: NSView.boundsDidChangeNotification,
            object: clipView
        )
    }

    @objc private func linkPreviewViewportDidChange() {
        hideLinkPreview()
    }

    private func suppressPDFToolTips(in view: NSView) {
        view.toolTip = nil
        view.removeAllToolTips()

        for subview in view.subviews {
            suppressPDFToolTips(in: subview)
        }
    }

    private func handleActiveLinkPreviewClick(with event: NSEvent) -> Bool {
        guard let activeDestination = activeLinkPreviewDestination,
              let target = internalLinkPreviewTarget(at: convert(event.locationInWindow, from: nil)),
              target.key == activeLinkPreviewKey else {
            return false
        }

        hideLinkPreview()
        go(to: activeDestination)
        return true
    }

    private func startPenDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        activePenPage = drawingLocation.page
        activePenPoints = [drawingLocation.point]
        activePenStyle = activeInkStyle
        hasStraightenedActivePenPath = false
        hasStandardizedActivePenShape = false
        onDocumentModified?()
        refreshActivePenAnnotation()
        scheduleActivePenPauseAction()
    }

    private func handleBrowseMouseDown(with event: NSEvent) -> Bool {
        guard selectedAnnotationTool == .browse,
              let drawingLocation = drawingLocation(for: event) else {
            return false
        }

        window?.makeFirstResponder(self)

        if !selectedAnnotationStrokes.isEmpty {
            if deselectInnermostAnnotation(at: drawingLocation.point, on: drawingLocation.page) {
                return true
            }

            clearAnnotationSelection()
            return true
        }

        guard !pointIsSelectableText(drawingLocation.point, on: drawingLocation.page) else {
            return false
        }

        clearAnnotationSelection()
        browseSelectionStart = drawingLocation
        refreshBrowseSelectionAnnotation(to: drawingLocation.point)
        return true
    }

    private func handleBrowseMouseDragged(with event: NSEvent) -> Bool {
        guard selectedAnnotationTool == .browse,
              let start = browseSelectionStart,
              let drawingLocation = drawingLocation(for: event),
              drawingLocation.page === start.page else {
            return false
        }

        refreshBrowseSelectionAnnotation(to: drawingLocation.point)
        return true
    }

    private func handleBrowseMouseUp(with event: NSEvent) -> Bool {
        guard selectedAnnotationTool == .browse,
              let start = browseSelectionStart else {
            return false
        }

        defer {
            removeBrowseSelectionAnnotation()
            browseSelectionStart = nil
        }

        guard let drawingLocation = drawingLocation(for: event),
              drawingLocation.page === start.page else {
            return true
        }

        let selectionRect = normalizedRect(from: start.point, to: drawingLocation.point)

        guard selectionRect.width >= 2, selectionRect.height >= 2 else {
            return true
        }

        selectAnnotations(containedIn: selectionRect, on: start.page)
        return true
    }

    private func pointIsSelectableText(_ point: CGPoint, on page: PDFPage) -> Bool {
        guard let selection = page.selectionForWord(at: point) else {
            return false
        }

        return selection.bounds(for: page).insetBy(dx: -2, dy: -2).contains(point)
    }

    private func refreshBrowseSelectionAnnotation(to point: CGPoint) {
        guard let start = browseSelectionStart else {
            return
        }

        removeBrowseSelectionAnnotation()

        let rect = normalizedRect(from: start.point, to: point)
        let annotation = PDFAnnotation(
            bounds: rect,
            forType: .square,
            withProperties: nil
        )
        annotation.color = NSColor.systemBlue
        annotation.interiorColor = NSColor.systemBlue.withAlphaComponent(0.16)

        let border = PDFBorder()
        border.lineWidth = 1.2
        annotation.border = border

        start.page.addAnnotation(annotation)
        browseSelectionAnnotation = annotation
    }

    private func removeBrowseSelectionAnnotation() {
        guard let annotation = browseSelectionAnnotation else {
            return
        }

        annotation.page?.removeAnnotation(annotation)
        browseSelectionAnnotation = nil
    }

    private func selectAnnotations(containedIn rect: CGRect, on page: PDFPage) {
        clearAnnotationSelection()

        selectedAnnotationStrokes = trackedInkStrokes.values.filter { stroke in
            stroke.page === page && strokeIsContainedInRect(stroke, rect)
        }

        refreshSelectedAnnotationOutlines()
    }

    private func refreshSelectedAnnotationOutlines() {
        removeSelectedAnnotationOutlines()

        selectedAnnotationOutlines = selectedAnnotationStrokes.map { stroke in
            makeSelectionOutline(for: stroke)
        }
    }

    private func makeSelectionOutline(for stroke: TrackedInkStroke) -> PDFAnnotation {
        let rect = boundingRect(for: stroke.points).insetBy(dx: -max(4, stroke.lineWidth * 2), dy: -max(4, stroke.lineWidth * 2))
        let annotation = PDFAnnotation(
            bounds: rect,
            forType: .square,
            withProperties: nil
        )
        annotation.color = stroke.color
        annotation.interiorColor = .clear

        let border = PDFBorder()
        border.lineWidth = 1
        border.style = .dashed
        annotation.border = border

        stroke.page.addAnnotation(annotation)
        return annotation
    }

    private func removeSelectedAnnotationOutlines() {
        for outline in selectedAnnotationOutlines {
            outline.page?.removeAnnotation(outline)
        }

        selectedAnnotationOutlines = []
    }

    private func clearAnnotationSelection() {
        removeBrowseSelectionAnnotation()
        removeSelectedAnnotationOutlines()
        selectedAnnotationStrokes = []
        browseSelectionStart = nil
    }

    private func deselectInnermostAnnotation(at point: CGPoint, on page: PDFPage) -> Bool {
        let matches = selectedAnnotationOutlines.enumerated().filter { _, outline in
            outline.page === page && outline.bounds.insetBy(dx: -2, dy: -2).contains(point)
        }

        guard let match = matches.min(by: { left, right in
            let leftArea = left.element.bounds.width * left.element.bounds.height
            let rightArea = right.element.bounds.width * right.element.bounds.height
            return leftArea < rightArea
        }) else {
            return false
        }

        let deselectedStroke = selectedAnnotationStrokes[match.offset]
        annotationUndoStack.append(.deselectedAnnotation(stroke: deselectedStroke, index: match.offset))

        match.element.page?.removeAnnotation(match.element)
        selectedAnnotationOutlines.remove(at: match.offset)
        selectedAnnotationStrokes.remove(at: match.offset)
        return true
    }

    private func deleteSelectedAnnotations() {
        let strokes = selectedAnnotationStrokes

        guard !strokes.isEmpty else {
            return
        }

        clearAnnotationSelection()

        for stroke in strokes {
            stroke.page.removeAnnotation(stroke.annotation)
            trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))
        }

        annotationUndoStack.append(.erasedStrokes(
            removedStrokes: strokes,
            addedStrokes: []
        ))
        onDocumentModified?()
    }

    private func handleTextBoxMouseDown(with event: NSEvent) {
        if activeTextView != nil {
            finishTextInputIfNeeded()
        }

        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        updateAnnotationCursor()

        if let textBox = editableTextBox(at: drawingLocation.point, on: drawingLocation.page) {
            if event.clickCount >= 2 {
                startTextInput(for: textBox)
                return
            }

            activeTextBox = textBox
            activeTextBoxInteraction = .moving(startPoint: drawingLocation.point, originalRect: textBox.annotation.bounds, hasMoved: false)
            return
        }

        finishActiveTextBoxEditing()
        startTextInput(at: drawingLocation.point, on: drawingLocation.page)
    }

    private func handleTextBoxMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var textBox = activeTextBox,
              drawingLocation.page === textBox.page,
              let interaction = activeTextBoxInteraction else {
            return
        }

        switch interaction {
        case .moving(let startPoint, let originalRect, _):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            guard abs(offset.width) > 1 || abs(offset.height) > 1 else {
                return
            }
            textBox.rect = originalRect.offsetBy(dx: offset.width, dy: offset.height)
            textBox.annotation.bounds = textBox.rect
            activeTextBoxInteraction = .moving(startPoint: startPoint, originalRect: originalRect, hasMoved: true)
        }

        activeTextBox = textBox
    }

    private func handleTextBoxMouseUp(with event: NSEvent) {
        handleTextBoxMouseDragged(with: event)

        guard let interaction = activeTextBoxInteraction,
              let textBox = activeTextBox else {
            return
        }

        activeTextBoxInteraction = nil

        switch interaction {
        case .moving(_, let originalRect, let hasMoved):
            guard hasMoved else {
                activeTextBox = nil
                return
            }

            guard originalRect != textBox.rect else {
                return
            }
            annotationUndoStack.append(.changedTextBox(
                page: textBox.page,
                annotation: textBox.annotation,
                oldRect: originalRect,
                oldFontSize: textBox.fontSize,
                newRect: textBox.rect,
                newFontSize: textBox.fontSize
            ))
        }

        onDocumentModified?()
    }

    private func startTextInput(at point: CGPoint, on page: PDFPage) {
        finishActiveTextBoxEditing()

        let style = textBoxStyle
        let font = textInputFont(for: style)
        let viewPoint = convert(point, from: page)
        let maxWidth = textInputMaxWidth(from: point, on: page)
        let editHeight = initialTextInputHeight(for: font)
        let textView = FormulaTextView(
            frame: NSRect(
                x: viewPoint.x,
                y: viewPoint.y - editHeight,
                width: maxWidth,
                height: editHeight
            )
        )

        configureTextView(textView, style: style, font: font, maxWidth: maxWidth)

        activeTextView = textView
        activeTextPage = page
        activeTextOrigin = point
        activeTextStyle = style
        activeTextMaxViewWidth = maxWidth
        activeTextPageWidth = textInputPageWidth(from: point, on: page)
        activeTextViewMaxY = viewPoint.y
        activeTextLineCount = 1

        installActiveTextView(textView)
    }

    private func startTextInput(for textBox: EditableTextBox) {
        finishActiveTextBoxEditing()

        let style = TextBoxStyle(color: textBox.color, fontSize: textBox.fontSize)
        let font = textInputFont(for: style)
        let origin = textOrigin(fromAnnotationRect: textBox.rect, fontSize: textBox.fontSize)
        let viewPoint = convert(origin, from: textBox.page)
        let maxWidth = max(textInputMaxWidth(from: origin, on: textBox.page), viewRect(forPageRect: textBox.rect, on: textBox.page).width)
        let height = textInputHeight(for: textBox.text, font: font)
        let textView = FormulaTextView(
            frame: NSRect(
                x: viewPoint.x,
                y: viewPoint.y - height,
                width: maxWidth,
                height: height
            )
        )

        configureTextView(textView, style: style, font: font, maxWidth: maxWidth)
        textView.string = textBox.text
        textBox.page.removeAnnotation(textBox.annotation)

        activeTextView = textView
        activeTextPage = textBox.page
        activeTextOrigin = origin
        activeTextStyle = style
        activeTextMaxViewWidth = maxWidth
        activeTextPageWidth = textInputPageWidth(from: origin, on: textBox.page)
        activeTextViewMaxY = viewPoint.y
        activeTextLineCount = textInputLineCount(for: textBox.text)
        activeEditingTextAnnotation = textBox.annotation
        activeEditingOriginalText = textBox.text
        activeEditingOriginalRect = textBox.annotation.bounds
        activeEditingOriginalFontSize = textBox.fontSize

        installActiveTextView(textView)
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
    }

    private func textInputFont(for style: TextBoxStyle) -> NSFont {
        NSFont.systemFont(ofSize: style.fontSize * max(scaleFactor, 0.1))
    }

    private var textBoxPDFKitFontScale: CGFloat {
        1
    }

    private func textBoxPDFKitTopCompensation(for fontSize: CGFloat) -> CGFloat {
        max(2, fontSize * 0.34)
    }

    private func textBoxPDFKitBottomSafety(for fontSize: CGFloat) -> CGFloat {
        max(3, fontSize * 0.55)
    }

    private func pdfAnnotationFontSize(forTextBoxFontSize fontSize: CGFloat) -> CGFloat {
        fontSize * textBoxPDFKitFontScale
    }

    private func textBoxFontSize(fromPDFAnnotationFontSize fontSize: CGFloat) -> CGFloat {
        fontSize / textBoxPDFKitFontScale
    }

    private func initialTextInputHeight(for font: NSFont) -> CGFloat {
        textBoxLineHeight(for: font) + textInputVerticalPadding
    }

    private func textInputHeight(for text: String, font: NSFont) -> CGFloat {
        textBoxLineHeight(for: font) * CGFloat(textInputLineCount(for: text)) + textInputVerticalPadding
    }

    private func textInputLineCount(for text: String) -> Int {
        max(text.components(separatedBy: .newlines).count, 1)
    }

    private var textInputVerticalPadding: CGFloat {
        2
    }

    private func textBoxLineHeight(for font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    private func textBoxParagraphStyle(lineHeight: CGFloat) -> NSMutableParagraphStyle {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.minimumLineHeight = lineHeight
        paragraphStyle.maximumLineHeight = lineHeight
        paragraphStyle.lineSpacing = 0
        paragraphStyle.paragraphSpacing = 0
        paragraphStyle.paragraphSpacingBefore = 0
        paragraphStyle.lineBreakMode = .byClipping
        return paragraphStyle
    }

    private func configureTextView(_ textView: NSTextView, style: TextBoxStyle, font: NSFont, maxWidth: CGFloat) {
        let paragraphStyle = textBoxParagraphStyle(lineHeight: textBoxLineHeight(for: font))

        textView.delegate = self
        if let formulaTextView = textView as? FormulaTextView {
            formulaTextView.onConvertSelectedTeX = { [weak self] in
                self?.resizeActiveTextViewForLineCountChange()
            }
        }
        textView.font = font
        textView.textColor = style.color
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: style.color,
            .paragraphStyle: paragraphStyle
        ]
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.insertionPointColor = NSColor.systemBlue.withAlphaComponent(0.75)
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 0, height: 0)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: 100_000, height: textView.frame.height)
        textView.minSize = NSSize(width: maxWidth, height: textBoxLineHeight(for: font))
        textView.maxSize = NSSize(width: maxWidth, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = []
    }

    private func installActiveTextView(_ textView: NSTextView) {
        addSubview(textView)
        window?.makeFirstResponder(textView)
    }

    func textDidChange(_ notification: Notification) {
        guard notification.object as? NSTextView === activeTextView else {
            return
        }

        resizeActiveTextViewForLineCountChange()
    }

    private func resizeActiveTextViewForLineCountChange() {
        guard let textView = activeTextView,
              let font = textView.font else {
            return
        }

        let lineCount = textInputLineCount(for: textView.string)
        guard lineCount != activeTextLineCount else {
            return
        }

        activeTextLineCount = lineCount
        let width = activeTextMaxViewWidth ?? textView.frame.width
        let neededHeight = textInputHeight(for: textView.string, font: font)
        let maxY = activeTextViewMaxY ?? textView.frame.maxY
        textView.frame.size = NSSize(width: width, height: neededHeight)
        textView.frame.origin.y = maxY - neededHeight
        textView.textContainer?.containerSize = NSSize(width: 100_000, height: neededHeight)
    }

    private func finishTextInputIfNeeded() {
        guard let textView = activeTextView else {
            return
        }

        let text = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let page = activeTextPage
        let origin = activeTextOrigin
        let style = activeTextStyle ?? textBoxStyle
        let frame = committedTextFrame(for: textView)
        let editingAnnotation = activeEditingTextAnnotation
        let originalText = activeEditingOriginalText
        let originalRect = activeEditingOriginalRect
        let originalFontSize = activeEditingOriginalFontSize
        let pageWidth = activeTextPageWidth

        textView.removeFromSuperview()
        activeTextView = nil
        activeTextPage = nil
        activeTextOrigin = nil
        activeTextStyle = nil
        activeTextMaxViewWidth = nil
        activeTextPageWidth = nil
        activeTextViewMaxY = nil
        activeTextLineCount = nil
        activeTextBox = nil
        activeTextBoxInteraction = nil
        activeEditingTextAnnotation = nil
        activeEditingOriginalText = nil
        activeEditingOriginalRect = nil
        activeEditingOriginalFontSize = nil

        guard let page,
              let origin else {
            return
        }

        guard !text.isEmpty else {
            if let editingAnnotation {
                annotationUndoStack.append(.erasedAnnotations(
                    removedStrokes: [],
                    addedStrokes: [],
                    removedAnnotations: [PDFAnnotationUndoItem(page: page, annotation: editingAnnotation)]
                ))
                onDocumentModified?()
            }
            return
        }

        let rect = textAnnotationRect(
            origin: origin,
            text: textView.string,
            style: style,
            pageWidth: pageWidth ?? pageRect(forTextViewFrame: frame, fallbackOrigin: origin, on: page).width
        )
        if let editingAnnotation {
            editingAnnotation.bounds = rect
            editingAnnotation.contents = textView.string
            editingAnnotation.font = NSFont.systemFont(ofSize: pdfAnnotationFontSize(forTextBoxFontSize: style.fontSize))
            editingAnnotation.fontColor = style.color
            page.addAnnotation(editingAnnotation)

            if originalText != textView.string || originalRect != rect || originalFontSize != style.fontSize {
                annotationUndoStack.append(.changedTextBoxContent(
                    page: page,
                    annotation: editingAnnotation,
                    oldText: originalText ?? "",
                    oldRect: originalRect ?? rect,
                    oldFontSize: originalFontSize ?? style.fontSize,
                    newText: textView.string,
                    newRect: rect,
                    newFontSize: style.fontSize
                ))
            }
        } else {
            let annotation = makeTextBoxAnnotation(page: page, rect: rect, text: textView.string, style: style)
            page.addAnnotation(annotation)
            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(page: page, annotation: annotation)]))
        }
        onDocumentModified?()
    }

    private func committedTextFrame(for textView: NSTextView) -> NSRect {
        let font = textView.font ?? textInputFont(for: textBoxStyle)
        let height = textInputHeight(for: textView.string, font: font)
        let maxY = activeTextViewMaxY ?? textView.frame.maxY

        return NSRect(
            x: textView.frame.minX,
            y: maxY - height,
            width: textView.frame.width,
            height: height
        )
    }

    private func textAnnotationRect(origin: CGPoint, text: String, style: TextBoxStyle, pageWidth: CGFloat) -> CGRect {
        let pdfFontSize = pdfAnnotationFontSize(forTextBoxFontSize: style.fontSize)
        let font = NSFont.systemFont(ofSize: pdfFontSize)
        let lineHeight = textBoxLineHeight(for: font)
        let lineCount = textInputLineCount(for: text)
        let horizontalInset = textBoxHorizontalInset(for: style.fontSize)
        let verticalInset = textBoxVerticalInset(for: style.fontSize)
        let topCompensation = textBoxPDFKitTopCompensation(for: style.fontSize)
        let bottomSafety = textBoxPDFKitBottomSafety(for: style.fontSize)
        let height = lineHeight * CGFloat(lineCount) + verticalInset * 2 + topCompensation + bottomSafety

        return CGRect(
            x: origin.x - horizontalInset,
            y: origin.y + verticalInset + topCompensation - height,
            width: max(pageWidth + horizontalInset * 2, 24),
            height: height
        )
    }

    private func textOrigin(fromAnnotationRect rect: CGRect, fontSize: CGFloat) -> CGPoint {
        let horizontalInset = textBoxHorizontalInset(for: fontSize)
        let verticalInset = textBoxVerticalInset(for: fontSize)
        let topCompensation = textBoxPDFKitTopCompensation(for: fontSize)
        return CGPoint(x: rect.minX + horizontalInset, y: rect.maxY - verticalInset - topCompensation)
    }

    private func textBoxHorizontalInset(for fontSize: CGFloat) -> CGFloat {
        max(1, fontSize * 0.06)
    }

    private func textBoxVerticalInset(for fontSize: CGFloat) -> CGFloat {
        max(1, fontSize * 0.08)
    }

    private func pageRect(forTextViewFrame frame: NSRect, fallbackOrigin: CGPoint, on page: PDFPage) -> CGRect {
        let minPoint = convert(NSPoint(x: frame.minX, y: frame.minY), to: page)
        let maxPoint = convert(NSPoint(x: frame.maxX, y: frame.maxY), to: page)
        let rect = CGRect(
            x: min(minPoint.x, maxPoint.x),
            y: min(minPoint.y, maxPoint.y),
            width: abs(maxPoint.x - minPoint.x),
            height: abs(maxPoint.y - minPoint.y)
        )

        if rect.width > 1, rect.height > 1 {
            return rect
        }

        return CGRect(x: fallbackOrigin.x, y: fallbackOrigin.y - textBoxStyle.fontSize, width: 120, height: textBoxStyle.fontSize + 4)
    }

    private func textInputMaxWidth(from point: CGPoint, on page: PDFPage) -> CGFloat {
        let viewPoint = convert(point, from: page)
        return max(bounds.maxX - viewPoint.x - 8, 80)
    }

    private func textInputPageWidth(from point: CGPoint, on page: PDFPage) -> CGFloat {
        let viewPoint = convert(point, from: page)
        let maxViewX = max(viewPoint.x + 80, bounds.maxX - 8)
        let rightPagePoint = convert(NSPoint(x: maxViewX, y: viewPoint.y), to: page)
        return max(abs(rightPagePoint.x - point.x), 12)
    }

    private func viewRect(forPageRect rect: CGRect, on page: PDFPage) -> NSRect {
        let minPoint = convert(CGPoint(x: rect.minX, y: rect.minY), from: page)
        let maxPoint = convert(CGPoint(x: rect.maxX, y: rect.maxY), from: page)
        return NSRect(
            x: min(minPoint.x, maxPoint.x),
            y: min(minPoint.y, maxPoint.y),
            width: abs(maxPoint.x - minPoint.x),
            height: abs(maxPoint.y - minPoint.y)
        )
    }

    private func makeTextBoxAnnotation(page: PDFPage, rect: CGRect, text: String, style: TextBoxStyle) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: rect, forType: .freeText, withProperties: nil)
        annotation.contents = text
        annotation.font = NSFont.systemFont(ofSize: pdfAnnotationFontSize(forTextBoxFontSize: style.fontSize))
        annotation.fontColor = style.color
        annotation.color = .clear
        let border = PDFBorder()
        border.lineWidth = 0
        annotation.border = border
        return annotation
    }

    private func editableTextBox(at point: CGPoint, on page: PDFPage) -> EditableTextBox? {
        guard let annotation = page.annotations.reversed().first(where: { annotation in
            guard annotation.type == "FreeText" else {
                return false
            }

            return textBoxInteractionRect(for: annotation).contains(point)
        }) else {
            return nil
        }

        return editableTextBox(from: annotation, on: page)
    }

    private func editableTextBox(from annotation: PDFAnnotation, on page: PDFPage) -> EditableTextBox {
        return EditableTextBox(
            page: page,
            annotation: annotation,
            rect: annotation.bounds,
            text: annotation.contents ?? "",
            color: annotation.fontColor ?? .labelColor,
            fontSize: annotation.font.map { textBoxFontSize(fromPDFAnnotationFontSize: $0.pointSize) } ?? textBoxStyle.fontSize,
            handleAnnotations: []
        )
    }

    private func textBoxInteractionRect(for annotation: PDFAnnotation) -> CGRect {
        let text = annotation.contents ?? ""
        guard !text.isEmpty else {
            return annotation.bounds.insetBy(dx: -4, dy: -4)
        }

        let fontSize = annotation.font.map { textBoxFontSize(fromPDFAnnotationFontSize: $0.pointSize) } ?? textBoxStyle.fontSize
        let pdfFontSize = pdfAnnotationFontSize(forTextBoxFontSize: fontSize)
        let font = annotation.font ?? NSFont.systemFont(ofSize: pdfFontSize)
        let lineHeight = textBoxLineHeight(for: font)
        let horizontalInset = textBoxHorizontalInset(for: fontSize)
        let origin = textOrigin(fromAnnotationRect: annotation.bounds, fontSize: fontSize)
        let lines = text.components(separatedBy: .newlines)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let maxLineWidth = lines
            .map { ($0 as NSString).size(withAttributes: attributes).width }
            .max() ?? 0
        let contentWidth = max(maxLineWidth, fontSize)
        let contentHeight = lineHeight * CGFloat(max(lines.count, 1))
        let horizontalHitPadding: CGFloat = 4
        let topHitPadding = max(3, fontSize * 0.15)
        let bottomHitPadding: CGFloat = 1

        return CGRect(
            x: origin.x - horizontalInset - horizontalHitPadding,
            y: origin.y - contentHeight - bottomHitPadding,
            width: contentWidth + horizontalInset * 2 + horizontalHitPadding * 2,
            height: contentHeight + topHitPadding + bottomHitPadding
        )
    }

    private func refreshTextBoxAnnotation() {
        guard let textBox = activeTextBox else {
            return
        }

        textBox.annotation.bounds = textBox.rect
        textBox.annotation.font = NSFont.systemFont(ofSize: pdfAnnotationFontSize(forTextBoxFontSize: textBox.fontSize))
        textBox.annotation.fontColor = textBox.color
        refreshTextBoxHandles()
    }

    private func refreshTextBoxHandles() {
        guard var textBox = activeTextBox else {
            return
        }

        removeTextBoxHandles()

        let outline = PDFAnnotation(bounds: textBox.rect.insetBy(dx: -2, dy: -2), forType: .square, withProperties: nil)
        outline.color = NSColor.systemBlue.withAlphaComponent(0.72)
        outline.interiorColor = .clear
        let border = PDFBorder()
        border.lineWidth = 1
        border.style = .dashed
        outline.border = border
        textBox.page.addAnnotation(outline)
        textBox.handleAnnotations.append(outline)

        for corner in textBoxCornerPoints(for: textBox.rect) {
            let diameter: CGFloat = 3
            let handle = PDFAnnotation(
                bounds: CGRect(x: corner.x - diameter / 2, y: corner.y - diameter / 2, width: diameter, height: diameter),
                forType: .circle,
                withProperties: nil
            )
            handle.color = .clear
            handle.interiorColor = NSColor.systemBlue.withAlphaComponent(0.72)
            let handleBorder = PDFBorder()
            handleBorder.lineWidth = 0
            handle.border = handleBorder
            textBox.page.addAnnotation(handle)
            textBox.handleAnnotations.append(handle)
        }

        activeTextBox = textBox
    }

    private func removeTextBoxHandles() {
        guard var textBox = activeTextBox else {
            return
        }

        for annotation in textBox.handleAnnotations {
            textBox.page.removeAnnotation(annotation)
        }

        textBox.handleAnnotations = []
        activeTextBox = textBox
    }

    private func finishActiveTextBoxEditing() {
        removeTextBoxHandles()
        activeTextBox = nil
        activeTextBoxInteraction = nil
    }

    private func textBoxCornerPoints(for rect: CGRect) -> [CGPoint] {
        [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
    }

    private func textBoxHandleIndex(at point: CGPoint, in textBox: EditableTextBox) -> Int? {
        let points = textBoxCornerPoints(for: textBox.rect)
        return points.enumerated().first { _, corner in
            distance(from: point, to: corner) <= 7
        }?.offset
    }

    private func resizedRect(from rect: CGRect, moving handleIndex: Int, to point: CGPoint) -> CGRect {
        let opposite: CGPoint
        switch handleIndex {
        case 0:
            opposite = CGPoint(x: rect.maxX, y: rect.maxY)
        case 1:
            opposite = CGPoint(x: rect.minX, y: rect.maxY)
        case 2:
            opposite = CGPoint(x: rect.minX, y: rect.minY)
        default:
            opposite = CGPoint(x: rect.maxX, y: rect.minY)
        }

        let resized = normalizedRect(from: opposite, to: point)
        return CGRect(
            x: resized.minX,
            y: resized.minY,
            width: max(resized.width, 12),
            height: max(resized.height, 8)
        )
    }

    private func roundedTextBoxFontSize(_ fontSize: CGFloat) -> CGFloat {
        min(max((fontSize * 2).rounded() / 2, 4), 25)
    }

    private func handleGeometricMouseDown(with event: NSEvent) {
        switch selectedGeometricShape {
        case .rectangle:
            handleRectangleMouseDown(with: event)

        case .triangle:
            handleTriangleMouseDown(with: event)

        case .ellipse:
            handleEllipseMouseDown(with: event)

        case .arrow:
            handleArrowMouseDown(with: event)
        }
    }

    private func handleRectangleMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricEllipseEditing()
        finishActiveGeometricArrowEditing()

        if let rectangle = activeGeometricRectangle {
            if rectangle.page === drawingLocation.page {
                if let corner = rectangleCorner(at: drawingLocation.point, in: rectangle) {
                    activeGeometricInteraction = .resizing(corner: corner, originalRect: rectangle.rect)
                    return
                }

                if rectangle.rect.insetBy(dx: -6, dy: -6).contains(drawingLocation.point) {
                    activeGeometricInteraction = .moving(startPoint: drawingLocation.point, originalRect: rectangle.rect)
                    return
                }
            }

            finishActiveGeometricRectangleEditing()
            return
        }

        if let rectangle = editableRectangle(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricRectangle = rectangle
            refreshGeometricRectangleHandles()
            return
        }

        let rect = normalizedRect(from: drawingLocation.point, to: drawingLocation.point)
        let annotationID = newAnnotationID()
        let annotation = makeRectangleAnnotation(
            page: drawingLocation.page,
            rect: rect,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        drawingLocation.page.addAnnotation(annotation)

        let rectangle = EditableGeometricRectangle(
            page: drawingLocation.page,
            annotation: annotation,
            rect: rect,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID,
            handleAnnotations: []
        )
        activeGeometricRectangle = rectangle
        activeGeometricInteraction = .drawing(startPoint: drawingLocation.point)
        updateTrackedRectangle(rectangle)
        onDocumentModified?()
    }

    private func handleGeometricMouseDragged(with event: NSEvent) {
        switch selectedGeometricShape {
        case .rectangle:
            handleRectangleMouseDragged(with: event)

        case .triangle:
            handleTriangleMouseDragged(with: event)

        case .ellipse:
            handleEllipseMouseDragged(with: event)

        case .arrow:
            handleArrowMouseDragged(with: event)
        }
    }

    private func handleRectangleMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var rectangle = activeGeometricRectangle,
              drawingLocation.page === rectangle.page,
              let interaction = activeGeometricInteraction else {
            return
        }

        switch interaction {
        case .drawing(let startPoint):
            rectangle.rect = normalizedRect(from: startPoint, to: drawingLocation.point)

        case .resizing(let corner, let originalRect):
            rectangle.rect = resizedRect(from: originalRect, moving: corner, to: drawingLocation.point)

        case .moving(let startPoint, let originalRect):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            rectangle.rect = originalRect.offsetBy(dx: offset.width, dy: offset.height)
        }

        activeGeometricRectangle = rectangle
        refreshGeometricRectangle()
    }

    private func handleGeometricMouseUp(with event: NSEvent) {
        switch selectedGeometricShape {
        case .rectangle:
            handleRectangleMouseUp(with: event)

        case .triangle:
            handleTriangleMouseUp(with: event)

        case .ellipse:
            handleEllipseMouseUp(with: event)

        case .arrow:
            handleArrowMouseUp(with: event)
        }
    }

    private func handleRectangleMouseUp(with event: NSEvent) {
        handleGeometricMouseDragged(with: event)

        guard let interaction = activeGeometricInteraction,
              let rectangle = activeGeometricRectangle else {
            return
        }

        activeGeometricInteraction = nil

        switch interaction {
        case .drawing:
            if rectangle.rect.width < 3 || rectangle.rect.height < 3 {
                rectangle.page.removeAnnotation(rectangle.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(rectangle.annotation))
                activeGeometricRectangle = nil
                return
            }

            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: rectangle.page,
                annotation: rectangle.annotation,
                annotationID: rectangle.annotationID
            )]))
            refreshGeometricRectangleHandles()

        case .resizing(_, let originalRect), .moving(_, let originalRect):
            guard originalRect != rectangle.rect else {
                refreshGeometricRectangleHandles()
                return
            }

            annotationUndoStack.append(.changedGeometricRectangle(
                page: rectangle.page,
                annotation: rectangle.annotation,
                oldRect: originalRect,
                newRect: rectangle.rect
            ))
            refreshGeometricRectangleHandles()
        }

        onDocumentModified?()
    }

    private func handleTriangleMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricEllipseEditing()
        finishActiveGeometricArrowEditing()

        if let triangle = activeGeometricTriangle {
            if triangle.page === drawingLocation.page {
                if let vertexIndex = triangleVertexIndex(at: drawingLocation.point, in: triangle) {
                    activeTriangleInteraction = .resizing(vertexIndex: vertexIndex, originalPoints: triangle.points)
                    return
                }

                if pointIsInsideTriangle(drawingLocation.point, triangle.points) {
                    activeTriangleInteraction = .moving(startPoint: drawingLocation.point, originalPoints: triangle.points)
                    return
                }
            }

            finishActiveGeometricTriangleEditing()
            return
        }

        if let triangle = editableTriangle(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricTriangle = triangle
            refreshGeometricTriangleHandles()
            return
        }

        let points = initialEquilateralTrianglePoints(center: drawingLocation.point, vertex: drawingLocation.point)
        let annotationID = newAnnotationID()
        let annotation = makeTriangleAnnotation(
            page: drawingLocation.page,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        drawingLocation.page.addAnnotation(annotation)

        let triangle = EditableGeometricTriangle(
            page: drawingLocation.page,
            annotation: annotation,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID,
            handleAnnotations: []
        )
        activeGeometricTriangle = triangle
        activeTriangleInteraction = .drawing(center: drawingLocation.point)
        updateTrackedTriangle(triangle)
        onDocumentModified?()
    }

    private func handleTriangleMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var triangle = activeGeometricTriangle,
              drawingLocation.page === triangle.page,
              let interaction = activeTriangleInteraction else {
            return
        }

        switch interaction {
        case .drawing(let center):
            triangle.points = initialEquilateralTrianglePoints(center: center, vertex: drawingLocation.point)

        case .resizing(let vertexIndex, let originalPoints):
            guard originalPoints.indices.contains(vertexIndex) else {
                return
            }

            triangle.points = originalPoints
            triangle.points[vertexIndex] = drawingLocation.point

        case .moving(let startPoint, let originalPoints):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            triangle.points = originalPoints.map {
                CGPoint(x: $0.x + offset.width, y: $0.y + offset.height)
            }
        }

        activeGeometricTriangle = triangle
        refreshGeometricTriangle()
    }

    private func handleTriangleMouseUp(with event: NSEvent) {
        handleGeometricMouseDragged(with: event)

        guard let interaction = activeTriangleInteraction,
              let triangle = activeGeometricTriangle else {
            return
        }

        activeTriangleInteraction = nil

        switch interaction {
        case .drawing:
            if triangleArea(triangle.points) < 6 {
                triangle.page.removeAnnotation(triangle.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(triangle.annotation))
                activeGeometricTriangle = nil
                return
            }

            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: triangle.page,
                annotation: triangle.annotation,
                annotationID: triangle.annotationID
            )]))
            refreshGeometricTriangleHandles()

        case .resizing(_, let originalPoints), .moving(_, let originalPoints):
            guard originalPoints != triangle.points else {
                refreshGeometricTriangleHandles()
                return
            }

            annotationUndoStack.append(.changedGeometricTriangle(
                page: triangle.page,
                annotation: triangle.annotation,
                oldPoints: originalPoints,
                newPoints: triangle.points
            ))
            refreshGeometricTriangleHandles()
        }

        onDocumentModified?()
    }

    private func handleEllipseMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricArrowEditing()

        if let ellipse = activeGeometricEllipse {
            if ellipse.page === drawingLocation.page {
                if let handle = ellipseHandle(at: drawingLocation.point, in: ellipse) {
                    activeEllipseInteraction = .resizing(handle: handle, originalEllipse: ellipse.geometry)
                    return
                }

                if pointIsInsideEllipse(drawingLocation.point, ellipse.geometry) {
                    activeEllipseInteraction = .moving(startPoint: drawingLocation.point, originalEllipse: ellipse.geometry)
                    return
                }
            }

            finishActiveGeometricEllipseEditing()
            return
        }

        if let ellipse = editableEllipse(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricEllipse = ellipse
            refreshGeometricEllipseHandles()
            return
        }

        let geometry = GeometricEllipseGeometry(
            center: drawingLocation.point,
            radiusX: 1,
            radiusY: 1
        )
        let annotationID = newAnnotationID()
        let annotation = makeEllipseAnnotation(
            page: drawingLocation.page,
            geometry: geometry,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        drawingLocation.page.addAnnotation(annotation)

        let ellipse = EditableGeometricEllipse(
            page: drawingLocation.page,
            annotation: annotation,
            geometry: geometry,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID,
            handleAnnotations: []
        )
        activeGeometricEllipse = ellipse
        activeEllipseInteraction = .drawing(center: drawingLocation.point)
        updateTrackedEllipse(ellipse)
        onDocumentModified?()
    }

    private func handleEllipseMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var ellipse = activeGeometricEllipse,
              drawingLocation.page === ellipse.page,
              let interaction = activeEllipseInteraction else {
            return
        }

        switch interaction {
        case .drawing(let center):
            let radius = max(distance(from: center, to: drawingLocation.point), 1)
            ellipse.geometry = GeometricEllipseGeometry(
                center: center,
                radiusX: radius,
                radiusY: radius
            )

        case .resizing(let handle, let originalEllipse):
            ellipse.geometry = resizedEllipse(
                from: originalEllipse,
                moving: handle,
                to: drawingLocation.point
            )

        case .moving(let startPoint, let originalEllipse):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            ellipse.geometry = GeometricEllipseGeometry(
                center: CGPoint(
                    x: originalEllipse.center.x + offset.width,
                    y: originalEllipse.center.y + offset.height
                ),
                radiusX: originalEllipse.radiusX,
                radiusY: originalEllipse.radiusY
            )
        }

        activeGeometricEllipse = ellipse
        refreshGeometricEllipse()
    }

    private func handleEllipseMouseUp(with event: NSEvent) {
        handleGeometricMouseDragged(with: event)

        guard let interaction = activeEllipseInteraction,
              let ellipse = activeGeometricEllipse else {
            return
        }

        activeEllipseInteraction = nil

        switch interaction {
        case .drawing:
            if ellipse.geometry.radiusX < 3 || ellipse.geometry.radiusY < 3 {
                ellipse.page.removeAnnotation(ellipse.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(ellipse.annotation))
                activeGeometricEllipse = nil
                return
            }

            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: ellipse.page,
                annotation: ellipse.annotation,
                annotationID: ellipse.annotationID
            )]))
            refreshGeometricEllipseHandles()

        case .resizing(_, let originalEllipse), .moving(_, let originalEllipse):
            guard originalEllipse != ellipse.geometry else {
                refreshGeometricEllipseHandles()
                return
            }

            annotationUndoStack.append(.changedGeometricEllipse(
                page: ellipse.page,
                annotation: ellipse.annotation,
                oldGeometry: originalEllipse,
                newGeometry: ellipse.geometry
            ))
            refreshGeometricEllipseHandles()
        }

        onDocumentModified?()
    }

    private func handleArrowMouseDown(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        finishActiveGeometricRectangleEditing()
        finishActiveGeometricTriangleEditing()
        finishActiveGeometricEllipseEditing()

        if let arrow = activeGeometricArrow {
            if arrow.page === drawingLocation.page {
                if let endpoint = arrowEndpoint(at: drawingLocation.point, in: arrow) {
                    activeArrowInteraction = .resizing(endpoint: endpoint, originalPoints: arrow.points)
                    return
                }

                if pointIsNearArrow(drawingLocation.point, arrowPoints: arrow.points, lineWidth: arrow.lineWidth) {
                    activeArrowInteraction = .moving(startPoint: drawingLocation.point, originalPoints: arrow.points)
                    return
                }
            }

            finishActiveGeometricArrowEditing()
            return
        }

        if let arrow = editableArrow(at: drawingLocation.point, on: drawingLocation.page) {
            guard event.clickCount >= 2 else {
                return
            }

            activeGeometricArrow = arrow
            refreshGeometricArrowHandles()
            return
        }

        let points = GeometricArrowPoints(start: drawingLocation.point, end: drawingLocation.point)
        let annotationID = newAnnotationID()
        let annotation = makeArrowAnnotation(
            page: drawingLocation.page,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID
        )
        drawingLocation.page.addAnnotation(annotation)

        let arrow = EditableGeometricArrow(
            page: drawingLocation.page,
            annotation: annotation,
            points: points,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            annotationID: annotationID,
            handleAnnotations: []
        )
        activeGeometricArrow = arrow
        activeArrowInteraction = .drawing(startPoint: drawingLocation.point)
        updateTrackedArrow(arrow)
        onDocumentModified?()
    }

    private func handleArrowMouseDragged(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              var arrow = activeGeometricArrow,
              drawingLocation.page === arrow.page,
              let interaction = activeArrowInteraction else {
            return
        }

        switch interaction {
        case .drawing(let startPoint):
            arrow.points = GeometricArrowPoints(start: startPoint, end: drawingLocation.point)

        case .resizing(let endpoint, let originalPoints):
            switch endpoint {
            case .start:
                arrow.points = GeometricArrowPoints(start: drawingLocation.point, end: originalPoints.end)

            case .end:
                arrow.points = GeometricArrowPoints(start: originalPoints.start, end: drawingLocation.point)
            }

        case .moving(let startPoint, let originalPoints):
            let offset = CGSize(
                width: drawingLocation.point.x - startPoint.x,
                height: drawingLocation.point.y - startPoint.y
            )
            arrow.points = GeometricArrowPoints(
                start: CGPoint(
                    x: originalPoints.start.x + offset.width,
                    y: originalPoints.start.y + offset.height
                ),
                end: CGPoint(
                    x: originalPoints.end.x + offset.width,
                    y: originalPoints.end.y + offset.height
                )
            )
        }

        activeGeometricArrow = arrow
        refreshGeometricArrow()
    }

    private func handleArrowMouseUp(with event: NSEvent) {
        handleGeometricMouseDragged(with: event)

        guard let interaction = activeArrowInteraction,
              let arrow = activeGeometricArrow else {
            return
        }

        activeArrowInteraction = nil

        switch interaction {
        case .drawing:
            if distance(from: arrow.points.start, to: arrow.points.end) < 3 {
                arrow.page.removeAnnotation(arrow.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(arrow.annotation))
                activeGeometricArrow = nil
                return
            }

            annotationUndoStack.append(.addedAnnotations([PDFAnnotationUndoItem(
                page: arrow.page,
                annotation: arrow.annotation,
                annotationID: arrow.annotationID
            )]))
            refreshGeometricArrowHandles()

        case .resizing(_, let originalPoints), .moving(_, let originalPoints):
            guard originalPoints != arrow.points else {
                refreshGeometricArrowHandles()
                return
            }

            annotationUndoStack.append(.changedGeometricArrow(
                page: arrow.page,
                annotation: arrow.annotation,
                oldPoints: originalPoints,
                newPoints: arrow.points
            ))
            refreshGeometricArrowHandles()
        }

        onDocumentModified?()
    }

    private func continuePenDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              drawingLocation.page === activePenPage else {
            return
        }

        if hasStandardizedActivePenShape {
            return
        }

        if hasStraightenedActivePenPath {
            activePenPoints[activePenPoints.count - 1] = drawingLocation.point
        } else {
            activePenPoints.append(drawingLocation.point)
            scheduleActivePenPauseAction()
        }

        refreshActivePenAnnotation()
    }

    private func finishPenDrawing() {
        cancelPenStraightening()

        if let activePenPage = activePenPage,
           let activePenAnnotation = activePenAnnotation {
            let style = activePenStyle ?? activeInkStyle
            trackedInkStrokes[ObjectIdentifier(activePenAnnotation)] = TrackedInkStroke(
                page: activePenPage,
                annotation: activePenAnnotation,
                points: activePenPoints,
                color: style.color,
                lineWidth: style.lineWidth
            )
            annotationUndoStack.append(
                .addedAnnotations([PDFAnnotationUndoItem(
                    page: activePenPage,
                    annotation: activePenAnnotation
                )])
            )
        }
        activePenAnnotation = nil
        activePenPage = nil
        activePenStyle = nil
        activePenPoints = []
        hasStraightenedActivePenPath = false
        hasStandardizedActivePenShape = false
    }

    private func standardizeActivePenShapeIfNeeded() {
        guard selectedAnnotationTool == .pen,
              penMode == .geometricShape,
              !hasStraightenedActivePenPath,
              !hasStandardizedActivePenShape,
              activePenAnnotation != nil,
              let standardizedPoints = standardizedShapePoints(from: activePenPoints) else {
            return
        }

        activePenPoints = standardizedPoints
        hasStandardizedActivePenShape = true
        refreshActivePenAnnotation()
    }

    private func standardizedShapePoints(from points: [CGPoint]) -> [CGPoint]? {
        let cleanedPoints = cleanedShapePoints(points)

        guard cleanedPoints.count >= 12,
              let firstPoint = cleanedPoints.first,
              let lastPoint = cleanedPoints.last else {
            return nil
        }

        let bounds = boundingRect(for: cleanedPoints)
        let minDimension = min(bounds.width, bounds.height)

        guard bounds.width >= 14,
              bounds.height >= 14,
              distance(from: firstPoint, to: lastPoint) <= 10,
              pathLength(of: cleanedPoints) >= (bounds.width + bounds.height) * 1.35 else {
            return nil
        }

        let simplifiedPoints = simplifiedClosedShapePoints(
            cleanedPoints,
            epsilon: max(7, minDimension * 0.12)
        )

        if simplifiedPoints.count == 3 {
            return closedPoints(simplifiedPoints)
        }

        if simplifiedPoints.count <= 5,
           resemblesRectangle(corners: simplifiedPoints, bounds: bounds) {
            return rectanglePoints(for: bounds)
        }

        if simplifiedPoints.count >= 5 {
            return ellipsePoints(in: bounds)
        }

        return nil
    }

    private func cleanedShapePoints(_ points: [CGPoint]) -> [CGPoint] {
        points.reduce(into: []) { result, point in
            guard let previousPoint = result.last else {
                result.append(point)
                return
            }

            if distance(from: previousPoint, to: point) >= 1 {
                result.append(point)
            }
        }
    }

    private func boundingRect(for points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        let minX = xs.min() ?? 0
        let maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0
        let maxY = ys.max() ?? 0

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func pathLength(of points: [CGPoint]) -> CGFloat {
        guard points.count >= 2 else {
            return 0
        }

        return (0..<(points.count - 1)).reduce(CGFloat(0)) { length, index in
            length + distance(from: points[index], to: points[index + 1])
        }
    }

    private func simplifiedClosedShapePoints(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard let firstPoint = points.first else {
            return []
        }

        var closedPoints = points
        closedPoints.append(firstPoint)
        var simplifiedPoints = simplifyPolyline(closedPoints, epsilon: epsilon)

        if let first = simplifiedPoints.first,
           let last = simplifiedPoints.last,
           distance(from: first, to: last) <= epsilon {
            simplifiedPoints.removeLast()
        }

        return simplifiedPoints
    }

    private func simplifyPolyline(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard points.count > 2,
              let firstPoint = points.first,
              let lastPoint = points.last else {
            return points
        }

        var farthestIndex = 0
        var farthestDistance: CGFloat = 0

        for index in 1..<(points.count - 1) {
            let pointDistance = distance(
                from: points[index],
                toSegmentStart: firstPoint,
                end: lastPoint
            )

            if pointDistance > farthestDistance {
                farthestDistance = pointDistance
                farthestIndex = index
            }
        }

        guard farthestDistance > epsilon else {
            return [firstPoint, lastPoint]
        }

        let left = simplifyPolyline(Array(points[0...farthestIndex]), epsilon: epsilon)
        let right = simplifyPolyline(Array(points[farthestIndex..<points.count]), epsilon: epsilon)

        return Array(left.dropLast()) + right
    }

    private func resemblesRectangle(corners: [CGPoint], bounds: CGRect) -> Bool {
        let expectedCorners = [
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.maxY),
            CGPoint(x: bounds.minX, y: bounds.maxY)
        ]
        let tolerance = max(10, min(bounds.width, bounds.height) * 0.28)

        return corners.allSatisfy { corner in
            expectedCorners.contains { expectedCorner in
                distance(from: corner, to: expectedCorner) <= tolerance
            }
        }
    }

    private func rectanglePoints(for bounds: CGRect) -> [CGPoint] {
        closedPoints([
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.maxY),
            CGPoint(x: bounds.minX, y: bounds.maxY)
        ])
    }

    private func ellipsePoints(in bounds: CGRect) -> [CGPoint] {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radiusX = bounds.width / 2
        let radiusY = bounds.height / 2
        let segmentCount = 48
        let points = (0..<segmentCount).map { index in
            let angle = CGFloat(index) / CGFloat(segmentCount) * 2 * CGFloat.pi

            return CGPoint(
                x: center.x + cos(angle) * radiusX,
                y: center.y + sin(angle) * radiusY
            )
        }

        return closedPoints(points)
    }

    private func closedPoints(_ points: [CGPoint]) -> [CGPoint] {
        guard let firstPoint = points.first else {
            return points
        }

        return points + [firstPoint]
    }

    private func makeRectangleAnnotation(
        page: PDFPage,
        rect: CGRect,
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let annotation = makeInkAnnotation(
            page: page,
            points: rectanglePoints(for: rect),
            color: color,
            lineWidth: lineWidth
        )
        annotation.contents = serializedInkStroke(points: rectanglePoints(for: rect), lineWidth: lineWidth, annotationID: annotationID)
        return annotation
    }

    private func rectangleCorners(for rect: CGRect) -> [GeometricRectangleCorner: CGPoint] {
        [
            .topLeft: CGPoint(x: rect.minX, y: rect.maxY),
            .topRight: CGPoint(x: rect.maxX, y: rect.maxY),
            .bottomRight: CGPoint(x: rect.maxX, y: rect.minY),
            .bottomLeft: CGPoint(x: rect.minX, y: rect.minY)
        ]
    }

    private func rectangleCorner(at point: CGPoint, in rectangle: EditableGeometricRectangle) -> GeometricRectangleCorner? {
        let radius = max(6, rectangle.lineWidth * 2)

        return rectangleCorners(for: rectangle.rect).first { _, cornerPoint in
            distance(from: point, to: cornerPoint) <= radius
        }?.key
    }

    private func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    private func resizedRect(
        from rect: CGRect,
        moving corner: GeometricRectangleCorner,
        to point: CGPoint
    ) -> CGRect {
        let oppositePoint: CGPoint

        switch corner {
        case .topLeft:
            oppositePoint = CGPoint(x: rect.maxX, y: rect.minY)

        case .topRight:
            oppositePoint = CGPoint(x: rect.minX, y: rect.minY)

        case .bottomRight:
            oppositePoint = CGPoint(x: rect.minX, y: rect.maxY)

        case .bottomLeft:
            oppositePoint = CGPoint(x: rect.maxX, y: rect.maxY)
        }

        return normalizedRect(from: oppositePoint, to: point)
    }

    private func refreshGeometricRectangle() {
        guard var rectangle = activeGeometricRectangle else {
            return
        }

        rectangle.page.removeAnnotation(rectangle.annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(rectangle.annotation))

        let annotation = makeRectangleAnnotation(
            page: rectangle.page,
            rect: rectangle.rect,
            color: rectangle.color,
            lineWidth: rectangle.lineWidth,
            annotationID: rectangle.annotationID
        )
        rectangle.page.addAnnotation(annotation)
        rectangle.annotation = annotation

        updateTrackedRectangle(rectangle)
        activeGeometricRectangle = rectangle

        if case .drawing = activeGeometricInteraction {
            removeGeometricRectangleHandles(from: rectangle)
        } else {
            refreshGeometricRectangleHandles()
        }
    }

    private func refreshGeometricRectangleHandles() {
        guard var rectangle = activeGeometricRectangle else {
            return
        }

        removeGeometricRectangleHandles(from: rectangle)

        let handleDiameter = max(5, rectangle.lineWidth * 1.2)
        rectangle.handleAnnotations = rectangleCorners(for: rectangle.rect).values.map { point in
            let handleRect = CGRect(
                x: point.x - handleDiameter / 2,
                y: point.y - handleDiameter / 2,
                width: handleDiameter,
                height: handleDiameter
            )
            let annotation = PDFAnnotation(
                bounds: handleRect,
                forType: .circle,
                withProperties: nil
            )
            annotation.color = rectangle.color
            annotation.interiorColor = rectangle.color
            rectangle.page.addAnnotation(annotation)
            return annotation
        }

        activeGeometricRectangle = rectangle
    }

    private func removeGeometricRectangleHandles(from rectangle: EditableGeometricRectangle) {
        for handleAnnotation in rectangle.handleAnnotations {
            rectangle.page.removeAnnotation(handleAnnotation)
        }
    }

    private func finishActiveGeometricRectangleEditing() {
        guard let rectangle = activeGeometricRectangle else {
            return
        }

        removeGeometricRectangleHandles(from: rectangle)
        activeGeometricRectangle = nil
        activeGeometricInteraction = nil
    }

    private func updateTrackedRectangle(_ rectangle: EditableGeometricRectangle) {
        trackedInkStrokes[ObjectIdentifier(rectangle.annotation)] = TrackedInkStroke(
            page: rectangle.page,
            annotation: rectangle.annotation,
            points: rectanglePoints(for: rectangle.rect),
            color: rectangle.color,
            lineWidth: rectangle.lineWidth
        )
    }

    private func editableRectangle(at point: CGPoint, on page: PDFPage) -> EditableGeometricRectangle? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(annotation.contents ?? ""),
                  isSerializedRectangle(points: parsed.points),
                  pointIsNearRectangleBorder(point, rect: boundingRect(for: parsed.points), lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricRectangle(
                page: page,
                annotation: annotation,
                rect: boundingRect(for: parsed.points),
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID(),
                handleAnnotations: []
            )
        }

        return nil
    }

    private func isSerializedRectangle(points: [CGPoint]) -> Bool {
        guard points.count == 5,
              let firstPoint = points.first,
              let lastPoint = points.last,
              distance(from: firstPoint, to: lastPoint) <= 0.01 else {
            return false
        }

        let rect = boundingRect(for: points)
        let expected = rectanglePoints(for: rect)

        return zip(points, expected).allSatisfy { point, expectedPoint in
            distance(from: point, to: expectedPoint) <= 0.01
        }
    }

    private func pointIsNearRectangleBorder(_ point: CGPoint, rect: CGRect, lineWidth: CGFloat) -> Bool {
        let tolerance = max(5, lineWidth * 2.5)
        let outerRect = rect.insetBy(dx: -tolerance, dy: -tolerance)
        let innerRect = rect.insetBy(dx: tolerance, dy: tolerance)

        guard outerRect.contains(point) else {
            return false
        }

        if innerRect.width <= 0 || innerRect.height <= 0 {
            return true
        }

        return !innerRect.contains(point)
    }

    private func initialEquilateralTrianglePoints(center: CGPoint, vertex: CGPoint) -> [CGPoint] {
        let radius = max(distance(from: center, to: vertex), 1)
        let tipDirection: CGFloat = vertex.y < center.y ? 1 : -1
        let tip = CGPoint(x: center.x, y: center.y + tipDirection * radius)
        let sideOffsetX = sqrt(CGFloat(3)) * radius / 2
        let sideY = center.y - tipDirection * radius / 2

        return [
            tip,
            CGPoint(x: center.x + sideOffsetX, y: sideY),
            CGPoint(x: center.x - sideOffsetX, y: sideY)
        ]
    }

    private func makeTriangleAnnotation(
        page: PDFPage,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let annotation = makeInkAnnotation(
            page: page,
            points: closedPoints(points),
            color: color,
            lineWidth: lineWidth
        )
        annotation.contents = serializedInkStroke(points: closedPoints(points), lineWidth: lineWidth, annotationID: annotationID)
        return annotation
    }

    private func triangleVertexIndex(at point: CGPoint, in triangle: EditableGeometricTriangle) -> Int? {
        let radius = max(6, triangle.lineWidth * 2)

        return triangle.points.indices.first { index in
            distance(from: point, to: triangle.points[index]) <= radius
        }
    }

    private func refreshGeometricTriangle() {
        guard var triangle = activeGeometricTriangle else {
            return
        }

        triangle.page.removeAnnotation(triangle.annotation)
        let annotation = makeTriangleAnnotation(
            page: triangle.page,
            points: triangle.points,
            color: triangle.color,
            lineWidth: triangle.lineWidth,
            annotationID: triangle.annotationID
        )
        triangle.page.addAnnotation(annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(triangle.annotation))
        triangle.annotation = annotation

        updateTrackedTriangle(triangle)
        activeGeometricTriangle = triangle

        if case .drawing = activeTriangleInteraction {
            removeGeometricTriangleHandles(from: triangle)
        } else {
            refreshGeometricTriangleHandles()
        }
    }

    private func refreshGeometricTriangleHandles() {
        guard var triangle = activeGeometricTriangle else {
            return
        }

        removeGeometricTriangleHandles(from: triangle)

        let handleDiameter = max(5, triangle.lineWidth * 1.2)
        triangle.handleAnnotations = triangle.points.map { point in
            let handleRect = CGRect(
                x: point.x - handleDiameter / 2,
                y: point.y - handleDiameter / 2,
                width: handleDiameter,
                height: handleDiameter
            )
            let annotation = PDFAnnotation(
                bounds: handleRect,
                forType: .circle,
                withProperties: nil
            )
            annotation.color = triangle.color
            annotation.interiorColor = triangle.color
            triangle.page.addAnnotation(annotation)
            return annotation
        }

        activeGeometricTriangle = triangle
    }

    private func removeGeometricTriangleHandles(from triangle: EditableGeometricTriangle) {
        for handleAnnotation in triangle.handleAnnotations {
            triangle.page.removeAnnotation(handleAnnotation)
        }
    }

    private func finishActiveGeometricTriangleEditing() {
        guard let triangle = activeGeometricTriangle else {
            return
        }

        removeGeometricTriangleHandles(from: triangle)
        activeGeometricTriangle = nil
        activeTriangleInteraction = nil
    }

    private func updateTrackedTriangle(_ triangle: EditableGeometricTriangle) {
        trackedInkStrokes[ObjectIdentifier(triangle.annotation)] = TrackedInkStroke(
            page: triangle.page,
            annotation: triangle.annotation,
            points: closedPoints(triangle.points),
            color: triangle.color,
            lineWidth: triangle.lineWidth
        )
    }

    private func editableTriangle(at point: CGPoint, on page: PDFPage) -> EditableGeometricTriangle? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(annotation.contents ?? ""),
                  isSerializedTriangle(points: parsed.points),
                  pointIsNearTriangleBorder(point, points: Array(parsed.points.prefix(3)), lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricTriangle(
                page: page,
                annotation: annotation,
                points: Array(parsed.points.prefix(3)),
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID(),
                handleAnnotations: []
            )
        }

        return nil
    }

    private func isSerializedTriangle(points: [CGPoint]) -> Bool {
        guard points.count == 4,
              let firstPoint = points.first,
              let lastPoint = points.last else {
            return false
        }

        return distance(from: firstPoint, to: lastPoint) <= 0.01
    }

    private func pointIsNearTriangleBorder(_ point: CGPoint, points: [CGPoint], lineWidth: CGFloat) -> Bool {
        guard points.count == 3 else {
            return false
        }

        let tolerance = max(5, lineWidth * 2.5)
        let closed = closedPoints(points)

        return (0..<3).contains { index in
            distance(from: point, toSegmentStart: closed[index], end: closed[index + 1]) <= tolerance
        }
    }

    private func annotationMatchingSerializedPoints(on page: PDFPage, expectedPoints: [CGPoint]) -> PDFAnnotation? {
        page.annotations.reversed().first { annotation in
            guard let parsed = parseSerializedInkStroke(annotation.contents ?? ""),
                  parsed.points.count == expectedPoints.count else {
                return false
            }

            return zip(parsed.points, expectedPoints).allSatisfy { point, expectedPoint in
                distance(from: point, to: expectedPoint) <= 0.1
            }
        }
    }

    private func pointIsInsideTriangle(_ point: CGPoint, _ points: [CGPoint]) -> Bool {
        guard points.count == 3 else {
            return false
        }

        let area = triangleArea(points)
        let area1 = triangleArea([point, points[1], points[2]])
        let area2 = triangleArea([points[0], point, points[2]])
        let area3 = triangleArea([points[0], points[1], point])

        return abs(area - (area1 + area2 + area3)) <= max(1, area * 0.02)
    }

    private func triangleArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count == 3 else {
            return 0
        }

        return abs(
            points[0].x * (points[1].y - points[2].y) +
            points[1].x * (points[2].y - points[0].y) +
            points[2].x * (points[0].y - points[1].y)
        ) / 2
    }

    private func ellipsePoints(for geometry: GeometricEllipseGeometry) -> [CGPoint] {
        let segmentCount = 64
        let points = (0..<segmentCount).map { index in
            let angle = CGFloat(index) / CGFloat(segmentCount) * 2 * CGFloat.pi

            return CGPoint(
                x: geometry.center.x + cos(angle) * geometry.radiusX,
                y: geometry.center.y + sin(angle) * geometry.radiusY
            )
        }

        return closedPoints(points)
    }

    private func makeEllipseAnnotation(
        page: PDFPage,
        geometry: GeometricEllipseGeometry,
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let points = ellipsePoints(for: geometry)
        let annotation = makeInkAnnotation(
            page: page,
            points: points,
            color: color,
            lineWidth: lineWidth
        )
        annotation.contents = serializedInkStroke(points: points, lineWidth: lineWidth, annotationID: annotationID)
        return annotation
    }

    private func ellipseHandles(for geometry: GeometricEllipseGeometry) -> [GeometricEllipseHandle: CGPoint] {
        [
            .left: CGPoint(x: geometry.center.x - geometry.radiusX, y: geometry.center.y),
            .right: CGPoint(x: geometry.center.x + geometry.radiusX, y: geometry.center.y),
            .top: CGPoint(x: geometry.center.x, y: geometry.center.y + geometry.radiusY),
            .bottom: CGPoint(x: geometry.center.x, y: geometry.center.y - geometry.radiusY)
        ]
    }

    private func ellipseHandle(at point: CGPoint, in ellipse: EditableGeometricEllipse) -> GeometricEllipseHandle? {
        let radius = max(6, ellipse.lineWidth * 2)

        return ellipseHandles(for: ellipse.geometry).first { _, handlePoint in
            distance(from: point, to: handlePoint) <= radius
        }?.key
    }

    private func resizedEllipse(
        from geometry: GeometricEllipseGeometry,
        moving handle: GeometricEllipseHandle,
        to point: CGPoint
    ) -> GeometricEllipseGeometry {
        switch handle {
        case .left, .right:
            return GeometricEllipseGeometry(
                center: geometry.center,
                radiusX: max(abs(point.x - geometry.center.x), 1),
                radiusY: geometry.radiusY
            )

        case .top, .bottom:
            return GeometricEllipseGeometry(
                center: geometry.center,
                radiusX: geometry.radiusX,
                radiusY: max(abs(point.y - geometry.center.y), 1)
            )
        }
    }

    private func refreshGeometricEllipse() {
        guard var ellipse = activeGeometricEllipse else {
            return
        }

        ellipse.page.removeAnnotation(ellipse.annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(ellipse.annotation))

        let annotation = makeEllipseAnnotation(
            page: ellipse.page,
            geometry: ellipse.geometry,
            color: ellipse.color,
            lineWidth: ellipse.lineWidth,
            annotationID: ellipse.annotationID
        )
        ellipse.page.addAnnotation(annotation)
        ellipse.annotation = annotation

        updateTrackedEllipse(ellipse)
        activeGeometricEllipse = ellipse

        if case .drawing = activeEllipseInteraction {
            removeGeometricEllipseHandles(from: ellipse)
        } else {
            refreshGeometricEllipseHandles()
        }
    }

    private func refreshGeometricEllipseHandles() {
        guard var ellipse = activeGeometricEllipse else {
            return
        }

        removeGeometricEllipseHandles(from: ellipse)

        let handleDiameter = max(5, ellipse.lineWidth * 1.2)
        ellipse.handleAnnotations = ellipseHandles(for: ellipse.geometry).values.map { point in
            let handleRect = CGRect(
                x: point.x - handleDiameter / 2,
                y: point.y - handleDiameter / 2,
                width: handleDiameter,
                height: handleDiameter
            )
            let annotation = PDFAnnotation(
                bounds: handleRect,
                forType: .circle,
                withProperties: nil
            )
            annotation.color = ellipse.color
            annotation.interiorColor = ellipse.color
            ellipse.page.addAnnotation(annotation)
            return annotation
        }

        activeGeometricEllipse = ellipse
    }

    private func removeGeometricEllipseHandles(from ellipse: EditableGeometricEllipse) {
        for handleAnnotation in ellipse.handleAnnotations {
            ellipse.page.removeAnnotation(handleAnnotation)
        }
    }

    private func finishActiveGeometricEllipseEditing() {
        guard let ellipse = activeGeometricEllipse else {
            return
        }

        removeGeometricEllipseHandles(from: ellipse)
        activeGeometricEllipse = nil
        activeEllipseInteraction = nil
    }

    private func updateTrackedEllipse(_ ellipse: EditableGeometricEllipse) {
        trackedInkStrokes[ObjectIdentifier(ellipse.annotation)] = TrackedInkStroke(
            page: ellipse.page,
            annotation: ellipse.annotation,
            points: ellipsePoints(for: ellipse.geometry),
            color: ellipse.color,
            lineWidth: ellipse.lineWidth
        )
    }

    private func editableEllipse(at point: CGPoint, on page: PDFPage) -> EditableGeometricEllipse? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(annotation.contents ?? ""),
                  let geometry = ellipseGeometry(fromSerializedPoints: parsed.points),
                  pointIsNearEllipseBorder(point, geometry: geometry, lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricEllipse(
                page: page,
                annotation: annotation,
                geometry: geometry,
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID(),
                handleAnnotations: []
            )
        }

        return nil
    }

    private func ellipseGeometry(fromSerializedPoints points: [CGPoint]) -> GeometricEllipseGeometry? {
        guard points.count == 65,
              let firstPoint = points.first,
              let lastPoint = points.last,
              distance(from: firstPoint, to: lastPoint) <= 0.01 else {
            return nil
        }

        let bounds = boundingRect(for: points)

        guard bounds.width > 0, bounds.height > 0 else {
            return nil
        }

        return GeometricEllipseGeometry(
            center: CGPoint(x: bounds.midX, y: bounds.midY),
            radiusX: bounds.width / 2,
            radiusY: bounds.height / 2
        )
    }

    private func pointIsNearEllipseBorder(
        _ point: CGPoint,
        geometry: GeometricEllipseGeometry,
        lineWidth: CGFloat
    ) -> Bool {
        let tolerance = max(5, lineWidth * 2.5)
        let points = ellipsePoints(for: geometry)

        return (0..<(points.count - 1)).contains { index in
            distance(from: point, toSegmentStart: points[index], end: points[index + 1]) <= tolerance
        }
    }

    private func pointIsInsideEllipse(_ point: CGPoint, _ geometry: GeometricEllipseGeometry) -> Bool {
        guard geometry.radiusX > 0, geometry.radiusY > 0 else {
            return false
        }

        let normalizedX = (point.x - geometry.center.x) / geometry.radiusX
        let normalizedY = (point.y - geometry.center.y) / geometry.radiusY
        return normalizedX * normalizedX + normalizedY * normalizedY <= 1
    }

    private func arrowPathPoints(for points: GeometricArrowPoints, lineWidth: CGFloat) -> [CGPoint] {
        let length = distance(from: points.start, to: points.end)

        guard length > 0 else {
            return [points.start, points.end]
        }

        let angle = atan2(points.end.y - points.start.y, points.end.x - points.start.x)
        let wingLength = max(7, lineWidth * 3.5)
        let wingAngle = CGFloat.pi / 6
        let leftWing = CGPoint(
            x: points.end.x - cos(angle - wingAngle) * wingLength,
            y: points.end.y - sin(angle - wingAngle) * wingLength
        )
        let rightWing = CGPoint(
            x: points.end.x - cos(angle + wingAngle) * wingLength,
            y: points.end.y - sin(angle + wingAngle) * wingLength
        )

        return [
            points.start,
            points.end,
            leftWing,
            points.end,
            rightWing
        ]
    }

    private func makeArrowAnnotation(
        page: PDFPage,
        points: GeometricArrowPoints,
        color: NSColor,
        lineWidth: CGFloat,
        annotationID: String
    ) -> PDFAnnotation {
        let pathPoints = arrowPathPoints(for: points, lineWidth: lineWidth)
        let annotation = makeInkAnnotation(
            page: page,
            points: pathPoints,
            color: color,
            lineWidth: lineWidth
        )
        annotation.contents = serializedInkStroke(points: pathPoints, lineWidth: lineWidth, annotationID: annotationID)
        return annotation
    }

    private func arrowPoints(fromSerializedPoints points: [CGPoint]) -> GeometricArrowPoints? {
        guard points.count == 5,
              distance(from: points[1], to: points[3]) <= 0.01 else {
            return nil
        }

        return GeometricArrowPoints(start: points[0], end: points[1])
    }

    private func arrowEndpoint(at point: CGPoint, in arrow: EditableGeometricArrow) -> GeometricArrowEndpoint? {
        let radius = max(6, arrow.lineWidth * 2)

        if distance(from: point, to: arrow.points.start) <= radius {
            return .start
        }

        if distance(from: point, to: arrow.points.end) <= radius {
            return .end
        }

        return nil
    }

    private func pointIsNearArrow(_ point: CGPoint, arrowPoints: GeometricArrowPoints, lineWidth: CGFloat) -> Bool {
        let tolerance = max(5, lineWidth * 2.5)
        return distance(from: point, toSegmentStart: arrowPoints.start, end: arrowPoints.end) <= tolerance
    }

    private func refreshGeometricArrow() {
        guard var arrow = activeGeometricArrow else {
            return
        }

        arrow.page.removeAnnotation(arrow.annotation)
        trackedInkStrokes.removeValue(forKey: ObjectIdentifier(arrow.annotation))

        let annotation = makeArrowAnnotation(
            page: arrow.page,
            points: arrow.points,
            color: arrow.color,
            lineWidth: arrow.lineWidth,
            annotationID: arrow.annotationID
        )
        arrow.page.addAnnotation(annotation)
        arrow.annotation = annotation

        updateTrackedArrow(arrow)
        activeGeometricArrow = arrow

        if case .drawing = activeArrowInteraction {
            removeGeometricArrowHandles(from: arrow)
        } else {
            refreshGeometricArrowHandles()
        }
    }

    private func refreshGeometricArrowHandles() {
        guard var arrow = activeGeometricArrow else {
            return
        }

        removeGeometricArrowHandles(from: arrow)

        let handleDiameter = max(5, arrow.lineWidth * 1.2)
        arrow.handleAnnotations = [arrow.points.start, arrow.points.end].map { point in
            let handleRect = CGRect(
                x: point.x - handleDiameter / 2,
                y: point.y - handleDiameter / 2,
                width: handleDiameter,
                height: handleDiameter
            )
            let annotation = PDFAnnotation(
                bounds: handleRect,
                forType: .circle,
                withProperties: nil
            )
            annotation.color = arrow.color
            annotation.interiorColor = arrow.color
            arrow.page.addAnnotation(annotation)
            return annotation
        }

        activeGeometricArrow = arrow
    }

    private func removeGeometricArrowHandles(from arrow: EditableGeometricArrow) {
        for handleAnnotation in arrow.handleAnnotations {
            arrow.page.removeAnnotation(handleAnnotation)
        }
    }

    private func finishActiveGeometricArrowEditing() {
        guard let arrow = activeGeometricArrow else {
            return
        }

        removeGeometricArrowHandles(from: arrow)
        activeGeometricArrow = nil
        activeArrowInteraction = nil
    }

    private func updateTrackedArrow(_ arrow: EditableGeometricArrow) {
        trackedInkStrokes[ObjectIdentifier(arrow.annotation)] = TrackedInkStroke(
            page: arrow.page,
            annotation: arrow.annotation,
            points: arrowPathPoints(for: arrow.points, lineWidth: arrow.lineWidth),
            color: arrow.color,
            lineWidth: arrow.lineWidth
        )
    }

    private func editableArrow(at point: CGPoint, on page: PDFPage) -> EditableGeometricArrow? {
        for annotation in page.annotations.reversed() {
            guard let parsed = parseSerializedInkStroke(annotation.contents ?? ""),
                  let arrowPoints = arrowPoints(fromSerializedPoints: parsed.points),
                  pointIsNearArrow(point, arrowPoints: arrowPoints, lineWidth: parsed.lineWidth) else {
                continue
            }

            return EditableGeometricArrow(
                page: page,
                annotation: annotation,
                points: arrowPoints,
                color: annotation.color,
                lineWidth: parsed.lineWidth,
                annotationID: parsed.annotationID ?? annotationID(for: annotation) ?? newAnnotationID(),
                handleAnnotations: []
            )
        }

        return nil
    }

    private func startUnderlineDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        clearSelection()
        activeUnderlineDrag = (
            page: drawingLocation.page,
            start: drawingLocation.point,
            style: activeInkStyle,
            tool: selectedAnnotationTool
        )
        refreshUnderlinePreview(to: drawingLocation.point)
    }

    private func updateUnderlineDrawing(with event: NSEvent) {
        guard let activeUnderlineDrag,
              let drawingLocation = drawingLocation(for: event),
              drawingLocation.page === activeUnderlineDrag.page else {
            return
        }

        refreshUnderlinePreview(to: drawingLocation.point)
    }

    private func finishUnderlineDrawing(with event: NSEvent) {
        guard let activeUnderlineDrag else {
            return
        }

        let endPoint = drawingLocation(for: event)?.point ?? activeUnderlineDrag.start
        let selection = underlineSelection(from: activeUnderlineDrag.start, to: endPoint, on: activeUnderlineDrag.page)
        removeUnderlinePreviewAnnotations()
        self.activeUnderlineDrag = nil
        clearSelection()

        guard let selection else {
            return
        }

        let addedItems = addUnderlineAnnotations(
            for: selection,
            style: activeUnderlineDrag.style,
            tool: activeUnderlineDrag.tool,
            tracksAnnotations: true
        )

        guard !addedItems.isEmpty else {
            return
        }

        annotationUndoStack.append(.addedAnnotations(addedItems))
        onDocumentModified?()
    }

    private func cancelUnderlineDrawing() {
        activeUnderlineDrag = nil
        removeUnderlinePreviewAnnotations()
        clearSelection()
    }

    private func refreshUnderlinePreview(to point: CGPoint) {
        guard let activeUnderlineDrag else {
            return
        }

        removeUnderlinePreviewAnnotations()

        guard let selection = underlineSelection(from: activeUnderlineDrag.start, to: point, on: activeUnderlineDrag.page) else {
            clearSelection()
            return
        }

        let previewItems = addUnderlineAnnotations(
            for: selection,
            style: activeUnderlineDrag.style,
            tool: activeUnderlineDrag.tool,
            tracksAnnotations: false
        )
        activeUnderlinePreviewAnnotations = previewItems.map { item in
            (page: item.page, annotation: item.annotation)
        }
        clearSelection()
    }

    private func removeUnderlinePreviewAnnotations() {
        for item in activeUnderlinePreviewAnnotations {
            item.page.removeAnnotation(item.annotation)
        }

        activeUnderlinePreviewAnnotations = []
    }

    private func underlineSelection(from start: CGPoint, to end: CGPoint, on page: PDFPage) -> PDFSelection? {
        guard distance(from: start, to: end) > 1 else {
            return nil
        }

        return page.selection(from: start, to: end)
    }

    @discardableResult
    private func addUnderlineAnnotations(
        for selection: PDFSelection,
        style: AnnotationStyle,
        tool: AnnotationTool,
        tracksAnnotations: Bool
    ) -> [PDFAnnotationUndoItem] {
        let lineSelections = selection.selectionsByLine()
        let selectedLines = lineSelections.isEmpty ? [selection] : lineSelections
        var addedItems: [PDFAnnotationUndoItem] = []

        for lineSelection in selectedLines {
            for page in lineSelection.pages {
                let textBounds = lineSelection.bounds(for: page)
                let bounds = textBounds.insetBy(dx: -1, dy: 0)

                guard bounds.width > 0, bounds.height > 0 else {
                    continue
                }

                let underlineLineWidth = tool == .highlighter ? max(textBounds.height * 1.02, 1) : style.lineWidth
                let underlineY = tool == .highlighter
                    ? bounds.midY
                    : bounds.minY + max(style.lineWidth, 1)
                let points = [
                    CGPoint(x: bounds.minX, y: underlineY),
                    CGPoint(x: bounds.maxX, y: underlineY)
                ]
                let annotation = tool == .highlighter
                    ? makeHighlighterUnderlineAnnotation(
                        page: page,
                        bounds: bounds,
                        points: points,
                        color: style.color,
                        lineWidth: underlineLineWidth
                    )
                    : makeInkAnnotation(
                        page: page,
                        points: points,
                        color: style.color,
                        lineWidth: underlineLineWidth
                    )

                page.addAnnotation(annotation)
                if tracksAnnotations {
                    trackedInkStrokes[ObjectIdentifier(annotation)] = TrackedInkStroke(
                        page: page,
                        annotation: annotation,
                        points: points,
                        color: style.color,
                        lineWidth: underlineLineWidth
                    )
                }
                addedItems.append(PDFAnnotationUndoItem(
                    page: page,
                    annotation: annotation
                ))
            }
        }

        return addedItems
    }

    private func refreshActivePenAnnotation() {
        guard let page = activePenPage,
              activePenPoints.count > 0 else {
            return
        }

        if let activePenAnnotation = activePenAnnotation {
            page.removeAnnotation(activePenAnnotation)
        }

        let style = activePenStyle ?? activeInkStyle
        let annotation = makeInkAnnotation(
            page: page,
            points: activePenPoints,
            color: style.color,
            lineWidth: style.lineWidth
        )
        page.addAnnotation(annotation)
        activePenAnnotation = annotation
    }

    private func makeInkAnnotation(
        page: PDFPage,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat
    ) -> PDFAnnotation {
        let annotation = PDFAnnotation(
            bounds: page.bounds(for: displayBox),
            forType: .ink,
            withProperties: nil
        )
        annotation.color = color

        let border = PDFBorder()
        border.lineWidth = lineWidth
        annotation.border = border

        let path = NSBezierPath()
        path.lineWidth = lineWidth

        if let firstPoint = points.first {
            path.move(to: firstPoint)

            for point in points.dropFirst() {
                path.line(to: point)
            }
        }

        annotation.add(path)
        annotation.contents = serializedInkStroke(points: points, lineWidth: lineWidth)
        return annotation
    }

    private func makeHighlighterUnderlineAnnotation(
        page: PDFPage,
        bounds: CGRect,
        points: [CGPoint],
        color: NSColor,
        lineWidth: CGFloat
    ) -> PDFAnnotation {
        let underlineRect = CGRect(
            x: bounds.minX,
            y: bounds.midY - lineWidth / 2,
            width: bounds.width,
            height: lineWidth
        )
        let annotation = PDFAnnotation(
            bounds: underlineRect,
            forType: .square,
            withProperties: nil
        )
        annotation.color = .clear
        annotation.interiorColor = color

        let border = PDFBorder()
        border.lineWidth = 0
        annotation.border = border
        annotation.contents = serializedInkStroke(points: points, lineWidth: lineWidth)
        return annotation
    }

    func rebuildTrackedInkStrokes() {
        trackedInkStrokes = [:]

        guard let document = document else {
            return
        }

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else {
                continue
            }

            for annotation in page.annotations {
                guard let stroke = trackedInkStroke(from: annotation, page: page) else {
                    continue
                }

                trackedInkStrokes[ObjectIdentifier(annotation)] = stroke
            }
        }
    }

    private func trackedInkStroke(from annotation: PDFAnnotation, page: PDFPage) -> TrackedInkStroke? {
        guard let contents = annotation.contents,
              let parsed = parseSerializedInkStroke(contents) else {
            return nil
        }

        return TrackedInkStroke(
            page: page,
            annotation: annotation,
            points: parsed.points,
            color: annotation.interiorColor ?? annotation.color,
            lineWidth: parsed.lineWidth
        )
    }

    private func isHighlighterUnderlineStroke(_ stroke: TrackedInkStroke) -> Bool {
        guard stroke.annotation.interiorColor != nil,
              stroke.annotation.border?.lineWidth == 0,
              stroke.points.count >= 2 else {
            return false
        }

        let bounds = stroke.annotation.bounds
        return abs(bounds.height - stroke.lineWidth) <= max(1, stroke.lineWidth * 0.12)
    }

    private func makeHighlighterUnderlineSegmentAnnotation(
        page: PDFPage,
        sourceStroke: TrackedInkStroke,
        points: [CGPoint]
    ) -> PDFAnnotation {
        let segmentBounds = boundingRect(for: points)
        let sourceBounds = sourceStroke.annotation.bounds
        let rect = CGRect(
            x: segmentBounds.minX,
            y: sourceBounds.midY - sourceStroke.lineWidth / 2,
            width: max(segmentBounds.width, 0.01),
            height: sourceStroke.lineWidth
        )
        let segmentPoints = [
            CGPoint(x: rect.minX, y: sourceBounds.midY),
            CGPoint(x: rect.maxX, y: sourceBounds.midY)
        ]

        return makeHighlighterUnderlineAnnotation(
            page: page,
            bounds: rect,
            points: segmentPoints,
            color: sourceStroke.color,
            lineWidth: sourceStroke.lineWidth
        )
    }

    private func serializedInkStroke(points: [CGPoint], lineWidth: CGFloat, annotationID: String? = nil) -> String {
        let pointsString = points
            .map { "\($0.x),\($0.y)" }
            .joined(separator: ";")

        if let annotationID {
            return "SimplePDFReaderInk|\(lineWidth)|\(annotationID)|\(pointsString)"
        }

        return "SimplePDFReaderInk|\(lineWidth)|\(pointsString)"
    }

    private func parseSerializedInkStroke(_ contents: String) -> (lineWidth: CGFloat, annotationID: String?, points: [CGPoint])? {
        let parts = contents.split(separator: "|", omittingEmptySubsequences: false)

        guard (parts.count == 3 || parts.count == 4),
              parts[0] == "SimplePDFReaderInk",
              let lineWidth = Double(parts[1]) else {
            return nil
        }

        let annotationID = parts.count == 4 ? String(parts[2]) : nil
        let pointsPart = parts.count == 4 ? parts[3] : parts[2]
        let points = pointsPart.split(separator: ";").compactMap { pair -> CGPoint? in
            let coordinates = pair.split(separator: ",")

            guard coordinates.count == 2,
                  let x = Double(coordinates[0]),
                  let y = Double(coordinates[1]) else {
                return nil
            }

            return CGPoint(x: x, y: y)
        }

        guard !points.isEmpty else {
            return nil
        }

        return (CGFloat(lineWidth), annotationID?.isEmpty == true ? nil : annotationID, points)
    }

    private func annotationID(for annotation: PDFAnnotation) -> String? {
        parseSerializedInkStroke(annotation.contents ?? "")?.annotationID
    }

    private func annotation(withID annotationID: String, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.reversed().first { annotation in
            self.annotationID(for: annotation) == annotationID
        }
    }

    private func eraseInkStrokes(with event: NSEvent) {
        guard let eraserLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        eraseTextBoxes(on: eraserLocation.page, at: eraserLocation.point)

        switch eraserStyle.mode {
        case .wholeStroke:
            eraseWholeInkStrokes(on: eraserLocation.page, at: eraserLocation.point)

        case .partial:
            erasePartialInkStrokes(on: eraserLocation.page, at: eraserLocation.point)
        }
    }

    private func eraseWholeInkStrokes(on page: PDFPage, at point: CGPoint) {
        let matchingStrokes = trackedInkStrokes.values.filter { stroke in
            stroke.page === page && strokeIntersectsEraser(stroke, at: point)
        }

        guard !matchingStrokes.isEmpty else {
            return
        }

        recordEraserUndo(removedStrokes: matchingStrokes, addedStrokes: [])

        for stroke in matchingStrokes {
            page.removeAnnotation(stroke.annotation)
            trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))
        }

        onDocumentModified?()
    }

    private func erasePartialInkStrokes(on page: PDFPage, at point: CGPoint) {
        let matchingStrokes = trackedInkStrokes.values.filter { stroke in
            stroke.page === page && strokeIntersectsEraser(stroke, at: point)
        }

        guard !matchingStrokes.isEmpty else {
            return
        }

        for stroke in matchingStrokes {
            page.removeAnnotation(stroke.annotation)
            trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))

            let remainingSegments = remainingInkSegments(afterErasing: stroke, at: point)
            var addedStrokes: [TrackedInkStroke] = []

            for segment in remainingSegments where segment.count >= 2 {
                let annotation = isHighlighterUnderlineStroke(stroke)
                    ? makeHighlighterUnderlineSegmentAnnotation(
                        page: page,
                        sourceStroke: stroke,
                        points: segment
                    )
                    : makeInkAnnotation(
                        page: page,
                        points: segment,
                        color: stroke.color,
                        lineWidth: stroke.lineWidth
                    )
                page.addAnnotation(annotation)
                let addedStroke = TrackedInkStroke(
                    page: page,
                    annotation: annotation,
                    points: segment,
                    color: stroke.color,
                    lineWidth: stroke.lineWidth
                )
                trackedInkStrokes[ObjectIdentifier(annotation)] = addedStroke
                addedStrokes.append(addedStroke)
            }

            recordEraserUndo(
                removedStrokes: [stroke],
                addedStrokes: addedStrokes
            )
        }

        onDocumentModified?()
    }

    private func eraseTextBoxes(on page: PDFPage, at point: CGPoint) {
        let matchingTextBoxes = page.annotations.compactMap { annotation -> PDFAnnotationUndoItem? in
            guard annotation.type == "FreeText",
                  textBoxIntersectsEraser(annotation, at: point) else {
                return nil
            }

            return PDFAnnotationUndoItem(page: page, annotation: annotation)
        }

        guard !matchingTextBoxes.isEmpty else {
            return
        }

        recordEraserUndo(removedAnnotations: matchingTextBoxes)

        for item in matchingTextBoxes {
            if let activeTextBox,
               activeTextBox.annotation === item.annotation {
                finishActiveTextBoxEditing()
            }
            page.removeAnnotation(item.annotation)
        }

        onDocumentModified?()
    }

    private func textBoxIntersectsEraser(_ annotation: PDFAnnotation, at point: CGPoint) -> Bool {
        annotation.bounds.insetBy(
            dx: -eraserEffectiveDiameter / 2,
            dy: -eraserEffectiveDiameter / 2
        ).contains(point)
    }

    private func beginEraserUndoGroup() {
        activeEraserUndoGroup = EraserUndoGroup()
    }

    private func finishEraserUndoGroup() {
        guard let group = activeEraserUndoGroup else {
            return
        }

        activeEraserUndoGroup = nil

        guard !group.removedStrokes.isEmpty || !group.addedStrokes.isEmpty || !group.removedAnnotations.isEmpty else {
            return
        }

        annotationUndoStack.append(.erasedAnnotations(
            removedStrokes: group.removedStrokes,
            addedStrokes: group.addedStrokes,
            removedAnnotations: group.removedAnnotations
        ))
    }

    private func recordEraserUndo(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke]) {
        if activeEraserUndoGroup == nil {
            beginEraserUndoGroup()
        }

        activeEraserUndoGroup?.record(removedStrokes: removedStrokes, addedStrokes: addedStrokes)
    }

    private func recordEraserUndo(removedAnnotations: [PDFAnnotationUndoItem]) {
        if activeEraserUndoGroup == nil {
            beginEraserUndoGroup()
        }

        activeEraserUndoGroup?.record(removedAnnotations: removedAnnotations)
    }

    private func strokeIntersectsEraser(_ stroke: TrackedInkStroke, at point: CGPoint) -> Bool {
        guard stroke.points.count >= 2 else {
            return stroke.points.contains { distance(from: $0, to: point) <= eraserHitRadius(for: stroke) }
        }

        let hitRadius = eraserHitRadius(for: stroke)

        for index in 0..<(stroke.points.count - 1) {
            if distance(from: point, toSegmentStart: stroke.points[index], end: stroke.points[index + 1]) <= hitRadius {
                return true
            }
        }

        return false
    }

    private func strokeIntersectsRect(_ stroke: TrackedInkStroke, _ rect: CGRect) -> Bool {
        let hitRect = rect.insetBy(dx: -stroke.lineWidth / 2, dy: -stroke.lineWidth / 2)

        guard boundingRect(for: stroke.points).intersects(hitRect) else {
            return false
        }

        guard stroke.points.count >= 2 else {
            return stroke.points.contains { hitRect.contains($0) }
        }

        for index in 0..<(stroke.points.count - 1) {
            if segmentIntersectsRect(start: stroke.points[index], end: stroke.points[index + 1], rect: hitRect) {
                return true
            }
        }

        return false
    }

    private func strokeIsContainedInRect(_ stroke: TrackedInkStroke, _ rect: CGRect) -> Bool {
        let strokeBounds = boundingRect(for: stroke.points).insetBy(
            dx: -stroke.lineWidth / 2,
            dy: -stroke.lineWidth / 2
        )

        return rect.contains(strokeBounds)
    }

    private func segmentIntersectsRect(start: CGPoint, end: CGPoint, rect: CGRect) -> Bool {
        if rect.contains(start) || rect.contains(end) {
            return true
        }

        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
        let edges = [
            (corners[0], corners[1]),
            (corners[1], corners[2]),
            (corners[2], corners[3]),
            (corners[3], corners[0])
        ]

        return edges.contains { edgeStart, edgeEnd in
            segmentsIntersect(start, end, edgeStart, edgeEnd)
        }
    }

    private func segmentsIntersect(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func orientation(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.y - p.y) * (r.x - q.x) - (q.x - p.x) * (r.y - q.y)
        }

        func pointOnSegment(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> Bool {
            q.x <= max(p.x, r.x) + 0.001 &&
            q.x + 0.001 >= min(p.x, r.x) &&
            q.y <= max(p.y, r.y) + 0.001 &&
            q.y + 0.001 >= min(p.y, r.y)
        }

        let o1 = orientation(a, b, c)
        let o2 = orientation(a, b, d)
        let o3 = orientation(c, d, a)
        let o4 = orientation(c, d, b)

        if o1 * o2 < 0 && o3 * o4 < 0 {
            return true
        }

        if abs(o1) <= 0.001 && pointOnSegment(a, c, b) { return true }
        if abs(o2) <= 0.001 && pointOnSegment(a, d, b) { return true }
        if abs(o3) <= 0.001 && pointOnSegment(c, a, d) { return true }
        if abs(o4) <= 0.001 && pointOnSegment(c, b, d) { return true }

        return false
    }

    private func remainingInkSegments(afterErasing stroke: TrackedInkStroke, at point: CGPoint) -> [[CGPoint]] {
        let hitRadius = eraserHitRadius(for: stroke)

        guard stroke.points.count >= 2 else {
            return []
        }

        var segments: [[CGPoint]] = []
        var currentSegment: [CGPoint] = [stroke.points[0]]

        for index in 0..<(stroke.points.count - 1) {
            let start = stroke.points[index]
            let end = stroke.points[index + 1]
            let keptPieces = keptPiecesForSegment(
                start: start,
                end: end,
                eraserPoint: point,
                hitRadius: hitRadius
            )

            if keptPieces.isEmpty {
                if currentSegment.count >= 2 {
                    segments.append(currentSegment)
                }
                currentSegment = []
                continue
            }

            for piece in keptPieces {
                if currentSegment.isEmpty {
                    currentSegment = [piece.start, piece.end]
                } else if distance(from: currentSegment.last ?? piece.start, to: piece.start) <= 0.01 {
                    currentSegment.append(piece.end)
                } else {
                    if currentSegment.count >= 2 {
                        segments.append(currentSegment)
                    }
                    currentSegment = [piece.start, piece.end]
                }
            }
        }

        if currentSegment.count >= 2 {
            segments.append(currentSegment)
        }

        return segments
    }

    private func keptPiecesForSegment(
        start: CGPoint,
        end: CGPoint,
        eraserPoint: CGPoint,
        hitRadius: CGFloat
    ) -> [(start: CGPoint, end: CGPoint)] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy

        guard lengthSquared > 0 else {
            return distance(from: start, to: eraserPoint) <= hitRadius ? [] : [(start: start, end: end)]
        }

        let fx = start.x - eraserPoint.x
        let fy = start.y - eraserPoint.y
        let a = lengthSquared
        let b = 2 * (fx * dx + fy * dy)
        let c = fx * fx + fy * fy - hitRadius * hitRadius
        let discriminant = b * b - 4 * a * c
        let startInside = distance(from: start, to: eraserPoint) <= hitRadius
        let endInside = distance(from: end, to: eraserPoint) <= hitRadius

        guard discriminant >= 0 else {
            return startInside || endInside ? [] : [(start: start, end: end)]
        }

        let sqrtDiscriminant = sqrt(discriminant)
        let intersections = [
            (-b - sqrtDiscriminant) / (2 * a),
            (-b + sqrtDiscriminant) / (2 * a)
        ]
        .filter { $0 > 0 && $0 < 1 }
        .sorted()

        if intersections.isEmpty {
            return startInside || endInside ? [] : [(start: start, end: end)]
        }

        func point(at t: CGFloat) -> CGPoint {
            CGPoint(x: start.x + dx * t, y: start.y + dy * t)
        }

        if intersections.count == 1 {
            let splitPoint = point(at: intersections[0])

            if startInside {
                return [(start: splitPoint, end: end)]
            }

            return [(start: start, end: splitPoint)]
        }

        let firstPoint = point(at: intersections[0])
        let secondPoint = point(at: intersections[1])

        return [
            (start: start, end: firstPoint),
            (start: secondPoint, end: end)
        ]
    }

    private func eraserHitRadius(for stroke: TrackedInkStroke) -> CGFloat {
        eraserEffectiveDiameter / 2 + min(stroke.lineWidth * 0.15, 0.25)
    }

    private func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func distance(from point: CGPoint, toSegmentStart start: CGPoint, end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy

        guard lengthSquared > 0 else {
            return distance(from: point, to: start)
        }

        let projection = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
        let clampedProjection = min(max(projection, 0), 1)
        let nearest = CGPoint(
            x: start.x + clampedProjection * dx,
            y: start.y + clampedProjection * dy
        )

        return distance(from: point, to: nearest)
    }

    private func schedulePenStraightening() {
        cancelPenStraightening()

        let timer = Timer(
            timeInterval: straightenPenDelay,
            repeats: false
        ) { [weak self] _ in
            self?.straightenActivePenPath()
        }
        RunLoop.main.add(timer, forMode: .common)
        straightenPenTimer = timer
    }

    private func schedulePenShapeStandardization() {
        cancelPenStraightening()

        let timer = Timer(
            timeInterval: geometricShapeDelay,
            repeats: false
        ) { [weak self] _ in
            self?.straightenPenTimer = nil
            self?.standardizeActivePenShapeIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        straightenPenTimer = timer
    }

    private func scheduleActivePenPauseAction() {
        switch activeDrawingMode {
        case .freehand:
            schedulePenStraightening()

        case .geometricShape:
            schedulePenShapeStandardization()

        case .textUnderline:
            cancelPenStraightening()
        }
    }

    private func cancelPenStraightening() {
        straightenPenTimer?.invalidate()
        straightenPenTimer = nil
    }

    private func straightenActivePenPath() {
        straightenPenTimer = nil

        guard activeDrawingMode == .freehand,
              !hasStraightenedActivePenPath,
              activePenPoints.count >= 2,
              let firstPoint = activePenPoints.first,
              let lastPoint = activePenPoints.last else {
            return
        }

        activePenPoints = [firstPoint, lastPoint]
        hasStraightenedActivePenPath = true
        refreshActivePenAnnotation()
    }

    private func undoLastAnnotation() {
        guard let action = annotationUndoStack.popLast() else {
            return
        }

        switch action {
        case .addedAnnotations(let items):
            for item in items {
                let targetAnnotation = item.annotationID.flatMap {
                    self.annotation(withID: $0, on: item.page)
                } ?? item.annotation

                if let activeGeometricRectangle,
                   (targetAnnotation === activeGeometricRectangle.annotation || item.annotationID == activeGeometricRectangle.annotationID) {
                    finishActiveGeometricRectangleEditing()
                }

                if let activeGeometricTriangle,
                   (targetAnnotation === activeGeometricTriangle.annotation || item.annotationID == activeGeometricTriangle.annotationID) {
                    finishActiveGeometricTriangleEditing()
                }

                if let activeGeometricEllipse,
                   (targetAnnotation === activeGeometricEllipse.annotation || item.annotationID == activeGeometricEllipse.annotationID) {
                    finishActiveGeometricEllipseEditing()
                }

                if let activeGeometricArrow,
                   (targetAnnotation === activeGeometricArrow.annotation || item.annotationID == activeGeometricArrow.annotationID) {
                    finishActiveGeometricArrowEditing()
                }

                if let activeTextBox,
                   targetAnnotation === activeTextBox.annotation {
                    finishActiveTextBoxEditing()
                }

                item.page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))
            }

        case .changedGeometricRectangle(let page, let annotation, let oldRect, let newRect):
            let actionAnnotationID = annotationID(for: annotation)
            if var rectangle = activeGeometricRectangle,
               rectangle.page === page,
               (actionAnnotationID == rectangle.annotationID || annotation === rectangle.annotation) {
                rectangle.rect = oldRect
                activeGeometricRectangle = rectangle
                refreshGeometricRectangle()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: rectanglePoints(for: newRect)
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(targetAnnotation.contents ?? "")?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeRectangleAnnotation(
                    page: page,
                    rect: oldRect,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: rectanglePoints(for: oldRect),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedGeometricTriangle(let page, let annotation, let oldPoints, let newPoints):
            let actionAnnotationID = annotationID(for: annotation)
            if var triangle = activeGeometricTriangle,
               triangle.page === page,
               (actionAnnotationID == triangle.annotationID || annotation === triangle.annotation) {
                triangle.points = oldPoints
                activeGeometricTriangle = triangle
                refreshGeometricTriangle()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: closedPoints(newPoints)
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(targetAnnotation.contents ?? "")?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeTriangleAnnotation(
                    page: page,
                    points: oldPoints,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: closedPoints(oldPoints),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedGeometricEllipse(let page, let annotation, let oldGeometry, let newGeometry):
            let actionAnnotationID = annotationID(for: annotation)
            if var ellipse = activeGeometricEllipse,
               ellipse.page === page,
               (actionAnnotationID == ellipse.annotationID || annotation === ellipse.annotation) {
                ellipse.geometry = oldGeometry
                activeGeometricEllipse = ellipse
                refreshGeometricEllipse()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: ellipsePoints(for: newGeometry)
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(targetAnnotation.contents ?? "")?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeEllipseAnnotation(
                    page: page,
                    geometry: oldGeometry,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: ellipsePoints(for: oldGeometry),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedGeometricArrow(let page, let annotation, let oldPoints, let newPoints):
            let actionAnnotationID = annotationID(for: annotation)
            if var arrow = activeGeometricArrow,
               arrow.page === page,
               (actionAnnotationID == arrow.annotationID || annotation === arrow.annotation) {
                arrow.points = oldPoints
                activeGeometricArrow = arrow
                refreshGeometricArrow()
            } else {
                let targetAnnotation = actionAnnotationID.flatMap {
                    self.annotation(withID: $0, on: page)
                } ?? annotationMatchingSerializedPoints(
                    on: page,
                    expectedPoints: arrowPathPoints(
                        for: newPoints,
                        lineWidth: parseSerializedInkStroke(annotation.contents ?? "")?.lineWidth ?? annotation.border?.lineWidth ?? penStyle.lineWidth
                    )
                ) ?? annotation
                let lineWidth = parseSerializedInkStroke(targetAnnotation.contents ?? "")?.lineWidth ?? targetAnnotation.border?.lineWidth ?? penStyle.lineWidth
                let color = targetAnnotation.color
                let stableAnnotationID = annotationID(for: targetAnnotation) ?? actionAnnotationID ?? newAnnotationID()
                page.removeAnnotation(targetAnnotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(targetAnnotation))

                let replacement = makeArrowAnnotation(
                    page: page,
                    points: oldPoints,
                    color: color,
                    lineWidth: lineWidth,
                    annotationID: stableAnnotationID
                )
                page.addAnnotation(replacement)
                trackedInkStrokes[ObjectIdentifier(replacement)] = TrackedInkStroke(
                    page: page,
                    annotation: replacement,
                    points: arrowPathPoints(for: oldPoints, lineWidth: lineWidth),
                    color: color,
                    lineWidth: lineWidth
                )
            }

        case .changedTextBox(let page, let annotation, let oldRect, let oldFontSize, _, _):
            annotation.bounds = oldRect
            annotation.font = NSFont.systemFont(ofSize: pdfAnnotationFontSize(forTextBoxFontSize: oldFontSize))

            if var textBox = activeTextBox,
               textBox.page === page,
               textBox.annotation === annotation {
                textBox.rect = oldRect
                textBox.fontSize = oldFontSize
                activeTextBox = textBox
            }

        case .changedTextBoxContent(let page, let annotation, let oldText, let oldRect, let oldFontSize, _, _, _):
            annotation.contents = oldText
            annotation.bounds = oldRect
            annotation.font = NSFont.systemFont(ofSize: pdfAnnotationFontSize(forTextBoxFontSize: oldFontSize))

            if annotation.page == nil {
                page.addAnnotation(annotation)
            }

            if var textBox = activeTextBox,
               textBox.page === page,
               textBox.annotation === annotation {
                textBox.text = oldText
                textBox.rect = oldRect
                textBox.fontSize = oldFontSize
                activeTextBox = textBox
            }

        case .erasedStrokes(removedStrokes: let removedStrokes, addedStrokes: let addedStrokes):
            for stroke in addedStrokes {
                stroke.page.removeAnnotation(stroke.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))
            }

            for stroke in removedStrokes {
                stroke.page.addAnnotation(stroke.annotation)
                trackedInkStrokes[ObjectIdentifier(stroke.annotation)] = stroke
            }

        case .erasedAnnotations(let removedStrokes, let addedStrokes, let removedAnnotations):
            for stroke in addedStrokes {
                stroke.page.removeAnnotation(stroke.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(stroke.annotation))
            }

            for stroke in removedStrokes {
                stroke.page.addAnnotation(stroke.annotation)
                trackedInkStrokes[ObjectIdentifier(stroke.annotation)] = stroke
            }

            for item in removedAnnotations {
                let alreadyOnPage = item.page.annotations.contains { $0 === item.annotation }
                if !alreadyOnPage {
                    item.page.addAnnotation(item.annotation)
                }
            }

        case .deselectedAnnotation(let stroke, let index):
            guard !selectedAnnotationStrokes.contains(where: { ObjectIdentifier($0.annotation) == ObjectIdentifier(stroke.annotation) }) else {
                return
            }

            let insertionIndex = min(max(index, 0), selectedAnnotationStrokes.count)
            selectedAnnotationStrokes.insert(stroke, at: insertionIndex)
            selectedAnnotationOutlines.insert(makeSelectionOutline(for: stroke), at: insertionIndex)
            return
        }

        onDocumentModified?()
    }

    private func drawingLocation(for event: NSEvent) -> (page: PDFPage, point: CGPoint)? {
        let viewPoint = convert(event.locationInWindow, from: nil)

        guard let page = page(for: viewPoint, nearest: true) else {
            return nil
        }

        return (page, convert(viewPoint, to: page))
    }

    private var internalScrollView: NSScrollView? {
        findScrollView(in: self)
    }

    private func isOverScroller(_ event: NSEvent) -> Bool {
        guard let scrollView = internalScrollView else {
            return false
        }

        let windowPoint = event.locationInWindow
        let scrollers = [
            scrollView.horizontalScroller,
            scrollView.verticalScroller
        ].compactMap { $0 }

        return scrollers.contains { scroller in
            guard !scroller.isHidden else {
                return false
            }

            let pointInScroller = scroller.convert(windowPoint, from: nil)
            return scroller.bounds.contains(pointInScroller)
        }
    }

    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }

        for subview in view.subviews {
            if let scrollView = findScrollView(in: subview) {
                return scrollView
            }
        }

        return nil
    }

    private func updateAnnotationCursor() {
        switch selectedAnnotationTool {
        case .pen, .highlighter:
            makePenCursor().set()

        case .eraser:
            makeEraserCursor().set()

        case .textBox:
            makeTextBoxCursor().set()

        default:
            break
        }
    }

    private func makePenCursor() -> NSCursor {
        let diameter: CGFloat = selectedAnnotationTool == .highlighter ? 4.8 * 1.3 : 4.8
        let size = NSSize(width: diameter, height: diameter)
        let image = NSImage(size: size)

        image.lockFocus()
        activeInkStyle.color.setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()

        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }

    private func makeTextBoxCursor() -> NSCursor {
        let size = NSSize(width: 12, height: 18)
        let image = NSImage(size: size)

        image.lockFocus()
        NSColor.black.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.8
        path.lineCapStyle = .round
        path.move(to: NSPoint(x: size.width / 2, y: 2))
        path.line(to: NSPoint(x: size.width / 2, y: size.height - 2))
        path.move(to: NSPoint(x: 3, y: 2))
        path.line(to: NSPoint(x: size.width - 3, y: 2))
        path.move(to: NSPoint(x: 3, y: size.height - 2))
        path.line(to: NSPoint(x: size.width - 3, y: size.height - 2))
        path.stroke()
        image.unlockFocus()

        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }

    private func makeEraserCursor() -> NSCursor {
        let diameter = max(eraserEffectiveDiameter, 6)
        let imageSize = NSSize(width: diameter + 4, height: diameter + 4)
        let image = NSImage(size: imageSize)

        image.lockFocus()
        NSColor.black.setStroke()
        let path = NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: diameter, height: diameter))
        path.lineWidth = 1
        path.stroke()
        image.unlockFocus()

        return NSCursor(
            image: image,
            hotSpot: NSPoint(x: imageSize.width / 2, y: imageSize.height / 2)
        )
    }

    private var eraserEffectiveDiameter: CGFloat {
        eraserStyle.diameter * 1.2
    }
}

private struct PDFAnnotationUndoItem {
    let page: PDFPage
    let annotation: PDFAnnotation
    let annotationID: String?

    init(page: PDFPage, annotation: PDFAnnotation, annotationID: String? = nil) {
        self.page = page
        self.annotation = annotation
        self.annotationID = annotationID
    }
}

private enum AnnotationUndoAction {
    case addedAnnotations([PDFAnnotationUndoItem])
    case changedGeometricRectangle(page: PDFPage, annotation: PDFAnnotation, oldRect: CGRect, newRect: CGRect)
    case changedGeometricTriangle(page: PDFPage, annotation: PDFAnnotation, oldPoints: [CGPoint], newPoints: [CGPoint])
    case changedGeometricEllipse(page: PDFPage, annotation: PDFAnnotation, oldGeometry: GeometricEllipseGeometry, newGeometry: GeometricEllipseGeometry)
    case changedGeometricArrow(page: PDFPage, annotation: PDFAnnotation, oldPoints: GeometricArrowPoints, newPoints: GeometricArrowPoints)
    case changedTextBox(page: PDFPage, annotation: PDFAnnotation, oldRect: CGRect, oldFontSize: CGFloat, newRect: CGRect, newFontSize: CGFloat)
    case changedTextBoxContent(page: PDFPage, annotation: PDFAnnotation, oldText: String, oldRect: CGRect, oldFontSize: CGFloat, newText: String, newRect: CGRect, newFontSize: CGFloat)
    case erasedStrokes(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke])
    case erasedAnnotations(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke], removedAnnotations: [PDFAnnotationUndoItem])
    case deselectedAnnotation(stroke: TrackedInkStroke, index: Int)
}

private enum GeometricRectangleCorner {
    case topLeft
    case topRight
    case bottomRight
    case bottomLeft
}

private enum GeometricRectangleInteraction {
    case drawing(startPoint: CGPoint)
    case resizing(corner: GeometricRectangleCorner, originalRect: CGRect)
    case moving(startPoint: CGPoint, originalRect: CGRect)
}

private enum GeometricTriangleInteraction {
    case drawing(center: CGPoint)
    case resizing(vertexIndex: Int, originalPoints: [CGPoint])
    case moving(startPoint: CGPoint, originalPoints: [CGPoint])
}

private enum GeometricEllipseHandle {
    case left
    case right
    case top
    case bottom
}

private enum GeometricEllipseInteraction {
    case drawing(center: CGPoint)
    case resizing(handle: GeometricEllipseHandle, originalEllipse: GeometricEllipseGeometry)
    case moving(startPoint: CGPoint, originalEllipse: GeometricEllipseGeometry)
}

private struct GeometricEllipseGeometry: Equatable {
    var center: CGPoint
    var radiusX: CGFloat
    var radiusY: CGFloat
}

private enum GeometricArrowEndpoint {
    case start
    case end
}

private enum GeometricArrowInteraction {
    case drawing(startPoint: CGPoint)
    case resizing(endpoint: GeometricArrowEndpoint, originalPoints: GeometricArrowPoints)
    case moving(startPoint: CGPoint, originalPoints: GeometricArrowPoints)
}

private enum TextBoxInteraction {
    case moving(startPoint: CGPoint, originalRect: CGRect, hasMoved: Bool)
}

private struct GeometricArrowPoints: Equatable {
    var start: CGPoint
    var end: CGPoint
}

private struct EditableGeometricRectangle {
    let page: PDFPage
    var annotation: PDFAnnotation
    var rect: CGRect
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
    var handleAnnotations: [PDFAnnotation]
}

private struct EditableGeometricTriangle {
    let page: PDFPage
    var annotation: PDFAnnotation
    var points: [CGPoint]
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
    var handleAnnotations: [PDFAnnotation]
}

private struct EditableGeometricEllipse {
    let page: PDFPage
    var annotation: PDFAnnotation
    var geometry: GeometricEllipseGeometry
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
    var handleAnnotations: [PDFAnnotation]
}

private struct EditableGeometricArrow {
    let page: PDFPage
    var annotation: PDFAnnotation
    var points: GeometricArrowPoints
    let color: NSColor
    let lineWidth: CGFloat
    let annotationID: String
    var handleAnnotations: [PDFAnnotation]
}

private struct EditableTextBox {
    let page: PDFPage
    var annotation: PDFAnnotation
    var rect: CGRect
    var text: String
    var color: NSColor
    var fontSize: CGFloat
    var handleAnnotations: [PDFAnnotation]
}

private final class FormulaTextView: NSTextView {
    var onConvertSelectedTeX: (() -> Void)?
    private var lastControlPressTime: TimeInterval = 0
    private var formulaUndoStack: [FormulaConversionUndo] = []

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "z",
           undoLastFormulaConversion() {
            return
        }

        super.keyDown(with: event)
    }

    override func flagsChanged(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            let eventTime = event.timestamp
            defer {
                lastControlPressTime = eventTime
            }

            if eventTime - lastControlPressTime <= 0.45,
               convertSelectedOrDelimitedTeX() {
                lastControlPressTime = 0
                return
            }
        }

        super.flagsChanged(with: event)
    }

    private func convertSelectedOrDelimitedTeX() -> Bool {
        let range = selectedRange()

        if range.length > 0 {
            return convertTeX(in: range)
        }

        guard let delimitedRange = delimitedTeXRange(near: range.location) else {
            return false
        }

        return convertTeX(in: delimitedRange)
    }

    private func convertTeX(in range: NSRange) -> Bool {
        guard let stringRange = Range(range, in: string) else {
            return false
        }

        let source = String(string[stringRange])
        let strippedSource = source
            .replacingOccurrences(of: "\\[", with: "")
            .replacingOccurrences(of: "\\]", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let converted = SimpleTeXRenderer.render(strippedSource)

        guard converted != source else {
            return false
        }

        textStorage?.replaceCharacters(in: range, with: converted)
        formulaUndoStack.append(FormulaConversionUndo(
            range: NSRange(location: range.location, length: converted.utf16.count),
            originalText: source
        ))
        setSelectedRange(NSRange(location: range.location + converted.utf16.count, length: 0))
        didChangeText()
        onConvertSelectedTeX?()
        return true
    }

    private func undoLastFormulaConversion() -> Bool {
        guard let undoItem = formulaUndoStack.popLast(),
              undoItem.range.location + undoItem.range.length <= (string as NSString).length else {
            return false
        }

        textStorage?.replaceCharacters(in: undoItem.range, with: undoItem.originalText)
        setSelectedRange(NSRange(location: undoItem.range.location, length: undoItem.originalText.utf16.count))
        didChangeText()
        onConvertSelectedTeX?()
        return true
    }

    private func delimitedTeXRange(near location: Int) -> NSRange? {
        let fullText = string as NSString
        let searchLocation = min(max(location, 0), fullText.length)
        let beforeRange = NSRange(location: 0, length: searchLocation)
        let openingRange = fullText.range(of: "\\[", options: .backwards, range: beforeRange)

        guard openingRange.location != NSNotFound else {
            return nil
        }

        let afterOpeningLocation = openingRange.location + openingRange.length
        let afterOpeningRange = NSRange(
            location: afterOpeningLocation,
            length: fullText.length - afterOpeningLocation
        )
        let closingRange = fullText.range(of: "\\]", options: [], range: afterOpeningRange)

        guard closingRange.location != NSNotFound,
              searchLocation <= closingRange.location + closingRange.length else {
            return nil
        }

        return NSRange(
            location: openingRange.location,
            length: closingRange.location + closingRange.length - openingRange.location
        )
    }
}

private struct FormulaConversionUndo {
    let range: NSRange
    let originalText: String
}

private enum SimpleTeXRenderer {
    static func render(_ source: String) -> String {
        var index = source.startIndex
        return parse(source, index: &index, stopAtClosingBrace: false, script: nil)
    }

    private static func parse(
        _ source: String,
        index: inout String.Index,
        stopAtClosingBrace: Bool,
        script: Script?
    ) -> String {
        var result = ""

        while index < source.endIndex {
            let character = source[index]

            if stopAtClosingBrace, character == "}" {
                source.formIndex(after: &index)
                break
            }

            if character == "_" || character == "^" {
                let targetScript: Script = character == "_" ? .sub : .super
                source.formIndex(after: &index)
                result += parseScriptArgument(source, index: &index, script: targetScript)
                continue
            }

            if character == "\\" {
                result += parseCommand(source, index: &index, script: script)
                continue
            }

            if character == "{" || character == "}" {
                source.formIndex(after: &index)
                continue
            }

            result += mapped(String(character), for: script)
            source.formIndex(after: &index)
        }

        return result
    }

    private static func parseScriptArgument(
        _ source: String,
        index: inout String.Index,
        script: Script
    ) -> String {
        guard index < source.endIndex else {
            return ""
        }

        if source[index] == "{" {
            source.formIndex(after: &index)
            return parse(source, index: &index, stopAtClosingBrace: true, script: script)
        }

        let character = String(source[index])
        source.formIndex(after: &index)
        return mapped(character, for: script)
    }

    private static func parseCommand(
        _ source: String,
        index: inout String.Index,
        script: Script?
    ) -> String {
        source.formIndex(after: &index)
        let commandStart = index

        while index < source.endIndex,
              source[index].isLetter {
            source.formIndex(after: &index)
        }

        let command = String(source[commandStart..<index])

        if command == "frac" {
            let numerator = parseOptionalBracedArgument(source, index: &index)
            let denominator = parseOptionalBracedArgument(source, index: &index)
            return "\(render(numerator))/\(render(denominator))"
        }

        let symbol = commandSymbols[command] ?? "\\\(command)"
        return mapped(symbol, for: script)
    }

    private static func parseOptionalBracedArgument(_ source: String, index: inout String.Index) -> String {
        guard index < source.endIndex,
              source[index] == "{" else {
            return ""
        }

        source.formIndex(after: &index)
        let argumentStart = index
        var depth = 1

        while index < source.endIndex {
            if source[index] == "{" {
                depth += 1
            } else if source[index] == "}" {
                depth -= 1
                if depth == 0 {
                    let argument = String(source[argumentStart..<index])
                    source.formIndex(after: &index)
                    return argument
                }
            }

            source.formIndex(after: &index)
        }

        return String(source[argumentStart..<source.endIndex])
    }

    private static func mapped(_ value: String, for script: Script?) -> String {
        guard let script else {
            return value
        }

        return value.map { character in
            let key = String(character)

            switch script {
            case .sub:
                return subscriptCharacters[key] ?? key

            case .super:
                return superscriptCharacters[key] ?? key
            }
        }
        .joined()
    }

    private enum Script {
        case sub
        case `super`
    }

    private static let commandSymbols: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ",
        "epsilon": "ε", "theta": "θ", "lambda": "λ", "mu": "μ",
        "pi": "π", "rho": "ρ", "sigma": "σ", "phi": "φ",
        "omega": "ω", "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ",
        "Lambda": "Λ", "Pi": "Π", "Sigma": "Σ", "Phi": "Φ",
        "Omega": "Ω", "sum": "∑", "prod": "∏", "int": "∫",
        "sqrt": "√", "infty": "∞", "leq": "≤", "geq": "≥",
        "neq": "≠", "approx": "≈", "times": "×", "cdot": "·",
        "pm": "±", "to": "→", "rightarrow": "→", "leftarrow": "←",
        "cap": "∩", "cup": "∪", "in": "∈", "notin": "∉",
        "subset": "⊂", "subseteq": "⊆"
    ]

    private static let subscriptCharacters: [String: String] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
        "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎",
        "a": "ₐ", "e": "ₑ", "h": "ₕ", "i": "ᵢ", "j": "ⱼ",
        "k": "ₖ", "l": "ₗ", "m": "ₘ", "n": "ₙ", "o": "ₒ",
        "p": "ₚ", "r": "ᵣ", "s": "ₛ", "t": "ₜ", "u": "ᵤ",
        "v": "ᵥ", "x": "ₓ"
    ]

    private static let superscriptCharacters: [String: String] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
        "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾",
        "a": "ᵃ", "b": "ᵇ", "c": "ᶜ", "d": "ᵈ", "e": "ᵉ",
        "f": "ᶠ", "g": "ᵍ", "h": "ʰ", "i": "ⁱ", "j": "ʲ",
        "k": "ᵏ", "l": "ˡ", "m": "ᵐ", "n": "ⁿ", "o": "ᵒ",
        "p": "ᵖ", "r": "ʳ", "s": "ˢ", "t": "ᵗ", "u": "ᵘ",
        "v": "ᵛ", "w": "ʷ", "x": "ˣ", "y": "ʸ", "z": "ᶻ"
    ]
}

private final class EraserUndoGroup {
    private(set) var removedStrokes: [TrackedInkStroke] = []
    private(set) var addedStrokes: [TrackedInkStroke] = []
    private(set) var removedAnnotations: [PDFAnnotationUndoItem] = []

    func record(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke]) {
        for stroke in removedStrokes {
            let strokeID = ObjectIdentifier(stroke.annotation)

            if let addedIndex = self.addedStrokes.firstIndex(where: { ObjectIdentifier($0.annotation) == strokeID }) {
                self.addedStrokes.remove(at: addedIndex)
            } else if !self.removedStrokes.contains(where: { ObjectIdentifier($0.annotation) == strokeID }) {
                self.removedStrokes.append(stroke)
            }
        }

        for stroke in addedStrokes {
            let strokeID = ObjectIdentifier(stroke.annotation)

            if !self.addedStrokes.contains(where: { ObjectIdentifier($0.annotation) == strokeID }) {
                self.addedStrokes.append(stroke)
            }
        }
    }

    func record(removedAnnotations: [PDFAnnotationUndoItem]) {
        for item in removedAnnotations {
            let annotationID = ObjectIdentifier(item.annotation)

            if !self.removedAnnotations.contains(where: { ObjectIdentifier($0.annotation) == annotationID }) {
                self.removedAnnotations.append(item)
            }
        }
    }
}

private struct TrackedInkStroke {
    let page: PDFPage
    let annotation: PDFAnnotation
    let points: [CGPoint]
    let color: NSColor
    let lineWidth: CGFloat
}

struct ZoomCommand {
    let action: ZoomAction
    let id: Int
}

enum ZoomAction {
    case none
    case zoomIn
    case zoomOut
    case fitWidth
}

struct PageCommand {
    let action: PageAction
    let pageNumber: Int
    let recordsHistory: Bool
    let id: Int
}

enum PageAction {
    case none
    case goToPage
}

struct SearchNavigationCommand {
    let selection: PDFSelection?
    let id: Int
}
