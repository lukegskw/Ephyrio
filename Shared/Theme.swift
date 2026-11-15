import SwiftUI

/// ADR-001: one palette for iOS, tvOS and macOS. Green is an accent; surfaces stay graphite.
enum Theme {
    static let ink = color(0x0d100e)
    static let onAccent = ink
    static let ink2 = color(0x141815)
    static let ink3 = color(0x1c211e)
    static let line = color(0x28302b)
    static let text = color(0xf3f5f3)
    static let muted = color(0x8f9a93)
    static let accent = color(0x2bb673)
    /// Only for a faint wash behind album headers and Now Playing, never a solid surface.
    static let brandTint = color(0x006437).opacity(0.3)
    static let gold = color(0xe9c46a)

    private static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xff) / 255,
              green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: 1)
    }
}

extension View {
    func jellyProminentButton() -> some View {
        #if os(tvOS)
        buttonStyle(.borderedProminent)
        #else
        buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
        #endif
    }

    func ephyrioTheme() -> some View {
        #if os(tvOS)
        // Native focused rows turn light. Let their labels adopt the system's contrasting foreground.
        self.appLocale().tint(Theme.text)
            .background(Theme.ink)
            .preferredColorScheme(.dark)
        #else
        appLocale().foregroundStyle(Theme.text)
            .tint(Theme.accent)
            .background(Theme.ink)
            .preferredColorScheme(.dark)
        #endif
    }
}
