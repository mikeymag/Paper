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
        .black,
        .systemBlue
    ]

    static let defaultPenLineWidths: [CGFloat] = [
        1.2,
        2.4,
        3.2
    ]
}

enum PenMode {
    case freehand
    case textUnderline
    case geometricShape
}

enum GeometricShape {
    case rectangle
    case triangle
    case ellipse
    case arrow
}

enum EraserMode {
    case wholeStroke
    case partial
}

struct EraserStyle {
    var diameter: CGFloat
    var mode: EraserMode

    static let defaultStyle = EraserStyle(
        diameter: 6,
        mode: .wholeStroke
    )

    static let defaultDiameters: [CGFloat] = [6, 8, 10]
}

struct AnnotationSettings {
    var penColorSlots: [NSColor]
    var penLineWidths: [CGFloat]
    var eraserDiameters: [CGFloat]
    var selectedPenColorIndex: Int
    var selectedPenLineWidthIndex: Int
    var penMode: PenMode
    var selectedGeometricShape: GeometricShape
    var selectedEraserDiameterIndex: Int
    var eraserMode: EraserMode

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

    var eraserStyle: EraserStyle {
        guard !eraserDiameters.isEmpty else {
            return .defaultStyle
        }

        return EraserStyle(
            diameter: eraserDiameters[clampedSelectedEraserDiameterIndex],
            mode: eraserMode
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

    var clampedSelectedEraserDiameterIndex: Int {
        guard !eraserDiameters.isEmpty else {
            return 0
        }

        return min(max(selectedEraserDiameterIndex, 0), eraserDiameters.count - 1)
    }

    static let defaultValue = AnnotationSettings(
        penColorSlots: AnnotationStyle.defaultPenColorSlots,
        penLineWidths: AnnotationStyle.defaultPenLineWidths,
        eraserDiameters: EraserStyle.defaultDiameters,
        selectedPenColorIndex: 0,
        selectedPenLineWidthIndex: 0,
        penMode: .freehand,
        selectedGeometricShape: .rectangle,
        selectedEraserDiameterIndex: 0,
        eraserMode: .wholeStroke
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
        let eraserDiameters = (dictionary["eraserDiameters"] as? [Any])?.compactMap {
            Self.cgFloat(from: $0)
        }
        let penMode = Self.penMode(from: dictionary["penMode"] as? String)
        let selectedGeometricShape = Self.geometricShape(from: dictionary["selectedGeometricShape"] as? String)
        let eraserMode = Self.eraserMode(from: dictionary["eraserMode"] as? String)

        let settings = AnnotationSettings(
            penColorSlots: colorSlots?.prefix(4).map { $0 } ?? AnnotationStyle.defaultPenColorSlots,
            penLineWidths: lineWidths?.prefix(3).map { Self.clampedLineWidth($0) } ?? AnnotationStyle.defaultPenLineWidths,
            eraserDiameters: eraserDiameters?.prefix(3).map { Self.clampedEraserDiameter($0) } ?? EraserStyle.defaultDiameters,
            selectedPenColorIndex: dictionary["selectedPenColorIndex"] as? Int ?? 0,
            selectedPenLineWidthIndex: dictionary["selectedPenLineWidthIndex"] as? Int ?? 0,
            penMode: penMode,
            selectedGeometricShape: selectedGeometricShape,
            selectedEraserDiameterIndex: dictionary["selectedEraserDiameterIndex"] as? Int ?? 0,
            eraserMode: eraserMode
        )

        return AnnotationSettings(
            penColorSlots: Self.normalizedPenColorSlots(settings.penColorSlots),
            penLineWidths: settings.penLineWidths.count == 3 ? settings.penLineWidths : AnnotationStyle.defaultPenLineWidths,
            eraserDiameters: settings.eraserDiameters.count == 3 ? settings.eraserDiameters : EraserStyle.defaultDiameters,
            selectedPenColorIndex: settings.clampedSelectedPenColorIndex,
            selectedPenLineWidthIndex: settings.clampedSelectedPenLineWidthIndex,
            penMode: settings.penMode,
            selectedGeometricShape: settings.selectedGeometricShape,
            selectedEraserDiameterIndex: settings.clampedSelectedEraserDiameterIndex,
            eraserMode: settings.eraserMode
        )
    }

    func save(
        penColorSlots: [NSColor],
        penLineWidths: [CGFloat],
        selectedPenColorIndex: Int,
        selectedPenLineWidthIndex: Int,
        penMode: PenMode,
        selectedGeometricShape: GeometricShape,
        eraserDiameters: [CGFloat],
        selectedEraserDiameterIndex: Int,
        eraserMode: EraserMode
    ) {
        let settings = AnnotationSettings(
            penColorSlots: Self.normalizedPenColorSlots(penColorSlots),
            penLineWidths: penLineWidths.count == 3 ? penLineWidths.map { Self.clampedLineWidth($0) } : AnnotationStyle.defaultPenLineWidths,
            eraserDiameters: eraserDiameters.count == 3 ? eraserDiameters.map { Self.clampedEraserDiameter($0) } : EraserStyle.defaultDiameters,
            selectedPenColorIndex: selectedPenColorIndex,
            selectedPenLineWidthIndex: selectedPenLineWidthIndex,
            penMode: penMode,
            selectedGeometricShape: selectedGeometricShape,
            selectedEraserDiameterIndex: selectedEraserDiameterIndex,
            eraserMode: eraserMode
        )

        let dictionary: [String: Any] = [
            "penColorSlots": settings.penColorSlots.map { $0.dictionaryRepresentation },
            "penLineWidths": settings.penLineWidths.map { Double($0) },
            "eraserDiameters": settings.eraserDiameters.map { Double($0) },
            "selectedPenColorIndex": settings.clampedSelectedPenColorIndex,
            "selectedPenLineWidthIndex": settings.clampedSelectedPenLineWidthIndex,
            "penMode": Self.string(from: settings.penMode),
            "selectedGeometricShape": Self.string(from: settings.selectedGeometricShape),
            "selectedEraserDiameterIndex": settings.clampedSelectedEraserDiameterIndex,
            "eraserMode": Self.string(from: settings.eraserMode)
        ]
        defaults.set(dictionary, forKey: storageKey)
    }

    private static func clampedLineWidth(_ lineWidth: CGFloat) -> CGFloat {
        min(max(lineWidth, 0.2), 5)
    }

    private static func normalizedPenColorSlots(_ colorSlots: [NSColor]) -> [NSColor] {
        var slots = Array(colorSlots.prefix(4))

        while slots.count < 4 {
            slots.append(AnnotationStyle.defaultPenColorSlots[slots.count])
        }

        return slots
    }

    private static func clampedEraserDiameter(_ diameter: CGFloat) -> CGFloat {
        min(max(diameter, 3), 16.8)
    }

    private static func eraserMode(from string: String?) -> EraserMode {
        string == "partial" ? .partial : .wholeStroke
    }

    private static func penMode(from string: String?) -> PenMode {
        switch string {
        case "textUnderline":
            return .textUnderline

        case "geometricShape":
            return .geometricShape

        default:
            return .freehand
        }
    }

    private static func string(from penMode: PenMode) -> String {
        switch penMode {
        case .freehand:
            return "freehand"

        case .textUnderline:
            return "textUnderline"

        case .geometricShape:
            return "geometricShape"
        }
    }

    private static func geometricShape(from string: String?) -> GeometricShape {
        switch string {
        case "triangle":
            return .triangle

        case "ellipse":
            return .ellipse

        case "arrow":
            return .arrow

        default:
            return .rectangle
        }
    }

    private static func string(from shape: GeometricShape) -> String {
        switch shape {
        case .rectangle:
            return "rectangle"

        case .triangle:
            return "triangle"

        case .ellipse:
            return "ellipse"

        case .arrow:
            return "arrow"
        }
    }

    private static func string(from eraserMode: EraserMode) -> String {
        eraserMode == .partial ? "partial" : "wholeStroke"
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
