import SwiftUI
import AppKit

struct RegionFavoritesView: View {
    @ObservedObject var library: RegionFavoriteLibrary
    let documentURL: URL?
    let dismissSignal: Int

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Menu {
                    ForEach(RegionFavoriteSort.allCases, id: \.rawValue) { sort in
                        Button { library.setSort(sort) } label: {
                            if library.sort == sort { Label(sort.title, systemImage: "checkmark") }
                            else { Text(sort.title) }
                        }
                    }
                } label: { Image(systemName: "arrow.up.arrow.down").frame(width: 22, height: 22) }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("排序方式")
                .disabled(documentURL == nil)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            Divider()
            RegionFavoriteTable(library: library, documentURL: documentURL, revision: library.revision, dismissSignal: dismissSignal)
        }
        .background(Color(NSColor.controlBackgroundColor))
        .alert("套索收藏", isPresented: Binding(get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } })) {
            Button("确定") { library.errorMessage = nil }
        } message: { Text(library.errorMessage ?? "") }
    }
}

final class RegionFavoriteTableView: NSTableView {
    var library: RegionFavoriteLibrary?
    var renameSelected: (() -> Void)?
    var deleteSelected: (() -> Void)?
    var copySelected: (() -> Bool)?
    var copyPasteboard: NSPasteboard = .general
    var onWidthChanged: ((CGFloat) -> Void)?
    private var copyMonitor: Any?
    private var ownsCopyShortcut = false
    override var undoManager: UndoManager? { library?.undoManager }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let copyMonitor { NSEvent.removeMonitor(copyMonitor) }
        copyMonitor = nil
        resetCopyFocus()
        guard window != nil else { return }
        copyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            if event.type == .keyDown {
                // SwiftUI may change the first responder after the table selects a row.
                guard self.ownsCopyShortcut, !(window.firstResponder is NSTextView) else { return event }
                return self.handleCopy(event) ? nil : event
            }
            let point = self.convert(event.locationInWindow, from: nil)
            let hit = window.contentView?.hitTest(event.locationInWindow)
            self.ownsCopyShortcut = self.row(at: point) >= 0 &&
                (hit === self || hit?.isDescendant(of: self) == true)
            return event
        }
    }

    deinit {
        if let copyMonitor { NSEvent.removeMonitor(copyMonitor) }
    }

    func resetCopyFocus() { ownsCopyShortcut = false }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onWidthChanged?(newSize.width)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let clicked = row(at: convert(event.locationInWindow, from: nil))
        guard clicked >= 0 else { return nil }
        selectRowIndexes(IndexSet(integer: clicked), byExtendingSelection: false)
        window?.makeFirstResponder(self)
        let menu = NSMenu()
        for (title, action) in [("重命名", #selector(renameItem(_:))), ("删除", #selector(removeItem(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func renameItem(_ sender: Any?) { renameSelected?() }
    @objc private func removeItem(_ sender: Any?) { deleteSelected?() }

    override func keyDown(with event: NSEvent) {
        if handleCopy(event) { return }
        if handleUndo(event) { return }
        if event.keyCode == 51 || event.keyCode == 117 { deleteSelected?(); return }
        if event.keyCode == 36 || event.keyCode == 76 { renameSelected?(); return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, handleCopy(event) || handleUndo(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    @objc func copy(_ sender: Any?) { _ = copySelected?() }

    private func handleCopy(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
              event.charactersIgnoringModifiers?.lowercased() == "c" else { return false }
        return copySelected?() == true
    }

    private func handleUndo(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]) == .command,
              event.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
        if event.modifierFlags.contains(.shift) { library?.undoManager.redo() }
        else { library?.undoManager.undo() }
        return true
    }
}

final class RegionFavoriteRenameField: NSTextField {
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

final class RegionFavoriteCell: NSTableCellView {
    var itemID: UUID?
    let image = NSImageView()
    let title = RegionFavoriteRenameField()
    let page = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        image.imageScaling = .scaleProportionallyUpOrDown
        image.wantsLayer = true
        image.layer?.backgroundColor = NSColor.white.cgColor
        image.layer?.borderColor = NSColor.separatorColor.cgColor
        image.layer?.borderWidth = 1
        image.layer?.cornerRadius = 3
        title.isBezeled = false
        title.drawsBackground = false
        title.isEditable = false
        title.isSelectable = false
        title.font = .systemFont(ofSize: 14)
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        page.font = .systemFont(ofSize: 11)
        page.textColor = .secondaryLabelColor
        page.alignment = .right
        addSubview(image)
        addSubview(title)
        addSubview(page)
    }
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        image.frame = CGRect(x: 9, y: 28, width: max(1, bounds.width - 18), height: max(1, bounds.height - 32))
        title.frame = CGRect(x: 9, y: 3, width: max(1, bounds.width - 47), height: 22)
        page.frame = CGRect(x: bounds.width - 34, y: 5, width: 25, height: 18)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if title.isEditable, title.frame.contains(local) { return super.hitTest(point) }
        return nil
    }
}

struct RegionFavoriteTable: NSViewRepresentable {
    let library: RegionFavoriteLibrary
    let documentURL: URL?
    let revision: Int
    let dismissSignal: Int

    func makeCoordinator() -> Coordinator { Coordinator(library: library) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let table = RegionFavoriteTableView()
        table.headerView = nil
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 6)
        table.rowHeight = 148
        table.selectionHighlightStyle = .regular
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("image"))
        column.minWidth = 100
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.previewItem(_:))
        table.setDraggingSourceOperationMask(.copy, forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.library = library
        table.renameSelected = { [weak coordinator = context.coordinator] in coordinator?.beginRename() }
        table.deleteSelected = { [weak coordinator = context.coordinator] in coordinator?.deleteItem() }
        table.copySelected = { [weak coordinator = context.coordinator] in coordinator?.copyItem() == true }
        table.onWidthChanged = { [weak coordinator = context.coordinator] width in coordinator?.updateWidth(width) }
        context.coordinator.table = table
        scroll.documentView = table
        context.coordinator.update(self)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) { context.coordinator.update(self) }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.finishRename()
        coordinator.preview.close()
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        let library: RegionFavoriteLibrary
        weak var table: RegionFavoriteTableView?
        let preview = RegionFavoritePreviewController()
        private(set) var items: [RegionFavoriteItem] = []
        private var documentURL: URL?
        private var revision = -1
        private var dismissSignal = -1
        private weak var editingField: RegionFavoriteRenameField?
        private var editingID: UUID?
        private var isUpdating = false

        init(library: RegionFavoriteLibrary) { self.library = library }

        func update(_ view: RegionFavoriteTable) {
            guard let table else { return }
            isUpdating = true
            defer { isUpdating = false }
            let switched = documentURL != view.documentURL
            if switched || dismissSignal != view.dismissSignal {
                finishRename()
                preview.close()
                dismissSignal = view.dismissSignal
            }
            guard switched || revision != view.revision else { return }
            finishRename()
            let selectedID = selectedItem?.id
            let previousRow = table.selectedRow
            if revision != -1 { preview.close() }
            documentURL = view.documentURL
            revision = view.revision
            items = library.items(for: documentURL)
            table.reloadData()
            if !switched, let selectedID {
                let row = items.firstIndex(where: { $0.id == selectedID }) ?? min(previousRow, items.count - 1)
                if row >= 0 { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
            } else {
                table.resetCopyFocus()
                table.deselectAll(nil)
                table.enclosingScrollView?.contentView.scroll(to: .zero)
            }
        }

        func updateWidth(_ width: CGFloat) {
            guard let table else { return }
            let height = min(140, max(72, (width - 20) * 0.6)) + 30
            guard abs(table.rowHeight - height) > 0.5 else { return }
            table.rowHeight = height
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<items.count))
        }

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard editingID == nil, items.indices.contains(row) else { return nil }
            return library.storedSnapshot(items[row])?.pasteboardItem()
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            RegionFavoriteRowView()
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard items.indices.contains(row) else { return nil }
            let item = items[row]
            let identifier = NSUserInterfaceItemIdentifier("regionFavorite")
            let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? RegionFavoriteCell ?? RegionFavoriteCell()
            cell.identifier = identifier
            cell.itemID = item.id
            cell.title.stringValue = item.title
            cell.title.isEditable = false
            cell.title.delegate = self
            cell.page.stringValue = String(item.pageNumber)
            cell.image.image = nil
            library.loadThumbnail(item) { [weak cell] image in
                if cell?.itemID == item.id { cell?.image.image = image }
            }
            return cell
        }

        private var selectedItem: RegionFavoriteItem? {
            guard let table, items.indices.contains(table.selectedRow) else { return nil }
            return items[table.selectedRow]
        }

        func copyItem() -> Bool {
            guard editingID == nil, let item = selectedItem, let table else { return false }
            if library.storedSnapshot(item)?.copy(to: table.copyPasteboard) != true { NSSound.beep() }
            return true
        }

        @objc func previewItem(_ sender: Any?) {
            finishRename()
            guard let table, items.indices.contains(table.clickedRow), let window = table.window else { return }
            let item = items[table.clickedRow]
            let rowRect = table.rect(ofRow: table.clickedRow)
            let screenRect = window.convertToScreen(table.convert(rowRect, to: nil))
            preview.open(item, library: library, anchor: screenRect, screen: window.screen)
        }

        func beginRename() {
            finishRename()
            preview.close()
            guard let table, let item = selectedItem,
                  let cell = table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true) as? RegionFavoriteCell else { return }
            editingID = item.id
            editingField = cell.title
            cell.title.isEditable = true
            cell.title.isSelectable = true
            cell.title.isBezeled = true
            cell.title.focusRingType = .none
            cell.title.onCancel = { [weak self] in self?.finishRename(cancel: true) }
            cell.title.selectText(nil)
        }

        func finishRename(cancel: Bool = false) {
            guard let id = editingID, let field = editingField else { return }
            let title = field.stringValue
            editingID = nil
            editingField = nil
            field.isEditable = false
            field.isSelectable = false
            field.isBezeled = false
            field.onCancel = nil
            table?.window?.makeFirstResponder(table)
            if !cancel {
                if isUpdating { DispatchQueue.main.async { self.library.rename(id, to: title) } }
                else { library.rename(id, to: title) }
            }
            if let item = items.first(where: { $0.id == id }), cancel || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                field.stringValue = item.title
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) { finishRename() }

        func tableViewSelectionDidChange(_ notification: Notification) {
            if editingID != selectedItem?.id { finishRename() }
            preview.close()
        }

        func deleteItem() {
            finishRename()
            preview.close()
            if let item = selectedItem { library.delete(item.id) }
        }
    }
}

private final class RegionFavoriteRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.systemBlue.setStroke()
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 5, yRadius: 5)
        outline.lineWidth = 1.5
        outline.stroke()
    }
}
