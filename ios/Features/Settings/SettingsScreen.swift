import SwiftUI

struct SettingsScreen: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some View {
        TabScreen(tab: .settings) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Appearance")
                    .amphionType(.subheading)
                    .accessibilityAddTraits(.isHeader)
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(20)
            .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(ColorToken.border.color))
        }
    }
}
