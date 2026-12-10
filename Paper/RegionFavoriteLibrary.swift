import AppKit
import Combine
import ImageIO

enum RegionFavoriteSort: String, Codable, CaseIterable {
    case page, time
    var title: String { self == .page ? "按页面" : "按时间" }
}

struct RegionFavoriteItem: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    let pageNumber: Int
    let sequence: Int64
    let createdAt: Date
    let pointSize: CGSize
}

private struct RegionFavoriteDocument: Codable {
    let id: UUID
    var path: String
    var fileIdentity: String?
    var bookmark: Data?
    var nextNumber = 1
    var items: [RegionFavoriteItem] = []
}

private struct RegionFavoriteIndex: Codable {
    var version = 1
    var nextSequence: Int64 = 1
    var sort: RegionFavoriteSort = .page
    var documents: [RegionFavoriteDocument] = []
}

final class RegionFavoriteLibrary: ObservableObject {
    static let shared = RegionFavoriteLibrary()
    @Published private(set) var revision = 0
    @Published var errorMessage: String?
    let undoManager = UndoManager()
    private var index = RegionFavoriteIndex()
    private let root: URL
    private let queue = DispatchQueue(label: "com.paper.region-favorites", qos: .utility)
    private let thumbnails = NSCache<NSUUID, NSImage>()
    private var isWritable = true
    private var pendingCaptures = 0
    private var flushWaiters: [() -> Void] = []
    private(set) var unsavedError: String?

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BodhiPDF/RegionFavorites", isDirectory: true)
        thumbnails.totalCostLimit = 12_000_000
        undoManager.groupsByEvent = false
        let url = self.root.appendingPathComponent("index.json")
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                let data = try Data(contentsOf: url)
                guard data.count <= 16_000_000 else { throw CocoaError(.fileReadCorruptFile) }
                index = try JSONDecoder().decode(RegionFavoriteIndex.self, from: data)
                guard index.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
            } catch {
                isWritable = false
                errorMessage = "无法读取套索收藏库。原有文件已保留。\n\(error.localizedDescription)"
            }
        }
    }

    var sort: RegionFavoriteSort { index.sort }

    func items(for url: URL?) -> [RegionFavoriteItem] {
        guard let url, let position = documentPosition(for: url) else { return [] }
        return index.documents[position].items.sorted {
            if index.sort == .page, $0.pageNumber != $1.pageNumber { return $0.pageNumber < $1.pageNumber }
            return $0.sequence < $1.sequence
        }
    }

    func setSort(_ value: RegionFavoriteSort) {
        guard isWritable, value != index.sort else { return }
        index.sort = value
        changed()
    }

    func registerDocument(_ url: URL) {
        guard isWritable, let position = documentPosition(for: url) else { return }
        let path = url.standardizedFileURL.path
        let identity = Self.identity(for: url)
        guard index.documents[position].path != path || index.documents[position].fileIdentity != identity else { return }
        index.documents[position].path = path
        index.documents[position].fileIdentity = identity
        index.documents[position].bookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        changed()
    }

    func relocateDocument(from oldURL: URL, to newURL: URL) {
        guard isWritable, let position = documentPosition(for: oldURL) else { return }
        index.documents[position].path = newURL.standardizedFileURL.path
        index.documents[position].fileIdentity = Self.identity(for: newURL)
        index.documents[position].bookmark = try? newURL.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        changed()
    }

    func add(_ snapshot: PDFRegionSnapshot, url: URL, pageNumber: Int, completion: (() -> Void)? = nil) {
        guard isWritable, snapshot.isValid, pageNumber > 0 else { return }
        let id = UUID(), root = root
        let identity = Self.identity(for: url)
        let bookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        let createdAt = Date()
        pendingCaptures += 1
        // Images and thumbnails are written off the main thread before publishing the item.
        queue.async {
            do {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try snapshot.png.write(to: root.appendingPathComponent("\(id).png"), options: .atomic)
                if let source = CGImageSourceCreateWithData(snapshot.png as CFData, nil),
                   let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                    kCGImageSourceCreateThumbnailWithTransform: true
                   ] as CFDictionary), let data = PDFRegionSnapshot.encodePNG(thumb, pointSize: snapshot.pointSize) {
                    try data.write(to: root.appendingPathComponent("\(id)-thumb.png"), options: .atomic)
                }
                DispatchQueue.main.async {
                    defer { self.captureFinished() }
                    guard self.isWritable else { return }
                    let position: Int
                    if let existing = self.documentPosition(for: url) ?? self.index.documents.firstIndex(where: {
                        identity != nil && $0.fileIdentity == identity
                    }) { position = existing }
                    else {
                        self.index.documents.append(RegionFavoriteDocument(id: UUID(), path: url.standardizedFileURL.path,
                            fileIdentity: identity, bookmark: bookmark))
                        position = self.index.documents.count - 1
                    }
                    let item = RegionFavoriteItem(id: id, title: String(self.index.documents[position].nextNumber),
                        pageNumber: pageNumber, sequence: self.index.nextSequence, createdAt: createdAt, pointSize: snapshot.pointSize)
                    self.index.nextSequence += 1
                    self.index.documents[position].nextNumber += 1
                    self.index.documents[position].items.append(item)
                    self.changed()
                    completion?()
                }
            } catch { DispatchQueue.main.async { self.report(error); self.captureFinished() } }
        }
    }

    func rename(_ id: UUID, to title: String) {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isWritable, !value.isEmpty, let (document, item) = itemPosition(id),
              index.documents[document].items[item].title != value else { return }
        let before = index.documents[document].items[item].title
        index.documents[document].items[item].title = value
        recordUndo(name: "重命名套索收藏") { $0.rename(id, to: before) }
        changed()
    }

    func delete(_ id: UUID) {
        guard isWritable, let (document, item) = itemPosition(id) else { return }
        let removed = index.documents[document].items[item]
        let documentID = index.documents[document].id
        index.documents[document].items.remove(at: item)
        // Keep image files so undo can restore the original pixels without rereading the PDF.
        recordUndo(name: "删除套索收藏") { $0.restore(removed, documentID: documentID) }
        changed()
    }

    private func restore(_ item: RegionFavoriteItem, documentID: UUID) {
        guard isWritable, itemPosition(item.id) == nil,
              let position = index.documents.firstIndex(where: { $0.id == documentID }) else { return }
        index.documents[position].items.append(item)
        recordUndo(name: "删除套索收藏") { $0.delete(item.id) }
        changed()
    }

    private func recordUndo(name: String, action: @escaping (RegionFavoriteLibrary) -> Void) {
        let group = !undoManager.isUndoing && !undoManager.isRedoing
        if group { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self, handler: action)
        undoManager.setActionName(name)
        if group { undoManager.endUndoGrouping() }
    }

    private func itemPosition(_ id: UUID) -> (Int, Int)? {
        for document in index.documents.indices {
            if let item = index.documents[document].items.firstIndex(where: { $0.id == id }) { return (document, item) }
        }
        return nil
    }

    private func documentPosition(for url: URL) -> Int? {
        let path = url.standardizedFileURL.path
        if let position = index.documents.firstIndex(where: { $0.path == path }) { return position }
        if let identity = Self.identity(for: url), let position = index.documents.firstIndex(where: { $0.fileIdentity == identity }) { return position }
        return index.documents.firstIndex { document in
            guard let bookmark = document.bookmark else { return false }
            var stale = false
            return (try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                relativeTo: nil, bookmarkDataIsStale: &stale).standardizedFileURL.path) == path
        }
    }

    private static func identity(for url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let volume = attributes[.systemNumber] as? NSNumber, let file = attributes[.systemFileNumber] as? NSNumber else { return nil }
        return "\(volume):\(file)"
    }

    private func changed() {
        revision += 1
        guard isWritable, let data = try? JSONEncoder().encode(index) else { return }
        let root = root
        let version = revision
        queue.async {
            do {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try data.write(to: root.appendingPathComponent("index.json"), options: .atomic)
                DispatchQueue.main.async { if self.revision == version { self.unsavedError = nil } }
            } catch { DispatchQueue.main.async { self.report(error) } }
        }
    }

    private func report(_ error: Error) {
        let message = "套索收藏保存失败。\n\(error.localizedDescription)"
        unsavedError = message
        errorMessage = message
    }

    func loadThumbnail(_ item: RegionFavoriteItem, completion: @escaping (NSImage?) -> Void) {
        if let cached = thumbnails.object(forKey: item.id as NSUUID) { completion(cached); return }
        let url = root.appendingPathComponent("\(item.id)-thumb.png")
        queue.async {
            var data = try? Data(contentsOf: url)
            if data == nil,
               let original = try? Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent("\(item.id).png")),
               let source = CGImageSourceCreateWithData(original as CFData, nil),
               let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                   kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceThumbnailMaxPixelSize: 512,
                   kCGImageSourceCreateThumbnailWithTransform: true
               ] as CFDictionary) {
                data = PDFRegionSnapshot.encodePNG(thumbnail, pointSize: item.pointSize)
            }
            let thumbnailData = data
            DispatchQueue.main.async {
                let image = thumbnailData.flatMap { NSImage(data: $0) }
                if let image { self.thumbnails.setObject(image, forKey: item.id as NSUUID, cost: 512 * 512 * 4) }
                completion(image)
            }
        }
    }

    func loadSnapshot(_ item: RegionFavoriteItem, completion: @escaping (PDFRegionSnapshot?) -> Void) {
        let url = root.appendingPathComponent("\(item.id).png")
        queue.async {
            let data = try? Data(contentsOf: url)
            let snapshot = data.map { PDFRegionSnapshot(png: $0, pointSize: item.pointSize) }
            let valid = snapshot?.isValid == true ? snapshot : nil
            DispatchQueue.main.async {
                if valid == nil { self.errorMessage = "无法读取这张套索收藏图片。" }
                completion(valid)
            }
        }
    }

    func storedSnapshot(_ item: RegionFavoriteItem) -> PDFRegionSnapshot? {
        let url = root.appendingPathComponent("\(item.id).png")
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return PDFRegionSnapshot(png: data, pointSize: item.pointSize)
    }

    private func captureFinished() {
        pendingCaptures -= 1
        guard pendingCaptures == 0 else { return }
        let waiters = flushWaiters
        flushWaiters.removeAll()
        waiters.forEach { flush(completion: $0) }
    }

    func flush(completion: @escaping () -> Void) {
        guard pendingCaptures == 0 else { flushWaiters.append(completion); return }
        let version = revision
        queue.async {
            DispatchQueue.main.async {
                if self.pendingCaptures > 0 || self.revision != version { self.flush(completion: completion) }
                else { completion() }
            }
        }
    }
}
