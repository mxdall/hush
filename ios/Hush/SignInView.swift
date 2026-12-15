import SwiftUI

struct SignInView: View {
    @EnvironmentObject var session: Session

    @State private var username = ""
    @State private var display = ""
    @State private var password = ""
    @FocusState private var focus: Field?

    private enum Field {
        case user
        case display
        case pass
    }

    var body: some View {
        ZStack {
            HushTheme.bg.ignoresSafeArea()
            AuthGlow().ignoresSafeArea()

            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        HushMark()
                            .frame(width: 76, height: 76)
                            .padding(.bottom, 18)

                        Text("hush")
                            .font(.system(size: 34, weight: .bold))
                            .tracking(-1.5)
                            .foregroundColor(HushTheme.text)

                        Text("Quiet messages, kept for good.")
                            .font(.system(size: 14.5))
                            .foregroundColor(HushTheme.muted)
                            .padding(.top, 10)
                            .padding(.bottom, 30)

                        form
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 48)
                    .padding(.bottom, 40)
                    .frame(maxWidth: 420)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height, alignment: .center)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 15) {
            Button {
                Task { await session.signInWithGoogle() }
            } label: {
                HStack(spacing: 10) {
                    GoogleGlyph()
                        .frame(width: 18, height: 18)
                    Text("Continue with Google")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(HushTheme.text)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HushTheme.panel))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(HushTheme.line, lineWidth: 1))
            }
            .disabled(session.busy)
            .accessibilityIdentifier("googleSignIn")

            HStack(spacing: 10) {
                Rectangle().fill(HushTheme.line).frame(height: 1)
                Text("or use a username")
                    .font(.system(size: 12))
                    .foregroundColor(HushTheme.muted2)
                Rectangle().fill(HushTheme.line).frame(height: 1)
            }
            .padding(.vertical, 4)

            labelled("Username") {
                TextField("", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.asciiCapable)
                    .focused($focus, equals: .user)
                    .submitLabel(.next)
                    .onSubmit { focus = .display }
                    .modifier(FieldBox(focused: focus == .user))
            }

            labelled("Display name") {
                TextField("What friends see", text: $display)
                    .focused($focus, equals: .display)
                    .submitLabel(.next)
                    .onSubmit { focus = .pass }
                    .modifier(FieldBox(focused: focus == .display))
            }

            labelled("Password") {
                SecureField("", text: $password)
                    .focused($focus, equals: .pass)
                    .submitLabel(.go)
                    .onSubmit { submit() }
                    .modifier(FieldBox(focused: focus == .pass))
            }

            if let error = session.error {
                Text(error)
                    .font(.system(size: 13.5))
                    .lineSpacing(2)
                    .foregroundColor(Color(hex: 0xFF9A9A))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(red: 1.0, green: 120.0 / 255.0, blue: 120.0 / 255.0).opacity(0.09))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color(red: 1.0, green: 120.0 / 255.0, blue: 120.0 / 255.0).opacity(0.22), lineWidth: 1)
                    )
            }

            Button(action: submit) {
                Text(session.busy ? "Working…" : "Continue")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(HushTheme.line2, lineWidth: 1)
                    )
            }
            .disabled(session.busy)
            .opacity(session.busy ? 0.55 : 1)
            .padding(.top, 5)

            Text("Your username is your handle. No email needed.")
                .font(.system(size: 12.5))
                .foregroundColor(HushTheme.muted2)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: .infinity)
                .padding(.top, 22)
        }
    }

    @ViewBuilder private func labelled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .tracking(0.2)
                .foregroundColor(HushTheme.muted)
            content()
        }
    }

    private func submit() {
        focus = nil
        let u = username
        let d = display
        let p = password
        Task { await session.signIn(username: u, display: d, password: p) }
    }
}

private struct FieldBox: ViewModifier {
    let focused: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: 16))
            .foregroundColor(HushTheme.text)
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(focused ? HushTheme.panel2 : HushTheme.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(focused ? Color.white.opacity(0.26) : HushTheme.line, lineWidth: 1)
            )
    }
}

/// The web's auth-glow: amber from the top centre, indigo from the top right.
struct AuthGlow: View {
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(red: 1.0, green: 184.0 / 255.0, blue: 107.0 / 255.0).opacity(0.20), .clear],
                center: UnitPoint(x: 0.5, y: -0.05),
                startRadius: 0,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color(red: 140.0 / 255.0, green: 150.0 / 255.0, blue: 1.0).opacity(0.14), .clear],
                center: UnitPoint(x: 0.9, y: 0.08),
                startRadius: 0,
                endRadius: 320
            )
        }
        .blendMode(.plusLighter)
    }
}

/// The Hush mark from the web, drawn at the same proportions (72pt viewBox).
struct HushMark: View {
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height) / 72.0
            let gradient = LinearGradient(
                colors: [Color(hex: 0xFFB86B), Color(hex: 0x8C96FF)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addRoundedRect(
                        in: CGRect(x: 9 * s, y: 12 * s, width: 54 * s, height: 40 * s),
                        cornerSize: CGSize(width: 17 * s, height: 17 * s)
                    )
                    path.move(to: CGPoint(x: 26 * s, y: 52 * s))
                    path.addLine(to: CGPoint(x: 24 * s, y: 61 * s))
                    path.addLine(to: CGPoint(x: 35 * s, y: 52 * s))
                    path.move(to: CGPoint(x: 27 * s, y: 32 * s))
                    path.addLine(to: CGPoint(x: 45 * s, y: 32 * s))
                }
                .stroke(
                    gradient,
                    style: StrokeStyle(lineWidth: 3.4 * s, lineCap: .round, lineJoin: .round)
                )

                Circle()
                    .fill(Color(hex: 0xFFB86B))
                    .frame(width: 4.8 * s, height: 4.8 * s)
                    .offset(x: 51 * s - 2.4 * s, y: 32 * s - 2.4 * s)
            }
            .shadow(color: Color(red: 1.0, green: 184.0 / 255.0, blue: 107.0 / 255.0).opacity(0.22), radius: 12, x: 0, y: 8)
        }
    }
}


/// The four-colour G, drawn rather than shipped as an asset.
struct GoogleGlyph: View {
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(Color.white)
                Text("G")
                    .font(.system(size: side * 0.78, weight: .bold))
                    .foregroundColor(Color(hex: 0x4285F4))
            }
        }
    }
}
