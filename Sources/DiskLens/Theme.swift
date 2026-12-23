import CoreText
import SwiftUI

/// Color roles copied from MeoBonsai's shared design tokens (MeoBonsaiColors.kt).
struct Palette: Equatable {
    let primary, onPrimary, primaryContainer, onPrimaryContainer: Color
    let error, onError, errorContainer, onErrorContainer: Color
    let successContainer, onSuccessContainer, warningContainer, onWarningContainer: Color
    let surface, card, surfaceLow, surfaceHigh, surfaceHighest: Color
    let ink, inkMuted, outline: Color
    /// Fixed order: development, personal, applications. Checked for color-blind separation on both card surfaces.
    let series: [Color]

    static let light = Palette(
        primary: Color(hex: 0x496900), onPrimary: .white, primaryContainer: Color(hex: 0xD4E8A0), onPrimaryContainer: Color(hex: 0x1A2400),
        error: Color(hex: 0xBA1A1A), onError: .white, errorContainer: Color(hex: 0xFFDAD6), onErrorContainer: Color(hex: 0x410002),
        successContainer: Color(hex: 0xC8E6C9), onSuccessContainer: Color(hex: 0x0B2E13),
        warningContainer: Color(hex: 0xFFE0B2), onWarningContainer: Color(hex: 0x3A2200),
        surface: Color(hex: 0xFDFDF5), card: .white, surfaceLow: Color(hex: 0xF7F8EF), surfaceHigh: Color(hex: 0xECEDE3), surfaceHighest: Color(hex: 0xE6E7DE),
        ink: Color(hex: 0x1B1C18), inkMuted: Color(hex: 0x44483F), outline: Color(hex: 0xC5C6BC),
        series: [Color(hex: 0x5F8A00), Color(hex: 0x3B7DD8), Color(hex: 0xC97A00)]
    )

    static let dark = Palette(
        primary: Color(hex: 0xBAFF29), onPrimary: Color(hex: 0x2B3800), primaryContainer: Color(hex: 0x3A5000), onPrimaryContainer: Color(hex: 0xD4E8A0),
        error: Color(hex: 0xFFB4AB), onError: Color(hex: 0x690005), errorContainer: Color(hex: 0x93000A), onErrorContainer: Color(hex: 0xFFDAD6),
        successContainer: Color(hex: 0x1E4D23), onSuccessContainer: Color(hex: 0xC8E6C9),
        warningContainer: Color(hex: 0x8A4D00), onWarningContainer: Color(hex: 0xFFE0B2),
        surface: Color(hex: 0x1B1C18), card: Color(hex: 0x232420), surfaceLow: Color(hex: 0x151613), surfaceHigh: Color(hex: 0x32332F), surfaceHighest: Color(hex: 0x3D3E3A),
        ink: Color(hex: 0xE6E7DE), inkMuted: Color(hex: 0xA9AAA0), outline: Color(hex: 0x45473E),
        series: [Color(hex: 0x7AA51A), Color(hex: 0x4C8FE0), Color(hex: 0xC98420)]
    )
}

extension EnvironmentValues {
    @Entry var palette = Palette.light
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum Spacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
}

enum Radius {
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
}

extension Font {
    static let hero = Font.custom("PlusJakartaSans-ExtraBold", size: 45)
    static let pageTitle = Font.custom("PlusJakartaSans-Bold", size: 24)
    static let figure = Font.custom("PlusJakartaSans-Bold", size: 22)
    static let section = Font.custom("PlusJakartaSans-Bold", size: 16)
    static let bodyText = Font.custom("DMSans-Regular", size: 14)
    static let bodyStrong = Font.custom("DMSans-Medium", size: 14)
    static let caption = Font.custom("DMSans-Regular", size: 12)
    static let captionStrong = Font.custom("DMSans-Medium", size: 12)

    static func registerBundled() {
        let folder = Bundle.main.resourceURL?.appending(path: "Fonts")
        let fonts = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        CTFontManagerRegisterFontURLs(fonts.filter { $0.pathExtension == "ttf" } as CFArray, .process, true, nil)
    }
}

/// Picks the palette that matches the current light or dark appearance.
struct Themed<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder let content: Content

    var body: some View {
        let palette: Palette = scheme == .dark ? .dark : .light
        content
            .environment(\.palette, palette)
            .font(.bodyText)
            .foregroundStyle(palette.ink)
            .tint(palette.primary)
            .background(palette.surface)
    }
}
