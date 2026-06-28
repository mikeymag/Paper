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
            let color = isSelected ? Color.blue.opacity(0.62) : Color.black.opacity(0.82)

            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: size * 0.22, y: size * 0.73))
                    path.addLine(to: CGPoint(x: size * 0.35, y: size * 0.45))
                    path.addLine(to: CGPoint(x: size * 0.67, y: size * 0.15))
                    path.addQuadCurve(
                        to: CGPoint(x: size * 0.84, y: size * 0.32),
                        control: CGPoint(x: size * 0.78, y: size * 0.18)
                    )
                    path.addLine(to: CGPoint(x: size * 0.55, y: size * 0.65))
                    path.addLine(to: CGPoint(x: size * 0.30, y: size * 0.79))
                    path.closeSubpath()
                }
                .fill(color)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct EraserToolIconView: View {
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let activeColor = Color.blue.opacity(0.62)
            let inactiveColor = Color.gray.opacity(0.82)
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
