import SwiftUI

/// Says what the "?" marker means, above the tab, the first time a song has one (US-10, demo screen `10-tab-view`).
/// Closing it hides it for good: the choice is kept on this phone.
struct UnsureExplainer: View {
    static let storageKey = "unsureExplainerDismissed"

    /// What is marked on the screen: "note", "chord" or "note or chord".
    let thing: String
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("?")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(ColorToken.warning.color, in: Circle())
                .accessibilityHidden(true)
            (Text("? = Amphion isn't sure about this \(thing).").bold() + Text(" Check it by ear."))
                .amphionType(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Question mark means Amphion isn't sure about this \(thing). Check it by ear.")
                .accessibilityIdentifier("unsure-explainer-text")
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ColorToken.muted.color)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("unsure-explainer-close")
        }
        .padding(.leading, 12)
        .padding(.vertical, 4)
        .background(ColorToken.warning.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(ColorToken.warning.color.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("unsure-explainer")
    }

    /// The word for what is marked: notes in the tab shown, chord names, or both.
    static func thing(notes: Bool, chords: Bool) -> String {
        switch (notes, chords) {
        case (true, true): String(localized: "note or chord")
        case (false, true): String(localized: "chord")
        default: String(localized: "note")
        }
    }
}
