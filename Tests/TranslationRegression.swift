import AppKit
import PDFKit

@main struct TranslationRegression {
    private struct MockBaiduTransport: OCRHTTPTransport {
        func send(_ request: URLRequest) async throws -> OCRHTTPResponse {
            precondition(request.url?.host == "fanyi-api.baidu.com" && request.httpMethod == "POST")
            return OCRHTTPResponse(data: Data(#"{"error_code":0,"data":{"trans_result":[{"dst":"阅读是一种乐趣。"}]}}"#.utf8),
                                   statusCode: 200)
        }
    }

    static func main() async throws {
        let english = try TranslationInput("  Reading\n is a pleasure. ")
        let chinese = try TranslationInput("阅读是一种乐趣。")
        let mixed = try TranslationInput("这本 PDF is easy to read.")
        precondition(english.text == "Reading is a pleasure." && english.source == "en" && english.target == "zh")
        precondition(chinese.source == "zh" && chinese.target == "en")
        precondition(mixed.isMixed && mixed.source == "en" && mixed.target == "zh")
        let input = try TranslationInput("apple")
        let request = try BaiduTranslationService.makeRequest(input, provider: .baiduText,
            credentials: TranslationCredentials(appID: "2015063000000001", apiKey: "12345678"),
            salt: "1435660288")
        let body = String(decoding: request.httpBody!, as: UTF8.self)
        precondition(body.contains("sign=f89f9594663708c1605f3d736d01d2d4") && !body.contains("12345678"))
        let model = try BaiduTranslationService.makeRequest(mixed, provider: .baiduModel,
            credentials: TranslationCredentials(apiKey: "mock-test-key"))
        precondition(model.value(forHTTPHeaderField: "Authorization") == "Bearer mock-test-key")
        let fields = try JSONDecoder().decode([String: String].self, from: model.httpBody!)
        precondition(fields["to"] == "zh" && fields["reference"] != nil && fields["q"] == mixed.text)
        func response(_ json: String, status: Int = 200) -> OCRHTTPResponse {
            OCRHTTPResponse(data: Data(json.utf8), statusCode: status)
        }
        let plain = try BaiduTranslationService.decode(response(#"{"trans_result":[{"dst":"阅读是一种乐趣。"}]}"#))
        let nested = try BaiduTranslationService.decode(response(#"{"error_code":0,"data":{"trans_result":[{"dst":"A"},{"dst":"B"}]}}"#))
        precondition(plain == "阅读是一种乐趣。" && nested == "A\nB")
        do {
            _ = try BaiduTranslationService.decode(response(#"{"error_code":52003,"error_msg":"service not enabled","data":null}"#))
            preconditionFailure("Disabled services must not produce a translation")
        } catch TranslationError.notEnabled {}

        _ = NSApplication.shared
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("Paper-Translation-Local-Test.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 600, height: 730)
        let pdf = CGContext(path as CFURL, mediaBox: &mediaBox, nil)!
        pdf.beginPDFPage(nil)
        let graphics = NSGraphicsContext(cgContext: pdf, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        (english.text as NSString).draw(at: CGPoint(x: 75, y: 560), withAttributes: [.font: NSFont.systemFont(ofSize: 25)])
        (chinese.text as NSString).draw(at: CGPoint(x: 75, y: 497), withAttributes: [.font: NSFont.systemFont(ofSize: 25)])
        (mixed.text as NSString).draw(at: CGPoint(x: 75, y: 434), withAttributes: [.font: NSFont.systemFont(ofSize: 25)])
        NSGraphicsContext.restoreGraphicsState()
        pdf.endPDFPage()
        pdf.closePDF()
        let document = PDFDocument(url: path)!
        let page = document.page(at: 0)!
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 720),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let view = TrackingPDFView(frame: window.contentView!.bounds)
        window.contentView = view
        view.document = document
        view.autoScales = true
        view.layoutDocumentView()
        view.layoutSubtreeIfNeeded()
        let selection = document.findString(english.text).first!
        view.setCurrentSelection(selection, animate: false)
        let rect = selection.bounds(for: page)
        func menu(at point: CGPoint) -> NSMenu? {
            let location = view.convert(view.convert(point, from: page), to: nil)
            let event = NSEvent.mouseEvent(with: .rightMouseDown, location: location,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)!
            return view.menu(for: event)
        }
        let item = menu(at: CGPoint(x: rect.midX, y: rect.midY))?.item(withTitle: "翻译")
        precondition(item?.target === view, "Translate menu must target the selected PDF text")
        precondition(menu(at: CGPoint(x: rect.midX, y: rect.midY))?.items.map(\.title) == ["翻译"])
        precondition(menu(at: CGPoint(x: 500, y: 350)) == nil)
        view.clearSelection()
        precondition(menu(at: CGPoint(x: rect.midX, y: rect.midY)) == nil)
        let translator = BaiduTranslationService(transport: MockBaiduTransport())
        let result = try await translator.translate(english.text, provider: .baiduModel,
                                                     credentials: TranslationCredentials(apiKey: "mock-test-key"))
        precondition(result == "阅读是一种乐趣。")
        print("PASS: direction rules, Baidu signature and bearer request, response decoding, service errors and PDF selection menu")
    }
}
