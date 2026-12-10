import Foundation
import PDFKit

enum PDFDocumentStore {
    enum WriteError: LocalizedError {
        case changedOnDisk
        case invalidDocument

        var errorDescription: String? {
            switch self {
            case .changedOnDisk: return "磁盘上的 PDF 已被替换或改动。请用“另存为”保留批注，不会覆盖磁盘上的版本。"
            case .invalidDocument: return "无法生成完整的 PDF。原文件和当前批注都已保留。"
            }
        }
    }

    static func write(_ document: PDFDocument, to url: URL, replacing expected: PDFFileRevision? = nil) throws {
        if let expected, PDFFileRevision(url: url) != expected { throw WriteError.changedOnDisk }
        guard let data = document.dataRepresentation(),
              let provider = CGDataProvider(data: data as CFData), let pdf = CGPDFDocument(provider),
              pdf.numberOfPages == document.pageCount, pdf.numberOfPages > 0 else { throw WriteError.invalidDocument }
        let manager = FileManager.default
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            result = Result {
                // Use a replacement directory: a sandbox grant to one file need not include its siblings.
                let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
                defer { try? manager.removeItem(at: staging) }
                let temporary = staging.appendingPathComponent("Document.pdf")
                try data.write(to: temporary)
                if let expected, PDFFileRevision(url: target) != expected { throw WriteError.changedOnDisk }
                if manager.fileExists(atPath: target.path) {
                    _ = try manager.replaceItemAt(target, withItemAt: temporary)
                } else {
                    try manager.moveItem(at: temporary, to: target)
                }
            }
        }
        if let coordinationError { throw coordinationError }
        try (result ?? .failure(WriteError.invalidDocument)).get()
    }
}
