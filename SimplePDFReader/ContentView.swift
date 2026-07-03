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
    case closePDFTab(String)
    case replaceOldestTabForNewPDF
    case quitApp
}

private struct OpenPDFTab: Identifiable {
    var id: String
    var url: URL
    let document: PDFDocument
    var currentPageNumber: Int
    var totalPageCount: Int
    var pageHistory: [Int]
    var hasUnsavedChanges: Bool
    var favorites: [PDFPageFavorite]
}

private struct PDFSearchMatch: Identifiable {
    let id: String
    let pageNumber: Int
    let snippet: String
    let selection: PDFSelection
}

private struct PDFSearchPageGroup: Identifiable {
    var id: Int { pageNumber }
    let pageNumber: Int
    let matches: [PDFSearchMatch]
}

private struct SearchResultRestoreCommand {
    let targetID: String?
    let id: Int
}

struct ContentView: View {
    private let readingPositionStore = ReadingPositionStore()
    private let annotationSettingsStore = AnnotationSettingsStore()
    private let pageFavoriteStore = PDFPageFavoriteStore()
    private let maximumOpenPDFTabCount = 16

    @State private var pdfDocument: PDFDocument?
    @State private var currentPDFURL: URL?
    @State private var currentPDFIdentifier: String?
    @State private var openPDFTabs: [OpenPDFTab] = []
    @State private var selectedPDFTabID: String?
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
    @State private var isSidebarVisible: Bool = false
    @State private var isShowingRenamePDFDialog: Bool = false
    @State private var renamingPDFTabID: String?
    @State private var pendingPDFName: String = ""
    @State private var pendingTabLimitNewTab: OpenPDFTab?
    @State private var pendingTabLimitOldestTabID: String?
    @State private var pendingQuitTabIDs: [String] = []
    @State private var sidebarWidth: CGFloat = 220
    @State private var sidebarDragStartWidth: CGFloat?
    @State private var selectedSidebarMode: ReaderSidebarMode = .bookmarks
    @State private var pageFavorites: [PDFPageFavorite] = []
    @State private var sidebarEditingDismissSignal: Int = 0
    @State private var searchText: String = ""
    @State private var searchDismissSignal: Int = 0
    @State private var searchNavigationCommand = SearchNavigationCommand(selection: nil, id: 0)
    @State private var searchResultScrollPositions: [String: String] = [:]
    @State private var searchResultRestoreCommand = SearchResultRestoreCommand(targetID: nil, id: 0)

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
        GeometryReader { geometry in
            VStack(spacing: 0) {
            PDFTabBarView(
                tabs: visiblePDFTabs,
                selectedTabID: selectedPDFTabID,
                isSidebarVisible: isSidebarVisible,
                toggleSidebar: {
                    isSidebarVisible.toggle()
                    DispatchQueue.main.async {
                        sendZoomCommand(.fitWidth)
                    }
                },
                selectTab: { tab in
                    switchToPDFTab(tab.id)
                },
                closeTab: { tab in
                    requestClosePDFTab(tab.id)
                },
                renameTab: { tab in
                    requestRenamePDFTab(tab.id)
                },
                revealTabInFinder: { tab in
                    revealPDFTabInFinder(tab.id)
                }
            )
            .simultaneousGesture(
                TapGesture().onEnded {
                    dismissSearchFocus()
                }
            )

            ReaderToolbarView(
                selectedAnnotationTool: $selectedAnnotationTool,
                searchText: $searchText,
                dismissSignal: searchDismissSignal,
                dismissSearch: dismissSearchFocus,
                showsSearchField: pdfDocument != nil,
                openPDF: requestOpenPDF,
                saveCurrentPDF: saveCurrentPDFFromToolbarMenu,
                saveCurrentPDFAs: saveCurrentPDFAsFromToolbarMenu,
                quitApp: requestQuitApplication,
                zoomOut: { sendZoomCommand(.zoomOut) },
                zoomIn: { sendZoomCommand(.zoomIn) },
                fitWidth: { sendZoomCommand(.fitWidth) }
            )

            ZStack(alignment: .top) {
                HStack(spacing: 0) {
                    if isSidebarVisible {
                        ReaderSidebarView(
                            selectedMode: $selectedSidebarMode,
                            bookmarks: sidebarBookmarks,
                            favorites: $pageFavorites,
                            currentPageNumber: currentPageNumber,
                            totalPageCount: totalPageCount,
                            dismissEditingSignal: sidebarEditingDismissSignal,
                            onFavoritesChanged: markFavoritesAsModified,
                            jumpToPage: { pageNumber in
                                sendPageCommand(.goToPage, pageNumber: pageNumber)
                            }
                        )
                            .frame(width: clampedSidebarWidth(for: geometry.size.width))
                            .simultaneousGesture(
                                TapGesture().onEnded {
                                    dismissSearchFocus()
                                }
                            )

                        SidebarResizeHandleView(
                            onDragStarted: {
                                sidebarDragStartWidth = clampedSidebarWidth(for: geometry.size.width)
                            },
                            onDragEnded: { translation in
                                let startWidth = sidebarDragStartWidth ?? clampedSidebarWidth(for: geometry.size.width)
                                let finalWidth = clampedSidebarWidth(
                                    startWidth + translation,
                                    totalWidth: geometry.size.width
                                )
                                sidebarWidth = finalWidth
                                sidebarDragStartWidth = nil
                                DispatchQueue.main.async {
                                    sendZoomCommand(.fitWidth)
                                }
                            }
                        )
                    }

                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: selectedAnnotationTool.showsOptionsBar ? 47 : 0)

                        if let document = pdfDocument {
                            ZStack(alignment: .bottomTrailing) {
                                PDFKitView(
                                    document: document,
                                    zoomCommand: $zoomCommand,
                                    pageCommand: $pageCommand,
                                    searchNavigationCommand: $searchNavigationCommand,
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
                                    searchSelections: searchMatches.map(\.selection),
                                    onPDFBrowseInteraction: {
                                        sidebarEditingDismissSignal += 1
                                        dismissSearchFocus()
                                    },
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
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            VStack {
                                Text("请选择一个 PDF 文件")
                                    .font(.title2)
                                    .foregroundColor(.secondary)

                                HStack(spacing: 6) {
                                    Text("点击左上角的")
                                        .foregroundColor(.secondary)

                                    OpenPDFIcon()
                                        .stroke(Color.secondary, lineWidth: 1.4)
                                        .frame(width: 17, height: 17)

                                    Text("开始阅读")
                                        .foregroundColor(.secondary)
                                }
                                .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                sidebarEditingDismissSignal += 1
                                dismissSearchFocus()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if isSearchResultsVisible {
                        SearchResultsSidebarView(
                            groups: searchPageGroups,
                            keyword: trimmedSearchText,
                            scrollPositionID: searchResultScrollPositionBinding,
                            restoreCommand: searchResultRestoreCommand,
                            jumpToMatch: jumpToSearchMatch
                        )
                            .frame(width: 230)
                            .id(searchScrollMemoryKey ?? "search-results")
                            .simultaneousGesture(
                                TapGesture().onEnded {
                                    dismissSearchFocus()
                                }
                            )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                .offset(x: 21.5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .onChange(of: currentPageNumber) { _, newPageNumber in
            saveCurrentReadingPosition(newPageNumber)
            storeCurrentPDFTabState()
        }
        .onChange(of: searchText) { _, _ in
            scheduleSearchResultScrollRestoration()
        }
        .onChange(of: searchScrollMemoryKey) { _, _ in
            scheduleSearchResultScrollRestoration()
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

            Button("取消", role: .cancel) {
                cancelPendingClose()
            }
        } message: {
            Text("要关闭的 PDF 有未保存的修改。")
        }
        .alert("重命名", isPresented: $isShowingRenamePDFDialog) {
            TextField("PDF 名称", text: $pendingPDFName)

            Button("确定") {
                confirmRenamePDFTab()
            }

            Button("取消", role: .cancel) {
                cancelRenamePDFTab()
            }
        } message: {
            Text("输入新的 PDF 文件名称。")
        }
    }

    private func clampedSidebarWidth(for totalWidth: CGFloat) -> CGFloat {
        clampedSidebarWidth(sidebarWidth, totalWidth: totalWidth)
    }

    private func clampedSidebarWidth(_ width: CGFloat, totalWidth: CGFloat) -> CGFloat {
        let minimumWidth: CGFloat = 170
        let maximumWidth = max(minimumWidth, totalWidth * 0.25)
        return min(max(width, minimumWidth), maximumWidth)
    }

    private func requestOpenPDF() {
        presentOpenPDFPanel()
    }

    private func saveCurrentPDFFromToolbarMenu() {
        storeCurrentPDFTabState()
        saveCurrentPDFChanges()
    }

    private func saveCurrentPDFAsFromToolbarMenu() {
        storeCurrentPDFTabState()

        guard let selectedPDFTabID,
              let tab = openPDFTabs.first(where: { $0.id == selectedPDFTabID }) else {
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = defaultSaveAsFilename(for: tab.url)
        panel.directoryURL = tab.url.deletingLastPathComponent()

        guard panel.runModal() == .OK,
              let targetURL = panel.url else {
            return
        }

        tab.document.write(to: targetURL)
        let targetIdentifier = readingPositionStore.identifier(for: targetURL)
        pageFavoriteStore.save(
            favorites: tab.favorites,
            for: targetIdentifier,
            maxPageCount: tab.totalPageCount
        )
    }

    private func defaultSaveAsFilename(for url: URL) -> String {
        let folderURL = url.deletingLastPathComponent()
        let baseName = url.deletingPathExtension().lastPathComponent
        let fileExtension = url.pathExtension.isEmpty ? "pdf" : url.pathExtension
        var copyIndex = 1

        while true {
            let candidate = "\(baseName) (\(copyIndex)).\(fileExtension)"
            let candidateURL = folderURL.appendingPathComponent(candidate)

            if !FileManager.default.fileExists(atPath: candidateURL.path) {
                return candidate
            }

            copyIndex += 1
        }
    }

    private func requestQuitApplication() {
        storeCurrentPDFTabState()
        let unsavedTabIDs = openPDFTabs.filter { $0.hasUnsavedChanges }.map(\.id)

        guard !unsavedTabIDs.isEmpty else {
            isTerminatingAfterConfirmation = true
            NSApp.terminate(nil)
            return
        }

        beginQuitConfirmation(for: unsavedTabIDs)
    }

    private func beginQuitConfirmation(for tabIDs: [String]) {
        pendingQuitTabIDs = tabIDs
        promptNextPendingQuitTab()
    }

    private func promptNextPendingQuitTab() {
        guard let nextTabID = pendingQuitTabIDs.first else {
            pendingCloseAction = .quitApp
            continuePendingClose()
            return
        }

        guard let tab = openPDFTabs.first(where: { $0.id == nextTabID }) else {
            pendingQuitTabIDs.removeFirst()
            promptNextPendingQuitTab()
            return
        }

        if selectedPDFTabID != nextTabID {
            loadPDFTab(tab)
            sendZoomCommand(.fitWidth)
            restoreReadingPosition(tab.currentPageNumber)
        }

        pendingCloseAction = .quitApp
        DispatchQueue.main.async {
            isShowingSaveConfirmation = true
        }
    }

    private func continuePendingQuitAfterCurrentChoice() {
        if !pendingQuitTabIDs.isEmpty {
            pendingQuitTabIDs.removeFirst()
        }

        pendingCloseAction = nil
        isShowingSaveConfirmation = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            promptNextPendingQuitTab()
        }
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
                    if openPDFTabs.contains(where: { $0.id == pdfIdentifier }) {
                        switchToPDFTab(pdfIdentifier)
                        return
                    }

                    let savedPageNumber = readingPositionStore.pageNumber(
                        for: pdfIdentifier,
                        maxPageCount: document.pageCount
                    )
                    let savedFavorites = pageFavoriteStore.favorites(
                        for: pdfIdentifier,
                        maxPageCount: document.pageCount
                    )
                    let initialPageNumber = savedPageNumber ?? 1
                    let newTab = OpenPDFTab(
                        id: pdfIdentifier,
                        url: url,
                        document: document,
                        currentPageNumber: initialPageNumber,
                        totalPageCount: document.pageCount,
                        pageHistory: [],
                        hasUnsavedChanges: false,
                        favorites: savedFavorites
                    )

                    addPDFTab(newTab)
                }
            }
        }
    }

    private func addPDFTab(_ newTab: OpenPDFTab) {
        storeCurrentPDFTabState()

        guard openPDFTabs.count >= maximumOpenPDFTabCount,
              let oldestTab = openPDFTabs.first else {
            appendAndShowPDFTab(newTab)
            return
        }

        if oldestTab.hasUnsavedChanges {
            pendingTabLimitNewTab = newTab
            pendingTabLimitOldestTabID = oldestTab.id
            pendingCloseAction = .replaceOldestTabForNewPDF
            isShowingSaveConfirmation = true
            return
        }

        replaceOldestPDFTab(with: newTab, removing: oldestTab.id)
    }

    private func appendAndShowPDFTab(_ tab: OpenPDFTab) {
        openPDFTabs.append(tab)
        loadPDFTab(tab)
        sendZoomCommand(.fitWidth)

        if tab.currentPageNumber > 1 {
            restoreReadingPosition(tab.currentPageNumber)
        }
    }

    private func replaceOldestPDFTab(with newTab: OpenPDFTab, removing oldestTabID: String) {
        if let oldestIndex = openPDFTabs.firstIndex(where: { $0.id == oldestTabID }) {
            openPDFTabs.remove(at: oldestIndex)
        }

        appendAndShowPDFTab(newTab)
        clearPendingTabLimitReplacement()
    }

    private func sendZoomCommand(_ action: ZoomAction) {
        zoomCommand = ZoomCommand(
            action: action,
            id: zoomCommand.id + 1
        )
    }

    private func switchToPDFTab(_ tabID: String) {
        guard tabID != selectedPDFTabID,
              let tab = openPDFTabs.first(where: { $0.id == tabID }) else {
            return
        }

        storeCurrentPDFTabState()
        loadPDFTab(tab)
        sendZoomCommand(.fitWidth)
        restoreReadingPosition(tab.currentPageNumber)
    }

    private func requestClosePDFTab(_ tabID: String) {
        storeCurrentPDFTabState()

        guard let tab = openPDFTabs.first(where: { $0.id == tabID }) else {
            return
        }

        if tab.hasUnsavedChanges {
            if tabID != selectedPDFTabID {
                loadPDFTab(tab)
                sendZoomCommand(.fitWidth)
                restoreReadingPosition(tab.currentPageNumber)
            }
            pendingCloseAction = .closePDFTab(tabID)
            isShowingSaveConfirmation = true
            return
        }

        closePDFTab(tabID)
    }

    private func closePDFTab(_ tabID: String) {
        storeCurrentPDFTabState()

        guard let closingIndex = openPDFTabs.firstIndex(where: { $0.id == tabID }) else {
            return
        }

        let wasSelected = selectedPDFTabID == tabID
        let replacementIndex: Int?
        if openPDFTabs.indices.contains(closingIndex + 1) {
            replacementIndex = closingIndex + 1
        } else if openPDFTabs.indices.contains(closingIndex - 1) {
            replacementIndex = closingIndex - 1
        } else {
            replacementIndex = nil
        }
        let replacementTab = replacementIndex.map { openPDFTabs[$0] }

        openPDFTabs.remove(at: closingIndex)

        if wasSelected {
            if let replacementTab {
                loadPDFTab(replacementTab)
                sendZoomCommand(.fitWidth)
                restoreReadingPosition(replacementTab.currentPageNumber)
            } else {
                clearDisplayedPDF()
            }
        }
    }

    private func requestRenamePDFTab(_ tabID: String) {
        guard let tab = openPDFTabs.first(where: { $0.id == tabID }) else {
            return
        }

        renamingPDFTabID = tabID
        pendingPDFName = tab.url.deletingPathExtension().lastPathComponent
        isShowingRenamePDFDialog = true
    }

    private func confirmRenamePDFTab() {
        guard let renamingPDFTabID,
              let index = openPDFTabs.firstIndex(where: { $0.id == renamingPDFTabID }) else {
            cancelRenamePDFTab()
            return
        }

        let trimmedName = pendingPDFName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            cancelRenamePDFTab()
            return
        }

        let oldURL = openPDFTabs[index].url
        let newBaseName = URL(fileURLWithPath: trimmedName).deletingPathExtension().lastPathComponent
        let newURL = oldURL
            .deletingLastPathComponent()
            .appendingPathComponent(newBaseName)
            .appendingPathExtension(oldURL.pathExtension.isEmpty ? "pdf" : oldURL.pathExtension)

        guard oldURL != newURL else {
            cancelRenamePDFTab()
            return
        }

        let newIdentifier = readingPositionStore.identifier(for: newURL)
        guard !openPDFTabs.contains(where: { $0.id == newIdentifier }),
              !FileManager.default.fileExists(atPath: newURL.path) else {
            cancelRenamePDFTab()
            return
        }

        guard movePDFFile(from: oldURL, to: newURL) else {
            cancelRenamePDFTab()
            return
        }

        openPDFTabs[index].id = newIdentifier
        openPDFTabs[index].url = newURL

        if selectedPDFTabID == renamingPDFTabID {
            selectedPDFTabID = newIdentifier
            currentPDFIdentifier = newIdentifier
            currentPDFURL = newURL
            saveCurrentReadingPosition(currentPageNumber)
        }

        if case .closePDFTab(let closingTabID) = pendingCloseAction,
           closingTabID == renamingPDFTabID {
            pendingCloseAction = .closePDFTab(newIdentifier)
        }

        cancelRenamePDFTab()
    }

    private func cancelRenamePDFTab() {
        renamingPDFTabID = nil
        pendingPDFName = ""
    }

    private func movePDFFile(from oldURL: URL, to newURL: URL) -> Bool {
        let oldAccessGranted = oldURL.startAccessingSecurityScopedResource()
        let folderURL = oldURL.deletingLastPathComponent()
        let folderAccessGranted = folderURL.startAccessingSecurityScopedResource()
        defer {
            if oldAccessGranted {
                oldURL.stopAccessingSecurityScopedResource()
            }
            if folderAccessGranted {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }

        var coordinationError: NSError?
        var moveError: Error?
        var didMove = false

        NSFileCoordinator().coordinate(
            writingItemAt: oldURL,
            options: .forMoving,
            writingItemAt: newURL,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedOldURL, coordinatedNewURL in
            do {
                try FileManager.default.moveItem(at: coordinatedOldURL, to: coordinatedNewURL)
                didMove = true
            } catch {
                moveError = error
            }
        }

        return didMove && coordinationError == nil && moveError == nil
    }

    private func revealPDFTabInFinder(_ tabID: String) {
        guard let tab = openPDFTabs.first(where: { $0.id == tabID }) else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([tab.url])
    }

    private func loadPDFTab(_ tab: OpenPDFTab) {
        selectedPDFTabID = tab.id
        currentPDFIdentifier = tab.id
        currentPDFURL = tab.url
        pdfDocument = tab.document
        currentPageNumber = tab.currentPageNumber
        totalPageCount = tab.totalPageCount
        pageHistory = tab.pageHistory
        hasUnsavedPDFChanges = tab.hasUnsavedChanges
        pageFavorites = tab.favorites
        selectedAnnotationTool = .browse
        suppressNextPenDrawingClick = false
        scheduleSearchResultScrollRestoration()
    }

    private func storeCurrentPDFTabState() {
        guard let selectedPDFTabID,
              let index = openPDFTabs.firstIndex(where: { $0.id == selectedPDFTabID }) else {
            return
        }

        openPDFTabs[index].currentPageNumber = currentPageNumber
        openPDFTabs[index].totalPageCount = totalPageCount
        openPDFTabs[index].pageHistory = pageHistory
        openPDFTabs[index].hasUnsavedChanges = hasUnsavedPDFChanges
        openPDFTabs[index].favorites = pageFavorites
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
        storeCurrentPDFTabState()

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
        storeCurrentPDFTabState()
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

    private func dismissSearchFocus() {
        searchDismissSignal += 1
    }

    private func jumpToSearchMatch(_ match: PDFSearchMatch) {
        searchNavigationCommand = SearchNavigationCommand(
            selection: match.selection,
            id: searchNavigationCommand.id + 1
        )
    }

    private func scheduleSearchResultScrollRestoration() {
        let targetID: String?
        if let searchScrollMemoryKey {
            targetID = searchResultScrollPositions[searchScrollMemoryKey]
        } else {
            targetID = nil
        }

        DispatchQueue.main.async {
            searchResultRestoreCommand = SearchResultRestoreCommand(
                targetID: targetID,
                id: searchResultRestoreCommand.id + 1
            )
        }
    }

    private func markPDFAsModified() {
        hasUnsavedPDFChanges = true
        storeCurrentPDFTabState()
    }

    private func markFavoritesAsModified() {
        hasUnsavedPDFChanges = true
        storeCurrentPDFTabState()
    }

    private func handleAppTerminationRequest() -> Bool {
        storeCurrentPDFTabState()
        let unsavedTabIDs = openPDFTabs.filter { $0.hasUnsavedChanges }.map(\.id)
        guard !unsavedTabIDs.isEmpty, !isTerminatingAfterConfirmation else {
            return false
        }

        beginQuitConfirmation(for: unsavedTabIDs)
        return true
    }

    private func saveAndContinuePendingClose() {
        guard let action = pendingCloseAction else {
            return
        }

        switch action {
        case .closePDFTab(let tabID):
            savePDFTabChanges(tabID)
            pendingCloseAction = nil
            closePDFTab(tabID)

        case .openPDF:
            saveCurrentPDFChanges()
            hasUnsavedPDFChanges = false
            continuePendingClose()

        case .replaceOldestTabForNewPDF:
            if let oldestTabID = pendingTabLimitOldestTabID,
               let newTab = pendingTabLimitNewTab {
                savePDFTabChanges(oldestTabID)
                pendingCloseAction = nil
                replaceOldestPDFTab(with: newTab, removing: oldestTabID)
            } else {
                cancelPendingClose()
            }

        case .quitApp:
            if let tabID = pendingQuitTabIDs.first {
                savePDFTabChanges(tabID)
            }
            continuePendingQuitAfterCurrentChoice()
        }
    }

    private func discardAndContinuePendingClose() {
        guard let action = pendingCloseAction else {
            return
        }

        switch action {
        case .closePDFTab(let tabID):
            pendingCloseAction = nil
            if let index = openPDFTabs.firstIndex(where: { $0.id == tabID }) {
                openPDFTabs[index].hasUnsavedChanges = false
            }
            if selectedPDFTabID == tabID {
                hasUnsavedPDFChanges = false
            }
            closePDFTab(tabID)

        case .replaceOldestTabForNewPDF:
            if let oldestTabID = pendingTabLimitOldestTabID,
               let newTab = pendingTabLimitNewTab {
                pendingCloseAction = nil
                if let index = openPDFTabs.firstIndex(where: { $0.id == oldestTabID }) {
                    openPDFTabs[index].hasUnsavedChanges = false
                }
                if selectedPDFTabID == oldestTabID {
                    hasUnsavedPDFChanges = false
                }
                replaceOldestPDFTab(with: newTab, removing: oldestTabID)
            } else {
                cancelPendingClose()
            }

        case .openPDF:
            hasUnsavedPDFChanges = false
            continuePendingClose()

        case .quitApp:
            if let tabID = pendingQuitTabIDs.first,
               let index = openPDFTabs.firstIndex(where: { $0.id == tabID }) {
                openPDFTabs[index].hasUnsavedChanges = false
                if selectedPDFTabID == tabID {
                    hasUnsavedPDFChanges = false
                }
            }
            continuePendingQuitAfterCurrentChoice()
        }
    }

    private func cancelPendingClose() {
        pendingCloseAction = nil
        clearPendingTabLimitReplacement()
        pendingQuitTabIDs = []
    }

    private func clearPendingTabLimitReplacement() {
        pendingTabLimitNewTab = nil
        pendingTabLimitOldestTabID = nil
    }

    private func saveCurrentPDFChanges() {
        guard let selectedPDFTabID,
              let tab = openPDFTabs.first(where: { $0.id == selectedPDFTabID }) else {
            return
        }

        tab.document.write(to: tab.url)
        pageFavoriteStore.save(
            favorites: tab.favorites,
            for: tab.id,
            maxPageCount: tab.totalPageCount
        )
        if let index = openPDFTabs.firstIndex(where: { $0.id == selectedPDFTabID }) {
            openPDFTabs[index].hasUnsavedChanges = false
        }
    }

    private func savePDFTabChanges(_ tabID: String) {
        guard let index = openPDFTabs.firstIndex(where: { $0.id == tabID }) else {
            return
        }

        openPDFTabs[index].document.write(to: openPDFTabs[index].url)
        pageFavoriteStore.save(
            favorites: openPDFTabs[index].favorites,
            for: openPDFTabs[index].id,
            maxPageCount: openPDFTabs[index].totalPageCount
        )
        openPDFTabs[index].hasUnsavedChanges = false

        if selectedPDFTabID == tabID {
            hasUnsavedPDFChanges = false
        }
    }

    private func continuePendingClose() {
        let action = pendingCloseAction
        pendingCloseAction = nil

        switch action {
        case .openPDF:
            clearCurrentPDF()
            presentOpenPDFPanel()

        case .closePDFTab(let tabID):
            closePDFTab(tabID)

        case .replaceOldestTabForNewPDF:
            if let oldestTabID = pendingTabLimitOldestTabID,
               let newTab = pendingTabLimitNewTab {
                replaceOldestPDFTab(with: newTab, removing: oldestTabID)
            } else {
                clearPendingTabLimitReplacement()
            }

        case .quitApp:
            clearCurrentPDF()
            isTerminatingAfterConfirmation = true
            NSApp.terminate(nil)

        case .none:
            break
        }
    }

    private func clearCurrentPDF() {
        clearDisplayedPDF()
        openPDFTabs = []
    }

    private func clearDisplayedPDF() {
        pdfDocument = nil
        currentPDFURL = nil
        currentPDFIdentifier = nil
        selectedPDFTabID = nil
        currentPageNumber = 0
        totalPageCount = 0
        pageHistory = []
        pageFavorites = []
        searchText = ""
        searchNavigationCommand = SearchNavigationCommand(selection: nil, id: searchNavigationCommand.id + 1)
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

    private var visiblePDFTabs: [PDFTabItem] {
        openPDFTabs.map { tab in
            PDFTabItem(
                id: tab.id,
                title: tab.url.deletingPathExtension().lastPathComponent
            )
        }
    }

    private var isSearchResultsVisible: Bool {
        pdfDocument != nil && !trimmedSearchText.isEmpty
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchScrollMemoryKey: String? {
        guard let currentPDFIdentifier,
              !trimmedSearchText.isEmpty else {
            return nil
        }

        return currentPDFIdentifier + "\u{1F}" + trimmedSearchText.lowercased()
    }

    private var searchResultScrollPositionBinding: Binding<String?> {
        Binding(
            get: {
                guard let searchScrollMemoryKey else {
                    return nil
                }

                return searchResultScrollPositions[searchScrollMemoryKey]
            },
            set: { newValue in
                guard let searchScrollMemoryKey else {
                    return
                }

                if let newValue {
                    searchResultScrollPositions[searchScrollMemoryKey] = newValue
                }
            }
        )
    }

    private var searchMatches: [PDFSearchMatch] {
        guard let pdfDocument,
              !trimmedSearchText.isEmpty else {
            return []
        }

        return pdfDocument
            .findString(trimmedSearchText, withOptions: .caseInsensitive)
            .enumerated()
            .compactMap { resultIndex, selection -> PDFSearchMatch? in
                guard let page = selection.pages.first else {
                    return nil
                }

                let pageIndex = pdfDocument.index(for: page)
                guard pageIndex != NSNotFound else {
                    return nil
                }

                return PDFSearchMatch(
                    id: "\(pageIndex + 1)-\(resultIndex)",
                    pageNumber: pageIndex + 1,
                    snippet: searchSnippet(for: selection, on: page),
                    selection: selection
                )
            }
    }

    private var searchPageGroups: [PDFSearchPageGroup] {
        let matches = searchMatches
        let groupedMatches = Dictionary(grouping: matches, by: \.pageNumber)

        return groupedMatches
            .keys
            .sorted()
            .compactMap { pageNumber in
                guard let matches = groupedMatches[pageNumber] else {
                    return nil
                }

                return PDFSearchPageGroup(pageNumber: pageNumber, matches: matches)
            }
    }

    private func searchSnippet(for selection: PDFSelection, on page: PDFPage) -> String {
        let bounds = selection.bounds(for: page)
        let expandedBounds = bounds.insetBy(dx: -150, dy: -18)
        let rawSnippet = page.selection(for: expandedBounds)?.string ?? selection.string ?? trimmedSearchText
        let collapsed = rawSnippet
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard collapsed.count > 220 else {
            return collapsed
        }

        return clippedSnippet(collapsed, keyword: trimmedSearchText, maxLength: 220)
    }

    private func clippedSnippet(_ text: String, keyword: String, maxLength: Int) -> String {
        guard text.count > maxLength else {
            return text
        }

        let lowerText = text.lowercased()
        let lowerKeyword = keyword.lowercased()
        let keywordRange = lowerText.range(of: lowerKeyword)
        let keywordOffset = keywordRange.map { lowerText.distance(from: lowerText.startIndex, to: $0.lowerBound) } ?? text.count / 2
        let startOffset = max(0, keywordOffset - maxLength / 2)
        let endOffset = min(text.count, startOffset + maxLength)
        let startIndex = text.index(text.startIndex, offsetBy: startOffset)
        let endIndex = text.index(text.startIndex, offsetBy: endOffset)
        let prefix = startOffset > 0 ? "..." : ""
        let suffix = endOffset < text.count ? "..." : ""
        return prefix + String(text[startIndex..<endIndex]) + suffix
    }

    private var sidebarBookmarks: [PDFBookmarkItem] {
        guard let pdfDocument,
              let outlineRoot = pdfDocument.outlineRoot else {
            return []
        }

        return bookmarkItems(
            from: outlineRoot,
            document: pdfDocument,
            prefix: [],
            depth: 0,
            maxDepth: 3
        )
    }

    private func bookmarkItems(
        from outline: PDFOutline,
        document: PDFDocument,
        prefix: [Int],
        depth: Int,
        maxDepth: Int
    ) -> [PDFBookmarkItem] {
        guard depth < maxDepth else {
            return []
        }

        var items: [PDFBookmarkItem] = []
        for index in 0..<outline.numberOfChildren {
            guard let child = outline.child(at: index) else {
                continue
            }

            let numberPath = prefix + [index + 1]
            if let title = child.label?.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty,
               let page = outlinePage(for: child, document: document) {
                let pageIndex = document.index(for: page)
                if pageIndex != NSNotFound {
                    items.append(
                        PDFBookmarkItem(
                            numberPath: numberPath,
                            title: title,
                            pageNumber: pageIndex + 1,
                            level: depth
                        )
                    )
                }
            }

            items.append(
                contentsOf: bookmarkItems(
                    from: child,
                    document: document,
                    prefix: numberPath,
                    depth: depth + 1,
                    maxDepth: maxDepth
                )
            )
        }

        return items
    }

    private func outlinePage(for outline: PDFOutline, document: PDFDocument) -> PDFPage? {
        if let page = outline.destination?.page {
            return page
        }

        if let action = outline.action as? PDFActionGoTo {
            return action.destination.page
        }

        return nil
    }
}

private struct SearchResultsSidebarView: View {
    let groups: [PDFSearchPageGroup]
    let keyword: String
    @Binding var scrollPositionID: String?
    let restoreCommand: SearchResultRestoreCommand
    let jumpToMatch: (PDFSearchMatch) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            searchResultsScrollView
                .scrollPosition(id: $scrollPositionID, anchor: .top)
                .onAppear {
                    restoreScrollPosition(with: proxy)
                }
                .onChange(of: restoreCommand.id) { _, _ in
                    restoreScrollPosition(with: proxy)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.gray.opacity(0.08))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1)
        }
    }

    private var searchResultsScrollView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in
                    searchPageHeader(group.pageNumber)

                    ForEach(Array(group.matches.enumerated()), id: \.element.id) { index, match in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(0.20))
                                .frame(height: 1)
                                .padding(.horizontal, 10)
                        }

                        searchResultButton(for: match)
                    }
                }
            }
            .scrollTargetLayout()
        }
    }

    private func searchPageHeader(_ pageNumber: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Color.primary.opacity(0.48))
                .frame(height: 2.4)
                .padding(.top, 10)

            Text("\(pageNumber)")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.primary.opacity(0.86))
                .padding(.top, 9)
                .padding(.horizontal, 10)
        }
    }

    private func searchResultButton(for match: PDFSearchMatch) -> some View {
        Button {
            jumpToMatch(match)
        } label: {
            Text(highlightedSnippet(match.snippet))
                .font(.system(size: 12))
                .foregroundColor(.primary.opacity(0.82))
                .lineLimit(5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(match.id)
    }

    private func restoreScrollPosition(with proxy: ScrollViewProxy) {
        guard let targetID = restoreCommand.targetID,
              groups.contains(where: { group in
                  group.matches.contains(where: { $0.id == targetID })
              }) else {
            return
        }

        DispatchQueue.main.async {
            proxy.scrollTo(targetID, anchor: .top)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                proxy.scrollTo(targetID, anchor: .top)
            }
        }
    }

    private func highlightedSnippet(_ snippet: String) -> AttributedString {
        var attributed = AttributedString(snippet)
        guard !keyword.isEmpty else {
            return attributed
        }

        let lowerSnippet = snippet.lowercased()
        let lowerKeyword = keyword.lowercased()
        var searchStart = lowerSnippet.startIndex

        while let range = lowerSnippet.range(of: lowerKeyword, range: searchStart..<lowerSnippet.endIndex) {
            if let attributedRange = Range(range, in: attributed) {
                attributed[attributedRange].backgroundColor = Color(nsColor: .selectedTextBackgroundColor)
            }
            searchStart = range.upperBound
        }

        return attributed
    }
}

private struct SidebarResizeHandleView: View {
    let onDragStarted: () -> Void
    let onDragEnded: (CGFloat) -> Void

    @State private var isDragging = false
    @State private var isHovering = false

    var body: some View {
        ZStack {
            Color.clear

            Rectangle()
                .fill(Color.primary.opacity(isHovering || isDragging ? 0.32 : 0.16))
                .frame(width: isHovering || isDragging ? 2 : 1.2)
        }
            .frame(width: 18)
            .contentShape(Rectangle())
            .onHover { isHovering in
                self.isHovering = isHovering
                if isHovering || isDragging {
                    NSCursor.resizeLeftRight.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            onDragStarted()
                        }
                        NSCursor.resizeLeftRight.set()
                    }
                    .onEnded { value in
                        isDragging = false
                        onDragEnded(value.translation.width)
                        if isHovering {
                            NSCursor.resizeLeftRight.set()
                        } else {
                            NSCursor.arrow.set()
                        }
                    }
            )
    }
}

#if DEBUG
#Preview {
    ContentView()
}
#endif
