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
    @Binding var selectedPenColorIndex: Int
    @Binding var selectedPenLineWidthIndex: Int

    @State private var isShowingColorPicker: Bool = false
    @State private var colorPickerHue: CGFloat = 0
    @State private var colorPickerSaturation: CGFloat = 1
    @State private var colorPickerBrightness: CGFloat = 1

    var body: some View {
        if selectedAnnotationTool.showsOptionsBar {
            HStack(spacing: 12) {
                if selectedAnnotationTool == .pen {
                    penOptionsView
                }
            }
            .frame(height: 46)
            .padding(.horizontal, 18)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 7,
                    bottomTrailingRadius: 7,
                    topTrailingRadius: 0
                )
                .fill(Color.gray.opacity(0.18))
            )
            .frame(maxWidth: .infinity)
        }
    }

    private var penOptionsView: some View {
        HStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { index in
                colorDot(index: index)
            }

            colorWheelButton

            Rectangle()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 1, height: 24)
                .padding(.horizontal, 2)

            ForEach(0..<3, id: \.self) { index in
                lineWidthDot(index: index)
            }
        }
    }

    private func colorDot(index: Int) -> some View {
        Button {
            selectPenColor(index)
        } label: {
            Circle()
                .fill(Color(nsColor: penColorSlots[index]))
                .frame(
                    width: selectedPenColorIndex == index ? 20 : 18,
                    height: selectedPenColorIndex == index ? 20 : 18
                )
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.18), lineWidth: 0.6)
                )
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private var colorWheelButton: some View {
        Button {
            prepareColorPickerFromSelectedSlot()
            isShowingColorPicker = true
        } label: {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                        center: .center
                    )
                )
                .frame(width: 18, height: 18)
                .overlay(
                    Circle()
                        .stroke(Color.primary.opacity(0.18), lineWidth: 0.6)
                )
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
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

    private func lineWidthDot(index: Int) -> some View {
        Button {
            selectedPenLineWidthIndex = index
            updatePenLineWidth()
        } label: {
            Circle()
                .fill(Color.primary.opacity(selectedPenLineWidthIndex == index ? 0.78 : 0.42))
                .frame(width: 14 + CGFloat(index * 3), height: 14 + CGFloat(index * 3))
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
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
    }

    private func updatePenColor() {
        guard penColorSlots.indices.contains(selectedPenColorIndex) else {
            return
        }

        penStyle.color = penColorSlots[selectedPenColorIndex]
    }

    private func updatePenLineWidth() {
        guard AnnotationStyle.defaultPenLineWidths.indices.contains(selectedPenLineWidthIndex) else {
            return
        }

        penStyle.lineWidth = AnnotationStyle.defaultPenLineWidths[selectedPenLineWidthIndex]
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

            Slider(value: $brightness, in: 0...1)
                .frame(width: 190)
                .onChange(of: brightness) { _, _ in
                    updateColor()
                }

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
