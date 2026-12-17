import SwiftUI
import AppKit

/// Buttons for the floating helper, and the one big button of a setup screen.
///
/// The helper never becomes the key window (that would take the user's
/// keyboard), and AppKit draws its own buttons gray in a window that isn't key:
/// they looked disabled. These draw themselves, so they always look clickable.
package struct HelperButtonStyle: ButtonStyle {
    var tint: Color?
    /// The one main action: filled, full width.
    var isPrimary = true

    package init(tint: Color? = nil, isPrimary: Bool = true) {
        self.tint = tint
        self.isPrimary = isPrimary
    }

    package func makeBody(configuration: Configuration) -> some View {
        HelperButton(configuration: configuration, fill: tint ?? .accentColor, isPrimary: isPrimary)
    }

    /// Black or white, whichever reads better on `fill`.
    static func textColor(on fill: NSColor) -> Color {
        guard let rgb = fill.usingColorSpace(.sRGB) else { return .white }
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
        return luminance > 0.3 ? .black : .white
    }
}

private struct HelperButton: View {
    let configuration: ButtonStyleConfiguration
    let fill: Color
    let isPrimary: Bool

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isPrimary ? 9 : 7, style: .continuous)
        configuration.label
            .font(isPrimary ? .body.weight(.semibold) : .subheadline.weight(.medium))
            .foregroundStyle(isPrimary ? HelperButtonStyle.textColor(on: NSColor(fill)) : .primary)
            .padding(.horizontal, isPrimary ? PPDesign.s16 : PPDesign.s12)
            .padding(.vertical, isPrimary ? 9 : 5)
            .frame(maxWidth: isPrimary ? .infinity : nil)
            .background(shape.fill(isPrimary ? fill : Color.primary.opacity(0.1)))
            .overlay(shape.strokeBorder(isPrimary ? Color.white.opacity(0.18) : Color.primary.opacity(0.25)))
            .brightness(configuration.isPressed ? -0.12 : isHovering ? 0.06 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(shape)
            .onHover { hovering in
                isHovering = hovering && isEnabled
                if isHovering { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
    }
}
