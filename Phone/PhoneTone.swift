import CecilyKit
import SwiftUI
import UIKit

/// The brand's own colours inside the app, each with a dark version, and the system's own when the
/// person has asked for more contrast. A renderer can ask for them on its own thread.
nonisolated enum PhoneTone {
    /// What's chosen in a strip of stops, in the brand's ink (`BrandColour`), and its text.
    static let ink = tone(light: Int(BrandColour.inkHex(isDark: false)), dark: Int(BrandColour.inkHex(isDark: true)), contrast: .label)
    static let onInk = tone(light: 0xF9F9F9, dark: 0x1A1A1A, contrast: .systemBackground)
    static let rust = tone(light: Int(BrandColour.rustHex(isDark: false)), dark: Int(BrandColour.rustHex(isDark: true)), contrast: .label)

    private static func tone(light: Int, dark: Int, contrast: UIColor) -> UIColor {
        UIColor { @Sendable traits in
            if traits.accessibilityContrast == .high { return contrast.resolvedColor(with: traits) }
            return color(traits.userInterfaceStyle == .dark ? dark : light)
        }
    }

    private static func color(_ value: Int) -> UIColor {
        UIColor(
            red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

/// An empty list: what goes there, over a small square of the brand's rust.
struct PhoneEmptyList: View {
    let title: String
    let symbol: String
    let description: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            VStack(spacing: 12) {
                Text(description)
                Rectangle()
                    .fill(Color(uiColor: PhoneTone.rust))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Stops or the like in a strip: the chosen one a capsule of ink.
struct PhoneStrip<Value: Hashable>: View {
    let values: [Value]
    @Binding var chosen: Value
    let name: (Value) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(values, id: \.self) { value in
                let isChosen = value == chosen
                Button {
                    chosen = value
                } label: {
                    Text(name(value))
                        .font(.role(.detail))
                        .fontWeight(isChosen ? .semibold : .regular)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isChosen ? Color(uiColor: PhoneTone.onInk) : Color.primary)
                        .background(isChosen ? Color(uiColor: PhoneTone.ink) : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
