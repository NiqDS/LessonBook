import SwiftUI

enum Appearance: String, CaseIterable {
    case light = "Light", dark = "Dark", system = "System"

    var scheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}

enum Palette: String, CaseIterable {
    case forest = "Forest", ocean = "Ocean", plum = "Plum", terracotta = "Terracotta", slate = "Slate"

    // Dark shades carry white text on selected dates. Lighter tints label dark-mode controls.
    private var shades: (UInt32, UInt32) {
        switch self {
        case .forest: (0x094B2A, 0x82DDA2)
        case .ocean: (0x125A91, 0x86C7FF)
        case .plum: (0x75417E, 0xDEAEEC)
        case .terracotta: (0x91452E, 0xF5AD8D)
        case .slate: (0x405774, 0xB2C9E6)
        }
    }

    private func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat(hex >> 16) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    var fill: Color { Color(uiColor: color(shades.0)) }
    var tint: Color {
        Color(uiColor: UIColor { traits in color(traits.userInterfaceStyle == .dark ? shades.1 : shades.0) })
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.forest }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

struct AppearancePreferences: View {
    @AppStorage("appearance") private var appearance = Appearance.light
    @AppStorage("palette") private var palette = Palette.forest

    var body: some View {
        Section("Appearance") {
            Picker("Theme", selection: $appearance) {
                ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Picker("Accent colour", selection: $palette) {
                ForEach(Palette.allCases, id: \.self) { choice in
                    Label { Text(choice.rawValue) } icon: { Image(systemName: "circle.fill").foregroundStyle(choice.tint) }
                        .tag(choice)
                }
            }
        }
    }
}
