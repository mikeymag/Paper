import AppKit
import PDFKit
import CoreText

actor OCRGestureVault: OCRCredentialVault {
    private var key = "gesture-test-key"
    func setKey(_ value: String) { key = value }
    func read(for provider: OCRProvider) -> String? { key }
    func apply(_ changes: [OCRProvider: String]) {}
}

actor OCRGestureTransport: OCRHTTPTransport {
    private var delay: UInt64 = 60_000_000
    private var json = "{\"status\":true,\"res\":{\"latex\":\"E=mc^2\"}}"
    private var requests = 0
    func configure(delay: UInt64, json: String? = nil) { self.delay = delay; if let json { self.json = json } }
    func count() -> Int { requests }
    func send(_ request: URLRequest) async throws -> OCRHTTPResponse {
        requests += 1
        let result = OCRHTTPResponse(data: Data(json.utf8), statusCode: 200)
        try? await Task.sleep(nanoseconds: delay)
        return result
    }
}

@main struct OCRRecognitionRegression {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &mediaBox, nil)!
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 110, y: 445)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "E = mc²",
            attributes: [.font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.black])), context)
        context.endPDFPage()
        context.closePDF()
        let document = PDFDocument(data: data as Data)!, page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 900),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3500, y: 0))
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 1000, height: 900))
        window.contentView = view
        window.orderFront(nil)
        view.document = document
        view.scaleFactor = 1
        view.layoutDocumentView()
        try await Task.sleep(nanoseconds: 150_000_000)
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        let generalCount = NSPasteboard.general.changeCount
        clipboard.setString("previous clipboard", forType: .string)
        let transport = OCRGestureTransport(), vault = OCRGestureVault()
        let service = SimpleTeXOCRService(transport: transport)
        var config = OCRConfiguration()
        var settingsOpened = 0, modifications = 0
        view.onOCRSettingsRequested = { settingsOpened += 1 }
        view.onDocumentModified = { modifications += 1 }
        view.configureOCRRecognition(service: service, vault: vault, configuration: { config }, pasteboard: clipboard)
        view.selectedAnnotationTool = .areaSnapshot
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        func descendants(_ parent: NSView) -> [NSView] { parent.subviews.flatMap { [$0] + descendants($0) } }
        func recognize() {
            view.rightMouseDown(with: event(.rightMouseDown, view.convert(CGPoint(x: 200, y: 450), from: page)))
            let button = descendants(view).compactMap { $0 as? NSButton }.first { $0.title == "识别" }!
            button.performClick(nil)
        }
        func wait(_ predicate: () -> Bool) async throws {
            let deadline = Date(timeIntervalSinceNow: 5)
            while !predicate(), Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
            precondition(predicate(), "OCR gesture test timed out")
        }
        let start = view.convert(CGPoint(x: 100, y: 500), from: page)
        let end = view.convert(CGPoint(x: 340, y: 400), from: page)
        view.mouseDown(with: event(.leftMouseDown, start))
        view.mouseDragged(with: event(.leftMouseDragged, end))
        view.mouseUp(with: event(.leftMouseUp, end))
        let bounds = view.selectedRegion!.bounds
        recognize()
        recognize()
        precondition(view.ocrRecognitionState == .recognizing && view.selectedRegion?.bounds == bounds)
        try await wait { view.ocrRecognitionState == .copied }
        let count = await transport.count()
        precondition(count == 1, "Repeated clicks during recognition must not issue duplicate requests")
        precondition(clipboard.string(forType: .string) == "$E=mc^2$")
        precondition(view.selectedRegion?.bounds == bounds && modifications == 0 && page.annotations.isEmpty)

        await transport.configure(delay: 20_000_000, json: "{\"status\":true,\"res\":{}}")
        let beforeFailure = clipboard.changeCount
        recognize()
        try await wait { if case .failed = view.ocrRecognitionState { return true }; return false }
        precondition(clipboard.changeCount == beforeFailure, "Failed OCR must preserve the previous clipboard")
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-ocr-error-layout.png"))

        await vault.setKey("")
        recognize()
        try await wait { if case .failed(_, true) = view.ocrRecognitionState { return true }; return false }
        let settingsButton = descendants(view).compactMap { $0 as? NSButton }.first { $0.title == "OCR API 设置" }!
        let point = view.convert(CGPoint(x: settingsButton.bounds.midX, y: settingsButton.bounds.midY), from: settingsButton)
        precondition(view.hitTest(view.convert(point, to: view.superview)) === settingsButton,
                     "Lasso hit routing must allow OCR status controls")
        settingsButton.performClick(nil)
        precondition(settingsOpened == 1 && view.ocrRecognitionState == .idle && view.selectedRegion?.bounds == bounds)

        await vault.setKey("gesture-test-key")
        await transport.configure(delay: 300_000_000, json: "{\"status\":true,\"res\":{\"latex\":\"E=mc^2\"}}")
        recognize()
        let cancelButton = descendants(view).compactMap { $0 as? NSButton }.first { $0.toolTip == "取消识别" }!
        let cancelPoint = view.convert(CGPoint(x: 11, y: 11), from: cancelButton)
        precondition(view.hitTest(view.convert(cancelPoint, to: view.superview)) === cancelButton)
        let beforeCancel = clipboard.changeCount
        cancelButton.performClick(nil)
        try await Task.sleep(nanoseconds: 400_000_000)
        precondition(view.ocrRecognitionState == .idle && clipboard.changeCount == beforeCancel && view.selectedRegion?.bounds == bounds)

        config.provider = .gemini
        let beforeUnsupported = await transport.count()
        recognize()
        precondition(view.ocrRecognitionState == .failed(OCRRecognitionError.unsupportedProvider.localizedDescription, needsSettings: true))
        let afterUnsupported = await transport.count()
        precondition(afterUnsupported == beforeUnsupported)
        config.provider = .simpletex
        recognize()
        try await Task.sleep(nanoseconds: 20_000_000)
        view.prepareForDocumentChange()
        view.document = PDFDocument(data: data as Data)
        try await Task.sleep(nanoseconds: 400_000_000)
        precondition(view.ocrRecognitionState == .idle && clipboard.changeCount == beforeCancel,
                     "Document switches must cancel requests and suppress stale results")

        view.document = document
        view.scaleFactor = 0.35
        view.layoutDocumentView()
        try await Task.sleep(nanoseconds: 50_000_000)
        let snapshot = PDFRegionSnapshot.capture(PDFRegionSelection(page: page, bounds: bounds), in: view, minimumPageResolution: 3)!
        precondition(snapshot.cgImage!.width >= 719 && snapshot.cgImage!.height >= 299,
                     "OCR images must remain readable even when the PDF is zoomed out")
        let pixels = NSBitmapImageRep(cgImage: snapshot.cgImage!)
        var darkPixels = 0
        for x in stride(from: 0, to: pixels.pixelsWide, by: 2) {
            for y in stride(from: 0, to: pixels.pixelsHigh, by: 2) {
                if pixels.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!.redComponent < 0.4 { darkPixels += 1 }
            }
        }
        precondition(darkPixels > 50, "OCR captures must contain the actual formula instead of a blank PDF viewport")
        let detached = OCRRecognitionController(host: view, service: service, vault: vault, pasteboard: clipboard)
        detached.recognize(snapshot)
        window.orderOut(nil)
        try await Task.sleep(nanoseconds: 400_000_000)
        precondition(detached.state == .idle && clipboard.changeCount == beforeCancel,
                     "A hidden or closed reader must not copy a late OCR result")
        precondition(NSPasteboard.general.changeCount == generalCount && modifications == 0 && page.annotations.isEmpty)
        print("PASS: real lasso action to mocked SimpleTeX request to clipboard, duplicate prevention, preserved selection/PDF, status hit routing, failure/cancel/settings, unsupported providers, stale-result suppression and zoom-independent OCR capture")
    }
}
