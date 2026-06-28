//
//  ContentView.swift
//  SimplePDFReader
//

import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct ContentView: View {
    private let readingPositionStore = ReadingPositionStore()

    @State private var pdfDocument: PDFDocument?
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

    @State private var isPageIndicatorHovered: Bool = false
    @State private var isEditingPageNumber: Bool = false
    @State private var pageInputText: String = ""

    @State private var pageHistory: [Int] = []
    @State private var isMemoryIndicatorHovered: Bool = false

    @FocusState private var isPageInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {

            // 顶部工具栏
            HStack {
                Button("打开 PDF") {
                    openPDF()
                }

                Divider()
                    .frame(height: 24)

                Button("−") {
                    sendZoomCommand(.zoomOut)
                }
                .font(.title2)

                Button("+") {
                    sendZoomCommand(.zoomIn)
                }
                .font(.title2)

                Button("适应宽度") {
                    sendZoomCommand(.fitWidth)
                }

                Spacer()
            }
            .padding(8)
            .background(Color.gray.opacity(0.12))

            // PDF 显示区域
            if let document = pdfDocument {
                ZStack(alignment: .bottomTrailing) {
                    PDFKitView(
                        document: document,
                        zoomCommand: $zoomCommand,
                        pageCommand: $pageCommand,
                        currentPageNumber: $currentPageNumber,
                        totalPageCount: $totalPageCount
                    ) { previousPageNumber, currentPageNumber in
                        rememberPageChange(
                            from: previousPageNumber,
                            to: currentPageNumber
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottomTrailing) {
                        rightCornerControlsArea
                    }
                    .overlay(alignment: .bottomLeading) {
                        memoryHoverArea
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
    }

    private var rightCornerControlsArea: some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())

            if isPageIndicatorHovered || isEditingPageNumber {
                pageIndicatorView
                    .padding(.trailing, 18)
                    .padding(.bottom, 18)

                bottomJumpView
                    .padding(.trailing, 28)
                    .padding(.bottom, 64)
            }
        }
        .frame(width: 190, height: 140)
        .onHover { hovering in
            isPageIndicatorHovered = hovering
        }
        .zIndex(10)
    }

    private var memoryHoverArea: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())

            if isMemoryIndicatorHovered, pageHistory.last != nil {
                memoryIndicatorView
                    .padding(.leading, 18)
                    .padding(.bottom, 18)
            }
        }
        .frame(width: 270, height: 120)
        .onHover { hovering in
            isMemoryIndicatorHovered = hovering
        }
        .zIndex(10)
    }

    private var pageIndicatorView: some View {
        HStack(spacing: 4) {
            if isEditingPageNumber {
                TextField("", text: $pageInputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium, design: .default))
                    .frame(width: 42)
                    .multilineTextAlignment(.center)
                    .focused($isPageInputFocused)
                    .onSubmit {
                        confirmPageJump()
                    }
                    .onChange(of: isPageInputFocused) { _, focused in
                        if !focused && isEditingPageNumber {
                            cancelPageEditing()
                        }
                    }
            } else {
                Text("\(currentPageNumber)")
                    .font(.system(size: 14, weight: .medium, design: .default))
                    .foregroundColor(.primary)
                    .padding(.horizontal, 3)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        beginPageEditing()
                    }
            }

            Text("/")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)

            Text("\(totalPageCount)")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.22))
        )
    }

    private var bottomJumpView: some View {
        Button {
            jumpToBottomPage()
        } label: {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color.gray.opacity(0.62))
                .frame(width: 29, height: 29)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var memoryIndicatorView: some View {
        Button {
            jumpToRememberedPage()
        } label: {
            Text("\(pageHistory.last ?? 0)")
                .font(.system(size: 14, weight: .medium, design: .default))
                .foregroundColor(.primary)
                .frame(minWidth: 42)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.22))
                )
        }
        .buttonStyle(.plain)
    }

    private func openPDF() {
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
                    self.pdfDocument = document
                    self.currentPageNumber = 1
                    self.totalPageCount = document.pageCount
                    self.isPageIndicatorHovered = false
                    self.isEditingPageNumber = false
                    self.pageInputText = ""
                    self.pageHistory = []
                    self.isMemoryIndicatorHovered = false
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

    private func beginPageEditing() {
        pageInputText = ""
        isEditingPageNumber = true

        DispatchQueue.main.async {
            isPageInputFocused = true
        }
    }

    private func cancelPageEditing() {
        isEditingPageNumber = false
        pageInputText = ""
    }

    private func confirmPageJump() {
        let trimmed = pageInputText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let targetPage = Int(trimmed),
              targetPage >= 1,
              targetPage <= totalPageCount else {
            cancelPageEditing()
            return
        }

        sendPageCommand(.goToPage, pageNumber: targetPage)

        isEditingPageNumber = false
        pageInputText = ""
        isPageInputFocused = false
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
}

#Preview {
    ContentView()
}
