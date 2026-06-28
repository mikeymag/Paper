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
        lineWidth: 1.2
    )

    static let defaultPenColorSlots: [NSColor] = [
        .systemRed,
        .systemGreen,
        .black
    ]

    static let defaultPenLineWidths: [CGFloat] = [
        1.2,
        2.4,
        3.2
    ]
}

struct AnnotationSettings {
    var penColorSlots: [NSColor]
    var penLineWidths: [CGFloat]
    var selectedPenColorIndex: Int
    var selectedPenLineWidthIndex: Int

    var penStyle: AnnotationStyle {
        guard !penColorSlots.isEmpty, !penLineWidths.isEmpty else {
            return .defaultPen
        }

        let colorIndex = clampedSelectedPenColorIndex
        let lineWidthIndex = clampedSelectedPenLineWidthIndex

        return AnnotationStyle(
            color: penColorSlots[colorIndex],
            lineWidth: penLineWidths[lineWidthIndex]
        )
    }

    var clampedSelectedPenColorIndex: Int {
        guard !penColorSlots.isEmpty else {
            return 0
        }

        return min(max(selectedPenColorIndex, 0), penColorSlots.count - 1)
    }

    var clampedSelectedPenLineWidthIndex: Int {
        guard !penLineWidths.isEmpty else {
            return 0
        }

        return min(max(selectedPenLineWidthIndex, 0), penLineWidths.count - 1)
    }

    static let defaultValue = AnnotationSettings(
        penColorSlots: AnnotationStyle.defaultPenColorSlots,
        penLineWidths: AnnotationStyle.defaultPenLineWidths,
        selectedPenColorIndex: 0,
        selectedPenLineWidthIndex: 0
    )
}

struct AnnotationSettingsStore {
    private let defaults: UserDefaults
    private let storageKey = "AnnotationSettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AnnotationSettings {
        guard let dictionary = defaults.dictionary(forKey: storageKey) else {
            return .defaultValue
        }

        let colorSlots = (dictionary["penColorSlots"] as? [[String: Any]])?.compactMap {
            NSColor(dictionary: $0)
        }
        let lineWidths = (dictionary["penLineWidths"] as? [Any])?.compactMap {
            Self.cgFloat(from: $0)
        }

        let settings = AnnotationSettings(
            penColorSlots: colorSlots?.prefix(3).map { $0 } ?? AnnotationStyle.defaultPenColorSlots,
            penLineWidths: lineWidths?.prefix(3).map { Self.clampedLineWidth($0) } ?? AnnotationStyle.defaultPenLineWidths,
            selectedPenColorIndex: dictionary["selectedPenColorIndex"] as? Int ?? 0,
            selectedPenLineWidthIndex: dictionary["selectedPenLineWidthIndex"] as? Int ?? 0
        )

        return AnnotationSettings(
            penColorSlots: settings.penColorSlots.count == 3 ? settings.penColorSlots : AnnotationStyle.defaultPenColorSlots,
            penLineWidths: settings.penLineWidths.count == 3 ? settings.penLineWidths : AnnotationStyle.defaultPenLineWidths,
            selectedPenColorIndex: settings.clampedSelectedPenColorIndex,
            selectedPenLineWidthIndex: settings.clampedSelectedPenLineWidthIndex
        )
    }

    func save(
        penColorSlots: [NSColor],
        penLineWidths: [CGFloat],
        selectedPenColorIndex: Int,
        selectedPenLineWidthIndex: Int
    ) {
        let settings = AnnotationSettings(
            penColorSlots: penColorSlots.count == 3 ? penColorSlots : AnnotationStyle.defaultPenColorSlots,
            penLineWidths: penLineWidths.count == 3 ? penLineWidths.map { Self.clampedLineWidth($0) } : AnnotationStyle.defaultPenLineWidths,
            selectedPenColorIndex: selectedPenColorIndex,
            selectedPenLineWidthIndex: selectedPenLineWidthIndex
        )

        let dictionary: [String: Any] = [
            "penColorSlots": settings.penColorSlots.map { $0.dictionaryRepresentation },
            "penLineWidths": settings.penLineWidths.map { Double($0) },
            "selectedPenColorIndex": settings.clampedSelectedPenColorIndex,
            "selectedPenLineWidthIndex": settings.clampedSelectedPenLineWidthIndex
        ]
        defaults.set(dictionary, forKey: storageKey)
    }

    private static func clampedLineWidth(_ lineWidth: CGFloat) -> CGFloat {
        min(max(lineWidth, 0.2), 5)
    }

    private static func cgFloat(from value: Any) -> CGFloat? {
        if let value = value as? CGFloat {
            return value
        }

        if let value = value as? NSNumber {
            return CGFloat(truncating: value)
        }

        if let value = value as? Double {
            return CGFloat(value)
        }

        return nil
    }
}

private extension NSColor {
    convenience init?(dictionary: [String: Any]) {
        guard let red = Self.colorComponent(named: "red", in: dictionary),
              let green = Self.colorComponent(named: "green", in: dictionary),
              let blue = Self.colorComponent(named: "blue", in: dictionary),
              let alpha = Self.colorComponent(named: "alpha", in: dictionary) else {
            return nil
        }

        self.init(calibratedRed: red, green: green, blue: blue, alpha: alpha)
    }

    private static func colorComponent(named name: String, in dictionary: [String: Any]) -> CGFloat? {
        if let value = dictionary[name] as? CGFloat {
            return value
        }

        if let value = dictionary[name] as? NSNumber {
            return CGFloat(truncating: value)
        }

        if let value = dictionary[name] as? Double {
            return CGFloat(value)
        }

        return nil
    }

    var dictionaryRepresentation: [String: CGFloat] {
        let color = usingColorSpace(.deviceRGB) ?? .systemRed

        return [
            "red": color.redComponent,
            "green": color.greenComponent,
            "blue": color.blueComponent,
            "alpha": color.alphaComponent
        ]
    }
}
