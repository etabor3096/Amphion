import SwiftUI

/// Sign in, create an account, or reset a forgotten password with email (US-01). The native version of the demo's
/// sign-in screens (`demo/src/LoginPage.tsx`), with Continue with Google (P2-03). Sign in with Apple waits for OD-05.
struct SignInScreen: View {
    enum Step { case signIn, createAccount, forgotPassword, resetSent }

    @Environment(AuthSession.self) private var session
    @State private var step = Step.signIn
    @State private var displayName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var showsPassword = false
    @State private var failure: AuthFailure?
    /// True when the message under the Google button, not the one above Continue, should show.
    @State private var failedWithGoogle = false
    @FocusState private var focused: Field?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Side by side, or one above the other at the accessibility text sizes, so neither is squeezed.
    private var row: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
    }

    private enum Field { case displayName, email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Amphion")
                    .amphionType(.subheading)
                    .accessibilityAddTraits(.isHeader)
                intro
                card
                Text("Listen closely. Play confidently.")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
                    .frame(maxWidth: .infinity)
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("YOUR MUSIC, MADE PLAYABLE")
                .amphionType(.label)
                .tracking(2)
                .foregroundStyle(ReadableColor.primary.color)
            Text(title)
                .amphionType(.heading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sign-in-title")
            Text(subtitle)
                .amphionType(.bodyLarge)
                .foregroundStyle(ColorToken.muted.color)
        }
    }

    private var title: String {
        switch step {
        case .signIn: String(localized: "Welcome back")
        case .createAccount: String(localized: "Create your account")
        case .forgotPassword: String(localized: "Reset your password")
        case .resetSent: String(localized: "Check your inbox")
        }
    }

    private var subtitle: String {
        switch step {
        case .signIn: String(localized: "Sign in to keep learning songs by ear, one note at a time.")
        case .createAccount: String(localized: "Save every song you turn into a tab to your own library.")
        case .forgotPassword: String(localized: "Enter the email you use for Amphion.")
        case .resetSent: String(localized: "Check your inbox for a reset link.")
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch step {
            case .signIn: signInFields
            case .createAccount: createAccountFields
            case .forgotPassword: forgotPasswordFields
            case .resetSent: resetSentContent
            }
        }
        .padding(20)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(ColorToken.border.color))
    }

    // MARK: - Steps

    @ViewBuilder
    private var signInFields: some View {
        googleButton
        emailField
        VStack(alignment: .leading, spacing: 6) {
            row {
                Text("Password").amphionType(.label).accessibilityHidden(true)
                Spacer(minLength: 0)
                Button("Forgot password?") { go(to: .forgotPassword) }
                    .amphionType(.label)
                    .foregroundStyle(ReadableColor.primary.color)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("forgot-password")
            }
            passwordBox(prompt: String(localized: "Enter your password"), isNew: false)
        }
        emailFailureText
        Button("Continue") { submit() }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(email.isEmpty || password.isEmpty || session.isWorking)
            .accessibilityIdentifier("sign-in")
        switchLine(
            String(localized: "New to Amphion?"), action: String(localized: "Create an account"),
            identifier: "show-create-account"
        ) {
            go(to: .createAccount)
        }
    }

    @ViewBuilder
    private var createAccountFields: some View {
        googleButton
        labeled(String(localized: "Display name")) {
            box(TextField("What should we call you?", text: $displayName), field: .displayName)
                .textContentType(.nickname)
                .textInputAutocapitalization(.words)
                .accessibilityLabel("Display name")
                .accessibilityIdentifier("display-name")
        }
        emailField
        labeled(String(localized: "Password")) {
            passwordBox(prompt: String(localized: "Create a password"), isNew: true)
        }
        VStack(alignment: .leading, spacing: 4) {
            rule(String(localized: "At least 8 characters"), met: PasswordRules.isLongEnough(password))
            rule(String(localized: "Includes a number"), met: PasswordRules.hasNumber(password))
        }
        emailFailureText
        Button("Create account") { submit() }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canCreateAccount || session.isWorking)
            .accessibilityIdentifier("create-account")
        Text("By creating an account, you agree to Amphion's **Terms of Use**.")
            .amphionType(.caption)
            .foregroundStyle(ColorToken.muted.color)
        switchLine(
            String(localized: "Already have an account?"), action: String(localized: "Sign in"), identifier: "show-sign-in"
        ) {
            go(to: .signIn)
        }
    }

    @ViewBuilder
    private var forgotPasswordFields: some View {
        emailField
        failureText
        Button("Send reset link") { submit() }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(email.isEmpty || session.isWorking)
            .accessibilityIdentifier("send-reset")
        backToSignIn
    }

    @ViewBuilder
    private var resetSentContent: some View {
        // Sent whether or not the email has an account, so the screen can't be used to find out who has one.
        Text("We sent a reset link to **\(email.trimmingCharacters(in: .whitespaces))**. Open it to choose a new password, then sign in with it.")
            .amphionType(.bodyLarge)
            .accessibilityIdentifier("reset-sent")
        Button("Back to sign in") { go(to: .signIn) }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("back-to-sign-in")
    }

    // MARK: - Pieces

    /// Google's sheet, then straight to the Library. A Google account needs no Amphion password (DD-10).
    @ViewBuilder
    private var googleButton: some View {
        Button {
            continueWithGoogle()
        } label: {
            HStack(spacing: 10) {
                Image("GoogleLogo")
                    .resizable()
                    .frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text("Continue with Google")
            }
        }
        .buttonStyle(SecondaryButtonStyle())
        .disabled(session.isWorking)
        .accessibilityIdentifier("continue-with-google")
        if failedWithGoogle { failureText }
        HStack(spacing: 12) {
            divider
            Text("or use email")
                .amphionType(.caption)
                .foregroundStyle(ColorToken.muted.color)
                .layoutPriority(1)
            divider
        }
    }

    private var divider: some View {
        Rectangle().fill(ColorToken.border.color).frame(height: 1).accessibilityHidden(true)
    }

    private var canCreateAccount: Bool {
        !displayName.trimmingCharacters(in: .whitespaces).isEmpty && !email.isEmpty && PasswordRules.accepts(password)
    }

    private var emailField: some View {
        labeled(String(localized: "Email")) {
            box(TextField("you@example.com", text: $email), field: .email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Email")
                .accessibilityIdentifier("email")
        }
    }

    private func passwordBox(prompt: String, isNew: Bool) -> some View {
        HStack(spacing: 8) {
            Group {
                if showsPassword {
                    TextField(prompt, text: $password)
                } else {
                    SecureField(prompt, text: $password)
                }
            }
            .textContentType(isNew ? .newPassword : .password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focused, equals: .password)
            .submitLabel(.go)
            .onSubmit { submit() }
            .accessibilityLabel("Password")
            .accessibilityIdentifier("password")
            Button {
                showsPassword.toggle()
            } label: {
                Image(systemName: showsPassword ? "eye.slash" : "eye")
                    .foregroundStyle(ColorToken.muted.color)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(showsPassword ? "Hide password" : "Show password")
        }
        .amphionType(.bodyLarge)
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(minHeight: 52)
        .background(ColorToken.background.color, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
        .contentShape(Rectangle())
        .onTapGesture { focused = .password }
    }

    private func box(_ field: TextField<Text>, field name: Field) -> some View {
        field
            .amphionType(.bodyLarge)
            .focused($focused, equals: name)
            .padding(14)
            .background(ColorToken.background.color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
            // The box is bigger than the text inside it, so a tap anywhere on it starts typing.
            .contentShape(Rectangle())
            .onTapGesture { focused = name }
    }

    private func labeled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).amphionType(.label).accessibilityHidden(true)
            content()
        }
    }

    private func rule(_ text: String, met: Bool) -> some View {
        Label(text, systemImage: met ? "checkmark.circle.fill" : "circle")
            .amphionType(.caption)
            .foregroundStyle(met ? ReadableColor.success.color : ColorToken.muted.color)
            .accessibilityLabel(text)
            .accessibilityValue(met ? "Done" : "Not yet")
    }

    @ViewBuilder
    private var emailFailureText: some View {
        if !failedWithGoogle { failureText }
    }

    @ViewBuilder
    private var failureText: some View {
        if let failure {
            Text(failure.message)
                .amphionType(.body)
                .foregroundStyle(ReadableColor.error.color)
                .accessibilityIdentifier("auth-error")
        }
    }

    private var backToSignIn: some View {
        Button("Back to sign in") { go(to: .signIn) }
            .buttonStyle(QuietButtonStyle())
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("back-to-sign-in")
    }

    private func switchLine(
        _ text: String, action: String, identifier: String, perform: @escaping () -> Void
    ) -> some View {
        row {
            Text(text).foregroundStyle(ColorToken.muted.color)
            Button(action, action: perform)
                .foregroundStyle(ReadableColor.primary.color)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier(identifier)
        }
        .amphionType(.body)
        .frame(maxWidth: .infinity)
    }

    private func continueWithGoogle() {
        guard !session.isWorking else { return }
        focused = nil
        failure = nil
        Task {
            do throws(AuthFailure) {
                try await session.signInWithGoogle()
            } catch {
                failedWithGoogle = true
                failure = error
            }
        }
    }

    private func go(to next: Step) {
        failure = nil
        failedWithGoogle = false
        showsPassword = false
        password = ""
        step = next
    }

    private func submit() {
        guard !session.isWorking else { return }
        focused = nil
        failure = nil
        failedWithGoogle = false
        Task {
            do throws(AuthFailure) {
                switch step {
                case .signIn:
                    try await session.signIn(email: email, password: password)
                case .createAccount:
                    guard canCreateAccount else { return }
                    try await session.createAccount(displayName: displayName, email: email, password: password)
                case .forgotPassword:
                    try await session.sendPasswordReset(email: email)
                    step = .resetSent
                case .resetSent:
                    break
                }
            } catch {
                failure = error
                // Never leave a rejected password in the box.
                if step == .signIn { password = "" }
            }
        }
    }
}

#Preview {
    SignInScreen()
        .environment(AuthSession(backend: PreviewAuthBackend()))
}

@MainActor
private final class PreviewAuthBackend: AuthBackend {
    var currentAccount: Account? { nil }
    func signIn(email: String, password: String) async throws(AuthFailure) -> Account { throw .wrongEmailOrPassword }
    func createAccount(displayName: String, email: String, password: String) async throws(AuthFailure) -> Account {
        throw .emailInUse
    }
    func sendPasswordReset(email: String) async throws(AuthFailure) {}
    func signInWithGoogle() async throws(AuthFailure) -> Account? { nil }
    func signOut() throws(AuthFailure) {}
    func updateDisplayName(_ name: String) async throws(AuthFailure) -> Account { throw .other }
    func changePassword(current: String, new: String) async throws(AuthFailure) {}
    func changeEmail(to newEmail: String, current: String) async throws(AuthFailure) {}
}
