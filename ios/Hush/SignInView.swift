import SwiftUI

/// Sign in and sign up as two screens, built from the web's auth markup and
/// style.css values: mark 76, brand 34 with -0.045em tracking, sub 14.5,
/// Google button white 52 high with a 15 radius, fields 50 high with a 14
/// radius, primary button 50 high on the white gradient.
struct SignInView: View {
    @EnvironmentObject var session: Session

    enum Mode {
        case signIn
        case signUp
    }

    @State private var mode: Mode = .signIn
    @State private var username = ""
    @State private var display = ""
    @State private var password = ""
    @FocusState private var focus: Field?

    private enum Field {
        case user
        case display
        case pass
    }

    init() {
        if ProcessInfo.processInfo.arguments.contains("-hushAuthSignUp") {
            _mode = State(initialValue: .signUp)
        }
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
                            .tracking(-1.53)
                            .foregroundColor(HushTheme.text)

                        Text("Quiet messages, kept for good.")
                            .font(.system(size: 14.5))
                            .foregroundColor(HushTheme.muted)
                            .padding(.top, 10)
                            .padding(.bottom, 30)

                        googleButton

                        form

                        foot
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

    // MARK: - pieces

    private var googleButton: some View {
        Button {
            focus = nil
            Task { await session.signInWithGoogle() }
        } label: {
            HStack(spacing: 10) {
                GoogleGlyph()
                    .frame(width: 19, height: 19)
                Text("Continue with Google")
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundColor(Color(hex: 0x111111))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(Color.black.opacity(0.1), lineWidth: 1)
            )
        }
        .disabled(session.busy)
        .opacity(session.busy ? 0.55 : 1)
        .accessibilityIdentifier("googleSignIn")
        .padding(.bottom, 20)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 15) {
            labelled("Username") {
                TextField("yourname", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.asciiCapable)
                    .focused($focus, equals: .user)
                    .submitLabel(.next)
                    .onSubmit { focus = mode == .signUp ? .display : .pass }
                    .modifier(FieldBox(focused: focus == .user))
                    .accessibilityIdentifier("usernameField")
            }

            if mode == .signUp {
                labelled("Display name") {
                    TextField("What friends see", text: $display)
                        .focused($focus, equals: .display)
                        .submitLabel(.next)
                        .onSubmit { focus = .pass }
                        .modifier(FieldBox(focused: focus == .display))
                        .accessibilityIdentifier("displayField")
                }
            }

            labelled("Password") {
                SecureField("at least 8 characters", text: $password)
                    .focused($focus, equals: .pass)
                    .submitLabel(.go)
                    .onSubmit { submit() }
                    .modifier(FieldBox(focused: focus == .pass))
                    .accessibilityIdentifier("passwordField")
            }

            if let error = session.error, !error.isEmpty {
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
                Text(session.busy ? "Working…" : (mode == .signUp ? "Create account" : "Sign in"))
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
            .accessibilityIdentifier("authSubmit")
        }
    }

    private var foot: some View {
        VStack(spacing: 0) {
            Button {
                switchMode()
            } label: {
                HStack(spacing: 5) {
                    Text(mode == .signIn ? "New here?" : "Already have an account?")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(HushTheme.muted)
                    Text(mode == .signIn ? "Create an account" : "Sign in")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(HushTheme.accent)
                }
                .padding(.vertical, 10)
            }
            .accessibilityIdentifier("authSwitch")

            Text("Your username is your handle. No email needed.")
                .font(.system(size: 12.5))
                .foregroundColor(HushTheme.muted2)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    @ViewBuilder private func labelled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .tracking(0.25)
                .foregroundColor(HushTheme.muted)
            content()
        }
    }

    private func switchMode() {
        focus = nil
        session.error = nil
        withAnimation(.easeOut(duration: 0.16)) {
            mode = mode == .signIn ? .signUp : .signIn
        }
    }

    private func submit() {
        focus = nil
        let u = username
        let d = display
        let p = password
        if mode == .signUp {
            Task { await session.signUp(username: u, display: d, password: p) }
        } else {
            Task { await session.signIn(username: u, password: p) }
        }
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
                    .fill(HushTheme.glass)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(focused ? Color.white.opacity(0.26) : HushTheme.glassStroke, lineWidth: 1)
            )
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [HushTheme.innerLight, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 1)
                    .allowsHitTesting(false)
            }
    }
}

/// The web's auth-glow: amber from the top centre, indigo from the top right.
struct AuthGlow: View {
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(hex: 0xFFB86B).opacity(0.20), .clear],
                center: UnitPoint(x: 0.5, y: -0.05),
                startRadius: 0,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color(hex: 0x8C96FF).opacity(0.14), .clear],
                center: UnitPoint(x: 0.9, y: 0.08),
                startRadius: 0,
                endRadius: 300
            )
        }
        .allowsHitTesting(false)
    }
}

/// The four-colour G, drawn as arcs rather than shipped as an asset.
struct GoogleGlyph: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let width = side * 0.22
            let radius = (side - width) / 2
            let colors: [(start: Double, end: Double, color: Color)] = [
                (-8, 62, Color(hex: 0x4285F4)),
                (62, 150, Color(hex: 0x34A853)),
                (150, 232, Color(hex: 0xFBBC05)),
                (232, 352, Color(hex: 0xEA4335))
            ]
            for arc in colors {
                var path = Path()
                path.addArc(
                    center: center,
                    radius: radius,
                    startAngle: .degrees(arc.start),
                    endAngle: .degrees(arc.end),
                    clockwise: false
                )
                context.stroke(path, with: .color(arc.color), lineWidth: width)
            }
            let bar = Path { path in
                path.move(to: CGPoint(x: center.x, y: center.y))
                path.addLine(to: CGPoint(x: center.x + radius + width / 2, y: center.y))
            }
            context.stroke(bar, with: .color(Color(hex: 0x4285F4)), lineWidth: width)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The web's hush mark: an amber to indigo outline bubble with a tail.
struct HushMark: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let scale = w / 72
            let stroke = 3.4 * scale
            let gradient = Gradient(colors: [Color(hex: 0xFFB86B), Color(hex: 0x8C96FF)])
            let shading = GraphicsContext.Shading.linearGradient(
                gradient,
                startPoint: CGPoint(x: 9 * scale, y: 12 * scale),
                endPoint: CGPoint(x: 63 * scale, y: 52 * scale)
            )
            let bubble = Path(roundedRect: CGRect(x: 9 * scale, y: 12 * scale, width: 54 * scale, height: 40 * scale),
                              cornerRadius: 17 * scale)
            context.stroke(bubble, with: shading, lineWidth: stroke)

            var tail = Path()
            tail.move(to: CGPoint(x: 26 * scale, y: 52 * scale))
            tail.addLine(to: CGPoint(x: 24 * scale, y: 61 * scale))
            tail.addLine(to: CGPoint(x: 35 * scale, y: 52 * scale))
            context.stroke(tail, with: shading, style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))

            var line = Path()
            line.move(to: CGPoint(x: 27 * scale, y: 32 * scale))
            line.addLine(to: CGPoint(x: 45 * scale, y: 32 * scale))
            context.stroke(line, with: shading, style: StrokeStyle(lineWidth: stroke, lineCap: .round))

            let dot = Path(ellipseIn: CGRect(x: 48.6 * scale, y: 29.6 * scale, width: 4.8 * scale, height: 4.8 * scale))
            context.fill(dot, with: .color(Color(hex: 0xFFB86B)))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
