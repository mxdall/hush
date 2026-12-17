import SwiftUI

/// The recovery question, the same seven the web offers plus room to write your
/// own, and the same rule underneath: the answer is turned into a code on the
/// device and only the code is stored, so nothing readable about him is kept.
struct RecoverySheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @State private var picked: String = ""
    @State private var own: String = ""
    @State private var answer: String = ""
    @State private var say: String?
    @State private var busy = false

    private var question: String {
        let written = own.trimmingCharacters(in: .whitespacesAndNewlines)
        return written.isEmpty ? picked : written
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("recovery question")
                        .font(HushFont.reading(9, .medium))
                        .tracking(2.16)
                        .foregroundColor(HushTheme.muted2)

                    if let set = session.recoveryQuestion {
                        Text("set now: " + set)
                            .font(HushFont.reading(13, .regular))
                            .foregroundColor(HushTheme.muted)
                    }

                    ForEach(Session.recoveryQuestions, id: \.self) { q in
                        Button {
                            picked = q
                            own = ""
                        } label: {
                            HStack(spacing: 10) {
                                Text(q)
                                    .font(HushFont.reading(14.5, .regular))
                                    .foregroundColor(HushTheme.text)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                if picked == q && own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(HushTheme.accent)
                                }
                            }
                            .padding(.vertical, 11)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(HushTheme.panel2)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    TextField("or write your own question", text: $own)
                        .font(HushFont.reading(14.5, .regular))
                        .foregroundColor(HushTheme.text)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HushTheme.fill))
                        .accessibilityIdentifier("recoveryOwn")

                    SecureField("your answer", text: $answer)
                        .font(HushFont.reading(14.5, .regular))
                        .foregroundColor(HushTheme.text)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HushTheme.fill))
                        .accessibilityIdentifier("recoveryAnswer")

                    Button {
                        Task { @MainActor in
                            busy = true
                            say = await session.saveRecovery(question: question, answer: answer)
                            busy = false
                            if say == nil {
                                say = "saved"
                                try? await Task.sleep(nanoseconds: 700_000_000)
                                dismiss()
                            }
                        }
                    } label: {
                        Text(busy ? "saving" : "save the question")
                            .font(HushFont.reading(15, .medium))
                            .foregroundColor(HushTheme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .overlay(Capsule().stroke(HushTheme.line2, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("recoverySave")

                    if let say {
                        Text(say)
                            .font(HushFont.reading(13, .regular))
                            .foregroundColor(HushTheme.muted)
                    }
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("recovery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(HushTheme.accent)
                }
            }
        }
    }
}

/// Changing the password, through the same endpoint the web uses.
struct ChangePasswordSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var say: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("new password")
                        .font(HushFont.reading(9, .medium))
                        .tracking(2.16)
                        .foregroundColor(HushTheme.muted2)

                    SecureField("8 characters or more", text: $password)
                        .font(HushFont.reading(14.5, .regular))
                        .foregroundColor(HushTheme.text)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HushTheme.fill))
                        .accessibilityIdentifier("newPassword")

                    Button {
                        Task { @MainActor in
                            busy = true
                            say = await session.changePassword(password)
                            busy = false
                            if say == nil {
                                say = "changed"
                                try? await Task.sleep(nanoseconds: 700_000_000)
                                dismiss()
                            }
                        }
                    } label: {
                        Text(busy ? "saving" : "set the new password")
                            .font(HushFont.reading(15, .medium))
                            .foregroundColor(HushTheme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .overlay(Capsule().stroke(HushTheme.line2, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("newPasswordSave")

                    if let say {
                        Text(say)
                            .font(HushFont.reading(13, .regular))
                            .foregroundColor(HushTheme.muted)
                    }
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(HushTheme.accent)
                }
            }
        }
    }
}
