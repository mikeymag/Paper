//
//  PDFKitView.swift
//  SimplePDFReader
//

import SwiftUI
import PDFKit

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument

    @Binding var zoomCommand: ZoomCommand
    @Binding var pageCommand: PageCommand

    @Binding var currentPageNumber: Int
    @Binding var totalPageCount: Int

    let onPageChanged: (Int, Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = TrackingPDFView()

        pdfView.document = document
        pdfView.onNavigationJump = { previousPageNumber, currentPageNumber in
            DispatchQueue.main.async {
                context.coordinator.parent?.onPageChanged(previousPageNumber, currentPageNumber)
            }
        }

        // 页面显示方式：连续纵向滚动
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = NSColor.windowBackgroundColor

        // 设置缩放范围
        pdfView.minScaleFactor = 0.10
        pdfView.maxScaleFactor = 8.00

        // 初始自动适应窗口
        pdfView.autoScales = true

        context.coordinator.pdfView = pdfView
        context.coordinator.parent = self
        context.coordinator.startObservingPageChanges()

        updatePageInfo(from: pdfView, context: context)

        return pdfView
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        context.coordinator.parent = self

        if pdfView.document !== document {
            pdfView.document = document
            pdfView.minScaleFactor = 0.10
            pdfView.maxScaleFactor = 8.00
            pdfView.autoScales = true

            updatePageInfo(from: pdfView, context: context)
        }

        handleZoomCommand(pdfView, context: context)
        handlePageCommand(pdfView, context: context)
    }

    private func handleZoomCommand(_ pdfView: PDFView, context: Context) {
        guard zoomCommand.id != context.coordinator.lastHandledZoomCommandID else {
            return
        }

        context.coordinator.lastHandledZoomCommandID = zoomCommand.id

        switch zoomCommand.action {
        case .none:
            break

        case .zoomIn:
            pdfView.autoScales = false
            let newScale = pdfView.scaleFactor * 1.1
            pdfView.scaleFactor = min(newScale, pdfView.maxScaleFactor)

        case .zoomOut:
            pdfView.autoScales = false
            let newScale = pdfView.scaleFactor / 1.1
            pdfView.scaleFactor = max(newScale, pdfView.minScaleFactor)

        case .fitWidth:
            pdfView.autoScales = true
        }

        updatePageInfo(from: pdfView, context: context)
    }

    private func handlePageCommand(_ pdfView: PDFView, context: Context) {
        guard pageCommand.id != context.coordinator.lastHandledPageCommandID else {
            return
        }

        context.coordinator.lastHandledPageCommandID = pageCommand.id

        switch pageCommand.action {
        case .none:
            break

        case .goToPage:
            let targetIndex = pageCommand.pageNumber - 1

            guard targetIndex >= 0,
                  targetIndex < document.pageCount,
                  let targetPage = document.page(at: targetIndex) else {
                return
            }

            if let trackingPDFView = pdfView as? TrackingPDFView {
                trackingPDFView.suppressesNextNavigationHistory = !pageCommand.recordsHistory
            }

            pdfView.go(to: targetPage)
            updatePageInfo(from: pdfView, context: context)
        }
    }

    private func updatePageInfo(from pdfView: PDFView, context: Context) {
        guard let document = pdfView.document else {
            DispatchQueue.main.async {
                self.currentPageNumber = 0
                self.totalPageCount = 0
            }
            return
        }

        let total = document.pageCount

        var current = 1
        if let currentPage = pdfView.currentPage {
            current = document.index(for: currentPage) + 1
        }

        DispatchQueue.main.async {
            self.currentPageNumber = current
            self.totalPageCount = total
        }
    }

    class Coordinator {
        weak var pdfView: PDFView?
        var parent: PDFKitView?

        var lastHandledZoomCommandID: Int = -1
        var lastHandledPageCommandID: Int = -1

        private var isObserving: Bool = false

        func startObservingPageChanges() {
            guard let pdfView = pdfView, !isObserving else {
                return
            }

            NotificationCenter.default.addObserver(
                self,
                selector: #selector(pageChanged),
                name: Notification.Name.PDFViewPageChanged,
                object: pdfView
            )

            isObserving = true
        }

        @objc private func pageChanged() {
            guard let pdfView = pdfView,
                  let document = pdfView.document,
                  let currentPage = pdfView.currentPage else {
                return
            }

            let current = document.index(for: currentPage) + 1
            let total = document.pageCount

            DispatchQueue.main.async {
                self.parent?.currentPageNumber = current
                self.parent?.totalPageCount = total
            }
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }
}

final class TrackingPDFView: PDFView {
    var onNavigationJump: ((Int, Int) -> Void)?
    var suppressesNextNavigationHistory: Bool = false

    private var isTrackingNavigation: Bool = false

    override func go(to page: PDFPage) {
        performTrackedNavigation(to: page) {
            super.go(to: page)
        }
    }

    override func go(to destination: PDFDestination) {
        performTrackedNavigation(to: destination.page) {
            super.go(to: destination)
        }
    }

    private func performTrackedNavigation(to targetPage: PDFPage?, action: () -> Void) {
        guard !isTrackingNavigation else {
            action()
            return
        }

        let previousPageNumber = currentPageNumber
        let targetPageNumber = pageNumber(for: targetPage)

        isTrackingNavigation = true
        action()
        isTrackingNavigation = false

        defer {
            suppressesNextNavigationHistory = false
        }

        guard !suppressesNextNavigationHistory,
              let previousPageNumber = previousPageNumber,
              let targetPageNumber = targetPageNumber,
              previousPageNumber != targetPageNumber else {
            return
        }

        onNavigationJump?(previousPageNumber, targetPageNumber)
    }

    private var currentPageNumber: Int? {
        pageNumber(for: currentPage)
    }

    private func pageNumber(for page: PDFPage?) -> Int? {
        guard let document = document,
              let page = page else {
            return nil
        }

        return document.index(for: page) + 1
    }
}

struct ZoomCommand {
    let action: ZoomAction
    let id: Int
}

enum ZoomAction {
    case none
    case zoomIn
    case zoomOut
    case fitWidth
}

struct PageCommand {
    let action: PageAction
    let pageNumber: Int
    let recordsHistory: Bool
    let id: Int
}

enum PageAction {
    case none
    case goToPage
}
