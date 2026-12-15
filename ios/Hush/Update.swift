import SwiftUI
import UIKit

/// Update check for a sideloaded app.
///
/// iOS cannot install an update by itself and there is no store here: every
/// build is an unsigned ipa on a GitHub release, and he signs it again through
/// BariStore. So this does the honest half: it knows which build it is, asks
/// GitHub what the newest `ios-build-N` is, and hands him the link.
///
/// The build number is the release tag: the workflow passes the run number in
/// as CURRENT_PROJECT_VERSION, so the number on screen is the number in the
/// tag. If that ever stops matching, the check is meaningless, so it is worth
/// keeping an eye on.

struct ReleaseInfo: Equatable {
    let tag: String
    let number: Int
    let bytes: Int
    let url: String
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

    var isNewerAvailable: Bool {
        guard let n = newest else { return false }
        return n.number > currentBuild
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
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=40") else {
            error = "Could not build the address."
            return
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code != 200 {
                error = "GitHub answered \(code)."
                return
            }
            let raw = try JSONSerialization.jsonObject(with: data)
            guard let list = raw as? [[String: Any]] else {
                error = "The release list came back in an unexpected shape."
                return
            }
            var best: ReleaseInfo?
            for rel in list {
                guard let tag = rel["tag_name"] as? String, tag.hasPrefix("ios-build-"),
                      let n = Int(tag.replacingOccurrences(of: "ios-build-", with: "")) else { continue }
                var bytes = 0
                var link = ""
                if let assets = rel["assets"] as? [[String: Any]] {
                    for a in assets where (a["name"] as? String) == "Hush.ipa" {
                        bytes = a["size"] as? Int ?? 0
                        link = a["browser_download_url"] as? String ?? ""
                    }
                }
                guard !link.isEmpty else { continue }
                if best == nil || n > (best?.number ?? 0) {
                    best = ReleaseInfo(tag: tag, number: n, bytes: bytes, url: link)
                }
            }
            newest = best
            checkedAt = Date()
            if best == nil { error = "No published build was found." }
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
                            Text(n.number > check.currentBuild ? "Build \(n.number) is out" : "You are on the newest build")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(n.number > check.currentBuild ? HushTheme.accent : HushTheme.online)
                            Text("\(n.tag) · \(check.sizeLabel)")
                                .font(.system(size: 13))
                                .foregroundColor(HushTheme.muted)
                            if n.number > check.currentBuild {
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
