import SwiftUI

enum HushTheme {
    static let bg = Color(hex: 0x0A0A0C)
    static let bg2 = Color(hex: 0x101014)
    static let panel = Color(hex: 0x14141A)
    static let panel2 = Color(hex: 0x191920)
    static let line = Color.white.opacity(0.075)
    static let line2 = Color.white.opacity(0.13)
    static let text = Color(hex: 0xF4F4F6)
    static let muted = Color(hex: 0x8D8D99)
    static let muted2 = Color(hex: 0x6B6B76)
    static let accent = Color(hex: 0xFFB86B)
    static let danger = Color(hex: 0xFF6B6B)
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    init?(hexString: String?) {
        guard var s = hexString?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 {
            var expanded = ""
            for ch in s { expanded.append(ch); expanded.append(ch) }
            s = expanded
        }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(hex: value)
    }
}

enum HushDate {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ raw: String?) -> Date? {
        guard let s = raw, !s.isEmpty else { return nil }
        if let d = withFraction.date(from: s) { return d }
        if let d = plain.date(from: s) { return d }
        if let dot = s.firstIndex(of: ".") {
            let head = String(s[s.startIndex..<dot])
            let rest = s[s.index(after: dot)...]
            let digits = rest.prefix(while: { $0.isNumber })
            let tail = String(rest.dropFirst(digits.count))
            let millis = String(digits.prefix(3))
            if !millis.isEmpty, let d = withFraction.date(from: head + "." + millis + tail) { return d }
        }
        return nil
    }

    static func clock(_ raw: String?) -> String {
        guard let d = parse(raw) else { return "" }
        let f = DateFormatter()
        f.locale = Locale.current
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: d)
    }

    static func short(_ raw: String?) -> String {
        guard let d = parse(raw) else { return "" }
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale.current
        if cal.isDateInToday(d) {
            f.timeStyle = .short
            f.dateStyle = .none
        } else if cal.isDateInYesterday(d) {
            return "Yesterday"
        } else {
            f.timeStyle = .none
            f.dateStyle = .medium
        }
        return f.string(from: d)
    }
}
