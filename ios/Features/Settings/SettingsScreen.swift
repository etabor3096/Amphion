import SwiftUI

struct SettingsScreen: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @AppStorage(Instrument.defaultStorageKey) private var instrument = Instrument.guitar
    @Environment(AuthSession.self) private var session
    @State private var signOutFailure: AuthFailure?

    @AppStorage(SoundDelay.storageKey) private var soundDelay = 0.0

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
            SettingsCard(title: "Sound delay") {
                HStack(spacing: 12) {
                    Slider(value: $soundDelay, in: SoundDelay.range, step: SoundDelay.step)
                        .tint(ColorToken.primary.color)
                        .accessibilityLabel("Sound delay")
                        .accessibilityValue(SoundDelay.label(soundDelay))
                        .accessibilityIdentifier("sound-delay")
                    Text(SoundDelay.label(soundDelay))
                        .amphionType(.notation)
                        .frame(minWidth: 70, alignment: .trailing)
                        .accessibilityHidden(true)
                }
                Text("If the highlight runs ahead of what you hear, move this to the right. If it lags, move it left.")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
            }
            SettingsCard(title: "Account") {
                VStack(alignment: .leading, spacing: 4) {
                    if let name = session.account?.displayName, !name.isEmpty {
                        Text(name).amphionType(.bodyLarge)
                    }
                    if let email = session.account?.email {
                        Text(email)
                            .amphionType(.body)
                            .foregroundStyle(ColorToken.muted.color)
                            .accessibilityIdentifier("account-email")
                    }
                }
                if let signOutFailure {
                    Text(signOutFailure.message)
                        .amphionType(.body)
                        .foregroundStyle(ColorToken.error.color)
                }
                Button("Sign out") {
                    do throws(AuthFailure) {
                        try session.signOut()
                    } catch {
                        signOutFailure = error
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("sign-out")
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
