import Foundation

nonisolated enum OCRProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case simpletex, mathpix, openai, gemini
    var id: String { rawValue }
    var title: String {
        switch self {
        case .simpletex: return "SimpleTeX"
        case .mathpix: return "Mathpix"
        case .openai: return "OpenAI"
        case .gemini: return "Gemini"
        }
    }
}

nonisolated enum OCRFormulaFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case bare, inline, display
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bare: return "不加定界符"
        case .inline: return "$ ... $"
        case .display: return "\\[ ... \\]"
        }
    }

    var delimiters: [String] {
        switch self {
        case .bare: return ["", ""]
        case .inline: return ["$", "$"]
        case .display: return ["\\[", "\\]"]
        }
    }

    func wrap(_ latex: String) -> String {
        guard !latex.isEmpty else { return "" }
        switch self {
        case .bare: return latex
        case .inline: return "$\(latex)$"
        case .display: return "\\[\(latex)\\]"
        }
    }
}

nonisolated enum OCRRecognitionMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case formula, document
    var id: String { rawValue }
    var title: String { self == .formula ? "公式" : "文字与公式" }
}

nonisolated struct OCRConfiguration: Codable, Equatable, Sendable {
    static let defaultsKey = "BodhiPDF.OCRConfiguration.v1"
    var provider: OCRProvider = .simpletex
    var formulaFormat: OCRFormulaFormat = .inline
    var recognitionMode: OCRRecognitionMode = .formula

    init(provider: OCRProvider = .simpletex, formulaFormat: OCRFormulaFormat = .inline,
         recognitionMode: OCRRecognitionMode = .formula) {
        self.provider = provider
        self.formulaFormat = formulaFormat
        self.recognitionMode = recognitionMode
    }

    private enum CodingKeys: String, CodingKey { case provider, formulaFormat, recognitionMode }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        provider = try values.decodeIfPresent(OCRProvider.self, forKey: .provider) ?? .simpletex
        formulaFormat = try values.decodeIfPresent(OCRFormulaFormat.self, forKey: .formulaFormat) ?? .inline
        recognitionMode = try values.decodeIfPresent(OCRRecognitionMode.self, forKey: .recognitionMode) ?? .formula
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: defaultsKey),
              let config = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return config
    }
}

// Provider adapters return unwrapped TeX separately from text so formatting never rewrites prose.
nonisolated struct OCRRecognizedContent: Sendable {
    enum Segment: Sendable {
        case text(String)
        case formula(String)
    }
    let segments: [Segment]

    func formatted(using format: OCRFormulaFormat) -> String {
        segments.map {
            switch $0 {
            case .text(let text): return text
            case .formula(let latex): return format.wrap(latex)
            }
        }.joined()
    }
}
