import SwiftUI

/// One of the web's fourteen app themes. Colours come from APP_THEMES in app.js;
/// text, muted and line colours flip for the three light themes.
struct Palette {
    var bg: Color
    var bg2: Color
    var panel: Color
    var panel2: Color
    var text: Color
    var muted: Color
    var muted2: Color
    var line: Color
    var line2: Color

    static let themes: [(key: String, label: String, bg: UInt32, panel: UInt32, owner: Bool)] = [
        ("midnight", "Midnight", 0x040405, 0x0B0B0E, false),
        ("slate", "Slate", 0x101216, 0x1A1E24, false),
        ("ocean", "Ocean", 0x081420, 0x0E2130, false),
        ("forest", "Forest", 0x08150F, 0x0E2418, false),
        ("violet", "Violet", 0x0F0A1C, 0x1A1230, false),
        ("rose", "Rose", 0x170B12, 0x26131F, false),
        ("sunset", "Sunset", 0x170F0A, 0x271A12, false),
        ("mono", "Mono", 0x000000, 0x101010, false),
        ("light", "Light", 0xF7F7FA, 0xFFFFFF, false),
        ("ice", "Ice", 0xEEF3F8, 0xFFFFFF, false),
        ("paper", "Paper", 0xF6F1E7, 0xFFFDF7, false),
        ("crimson", "Crimson", 0x1A0507, 0x2A0A0E, true),
        ("royal", "Royal", 0x0B0620, 0x170F38, true),
        ("gold", "Gold", 0x12100A, 0x221D10, true)
    ]

    static func lift(_ hex: UInt32, _ by: UInt32) -> UInt32 {
        let r = min(255, ((hex >> 16) & 0xFF) + by)
        let g = min(255, ((hex >> 8) & 0xFF) + by)
        let b = min(255, (hex & 0xFF) + by)
        return (r << 16) | (g << 8) | b
    }

    static func isLight(_ key: String) -> Bool {
        key == "light" || key == "ice" || key == "paper"
    }

    static func named(_ key: String) -> Palette {
        let theme = themes.first(where: { $0.key == key }) ?? themes[0]
        let light = isLight(theme.key)
        return Palette(
            bg: Color(hex: theme.bg),
            bg2: Color(hex: theme.panel),
            panel: Color(hex: theme.panel),
            panel2: light ? Color(hex: lift(theme.panel, 0) ) : Color(hex: lift(theme.panel, 8)),
            text: light ? Color(hex: 0x14141A) : Color(hex: 0xF4F4F6),
            muted: light ? Color(hex: 0x5B5B66) : Color(hex: 0x8D8D99),
            muted2: light ? Color(hex: 0x8A8A96) : Color(hex: 0x6B6B76),
            line: light ? Color.black.opacity(0.10) : Color.white.opacity(0.065),
            line2: light ? Color.black.opacity(0.18) : Color.white.opacity(0.11)
        )
    }
}

enum HushTheme {
    static var palette = Palette.named("midnight")

    static var bg: Color { palette.bg }
    static var bg2: Color { palette.bg2 }
    static var panel: Color { palette.panel }
    static var panel2: Color { palette.panel2 }
    static var line: Color { palette.line }
    static var line2: Color { palette.line2 }
    static var text: Color { palette.text }
    static var muted: Color { palette.muted }
    static var muted2: Color { palette.muted2 }
    static var chrome: Color { palette.bg.opacity(0.94) }
    static var dotRing: Color { palette.bg }

    /* the dark component-library look: one accent, glass cards with a hairline
       border and a soft inner light, no heavy shadows */
    static var glass: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.05), Color.white.opacity(0.012)],
                       startPoint: .top, endPoint: .bottom)
    }
    static var glassStroke: Color { Color.white.opacity(0.07) }
    static var innerLight: Color { Color.white.opacity(0.07) }
    static var accentButton: LinearGradient {
        LinearGradient(colors: [Color(hex: 0xFFCB8F), Color(hex: 0xFFB86B)],
                       startPoint: .top, endPoint: .bottom)
    }
    static var accentDeep: Color { Color(hex: 0x1A1206) }

    static let accent = Color(hex: 0xFFB86B)
    static let danger = Color(hex: 0xFF6B6B)
    static let online = Color(hex: 0x43D98A)
    static let offline = Color(hex: 0x5B5B66)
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
