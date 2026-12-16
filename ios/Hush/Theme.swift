import SwiftUI

/// The design tokens the web rebuild landed on: a monochrome page, one accent,
/// and hairlines instead of cards. Two modes, dark and light, and nothing else.
/// A theme key stored by an older build folds into the mode it belonged to, so
/// nobody's saved choice breaks.
struct Palette {
    var key: String
    var label: String
    var light: Bool

    var bg: Color        // --bg
    var panel: Color     // --surface: things that rise, sheets, banners
    var panel2: Color    // --raise
    var fill: Color      // --fill: an empty avatar, a field
    var text: Color      // --tx
    var muted: Color     // --tx2
    var muted2: Color    // --tx3
    var line: Color      // --line
    var line2: Color     // --line2
    var hair: Color      // --hair
    var inv: Color       // --inv
    var accent: Color    // --acc
    var accentInk: Color // --acc-ink
    var accentLine: Color
    var accentSoft: Color

    /// What the settings grid draws. Two entries now, not fourteen.
    static let themes: [(key: String, label: String, bg: UInt32, panel: UInt32, owner: Bool)] = [
        ("dark", "Dark", 0x000000, 0x0E1013, false),
        ("light", "Light", 0xFFFFFF, 0xF4F4F4, false)
    ]

    static func isLight(_ key: String) -> Bool {
        key == "light" || key == "ice" || key == "paper"
    }

    static let dark = Palette(
        key: "dark", label: "Dark", light: false,
        bg: Color(hex: 0x000000),
        panel: Color(hex: 0x0E1013),
        panel2: Color(hex: 0x171A1E),
        fill: Color(hex: 0x1A1A1A),
        text: Color(hex: 0xFFFFFF),
        muted: Color(hex: 0x8A8A8A),
        muted2: Color(hex: 0x4D4D4D),
        line: Color(hex: 0x1E1E1E),
        line2: Color(hex: 0x2A2A2A),
        hair: Color(hex: 0x242424),
        inv: Color(hex: 0x000000),
        accent: Color(hex: 0x4CD6FF),
        accentInk: Color(hex: 0x04161C),
        accentLine: Color(red: 76.0/255, green: 214.0/255, blue: 255.0/255).opacity(0.55),
        accentSoft: Color(red: 76.0/255, green: 214.0/255, blue: 255.0/255).opacity(0.14)
    )

    static let lightMode = Palette(
        key: "light", label: "Light", light: true,
        bg: Color(hex: 0xFFFFFF),
        panel: Color(hex: 0xF4F4F4),
        panel2: Color(hex: 0xECECEC),
        fill: Color(hex: 0xEFEFEF),
        text: Color(hex: 0x0A0A0A),
        muted: Color(hex: 0x6B6B6B),
        muted2: Color(hex: 0x9A9A9A),
        line: Color(hex: 0xE2E2E2),
        line2: Color(hex: 0xD2D2D2),
        hair: Color(hex: 0xE8E8E8),
        inv: Color(hex: 0xFFFFFF),
        accent: Color(hex: 0x0A6E92),
        accentInk: Color(hex: 0xFFFFFF),
        accentLine: Color(red: 10.0/255, green: 110.0/255, blue: 146.0/255).opacity(0.45),
        accentSoft: Color(red: 10.0/255, green: 110.0/255, blue: 146.0/255).opacity(0.10)
    )

    static func named(_ key: String) -> Palette {
        isLight(key) ? .lightMode : .dark
    }
}

enum HushTheme {
    static var palette = Palette.dark

    static var isLight: Bool { palette.light }

    static var bg: Color { palette.bg }
    static var bg2: Color { palette.panel }
    static var panel: Color { palette.panel }
    static var panel2: Color { palette.panel2 }
    static var fill: Color { palette.fill }
    static var line: Color { palette.line }
    static var line2: Color { palette.line2 }
    static var hair: Color { palette.hair }
    static var inv: Color { palette.inv }
    static var text: Color { palette.text }
    static var muted: Color { palette.muted }
    static var muted2: Color { palette.muted2 }
    static var chrome: Color { palette.bg.opacity(0.94) }
    static var dotRing: Color { palette.bg }

    /* Rows sit straight on the page. Anything still asking for "glass" gets the
       page itself, so a card nobody touched stops looking like a card. */
    static var glass: LinearGradient {
        LinearGradient(colors: [palette.bg, palette.bg], startPoint: .top, endPoint: .bottom)
    }
    static var glassStroke: Color { palette.hair }
    static var innerLight: Color { Color.clear }

    static var accent: Color { palette.accent }
    static var accentInk: Color { palette.accentInk }
    static var accentLine: Color { palette.accentLine }
    static var accentSoft: Color { palette.accentSoft }
    static var accent2: Color { Color(hex: 0x8B5CF6) }

    /// The send control is the one place a gradient is allowed.
    static var accentButton: LinearGradient {
        LinearGradient(colors: [palette.accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var accentDeep: Color { palette.accentInk }

    static let danger = Color(hex: 0xFF6B6B)
    static let online = Color(hex: 0x43D98A)
    static let offline = Color(hex: 0x5B5B66)

    /* metrics, straight from the web tokens */
    static let rBub: CGFloat = 22
    static let rCard: CGFloat = 16
    static let rPill: CGFloat = 28
    static let padScreen: CGFloat = 26
    static let padList: CGFloat = 24
    static let gutter: CGFloat = 16

    /* one motion curve for the whole app */
    static let move = Animation.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.3)
    static let fade = Animation.linear(duration: 0.18)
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
