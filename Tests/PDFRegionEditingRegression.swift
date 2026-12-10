import AppKit
import PDFKit
import QuartzCore

@main struct PDFRegionEditingRegression {
    @MainActor static func main() {
        _ = NSApplication.shared
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 850),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3000, y: 0))
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 1100, height: 850))
        window.contentView = view
        view.document = document
        view.displayMode = .singlePageContinuous
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        view.scaleFactor = 1
        window.orderFront(nil)
        view.layoutDocumentView()
        let controller = PDFRegionSelectionController(pdfView: view)
        let original = CGRect(x: 100, y: 350, width: 300, height: 200)
        func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1)) }
        settle()
        func event(at point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        func down(at point: CGPoint) {
            controller.observeMouseDown(with: event(at: point))
            controller.begin(at: point)
        }
        func click(_ point: CGPoint) {
            let position = view.convert(point, from: page)
            down(at: position)
            controller.end(at: position)
        }
        func drag(_ start: CGPoint, _ end: CGPoint) {
            down(at: view.convert(start, from: page))
            controller.drag(to: view.convert(end, from: page))
            controller.end(at: view.convert(end, from: page))
        }
        func reset() {
            controller.clear()
            drag(CGPoint(x: 100, y: 550), CGPoint(x: 400, y: 350))
            precondition(controller.selection != nil, "Creation failed at scale \(view.scaleFactor), rotation \(page.rotation)")
            assertBounds(original)
        }
        func assertBounds(_ expected: CGRect) {
            let actual = controller.selection!.bounds
            precondition(abs(actual.minX - expected.minX) < 0.001 && abs(actual.minY - expected.minY) < 0.001 &&
                         abs(actual.width - expected.width) < 0.001 && abs(actual.height - expected.height) < 0.001,
                         "Region mismatch: \(actual) != \(expected)")
        }
        func showMenu() {
            controller.showMenu(at: view.convert(CGPoint(x: 250, y: 450), from: page))
            precondition(controller.isMenuVisible)
        }
        reset()
        let center = view.convert(CGPoint(x: 250, y: 450), from: page)
        precondition(controller.cursor(at: center) === NSCursor.openHand)
        click(CGPoint(x: 220, y: 420))
        assertBounds(original)
        showMenu()
        click(CGPoint(x: 220, y: 420))
        precondition(!controller.isMenuVisible)
        assertBounds(original)
        showMenu()
        drag(CGPoint(x: 500, y: 650), CGPoint(x: 510, y: 660))
        precondition(!controller.isMenuVisible)
        assertBounds(original)
        click(CGPoint(x: 500, y: 650))
        precondition(controller.selection == nil, "The second outside click must clear, not start a new rectangle")
        reset()
        var actions: [PDFRegionSelectionAction] = []
        controller.onAction = { action, region in
            precondition(region.page === page && region.bounds == original)
            actions.append(action)
        }
        for (index, action) in PDFRegionSelectionAction.allCases.enumerated() {
            showMenu()
            let menuPoint = CGPoint(x: center.x - 56 + CGFloat(index) * 56, y: center.y + 21)
            let button = controller.menuHitTest(at: menuPoint) as! NSButton
            controller.observeMouseDown(with: event(at: menuPoint))
            button.performClick(nil)
            precondition(actions.last == action && !controller.isMenuVisible)
            assertBounds(original)
        }
        showMenu()
        controller.observeMouseDown(with: event(at: CGPoint(x: -20, y: 20)))
        precondition(!controller.isMenuVisible)
        assertBounds(original)
        controller.observeMouseDown(with: event(at: CGPoint(x: -20, y: 20)))
        precondition(controller.selection == nil, "Clicks outside the PDF viewport follow the same two-step rule")
        reset()
        down(at: center)
        precondition(controller.cursor(at: center) === NSCursor.closedHand)
        controller.drag(to: view.convert(CGPoint(x: 300, y: 425), from: page))
        controller.end(at: view.convert(CGPoint(x: 300, y: 425), from: page))
        assertBounds(CGRect(x: 150, y: 325, width: 300, height: 200))
        drag(CGPoint(x: 300, y: 425), CGPoint(x: -500, y: -500))
        assertBounds(CGRect(x: 0, y: 0, width: 300, height: 200))
        for (start, end, expected) in [
            (CGPoint(x: 100, y: 350), CGPoint(x: 80, y: 320), CGRect(x: 80, y: 320, width: 320, height: 230)),
            (CGPoint(x: 400, y: 350), CGPoint(x: 430, y: 320), CGRect(x: 100, y: 320, width: 330, height: 230)),
            (CGPoint(x: 100, y: 550), CGPoint(x: 80, y: 590), CGRect(x: 80, y: 350, width: 320, height: 240)),
            (CGPoint(x: 400, y: 550), CGPoint(x: 430, y: 590), CGRect(x: 100, y: 350, width: 330, height: 240))
        ] {
            reset()
            drag(start, end)
            assertBounds(expected)
        }
        reset()
        drag(CGPoint(x: 406, y: 550), CGPoint(x: 436, y: 590))
        assertBounds(CGRect(x: 100, y: 350, width: 330, height: 240))
        reset()
        drag(CGPoint(x: 400, y: 550), CGPoint(x: 50, y: 300))
        assertBounds(CGRect(x: 50, y: 300, width: 50, height: 50))
        reset()
        drag(CGPoint(x: 400, y: 550), CGPoint(x: 100, y: 350))
        assertBounds(CGRect(x: 100, y: 350, width: 8, height: 8))
        reset()
        let start = ProcessInfo.processInfo.systemUptime
        down(at: center)
        for index in 0..<2000 {
            let offset = CGFloat(index % 60)
            controller.drag(to: view.convert(CGPoint(x: 250 + offset, y: 450 + offset / 2), from: page))
        }
        controller.end(at: center)
        assertBounds(original)
        print("Region gesture stress seconds:", ProcessInfo.processInfo.systemUptime - start)
        view.scaleFactor = 1.25
        settle()
        reset()
        let handle = view.convert(CGPoint(x: 400, y: 550), from: page)
        down(at: CGPoint(x: handle.x + 6, y: handle.y))
        let target = view.convert(CGPoint(x: 430, y: 590), from: page)
        controller.end(at: CGPoint(x: target.x + 6, y: target.y))
        assertBounds(CGRect(x: 100, y: 350, width: 330, height: 240))
        view.scaleFactor = 1
        page.rotation = 90
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        settle()
        reset()
        drag(CGPoint(x: 400, y: 550), CGPoint(x: 430, y: 590))
        assertBounds(CGRect(x: 100, y: 350, width: 330, height: 240))
        let layers = view.subviews.flatMap { $0.layer?.sublayers ?? [] }.compactMap { $0 as? CAShapeLayer }
        let handles = layers.first { $0.fillColor == NSColor.white.cgColor && $0.strokeColor == NSColor.black.cgColor }!
        var circles = 0
        handles.path!.applyWithBlock { if $0.pointee.type == .moveToPoint { circles += 1 } }
        precondition(circles == 4 && handles.lineWidth == 1, "Four white circles with black borders must be visible")
        controller.clear()
        precondition(page.annotations.isEmpty)
        window.orderOut(nil)
        print("PASS: menu-aware outside clicks, persistent menu actions/inside clicks, whole-region dragging, all four corner handles, tolerant hit areas without jumps, minimum size/crossing/page clamping, zoom/rotation, fixed-size white/black handles and 2000 drag updates; no PDF changes")
    }
}
