//
//  AnnotationOptionsBarView.swift
//  SimplePDFReader
//

import SwiftUI
import AppKit

struct AnnotationOptionsBarView: View {
    let selectedAnnotationTool: AnnotationTool

    @Binding var penStyle: AnnotationStyle
    @Binding var penColorSlots: [NSColor]
    @Binding var penLineWidths: [CGFloat]
    @Binding var selectedPenColorIndex: Int
    @Binding var selectedPenLineWidthIndex: Int

    let onSettingsChanged: () -> Void
    let suppressNextPDFClick: () -> Void

    @State private var isShowingColorPicker: Bool = false
    @State private var colorPickerHue: CGFloat = 0
    @State private var colorPickerSaturation: CGFloat = 1
    @State private var colorPickerBrightness: CGFloat = 1
    @State private var activeLineWidthPopoverIndex: Int?
    @State private var selectedEraserDiameterIndex: Int = 0

    private let eraserDiameters: [CGFloat] = [7, 9, 11]

    var body: some View {
        if selectedAnnotationTool.showsOptionsBar {
            HStack(spacing: 14.4) {
                switch selectedAnnotationTool {
                case .pen:
                    penOptionsView

                case .eraser:
                    eraserOptionsView

                default:
                    EmptyView()
                }
            }
            .frame(height: 47)
            .padding(.horizontal, 21.6)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 8.4,
                    bottomTrailingRadius: 8.4,
                    topTrailingRadius: 0
                )
                .fill(Color.gray.opacity(0.18))
            )
            .frame(maxWidth: .infinity)
        }
    }

    private var eraserOptionsView: some View {
        HStack(spacing: 14.4) {
            HStack(spacing: 11.5) {
                ForEach(eraserDiameters.indices, id: \.self) { index in
                    eraserDiameterDot(index: index)
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.4)
        }
    }

    private var penOptionsView: some View {
        HStack(spacing: 14.4) {
            ForEach(0..<3, id: \.self) { index in
                colorDot(index: index)
            }

            colorWheelButton

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1.2, height: 28.8)
                .padding(.horizontal, 2.4)

            HStack(spacing: 11.5) {
                ForEach(0..<3, id: \.self) { index in
                    lineWidthDot(index: index)
                }
            }
        }
    }

    private func eraserDiameterDot(index: Int) -> some View {
        Button {
            selectedEraserDiameterIndex = index
        } label: {
            Circle()
                .fill(Color.primary.opacity(selectedEraserDiameterIndex == index ? 0.78 : 0.42))
                .frame(
                    width: eraserDiameterDotSize(for: index),
                    height: eraserDiameterDotSize(for: index)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func eraserDiameterDotSize(for index: Int) -> CGFloat {
        guard eraserDiameters.indices.contains(index) else {
            return 8
        }

        return eraserDiameters[index] * 0.5
    }

    private func colorDot(index: Int) -> some View {
        Button {
            selectPenColor(index)
        } label: {
            Circle()
                .fill(Color(nsColor: penColorSlots[index]))
                .frame(
                    width: selectedPenColorIndex == index ? 24 : 17.3,
                    height: selectedPenColorIndex == index ? 24 : 17.3
                )
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.18), lineWidth: 0.6)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private var colorWheelButton: some View {
        ZStack {
            Button {
                prepareColorPickerFromSelectedSlot()
                suppressNextPDFClick()
                isShowingColorPicker = true
            } label: {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        )
                    )
                    .frame(width: 21.6, height: 21.6)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.18), lineWidth: 0.6)
                    )
                    .frame(width: 28.8, height: 28.8)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Color.clear
                .frame(width: 1, height: 1)
                .offset(x: 45.6)
                .popover(isPresented: $isShowingColorPicker, arrowEdge: .bottom) {
                    PenColorPickerPopover(
                        hue: $colorPickerHue,
                        saturation: $colorPickerSaturation,
                        brightness: $colorPickerBrightness,
                        selectedColor: selectedPickerColor,
                        updateColor: applyPickerColor
                    )
                }
        }
    }

    private func lineWidthDot(index: Int) -> some View {
        Button {
            if selectedPenLineWidthIndex == index {
                suppressNextPDFClick()
                activeLineWidthPopoverIndex = index
            } else {
                selectPenLineWidth(index)
            }
        } label: {
            Circle()
                .fill(Color.primary.opacity(selectedPenLineWidthIndex == index ? 0.78 : 0.42))
                .frame(
                    width: lineWidthDotDiameter(for: index),
                    height: lineWidthDotDiameter(for: index)
                )
                .frame(width: 28.8, height: 28.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(
            isPresented: Binding(
                get: { activeLineWidthPopoverIndex == index },
                set: { isPresented in
                    if !isPresented, activeLineWidthPopoverIndex == index {
                        activeLineWidthPopoverIndex = nil
                    }
                }
            ),
            arrowEdge: .top
        ) {
            LineWidthPickerPopover(
                lineWidth: Binding(
                    get: { lineWidth(for: index) },
                    set: { newLineWidth in
                        setLineWidth(newLineWidth, for: index)
                    }
                ),
                updateLineWidth: {
                    updatePenLineWidth()
                    suppressNextPDFClick()
                    onSettingsChanged()
                }
            )
        }
    }

    private var selectedPickerColor: NSColor {
        NSColor(
            calibratedHue: colorPickerHue,
            saturation: colorPickerSaturation,
            brightness: colorPickerBrightness,
            alpha: 1
        )
    }

    private func selectPenColor(_ index: Int) {
        selectedPenColorIndex = index
        updatePenColor()
        onSettingsChanged()
    }

    private func updatePenColor() {
        guard penColorSlots.indices.contains(selectedPenColorIndex) else {
            return
        }

        penStyle.color = penColorSlots[selectedPenColorIndex]
    }

    private func updatePenLineWidth() {
        guard penLineWidths.indices.contains(selectedPenLineWidthIndex) else {
            return
        }

        penStyle.lineWidth = penLineWidths[selectedPenLineWidthIndex]
    }

    private func selectPenLineWidth(_ index: Int) {
        selectedPenLineWidthIndex = index
        updatePenLineWidth()
        onSettingsChanged()
    }

    private func lineWidth(for index: Int) -> CGFloat {
        guard penLineWidths.indices.contains(index) else {
            return AnnotationStyle.defaultPenLineWidths[index]
        }

        return penLineWidths[index]
    }

    private func setLineWidth(_ lineWidth: CGFloat, for index: Int) {
        guard penLineWidths.indices.contains(index) else {
            return
        }

        penLineWidths[index] = min(max(lineWidth, 0.2), 5)
    }

    private func lineWidthDotDiameter(for index: Int) -> CGFloat {
        let lineWidth = min(max(lineWidth(for: index), 0.2), 5)

        if lineWidth < 2 {
            return interpolate(
                value: lineWidth,
                from: 0.2...2.0,
                to: 9.6...11.5
            )
        }

        return interpolate(
            value: lineWidth,
            from: 2.0...5.0,
            to: 11.5...25.9
        )
    }

    private func interpolate(value: CGFloat, from input: ClosedRange<CGFloat>, to output: ClosedRange<CGFloat>) -> CGFloat {
        let progress = (value - input.lowerBound) / (input.upperBound - input.lowerBound)
        return output.lowerBound + progress * (output.upperBound - output.lowerBound)
    }

    private func prepareColorPickerFromSelectedSlot() {
        guard penColorSlots.indices.contains(selectedPenColorIndex) else {
            return
        }

        let color = penColorSlots[selectedPenColorIndex].usingColorSpace(.deviceRGB) ?? .systemRed
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        colorPickerHue = hue
        colorPickerSaturation = saturation
        colorPickerBrightness = brightness
    }

    private func applyPickerColor() {
        guard penColorSlots.indices.contains(selectedPenColorIndex) else {
            return
        }

        penColorSlots[selectedPenColorIndex] = selectedPickerColor
        updatePenColor()
        suppressNextPDFClick()
        onSettingsChanged()
    }
}

private struct PenColorPickerPopover: View {
    @Binding var hue: CGFloat
    @Binding var saturation: CGFloat
    @Binding var brightness: CGFloat

    let selectedColor: NSColor
    let updateColor: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ColorWheelControl(
                hue: $hue,
                saturation: $saturation,
                updateColor: updateColor
            )
            .frame(width: 190, height: 190)

            BrightnessSlider(
                brightness: $brightness,
                updateColor: updateColor
            )
            .frame(width: 190, height: 22)

            RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: selectedColor))
                .frame(width: 34, height: 30)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.primary.opacity(0.16), lineWidth: 0.8)
                )
        }
        .padding(14)
    }
}

