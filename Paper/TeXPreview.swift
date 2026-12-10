import AppKit

struct PDFFileRevision: Equatable, Sendable {
    private let inode: UInt64
    private let modified: Date
    private let size: Int

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.inode == rhs.inode && lhs.modified == rhs.modified && lhs.size == rhs.size
    }

    nonisolated init?(url: URL) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let number = attrs[.systemFileNumber] as? NSNumber,
              let date = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? Int, size > 0 else { return nil }
        inode = number.uint64Value
        modified = date
        self.size = size
    }

    nonisolated func readCompletePDF(at url: URL) -> Data? {
        // Keep an independent copy: some engines truncate and rewrite the existing inode.
        guard let data = try? Data(contentsOf: url), data.count == size, Self(url: url) == self,
              data.prefix(5) == Data("%PDF-".utf8), data.suffix(4096).range(of: Data("%%EOF".utf8)) != nil,
              let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider), document.numberOfPages > 0 else { return nil }
        return data
    }

}

final class PDFLivePreview {
    private let url: URL
    private var task: Task<Void, Never>?
    private var canReload: (() -> Bool)?
    private var apply: ((Data) -> Bool)?
    private(set) var loadedRevision: PDFFileRevision?

    init(url: URL) { self.url = url }

    func start(from initial: PDFFileRevision?,
               canReload: @escaping () -> Bool,
               apply: @escaping (Data) -> Bool) {
        stop()
        loadedRevision = initial
        self.canReload = canReload
        self.apply = apply
        let url = url
        task = Task { @MainActor [weak self] in
            var seen: PDFFileRevision?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled else { return }
                let candidate = await Task.detached(priority: .utility) { PDFFileRevision(url: url) }.value
                guard !Task.isCancelled else { return }
                defer { seen = candidate }
                guard let candidate, candidate == seen, self?.shouldInstall(candidate) == true else { continue }
                let data = await Task.detached(priority: .utility) { candidate.readCompletePDF(at: url) }.value
                guard !Task.isCancelled, let data else { continue }
                _ = self?.install(data, revision: candidate)
            }
        }
    }

    private func shouldInstall(_ revision: PDFFileRevision) -> Bool {
        loadedRevision != revision && canReload?() == true
    }

    private func install(_ data: Data, revision: PDFFileRevision) -> Bool {
        if loadedRevision == revision { return true }
        guard shouldInstall(revision), PDFFileRevision(url: url) == revision, apply?(data) == true else { return false }
        loadedRevision = revision
        return true
    }

    func didSave() {
        loadedRevision = PDFFileRevision(url: url)
    }

    func stop() {
        task?.cancel()
        task = nil
        canReload = nil
        apply = nil
    }

    deinit {
        task?.cancel()
    }
}

// Keep the Open Document URLs alive for the lifetime of the PDF tab.
final class PDFFileAccess {
    private let scoped: [URL]

    init(_ urls: [URL]) { scoped = urls.filter { $0.startAccessingSecurityScopedResource() } }

    deinit { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
}
