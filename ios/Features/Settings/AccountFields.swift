import SwiftUI

/// A titled field on the account screens, styled like the sign-in fields (demo `account-field`).
struct AccountField<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).amphionType(.label).accessibilityHidden(true)
            content
        }
    }
}

extension View {
    /// The rounded box every text field on the account screens sits in.
    func accountFieldBox() -> some View {
        amphionType(.bodyLarge)
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .background(ColorToken.background.color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
    }
}

/// A password box with a Show or Hide button.
struct AccountPasswordField: View {
    let title: String
    @Binding var text: String
    var isNew = false
    let identifier: String
    @State private var shows = false

    var body: some View {
        AccountField(title: title) {
            HStack(spacing: 8) {
                Group {
                    if shows {
                        TextField("", text: $text)
                    } else {
                        SecureField("", text: $text)
                    }
                }
                .textContentType(isNew ? .newPassword : .password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
                Button {
                    shows.toggle()
                } label: {
                    Image(systemName: shows ? "eye.slash" : "eye")
                        .foregroundStyle(ColorToken.muted.color)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(shows ? "Hide \(title.lowercased())" : "Show \(title.lowercased())")
            }
            .padding(.trailing, -10)
            .accountFieldBox()
        }
    }
}

/// One password rule with its check mark, as on Create account.
struct PasswordRuleRow: View {
    let text: String
    let met: Bool

    var body: some View {
        Label(text, systemImage: met ? "checkmark.circle.fill" : "circle")
            .amphionType(.caption)
            .foregroundStyle(met ? ReadableColor.success.color : ColorToken.muted.color)
            .accessibilityLabel(text)
            .accessibilityValue(met ? "Done" : "Not yet")
    }
}

/// A failure under a form, in the error color.
struct AccountFailureText: View {
    let failure: AuthFailure?

    var body: some View {
        if let failure {
            Text(failure.message)
                .amphionType(.body)
                .foregroundStyle(ReadableColor.error.color)
                .accessibilityIdentifier("account-error")
        }
    }
}

/// The frame of a screen pushed from Settings: a small eyebrow, a title, and scrolling content.
struct AccountPage<Content: View>: View {
    var eyebrow: String?
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    if let eyebrow {
                        Text(eyebrow.uppercased())
                            .amphionType(.label)
                            .tracking(2)
                            .foregroundStyle(ReadableColor.primary.color)
                    }
                    Text(title)
                        .amphionType(.heading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen-title")
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}
