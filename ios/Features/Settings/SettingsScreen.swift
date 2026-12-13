import SwiftUI

struct SettingsScreen: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @AppStorage(Instrument.defaultStorageKey) private var instrument = Instrument.guitar
    @Environment(AuthSession.self) private var session
    /// "Password updated." on Account after a change.
    @State private var accountNotice: String?

    @AppStorage(SoundDelay.storageKey) private var soundDelay = 0.0

    var body: some View {
        NavigationStack {
            settings
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: SettingsRoute.self) { route in
                    switch route {
                    case .account: AccountScreen(notice: $accountNotice)
                    case .changeEmail: ChangeEmailScreen()
                    case .changePassword: ChangePasswordScreen(notice: $accountNotice)
                    case .legal(let page): LegalScreen(page: page)
                    }
                }
        }
    }

    private var settings: some View {
        TabScreen(tab: .settings) {
            SettingsCard(title: String(localized: "Appearance")) {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }
            SettingsCard(title: String(localized: "Default instrument")) {
                Picker("Default instrument", selection: $instrument) {
                    ForEach(Instrument.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("default-instrument")
                Text("Songs open on this instrument's tab. You can switch on any song.")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
            }
            SettingsCard(title: String(localized: "Sound delay")) {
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
            NavigationLink(value: SettingsRoute.account) {
                AccountCard(account: session.account)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("account-card")
            SettingsCard(title: String(localized: "About")) {
                VStack(spacing: 0) {
                    ForEach(LegalPage.allCases) { page in
                        if page != LegalPage.allCases.first { Divider() }
                        NavigationLink(value: SettingsRoute.legal(page)) {
                            HStack {
                                Text(page.title).amphionType(.bodyLarge)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(ColorToken.muted.color)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("legal-row-\(page.rawValue)")
                    }
                }
            }
        }
    }
}

/// Settings' Account card: how the person signs in and their email. Opens Account (demo screen `06-settings`).
private struct AccountCard: View {
    let account: Account?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Account")
                    .amphionType(.subheading)
                    .accessibilityAddTraits(.isHeader)
                Text("Signed in with \(account?.signInMethod.provider ?? String(localized: "Email"))")
                    .amphionType(.body)
                if let email = account?.email {
                    Text(email)
                        .amphionType(.body)
                        .foregroundStyle(ColorToken.muted.color)
                        .accessibilityIdentifier("account-email")
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(ColorToken.muted.color)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(ColorToken.border.color))
        .contentShape(Rectangle())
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
