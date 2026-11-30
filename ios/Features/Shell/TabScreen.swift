import SwiftUI

/// The frame each tab's screen shares: the demo's background, a title, and scrolling content.
struct TabScreen<Content: View>: View {
    let tab: AppTab
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(tab.title)
                    .amphionType(.display)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen-title")
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
    }
}
