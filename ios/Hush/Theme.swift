import SwiftUI
import UIKit

/// The eleven themes the web client ships, token for token out of its
/// stylesheet (js/theme.js). Each one is a full set, not a tint on the default,
/// and each carries its own accent and second colour, which is what the send
/// and mic disc gradients are made from. The choice belongs to the account
/// (profiles.app_theme); the app reads it at boot and writes it back.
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
    var accent2: Color   // --acc-2

    /// --acc-line and --acc-soft are derived from the accent in the web client
    /// too, with the same two alphas, so every theme keeps the same edges.
    var accentLine: Color { accent.opacity(0.55) }
    var accentSoft: Color { accent.opacity(0.14) }

    /// The theme table, exactly as the web client declares it.
    static let defs: [(id: String, label: String, mode: String, bg: String, surface: String, raise: String,
                       line: String, line2: String, hair: String, fill: String, tx: String, tx2: String,
                       tx3: String, inv: String, acc: String, accInk: String, acc2: String)] = [
        ("void", "void", "dark", "#000000", "#0c0c0c", "#141414", "#1e1e1e", "#2a2a2a", "#242424", "#1a1a1a",
         "#ffffff", "#8a8a8a", "#4d4d4d", "#000000", "#4cd6ff", "#04161c", "#8b5cf6"),
        ("abyss", "abyss", "dark", "#050a12", "#0b1220", "#111a2b", "#16233a", "#1d2f4b", "#1a2a42", "#101a2a",
         "#f2f7ff", "#8298b5", "#4a5d78", "#04121f", "#5aa9ff", "#04121f", "#7d5cff"),
        ("ember", "ember", "dark", "#0a0605", "#140d0a", "#1c1310", "#261914", "#33221b", "#2a1c16", "#1a1210",
         "#fff6f1", "#b09284", "#6b5348", "#160a04", "#ff8a3d", "#1a0a02", "#ff4d6d"),
        ("moss", "moss", "dark", "#050b08", "#0a1410", "#101c16", "#17271f", "#20362b", "#1b2e25", "#0f1a15",
         "#f0fff8", "#84a596", "#4a6357", "#03110a", "#45e0a0", "#03140c", "#23c8b5"),
        ("grape", "grape", "dark", "#0a0713", "#120d1e", "#1a1429", "#241c36", "#312647", "#281f3d", "#161028",
         "#f7f2ff", "#9c8cb8", "#5d4f76", "#0c0518", "#b388ff", "#12052b", "#ff8ae0"),
        ("rose", "rose", "dark", "#0c0609", "#150b10", "#1e1016", "#2a1720", "#3a2029", "#301b23", "#1a0f14",
         "#fff3f7", "#b58a9b", "#6d4f5b", "#190509", "#ff6fa5", "#1d0410", "#ff9f5a"),
        ("daylight", "daylight", "light", "#ffffff", "#f4f4f4", "#ececec", "#e2e2e2", "#d2d2d2", "#e8e8e8",
         "#efefef", "#0a0a0a", "#6b6b6b", "#9a9a9a", "#ffffff", "#0a6e92", "#ffffff", "#1487b8"),
        ("sand", "sand", "light", "#f8f2e8", "#f1e8da", "#e9dfcd", "#ded2bd", "#cdbfa6", "#e2d7c4", "#ece2d1",
         "#241a10", "#7b6a55", "#a89478", "#fbf6ee", "#b4552a", "#fffaf5", "#d98a3d"),
        ("mint", "mint", "light", "#f2fbf6", "#e8f5ee", "#ddeee4", "#cfe4d8", "#b9d6c7", "#d6e9de", "#e3f1ea",
         "#07231a", "#4f7568", "#87a89a", "#fbfffd", "#12855a", "#ffffff", "#0f9c8a"),
        ("paper", "paper", "light", "#fbfbfd", "#f2f3f8", "#e9eaf2", "#dfe0ec", "#cbcddd", "#e4e5ef", "#edeef6",
         "#0b0c14", "#5f6280", "#9296b0", "#ffffff", "#4b57e0", "#ffffff", "#8a4be0"),
        ("graphite", "graphite", "light", "#ececee", "#e3e3e6", "#d8d8dd", "#cdcdd3", "#b9b9c2", "#d2d2d8",
         "#dedee3", "#141417", "#5c5c66", "#8b8b96", "#ffffff", "#6a3bff", "#ffffff", "#b03bff")
    ]

    /// What the settings grid draws: key, label, page colour, surface colour.
    static var themes: [(key: String, label: String, bg: UInt32, panel: UInt32, owner: Bool)] {
        defs.map { ($0.id, $0.label, UInt32($0.bg.dropFirst(), radix: 16) ?? 0,
                    UInt32($0.surface.dropFirst(), radix: 16) ?? 0, false) }
    }

    static func isLight(_ key: String) -> Bool {
        palette(for: key).light
    }

    /// A key from an older build folds into the nearest theme rather than
    /// dropping the choice: the fourteeen old names all had a temperature.
    static func fold(_ key: String) -> String {
        switch key {
        case "midnight", "mono", "dark", "slate": return "void"
        case "ocean": return "abyss"
        case "sunset", "crimson": return "ember"
        case "forest": return "moss"
        case "violet", "royal": return "grape"
        case "rose": return "rose"
        case "gold": return "sand"
        case "light", "ice": return "daylight"
        case "paper": return "paper"
        default: return defs.contains(where: { $0.id == key }) ? key : "void"
        }
    }

    static func palette(for key: String) -> Palette {
        let id = fold(key)
        let d = defs.first(where: { $0.id == id }) ?? defs[0]
        return Palette(
            key: d.id, label: d.label, light: d.mode == "light",
            bg: Color(hexString: d.bg), panel: Color(hexString: d.surface), panel2: Color(hexString: d.raise),
            fill: Color(hexString: d.fill), text: Color(hexString: d.tx), muted: Color(hexString: d.tx2),
            muted2: Color(hexString: d.tx3), line: Color(hexString: d.line), line2: Color(hexString: d.line2),
            hair: Color(hexString: d.hair), inv: Color(hexString: d.inv), accent: Color(hexString: d.acc),
            accentInk: Color(hexString: d.accInk), accent2: Color(hexString: d.acc2)
        )
    }

    static func named(_ key: String) -> Palette { palette(for: key) }

    static let dark = palette(for: "void")
    static let lightMode = palette(for: "daylight")
}

