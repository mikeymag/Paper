import AppKit

struct TextAnnotationContent {
    struct FormulaRecord: Codable {
        let location: Int
        let source: String
        let display: Bool
        let leadingSpace: Bool
        let trailingSpace: Bool
        let asset: MathFormulaAsset
        let maximumWidth: CGFloat?
    }
    struct StyleRecord: Codable {
        let location: Int
        let length: Int
        let inlineStyle: Int
        let syntheticBreak: Bool
    }

    let rtf: Data
    let formulas: [FormulaRecord]
    let styles: [StyleRecord]

    init(_ text: NSAttributedString) throws {
        let plain = NSMutableAttributedString(attributedString: text)
        var formulas: [FormulaRecord] = []
        var styles: [StyleRecord] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            if let formula = attributes[.attachment] as? MathTextAttachment {
                for location in range.location..<NSMaxRange(range) {
                    formulas.append(FormulaRecord(location: location, source: formula.source, display: formula.display,
                        leadingSpace: formula.leadingSpace, trailingSpace: formula.trailingSpace, asset: formula.asset,
                        maximumWidth: formula.maximumWidth))
                }
            }
            let style = (attributes[.paperInlineStyle] as? NSNumber)?.intValue ?? 0
            let synthetic = (attributes[.paperSyntheticBreak] as? NSNumber)?.boolValue ?? false
            if style != 0 || synthetic {
                styles.append(StyleRecord(location: range.location, length: range.length,
                                          inlineStyle: style, syntheticBreak: synthetic))
            }
        }
        let whole = NSRange(location: 0, length: plain.length)
        for key in [NSAttributedString.Key.attachment, .paperInlineStyle, .paperSyntheticBreak] {
            plain.removeAttribute(key, range: whole)
        }
        // RTF drops attachment characters without their file wrappers. Reserve one UTF-16 slot instead.
        for formula in formulas {
            plain.replaceCharacters(in: NSRange(location: formula.location, length: 1), with: "\u{e000}")
        }
        rtf = try plain.data(from: whole, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        self.formulas = formulas
        self.styles = styles
    }

    static func restore(rtf: Data, formulas: [FormulaRecord], styles: [StyleRecord],
                        fontSize: CGFloat, maximumWidth: CGFloat) -> NSAttributedString? {
        guard formulas.count <= 1024, styles.count <= 100_000,
              let text = try? NSMutableAttributedString(data: rtf,
                  options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) else { return nil }
        for formula in formulas {
            guard formula.location >= 0, formula.location < text.length, formula.asset.isValid,
                  formula.source.utf8.count <= 16_400,
                  (text.string as NSString).character(at: formula.location) == 0xe000 else { return nil }
            let attributes = text.attributes(at: formula.location, effectiveRange: nil)
            let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: fontSize)
            let color = attributes[.foregroundColor] as? NSColor ?? .black
            let attachment = MathTextAttachment(source: formula.source, display: formula.display, asset: formula.asset,
                fontSize: font.pointSize, color: color, maximumWidth: min(maximumWidth,
                    max(1, formula.maximumWidth ?? maximumWidth)),
                leadingSpace: formula.leadingSpace, trailingSpace: formula.trailingSpace)
            text.replaceCharacters(in: NSRange(location: formula.location, length: 1), with: "\u{fffc}")
            text.addAttribute(.attachment, value: attachment, range: NSRange(location: formula.location, length: 1))
        }
        for style in styles {
            guard style.location >= 0, style.length > 0, style.location <= text.length,
                  style.length <= text.length - style.location, (0...3).contains(style.inlineStyle) else { return nil }
            let range = NSRange(location: style.location, length: style.length)
            if style.inlineStyle != 0 { text.addAttribute(.paperInlineStyle, value: style.inlineStyle, range: range) }
            if style.syntheticBreak { text.addAttribute(.paperSyntheticBreak, value: true, range: range) }
        }
        return text
    }
}
