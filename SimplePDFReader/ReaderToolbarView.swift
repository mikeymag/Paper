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
        HStack {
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
        .padding(8)
        .background(Color.gray.opacity(0.12))
        .overlay(alignment: .leading) {
            GeometryReader { geometry in
                let penX = geometry.size.width * 0.40
                let eraserX = geometry.size.width * 0.45
                let highlighterX = geometry.size.width * 0.50
                let textBoxX = geometry.size.width * 0.55

                ZStack {
                    Button {
                        toggleAnnotationTool(.pen)
                    } label: {
                        PenToolIconView(isSelected: selectedAnnotationTool == .pen)
                            .frame(width: 29, height: 29)
                            .frame(width: 40, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("笔")
                    .position(
                        x: penX,
                        y: geometry.size.height / 2
                    )

                    Button {
                        toggleAnnotationTool(.eraser)
                    } label: {
                        EraserToolIconView(isSelected: selectedAnnotationTool == .eraser)
                            .frame(width: 29, height: 29)
                            .frame(width: 40, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("橡皮")
                    .position(
                        x: eraserX,
                        y: geometry.size.height / 2
                    )

                    Button {
                        toggleAnnotationTool(.highlighter)
                    } label: {
                        HighlighterToolIconView(isSelected: selectedAnnotationTool == .highlighter)
                            .frame(width: 29, height: 29)
                            .frame(width: 40, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("荧光笔")
                    .position(
                        x: highlighterX - 4,
                        y: geometry.size.height / 2 + 1.5
                    )

                    Button {
                        toggleAnnotationTool(.textBox)
                    } label: {
                        TextBoxToolIconView(isSelected: selectedAnnotationTool == .textBox)
                            .frame(width: 29, height: 29)
                            .frame(width: 40, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("文本框")
                    .position(
                        x: textBoxX - 4,
                        y: geometry.size.height / 2
                    )
                }
            }
        }
    }

    private func toggleAnnotationTool(_ tool: AnnotationTool) {
        selectedAnnotationTool = selectedAnnotationTool == tool ? .browse : tool
    }
}
