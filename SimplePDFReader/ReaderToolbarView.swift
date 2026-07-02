//
//  ReaderToolbarView.swift
//  SimplePDFReader
//

import SwiftUI

struct ReaderToolbarView: View {
    @Binding var selectedAnnotationTool: AnnotationTool
    @Binding var searchText: String
    let dismissSignal: Int
    let dismissSearch: () -> Void
    let showsSearchField: Bool

    let openPDF: () -> Void
    let saveCurrentPDF: () -> Void
    let saveCurrentPDFAs: () -> Void
    let quitApp: () -> Void
    let zoomOut: () -> Void
    let zoomIn: () -> Void
    let fitWidth: () -> Void

    var body: some View {
        ZStack {
            HStack(spacing: 10) {
                Button {
                    dismissSearch()
                    openPDF()
                } label: {
                    OpenPDFIcon()
                        .stroke(Color.primary.opacity(0.72), lineWidth: 1.55)
                        .frame(width: 18, height: 18)
                }
                .help("打开 PDF")
                .contextMenu {
                    Button("保存") {
                        saveCurrentPDF()
                    }

                    Button("另存为") {
                        saveCurrentPDFAs()
                    }

                    Button("退出") {
                        quitApp()
                    }
                }

                Divider()
                    .frame(height: 24)

                Button {
                    dismissSearch()
                    zoomOut()
                } label: {
                    ZoomSymbolIcon(kind: .minus)
                        .stroke(Color.primary.opacity(0.72), lineWidth: 1.55)
                        .frame(width: 12, height: 12)
                        .frame(width: 18, height: 18)
                }
                .help("缩小")

                Button {
                    dismissSearch()
                    zoomIn()
                } label: {
                    ZoomSymbolIcon(kind: .plus)
                        .stroke(Color.primary.opacity(0.72), lineWidth: 1.55)
                        .frame(width: 12, height: 12)
                        .frame(width: 18, height: 18)
                }
                .help("放大")

                Button {
                    dismissSearch()
                    fitWidth()
                } label: {
                    FitWidthIcon()
                        .stroke(Color.primary.opacity(0.72), lineWidth: 1.45)
                        .frame(width: 21.85, height: 16.1)
                        .frame(width: 23, height: 18)
                }
                .help("适应宽度")

                Spacer()
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)

            HStack(spacing: 26.4) {
                annotationToolButton(.pen) {
                    PenToolIconView(isSelected: selectedAnnotationTool == .pen)
                }

                annotationToolButton(.eraser) {
                    EraserToolIconView(isSelected: selectedAnnotationTool == .eraser)
                }

                annotationToolButton(.highlighter) {
                    HighlighterToolIconView(isSelected: selectedAnnotationTool == .highlighter)
                }

                annotationToolButton(.textBox) {
                    TextBoxToolIconView(isSelected: selectedAnnotationTool == .textBox)
                }
            }
            .offset(x: 21.5)

            if showsSearchField {
                HStack {
                    Spacer()

                    SearchFieldView(
                        searchText: $searchText,
                        dismissSignal: dismissSignal
                    )
                        .frame(width: 214, height: 28)
                }
                .padding(.trailing, 14)
            }
        }
        .frame(height: 47.88)
        .background(Color.gray.opacity(0.12))
    }

    private func annotationToolButton<Icon: View>(
        _ tool: AnnotationTool,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button {
            toggleAnnotationTool(tool)
        } label: {
            icon()
                .frame(width: 33.06, height: 33.06)
                .frame(width: 45.6, height: 38.76)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText(for: tool))
    }

    private func helpText(for tool: AnnotationTool) -> String {
        switch tool {
        case .pen:
            return "笔"
        case .eraser:
            return "橡皮"
        case .highlighter:
            return "荧光笔"
        case .textBox:
            return "文本框"
        default:
            return ""
        }
    }

    private func toggleAnnotationTool(_ tool: AnnotationTool) {
        dismissSearch()
        selectedAnnotationTool = selectedAnnotationTool == tool ? .browse : tool
    }
}

