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
                    path.move(to: CGPoint(x: size * 0.24, y: size * 0.72))
                    path.addLine(to: CGPoint(x: size * 0.36, y: size * 0.46))
                    path.addLine(to: CGPoint(x: size * 0.67, y: size * 0.15))
                    path.addQuadCurve(
                        to: CGPoint(x: size * 0.84, y: size * 0.32),
                        control: CGPoint(x: size * 0.78, y: size * 0.18)
                    )
                    path.addLine(to: CGPoint(x: size * 0.53, y: size * 0.63))
                    path.addLine(to: CGPoint(x: size * 0.29, y: size * 0.77))
                    path.closeSubpath()
                }
                .fill(color)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
