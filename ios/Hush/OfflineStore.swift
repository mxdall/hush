import Foundation

/// What the app keeps on disk so a cold launch with no network shows the
/// conversations he already had, and so a message typed offline is not lost.
struct OfflineSnapshot: Codable {
    var me: Profile?
    var friends: [Friend] = []
    var profiles: [Profile] = []
    var messages: [Message] = []
    var lastByPeer: [String: Message] = [:]
    var pending: [PendingSend] = []
    var savedAt: Date = Date()
}

struct PendingSend: Codable, Hashable {
    var id: String
    var peer: String
    var body: String
    var replyTo: String?
    var createdAt: String
    /// Set when the write came back refused rather than unreachable, so the
    /// bubble stays on screen marked failed and a tap retries it.
    var failed: Bool? = nil
}

enum OfflineStore {
    private static var url: URL? {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let dir else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("hush-offline.json")
    }

    static func load() -> OfflineSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(OfflineSnapshot.self, from: data)
    }

    static func save(_ snapshot: OfflineSnapshot) {
        guard let url, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
