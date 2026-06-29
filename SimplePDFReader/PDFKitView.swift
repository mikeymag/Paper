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
    let penMode: PenMode
    let selectedGeometricShape: GeometricShape
    let eraserStyle: EraserStyle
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
        pdfView.penMode = penMode
        pdfView.selectedGeometricShape = selectedGeometricShape
        pdfView.eraserStyle = eraserStyle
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

            if let trackingPDFView = pdfView as? TrackingPDFView {
                trackingPDFView.rebuildTrackedInkStrokes()
            }

            updatePageInfo(from: pdfView, context: context)
        }

        if let trackingPDFView = pdfView as? TrackingPDFView {
            trackingPDFView.selectedAnnotationTool = selectedAnnotationTool
            trackingPDFView.penStyle = penStyle
            trackingPDFView.penMode = penMode
            trackingPDFView.selectedGeometricShape = selectedGeometricShape
            trackingPDFView.eraserStyle = eraserStyle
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
            updateAnnotationCursor()
            window?.invalidateCursorRects(for: self)
        }
    }
    var penMode: PenMode = .freehand {
        didSet {
            if oldValue != penMode {
                finishPenDrawing()
                finishActiveGeometricRectangleEditing()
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
    var selectedAnnotationTool: AnnotationTool = .browse {
        didSet {
            if oldValue != selectedAnnotationTool {
                suppressNextPenDrawingClick?.wrappedValue = false
            }

            if selectedAnnotationTool != .pen {
                finishPenDrawing()
                finishActiveGeometricRectangleEditing()
            }

            if oldValue == .eraser && selectedAnnotationTool != .eraser {
                finishEraserUndoGroup()
            }

            if selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser {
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
        if selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser {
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
        } else if selectedAnnotationTool == .eraser {
            addCursorRect(bounds, cursor: makeEraserCursor())
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
            super.cursorUpdate(with: event)
            return
        }

        updateAnnotationCursor()
    }

    override func mouseEntered(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
            super.mouseEntered(with: event)
            return
        }

        updateAnnotationCursor()
    }

    override func mouseExited(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
            super.mouseExited(with: event)
            return
        }

        NSCursor.arrow.set()
    }

    override func mouseMoved(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
            super.mouseMoved(with: event)
            return
        }

        updateAnnotationCursor()
    }

    override func mouseDown(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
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

        if selectedAnnotationTool == .pen && penMode == .freehand {
            startPenDrawing(with: event)
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseDown(with: event)
        } else if selectedAnnotationTool == .pen {
            super.mouseDown(with: event)
        } else {
            beginEraserUndoGroup()
            eraseInkStrokes(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
            super.mouseDragged(with: event)
            return
        }

        if isOverScroller(event) {
            return
        }

        updateAnnotationCursor()

        if selectedAnnotationTool == .pen && penMode == .freehand {
            continuePenDrawing(with: event)
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseDragged(with: event)
        } else if selectedAnnotationTool == .pen {
            super.mouseDragged(with: event)
        } else {
            eraseInkStrokes(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
            super.mouseUp(with: event)
            return
        }

        if isOverScroller(event) {
            return
        }

        updateAnnotationCursor()

        if selectedAnnotationTool == .pen && penMode == .freehand {
            continuePenDrawing(with: event)
            finishPenDrawing()
        } else if selectedAnnotationTool == .pen && penMode == .geometricShape {
            handleGeometricMouseUp(with: event)
        } else if selectedAnnotationTool == .pen {
            super.mouseUp(with: event)
            applyUnderlineToCurrentSelection()
        } else {
            eraseInkStrokes(with: event)
            finishEraserUndoGroup()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard selectedAnnotationTool == .pen || selectedAnnotationTool == .eraser else {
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
        hasStandardizedActivePenShape = false
        onDocumentModified?()
        refreshActivePenAnnotation()
        scheduleActivePenPauseAction()
    }

    private func handleGeometricMouseDown(with event: NSEvent) {
        guard selectedGeometricShape == .rectangle,
              let drawingLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)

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

        let rect = normalizedRect(from: drawingLocation.point, to: drawingLocation.point)
        let annotation = makeRectangleAnnotation(
            rect: rect,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth
        )
        drawingLocation.page.addAnnotation(annotation)

        let rectangle = EditableGeometricRectangle(
            page: drawingLocation.page,
            annotation: annotation,
            rect: rect,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth,
            handleAnnotations: []
        )
        activeGeometricRectangle = rectangle
        activeGeometricInteraction = .drawing(startPoint: drawingLocation.point)
        updateTrackedRectangle(rectangle)
        onDocumentModified?()
    }

    private func handleGeometricMouseDragged(with event: NSEvent) {
        guard selectedGeometricShape == .rectangle,
              let drawingLocation = drawingLocation(for: event),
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
        guard selectedGeometricShape == .rectangle else {
            return
        }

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
                annotation: rectangle.annotation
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
            trackedInkStrokes[ObjectIdentifier(activePenAnnotation)] = TrackedInkStroke(
                page: activePenPage,
                annotation: activePenAnnotation,
                points: activePenPoints,
                color: penStyle.color,
                lineWidth: penStyle.lineWidth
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
        activePenPoints = []
        hasStraightenedActivePenPath = false
        hasStandardizedActivePenShape = false
    }

    private func standardizeActivePenShapeIfNeeded() {
        guard penMode == .geometricShape,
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

    private func makeRectangleAnnotation(rect: CGRect, color: NSColor, lineWidth: CGFloat) -> PDFAnnotation {
        let annotation = PDFAnnotation(
            bounds: annotationRect(for: rect),
            forType: .square,
            withProperties: nil
        )
        annotation.color = color
        annotation.interiorColor = .clear

        let border = PDFBorder()
        border.lineWidth = lineWidth
        annotation.border = border
        annotation.contents = serializedInkStroke(points: rectanglePoints(for: rect), lineWidth: lineWidth)
        return annotation
    }

    private func annotationRect(for rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX,
            y: rect.minY,
            width: max(rect.width, 1),
            height: max(rect.height, 1)
        )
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

        rectangle.annotation.bounds = annotationRect(for: rectangle.rect)
        rectangle.annotation.color = rectangle.color
        rectangle.annotation.interiorColor = .clear

        let border = PDFBorder()
        border.lineWidth = rectangle.lineWidth
        rectangle.annotation.border = border
        rectangle.annotation.contents = serializedInkStroke(
            points: rectanglePoints(for: rectangle.rect),
            lineWidth: rectangle.lineWidth
        )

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

    private func applyUnderlineToCurrentSelection() {
        guard let selection = currentSelection else {
            return
        }

        let lineSelections = selection.selectionsByLine()
        let selectedLines = lineSelections.isEmpty ? [selection] : lineSelections
        var addedItems: [PDFAnnotationUndoItem] = []

        for lineSelection in selectedLines {
            for page in lineSelection.pages {
                let bounds = lineSelection.bounds(for: page).insetBy(dx: -1, dy: -1)

                guard bounds.width > 0, bounds.height > 0 else {
                    continue
                }

                let underlineY = bounds.minY + max(penStyle.lineWidth, 1)
                let points = [
                    CGPoint(x: bounds.minX, y: underlineY),
                    CGPoint(x: bounds.maxX, y: underlineY)
                ]
                let annotation = makeInkAnnotation(
                    page: page,
                    points: points,
                    color: penStyle.color,
                    lineWidth: penStyle.lineWidth
                )

                page.addAnnotation(annotation)
                trackedInkStrokes[ObjectIdentifier(annotation)] = TrackedInkStroke(
                    page: page,
                    annotation: annotation,
                    points: points,
                    color: penStyle.color,
                    lineWidth: penStyle.lineWidth
                )
                addedItems.append(PDFAnnotationUndoItem(
                    page: page,
                    annotation: annotation
                ))
            }
        }

        clearSelection()

        guard !addedItems.isEmpty else {
            return
        }

        annotationUndoStack.append(.addedAnnotations(addedItems))
        onDocumentModified?()
    }

    private func refreshActivePenAnnotation() {
        guard let page = activePenPage,
              activePenPoints.count > 0 else {
            return
        }

        if let activePenAnnotation = activePenAnnotation {
            page.removeAnnotation(activePenAnnotation)
        }

        let annotation = makeInkAnnotation(
            page: page,
            points: activePenPoints,
            color: penStyle.color,
            lineWidth: penStyle.lineWidth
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
            color: annotation.color,
            lineWidth: parsed.lineWidth
        )
    }

    private func serializedInkStroke(points: [CGPoint], lineWidth: CGFloat) -> String {
        let pointsString = points
            .map { "\($0.x),\($0.y)" }
            .joined(separator: ";")

        return "SimplePDFReaderInk|\(lineWidth)|\(pointsString)"
    }

    private func parseSerializedInkStroke(_ contents: String) -> (lineWidth: CGFloat, points: [CGPoint])? {
        let parts = contents.split(separator: "|", omittingEmptySubsequences: false)

        guard parts.count == 3,
              parts[0] == "SimplePDFReaderInk",
              let lineWidth = Double(parts[1]) else {
            return nil
        }

        let points = parts[2].split(separator: ";").compactMap { pair -> CGPoint? in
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

        return (CGFloat(lineWidth), points)
    }

    private func eraseInkStrokes(with event: NSEvent) {
        guard let eraserLocation = drawingLocation(for: event) else {
            return
        }

        window?.makeFirstResponder(self)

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
                let annotation = makeInkAnnotation(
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

    private func beginEraserUndoGroup() {
        activeEraserUndoGroup = EraserUndoGroup()
    }

    private func finishEraserUndoGroup() {
        guard let group = activeEraserUndoGroup else {
            return
        }

        activeEraserUndoGroup = nil

        guard !group.removedStrokes.isEmpty || !group.addedStrokes.isEmpty else {
            return
        }

        annotationUndoStack.append(.erasedStrokes(
            removedStrokes: group.removedStrokes,
            addedStrokes: group.addedStrokes
        ))
    }

    private func recordEraserUndo(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke]) {
        if activeEraserUndoGroup == nil {
            beginEraserUndoGroup()
        }

        activeEraserUndoGroup?.record(removedStrokes: removedStrokes, addedStrokes: addedStrokes)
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
        switch penMode {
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

        guard penMode == .freehand,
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
                if let activeGeometricRectangle,
                   item.annotation === activeGeometricRectangle.annotation {
                    finishActiveGeometricRectangleEditing()
                }

                item.page.removeAnnotation(item.annotation)
                trackedInkStrokes.removeValue(forKey: ObjectIdentifier(item.annotation))
            }

        case .changedGeometricRectangle(let page, let annotation, let oldRect, _):
            if var rectangle = activeGeometricRectangle,
               rectangle.page === page,
               rectangle.annotation === annotation {
                rectangle.rect = oldRect
                activeGeometricRectangle = rectangle
                refreshGeometricRectangle()
            } else {
                let lineWidth = parseSerializedInkStroke(annotation.contents ?? "")?.lineWidth ?? annotation.border?.lineWidth ?? penStyle.lineWidth
                annotation.bounds = annotationRect(for: oldRect)
                annotation.contents = serializedInkStroke(
                    points: rectanglePoints(for: oldRect),
                    lineWidth: lineWidth
                )
                trackedInkStrokes[ObjectIdentifier(annotation)] = TrackedInkStroke(
                    page: page,
                    annotation: annotation,
                    points: rectanglePoints(for: oldRect),
                    color: annotation.color,
                    lineWidth: lineWidth
                )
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
        case .pen:
            makePenCursor().set()

        case .eraser:
            makeEraserCursor().set()

        default:
            break
        }
    }

    private func makePenCursor() -> NSCursor {
        let size = NSSize(width: 4.8, height: 4.8)
        let image = NSImage(size: size)

        image.lockFocus()
        penStyle.color.setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()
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
}

private enum AnnotationUndoAction {
    case addedAnnotations([PDFAnnotationUndoItem])
    case changedGeometricRectangle(page: PDFPage, annotation: PDFAnnotation, oldRect: CGRect, newRect: CGRect)
    case erasedStrokes(removedStrokes: [TrackedInkStroke], addedStrokes: [TrackedInkStroke])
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

private struct EditableGeometricRectangle {
    let page: PDFPage
    let annotation: PDFAnnotation
    var rect: CGRect
    let color: NSColor
    let lineWidth: CGFloat
    var handleAnnotations: [PDFAnnotation]
}

private final class EraserUndoGroup {
    private(set) var removedStrokes: [TrackedInkStroke] = []
    private(set) var addedStrokes: [TrackedInkStroke] = []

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