enum HushTheme {
    static var palette = Palette.named("void")

    static var isLight: Bool { palette.light }
    static var themeName: String { palette.label }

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
    static var accent2: Color { palette.accent2 }

    /// The send and mic disc: this theme's accent into its second colour, the
    /// one gradient the design allows.
    static var accentButton: LinearGradient {
        LinearGradient(colors: [palette.accent, palette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var accentDeep: Color { palette.accentInk }

    static let danger = Color(hex: 0xFF6B6B)
    static let online = Color(hex: 0x34D399)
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
    /// "#4cd6ff" from the theme table, with the leading hash optional.
    init(hexString: String) {
        var h = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }
        self.init(hex: UInt32(h, radix: 16) ?? 0)
    }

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

    /// The web's chat-row time, copied from its own stamp(): 24-hour HH:MM for
    /// today, the lowercase weekday for anything inside the week, and
    /// "15 dec" for older. Nothing else, and never a year.
    static func short(_ raw: String?) -> String {
        guard let d = parse(raw) else { return "" }
        let now = Date()
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "HH:mm"
            return f.string(from: d)
        }
        let days = (cal.startOfDay(for: now).timeIntervalSince(cal.startOfDay(for: d)) / 86400).rounded()
        let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        if days < 7 {
            let idx = cal.component(.weekday, from: d) - 1
            return weekdays[max(0, min(6, idx))]
        }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let m = cal.component(.month, from: d) - 1
        return "\(cal.component(.day, from: d)) " + months[max(0, min(11, m))]
    }

    /// The web's chat-list caption: today, yesterday, or the weekday, lowercase.
    static func dayCaption(_ raw: String?) -> String {
        guard let d = parse(raw) else { return "" }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "today" }
        if cal.isDateInYesterday(d) { return "yesterday" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE"
        return f.string(from: d).lowercased()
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

/// The two families the web client serves, embedded as the same files.
///
/// The releases as delivered have malformed name tables: four of the five
/// report a PostScript name of the literal string "false", which iOS cannot
/// resolve. Only the name table was rewritten: every other table, and so every
/// glyph and every advance width, is byte-identical to the file the web draws.
/// Each face is named by the weight the web uses it at, not by what the file
/// says about itself.
///
/// Space Grotesk is variable and its default instance is Light, so it is never
/// used at its default: the weight axis is set to 400 for numerals and 500 for
/// titles on every call, and `probe()` reports the axis that came back.
enum HushFont {
    static let satoshiLight = "Satoshi-Light"
    static let satoshiRegular = "Satoshi-Regular"
    static let satoshiMedium = "Satoshi-Medium"
    static let satoshiBold = "Satoshi-Bold"
    static let spaceGrotesk = "SpaceGrotesk"

    private static let weightAxis = NSNumber(value: 0x77676874 as UInt32) // 'wght'

    private static func exists(_ name: String) -> Bool {
        UIFont(name: name, size: 12) != nil
    }

    /// Reading text: Satoshi, 300 light labels, 400 body, 500 medium, 700 bold.
    static func reading(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .ultraLight, .thin, .light: name = satoshiLight
        case .medium: name = satoshiMedium
        case .semibold, .bold, .heavy, .black: name = satoshiBold
        default: name = satoshiRegular
        }
        if exists(name) { return .custom(name, size: size) }
        return .system(size: size, weight: weight)
    }

    /// Titles and numerals: Space Grotesk, 400 for numerals, 500 for titles,
    /// with the weight axis set explicitly so it is never the Light default.
    static func title(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        let wght: CGFloat = (weight == .regular || weight == .light) ? 400 : 500
        if let font = grotesk(size: size, wght: wght) { return Font(font) }
        return .system(size: size, weight: weight)
    }

    static func numerals(_ size: CGFloat) -> Font {
        title(size, .regular)
    }

    static func grotesk(size: CGFloat, wght: CGFloat) -> UIFont? {
        guard let base = UIFont(name: spaceGrotesk, size: size) else { return nil }
        let variations: [NSNumber: NSNumber] = [weightAxis: NSNumber(value: Double(wght))]
        let attrs: [UIFontDescriptor.AttributeName: Any] = [
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): variations
        ]
        return UIFont(descriptor: base.fontDescriptor.addingAttributes(attrs), size: size)
    }

    /// What resolved, and at what axis, for the build log.
    static func probe() -> String {
        var parts: [String] = []
        for name in [satoshiLight, satoshiRegular, satoshiMedium, satoshiBold] {
            parts.append(name + "=" + (exists(name) ? "ok" : "SYSTEM"))
        }
        if let font = grotesk(size: 12, wght: 500) {
            let axis = (CTFontCopyVariation(font as CTFont) as? [NSNumber: NSNumber])?[weightAxis]?.doubleValue
            parts.append(spaceGrotesk + "=" + (axis.map { "wght" + String(Int($0)) } ?? "no-axis"))
        } else {
            parts.append(spaceGrotesk + "=SYSTEM")
        }
        let families = UIFont.familyNames.filter { $0.lowercased().contains("satoshi") || $0.lowercased().contains("grotesk") }
        return parts.joined(separator: " ") + " families=" + families.joined(separator: ",")
    }
}

/// The web's owner badge, copied from its own .obadge rule: outlined in red
/// rather than filled, uppercase at 9pt with .08em tracking, 4pt corners, and
/// tight to the name so a long name ellipsises instead of pushing it down.
/// A member draws nothing at all, because everyone would have a badge; the
/// answer comes from the database's is_owner(), never from a column a client
/// can write.
struct OwnerBadge: View {
    private static let red = Color(hex: 0xFF3B52)

    var body: some View {
        Text("owner")
            .font(HushFont.reading(9, .medium))
            .tracking(0.72)              // .08em at 9pt
            .textCase(.uppercase)
            .foregroundColor(Self.red)
            .padding(.horizontal, 5)
            .padding(.top, 1)
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Self.red.opacity(0.5), lineWidth: 1)
            )
            .fixedSize()
    }
}
