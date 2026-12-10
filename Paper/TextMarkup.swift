import AppKit

extension NSAttributedString.Key {
    static let paperInlineStyle = NSAttributedString.Key("Paper.InlineStyle")
    static let paperSyntheticBreak = NSAttributedString.Key("Paper.FormulaLineBreak")
}

enum TextMarkup {
    static func isRendered(_ text: NSAttributedString) -> Bool {
        var found = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, stop in
            if attributes[.attachment] is MathTextAttachment || attributes[.paperInlineStyle] != nil {
                found = true; stop.pointee = true
            }
        }
        return found
    }

    static func render(_ source: NSAttributedString, fontSize: CGFloat, maximumWidth: CGFloat,
                       renderer: MathFormulaRenderer? = nil, finalized: Bool = false) async throws -> NSAttributedString {
        let renderer = renderer ?? .shared
        let parsed = tokenize(source)
        guard parsed.formulas.count <= 128 else { throw MarkupError.tooManyFormulas }
        var assets: [Int: MathFormulaAsset] = [:]
        for formula in parsed.formulas {
            do { assets[formula.location] = try await renderer.render(formula.tex, display: formula.display) }
            catch { if !finalized { throw error } }
            try Task.checkCancellation()
        }
        let escaped = escapeUnsupportedSyntax(parsed.text.string)
        let markdown = try AttributedString(markdown: escaped, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        let output = NSMutableAttributedString(string: "")
        let input = parsed.text.string as NSString
        let formulas = Dictionary(uniqueKeysWithValues: parsed.formulas.map { ($0.location, $0) })
        var cursor = 0
        for run in markdown.runs {
            let characters = String(markdown[run.range].characters)
            var style = 0
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true { style |= 1 }
            if run.inlinePresentationIntent?.contains(.emphasized) == true { style |= 2 }
            for character in characters {
                let value = String(character)
                let match = input.range(of: value, options: [], range: NSRange(location: cursor, length: input.length - cursor))
                guard match.location != NSNotFound else { throw MarkupError.sourceMapping }
                cursor = NSMaxRange(match)
                var attributes = parsed.text.attributes(at: match.location, effectiveRange: nil)
                let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: fontSize)
                var traits: NSFontTraitMask = []
                if style & 1 != 0 { traits.insert(.boldFontMask) }
                if style & 2 != 0 { traits.insert(.italicFontMask) }
                attributes[.font] = traits.isEmpty ? font : NSFontManager.shared.convert(font, toHaveTrait: traits)
                if style != 0 { attributes[.paperInlineStyle] = style }
                if let formula = formulas[match.location] {
                    guard let asset = assets[match.location] else {
                        output.append(NSAttributedString(string: formula.source, attributes: attributes))
                        continue
                    }
                    let color = attributes[.foregroundColor] as? NSColor ?? .black
                    let needsLeading = match.location == 0 || !isWhitespace(input.character(at: match.location - 1))
                    let needsTrailing = NSMaxRange(match) == input.length || !isWhitespace(input.character(at: NSMaxRange(match)))
                    let attachment = MathTextAttachment(source: formula.source, display: formula.display, asset: asset,
                        fontSize: font.pointSize, color: color, maximumWidth: maximumWidth,
                        leadingSpace: needsLeading, trailingSpace: needsTrailing)
                    if formula.display, output.length > 0, (output.string as NSString).character(at: output.length - 1) != 10 {
                        appendBreak(to: output, attributes: attributes)
                    }
                    attributes[.attachment] = attachment
                    output.append(NSAttributedString(string: "\u{fffc}", attributes: attributes))
                    if formula.display, NSMaxRange(match) < input.length, input.character(at: NSMaxRange(match)) != 10 {
                        attributes.removeValue(forKey: .attachment)
                        appendBreak(to: output, attributes: attributes)
                    }
                } else { output.append(NSAttributedString(string: value, attributes: attributes)) }
            }
        }
        if finalized { formatLists(in: output) }
        return output
    }

    static func needsRendering(_ text: NSAttributedString) -> Bool {
        let input = text.string
        if input.contains("$") || input.contains("\\[") || input.contains("*") || input.contains("_") { return true }
        return input.split(whereSeparator: \.isNewline).contains {
            let line = String($0)
            return listMarker.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count)) != nil
        }
    }

    private static let listMarker = try! NSRegularExpression(pattern: #"^[ \t]*([-+*]|[0-9]{1,8}[.)]?)[ \t]+(?=\S)"#)

    private static func formatLists(in text: NSMutableAttributedString) {
        let input = text.string as NSString
        var lines: [(NSRange, NSRange, String)] = []
        var start = 0
        while start < input.length {
            let line = input.lineRange(for: NSRange(location: start, length: 0))
            let contents = input.substring(with: line) as NSString
            if let match = listMarker.firstMatch(in: contents as String, range: NSRange(location: 0, length: contents.length)) {
                let token = contents.substring(with: match.range(at: 1))
                let marker = token.first?.isNumber == true
                    ? token.trimmingCharacters(in: CharacterSet(charactersIn: ".)")) + "."
                    : "•"
                lines.append((line, NSRange(location: start, length: match.range.length), marker))
            }
            start = NSMaxRange(line)
        }
        for (line, prefix, marker) in lines.reversed() {
            let font = text.attribute(.font, at: prefix.location, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 12)
            let label = marker + "  "
            text.replaceCharacters(in: prefix, with: label)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.headIndent = (label as NSString).size(withAttributes: [.font: font]).width
            text.addAttribute(.paragraphStyle, value: paragraph,
                              range: NSRange(location: line.location, length: line.length - prefix.length + label.utf16.count))
        }
    }

    static func restoreSource(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(string: "")
        text.enumerateAttribute(.paperInlineStyle, in: NSRange(location: 0, length: text.length)) { style, range, _ in
            let bits = (style as? NSNumber)?.intValue ?? 0
            let fragment = NSMutableAttributedString(string: "")
            text.enumerateAttributes(in: range) { attributes, subrange, _ in
                guard attributes[.paperSyntheticBreak] == nil else { return }
                var clean = attributes
                clean.removeValue(forKey: .attachment)
                clean.removeValue(forKey: .paperInlineStyle)
                clean.removeValue(forKey: .paperSyntheticBreak)
                if bits != 0, let font = clean[.font] as? NSFont {
                    var traits: NSFontTraitMask = []
                    if bits & 1 != 0 { traits.insert(.boldFontMask) }
                    if bits & 2 != 0 { traits.insert(.italicFontMask) }
                    clean[.font] = NSFontManager.shared.convert(font, toNotHaveTrait: traits)
                }
                let value = (attributes[.attachment] as? MathTextAttachment)?.source ??
                    (text.string as NSString).substring(with: subrange)
                fragment.append(NSAttributedString(string: value, attributes: clean))
            }
            let marker = bits == 3 ? "***" : bits == 1 ? "**" : bits == 2 ? "*" : ""
            if !marker.isEmpty, fragment.length > 0 {
                result.append(NSAttributedString(string: marker, attributes: fragment.attributes(at: 0, effectiveRange: nil)))
            }
            result.append(fragment)
            if !marker.isEmpty, fragment.length > 0 {
                result.append(NSAttributedString(string: marker, attributes: fragment.attributes(at: fragment.length - 1, effectiveRange: nil)))
            }
        }
        return result
    }

    static func restyleFormulas(in text: NSMutableAttributedString, maximumWidth: CGFloat, displayOnly: Bool = false) {
        var changes: [(NSRange, MathTextAttachment)] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            guard let formula = attributes[.attachment] as? MathTextAttachment, !displayOnly || formula.display else { return }
            let size = (attributes[.font] as? NSFont)?.pointSize ?? formula.fontSize
            let color = attributes[.foregroundColor] as? NSColor ?? formula.color
            if size != formula.fontSize || !color.isEqual(formula.color) || maximumWidth != formula.maximumWidth {
                changes.append((range, formula.restyled(fontSize: size, color: color, maximumWidth: maximumWidth)))
            }
        }
        for (range, attachment) in changes { text.addAttribute(.attachment, value: attachment, range: range) }
    }

    static func resizeFonts(in text: NSMutableAttributedString, to size: CGFloat) {
        var changes: [(NSRange, NSFont)] = []
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            let font = value as? NSFont ?? .systemFont(ofSize: size)
            changes.append((range, NSFontManager.shared.convert(font, toSize: size)))
        }
        for (range, font) in changes { text.addAttribute(.font, value: font, range: range) }
    }

    static func typingAttributes(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var result = attributes
        result.removeValue(forKey: .attachment)
        result.removeValue(forKey: .paperSyntheticBreak)
        return result
    }

    private static func appendBreak(to text: NSMutableAttributedString, attributes: [NSAttributedString.Key: Any]) {
        var attributes = attributes
        attributes.removeValue(forKey: .paperInlineStyle)
        attributes[.paperSyntheticBreak] = true
        text.append(NSAttributedString(string: "\n", attributes: attributes))
    }

    private struct Formula {
        let location: Int
        let source: String
        let tex: String
        let display: Bool
    }

    private static func tokenize(_ source: NSAttributedString) -> (text: NSAttributedString, formulas: [Formula]) {
        let input = source.string as NSString
        let output = NSMutableAttributedString(string: "")
        var formulas: [Formula] = []
        var index = 0
        var literalStart = 0
        func escaped(_ position: Int) -> Bool {
            var count = 0, previous = position - 1
            while previous >= 0 && input.character(at: previous) == 92 { count += 1; previous -= 1 }
            return count % 2 == 1
        }
        while index < input.length {
            let display = input.character(at: index) == 92 && index + 1 < input.length &&
                input.character(at: index + 1) == 91 && !escaped(index)
            let inline = input.character(at: index) == 36 && !escaped(index) &&
                (index == 0 || input.character(at: index - 1) != 36) &&
                (index + 1 == input.length || input.character(at: index + 1) != 36)
            guard display || inline else { index += 1; continue }
            let delimiterLength = display ? 2 : 1
            let bodyStart = index + delimiterLength
            var end = bodyStart
            while end < input.length {
                if display, end + 1 < input.length, input.character(at: end) == 92,
                   input.character(at: end + 1) == 93, !escaped(end) { break }
                if inline, input.character(at: end) == 36, !escaped(end) { break }
                end += 1
            }
            guard end < input.length else { index += delimiterLength; continue }
            let body = input.substring(with: NSRange(location: bodyStart, length: end - bodyStart))
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { index = end + delimiterLength; continue }
            output.append(source.attributedSubstring(from: NSRange(location: literalStart, length: index - literalStart)))
            let range = NSRange(location: index, length: end + delimiterLength - index)
            formulas.append(Formula(location: output.length, source: input.substring(with: range), tex: body, display: display))
            output.append(NSAttributedString(string: "\u{fffc}", attributes: source.attributes(at: index, effectiveRange: nil)))
            index = end + delimiterLength
            literalStart = index
        }
        output.append(source.attributedSubstring(from: NSRange(location: literalStart, length: input.length - literalStart)))
        return (output, formulas)
    }

    private static func escapeUnsupportedSyntax(_ input: String) -> String {
        let characters = Array(input)
        var result = ""
        for (index, character) in characters.enumerated() {
            if character == "\\" {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                result += next == "*" || next == "_" ? "\\" : "\\\\"
            } else {
                if "[]`<>~!".contains(character) { result += "\\" }
                result.append(character)
            }
        }
        return result
    }

    private static func isWhitespace(_ character: unichar) -> Bool {
        UnicodeScalar(character).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false
    }

    private enum MarkupError: LocalizedError {
        case tooManyFormulas, sourceMapping
        var errorDescription: String? {
            self == .tooManyFormulas ? "This paragraph contains too many formulas." : "The original text could not be safely converted."
        }
    }
}
