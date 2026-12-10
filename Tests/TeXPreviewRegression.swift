import AppKit
import PDFKit

@main struct TeXPreviewRegression {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        try await verify(enginePath: ProcessInfo.processInfo.environment["PAPER_PDFLATEX"] ?? "/Library/TeX/texbin/pdflatex",
                         documentClass: "article", before: "Before the rebuild.", after: "Freshly compiled in the same window.")
        try await verify(enginePath: ProcessInfo.processInfo.environment["PAPER_XELATEX"] ?? "/Library/TeX/texbin/xelatex",
                         documentClass: "ctexart", before: "编译前的中文内容。", after: "重新编译后的中文内容。")
        try verifyWriteProtection()
    }

    @MainActor private static func verifyWriteProtection() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("original.pdf")
        let copy = root.appendingPathComponent("copy.pdf")
        let document = PDFDocument()
        let image = NSImage(size: NSSize(width: 80, height: 60), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill(); return true
        }
        let page = PDFPage(image: image)!
        document.insert(page, at: 0)
        try PDFDocumentStore.write(document, to: original)
        let revision = PDFFileRevision(url: original)!
        page.addAnnotation(PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 20, height: 20), forType: .circle, withProperties: nil))
        try PDFDocumentStore.write(document, to: original, replacing: revision)
        precondition(PDFDocument(url: original)?.page(at: 0)?.annotations.count == 1)
        let updated = try Data(contentsOf: original)
        do {
            try PDFDocumentStore.write(document, to: original, replacing: revision)
            preconditionFailure("A stale document must not overwrite a newer one.")
        } catch PDFDocumentStore.WriteError.changedOnDisk {}
        let unchanged = try Data(contentsOf: original)
        precondition(unchanged == updated)
        do {
            try PDFDocumentStore.write(document, to: root.appendingPathComponent("missing/file.pdf"))
            preconditionFailure("A failed write must not report success.")
        } catch let error as CocoaError { precondition(error.code != .fileWriteUnknown || !error.localizedDescription.isEmpty) }
        try PDFDocumentStore.write(document, to: copy)
        precondition(PDFDocument(url: copy)?.page(at: 0)?.annotations.count == 1)
        print("PASS: annotation writes, invalid destinations, conflict protection and Save As")
    }

    @MainActor private static func verify(enginePath: String, documentClass: String, before: String, after: String) async throws {
        guard FileManager.default.isExecutableFile(atPath: enginePath) else { return }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("ordinary.pdf")
        let engine = URL(fileURLWithPath: enginePath)
        func compile(_ phrase: String) throws {
            let tex = "\\documentclass{\(documentClass)}\n\\begin{document}\nFirst page.\\newpage\n\(phrase)\n\\end{document}\n"
            try tex.write(to: root.appendingPathComponent("ordinary.tex"), atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = engine
            process.currentDirectoryURL = root
            process.arguments = ["-interaction=batchmode", "-halt-on-error", "ordinary.tex"]
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            precondition(process.terminationStatus == 0)
        }
        try compile(before)
        precondition(!FileManager.default.fileExists(atPath: root.appendingPathComponent("ordinary.synctex.gz").path))
        let initial = PDFFileRevision(url: file)!
        let view = TrackingPDFView(frame: CGRect(x: 0, y: 0, width: 700, height: 500))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderBack(nil)
        view.document = PDFDocument(data: initial.readCompletePDF(at: file)!)!
        view.displayMode = .singlePageContinuous
        view.scaleFactor = 1.5
        view.go(to: view.document!.page(at: 1)!)
        var allowed = false
        var refreshes = 0
        let watch = PDFLivePreview(url: file)
        watch.start(from: initial, canReload: { allowed }) { bytes in
            guard let document = PDFDocument(data: bytes) else { return false }
            view.reloadPreservingViewport(document)
            refreshes += 1
            return true
        }
        try compile(after)
        try await Task.sleep(for: .milliseconds(770))
        precondition(refreshes == 0)
        allowed = true
        try await Task.sleep(for: .milliseconds(770))
        let actual = view.document?.page(at: 1)?.string ?? ""
        precondition(refreshes == 1 && actual.filter { !$0.isWhitespace }.contains(after.filter { !$0.isWhitespace }), actual)
        precondition(view.window === window && view.currentPage === view.document?.page(at: 1))
        precondition(abs(view.scaleFactor - 1.5) < 0.01)
        precondition(!view.subviews.contains(where: { $0 is SyncLocationMarker }))
        watch.stop()
        window.close()
        print("PASS: \(engine.lastPathComponent) with \(documentClass), PDF refresh without SyncTeX, viewport and unsaved edit protection")
    }
}
