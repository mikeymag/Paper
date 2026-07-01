//
//  PDFTabBarView.swift
//  SimplePDFReader
//

import SwiftUI

struct PDFTabItem: Identifiable, Equatable {
    let id: String
    let title: String
}

struct PDFTabBarView: View {
    let tabs: [PDFTabItem]
    let selectedTabID: String?
    let isSidebarVisible: Bool
    let toggleSidebar: () -> Void
    let selectTab: (PDFTabItem) -> Void
    let closeTab: (PDFTabItem) -> Void
    let renameTab: (PDFTabItem) -> Void
    let revealTabInFinder: (PDFTabItem) -> Void

    @State private var hoveredTabID: String?

    var body: some View {
        HStack(spacing: 0) {
            Button {
                toggleSidebar()
            } label: {
                SidebarToggleIcon(isActive: isSidebarVisible)
                    .frame(width: 24, height: 24)
                    .frame(width: 42, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isSidebarVisible ? "隐藏侧边栏" : "显示侧边栏")

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 22)

            if tabs.isEmpty {
                Text("未打开 PDF")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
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

    private func tabView(_ tab: PDFTabItem) -> some View {
        let isSelected = selectedTabID == tab.id
        let isHovered = hoveredTabID == tab.id
        let showsCloseButton = isSelected || isHovered
        let foregroundColor = Color.primary.opacity(0.62)
        let closeColor = Color.primary.opacity(0.62)
        let titleLeadingPadding: CGFloat = 32
        let titleTrailingPadding: CGFloat = 8

        return ZStack(alignment: .leading) {
            Button {
                selectTab(tab)
            } label: {
                Text(tab.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? foregroundColor : .secondary)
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
                    CloseTabIcon(color: closeColor)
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

private struct SidebarToggleIcon: View {
    let isActive: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.primary.opacity(isActive ? 0.82 : 0.42), lineWidth: 1.3)

            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.primary.opacity(isActive ? 0.62 : 0.24))
                    .frame(width: 7)

                Spacer()
            }
            .padding(4)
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
