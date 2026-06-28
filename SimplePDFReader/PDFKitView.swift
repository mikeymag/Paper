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

    @Binding var currentPageNumber: Int
    @Binding var totalPageCount: Int
    @Binding var suppressNextPenDrawingClick: Bool

    let selectedAnnotationTool: AnnotationTool
    let penStyle: AnnotationStyle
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

            updatePageInfo(from: pdfView, context: context)
        }

        if let trackingPDFView = pdfView as? TrackingPDFView {
            trackingPDFView.selectedAnnotationTool = selectedAnnotationTool
            trackingPDFView.penStyle = penStyle
            trackingPDFView.suppressNextPenDrawingClick = $suppressNextPenDrawingClick
            trackingPDFView.onDocumentModified = onDocumentModified
        }

        handleZoomCommand(pdfView, context: context)
        handlePageCommand(pdfView, context: context)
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

final class TrackingPDFView: PDFView {
    override var acceptsFirstResponder: Bool {
        true
    }

    var onNavigationJump: ((Int, Int) -> Void)?
    var onDocumentModified: (() -> Void)?
    var suppressesNextNavigationHistory: Bool = false
    var suppressNextPenDrawingClick: Binding<Bool>?
    var penStyle: AnnotationStyle = .defaultPen {
        didSet {
            updatePenCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var selectedAnnotationTool: AnnotationTool = .browse {
        didSet {
            if selectedAnnotationTool == .pen {
                clearSelection()
                updatePenCursor()
            } else {
                finishPenDrawing()
                NSCursor.arrow.set()
            }

            window?.invalidateCursorRects(for: self)
        }
    }

    private var isTrackingNavigation: Bool = false
    private var activePenPage: PDFPage?
    private var activePenPoints: [CGPoint] = []
    private var activePenAnnotation: PDFAnnotation?
    private var penTrackingArea: NSTrackingArea?
    private var straightenPenTimer: Timer?
    private var hasStraightenedActivePenPath: Bool = false
    private let straightenPenDelay: TimeInterval = 0.5
    private var annotationUndoStack: [PDFAnnotationUndoItem] = []
    private weak var activeScroller: NSScroller?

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
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if selectedAnnotationTool == .pen {
            return self
        }

        return super.hitTest(point)
    }

    override func go(to page: PDFPage) {
        performTrackedNavigation(to: page) {
            super.go(to: page)
        }
    }

    override func go(to destination: PDFDestination) {
        performTrackedNavigation(to: destination.page) {
            super.go(to: destination)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()

        if selectedAnnotationTool == .pen {
            addCursorRect(bounds, cursor: makePenCursor())
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.cursorUpdate(with: event)
            return
        }

        updatePenCursor()
    }

    override func mouseEntered(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.mouseEntered(with: event)
            return
        }

        updatePenCursor()
    }

    override func mouseExited(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.mouseExited(with: event)
            return
        }

        NSCursor.arrow.set()
    }

    override func mouseMoved(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.mouseMoved(with: event)
            return
        }

        updatePenCursor()
    }

    override func mouseDown(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.mouseDown(with: event)
            return
        }

        clearSelection()
        updatePenCursor()

        if suppressNextPenDrawingClick?.wrappedValue == true {
            suppressNextPenDrawingClick?.wrappedValue = false
            return
        }

        if let scroller = scroller(at: event) {
            activeScroller = scroller
            scroller.mouseDown(with: event)
            return
        }

        startPenDrawing(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.mouseDragged(with: event)
            return
        }

        updatePenCursor()

        if let activeScroller = activeScroller {
            activeScroller.mouseDragged(with: event)
            return
        }

        continuePenDrawing(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.mouseUp(with: event)
            return
        }

        updatePenCursor()

        if let activeScroller = activeScroller {
            activeScroller.mouseUp(with: event)
            self.activeScroller = nil
            return
        }

        continuePenDrawing(with: event)
        finishPenDrawing()
    }

    override func scrollWheel(with event: NSEvent) {
        guard selectedAnnotationTool == .pen else {
            super.scrollWheel(with: event)
            return
        }

        if let internalScrollView = internalScrollView {
            internalScrollView.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
        updatePenCursor()
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            undoLastAnnotation()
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

    private func startPenDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)
        activePenPage = drawingLocation.page
        activePenPoints = [drawingLocation.point]
        hasStraightenedActivePenPath = false
        onDocumentModified?()
        refreshActivePenAnnotation()
        schedulePenStraightening()
    }

    private func continuePenDrawing(with event: NSEvent) {
        guard let drawingLocation = drawingLocation(for: event),
              drawingLocation.page === activePenPage else {
            return
        }

        if hasStraightenedActivePenPath {
            activePenPoints[activePenPoints.count - 1] = drawingLocation.point
        } else {
            activePenPoints.append(drawingLocation.point)
            schedulePenStraightening()
        }

        refreshActivePenAnnotation()
    }

    private func finishPenDrawing() {
        cancelPenStraightening()
        activeScroller = nil
        if let activePenPage = activePenPage,
           let activePenAnnotation = activePenAnnotation {
            annotationUndoStack.append(
                PDFAnnotationUndoItem(
                    page: activePenPage,
                    annotation: activePenAnnotation
                )
            )
        }
        activePenAnnotation = nil
        activePenPage = nil
        activePenPoints = []
        hasStraightenedActivePenPath = false
    }

    private func refreshActivePenAnnotation() {
        guard let page = activePenPage,
              activePenPoints.count > 0 else {
            return
        }

        if let activePenAnnotation = activePenAnnotation {
            page.removeAnnotation(activePenAnnotation)
        }

        let annotation = PDFAnnotation(
            bounds: page.bounds(for: displayBox),
            forType: .ink,
            withProperties: nil
        )
        annotation.color = penStyle.color

        let border = PDFBorder()
        border.lineWidth = penStyle.lineWidth
        annotation.border = border

        let path = NSBezierPath()
        path.lineWidth = penStyle.lineWidth

        if let firstPoint = activePenPoints.first {
            path.move(to: firstPoint)

            for point in activePenPoints.dropFirst() {
                path.line(to: point)
            }
        }

        annotation.add(path)
        page.addAnnotation(annotation)
        activePenAnnotation = annotation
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

    private func cancelPenStraightening() {
        straightenPenTimer?.invalidate()
        straightenPenTimer = nil
    }

    private func straightenActivePenPath() {
        straightenPenTimer = nil

        guard !hasStraightenedActivePenPath,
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
        guard let item = annotationUndoStack.popLast() else {
            return
        }

        item.page.removeAnnotation(item.annotation)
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

    private func scroller(at event: NSEvent) -> NSScroller? {
        guard let scrollView = internalScrollView else {
            return nil
        }

        let windowPoint = event.locationInWindow
        let scrollers = [
            scrollView.horizontalScroller,
            scrollView.verticalScroller
        ].compactMap { $0 }

        return scrollers.first { scroller in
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

    private func updatePenCursor() {
        guard selectedAnnotationTool == .pen else {
            return
        }

        makePenCursor().set()
    }

    private func makePenCursor() -> NSCursor {
        let size = NSSize(width: 4, height: 4)
        let image = NSImage(size: size)

        image.lockFocus()
        penStyle.color.setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()

        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }
}

private struct PDFAnnotationUndoItem {
    let page: PDFPage
    let annotation: PDFAnnotation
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
