import AppKit

@main struct MathLayoutRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        var completed = false
        var failure: Error?
        Task { @MainActor in
            do { try await exercise() } catch { failure = error }
            completed = true
        }
        let deadline = Date(timeIntervalSinceNow: 120)
        while !completed && Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        precondition(completed, "Math layout regression timed out")
        if let failure { throw failure }
    }

    @MainActor static func exercise() async throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Paper/MathResources.bundle/Contents/Resources")
        let renderer = MathFormulaRenderer(resourceURL: resources)
        let long = (1...80).map { "x_{\($0)}" }.joined(separator: "+")
        let cases: [(String, String, Bool)] = [
            ("plain variable", "x", false), ("simple expression", "a+b=c", false),
            ("capital", "K", false), ("subscript", "K_{i=1}", false),
            ("superscript", "m^2", false), ("relation", #"A\subseteq B"#, false),
            ("source newline", "x +\ny = z", false), ("long expression", long, false),
            ("explicit line break", #"x+y=z\\a+b=c"#, true),
            ("aligned", #"\begin{aligned}x+y&=z\\a+b&=c\end{aligned}"#, true)
        ]
        var failures: [String] = []
        var assets: [String: MathFormulaAsset] = [:]
        for (name, tex, display) in cases {
            do {
                let asset = try await renderer.render(tex, display: display)
                precondition(asset.isValid)
                assets[name] = asset
                print("METRICS", name, asset.width, asset.height, asset.descent)
            } catch {
                failures.append(name)
                print("FAIL", name, error.localizedDescription)
            }
        }
        fflush(stdout)
        guard failures.isEmpty else { throw RegressionError.failedCases(failures) }

        let input = "English $x$ and $a+b=c$ across a long paragraph. " +
            String(repeating: "The text continues naturally. ", count: 12) +
            "\nA new line with $K_{i=1}$ and $m^2$.\n" + #"\[\begin{aligned}x+y&=z\\a+b&=c\end{aligned}\]"#
        let source = LiteralTextAnnotationRenderer().render(input, style: TextBoxStyle(color: .black, fontSize: 20))
        let text = try await TextMarkup.render(source, fontSize: 20, maximumWidth: 320, renderer: renderer)
        precondition(TextMarkup.restoreSource(text).string == input)
        var count = 0
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if value is MathTextAttachment { count += 1 }
        }
        precondition(count == 5, "Long, wrapped, multiline paragraphs must convert every formula")

        let sample = NSMutableAttributedString(string: "")
        for size: CGFloat in [12, 20, 32] {
            let font = NSFont.systemFont(ofSize: size)
            let row = LiteralTextAnnotationRenderer().render("English $x+y=z$ text $K_{i=1}$ and $m^2$.\n",
                style: TextBoxStyle(color: .black, fontSize: size))
            let rendered = try await TextMarkup.render(row, fontSize: size, maximumWidth: 680, renderer: renderer)
            let layout = TextAnnotationLayout(text: rendered, maximumWidth: 680, fontSize: size)
            let baseline = layout.manager.location(forGlyphAt: 0).y
            rendered.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
                guard let formula = value as? MathTextAttachment else { return }
                let scale = formula.size.height / formula.asset.height
                precondition(abs(scale - size * MathTextAttachment.fontScale / MathFormulaAsset.referenceFontSize) < 0.001)
                let glyphs = layout.manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                let rect = layout.manager.boundingRect(forGlyphRange: glyphs, in: layout.container)
                let axis = rect.maxY - (formula.asset.descent + MathFormulaAsset.referenceFontSize * 0.25) * rect.height / formula.asset.height
                let targetAxis = baseline - font.capHeight / 2 + MathTextAttachment.baselineDrop
                print("AXIS", size, axis, "target center", targetAxis,
                      "rect", rect, "size", formula.size, "descent", formula.descent, "baseline", baseline)
                fflush(stdout)
                precondition(abs(axis - targetAxis) < 1.1,
                             "Formula placement must preserve the slight downward optical adjustment at every font size")
            }
            sample.append(rendered)
        }
        sample.append(try await TextMarkup.render(LiteralTextAnnotationRenderer().render(
            #"中文与 English $\frac{a+b}{c}$ 以及 $\sum_{i=1}^{n} i$ 同行。"# + "\n" +
            #"\[\begin{aligned}x+y&=z\\a+b&=c\end{aligned}\]"#,
            style: TextBoxStyle(color: .black, fontSize: 20)), fontSize: 20, maximumWidth: 680, renderer: renderer))
        let layout = TextAnnotationLayout(text: sample, maximumWidth: 680, fontSize: 20)
        let editor = TextAnnotationPresentation.makeEditor(maximumWidth: 680)
        editor.textStorage!.setAttributedString(sample)
        editor.isEditable = false
        editor.isSelectable = false
        editor.drawsBackground = true
        editor.backgroundColor = .white
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -3000, y: 0), size: layout.size),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = editor
        editor.frame = CGRect(origin: .zero, size: layout.size)
        window.orderFront(nil)
        editor.layoutManager!.ensureLayout(for: editor.textContainer!)
        let bitmap = editor.bitmapImageRepForCachingDisplay(in: editor.bounds)!
        editor.cacheDisplay(in: editor.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-math-layout.png"))
        window.orderOut(nil)
        let longAsset = assets["long expression"]!
        let page = CGPDFDocument(CGDataProvider(data: longAsset.pdf as CFData)!)!.page(at: 1)!
        let context = CGContext(data: nil, width: Int(ceil(longAsset.width)), height: Int(ceil(longAsset.height)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.drawPDFPage(page)
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        var tailGlyphs = 0
        for y in 0..<context.height {
            for x in (context.width - 80)..<context.width where pixels[y * context.bytesPerRow + x * 4 + 3] > 20 { tailGlyphs += 1 }
        }
        precondition(tailGlyphs > 10, "Long formulas must not be clipped at the web view's viewport width")
        let constrained = MathTextAttachment(source: "$" + long + "$", display: false, asset: longAsset,
            fontSize: 20, color: .black, maximumWidth: 320)
        precondition(constrained.size.width <= 320.001 && constrained.descent.isFinite)
        print("PASS: simple/long/multiline formulas, nonclipped export, English alignment at 12/20/32pt, proportional sizing and exact source restoration")
    }

    private enum RegressionError: Error { case failedCases([String]) }
}
