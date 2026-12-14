import SwiftUI

/// The screens pushed from Settings.
enum SettingsRoute: Hashable { case account, changeEmail, changePassword, legal(LegalPage) }

/// The person's account: display name, how they sign in, and sign out (US-15, P7-06, demo screen `09-account`).
/// Email accounts can change their email or password here. Google and Apple manage those themselves, so their users
/// see the email as managed by the provider and no password option (DD-10).
struct AccountScreen: View {
    @Environment(AuthSession.self) private var session
    /// Shown at the top after a change, like the demo's toast.
    @Binding var notice: String?
    @State private var displayName = ""
    @State private var failure: AuthFailure?
    @FocusState private var editingName: Bool

    var body: some View {
        AccountPage(title: String(localized: "Account")) {
            if let notice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .amphionType(.body)
                    .foregroundStyle(ReadableColor.success.color)
                    .accessibilityIdentifier("account-notice")
            }
            profile
            signIn
            SettingsCard(title: String(localized: "Danger zone")) {
                Button("Sign out") { signOut() }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("sign-out")
            }
            AccountFailureText(failure: failure)
        }
        .onAppear { displayName = session.account?.displayName ?? "" }
        .onDisappear {
            saveName(announce: false)
            notice = nil
        }
        .onChange(of: editingName) { _, editing in
            if !editing { saveName() }
        }
    }

    private var profile: some View {
        SettingsCard(title: String(localized: "Profile")) {
            HStack(alignment: .top, spacing: 16) {
                Text(initial)
                    .amphionType(.subheading)
                    .foregroundStyle(ReadableColor.primary.color)
                    .frame(width: 52, height: 52)
                    .background(ColorToken.primary.color.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                AccountField(title: String(localized: "Display name")) {
                    TextField("What should we call you?", text: $displayName)
                        .textContentType(.nickname)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        // Return ends editing, and losing focus saves (below), so Return needs no save of its own.
                        .focused($editingName)
                        .accessibilityLabel("Display name")
                        .accessibilityIdentifier("display-name")
                        .accountFieldBox()
                    Text("Used in greetings only. Only you can see this.")
                        .amphionType(.caption)
                        .foregroundStyle(ColorToken.muted.color)
                }
            }
        }
    }

    private var initial: String {
        let name = displayName.trimmingCharacters(in: .whitespaces)
        return String(name.first ?? session.account?.email?.first ?? "A").uppercased()
    }

    private var method: SignInMethod { session.account?.signInMethod ?? .email }

    private var signIn: some View {
        SettingsCard(title: String(localized: "Sign-in")) {
            HStack(alignment: .top, spacing: 12) {
                SignInMethodIcon(method: method)
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        method.provider.map { String(localized: "Sign in with \($0)") }
                            ?? String(localized: "Email and password"))
                        .amphionType(.bodyLarge)
                        .accessibilityIdentifier("sign-in-method")
                    if let email = session.account?.email {
                        Text(email)
                            .amphionType(.body)
                            .foregroundStyle(ColorToken.muted.color)
                            .accessibilityIdentifier("account-screen-email")
                    }
                    if let provider = method.provider {
                        Text("Managed by \(provider)")
                            .amphionType(.caption)
                            .foregroundStyle(ColorToken.muted.color)
                            .accessibilityIdentifier("managed-by")
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if method == .email {
                VStack(spacing: 0) {
                    link(String(localized: "Change email"), to: .changeEmail, identifier: "change-email")
                    Rectangle().fill(ColorToken.border.color).frame(height: 1)
                    link(String(localized: "Change password"), to: .changePassword, identifier: "change-password")
                }
            }
        }
    }

    private func link(_ title: String, to route: SettingsRoute, identifier: String) -> some View {
        NavigationLink(value: route) {
            HStack {
                Text(title).amphionType(.bodyLarge)
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ColorToken.muted.color)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func saveName(announce: Bool = true) {
        let name = displayName
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = !trimmed.isEmpty && trimmed != (session.account?.displayName ?? "")
        Task {
            do throws(AuthFailure) {
                failure = nil
                try await session.updateDisplayName(name)
                // Say so once it is really stored, so nobody leaves the app thinking it was kept when it was not.
                if changed && announce { notice = String(localized: "Name saved.") }
            } catch {
                failure = error
            }
            // A blank name is not saved; show the saved one again.
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                displayName = session.account?.displayName ?? ""
            }
        }
    }

    private func signOut() {
        do throws(AuthFailure) {
            try session.signOut()
        } catch {
            failure = error
        }
    }
}

/// Google's logo, Apple's, or an envelope for email and password.
struct SignInMethodIcon: View {
    let method: SignInMethod

    var body: some View {
        Group {
            switch method {
            case .google:
                Image("GoogleLogo").resizable().frame(width: 22, height: 22)
            case .apple:
                Image(systemName: "apple.logo").font(.system(size: 20))
            case .email:
                Image(systemName: "envelope").font(.system(size: 18))
                    .foregroundStyle(ReadableColor.primary.color)
            }
        }
        .frame(width: 40, height: 40)
        .background(ColorToken.background.color, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ColorToken.border.color))
        .accessibilityHidden(true)
    }
}

/// Email accounts only: the current password, then a new one that meets the rules (US-15).
struct ChangePasswordScreen: View {
    @Environment(AuthSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Binding var notice: String?
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var failure: AuthFailure?

    var body: some View {
        AccountPage(eyebrow: String(localized: "Account"), title: String(localized: "Change password")) {
            Text("Choose a password that's easy for you to remember and hard for others to guess.")
                .amphionType(.bodyLarge)
                .foregroundStyle(ColorToken.muted.color)
            AccountPasswordField(
                title: String(localized: "Current password"), text: $current, identifier: "current-password")
            AccountPasswordField(
                title: String(localized: "New password"), text: $new, isNew: true, identifier: "new-password")
            AccountPasswordField(
                title: String(localized: "Confirm new password"), text: $confirm, isNew: true, identifier: "confirm-password")
            VStack(alignment: .leading, spacing: 4) {
                PasswordRuleRow(text: String(localized: "At least 8 characters"), met: PasswordRules.isLongEnough(new))
                PasswordRuleRow(text: String(localized: "Includes a number"), met: PasswordRules.hasNumber(new))
                PasswordRuleRow(text: String(localized: "Passwords match"), met: matches)
            }
            AccountFailureText(failure: failure)
            Button("Save") { save() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canSave || session.isWorking)
                .accessibilityIdentifier("save-password")
        }
    }

    private var matches: Bool { !confirm.isEmpty && confirm == new }
    private var canSave: Bool { !current.isEmpty && PasswordRules.accepts(new) && matches }

    private func save() {
        guard canSave, !session.isWorking else { return }
        failure = nil
        Task {
            do throws(AuthFailure) {
                try await session.changePassword(current: current, new: new)
                notice = String(localized: "Password updated.")
                dismiss()
            } catch {
                failure = error
                // Never leave a rejected password in the box.
                current = ""
            }
        }
    }
}

/// Email accounts only: the new address gets a link, and the email changes when it is opened (US-15).
struct ChangeEmailScreen: View {
    @Environment(AuthSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var newEmail = ""
    @State private var current = ""
    @State private var failure: AuthFailure?
    @State private var sent = false

    var body: some View {
        AccountPage(eyebrow: String(localized: "Account"), title: String(localized: "Change email")) {
            if sent {
                SettingsCard(title: String(localized: "Check your inbox")) {
                    Text("We sent a link to confirm your new email.")
                        .amphionType(.bodyLarge)
                        .accessibilityIdentifier("email-link-sent")
                    Button("Done") { dismiss() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("done")
                }
            } else {
                Text("We'll make sure the new address belongs to you before changing it.")
                    .amphionType(.bodyLarge)
                    .foregroundStyle(ColorToken.muted.color)
                AccountField(title: String(localized: "New email")) {
                    TextField("", text: $newEmail)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("New email")
                        .accessibilityIdentifier("new-email")
                        .accountFieldBox()
                }
                AccountPasswordField(
                    title: String(localized: "Current password"), text: $current, identifier: "current-password")
                AccountFailureText(failure: failure)
                Button("Send confirmation link") { send() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSend || session.isWorking)
                    .accessibilityIdentifier("send-email-link")
            }
        }
    }

    private var canSend: Bool { newEmail.contains("@") && !current.isEmpty }

    private func send() {
        guard canSend, !session.isWorking else { return }
        failure = nil
        Task {
            do throws(AuthFailure) {
                try await session.changeEmail(to: newEmail, current: current)
                sent = true
            } catch {
                failure = error
                current = ""
            }
        }
    }
}
