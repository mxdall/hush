import SwiftUI

enum HushTheme {
    static let bg = Color(hex: 0x0A0A0C)
    static let bg2 = Color(hex: 0x101014)
    static let panel = Color(hex: 0x14141A)
    static let panel2 = Color(hex: 0x191920)
    static let line = Color.white.opacity(0.075)
    static let line2 = Color.white.opacity(0.13)
    static let chrome = Color(hex: 0x0A0A0C).opacity(0.94)
    static let text = Color(hex: 0xF4F4F6)
    static let muted = Color(hex: 0x8D8D99)
    static let muted2 = Color(hex: 0x6B6B76)
    static let accent = Color(hex: 0xFFB86B)
    static let danger = Color(hex: 0xFF6B6B)
    static let online = Color(hex: 0x43D98A)
    static let offline = Color(hex: 0x5B5B66)
    static let dotRing = Color(hex: 0x0B0B0F)
}

enum HushColor {
    // bases the web mixes profile accents into
    static let base15 = (21.0 / 255.0, 21.0 / 255.0, 27.0 / 255.0)   // #15151b
    static let base17 = (23.0 / 255.0, 23.0 / 255.0, 29.0 / 255.0)   // #17171d
    static let accentFallback = (1.0, 184.0 / 255.0, 107.0 / 255.0)

    static func components(_ hex: String?) -> (Double, Double, Double) {
        guard var s = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return accentFallback }
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 {
            var expanded = ""
            for ch in s { expanded.append(ch); expanded.append(ch) }
            s = expanded
        }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return accentFallback }
        return (Double((value >> 16) & 0xFF) / 255.0, Double((value >> 8) & 0xFF) / 255.0, Double(value & 0xFF) / 255.0)
    }

    static func accent(_ hex: String?, alpha: Double = 1) -> Color {
        let c = components(hex)
        return Color(red: c.0, green: c.1, blue: c.2).opacity(alpha)
    }

    static func mix(_ hex: String?, into base: (Double, Double, Double), _ amount: Double) -> Color {
        let c = components(hex)
        return Color(
            red: c.0 * amount + base.0 * (1 - amount),
            green: c.1 * amount + base.1 * (1 - amount),
            blue: c.2 * amount + base.2 * (1 - amount)
        )
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

/// Bubble with the web's asymmetric tail: one small corner, the other three round.
struct BubbleShape: Shape {
    var radius: CGFloat = 19
    var tail: Tail = .none

    enum Tail {
        case none
        case bottomLeft
        case bottomRight
    }

    func path(in rect: CGRect) -> Path {
        let big = min(radius, min(rect.width, rect.height) / 2)
        let small = min(7, big)
        let tl = big
        let tr = big
        let bl = tail == .bottomLeft ? small : big
        let br = tail == .bottomRight ? small : big

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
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

    static func dayLabel(_ raw: String?) -> String {
        guard let d = parse(raw) else { return "" }
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        f.dateFormat = "d MMMM"
        return f.string(from: d).uppercased()
    }
}
