import AppKit
import CecilyKit

/// The brand's own colours inside the app, each with a dark version, and the system's own under
/// Increase Contrast. A renderer can ask for them on its own thread.
nonisolated enum Tone {
    /// The ends of the days picked in the calendar's month, as the website's buttons are, in the brand's
    /// ink (`BrandColour`), and their numbers.
    static let ink = tone(
        light: Int(BrandColour.inkHex(isDark: false)), dark: Int(BrandColour.inkHex(isDark: true)), contrast: .controlAccentColor)
    static let onInk = tone(light: 0xF9F9F9, dark: 0x1A1A1A, contrast: .white)
    static let rust = tone(light: Int(BrandColour.rustHex(isDark: false)), dark: Int(BrandColour.rustHex(isDark: true)), contrast: .labelColor)

    private static func tone(light: Int, dark: Int, contrast: NSColor) -> NSColor {
        NSColor(name: nil) { @Sendable appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .aqua: color(light)
            case .darkAqua: color(dark)
            default: contrast
            }
        }
    }

    private static func color(_ value: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
