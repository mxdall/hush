import Foundation
import AuthenticationServices
import UIKit

/// Google sign-in through Supabase's own OAuth endpoint, in the system web
/// sheet. The project already has the Google provider switched on with a
/// client id; the only server-side piece this needs is the redirect URL
/// hush://auth-callback being allowed in Supabase's URL configuration.
@MainActor
final class GoogleAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GoogleAuth()

    struct Tokens {
        let access: String
        let refresh: String
        let expiresIn: Int
    }

    enum Failure: LocalizedError {
        case cancelled
        case message(String)

        var errorDescription: String? {
            switch self {
            case .cancelled: return "Google sign-in was cancelled."
            case .message(let text): return text
            }
        }
    }

    private let base = "https://qgdicbumwnqahjxunlma.supabase.co/auth/v1"
    private let callbackScheme = "hush"
    private let redirect = "hush://auth-callback"
    private var session: ASWebAuthenticationSession?

    /// Sign in with Google. Returns the session Supabase hands back.
    func signIn() async throws -> Tokens {
        let url = try authorizeURL(path: "authorize", accessToken: nil)
        return try await run(url)
    }

    /// Attach a Google identity to the account that is already signed in, so
    /// the same person does not end up with two profiles.
    func link(accessToken: String) async throws -> Tokens {
        let url = try authorizeURL(path: "user/identities/authorize", accessToken: accessToken)
        return try await run(url)
    }

    private func authorizeURL(path: String, accessToken: String?) throws -> URL {
        guard var parts = URLComponents(string: base + "/" + path) else {
            throw Failure.message("Could not build the Google sign-in link.")
        }
        var items = [
            URLQueryItem(name: "provider", value: "google"),
            URLQueryItem(name: "redirect_to", value: redirect),
            URLQueryItem(name: "flow_type", value: "implicit")
        ]
        if let accessToken {
            items.append(URLQueryItem(name: "access_token", value: accessToken))
        }
        parts.queryItems = items
        guard let url = parts.url else {
            throw Failure.message("Could not build the Google sign-in link.")
        }
        return url
    }

    private func run(_ url: URL) async throws -> Tokens {
        let callback = try await present(url)
        return try parse(callback)
    }

    private func present(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let sheet = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: Failure.cancelled)
                    return
                }
                if let error {
                    continuation.resume(throwing: Failure.message(error.localizedDescription))
                    return
                }
                guard let callback else {
                    continuation.resume(throwing: Failure.message("Google did not send you back to Hush."))
                    return
                }
                continuation.resume(returning: callback)
            }
            sheet.presentationContextProvider = self
            sheet.prefersEphemeralWebBrowserSession = false
            self.session = sheet
            if !sheet.start() {
                continuation.resume(throwing: Failure.message("Could not open the Google sign-in page."))
            }
        }
    }

    /// Supabase's implicit flow returns the session in the URL fragment.
    private func parse(_ url: URL) throws -> Tokens {
        var fields: [String: String] = [:]
        let raw = url.fragment ?? url.query ?? ""
        for pair in raw.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = String(parts[0])
            let value = String(parts[1]).removingPercentEncoding ?? String(parts[1])
            fields[key] = value
        }
        if let error = fields["error_description"] ?? fields["error"] {
            throw Failure.message(error.replacingOccurrences(of: "+", with: " "))
        }
        guard let access = fields["access_token"], let refresh = fields["refresh_token"] else {
            throw Failure.message("Google sent you back without a session. Try again.")
        }
        return Tokens(access: access, refresh: refresh, expiresIn: Int(fields["expires_in"] ?? "3600") ?? 3600)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        return scene?.windows.first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
