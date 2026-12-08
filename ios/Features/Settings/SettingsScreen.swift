import SwiftUI

struct SettingsScreen: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @AppStorage(Instrument.defaultStorageKey) private var instrument = Instrument.guitar

    var body: some View {
        TabScreen(tab: .settings) {
            SettingsCard(title: "Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }
            SettingsCard(title: "Default instrument") {
                Picker("Default instrument", selection: $instrument) {
                    ForEach(Instrument.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("default-instrument")
                Text("Songs open on this tab. You can switch on any song.")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
            }
        }
    }
}

/// One titled group of settings.
struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .amphionType(.subheading)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(ColorToken.border.color))
    }
}
