//
//  ContentView.swift
//  SimplePDFReader
//

import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import AppKit

private enum PendingPDFCloseAction {
    case openPDF
    case quitApp
}

struct ContentView: View {
    private let readingPositionStore = ReadingPositionStore()
    private let annotationSettingsStore = AnnotationSettingsStore()

    @State private var pdfDocument: PDFDocument?
    @State private var currentPDFURL: URL?
    @State private var currentPDFIdentifier: String?
    @State private var zoomCommand = ZoomCommand(action: .none, id: 0)
    @State private var pageCommand = PageCommand(
        action: .none,
        pageNumber: 0,
        recordsHistory: true,
        id: 0
    )

    @State private var currentPageNumber: Int = 0
    @State private var totalPageCount: Int = 0

    @State private var pageHistory: [Int] = []
    @State private var selectedAnnotationTool: AnnotationTool = .browse
    @State private var penStyle: AnnotationStyle = .defaultPen
    @State private var penColorSlots: [NSColor] = AnnotationStyle.defaultPenColorSlots
    @State private var penLineWidths: [CGFloat] = AnnotationStyle.defaultPenLineWidths
    @State private var highlighterStyle: AnnotationStyle = .defaultHighlighter
    @State private var highlighterColorSlots: [NSColor] = AnnotationStyle.defaultHighlighterColorSlots
    @State private var highlighterLineWidths: [CGFloat] = AnnotationStyle.defaultHighlighterLineWidths
    @State private var selectedHighlighterColorIndex: Int = 0
    @State private var selectedHighlighterLineWidthIndex: Int = 0
    @State private var selectedHighlighterMode: PenMode = .freehand
    @State private var highlighterOpacity: CGFloat = 0.35
    @State private var textBoxStyle: TextBoxStyle = .defaultStyle
    @State private var textBoxColorSlots: [NSColor] = TextBoxStyle.defaultColorSlots
    @State private var selectedTextBoxColorIndex: Int = 0
    @State private var textBoxFontSize: CGFloat = TextBoxStyle.defaultStyle.fontSize
    @State private var selectedPenColorIndex: Int = 0
    @State private var selectedPenLineWidthIndex: Int = 0
    @State private var selectedPenMode: PenMode = .freehand
    @State private var selectedGeometricShape: GeometricShape = .rectangle
    @State private var eraserStyle: EraserStyle = .defaultStyle
    @State private var eraserDiameters: [CGFloat] = EraserStyle.defaultDiameters
    @State private var selectedEraserDiameterIndex: Int = 0
    @State private var suppressNextPenDrawingClick: Bool = false
    @State private var hasUnsavedPDFChanges: Bool = false
    @State private var isShowingSaveConfirmation: Bool = false
    @State private var pendingCloseAction: PendingPDFCloseAction?
    @State private var isTerminatingAfterConfirmation: Bool = false

    init() {
        let annotationSettings = AnnotationSettingsStore().load()
        _penStyle = State(initialValue: annotationSettings.penStyle)
        _penColorSlots = State(initialValue: annotationSettings.penColorSlots)
        _penLineWidths = State(initialValue: annotationSettings.penLineWidths)
        _highlighterStyle = State(initialValue: annotationSettings.highlighterStyle)
        _highlighterColorSlots = State(initialValue: annotationSettings.highlighterColorSlots)
        _highlighterLineWidths = State(initialValue: annotationSettings.highlighterLineWidths)
        _selectedHighlighterColorIndex = State(initialValue: annotationSettings.clampedSelectedHighlighterColorIndex)
        _selectedHighlighterLineWidthIndex = State(initialValue: annotationSettings.clampedSelectedHighlighterLineWidthIndex)
        _selectedHighlighterMode = State(initialValue: annotationSettings.highlighterMode)
        _highlighterOpacity = State(initialValue: annotationSettings.clampedHighlighterOpacity)
        _textBoxStyle = State(initialValue: annotationSettings.textBoxStyle)
        _textBoxColorSlots = State(initialValue: annotationSettings.textBoxColorSlots)
        _selectedTextBoxColorIndex = State(initialValue: annotationSettings.clampedSelectedTextBoxColorIndex)
        _textBoxFontSize = State(initialValue: annotationSettings.clampedTextBoxFontSize)
        _selectedPenColorIndex = State(initialValue: annotationSettings.clampedSelectedPenColorIndex)
        _selectedPenLineWidthIndex = State(initialValue: annotationSettings.clampedSelectedPenLineWidthIndex)
        _selectedPenMode = State(initialValue: annotationSettings.penMode)
        _selectedGeometricShape = State(initialValue: annotationSettings.selectedGeometricShape)
        _eraserStyle = State(initialValue: annotationSettings.eraserStyle)
        _eraserDiameters = State(initialValue: annotationSettings.eraserDiameters)
        _selectedEraserDiameterIndex = State(initialValue: annotationSettings.clampedSelectedEraserDiameterIndex)
    }

