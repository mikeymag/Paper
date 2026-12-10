import AppKit
import WebKit

struct MathFormulaAsset: Codable {
    let pdf: Data
    let width: CGFloat
    let height: CGFloat
    let descent: CGFloat
    static let referenceFontSize: CGFloat = 20

    var isValid: Bool {
        !pdf.isEmpty && pdf.count <= 4_000_000 && width.isFinite && height.isFinite && descent.isFinite &&
        width > 0 && width <= 32_000 && height > 0 && height <= 32_000 && descent >= 0 && descent < height
    }
}

final class MathFormulaRenderer: NSObject, WKNavigationDelegate {
    static var shared = MathFormulaRenderer()
    private let resourceURL: URL?
    private var webView: WKWebView?
    private var ready = false
    private var pending: [Request] = []
    private var active: Request?
    private var timeout: Task<Void, Never>?
    private let cache = NSCache<NSString, CachedAsset>()

    init(resourceURL: URL? = nil) {
        self.resourceURL = resourceURL ?? Bundle.main.url(forResource: "MathResources", withExtension: "bundle")
            .flatMap { Bundle(url: $0)?.resourceURL }
        super.init()
        cache.countLimit = 256
        cache.totalCostLimit = 16_000_000
    }

    func render(_ source: String, display: Bool) async throws -> MathFormulaAsset {
        try Task.checkCancellation()
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, source.utf8.count <= 16_384 else {
            throw RenderError.invalidFormula
        }
        let key = "\(display)|\(source)"
        if let cached = cache.object(forKey: key as NSString) { return cached.value }
        return try await withCheckedThrowingContinuation { continuation in
            pending.append(Request(source: source, display: display, key: key, continuation: continuation))
            startNext()
        }
    }

    private func startNext() {
        guard active == nil, !pending.isEmpty else { return }
        let request = pending.removeFirst()
        active = request
        if let cached = cache.object(forKey: request.key as NSString) {
            complete(request, with: .success(cached.value))
            return
        }
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, self.active === request else { return }
            self.webView?.stopLoading()
            self.webView?.navigationDelegate = nil
            self.webView = nil
            self.ready = false
            self.complete(request, with: .failure(RenderError.timeout))
        }
        if ready { renderActive(request); return }
        guard let resourceURL, FileManager.default.fileExists(atPath: resourceURL.appendingPathComponent("renderer.html").path) else {
            complete(request, with: .failure(RenderError.missingResources))
            return
        }
        if webView == nil {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 2048, height: 1024), configuration: config)
            web.underPageBackgroundColor = .clear
            web.navigationDelegate = self
            webView = web
            web.loadFileURL(resourceURL.appendingPathComponent("renderer.html"), allowingReadAccessTo: resourceURL)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard self.webView === webView else { return }
        ready = true
        if let active { renderActive(active) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = navigationAction.request.url?.standardizedFileURL ==
            resourceURL?.appendingPathComponent("renderer.html").standardizedFileURL
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failLoading(webView, error: error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failLoading(webView, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failLoading(webView, error: RenderError.processTerminated)
    }

    private func failLoading(_ web: WKWebView, error: Error) {
        guard webView === web else { return }
        web.navigationDelegate = nil
        webView = nil
        ready = false
        if let active {
            if isProcessTermination(error), active.recoveryAttempts == 0 {
                // Retry once with a fresh process, never repeatedly reload a failing engine.
                timeout?.cancel()
                timeout = nil
                active.recoveryAttempts += 1
                self.active = nil
                pending.insert(active, at: 0)
                startNext()
            } else { complete(active, with: .failure(error)) }
        }
    }

    private func isProcessTermination(_ error: Error) -> Bool {
        if case .processTerminated? = error as? RenderError { return true }
        let error = error as NSError
        return error.domain == WKErrorDomain && error.code == WKError.webContentProcessTerminated.rawValue
    }

    private func renderFailed(_ error: Error, request: Request, webView: WKWebView) {
        guard active === request, self.webView === webView else { return }
        if isProcessTermination(error) { failLoading(webView, error: error) }
        else { complete(request, with: .failure(error)) }
    }

    private func renderActive(_ request: Request) {
        guard let webView, active === request else { return }
        webView.callAsyncJavaScript("return await window.renderFormula(source, display);",
            arguments: ["source": request.source, "display": request.display], in: nil, in: .page, completionHandler: { [weak self] result in
            guard let self, self.active === request, self.webView === webView else { return }
            do {
                guard let values = try result.get() as? [String: Double],
                      let x = values["x"], let y = values["y"], let width = values["width"],
                      let height = values["height"], let descent = values["descent"],
                      [x, y, width, height, descent].allSatisfy(\.isFinite),
                      width > 0, height > 0, width <= 32_000, height <= 32_000 else { throw RenderError.invalidFormula }
                let config = WKPDFConfiguration()
                config.allowTransparentBackground = true
                config.rect = CGRect(x: x, y: y, width: width, height: height)
                webView.createPDF(configuration: config) { [weak self] result in
                    guard let self, self.active === request, self.webView === webView else { return }
                    do {
                        let asset = MathFormulaAsset(pdf: try result.get(), width: width, height: height,
                                                     descent: max(0, min(descent, height - 0.01)))
                        guard asset.isValid else { throw RenderError.invalidFormula }
                        self.cache.setObject(CachedAsset(asset), forKey: request.key as NSString, cost: asset.pdf.count)
                        self.complete(request, with: .success(asset))
                    } catch { self.renderFailed(error, request: request, webView: webView) }
                }
            } catch { self.renderFailed(error, request: request, webView: webView) }
        })
    }

    private func complete(_ request: Request, with result: Result<MathFormulaAsset, Error>) {
        guard active === request else { return }
        timeout?.cancel()
        timeout = nil
        active = nil
        request.continuation.resume(with: result)
        startNext()
    }

    private final class Request {
        let source: String
        let display: Bool
        let key: String
        let continuation: CheckedContinuation<MathFormulaAsset, Error>
        var recoveryAttempts = 0
        init(source: String, display: Bool, key: String, continuation: CheckedContinuation<MathFormulaAsset, Error>) {
            self.source = source; self.display = display; self.key = key; self.continuation = continuation
        }
    }
    private final class CachedAsset: NSObject {
        let value: MathFormulaAsset
        init(_ value: MathFormulaAsset) { self.value = value }
    }
    private enum RenderError: LocalizedError {
        case invalidFormula, missingResources, timeout, processTerminated
        var errorDescription: String? {
            switch self {
            case .invalidFormula: "公式内容为空、无效或过大。"
            case .missingResources: "无法加载本地公式资源，请重新启动阅读器后再试。"
            case .timeout: "公式渲染超时，请稍后重试。"
            case .processTerminated: "公式渲染组件未能启动或意外停止，请重新启动阅读器后再试。"
            }
        }
    }
}
