import SwiftUI

/// Placeholder root screen. The tab bar (P2-01) replaces it.
struct RootView: View {
    static let title = "Amphion"

    var body: some View {
        Text(verbatim: Self.title)
            .font(.largeTitle.weight(.bold))
    }
}

#Preview {
    RootView()
}
