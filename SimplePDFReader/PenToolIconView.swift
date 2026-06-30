//
//  PenToolIconView.swift
//  SimplePDFReader
//

import SwiftUI

struct PenToolIconView: View {
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let color = isSelected ? Color.blue.opacity(0.62) : Color.gray.opacity(0.84)

            ZStack {
                VStack(spacing: 0) {
                    HighlighterBodyShape()
                        .fill(color)
                        .frame(width: size * 0.41, height: size * 0.53)

                    PenTipShape()
                        .stroke(color, style: StrokeStyle(lineWidth: size * 0.045, lineJoin: .round))
                        .frame(width: size * 0.36, height: size * 0.22)
                }
                .frame(width: size * 0.41, height: size * 0.75)
            }
            .rotationEffect(.degrees(39))
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct PenTipShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width * 0.08
        let tip = CGPoint(x: rect.midX, y: rect.maxY)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: tip.x + radius, y: tip.y - radius))
        path.addQuadCurve(
            to: CGPoint(x: tip.x - radius, y: tip.y - radius),
            control: tip
        )
        path.closeSubpath()

        return path
    }
}

struct EraserToolIconView: View {
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let activeColor = Color.blue.opacity(0.62)
            let inactiveColor = Color.gray.opacity(0.86)
            let bodyColor = isSelected ? activeColor : inactiveColor
            let strokeColor = isSelected ? activeColor : inactiveColor

            ZStack {
                EraserBodyShape()
                    .fill(bodyColor)
                    .overlay(
                        EraserBodyShape()
                            .stroke(strokeColor, lineWidth: size * 0.045)
                    )

                EraserTopBandShape()
                    .fill(Color.white)
                    .overlay(
                        EraserTopBandShape()
                            .stroke(strokeColor, lineWidth: size * 0.045)
                    )
            }
            .frame(width: size * 0.34, height: size * 0.74)
            .rotationEffect(.degrees(39))
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct HighlighterToolIconView: View {
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let color = isSelected ? Color.blue.opacity(0.62) : Color.gray.opacity(0.84)

            ZStack {
                VStack(spacing: 0) {
                    HighlighterBodyShape()
                        .fill(color)
                        .frame(width: size * 0.40, height: size * 0.54)

                    HighlighterTipShape()
                        .stroke(color, style: StrokeStyle(lineWidth: size * 0.045, lineJoin: .round))
                        .frame(width: size * 0.34, height: size * 0.17)
                }
                .frame(width: size * 0.40, height: size * 0.71)
            }
            .rotationEffect(.degrees(39))
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct TextBoxToolIconView: View {
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let color = isSelected ? Color.blue.opacity(0.62) : Color.gray.opacity(0.84)

            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: size * 0.23, y: size * 0.22))
                    path.addLine(to: CGPoint(x: size * 0.77, y: size * 0.22))
                    path.move(to: CGPoint(x: size * 0.50, y: size * 0.22))
                    path.addLine(to: CGPoint(x: size * 0.50, y: size * 0.80))
                }
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.105, lineCap: .round, lineJoin: .round))
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct HighlighterBodyShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width * 0.12

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()

        return path
    }
}

private struct HighlighterTipShape: Shape {
    func path(in rect: CGRect) -> Path {
        let bottomInset = rect.width * 0.25

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - bottomInset, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + bottomInset, y: rect.maxY))
        path.closeSubpath()

        return path
    }
}

private struct EraserBodyShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width * 0.42
        let topY = rect.minY + radius
        let bottomRadius = rect.width * 0.13

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: topY))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: topY),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - bottomRadius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + bottomRadius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - bottomRadius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.closeSubpath()

        return path
    }
}

private struct EraserTopBandShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width * 0.42
        let topY = rect.minY + radius
        let bandBottomY = rect.minY + rect.height * 0.38

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: topY))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: topY),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: bandBottomY))
        path.addLine(to: CGPoint(x: rect.minX, y: bandBottomY))
        path.closeSubpath()

        return path
    }
}
