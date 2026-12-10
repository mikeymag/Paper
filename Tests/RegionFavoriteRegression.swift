import AppKit
import SwiftUI

@main struct RegionFavoriteRegression {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Paper-favorites-test-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let firstURL = root.appendingPathComponent("First.pdf"), secondURL = root.appendingPathComponent("Second.pdf")
        try Data("first PDF".utf8).write(to: firstURL)
        try Data("second PDF".utf8).write(to: secondURL)
        let pixels = CGContext(data: nil, width: 600, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        pixels.setFillColor(NSColor.systemBlue.cgColor)
        pixels.fill(CGRect(x: 0, y: 0, width: 600, height: 300))
        let image = pixels.makeImage()!
        let snapshot = PDFRegionSnapshot(png: PDFRegionSnapshot.encodePNG(image, pointSize: CGSize(width: 300, height: 150))!,
            pointSize: CGSize(width: 300, height: 150))
        let library = RegionFavoriteLibrary(root: root.appendingPathComponent("Library"))
        func wait(_ predicate: () -> Bool) {
            let deadline = Date(timeIntervalSinceNow: 10)
            while !predicate(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
            precondition(predicate(), "Timed out waiting for favorites I/O")
        }
        func add(_ url: URL, page: Int) {
            var done = false
            library.add(snapshot, url: url, pageNumber: page) { done = true }
            wait { done }
        }
        func flush() {
            var done = false
            library.flush { done = true }
            wait { done }
        }
        var firstCapture = false, earlyFlush = false
        library.add(snapshot, url: firstURL, pageNumber: 5) { firstCapture = true }
        library.flush { earlyFlush = true }
        wait { earlyFlush }
        precondition(firstCapture)
        let earlyReopen = RegionFavoriteLibrary(root: root.appendingPathComponent("Library"))
        precondition(earlyReopen.items(for: firstURL).count == 1, "Quit must wait for pending capture metadata and image writes")
        add(firstURL, page: 2)
        add(secondURL, page: 1)
        precondition(library.items(for: firstURL).map(\.title) == ["2", "1"])
        precondition(library.items(for: secondURL).map(\.title) == ["1"])
        precondition(library.items(for: nil).isEmpty)
        library.setSort(.time)
        let original = library.items(for: firstURL)[0]
        library.rename(original.id, to: "A theorem")
        add(firstURL, page: 1)
        library.undoManager.undo()
        precondition(library.items(for: firstURL)[0].title == "1" && library.items(for: firstURL).count == 3,
                     "Undoing a rename must not discard a later capture")
        library.undoManager.redo()
        precondition(library.items(for: firstURL)[0].title == "A theorem")
        library.delete(original.id)
        precondition(library.items(for: firstURL).count == 2)
        library.undoManager.undo()
        precondition(library.items(for: firstURL)[0].id == original.id)
        library.undoManager.redo()
        library.undoManager.undo()
        flush()
        let reopened = RegionFavoriteLibrary(root: root.appendingPathComponent("Library"))
        precondition(reopened.items(for: firstURL).map(\.id) == library.items(for: firstURL).map(\.id))
        var loaded: PDFRegionSnapshot?
        reopened.loadSnapshot(original) { loaded = $0 }
        wait { loaded != nil }
        precondition(loaded!.png == snapshot.png)
        let renamedURL = root.appendingPathComponent("Renamed.pdf")
        try FileManager.default.moveItem(at: firstURL, to: renamedURL)
        library.registerDocument(renamedURL)
        precondition(library.items(for: renamedURL).count == 3, "An external file rename must retain that PDF's captures")
        try Data("atomically replaced PDF".utf8).write(to: renamedURL, options: .atomic)
        library.registerDocument(renamedURL)
        precondition(library.items(for: renamedURL).count == 3)
        library.setSort(.page)
        precondition(library.items(for: renamedURL).map(\.pageNumber) == [1, 2, 5])
        flush()
        let finalStore = RegionFavoriteLibrary(root: root.appendingPathComponent("Library"))
        precondition(finalStore.items(for: renamedURL).map(\.pageNumber) == [1, 2, 5])
        precondition(finalStore.errorMessage == nil)

        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
        window.setFrameOrigin(CGPoint(x: -3400, y: 0))
        let host = NSHostingView(rootView: RegionFavoritesView(library: library, documentURL: renamedURL, dismissSignal: 0))
        window.contentView = host
        window.orderFront(nil)
        func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
        var table: RegionFavoriteTableView?
        wait { table = descendants(host).compactMap { $0 as? RegionFavoriteTableView }.first; return table?.numberOfRows == 3 }
        let list = table!
        let rightClick = NSEvent.mouseEvent(with: .rightMouseDown,
            location: list.convert(CGPoint(x: 12, y: list.rect(ofRow: 0).midY), to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
        precondition(list.menu(for: rightClick)?.items.map(\.title) == ["重命名", "删除"])
        func key(_ code: UInt16, _ character: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)!
        }
        list.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        window.makeFirstResponder(list)
        let sidebarClipboard = NSPasteboard.withUniqueName()
        defer { sidebarClipboard.releaseGlobally() }
        list.copyPasteboard = sidebarClipboard
        precondition(list.performKeyEquivalent(with: key(8, "c", .command)))
        precondition(PDFRegionSnapshot.read(from: sidebarClipboard)?.snapshot.png == snapshot.png)
        let writer = (list.dataSource as! RegionFavoriteTable.Coordinator).tableView(list, pasteboardWriterForRow: 0)!
        sidebarClipboard.clearContents()
        precondition(sidebarClipboard.writeObjects([writer]))
        precondition(PDFRegionSnapshot.read(from: sidebarClipboard)?.snapshot.png == snapshot.png)
        list.keyDown(with: key(36, "\r"))
        let cell = list.view(atColumn: 0, row: 0, makeIfNecessary: true) as! RegionFavoriteCell
        precondition(cell.title.isEditable, "Return should edit the selected item's title")
        cell.title.stringValue = "Renamed in sidebar"
        (list.delegate as! RegionFavoriteTable.Coordinator).finishRename()
        wait { library.items(for: renamedURL)[0].title == "Renamed in sidebar" }
        list.keyDown(with: key(51, "\u{7f}"))
        wait { list.numberOfRows == 2 }
        list.keyDown(with: key(6, "z", .command))
        wait { list.numberOfRows == 3 }
        list.keyDown(with: key(6, "z", .command))
        wait { library.items(for: renamedURL)[0].title == "3" }
        host.rootView = RegionFavoritesView(library: library, documentURL: secondURL, dismissSignal: 0)
        wait { list.numberOfRows == 1 }
        host.rootView = RegionFavoritesView(library: library, documentURL: renamedURL, dismissSignal: 0)
        wait { list.numberOfRows == 3 }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        host.layoutSubtreeIfNeeded()
        let representation = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: representation)
        try representation.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-region-favorites-sidebar.png"))

        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        let imageView = RegionFavoritePreviewImage(frame: CGRect(x: 0, y: 0, width: 300, height: 150), snapshot: snapshot, image: snapshot.image!)
        imageView.copyPasteboard = clipboard
        let doubleClick = NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 20, y: 20), modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 2, pressure: 0)!
        imageView.mouseDown(with: doubleClick)
        precondition(PDFRegionSnapshot.read(from: clipboard)?.snapshot.png == snapshot.png)
        precondition(library.items(for: renamedURL).count == 3)
        let preview = RegionFavoritePreviewController()
        preview.open(library.items(for: renamedURL)[0], library: library,
            anchor: CGRect(x: 100, y: 450, width: 220, height: 140), screen: NSScreen.main)
        var previewPanel: NSPanel?
        wait {
            previewPanel = NSApp.windows.compactMap { $0 as? NSPanel }.first {
                $0.isVisible && $0.contentView?.subviews.contains(where: { $0 is RegionFavoritePreviewImage }) == true
            }
            return previewPanel != nil
        }
        precondition(previewPanel!.frame.size == CGSize(width: 308, height: 158), "Preview should use the capture's actual display size")
        let previewContent = previewPanel!.contentView!
        let previewBitmap = previewContent.bitmapImageRepForCachingDisplay(in: previewContent.bounds)!
        previewContent.cacheDisplay(in: previewContent.bounds, to: previewBitmap)
        try previewBitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/Paper-region-favorite-preview.png"))
        preview.close()
        precondition(!previewPanel!.isVisible)
        window.orderOut(nil)
        flush()
        let blockedRoot = root.appendingPathComponent("NotADirectory")
        try Data("fixture".utf8).write(to: blockedRoot)
        let failedStore = RegionFavoriteLibrary(root: blockedRoot)
        var failedFlush = false
        failedStore.add(snapshot, url: secondURL, pageNumber: 1)
        failedStore.flush { failedFlush = true }
        wait { failedFlush }
        precondition(failedStore.items(for: secondURL).isEmpty && failedStore.unsavedError != nil)
        failedStore.errorMessage = nil
        precondition(failedStore.unsavedError != nil, "Dismissing a failed-write alert must not mark data as saved")
        let corruptRoot = root.appendingPathComponent("CorruptLibrary")
        try FileManager.default.createDirectory(at: corruptRoot, withIntermediateDirectories: true)
        let corruptData = Data("not valid JSON".utf8)
        let corruptIndex = corruptRoot.appendingPathComponent("index.json")
        try corruptData.write(to: corruptIndex)
        let corruptStore = RegionFavoriteLibrary(root: corruptRoot)
        corruptStore.add(snapshot, url: secondURL, pageNumber: 1)
        let retainedIndex = try Data(contentsOf: corruptIndex)
        precondition(corruptStore.errorMessage != nil && retainedIndex == corruptData,
                     "Invalid library metadata must be reported and preserved, not overwritten")
        print("PASS: per-PDF favorites, page/time ordering, restart persistence, file rename and atomic save, rename/delete undo and redo, sidebar keys and tab switching, preview clipboard copy")
    }
}
