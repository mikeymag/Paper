import AppKit
import CoreText
import Darwin

// This opt-in test makes exactly one cloud request using a generated image, never a user's PDF.
@main struct OCRLiveSmokeTest {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        do {
            let vault = KeychainOCRCredentialVault()
            print("Reading the saved SimpleTeX credential; its value will not be printed.")
            guard let key = try await vault.read(for: .simpletex), !key.isEmpty else {
                print("SKIP: no saved SimpleTeX UAT; no cloud request was made.")
                exit(2)
            }
            let context = CGContext(data: nil, width: 1200, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 1200, height: 240))
            context.textPosition = CGPoint(x: 50, y: 85)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "E = mc²", attributes:
                [.font: NSFont(name: "TimesNewRomanPSMT", size: 90) ?? NSFont.systemFont(ofSize: 90),
                 .foregroundColor: NSColor.black])), context)
            let png = PDFRegionSnapshot.encodePNG(context.makeImage()!, pointSize: CGSize(width: 600, height: 120))!
            try png.write(to: URL(fileURLWithPath: "/tmp/Paper-ocr-live-test.png"))
            print("Sending one generated E = mc² image to the official SimpleTeX formula API.")
            let result = try await SimpleTeXOCRService().recognize(png: png,
                configuration: .init(formulaFormat: .bare), apiKey: key)
            print("PASS: real SimpleTeX response received. Recognized TeX: \(result)")
        } catch let error as OCRRecognitionError {
            print("FAIL: \(error.localizedDescription)")
            exit(1)
        } catch let error as OCRCredentialError {
            print("BLOCKED: \(error.localizedDescription); no credential value was printed.")
            exit(1)
        } catch {
            print("FAIL: the live test could not complete; no credential value was printed.")
            exit(1)
        }
    }
}
