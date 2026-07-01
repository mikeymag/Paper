//
//  ReaderToolbarView.swift
//  SimplePDFReader
//

import SwiftUI

struct ReaderToolbarView: View {
    @Binding var selectedAnnotationTool: AnnotationTool

    let openPDF: () -> Void
    let zoomOut: () -> Void
    let zoomIn: () -> Void
    let fitWidth: () -> Void

    var body: some View {
        ZStack {
            HStack(spacing: 10) {
                Button("打开 PDF") {
                    openPDF()
                }

                Divider()
                    .frame(height: 24)

                Button("−") {
                    zoomOut()
                }
                .font(.title2)

                Button("+") {
                    zoomIn()
                }
                .font(.title2)

                Button("适应宽度") {
                    fitWidth()
                }

                Spacer()
            }
            .padding(.horizontal, 8)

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
        }
        .frame(height: 42)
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
                .frame(width: 29, height: 29)
                .frame(width: 40, height: 34)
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
        selectedAnnotationTool = selectedAnnotationTool == tool ? .browse : tool
    }
}
