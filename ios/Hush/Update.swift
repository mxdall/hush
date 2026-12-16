import SwiftUI
import UIKit

/// Update check for a sideloaded app.
///
/// iOS cannot install an update by itself and there is no store here: every
/// build is an unsigned ipa on a GitHub release, and he signs it again through
/// BariStore. So this does the honest half: it knows which build it is, asks
/// GitHub what the published build is, and hands him the link.
///
/// One release is the release path: the one tagged `ios`, with Hush.ipa on it.
/// Codemagic publishes there and writes "build N" into the release notes, and
/// N is the CFBundleVersion inside the ipa. This used to walk the old
/// `ios-build-N` tags from the GitHub Actions workflow instead, which stopped
/// being the release path, so it offered build 83 as an update over a phone
/// already running 14. It reads one source now, and it never calls a build
/// newer unless it has a number that is actually bigger.

struct ReleaseInfo: Equatable {
    let tag: String
    let number: Int        // 0 when the release notes do not say
    let bytes: Int
    let url: String
    let built: String      // short commit from the notes, "" when absent
    let published: String  // the ipa asset's date
}

@MainActor
final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()

    @Published var newest: ReleaseInfo?
    @Published var checking = false
    @Published var error: String?
    @Published var checkedAt: Date?

    private let repo = "mxdall/hush"

    var currentBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    var currentLabel: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "\(v) · build \(currentBuild)"
    }

    /// Only ever true on a number we actually read and that is bigger. An
    /// unknown number is not an update.
    var isNewerAvailable: Bool {
        guard let n = newest, n.number > 0 else { return false }
        return n.number > currentBuild
    }

    var latestLabel: String {
        guard let n = newest else { return "not checked" }
        return n.number > 0 ? "build \(n.number)" : "number not published"
    }

    /// "build 14" in the release notes, written by the publish step.
    static func buildNumber(in notes: String) -> Int {
        guard let r = notes.range(of: "build ", options: [.caseInsensitive]) else { return 0 }
        return Int(notes[r.upperBound...].prefix { $0.isNumber }) ?? 0
    }

    /// "Built from <sha> on <date>".
    static func commit(in notes: String) -> String {
        guard let r = notes.range(of: "Built from ") else { return "" }
        return String(notes[r.upperBound...].prefix { $0.isHexDigit }.prefix(8))
    }

    var sizeLabel: String {
        guard let b = newest?.bytes, b > 0 else { return "unknown size" }
        let mb = Double(b) / 1_048_576.0
        return String(format: "%.1f MB", mb)
    }

    func check() async {
        checking = true
        error = nil
        defer { checking = false }
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/tags/ios") else {
            error = "Could not build the address."
            return
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 {
                error = "The ios release is not published yet."
                return
            }
            if code != 200 {
                error = "GitHub answered \(code)."
                return
            }
            guard let rel = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                error = "The release came back in an unexpected shape."
                return
            }
            let notes = (rel["body"] as? String) ?? ""
            var bytes = 0
            var link = ""
            var published = ""
            if let assets = rel["assets"] as? [[String: Any]] {
                for a in assets where (a["name"] as? String) == "Hush.ipa" {
                    bytes = a["size"] as? Int ?? 0
                    link = a["browser_download_url"] as? String ?? ""
                    published = (a["updated_at"] as? String) ?? (a["created_at"] as? String) ?? ""
                }
            }
            guard !link.isEmpty else {
                error = "The release has no Hush.ipa on it yet."
                return
            }
            newest = ReleaseInfo(tag: (rel["tag_name"] as? String) ?? "ios",
                                 number: UpdateCheck.buildNumber(in: notes),
                                 bytes: bytes,
                                 url: link,
                                 built: UpdateCheck.commit(in: notes),
                                 published: published)
            checkedAt = Date()
        } catch {
            self.error = "Could not reach GitHub. " + error.localizedDescription
        }
    }
}

struct UpdateSheet: View {
    @EnvironmentObject var check: UpdateCheck
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("You are running")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(HushTheme.muted)
                        Text(check.currentLabel)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(HushTheme.text)
                    }

                    if check.checking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Asking GitHub…")
                                .font(.system(size: 14))
                                .foregroundColor(HushTheme.muted)
                        }
                    } else if let n = check.newest {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(check.isNewerAvailable
                                 ? "Build \(n.number) is out"
                                 : (n.number > 0
                                    ? "You are on \(check.currentBuild), latest is \(n.number)"
                                    : "You are on \(check.currentBuild), the published build does not name its number"))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(check.isNewerAvailable ? HushTheme.accent : HushTheme.online)
                            Text(["\(n.tag) · \(check.sizeLabel)",
                                  n.built.isEmpty ? "" : "built from \(n.built)"]
                                    .filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 13))
                                .foregroundColor(HushTheme.muted)
                            if check.isNewerAvailable {
                                Link(destination: URL(string: n.url) ?? URL(string: "https://github.com")!) {
                                    Text("Open the ipa link")
                                        .font(.system(size: 15, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(HushTheme.accent)
                                        .foregroundColor(.black)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                Button {
                                    UIPasteboard.general.string = n.url
                                    copied = true
                                } label: {
                                    Text(copied ? "Link copied" : "Copy the link instead")
                                        .font(.system(size: 14, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(HushTheme.panel)
                                        .foregroundColor(HushTheme.text)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                Text("iOS cannot install this for you. Copy the link, fetch it in a-Shell mini with curl, then sign it in BariStore.")
                                    .font(.system(size: 12))
                                    .foregroundColor(HushTheme.muted)
                            }
                        }
                    }

                    if let e = check.error {
                        Text(e)
                            .font(.system(size: 13))
                            .foregroundColor(HushTheme.danger)
                    }

                    Button {
                        Task { await check.check() }
                    } label: {
                        Text(check.checking ? "Checking…" : "Check again")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(HushTheme.panel2)
                            .foregroundColor(HushTheme.text)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(check.checking)

                    if let at = check.checkedAt {
                        Text("Checked \(at.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 11))
                            .foregroundColor(HushTheme.muted2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(20)
            }
            .background(HushTheme.bg.ignoresSafeArea())
            .navigationTitle("Updates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { if check.checkedAt == nil { await check.check() } }
    }
}
