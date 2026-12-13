import SwiftUI

/// The demo's main button: orange, full width, white label (`.button-primary` in `demo/src/index.css`), in the
/// readable orange.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .amphionType(.label)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            // The readable orange, so the white label reaches 4.5:1 (RC-12); a press darkens it a little.
            .background {
                RoundedRectangle(cornerRadius: 12).fill(ReadableColor.primaryFill.color)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(configuration.isPressed ? 0.15 : 0)))
            }
            .opacity(isEnabled ? 1 : 0.5)
    }
}

/// A quiet text-only button, for the way out of a screen, such as Not now.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .amphionType(.bodyLarge)
            .foregroundStyle(ColorToken.muted.color)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The demo's second-level button: raised surface, border, text color (`.button-secondary` in `demo/src/index.css`).
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .amphionType(.label)
            .multilineTextAlignment(.center)
            .foregroundStyle(ColorToken.text.color)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(ColorToken.surfaceRaised.color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder((configuration.isPressed ? ColorToken.secondary : ColorToken.border).color)
            )
    }
}

extension View {
    /// A navigation bar in the screen's own background color. A see-through bar shows the content scrolling under the
    /// title, which can make the title hard to read (RC-12).
    func opaqueNavigationBar() -> some View {
        toolbarBackground(ColorToken.background.color, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

/// A sheet's heights, except at the accessibility text sizes, where it opens full height so its larger text has room.
private struct SheetDetents: ViewModifier {
    let detents: Set<PresentationDetent>
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.presentationDetents(typeSize.isAccessibilitySize ? [.large] : detents)
    }
}

extension View {
    func sheetDetents(_ detents: Set<PresentationDetent>) -> some View {
        modifier(SheetDetents(detents: detents))
    }
}
