import SwiftUI

struct SignInView: View {
    @EnvironmentObject var session: Session
    @State private var username = ""
    @State private var password = ""
    @FocusState private var focus: Field?

    private enum Field {
        case user
        case pass
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(HushTheme.accent)
                        .frame(width: 11, height: 11)
                        .shadow(color: HushTheme.accent.opacity(0.6), radius: 12)
                    Text("Hush")
                        .font(.system(size: 27, weight: .semibold))
                        .foregroundColor(HushTheme.text)
                }
                .padding(.top, 70)

                Text("A quiet messenger.")
                    .font(.system(size: 15))
                    .foregroundColor(HushTheme.muted)
                    .padding(.bottom, 18)

                TextField("Username", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.asciiCapable)
                    .focused($focus, equals: .user)
                    .submitLabel(.next)
                    .onSubmit { focus = .pass }
                    .font(.system(size: 16))
                    .foregroundColor(HushTheme.text)
                    .padding(.horizontal, 15)
                    .frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HushTheme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

                SecureField("Password", text: $password)
                    .focused($focus, equals: .pass)
                    .submitLabel(.go)
                    .onSubmit { submit() }
                    .font(.system(size: 16))
                    .foregroundColor(HushTheme.text)
                    .padding(.horizontal, 15)
                    .frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HushTheme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(HushTheme.line, lineWidth: 1))

                if let error = session.error {
                    Text(error)
                        .font(.system(size: 13))
                        .foregroundColor(HushTheme.danger)
                }

                Button(action: submit) {
                    Text(session.busy ? "Signing in..." : "Sign in")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(HushTheme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HushTheme.panel2))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(HushTheme.line2, lineWidth: 1))
                }
                .disabled(session.busy)

                Text("New here? Pick a username that is free and it is yours.")
                    .font(.system(size: 12))
                    .foregroundColor(HushTheme.muted2)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
    }

    private func submit() {
        focus = nil
        let u = username
        let p = password
        Task { await session.signIn(username: u, password: p) }
    }
}
