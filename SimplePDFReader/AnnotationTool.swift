//
//  AnnotationTool.swift
//  SimplePDFReader
//

import AppKit

enum AnnotationTool: String, CaseIterable, Identifiable {
    case browse
    case pen
    case eraser
    case highlighter
    case underline
    case selectionHighlight
    case strikeThrough
    case rectangle
    case textBox
    case areaSnapshot

    var id: String {
        rawValue
    }

    var showsOptionsBar: Bool {
        self != .browse
    }
}

struct AnnotationStyle {
    var color: NSColor
    var lineWidth: CGFloat

    static let defaultPen = AnnotationStyle(
        color: .systemRed,
        lineWidth: 2.4
    )

    static let defaultPenColorSlots: [NSColor] = [
        .systemRed,
        .systemGreen,
        .black
    ]

    static let defaultPenLineWidths: [CGFloat] = [
        1.2,
        2.4,
        4.0
    ]
}
