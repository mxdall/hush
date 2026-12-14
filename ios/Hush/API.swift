import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    var isInvalidCredentials: Bool {
        let m = message.lowercased()
        return m.contains("invalid login credentials") || m.contains("invalid_grant")
    }

    var isAlreadyRegistered: Bool {
        let m = message.lowercased()
        return m.contains("already registered") || m.contains("already exists") || m.contains("user already")
    }
}

final class API {
    static let shared = API()

    private let base = "https://qgdicbumwnqahjxunlma.supabase.co"
    private let anonKey = "sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx"
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.waitsForConnectivity = true
        session = URLSession(configuration: cfg)
    }

    private func makeURL(_ path: String, _ query: String = "") -> URL {
        var s = base + "/" + path
        if !query.isEmpty { s += "?" + query }
        if let u = URL(string: s) { return u }
        return URL(string: base)!
    }

    private func call(_ path: String, _ query: String = "", method: String = "GET", token: String? = nil, body: Data? = nil, prefer: String? = nil) async throws -> Data {
        var req = URLRequest(url: makeURL(path, query))
        req.httpMethod = method
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        if let body { req.httpBody = body }
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(code) {
            throw APIError(message: API.errorMessage(data, code))
        }
        return data
    }

    private static func errorMessage(_ data: Data, _ code: Int) -> String {
        if let raw = try? JSONSerialization.jsonObject(with: data), let obj = raw as? [String: Any] {
            for key in ["error_description", "msg", "message", "error"] {
                if let v = obj[key] as? String, !v.isEmpty { return v }
            }
        }
        if let s = String(data: data, encoding: .utf8), !s.isEmpty, s.count < 300 { return s }
        return "Something went wrong (\(code))."
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw APIError(message: "The server sent something unexpected.")
        }
    }

    private func post(_ path: String, _ payload: [String: Any], token: String? = nil, prefer: String? = nil) async throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: payload)
        return try await call(path, "", method: "POST", token: token, body: data, prefer: prefer)
    }

    // MARK: - auth

    func signIn(username: String, password: String) async throws -> AuthResponse {
        let data = try await post("auth/v1/token?grant_type=password", ["email": username + "@hush.local", "password": password])
        return try decode(AuthResponse.self, data)
    }

    func signUp(username: String, password: String, display: String) async throws -> AuthResponse {
        let payload: [String: Any] = [
            "email": username + "@hush.local",
            "password": password,
            "data": ["username": username, "display_name": display.isEmpty ? username : display]
        ]
        let data = try await post("auth/v1/signup", payload)
        return try decode(AuthResponse.self, data)
    }

    func refresh(_ refreshToken: String) async throws -> AuthResponse {
        let data = try await post("auth/v1/token?grant_type=refresh_token", ["refresh_token": refreshToken])
        return try decode(AuthResponse.self, data)
    }

    // MARK: - data

    func profile(id: String, token: String) async throws -> Profile? {
        let data = try await call("rest/v1/profiles", "select=*&id=eq.\(id)&limit=1", token: token)
        let rows = try decode([Profile].self, data)
        return rows.first
    }

    func createProfile(id: String, username: String, token: String) async throws -> Profile? {
        let data = try await post("rest/v1/profiles", ["id": id, "username": username, "display_name": username], token: token, prefer: "return=representation")
        let rows = try decode([Profile].self, data)
        return rows.first
    }

    func profiles(ids: [String], token: String) async throws -> [Profile] {
        if ids.isEmpty { return [] }
        let list = ids.joined(separator: ",")
        let data = try await call("rest/v1/profiles", "select=*&id=in.(\(list))", token: token)
        return try decode([Profile].self, data)
    }

    func friendships(uid: String, token: String) async throws -> [Friendship] {
        let q = "select=*&or=(requester.eq.\(uid),addressee.eq.\(uid))&order=created_at.desc"
        let data = try await call("rest/v1/friendships", q, token: token)
        return try decode([Friendship].self, data)
    }

    func recentMessages(uid: String, token: String) async throws -> [Message] {
        let q = "select=*&or=(sender.eq.\(uid),recipient.eq.\(uid))&order=created_at.desc&limit=400"
        let data = try await call("rest/v1/messages", q, token: token)
        return try decode([Message].self, data)
    }

    func thread(me: String, peer: String, token: String) async throws -> [Message] {
        // newest first, then flipped: LIMIT runs after ORDER BY, so asking for
        // ascending order with a limit returns the OLDEST messages in the thread.
        let q = "select=*&or=(and(sender.eq.\(me),recipient.eq.\(peer)),and(sender.eq.\(peer),recipient.eq.\(me)))&order=created_at.desc&limit=80"
        let data = try await call("rest/v1/messages", q, token: token)
        let rows = try decode([Message].self, data)
        return Array(rows.reversed())
    }

    func sendMessage(me: String, peer: String, body: String, token: String) async throws -> Message {
        let data = try await post("rest/v1/messages", ["sender": me, "recipient": peer, "body": body], token: token, prefer: "return=representation")
        let rows = try decode([Message].self, data)
        guard let m = rows.first else { throw APIError(message: "Message did not send.") }
        return m
    }
}