    var body: some View {
        VStack(spacing: 0) {
            ReaderToolbarView(
                selectedAnnotationTool: $selectedAnnotationTool,
                openPDF: requestOpenPDF,
                zoomOut: { sendZoomCommand(.zoomOut) },
                zoomIn: { sendZoomCommand(.zoomIn) },
                fitWidth: { sendZoomCommand(.fitWidth) }
            )

            AnnotationOptionsBarView(
                selectedAnnotationTool: selectedAnnotationTool,
                penStyle: $penStyle,
                penColorSlots: $penColorSlots,
                penLineWidths: $penLineWidths,
                highlighterStyle: $highlighterStyle,
                highlighterColorSlots: $highlighterColorSlots,
                highlighterLineWidths: $highlighterLineWidths,
                selectedHighlighterColorIndex: $selectedHighlighterColorIndex,
                selectedHighlighterLineWidthIndex: $selectedHighlighterLineWidthIndex,
                selectedHighlighterMode: $selectedHighlighterMode,
                highlighterOpacity: $highlighterOpacity,
                textBoxStyle: $textBoxStyle,
                textBoxColorSlots: $textBoxColorSlots,
                selectedTextBoxColorIndex: $selectedTextBoxColorIndex,
                textBoxFontSize: $textBoxFontSize,
                selectedPenColorIndex: $selectedPenColorIndex,
                selectedPenLineWidthIndex: $selectedPenLineWidthIndex,
                selectedPenMode: $selectedPenMode,
                selectedGeometricShape: $selectedGeometricShape,
                eraserStyle: $eraserStyle,
                eraserDiameters: $eraserDiameters,
                selectedEraserDiameterIndex: $selectedEraserDiameterIndex,
                onSettingsChanged: saveAnnotationSettings,
                suppressNextPDFClick: {
                    suppressNextPenDrawingClick = true
                }
            )

            // PDF 显示区域
            if let document = pdfDocument {
                ZStack(alignment: .bottomTrailing) {
                    PDFKitView(
                        document: document,
                        zoomCommand: $zoomCommand,
                        pageCommand: $pageCommand,
                        currentPageNumber: $currentPageNumber,
                        totalPageCount: $totalPageCount,
                        suppressNextPenDrawingClick: $suppressNextPenDrawingClick,
                        selectedAnnotationTool: selectedAnnotationTool,
                        penStyle: penStyle,
                        highlighterStyle: highlighterStyle,
                        penMode: selectedPenMode,
                        highlighterMode: selectedHighlighterMode,
                        selectedGeometricShape: selectedGeometricShape,
                        eraserStyle: eraserStyle,
                        textBoxStyle: textBoxStyle,
                        onDocumentModified: markPDFAsModified
                    ) { previousPageNumber, currentPageNumber in
                        rememberPageChange(
                            from: previousPageNumber,
                            to: currentPageNumber
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottomTrailing) {
                        PageFloatingControlsView(
                            currentPageNumber: currentPageNumber,
                            totalPageCount: totalPageCount,
                            jumpToPage: { pageNumber in
                                sendPageCommand(.goToPage, pageNumber: pageNumber)
                            },
                            jumpToBottomPage: jumpToBottomPage
                        )
                    }
                    .overlay(alignment: .bottomLeading) {
                        PageMemoryControlView(
                            rememberedPageNumber: pageHistory.last,
                            jumpToRememberedPage: jumpToRememberedPage
                        )
                    }
                }
            } else {
                VStack {
                    Text("请选择一个 PDF 文件")
                        .font(.title2)
                        .foregroundColor(.secondary)

                    Text("点击左上角的“打开 PDF”开始阅读")
                        .foregroundColor(.secondary)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .onChange(of: currentPageNumber) { _, newPageNumber in
            saveCurrentReadingPosition(newPageNumber)
        }
        .onAppear {
            AppLifecycleCoordinator.shouldCancelTermination = {
                handleAppTerminationRequest()
            }
        }
        .onDisappear {
            AppLifecycleCoordinator.shouldCancelTermination = nil
        }
        .alert("是否保存修改", isPresented: $isShowingSaveConfirmation) {
            Button("是") {
                saveAndContinuePendingClose()
            }

            Button("否", role: .destructive) {
                discardAndContinuePendingClose()
            }
        } message: {
            Text("当前 PDF 有未保存的修改。")
        }
    }

    private func requestOpenPDF() {
        guard !hasUnsavedPDFChanges else {
            pendingCloseAction = .openPDF
            isShowingSaveConfirmation = true
            return
        }

        presentOpenPDFPanel()
    }

    private func presentOpenPDFPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        if panel.runModal() == .OK {
            if let url = panel.url {
                if let document = PDFDocument(url: url) {
                    let pdfIdentifier = readingPositionStore.identifier(for: url)
                    let savedPageNumber = readingPositionStore.pageNumber(
                        for: pdfIdentifier,
                        maxPageCount: document.pageCount
                    )

                    self.currentPDFIdentifier = pdfIdentifier
                    self.currentPDFURL = url
                    self.pdfDocument = document
                    self.currentPageNumber = 1
                    self.totalPageCount = document.pageCount
                    self.pageHistory = []
                    self.selectedAnnotationTool = .browse
                    self.hasUnsavedPDFChanges = false
                    sendZoomCommand(.fitWidth)

                    if let savedPageNumber = savedPageNumber {
                        restoreReadingPosition(savedPageNumber)
                    }
                }
            }
        }
    }

    private func sendZoomCommand(_ action: ZoomAction) {
        zoomCommand = ZoomCommand(
            action: action,
            id: zoomCommand.id + 1
        )
    }

    private func sendPageCommand(
        _ action: PageAction,
        pageNumber: Int,
        recordsHistory: Bool = true
    ) {
        pageCommand = PageCommand(
            action: action,
            pageNumber: pageNumber,
            recordsHistory: recordsHistory,
            id: pageCommand.id + 1
        )
    }

    private func jumpToBottomPage() {
        guard totalPageCount > 0 else {
            return
        }

        sendPageCommand(.goToPage, pageNumber: totalPageCount)
    }

    private func jumpToRememberedPage() {
        guard let targetPage = pageHistory.popLast(),
              targetPage >= 1,
              targetPage <= totalPageCount else {
            return
        }

        sendPageCommand(
            .goToPage,
            pageNumber: targetPage,
            recordsHistory: false
        )
    }

    private func rememberPageChange(from previousPageNumber: Int, to currentPageNumber: Int) {
        guard previousPageNumber != currentPageNumber,
              previousPageNumber >= 1,
              previousPageNumber <= totalPageCount else {
            return
        }

        pageHistory.append(previousPageNumber)
    }

    private func restoreReadingPosition(_ pageNumber: Int) {
        DispatchQueue.main.async {
            sendPageCommand(
                .goToPage,
                pageNumber: pageNumber,
                recordsHistory: false
            )
        }
    }

    private func saveCurrentReadingPosition(_ pageNumber: Int) {
        guard let currentPDFIdentifier = currentPDFIdentifier,
              pageNumber >= 1,
              pageNumber <= totalPageCount else {
            return
        }

        readingPositionStore.save(
            pageNumber: pageNumber,
            for: currentPDFIdentifier,
            maxPageCount: totalPageCount
        )
    }

    private func markPDFAsModified() {
        hasUnsavedPDFChanges = true
    }

    private func handleAppTerminationRequest() -> Bool {
        guard hasUnsavedPDFChanges, !isTerminatingAfterConfirmation else {
            return false
        }

        pendingCloseAction = .quitApp
        isShowingSaveConfirmation = true
        return true
    }

    private func saveAndContinuePendingClose() {
        saveCurrentPDFChanges()
        hasUnsavedPDFChanges = false
        continuePendingClose()
    }

    private func discardAndContinuePendingClose() {
        hasUnsavedPDFChanges = false
        continuePendingClose()
    }

    private func saveCurrentPDFChanges() {
        guard let pdfDocument = pdfDocument,
              let currentPDFURL = currentPDFURL else {
            return
        }

        pdfDocument.write(to: currentPDFURL)
    }

    private func continuePendingClose() {
        let action = pendingCloseAction
        pendingCloseAction = nil
        clearCurrentPDF()

        switch action {
        case .openPDF:
            presentOpenPDFPanel()

        case .quitApp:
            isTerminatingAfterConfirmation = true
            NSApp.terminate(nil)

        case .none:
            break
        }
    }

    private func clearCurrentPDF() {
        pdfDocument = nil
        currentPDFURL = nil
        currentPDFIdentifier = nil
        currentPageNumber = 0
        totalPageCount = 0
        pageHistory = []
        selectedAnnotationTool = .browse
        suppressNextPenDrawingClick = false
    }

    private func saveAnnotationSettings() {
        annotationSettingsStore.save(
            penColorSlots: penColorSlots,
            penLineWidths: penLineWidths,
            selectedPenColorIndex: selectedPenColorIndex,
            selectedPenLineWidthIndex: selectedPenLineWidthIndex,
            penMode: selectedPenMode,
            selectedGeometricShape: selectedGeometricShape,
            highlighterColorSlots: highlighterColorSlots,
            highlighterLineWidths: highlighterLineWidths,
            selectedHighlighterColorIndex: selectedHighlighterColorIndex,
            selectedHighlighterLineWidthIndex: selectedHighlighterLineWidthIndex,
            highlighterMode: selectedHighlighterMode,
            highlighterOpacity: highlighterOpacity,
            textBoxColorSlots: textBoxColorSlots,
            textBoxFontSize: textBoxFontSize,
            selectedTextBoxColorIndex: selectedTextBoxColorIndex,
            eraserDiameters: eraserDiameters,
            selectedEraserDiameterIndex: selectedEraserDiameterIndex,
            eraserMode: eraserStyle.mode
        )
    }
}

#Preview {
    ContentView()
}
