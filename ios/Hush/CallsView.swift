import SwiftUI

/* The call list on the phone, reading the same calls table the web list reads:
   every call this account was in, both directions, with the status each side
   wrote. The callee marks a call 'missed' when it never accepted, which is how
   a missed call is told apart from one that simply ended. */

struct CallsEntryRow: View {
    @EnvironmentObject var session: Session

    private var newest: CallRow? { session.calls.first }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: (newest?.kind ?? "audio") == "video" ? "video.fill" : "phone.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(missed ? HushTheme.danger : HushTheme.muted)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.06)))

            VStack(alignment: .leading, spacing: 1) {
                Text("Calls")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                Text(summary)
                    .font(.system(size: 11.5))
                    .foregroundColor(missed ? HushTheme.danger : HushTheme.muted2)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(HushTheme.muted2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(HushTheme.glass)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
        )
        .contentShape(Rectangle())
        .accessibilityIdentifier("callsRow")
    }

    private var missed: Bool { newest.map { session.callWasMissed($0) } ?? false }

    private var summary: String {
        guard let newest else { return "No calls yet" }
        let who = session.profileFor(session.callPeerId(newest)).name
        let kind = (newest.kind ?? "audio") == "video" ? "Video" : "Voice"
        let label = session.callWasMissed(newest) ? "Missed" : (session.callWasOutgoing(newest) ? "Outgoing" : "Incoming")
        return kind + " · " + label + " · " + who + " · " + CallsView.stamp(newest.created_at)
    }
}

struct CallsView: View {
    @EnvironmentObject var session: Session

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if session.calls.isEmpty {
                    Text("No calls yet.")
                        .font(.system(size: 14))
                        .foregroundColor(HushTheme.muted2)
                        .padding(.top, 40)
                } else {
                    ForEach(session.calls) { call in
                        CallsRow(call: call)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(HushTheme.bg.ignoresSafeArea())
        .navigationTitle("Calls")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .task { await session.loadCalls() }
    }

    static func stamp(_ raw: String?) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = iso.date(from: raw ?? "")
        if date == nil {
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            date = plain.date(from: raw ?? "")
        }
        guard let date else { return "" }
        let f = DateFormatter()
        let today = Calendar.current.isDateInToday(date)
        f.dateFormat = today ? "h:mm a" : "d MMM"
        return f.string(from: date)
    }
}

struct CallsRow: View {
    @EnvironmentObject var session: Session
    let call: CallRow

    private var peerId: String { session.callPeerId(call) }
    private var profile: Profile { session.profileFor(peerId) }
    private var missed: Bool { session.callWasMissed(call) }

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                ChatView(peer: Friend(id: peerId, profile: profile))
            } label: {
                HStack(spacing: 12) {
                    AvatarView(profile: profile, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(profile.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                            .lineLimit(1)
                        Text(detail)
                            .font(.system(size: 11.5))
                            .foregroundColor(missed ? HushTheme.danger : HushTheme.muted2)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)

            Button {
                Task { await session.callBack(peerId, video: (call.kind ?? "audio") == "video") }
            } label: {
                Image(systemName: (call.kind ?? "audio") == "video" ? "video.fill" : "phone.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushTheme.panel))
                    .overlay(Circle().stroke(HushTheme.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("callBack")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(HushTheme.glass)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(HushTheme.glassStroke, lineWidth: 1))
        )
    }

    private var detail: String {
        let kind = (call.kind ?? "audio") == "video" ? "Video" : "Voice"
        let label = missed ? "Missed" : (session.callWasOutgoing(call) ? "Outgoing" : "Incoming")
        return kind + " · " + label + " · " + CallsView.stamp(call.created_at)
    }
}
