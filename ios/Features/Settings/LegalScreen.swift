import SwiftUI

/// Terms of Use or Privacy Policy, opened from Settings > About (RC-16, P2-05). Marked draft until OD-07 is decided.
struct LegalScreen: View {
    let page: LegalPage

    var body: some View {
        AccountPage(eyebrow: String(localized: "About"), title: page.title) {
            Label(LegalPage.draftNotice, systemImage: "doc.badge.clock")
                .amphionType(.body)
                .foregroundStyle(ColorToken.muted.color)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ColorToken.surfaceRaised.color, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("legal-draft")
            Text(page.intro)
                .amphionType(.bodyLarge)
                .foregroundStyle(ColorToken.muted.color)
            ForEach(page.sections, id: \.self) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.heading)
                        .amphionType(.subheading)
                        .accessibilityAddTraits(.isHeader)
                    Text(section.body)
                        .amphionType(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityIdentifier("legal-\(page.rawValue)")
    }
}
