//
//  PDFTabBarView.swift
//  Paper
//

import SwiftUI

struct PDFTabItem: Identifiable, Equatable {
    let id: String
    let title: String
}

struct PDFTabBarView: View {
    let tabs: [PDFTabItem]
    let selectedTabID: String?
    let openPDF: () -> Void
    let saveCurrentPDF: () -> Void
    let saveCurrentPDFAs: () -> Void
    let quitApp: () -> Void
    let openOCRSettings: () -> Void
    let openTranslationSettings: () -> Void
    let startPresentation: () -> Void
    @Binding var readerBackground: ReaderBackgroundSettings
    let selectTab: (PDFTabItem) -> Void
    let closeTab: (PDFTabItem) -> Void
    let renameTab: (PDFTabItem) -> Void
    let revealTabInFinder: (PDFTabItem) -> Void

    @State private var hoveredTabID: String?
    @State private var showsBackground = false

    var body: some View {
        HStack(spacing: 0) {
            fileButton
                .padding(.horizontal, 6)

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 22)

            if tabs.isEmpty {
                Text("未打开 PDF")
                    .font(.system(size: 12))
                    .foregroundStyle(ReaderToolbarPalette.icon)
                    .frame(maxWidth: .infinity, minHeight: 34)
            } else {
                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        tabView(tab)

                        if tab.id != tabs.last?.id {
                            Rectangle()
                                .fill(Color.primary.opacity(0.09))
                                .frame(width: 1, height: 20)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 34)
        .background(Color.gray.opacity(0.10))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(height: 1)
        }
    }

    private var fileButton: some View {
        Button {
            openPDF()
        } label: {
            OpenPDFIcon()
                .stroke(Color.primary.opacity(0.84), lineWidth: 1.9)
                .frame(width: 21.6, height: 21.6)
                .frame(width: 42, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("打开 PDF")
        .accessibilityLabel("打开 PDF")
        .popover(isPresented: $showsBackground, attachmentAnchor: .point(UnitPoint(x: 2.85, y: 1)), arrowEdge: .bottom) {
            ReaderBackgroundPopover(settings: $readerBackground)
        }
        .contextMenu {
            Button("保存") {
                saveCurrentPDF()
            }

            Button("另存为") {
                saveCurrentPDFAs()
            }

            Button("OCR API") {
                    openOCRSettings()
            }

            Button("翻译 API") {
                    openTranslationSettings()
            }

            Divider()
            Button("背景色") { showsBackground = true }
            Button("演示模式", action: startPresentation)
                .disabled(selectedTabID == nil)
            Divider()

            Button("退出") {
                quitApp()
            }
        }

    }

    private func tabView(_ tab: PDFTabItem) -> some View {
        let isSelected = selectedTabID == tab.id
        let isHovered = hoveredTabID == tab.id
        let showsCloseButton = isSelected || isHovered
        let titleLeadingPadding: CGFloat = 32
        let titleTrailingPadding: CGFloat = 8

        return ZStack(alignment: .leading) {
            Button {
                selectTab(tab)
            } label: {
                Text(tab.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(ReaderToolbarPalette.icon)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, titleLeadingPadding)
                    .padding(.trailing, titleTrailingPadding)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .clipped()
                    .contentShape(Rectangle())
                    .background(
                        Rectangle()
                            .fill(isSelected ? Color.gray.opacity(0.12) : Color.white.opacity(0.42))
                    )
            }
            .buttonStyle(.plain)
            .help(tab.title)

            if showsCloseButton {
                Button {
                    closeTab(tab)
                } label: {
                    CloseTabIcon(color: ReaderToolbarPalette.icon)
                        .frame(width: 14, height: 14)
                        .frame(width: 24, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("关闭")
                .padding(.leading, 4)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 34)
        .contentShape(Rectangle())
        .contextMenu {
            Button("重命名") {
                renameTab(tab)
            }

            Button("在访达中显示") {
                revealTabInFinder(tab)
            }
        }
        .onHover { isHovering in
            hoveredTabID = isHovering ? tab.id : (hoveredTabID == tab.id ? nil : hoveredTabID)
        }
    }
}

private struct CloseTabIcon: View {
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                let inset = min(geometry.size.width, geometry.size.height) * 0.28
                path.move(to: CGPoint(x: inset, y: inset))
                path.addLine(to: CGPoint(x: geometry.size.width - inset, y: geometry.size.height - inset))
                path.move(to: CGPoint(x: geometry.size.width - inset, y: inset))
                path.addLine(to: CGPoint(x: inset, y: geometry.size.height - inset))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }
}
