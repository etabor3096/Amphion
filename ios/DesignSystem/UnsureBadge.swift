import SwiftUI

/// The round "?" that marks something Amphion isn't sure about (US-10). It grows with the user's text size, and its
/// white "?" stays readable on the fill in both looks (RC-12). Hidden from VoiceOver: the text beside it says the same.
struct UnsureBadge: View {
    @ScaledMetric(relativeTo: .caption) private var diameter: CGFloat = 20

    var body: some View {
        Text(verbatim: "?")
            .font(.caption.weight(.heavy))
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            .background(ReadableColor.warningFill.color, in: Circle())
            .accessibilityHidden(true)
    }
}
