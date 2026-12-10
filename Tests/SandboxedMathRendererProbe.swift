import AppKit
import Darwin

@main struct SandboxedMathRendererProbe {
    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                let renderer = MathFormulaRenderer()
                for (tex, display) in [("x", false), ("K", false), ("m^2", false),
                    ("x +\ny = z", false), (#"K_{i=1}"#, false), (#"\frac{a}{b}"#, false),
                    (#"\sum_{i=1}^n i^2 = \frac{n(n+1)(2n+1)}{6}"#, true),
                    (#"\begin{pmatrix}a&b\\c&d\end{pmatrix}"#, true)] {
                    let asset = try await renderer.render(tex, display: display)
                    guard asset.isValid, let provider = CGDataProvider(data: asset.pdf as CFData),
                          let document = CGPDFDocument(provider), let page = document.page(at: 1),
                          let bitmap = CGContext(data: nil, width: 1000, height: 400, bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    else { throw ProbeError.emptyFormula }
                    bitmap.drawPDFPage(page)
                    let pixels = bitmap.data!.assumingMemoryBound(to: UInt8.self)
                    var count = 0
                    for y in 0..<bitmap.height {
                        for x in 0..<bitmap.width where pixels[y * bitmap.bytesPerRow + x * 4 + 3] != 0 { count += 1 }
                    }
                    guard count > 10 else { throw ProbeError.emptyFormula }
                    print("FORMULA", tex, "glyph pixels", count)
                }
                print("PASS: sandboxed app rendered bundled inline, display, fraction and matrix formulas")
                fflush(stdout)
                exit(EXIT_SUCCESS)
            } catch {
                print("FAIL: sandboxed app formula rendering:", error.localizedDescription)
                fflush(stdout)
                exit(EXIT_FAILURE)
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(40))
            print("FAIL: sandboxed formula probe timed out")
            fflush(stdout)
            exit(EXIT_FAILURE)
        }
        NSApp.run()
    }
    private enum ProbeError: Error { case emptyFormula }
}