struct OpenPDFIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let pageRect = CGRect(
            x: rect.minX + rect.width * 0.22,
            y: rect.minY + rect.height * 0.10,
            width: rect.width * 0.56,
            height: rect.height * 0.78
        )
        let foldSize = min(pageRect.width, pageRect.height) * 0.22

        path.move(to: CGPoint(x: pageRect.minX, y: pageRect.minY))
        path.addLine(to: CGPoint(x: pageRect.maxX - foldSize, y: pageRect.minY))
        path.addLine(to: CGPoint(x: pageRect.maxX, y: pageRect.minY + foldSize))
        path.addLine(to: CGPoint(x: pageRect.maxX, y: pageRect.maxY))
        path.addLine(to: CGPoint(x: pageRect.minX, y: pageRect.maxY))
        path.closeSubpath()

        path.move(to: CGPoint(x: pageRect.maxX - foldSize, y: pageRect.minY))
        path.addLine(to: CGPoint(x: pageRect.maxX - foldSize, y: pageRect.minY + foldSize))
        path.addLine(to: CGPoint(x: pageRect.maxX, y: pageRect.minY + foldSize))
        return path
    }
}

private struct ZoomSymbolIcon: Shape {
    enum Kind {
        case minus
        case plus
    }

    let kind: Kind

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.18, y: rect.midY))

        if kind == .plus {
            path.move(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.18))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.18))
        }

        return path
    }
}

private struct FitWidthIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let sideInset = rect.width * 0.10
        let arrowInset = rect.width * 0.26
        let centerY = rect.midY
        let topY = rect.minY + rect.height * 0.16
        let bottomY = rect.maxY - rect.height * 0.16

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + sideInset, y: topY))
        path.addLine(to: CGPoint(x: rect.minX + sideInset, y: bottomY))
        path.move(to: CGPoint(x: rect.maxX - sideInset, y: topY))
        path.addLine(to: CGPoint(x: rect.maxX - sideInset, y: bottomY))

        path.move(to: CGPoint(x: rect.minX + arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.maxX - arrowInset, y: centerY))

        path.move(to: CGPoint(x: rect.minX + arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.minX + arrowInset + rect.width * 0.09, y: centerY - rect.height * 0.13))
        path.move(to: CGPoint(x: rect.minX + arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.minX + arrowInset + rect.width * 0.09, y: centerY + rect.height * 0.13))

        path.move(to: CGPoint(x: rect.maxX - arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.maxX - arrowInset - rect.width * 0.09, y: centerY - rect.height * 0.13))
        path.move(to: CGPoint(x: rect.maxX - arrowInset, y: centerY))
        path.addLine(to: CGPoint(x: rect.maxX - arrowInset - rect.width * 0.09, y: centerY + rect.height * 0.13))
        return path
    }
}

private struct SearchFieldView: View {
    @Binding var searchText: String
    let dismissSignal: Int

    @FocusState private var isSearchFocused: Bool

    var body: some View {
        HStack(spacing: 7) {
            SearchMagnifierIcon()
                .stroke(Color.primary.opacity(0.48), lineWidth: 1.4)
                .frame(width: 14, height: 14)

            TextField("", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(.primary.opacity(0.86))
                .focused($isSearchFocused)
                .lineLimit(1)

            ZStack {
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        isSearchFocused = true
                    } label: {
                        SearchClearIcon()
                            .stroke(Color.primary.opacity(0.54), lineWidth: 1.35)
                            .frame(width: 9.5, height: 9.5)
                            .frame(width: 18, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 18, height: 22)
        }
        .padding(.leading, 9)
        .padding(.trailing, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.white.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color.primary.opacity(0.16), lineWidth: 1)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onTapGesture {
            isSearchFocused = true
        }
        .onChange(of: dismissSignal) { _, _ in
            isSearchFocused = false
        }
    }
}

private struct SearchMagnifierIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) * 0.32
        let center = CGPoint(
            x: rect.minX + rect.width * 0.43,
            y: rect.minY + rect.height * 0.43
        )
        var path = Path()
        path.addEllipse(
            in: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        )
        path.move(
            to: CGPoint(
                x: center.x + radius * 0.68,
                y: center.y + radius * 0.68
            )
        )
        path.addLine(
            to: CGPoint(
                x: rect.maxX - rect.width * 0.12,
                y: rect.maxY - rect.height * 0.12
            )
        )
        return path
    }
}

private struct SearchClearIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}
