import AppKit
import SwiftUI

struct ReaderBackgroundPreset: Codable, Equatable {
    var hue: CGFloat = 0
    var saturation: CGFloat = 0
    var brightness: CGFloat = 1
    var inverted: Bool? = nil

    var color: NSColor {
        if inverted == true {
            return NSColor(srgbRed: rgb.redComponent * 0.27, green: rgb.greenComponent * 0.27,
                           blue: rgb.blueComponent * 0.27, alpha: 1)
        }
        return NSColor(srgbRed: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent, alpha: 1)
    }

    private var rgb: NSColor {
        // Keep the paper light enough that dark printed text remains legible at either end of the slider.
        if inverted == true {
            return NSColor(calibratedHue: hue, saturation: saturation, brightness: 1 - brightness, alpha: 1)
        }
        return NSColor(calibratedHue: hue, saturation: saturation * 0.46, brightness: 0.72 + brightness * 0.28, alpha: 1)
    }
}

struct ReaderBackgroundSettings: Codable, Equatable {
    private static let key = "paper.readerBackground.v2"
    static let defaults = [
        ReaderBackgroundPreset(),
        ReaderBackgroundPreset(hue: 0.145, saturation: 0.28, brightness: 1),
        ReaderBackgroundPreset(hue: 0.30, saturation: 0.22, brightness: 0.96),
        ReaderBackgroundPreset(hue: 0, saturation: 0, brightness: 1, inverted: true)
    ]
    static let names = ["白色", "淡黄色", "淡绿色", "黑底白字"]
    var presets = Self.defaults
    var selected = 0

    var color: NSColor { presets[selected].color }

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: key),
              var settings = try? JSONDecoder().decode(Self.self, from: data),
              settings.presets.count == 4, settings.presets.indices.contains(settings.selected),
              settings.presets.allSatisfy({ (0...1).contains($0.hue) && (0...1).contains($0.saturation) && (0...1).contains($0.brightness) })
        else { return Self() }
        for index in settings.presets.indices { settings.presets[index].inverted = Self.defaults[index].inverted }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

struct ReaderBackgroundPopover: View {
    @Binding var settings: ReaderBackgroundSettings

    var body: some View {
        let preset = $settings.presets[settings.selected]
        VStack(spacing: 10) {
            ColorWheelControl(hue: preset.hue, saturation: preset.saturation, updateColor: {})
                .frame(width: 190, height: 190)
                .accessibilityLabel("背景色")
            VStack(alignment: .leading, spacing: 2) {
                Text("明暗 / 对比度")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                BrightnessSlider(brightness: preset.brightness, updateColor: {})
                    .frame(height: 19)
                    .accessibilityLabel("明暗 / 对比度")
            }
            Button("恢复默认") { settings.presets = ReaderBackgroundSettings.defaults }
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                ForEach(settings.presets.indices, id: \.self) { index in
                    Button { settings.selected = index } label: {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(nsColor: settings.presets[index].color))
                            .overlay {
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(index == settings.selected ? Color.accentColor : .secondary,
                                                  lineWidth: index == settings.selected ? 2 : 1)
                            }
                            .frame(width: 40, height: 32)
                    }
                    .buttonStyle(.plain)
                    .help(ReaderBackgroundSettings.names[index])
                    .accessibilityLabel(ReaderBackgroundSettings.names[index])
                    .accessibilityAddTraits(index == settings.selected ? .isSelected : [])
                }
            }
        }
        .frame(width: 190)
        .padding(14)
    }
}
