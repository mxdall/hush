import Foundation

struct RealtimeChange {
    var table: String
    var id: String?
    var sender: String?
    var recipient: String?
    var body: String?
}

/// Thin Supabase Realtime client: joins the public.messages stream and pings a
/// callback on every insert. The poll in Session stays as the safety net, so a
/// dropped socket only costs latency, never correctness.
@MainActor
final class Realtime {
    private let anonKey = "sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx"
    private let endpoint = "wss://qgdicbumwnqahjxunlma.supabase.co/realtime/v1/websocket"
    private let topic = "realtime:public:messages"

    private let session = URLSession(configuration: .default)
    private var socket: URLSessionWebSocketTask?
    private var receiveLoop: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var refCount = 0
    private var stopped = true

    var onInsert: ((RealtimeChange) -> Void)?

    func start(token: String) {
        stop()
        stopped = false

        guard var parts = URLComponents(string: endpoint) else { return }
        parts.queryItems = [
            URLQueryItem(name: "apikey", value: anonKey),
            URLQueryItem(name: "vsn", value: "1.0.0")
        ]
        guard let url = parts.url else { return }

        let socket = session.webSocketTask(with: url)
        self.socket = socket
        socket.resume()

        receiveLoop = Task { [weak self] in
            guard let self else { return }
            self.join(token: token)
            while !Task.isCancelled {
                do {
                    let message = try await socket.receive()
                    self.handle(message)
                } catch {
                    break
                }
            }
        }

        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard let self, !self.stopped else { return }
                self.send([
                    "topic": "phoenix",
                    "event": "heartbeat",
                    "payload": [String: Any](),
                    "ref": self.nextRef()
                ])
            }
        }
    }

    func stop() {
        stopped = true
        receiveLoop?.cancel()
        heartbeat?.cancel()
        receiveLoop = nil
        heartbeat = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    private func join(token: String) {
        let change: [String: Any] = ["event": "INSERT", "schema": "public", "table": "messages"]
        let config: [String: Any] = ["postgres_changes": [change]]
        let payload: [String: Any] = ["config": config, "access_token": token]
        send([
            "topic": topic,
            "event": "phx_join",
            "payload": payload,
            "ref": nextRef()
        ])
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data?
        switch message {
        case .string(let text):
            data = text.data(using: .utf8)
        case .data(let raw):
            data = raw
        @unknown default:
            data = nil
        }
        guard let data,
              let parsed = try? JSONSerialization.jsonObject(with: data),
              let object = parsed as? [String: Any] else { return }

        let event = object["event"] as? String ?? ""
        guard event == "postgres_changes",
              let payload = object["payload"] as? [String: Any],
              let data = payload["data"] as? [String: Any] else { return }

        let record = data["record"] as? [String: Any] ?? [:]
        let change = RealtimeChange(
            table: data["table"] as? String ?? "",
            id: record["id"] as? String,
            sender: record["sender"] as? String,
            recipient: record["recipient"] as? String,
            body: record["body"] as? String
        )
        onInsert?(change)
    }

    private func send(_ payload: [String: Any]) {
        guard let socket,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        socket.send(.string(text)) { _ in }
    }

    private func nextRef() -> String {
        refCount += 1
        return String(refCount)
    }
}
