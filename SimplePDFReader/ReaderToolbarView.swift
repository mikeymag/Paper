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
                    x: geometry.size.width * 0.33,
                    y: geometry.size.height / 2
                )
            }
        }
    }

    private func toggleAnnotationTool(_ tool: AnnotationTool) {
        selectedAnnotationTool = selectedAnnotationTool == tool ? .browse : tool
    }
}
