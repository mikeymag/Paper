import AppKit
import PDFKit
import QuartzCore

final class PDFDisplaySession {
    weak var view: TrackingPDFView?
}

final class SyncLocationMarker: NSView {
    weak var page: PDFPage?
    var point = CGPoint.zero
    var height: CGFloat = 14
    private let dot = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        dot.backgroundColor = NSColor.systemRed.cgColor
        dot.cornerRadius = 1
        layer?.addSublayer(dot)
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = [1, 1, 0.15, 0.15, 1]
        pulse.calculationMode = .discrete
        pulse.duration = 1.05
        pulse.repeatCount = .infinity
        dot.add(pulse, forKey: "caret")
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func position(in view: PDFView) {
        guard let page, page.document === view.document else { removeFromSuperview(); return }
        frame = view.bounds
        let p = view.convert(point, from: page)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.frame = CGRect(x: p.x - 1, y: p.y - height / 2, width: 2, height: height)
        CATransaction.commit()
    }
}

// This layer filters the page artwork only. Search highlights and annotation
// controls remain separate, and the PDF file itself is never changed.
final class PDFPaperTintView: NSView {
    private let tintLayer = CALayer()
    private let inverseLayer = CALayer()
    private let pageMask = CAShapeLayer()
    private let inverseMask = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        inverseLayer.backgroundColor = NSColor.white.cgColor
        inverseLayer.compositingFilter = "differenceBlendMode"
        inverseLayer.mask = inverseMask
        layer?.addSublayer(inverseLayer)
        tintLayer.compositingFilter = "multiplyBlendMode"
        tintLayer.mask = pageMask
        layer?.addSublayer(tintLayer)
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(in view: PDFView, color: NSColor, inverted: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = view.bounds
        tintLayer.frame = bounds
        pageMask.frame = bounds
        inverseLayer.frame = bounds
        inverseMask.frame = bounds
        inverseLayer.isHidden = !inverted
        tintLayer.compositingFilter = inverted ? "screenBlendMode" : "multiplyBlendMode"
        tintLayer.backgroundColor = color.cgColor
        let path = CGMutablePath()
        for page in view.visiblePages {
            let rect = view.convert(page.bounds(for: view.displayBox), from: page).intersection(bounds)
            if !rect.isEmpty, !rect.isNull { path.addRect(rect) }
        }
        pageMask.path = path
        inverseMask.path = inverted ? path : nil
        CATransaction.commit()
    }
}

final class PDFRefreshShield: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