private struct BrightnessSlider: View {
    @Binding var brightness: CGFloat

    let updateColor: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let x = (1 - brightness) * width

            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [.white, .black],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 6)
                .clipShape(Capsule())

                Circle()
                    .fill(Color.primary.opacity(0.7))
                    .frame(width: 7, height: 7)
                    .position(x: x, y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let normalized = min(max(value.location.x / width, 0), 1)
                        brightness = 1 - normalized
                        updateColor()
                    }
            )
        }
    }
}

private struct LineWidthPickerPopover: View {
    @Binding var lineWidth: CGFloat

    let updateLineWidth: () -> Void

    var body: some View {
        HStack(spacing: 16.8) {
            LineWidthSlider(
                lineWidth: $lineWidth,
                updateLineWidth: updateLineWidth
            )
            .frame(width: 180, height: 40.8)

            Circle()
                .fill(Color.primary.opacity(0.72))
                .frame(width: previewDiameter, height: previewDiameter)
                .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16.8)
        .padding(.vertical, 14.4)
    }

    private var previewDiameter: CGFloat {
        min(max(lineWidth * 4.8, 3.6), 24)
    }
}

private struct LineWidthSlider: View {
    @Binding var lineWidth: CGFloat

    let updateLineWidth: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knobDiameter: CGFloat = 19.8
            let knobRadius = knobDiameter / 2
            let usableWidth = max(width - knobDiameter, 1)
            let normalized = (lineWidth - 0.2) / (5 - 0.2)
            let x = knobRadius + min(max(normalized, 0), 1) * usableWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.22))
                    .frame(height: 4.8)
                    .padding(.horizontal, knobRadius)

                Circle()
                    .fill(Color.white)
                    .frame(width: knobDiameter, height: knobDiameter)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.28), lineWidth: 0.8)
                    )
                    .position(x: x, y: geometry.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let normalized = min(max((value.location.x - knobRadius) / usableWidth, 0), 1)
                        lineWidth = 0.2 + normalized * (5 - 0.2)
                        updateLineWidth()
                    }
            )
        }
    }
}

private struct ColorWheelControl: View {
    @Binding var hue: CGFloat
    @Binding var saturation: CGFloat

    let updateColor: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let radius = size / 2
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)

            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        )
                    )
                    .overlay(
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [.white, .white.opacity(0)],
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: radius
                                )
                            )
                    )

                Circle()
                    .stroke(Color.primary.opacity(0.55), lineWidth: 1)
                    .frame(width: 11, height: 11)
                    .position(selectorPosition(center: center, radius: radius))
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        updateSelection(
                            at: value.location,
                            center: center,
                            radius: radius
                        )
                    }
            )
        }
    }

    private func selectorPosition(center: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = hue * 2 * .pi
        let distance = saturation * radius

        return CGPoint(
            x: center.x + cos(angle) * distance,
            y: center.y + sin(angle) * distance
        )
    }

    private func updateSelection(at location: CGPoint, center: CGPoint, radius: CGFloat) {
        let dx = location.x - center.x
        let dy = location.y - center.y
        let distance = min(sqrt(dx * dx + dy * dy), radius)
        var angle = atan2(dy, dx) / (2 * .pi)

        if angle < 0 {
            angle += 1
        }

        hue = angle
        saturation = distance / radius
        updateColor()
    }
}
