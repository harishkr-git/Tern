import AppKit
import SwiftUI

enum SelectStyle: String, Codable, CaseIterable { case soft = "Soft", solid = "Solid", outline = "Outlined", torn = "Torn edges", brushed = "Brushed", misprint = "Misprint"
    case ember = "Ember", flames = "Flames", burnt = "Burnt paper", aurora = "Aurora", wave = "Breaking wave", marker = "Highlighter", stitched = "Stitched patch", neon = "Neon tube", pixels = "Pixels", ticket = "Ticket stub"

    /// What its two main colors are called; nil when it only uses the accent.
    var ends: (String, String)? {
        switch self {
        case .soft, .outline: return nil
        case .flames: return ("Bottom", "Top")
        case .aurora: return ("Left light", "Right light")
        default: return ("Left", "Right")
        }
    }
    /// Its other colors.
    var details: [String] {
        switch self {
        case .ember: return ["Flame tips"]
        case .flames: return ["Inner fire", "Outer fire"]
        case .burnt: return ["Glow", "Char"]
        case .aurora: return ["Night sky"]
        case .wave: return ["Foam"]
        case .marker: return ["Overlap"]
        case .stitched: return ["Thread"]
        case .ticket: return ["Print"]
        default: return []
        }
    }
    /// The colors it was designed in.
    var own: (chosen: [String], extra: [String])? {
        switch self {
        case .ember: return (["ffe9a8", "ffb347", "ff7a2e"], ["c22a12"])
        case .flames: return (["ffe08a", "ffb03a"], ["f2691f", "c22a12"])
        case .burnt: return (["f7e6c0", "ecd09a"], ["ff7a24", "2b1208"])
        case .aurora: return (["b07cf0", "4fb8e8", "3fe0a0"], ["0d2233"])
        case .wave: return (["8fe6e0", "2fb5c8"], ["f4ffff"])
        case .marker: return (["ffe94a", "ffe94a"], ["d9b800"])
        case .stitched: return (["3f5f9e", "3f5f9e"], ["ffd98a"])
        case .neon: return (["ff5fa8", "5fd8ff"], [])
        case .pixels: return (["c6f08a", "6fd08c"], [])
        case .ticket: return (["f6d9b8", "f0a58a"], ["6b2434"])
        default: return nil
        }
    }
}
enum SidePattern: String, Codable, CaseIterable { case none = "None", dots = "Print dots", streaks = "Streaks", frost = "Frost" }
enum PagePattern: String, Codable, CaseIterable { case none = "None", grid = "Drafting grid", seeds = "Seeds" }

/// A color theme: every color and pattern the window is drawn with, as six-digit hex colors.
/// People's own themes are saved like this. Anything added after the first release must be optional, or older settings files can no longer be read.
struct Look: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var note = ""
    /// The sidebar, from top to bottom.
    var side: [String]
    var sideText: String, sideNote: String
    /// The top bar, where it isn't the top of the sidebar's colors.
    var top: String?
    var page: String, card: String, text: String, faint: String
    var accent: String
    /// How full a drive is: one color, or several blended from left to right.
    var bars: [String]
    var folder: String
    /// Pictures, music, documents, tables and code.
    var kinds: [String]
    var style = SelectStyle.soft
    /// The selected row, where its style is a full color; empty is the accent color.
    var chosen: [String] = []
    var sidePattern = SidePattern.none
    var pagePattern = PagePattern.none
    var glow = false
    /// Colors for the sidebar's headings, in turn.
    var heads: [String] = []
    /// Only in settings from before themes were changed in place: the theme this copy was made from.
    var from: String?
    /// The selection style's other colors, once picked by hand.
    var extra: [String]?
    /// The bar below the files, once picked by hand; otherwise the page with a breath of the accent.
    var bottom: String?
}

// MARK: - Reading colors

enum Hue {
    static func parts(_ hex: String) -> [Double] { let v = UInt32(hex, radix: 16) ?? 0; return [16, 8, 0].map { Double((v >> UInt32($0)) & 255) } }
    static func mix(_ a: String, _ b: String, _ part: Double) -> String {
        zip(parts(a), parts(b)).map { String(format: "%02x", Int(($0 * part + $1 * (1 - part)).rounded())) }.joined()
    }
    static func light(_ hex: String) -> Double {
        let p = parts(hex).map { v -> Double in let c = v / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2]
    }
    /// From 1 (the same) to 21 (black on white). Small text needs 4.5.
    static func contrast(_ a: String, _ b: String) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    static func least(_ a: String, on: [String]) -> Double { on.map { contrast(a, $0) }.min() ?? 21 }
    static func best(_ from: [String], on: [String]) -> String { from.max { least($0, on: on) < least($1, on: on) } ?? "000000" }
    /// A color code as people write it: #8BDCFF, 8bdcff or the short #0af.
    static func typed(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return t.count == 6 ? t : t.count == 3 ? t.map { "\($0)\($0)" }.joined() : nil
    }
    static func hex(_ c: Color) -> String {
        guard let n = NSColor(c).usingColorSpace(.sRGB) else { return "808080" }
        return [n.redComponent, n.greenComponent, n.blueComponent].map { String(format: "%02x", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}
extension Color { init(hex: String) { self.init(nsColor: NSColor(hex: hex)) } }

extension Look {
    var dark: Bool { Hue.light(page) < 0.2 }
    var sideDark: Bool { Hue.light(side[0]) < 0.2 }
    var topDark: Bool { Hue.light(topColor) < 0.2 }
    var topColor: String { top ?? side[0] }
    var topText: String { top.map { Hue.best([sideText, page, "ffffff", "141414"], on: [$0]) } ?? sideText }
    var bottomColor: String { bottom ?? Hue.mix(accent, page, StatusBar.tint(dark)) }
    var bottomText: String { bottom.map { Hue.contrast(faint, $0) >= 4.5 ? faint : Hue.best([text, page, "ffffff", "000000"], on: [$0]) } ?? faint }
    /// The selection's main colors, from left to right.
    var ends: [String] { chosen.isEmpty ? [accent] : chosen }
    /// The style's other colors: the picked ones, or ones that go with the main colors.
    func detail(_ n: Int) -> String {
        if let extra, extra.indices.contains(n) { return extra[n] }
        let last = ends[ends.count - 1]
        func deep(_ part: Double) -> String { Hue.mix(last, "000000", part) }
        switch style {
        case .ember: return deep(0.6)
        case .flames: return deep(n == 0 ? 0.8 : 0.55)
        case .burnt: return deep(n == 0 ? 0.72 : 0.25)
        case .aurora: return deep(0.2)
        case .wave: return dark ? "ffffff" : Hue.mix(last, "ffffff", 0.45)
        case .marker: return deep(0.75)
        default: return Hue.best([text, page, "ffffff", "141414"], on: ends)
        }
    }
    mutating func setDetail(_ n: Int, _ c: String) { var e = style.details.indices.map(detail); e[n] = c; extra = e }
    /// How strong the northern lights can be with the name still readable in front of them.
    var lights: Double {
        let night = detail(0), ink = Hue.light(night) < 0.2 ? "ffffff" : "141414"
        return stride(from: 0.55, to: 0.1, by: -0.03).first { a in Hue.least(ink, on: ends.map { Hue.mix($0, night, a) }) >= 4.6 } ?? 0.1
    }
    /// The colors behind a selected row's text, when they cover the page.
    var fill: [String] {
        switch style {
        case .soft, .outline, .neon: return []
        case .aurora: let night = detail(0), a = lights; return [night] + ends.map { Hue.mix($0, night, a) }
        case .marker: return ends + ends.map { Hue.mix(detail(0), $0, 0.35) }
        default: return ends
        }
    }
    var onFill: String {
        if fill.isEmpty { return text }
        let own = Hue.best([text, page], on: fill)
        return Hue.least(own, on: fill) >= 4.5 ? own : Hue.best([own, "ffffff", "141414"], on: fill)
    }
    func head(_ n: Int) -> String { heads.isEmpty ? sideText : heads[n % heads.count] }
    func tint(_ k: FileKind) -> String {
        switch k {
        case .folder, .archive: return folder
        case .image, .video: return kinds[0]
        case .audio: return kinds[1]
        case .document, .markdown: return kinds[2]
        case .sheet, .slides: return kinds[3]
        case .code: return kinds[4]
        case .pdf: return accent
        case .text, .other, .app: return faint
        }
    }
    /// What can't be read easily, in words.
    var hardToRead: [String] {
        var out: [String] = []
        if min(Hue.least(sideText, on: side), Hue.least(sideNote, on: side)) < 4.5 { out.append("sidebar text") }
        if Hue.contrast(topText, topColor) < 4.5 { out.append("top bar text") }
        if min(Hue.least(text, on: [page, card]), Hue.least(faint, on: [page, card])) < 4.5 { out.append("file names") }
        if Hue.least(onFill, on: fill.isEmpty ? [Hue.mix(style == .neon ? ends[0] : accent, page, dark && style != .neon ? 0.24 : 0.13)] : fill) < 4.5 { out.append("selected files") }
        return out
    }
    /// After a change by hand: the quieter text follows the main text.
    mutating func settle() {
        let f = Hue.mix(text, page, 0.7), s = Hue.mix(sideText, side[side.count / 2], 0.78)
        faint = Hue.least(f, on: [page, card]) >= 4.5 ? f : text
        sideNote = Hue.least(s, on: side) >= 4.5 ? s : sideText
    }
    /// After a new background: text that would vanish on it changes too.
    mutating func follow() {
        if Hue.contrast(text, page) < 4.5 { text = Hue.best(["ffffff", "141414"], on: [page]) }
        if Hue.contrast(text, card) < 4.5 { card = Hue.mix(text, page, 0.07) }
        if Hue.least(sideText, on: side) < 4.5 { sideText = Hue.best([sideText, "ffffff", "141414"], on: side); heads = [] }
        settle()
    }
    /// Text in whichever of the usual colors reads best.
    mutating func makeReadable() {
        if Hue.least(sideText, on: side) < 4.5 { sideText = Hue.best(["ffffff", "141414"], on: [side[side.count / 2]]) }
        if Hue.least(text, on: [page, card]) < 4.5 {
            text = Hue.best(["ffffff", "141414"], on: [page])
            if Hue.contrast(text, card) < 4.5 { card = Hue.mix(text, page, 0.07) }
        }
        settle()
        // A sidebar that runs from very dark to very light suits no text; its colors move together.
        if Hue.least(sideText, on: side) < 4.5 {
            let away = Hue.light(sideText) > 0.5 ? "000000" : "ffffff"
            side = side.map { c in stride(from: 0.0, through: 1, by: 0.05).map { Hue.mix(away, c, $0) }.first { Hue.contrast(sideText, $0) >= 4.6 } ?? away }
            settle()
        }
        fitSelection()
    }
    /// Shifts the selection's colors just far enough for the name to be read on them.
    mutating func fitSelection() {
        if !fill.isEmpty, Hue.least(onFill, on: fill) < 4.5 {
            let ink = onFill, away = Hue.light(ink) > 0.5 ? "000000" : "ffffff"
            chosen = ends.map { c in stride(from: 0.0, through: 1, by: 0.05).map { Hue.mix(away, c, $0) }.first { Hue.contrast(ink, $0) >= 4.6 } ?? away }
            // The style's other colors can lie behind the name too.
            for _ in 0..<20 where extra != nil && Hue.least(onFill, on: fill) < 4.5 { extra = extra!.map { Hue.mix(away, $0, 0.15) } }
        }    }
}

// MARK: - The themes

enum Looks {
    static let skylight = "skylight"
    static let all: [Look] = [
        Look(id: "arctic-tern", name: "Arctic Tern", note: "The app's own bird: pearl grey, a black cap and a coral-red bill.",
             side: ["d5dade", "c3cad0"], sideText: "17191c", sideNote: "49525a", top: "17191c", page: "f6f7f8", card: "ffffff", text: "17191c", faint: "59626a",
             accent: "d8332a", bars: ["d8332a"], folder: "3a4249", kinds: ["d8332a", "2f7f95", "4b6a8c", "4d7a5a", "7a5a8c"]),
        Look(id: "glacier", name: "Glacier", note: "Ice brushed into sky blue, over dark pine.",
             side: ["e2fdff", "b9ecff", "8bd9fb"], sideText: "0a1f57", sideNote: "2a4374", page: "1a2829", card: "243536", text: "eafbfd", faint: "9dbabd",
             accent: "8bdcff", bars: ["3aa0dc"], folder: "8bdcff", kinds: ["dffcff", "7fe3d0", "9dbdff", "a8e6b4", "c6b9ff"], style: .brushed, chosen: ["dffcff", "8bdcff"], sidePattern: .frost),
        Look(id: "kingfisher", name: "Kingfisher", note: "Feather blue fading into river black, with burnt-orange folders.",
             side: ["0a6187", "072c3f"], sideText: "f0fbff", sideNote: "b5dbe9", page: "0a1d27", card: "112c39", text: "eaf6fa", faint: "92b4c1",
             accent: "25b7e8", bars: ["ff8a3c"], folder: "ff8a3c", kinds: ["f6b6a0", "5fe0d0", "6fc3ff", "9be08a", "d5c6ff"]),
        Look(id: "verdigris", name: "Verdigris", note: "Bright copper on a century of green patina.",
             side: ["2d6a60", "1d473f"], sideText: "f1fff9", sideNote: "c6e8dd", page: "1d1815", card: "2b231e", text: "f6ece4", faint: "b9a698",
             accent: "e58a55", bars: ["7fd1b9"], folder: "e58a55", kinds: ["f0b89a", "7fd1b9", "9cc3d6", "a9cf84", "d9b45c"], sidePattern: .streaks),
        Look(id: "riso-print", name: "Riso Print", note: "Pink and blue print inks, one of them slightly out of place.",
             side: ["ffb3cf", "ff9ec2"], sideText: "1d2a8a", sideNote: "2f3a8f", page: "fbfaf4", card: "ffffff", text: "1d2a8a", faint: "555fa5",
             accent: "f0277a", bars: ["1d2a8a"], folder: "f0277a", kinds: ["f0277a", "1d2a8a", "3d5be0", "1d2a8a", "8a35b0"], style: .misprint, chosen: ["ffd23f"], sidePattern: .dots),
        Look(id: "oil-slick", name: "Oil Slick", note: "All asphalt, until you select something.",
             side: ["26272c", "1b1c20"], sideText: "f1f1f4", sideNote: "adaeb8", page: "141518", card: "202126", text: "f1f1f4", faint: "9d9eaa",
             accent: "e58bc4", bars: ["f19ac6", "f3c98a", "7ccfe6"], folder: "a9abb8", kinds: ["ef9ac4", "7fd6cf", "9fb4f0", "b7d98a", "e9c777"], style: .solid, chosen: ["f19ac6", "f3c98a", "9fe0b4", "7ccfe6"]),
        Look(id: "cyanotype", name: "Cyanotype", note: "Blueprint paper, a drafting grid and a yellow pencil.",
             side: ["134a8c", "103f78"], sideText: "ffffff", sideNote: "c4dbf5", page: "17529a", card: "1b579f", text: "ffffff", faint: "c9def6",
             accent: "ffe066", bars: ["ffe066"], folder: "ffffff", kinds: ["e6f1ff", "e6f1ff", "e6f1ff", "e6f1ff", "e6f1ff"], style: .outline, pagePattern: .grid),
        Look(id: "dragonfruit", name: "Dragonfruit", note: "Hot-pink skin, white flesh, black seeds and a little lime.",
             side: ["c2125f", "a10d5a"], sideText: "ffffff", sideNote: "ffdfeb", page: "fdf9fa", card: "ffffff", text: "2a1420", faint: "775a68",
             accent: "c2125f", bars: ["a8dc3a"], folder: "c2125f", kinds: ["e0559a", "4f8a1d", "7b4bb0", "4f8a1d", "2a1420"], style: .solid, chosen: ["d9f29b"], pagePattern: .seeds),
        Look(id: "saffron-plum", name: "Saffron Plum", note: "Aubergine, saffron and a cold sip of mint.",
             side: ["542347", "3a1734"], sideText: "fff3e2", sideNote: "dfbccd", page: "241021", card: "351a31", text: "fdf0e4", faint: "c3a1b6",
             accent: "f7ae2b", bars: ["8fe3c0"], folder: "f7ae2b", kinds: ["f58fa8", "8fe3c0", "c3a6f5", "b5d977", "f3c98a"]),
        Look(id: "matcha-strawberry", name: "Matcha Strawberry", note: "Green melting through milk into strawberry.",
             side: ["b3cf86", "f7f1e4", "f7a9b4"], sideText: "2c3a1c", sideNote: "434c30", page: "fffbf5", card: "ffffff", text: "2f3522", faint: "676b58",
             accent: "d43f5e", bars: ["6f9a35"], folder: "7fa644", kinds: ["d43f5e", "5c8527", "b0713a", "5c8527", "9a5a78"]),
        Look(id: "mariana", name: "Mariana", note: "The sidebar sinks to the deep sea, where files make their own light.",
             side: ["0e6a80", "0b4569", "070c24"], sideText: "f2fdff", sideNote: "bfe3ee", page: "080f26", card: "101a38", text: "e6f3ff", faint: "93a8cc",
             accent: "4df0d0", bars: ["b48bff"], folder: "58c4f5", kinds: ["ff8fd0", "4df0d0", "8fb0ff", "b6f28a", "b48bff"], glow: true),
        Look(id: "night-market", name: "Night Market", note: "Painted signs in the rain, with torn edges.",
             side: ["2e3440", "232833"], sideText: "fbf6ec", sideNote: "b9bfcb", page: "1b1f28", card: "282e3a", text: "fbf6ec", faint: "a3aab8",
             accent: "ff6a4d", bars: ["3ecf9a"], folder: "ffb52e", kinds: ["ff8fc0", "3ecf9a", "b9a2ff", "9bdc5e", "6cc8ff"], style: .torn, heads: ["ffb52e", "3ecf9a", "6cc8ff", "b9a2ff"]),
        sky(at: 12),
    ]
    /// Changes the clock for the tests and the settings pictures.
    static var hour: () -> Int = { Calendar.current.component(.hour, from: Date()) }

    /// Dawn from 5, day from 9, dusk from 17 and night from 21.
    static func sky(at hour: Int) -> Look {
        var l: Look
        switch hour {
        case 5..<9: l = Look(id: skylight, name: "Skylight", side: ["8fa6d6", "f3b8b0", "fbdba6"], sideText: "262a4a", sideNote: "363954", page: "fff8f3", card: "ffffff", text: "2b2c48", faint: "686880",
                             accent: "cf4f5f", bars: ["cf4f5f"], folder: "e08a4a", kinds: ["cf4f5f", "4f86a8", "5b6fc0", "5f8f5a", "8a62a8"])
        case 9..<17: l = Look(id: skylight, name: "Skylight", side: ["6fb9ee", "a6d6f5", "d9effa"], sideText: "0e2c44", sideNote: "234259", page: "f8fcff", card: "ffffff", text: "0e2c44", faint: "4f6b80",
                              accent: "0b72b8", bars: ["0b72b8"], folder: "d99a08", kinds: ["c4568a", "168a80", "0b72b8", "3d8a4a", "5a7088"])
        case 17..<21: l = Look(id: skylight, name: "Skylight", side: ["46305f", "8f3b5f", "a04427"], sideText: "fff4ea", sideNote: "fbd9cb", page: "2a1a33", card: "3a2645", text: "fdeee6", faint: "c5a5bb",
                               accent: "ff9157", bars: ["ffc65c"], folder: "ffb057", kinds: ["ff8fa3", "7fd0cc", "b9a5ff", "c0d977", "f0bd8a"])
        default: l = Look(id: skylight, name: "Skylight", side: ["0f1430", "1a2247", "28315c"], sideText: "eef0ff", sideNote: "b3bbe0", page: "10142a", card: "1b2140", text: "e9ecff", faint: "9ca5cc",
                          accent: "ffe3a0", bars: ["93a5f5"], folder: "ffe3a0", kinds: ["eeaede", "93dcd6", "93a5f5", "b4d9a0", "c5cbea"])
        }
        l.note = "Follows your Mac's clock through dawn, day, dusk and night."
        return l
    }

    static func phase(_ hour: Int) -> Int { switch hour { case 5..<9: return 0; case 9..<17: return 1; case 17..<21: return 2; default: return 3 } }
    static let phases = ["dawn", "day", "dusk", "night"]
    static var systemDark: Bool { NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    /// Which colors are on screen, and are changed there. Light and dark each have their own, and so has each part of Skylight's day. Nil if the theme is gone.
    static func key(_ d: SettingsData) -> String? {
        guard let id = d.look else { return d.theme == .light || d.theme == .system && !systemDark ? "light" : darkKey(d) }
        if id == skylight { return id + "-" + phases[phase(hour())] }
        return all.contains { $0.id == id } ? id : nil
    }
    static func darkKey(_ d: SettingsData) -> String { d.darkStyle == .gray ? "dark-gray" : "dark" }
    /// These colors as they come with the app. The sidebar always has three, as many as can be changed.
    static func original(_ key: String, _ d: SettingsData = Settings.shared.data) -> Look? {
        var l: Look
        if let n = phases.firstIndex(where: { key == skylight + "-" + $0 }) { l = sky(at: [6, 12, 18, 23][n]) }
        else if ["light", "dark", "dark-gray"].contains(key) { l = plain(dark: key != "light", gray: key == "dark-gray", accent: d.accent) }
        else if let b = all.first(where: { $0.id == key }) { l = b }
        else { return nil }
        l.id = key
        if l.side.count == 2 { l.side.insert(Hue.mix(l.side[0], l.side[1], 0.5), at: 1) }
        return l
    }
    /// As the person has them.
    static func shown(_ key: String, _ d: SettingsData) -> Look? { d.looks?.first { $0.id == key } ?? original(key, d) }
    /// The look on screen now, or nil with Light, Dark and System as they come.
    static func find(_ d: SettingsData) -> Look? {
        guard let k = key(d) else { return nil }
        return d.looks?.first { $0.id == k } ?? (d.look == nil ? nil : original(k, d))
    }
    static func tinted(_ l: inout Look, _ n: Int) {
        l.accent = l.dark ? accents[n].dark : accents[n].light
        l.bars = [l.accent]
        l.chosen = []
        l.extra = nil
        l.fitSelection()
    }
    /// Copies of themes, from before themes were changed in place, become the changed themes. Of several copies of one, that's the one in use, or else the newest.
    static func merge(_ d: inout SettingsData) -> Bool {
        let copies = (d.looks ?? []).filter { $0.id.hasPrefix("own-") }
        guard !copies.isEmpty || d.lookAccent != nil else { return false }
        func home(_ l: Look) -> String {
            if l.from == skylight { return skylight + "-" + (phases.first { original(skylight + "-" + $0)?.page == l.page } ?? "day") }
            if let f = l.from, all.contains(where: { $0.id == f }) { return f }
            return !l.dark ? "light" : l.page == "2b2b2d" ? "dark-gray" : "dark"
        }
        if let n = d.lookAccent, accents.indices.contains(n), let k = key(d), d.look != nil, var l = shown(k, d) { tinted(&l, n); d.looks = (d.looks ?? []).filter { $0.id != k } + [l] }
        d.lookAccent = nil
        for c in copies.filter({ $0.id != d.look }) + copies.filter({ $0.id == d.look }) {
            let k = home(c)
            var l = c
            guard let o = original(k, d) else { continue }
            l.id = k; l.name = o.name; l.note = o.note; l.from = nil
            d.looks?.removeAll { $0.id == k }
            if l != o { d.looks?.append(l) }
            guard d.look == c.id else { continue }
            if k == "light" || k.hasPrefix("dark") { d.look = nil; d.theme = k == "light" ? .light : .dark; if k != "light" { d.darkStyle = k == "dark" ? .dark : .gray } }
            else { d.look = c.from == skylight ? skylight : k }
        }
        d.looks?.removeAll { $0.id.hasPrefix("own-") }
        if d.looks?.isEmpty == true { d.looks = nil }
        return true
    }
    /// Light and Dark written as a theme, to be changed like one.
    static func plain(dark: Bool, gray: Bool, accent: Int) -> Look {
        let a = accents[min(max(accent, 0), accents.count - 1)]
        var l = dark
            ? Look(id: "", name: "Dark", side: gray ? ["3a3a3c", "3a3a3c"] : ["2a2826", "2a2826"], sideText: "f2f2f3", sideNote: "b5b5ba", page: gray ? "2b2b2d" : "1c1c1e", card: gray ? "3a3a3c" : "2c2b2a", text: "f2f2f3", faint: "b5b5ba",
                   accent: a.dark, bars: [a.dark], folder: "ecb946", kinds: ["c98bc2", "3fb3a2", "7ba3e6", "62b36a", "8aa6c0"])
            : Look(id: "", name: "Light", side: ["e3dfe6", "e3dfe6"], sideText: "1b1b1d", sideNote: "59595e", page: "f4f4f6", card: "fdfdfd", text: "1b1b1d", faint: "65656a",
                   accent: a.light, bars: [a.light], folder: "dba236", kinds: ["af6ba7", "2a9586", "5583cc", "44944c", "64809b"])
        l.settle()
        return l
    }
}

extension Settings {
    /// The colors on screen, whether they were changed or not.
    var shownLook: Look { Looks.key(data).flatMap { Looks.shown($0, data) } ?? Looks.original("light", data)! }
    func isChanged(_ keys: [String]) -> Bool { data.looks?.contains { keys.contains($0.id) } == true }
    /// Changes the theme on screen in place. Back at the colors it came with, it counts as unchanged again.
    func edit(_ f: (inout Look) -> Void) {
        guard let k = Looks.key(data), var l = Looks.shown(k, data) else { return }
        f(&l)
        var d = data, all = d.looks ?? []
        let n = all.firstIndex { $0.id == k }
        if l == Looks.original(k, d) { if let n { all.remove(at: n) } } else if let n { all[n] = l } else { all.append(l) }
        d.looks = all.isEmpty ? nil : all
        data = d
    }
    func reset(_ keys: [String]) {
        var d = data
        d.looks?.removeAll { keys.contains($0.id) }
        if d.looks?.isEmpty == true { d.looks = nil }
        data = d
    }
    func askToReset(_ keys: [String], _ name: String) {
        if Dialog.run("Reset “\(name)” to its original colors?", "Your changes to it will be lost.", symbol: "arrow.counterclockwise", buttons: ["Reset", "Cancel"], critical: true).button == 0 { reset(keys) }
    }
    /// What a reset of the theme in use puts back. Of System, that's the one of its two that shows.
    var keysInUse: [String] { data.look.map(Looks.keys) ?? [Looks.key(data) ?? "light"] }
    func use(_ id: String?) {
        guard data.look != id else { return }
        data.look = id
    }
    /// One of the standard accent colors, or nil for the theme's own.
    func pickAccent(_ n: Int?) {
        if data.look == nil, let n {
            let changed = isChanged(keysInUse)
            data.accent = n
            if changed { edit { $0.accent = $0.dark ? accents[n].dark : accents[n].light; $0.bars = [$0.accent] } }
        } else if let n { edit { Looks.tinted(&$0, n) } }
        else if let o = Looks.key(data).flatMap({ Looks.original($0, data) }) { edit { $0.accent = o.accent; $0.bars = o.bars; $0.chosen = o.chosen; $0.extra = o.extra } }
    }
}
extension Looks {
    static func keys(_ theme: String) -> [String] { theme == skylight ? phases.map { skylight + "-" + $0 } : [theme] }
}

// MARK: - Drawing

/// The parts of the window that have text colors of their own.
enum Region {
    case page, side, top
    private var look: Look? { self == .page ? nil : Settings.shared.look }
    private func ink(_ l: Look) -> String { self == .top ? l.topText : l.sideText }
    var text: Color { look.map { Color(hex: ink($0)) } ?? Theme.text }
    var secondary: Color { look.map { self == .top && $0.top != nil ? Color(hex: ink($0)).opacity(0.8) : Color(hex: $0.sideNote) } ?? Theme.secondary }
    var line: Color { look.map { Color(hex: ink($0)).opacity(0.2) } ?? Theme.line }
    var hover: Color { look.map { Color(hex: ink($0)).opacity(0.09) } ?? Theme.hover }
    var field: Color { look.map { Color(hex: ink($0)).opacity(0.13) } ?? Theme.field }
    var chosen: Color { look.map { Color(hex: ink($0)).opacity(0.17) } ?? Theme.content }
    /// What's switched on. In a sidebar the accent may be the color behind it.
    var accent: Color { look == nil ? Theme.accent : text }
    var lit: Color { look == nil ? Theme.selection : chosen }
    var scheme: ColorScheme { (look.map { self == .top ? $0.topDark : $0.sideDark } ?? Theme.dark) ? .dark : .light }
}
private struct RegionKey: EnvironmentKey { static let defaultValue = Region.page }
extension EnvironmentValues { var region: Region { get { self[RegionKey.self] } set { self[RegionKey.self] = newValue } } }
struct InRegion: ViewModifier {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let region: Region
    func body(content: Content) -> some View { content.environment(\.region, region).environment(\.colorScheme, region.scheme).foregroundStyle(region.text) }
}

/// How a selected file is marked, in lists drawn by AppKit and by SwiftUI alike.
enum Mark {
    /// The torn sides: small teeth of uneven depth, the same each time.
    static func torn(_ r: CGRect) -> CGPath {
        let p = CGMutablePath(), teeth = max(4, Int(r.height / 3.4)), step = r.height / CGFloat(teeth)
        func deep(_ n: Int, _ seed: Int) -> CGFloat { n % 2 == 0 ? CGFloat((n * 7 + seed) % 3) * 0.8 : 3.5 + CGFloat((n * 5 + seed) % 4) }
        p.move(to: CGPoint(x: r.minX + deep(0, 1), y: r.minY))
        for n in 0...teeth { p.addLine(to: CGPoint(x: r.maxX - deep(n, 2), y: r.minY + CGFloat(n) * step)) }
        for n in (0...teeth).reversed() { p.addLine(to: CGPoint(x: r.minX + deep(n, 1), y: r.minY + CGFloat(n) * step)) }
        p.closeSubpath()
        return p
    }
    /// How far each fine stroke of a dry brush falls short, from 0 to 1: a slow wave with a rough edge.
    private static func stroke(_ n: Int) -> CGFloat {
        let rough = CGFloat((n &* 7919 &+ (n &* n) &* 31) % 97) / 97, wave = (sin(Double(n) * 0.55) + sin(Double(n) * 0.21 + 1.3)) / 4 + 0.5
        return min(1, max(0, CGFloat(wave) * 0.55 + rough * 0.45))
    }
    /// A straight start and a brushed end.
    static func brushed(_ r: CGRect, deep: CGFloat = 10) -> CGPath {
        let p = CGMutablePath(), n = max(1, Int(r.height.rounded()))
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        for i in 0..<n {
            let x = r.maxX - stroke(i) * min(deep, r.width / 3), y = r.minY + CGFloat(i) * r.height / CGFloat(n)
            p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + r.height / CGFloat(n)))
        }
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
    static func draw(_ g: CGContext, _ r: CGRect, radius: CGFloat, flipped: Bool, look: Look? = Settings.shared.look) {
        func round(_ r: CGRect, _ c: CGFloat) -> CGPath { let c = min(c, r.width / 2, r.height / 2); return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil) }
        guard r.width > 0, r.height > 0 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        guard let l = look else { g.setFillColor(Theme.nsSelection.cgColor); g.addPath(round(r, radius)); g.fillPath(); return }
        let accent = NSColor(hex: l.accent)
        var area = r
        switch l.style {
        case .soft: g.setFillColor(Theme.nsSelection.cgColor); g.addPath(round(r, radius)); g.fillPath(); return
        case .outline:
            g.setFillColor(accent.withAlphaComponent(0.12).cgColor); g.fill(r)
            g.setStrokeColor(accent.cgColor); g.stroke(r.insetBy(dx: 0.75, dy: 0.75), width: 1.5)
            return
        case .solid: g.addPath(round(r, radius))
        case .torn: g.addPath(torn(r))
        case .brushed:
            g.addPath(brushed(r)); g.clip()
            let c = l.fill.map { NSColor(hex: $0).cgColor }
            g.setFillColor(c[c.count - 1]); g.fill(r)
            // The first color ends in a brushed edge of its own, behind the file's icon.
            if c.count > 1 { g.setFillColor(c[0]); g.addPath(brushed(CGRect(x: r.minX, y: r.minY, width: min(36, r.width * 0.36), height: r.height), deep: 9)); g.fillPath() }
            return
        case .ember, .flames, .burnt, .aurora, .wave, .marker, .stitched, .neon, .pixels, .ticket:
            let t = g.userSpaceToDeviceSpaceTransform, scale = min(3, max(1, hypot(t.a, t.b)))
            guard let i = picture(l, r.size, scale) else { return }
            // Images are drawn from the bottom up; in a flipped view that has to be turned round.
            if flipped { g.translateBy(x: 0, y: r.minY + r.maxY); g.scaleBy(x: 1, y: -1) }
            g.draw(i, in: r)
            return
        case .misprint:
            // The second ink lies a little down and to the right.
            area.size.width -= 3; area.size.height -= 2.5
            if !flipped { area.origin.y += 2.5 }
            g.setFillColor(accent.cgColor); g.fill(area.offsetBy(dx: 3, dy: flipped ? 2.5 : -2.5))
            g.addRect(area)
        }
        g.clip()
        let c = l.fill.map { NSColor(hex: $0).cgColor }
        if c.count == 1 { g.setFillColor(c[0]); g.fill(area) }
        else if let s = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: c as CFArray, locations: nil) {
            g.drawLinearGradient(s, start: CGPoint(x: r.minX, y: 0), end: CGPoint(x: r.maxX, y: 0), options: [])
        }
    }
}
extension Mark {
    /// How much of a row's right end is no place for text.
    static var tail: CGFloat {
        switch Settings.shared.look?.style {
        case .ember: return 34
        case .pixels: return 30
        case .ticket: return 28
        case .wave: return 20
        case .burnt, .marker: return 14
        case .brushed: return 10
        case .torn: return 8
        default: return 0
        }
    }
    /// The same "random" numbers each time, from 0 to 1.
    private static func any(_ n: Int) -> CGFloat { let v = sin(Double(n) * 127.1 + 3.7) * 43758.5453; return CGFloat(v - v.rounded(.down)) }

    /// A straight start and an end of flames.
    private static func tongues(_ h: CGFloat, end e: CGFloat, long: CGFloat, _ seed: Int, one: CGFloat) -> CGPath {
        let p = CGMutablePath(), n = max(2, Int((h / one).rounded()))
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        p.move(to: .zero); p.addLine(to: at(e, 0))
        for i in 0..<n {
            let a = h * CGFloat(i) / CGFloat(n), b = h * CGFloat(i + 1) / CGFloat(n), tip = e + long * (0.45 + 0.55 * any(i + seed)), m = a + (b - a) * (0.25 + 0.3 * any(i + seed + 9))
            p.addCurve(to: at(tip, max(0, m - 2)), control1: at(e + long * 0.35, a), control2: at(e + long * 0.4, m))
            p.addCurve(to: at(i < n - 1 ? e - 3 : e, b), control1: at(e + long * 0.5, m + 2), control2: at(e + long * 0.1, b - 1))
        }
        p.addLine(to: at(0, h)); p.closeSubpath()
        return p
    }
    /// A flat bottom and flames along the top.
    private static func crest(_ w: CGFloat, _ h: CGFloat, base: CGFloat, high: CGFloat, _ seed: Int) -> CGPath {
        let p = CGMutablePath(); var x: CGFloat = 0, i = 0
        p.move(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: base))
        while x < w {
            let d = 9 + 13 * any(i + seed), top = base - high * (0.25 + 0.75 * any(i + seed + 40)), lean = d * (0.55 + 0.3 * any(i + seed + 80))
            p.addCurve(to: CGPoint(x: x + lean, y: top), control1: CGPoint(x: x + d * 0.25, y: base), control2: CGPoint(x: x + lean - 3, y: top + (base - top) * 0.5))
            p.addCurve(to: CGPoint(x: x + d, y: base), control1: CGPoint(x: x + lean - 1, y: top + (base - top) * 0.6), control2: CGPoint(x: x + d * 0.8, y: base))
            x += d; i += 1
        }
        p.addLine(to: CGPoint(x: x, y: h)); p.closeSubpath()
        return p
    }
    /// A page that has burnt all round.
    private static func charred(_ w: CGFloat, _ h: CGFloat) -> CGPath {
        var at: [CGPoint] = []
        let k = min(1, h / 26)
        for x in stride(from: 3, to: w - 8, by: 6) { at.append(CGPoint(x: x, y: 1 + 2.4 * k * any(Int(x)) * any(Int(x) + 5))) }
        for y in stride(from: 2, to: h, by: 3) { at.append(CGPoint(x: w - 2 - 9 * k * any(Int(y) + 70) * (0.4 + 0.6 * abs(sin(y / 5))), y: y)) }
        for x in stride(from: w - 10, to: 3, by: -6) { at.append(CGPoint(x: x, y: h - 1 - 2.4 * k * any(Int(x) + 90) * any(Int(x) + 7))) }
        for y in stride(from: h - 3, to: 2, by: -4) { at.append(CGPoint(x: 1 + 2.5 * k * any(Int(y) + 30), y: y)) }
        let p = CGMutablePath(); p.addLines(between: at); p.closeSubpath()
        return p
    }
    private static func breaking(_ w: CGFloat, _ h: CGFloat) -> CGPath {
        let p = CGMutablePath(), k = min(1, h / 30), c = min(5, h / 4)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w - x * k, y: y * k) }
        p.move(to: CGPoint(x: c, y: 0)); p.addLine(to: at(38, 0))
        p.addCurve(to: at(3, 13), control1: at(18, 0), control2: at(2, 3))
        p.addCurve(to: at(19, 15), control1: at(6, 8), control2: at(18, 7))
        p.addCurve(to: CGPoint(x: w, y: h), control1: at(20, 23), control2: CGPoint(x: w - 10 * k, y: h - 2 * k))
        p.addLine(to: CGPoint(x: c, y: h)); p.addQuadCurve(to: CGPoint(x: 0, y: h - c), control: CGPoint(x: 0, y: h))
        p.addLine(to: CGPoint(x: 0, y: c)); p.addQuadCurve(to: CGPoint(x: c, y: 0), control: .zero)
        p.closeSubpath()
        return p
    }
    /// One stroke of a felt pen, a little askew.
    private static func pen(_ top: CGFloat, _ bottom: CGFloat, _ a: CGFloat, _ b: CGFloat, _ seed: Int) -> CGPath {
        let p = CGMutablePath(), lean = min(1.5, (bottom - top) / 8)
        p.move(to: CGPoint(x: a, y: top + lean)); p.addLine(to: CGPoint(x: b, y: top - lean))
        for y in stride(from: top, to: bottom, by: 2) { p.addLine(to: CGPoint(x: b + 4 * any(Int(y) + seed), y: y)) }
        p.addLine(to: CGPoint(x: b, y: bottom - lean)); p.addLine(to: CGPoint(x: a, y: bottom + lean))
        for y in stride(from: bottom, to: top, by: -2) { p.addLine(to: CGPoint(x: a - 3 * any(Int(y) + seed + 9), y: y)) }
        p.closeSubpath()
        return p
    }
    private static func strokes(_ w: CGFloat, _ h: CGFloat) -> (CGPath, CGPath) {
        let e = min(2, h / 10)
        return (pen(e, h * 0.6, 4, w - min(16, w / 8), 1), pen(h * 0.44, h - e, min(8, w / 12), w - 5, 20))
    }
    private static func squares(_ w: CGFloat, _ h: CGFloat) -> CGPath {
        let p = CGMutablePath(), s = max(2, min(5, (h / 6).rounded())), long = min(s * 7, w * 0.35), b = ((w - long) / s).rounded(.down) * s
        p.addRect(CGRect(x: 0, y: 0, width: b, height: h))
        for i in 0..<Int((w - b) / s) { for j in 0...Int(h / s) where any(i * 13 + j * 7 + 2) > CGFloat(i) * s / (w - b) { p.addRect(CGRect(x: b + CGFloat(i) * s, y: CGFloat(j) * s, width: s, height: min(s, h - CGFloat(j) * s))) } }
        return p
    }
    private static func stub(_ w: CGFloat, _ h: CGFloat) -> CGPath {
        let p = CGMutablePath(), c = min(4, h / 6), hole = min(5, h / 5)
        p.addLines(between: [CGPoint(x: c, y: 0), CGPoint(x: w - c, y: 0), CGPoint(x: w, y: c)])
        p.addArc(center: CGPoint(x: w, y: h / 2), radius: hole, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
        p.addLine(to: CGPoint(x: w, y: h - c)); p.addLine(to: CGPoint(x: w - c, y: h)); p.addLine(to: CGPoint(x: c, y: h)); p.addLine(to: CGPoint(x: 0, y: h - c))
        p.addArc(center: CGPoint(x: 0, y: h / 2), radius: hole, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
        p.addLine(to: CGPoint(x: 0, y: c)); p.closeSubpath()
        return p
    }
    private static func round(_ r: CGRect, _ c: CGFloat) -> CGPath { let c = max(0, min(c, r.width / 2, r.height / 2)); return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil) }

    /// The outline a style gives to plain rows, such as the sidebar's; nil for a rounded box.
    static func outline(_ s: SelectStyle, _ r: CGRect) -> CGPath? {
        let w = r.width, h = r.height, p: CGPath
        switch s {
        case .torn: return torn(r)
        case .brushed: return brushed(r)
        case .ember: p = tongues(h, end: w - min(16, w / 5), long: min(16, w / 5), 5, one: 7)
        case .flames: p = crest(w, h, base: min(7, h * 0.25), high: min(6, h * 0.22), 3)
        case .burnt: p = charred(w, h)
        case .wave: p = breaking(w, h)
        case .marker: let (a, b) = strokes(w, h); p = a.union(b)
        case .pixels: p = squares(w, h)
        case .ticket: p = stub(w, h)
        default: return nil
        }
        var move = CGAffineTransform(translationX: r.minX, y: r.minY)
        return p.copy(using: &move)
    }

    /// Drawn once for each size and set of colors: a long list shows the same row many times.
    private static let drawn: NSCache<NSString, CGImage> = { let c = NSCache<NSString, CGImage>(); c.countLimit = 80; return c }()
    private static func picture(_ l: Look, _ size: CGSize, _ scale: CGFloat) -> CGImage? {
        let key = "\(l.style) \(size.width) \(size.height) \(scale) \(l.ends) \(l.style.details.indices.map(l.detail)) \(l.lights)" as NSString
        if let i = drawn.object(forKey: key) { return i }
        let wide = Int((size.width * scale).rounded(.up)), high = Int((size.height * scale).rounded(.up))
        guard wide > 0, high > 0, wide < 20_000, high < 20_000, let g = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // From here on y runs down from the top.
        g.translateBy(x: 0, y: CGFloat(high)); g.scaleBy(x: CGFloat(wide) / size.width, y: -CGFloat(high) / size.height)
        paint(g, l, size.width, size.height)
        guard let i = g.makeImage() else { return nil }
        drawn.setObject(i, forKey: key)
        return i
    }
    private static func paint(_ g: CGContext, _ l: Look, _ w: CGFloat, _ h: CGFloat) {
        let box = CGRect(x: 0, y: 0, width: w, height: h), ends = l.ends, k = min(1, h / 26)
        func ink(_ hex: String, _ a: CGFloat = 1) -> CGColor { NSColor(hex: hex).withAlphaComponent(a).cgColor }
        func fill(_ p: CGPath, _ c: CGColor) { g.setFillColor(c); g.addPath(p); g.fillPath() }
        func blend(_ c: [CGColor], _ a: CGPoint, _ b: CGPoint) { if let s = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: (c.count == 1 ? c + c : c) as CFArray, locations: nil) { g.drawLinearGradient(s, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) } }
        func across(_ p: CGPath, to e: CGFloat) { g.saveGState(); g.addPath(p); g.clip(); blend(ends.map { ink($0) }, .zero, CGPoint(x: e, y: 0)); g.restoreGState() }
        func line(_ p: CGPath, _ c: CGColor, _ thick: CGFloat) { g.setStrokeColor(c); g.setLineWidth(thick); g.addPath(p); g.strokePath() }
        g.setLineJoin(.round)
        let last = ends[ends.count - 1]
        switch l.style {
        case .ember:
            let long = min(26 * k, w * 0.2), e = w - long, sparks = l.detail(0)
            fill(tongues(h, end: e - 4 * k, long: long, 5, one: 8), ink(sparks))
            fill(tongues(h, end: e - 7 * k, long: long * 0.7, 17, one: 6.5), ink(last))
            across(tongues(h, end: e - 11 * k, long: long * 0.45, 31, one: 8), to: e)
            for i in 0..<max(4, Int(h / 5)) {
                let s = (0.6 + 0.7 * any(i + 8)) * k
                fill(CGPath(ellipseIn: CGRect(x: w - 2 - long * 0.4 * any(i + 2) - s, y: 2 + (h - 4) * any(i + 60) - s, width: 2 * s, height: 2 * s), transform: nil), ink(i % 2 == 0 ? last : ends[ends.count / 2]))
            }
        case .flames:
            let top = min(8, h * 0.27)
            fill(crest(w, h, base: top, high: top, 3), ink(l.detail(1)))
            fill(crest(w, h, base: top * 1.06, high: top * 0.68, 21), ink(l.detail(0)))
            g.addPath(crest(w, h, base: top * 1.12, high: top * 0.44, 44)); g.clip()
            blend(ends.reversed().map { ink($0) }, CGPoint(x: 0, y: top * 0.8), CGPoint(x: 0, y: h))
        case .burnt:
            let p = charred(w, h)
            across(p, to: w)
            g.saveGState(); g.addPath(p); g.clip()
            for (thick, a) in [(11.0, 0.14), (7, 0.32), (4, 0.95)] { line(p, ink(l.detail(1), a), thick * k) }
            g.restoreGState()
            for (thick, a) in [(4.0, 0.15), (2.4, 0.3), (1.1, 1)] { line(p, ink(l.detail(0), a), thick * k) }
        case .aurora:
            g.addPath(round(box, 6)); g.clip()
            g.setFillColor(ink(l.detail(0))); g.fill(box)
            let strong = CGFloat(l.lights)
            for x in stride(from: 0.0, to: w, by: 2) {
                let v = (sin(x / 37) + sin(x / 61 + 2)) / 4 + 0.5, low = h * (0.72 + 0.28 * v), high = h * 0.5 * (1 - v) * any(Int(x))
                // From one light to the next and back again, so that a wide row has several curtains.
                let z = (1 - cos(Double(x) / 105)) / 2 * Double(max(1, ends.count - 1)), n = min(Int(z), max(0, ends.count - 2))
                let c = ends.count == 1 ? last : Hue.mix(ends[n + 1], ends[n], z - Double(n))
                g.saveGState(); g.clip(to: CGRect(x: x, y: high, width: 2, height: low - high))
                blend([ink(c, 0), ink(c, strong * (0.45 + 0.55 * v))], CGPoint(x: 0, y: high), CGPoint(x: 0, y: low))
                g.restoreGState()
            }
        case .wave:
            let p = breaking(w, h), foam = l.detail(0), m = min(1, h / 30)
            across(p, to: w)
            g.saveGState(); g.addPath(p); g.clip()
            let low = CGMutablePath(); low.move(to: CGPoint(x: 0, y: h))
            for x in stride(from: 0, through: w + 3, by: 3) { low.addLine(to: CGPoint(x: x, y: h - (3.6 + 2 * sin(x / 17)) * k)) }
            low.addLine(to: CGPoint(x: w + 3, y: h)); low.closeSubpath()
            fill(low, ink(foam, 0.42)); g.restoreGState()
            for (x, y, s) in [(6.0, 12.0, 2.0), (9, 9.5, 1.7), (3, 16.5, 1.4), (13, 8.2, 1.5), (17, 9.2, 1.3), (2, 21, 0.9)] { fill(CGPath(ellipseIn: CGRect(x: w - (x + s) * m, y: (y - s) * m, width: 2 * s * m, height: 2 * s * m), transform: nil), ink(foam)) }
        case .marker:
            let (a, b) = strokes(w, h)
            across(a, to: w); across(b, to: w)
            g.saveGState(); g.addPath(a); g.clip(); fill(b, ink(l.detail(0), 0.35)); g.restoreGState()
        case .stitched:
            let c = min(7, h / 4), p = round(box, c), thread = round(box.insetBy(dx: 3.5 * k, dy: 3.5 * k), c - 2)
            across(p, to: w)
            g.saveGState(); g.addPath(p); g.clip()
            let weave = CGMutablePath()
            for x in stride(from: -h, to: w, by: 4) { weave.move(to: CGPoint(x: x, y: h)); weave.addLine(to: CGPoint(x: x + h, y: 0)) }
            line(weave, ink("000000", 0.07), 1); g.restoreGState()
            g.setLineCap(.round); g.setLineDash(phase: 0, lengths: [6 * k, 3.5 * k])
            g.saveGState(); g.translateBy(x: 0, y: k); line(thread, ink("000000", 0.3), 1.6 * k); g.restoreGState()
            line(thread, ink(l.detail(0)), 1.6 * k)
        case .neon:
            let p = round(box.insetBy(dx: 4 * k, dy: 4 * k), 9 * k)
            fill(p, ink(ends[0], 0.13))
            for (thick, a) in [(8.0, 0.12), (5, 0.25), (2.4, 1)] {
                g.saveGState(); g.addPath(p); g.setLineWidth(thick * k); g.replacePathWithStrokedPath(); g.clip()
                blend(ends.map { ink($0, a) }, .zero, CGPoint(x: w, y: 0)); g.restoreGState()
            }
            line(p, ink("ffffff", l.dark ? 0.8 : 0.5), 0.7 * k)
        case .pixels:
            g.setShouldAntialias(false); across(squares(w, h), to: w)
        case .ticket:
            across(stub(w, h), to: w)
            guard w > 90, h < 60 else { return } // no room beside a file's name
            let c = ink(l.detail(0))
            for y in stride(from: 3.0, to: h - 1, by: 4.5) { fill(CGPath(ellipseIn: CGRect(x: w - 25 * k, y: y - 1, width: 2 * k, height: 2 * k), transform: nil), c) }
            for i in 0..<4 { fill(CGPath(rect: CGRect(x: w - (18 - CGFloat(i) * 2.7) * k, y: h * 0.24, width: (1 + any(i)) * k, height: h * 0.52), transform: nil), c) }
        default: break
        }
    }
}
/// The background of a file in SwiftUI's lists: marked, lit under the pointer, or clear.
struct MarkFill: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let on: Bool, over: Bool
    var radius: CGFloat = 5
    var body: some View {
        if on {
            let key = look.look // read here, so the canvas is drawn again for new colors
            Canvas { c, size in _ = key; c.withCGContext { Mark.draw($0, CGRect(origin: .zero, size: size), radius: radius, flipped: true) } }.id("\(Theme.nsAccent)\(Theme.dark)\(key.hashValue)")
        } else { RoundedRectangle(cornerRadius: radius).fill(over ? Theme.hover : .clear) }
    }
}
/// The background of a row in the sidebar; it shares the outline of the theme's selection.
struct SideFill: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let on: Bool, over: Bool
    private struct Edge: Shape { let style: SelectStyle; func path(in r: CGRect) -> Path { Mark.outline(style, r).map { Path($0) } ?? Path(roundedRect: r, cornerRadius: 5) } }
    var body: some View {
        if on, let l = look.look { Edge(style: l.style).fill(Region.side.chosen) }
        else { RoundedRectangle(cornerRadius: 5).fill(on ? Theme.content.opacity(0.85) : over ? Region.side.hover : .clear) }
    }
}
/// The colored glyph of a file, glowing in the themes that do.
struct KindIcon: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let kind: FileKind, size: CGFloat
    var on = false
    init(_ k: FileKind, size: CGFloat, on: Bool = false) { kind = k; self.size = size; self.on = on }
    var body: some View {
        let glow = look.look?.glow == true && !on
        Image(nsImage: Theme.icon(kind, size: size, on: on)).shadow(color: glow ? Color(nsColor: Theme.tint(kind)).opacity(0.9) : .clear, radius: glow ? 4 : 0)
    }
}

struct SidePaint: View {
    let look: Look
    var body: some View { LinearGradient(colors: look.side.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom) }
}
struct SideTexture: View {
    let look: Look
    var body: some View {
        Canvas { c, s in
            switch look.sidePattern {
            case .none: break
            case .dots:
                var p = Path()
                for y in stride(from: 4.0, to: s.height, by: 8) { for x in stride(from: 4.0, to: s.width, by: 8) { p.addEllipse(in: CGRect(x: x - 1.3, y: y - 1.3, width: 2.6, height: 2.6)) } }
                c.fill(p, with: .color(Color(hex: look.accent).opacity(0.24)))
            case .frost:
                // Fine strokes that run in from the right edge and fade.
                for n in 0..<Int(s.height / 2) {
                    let a = (n &* 7919 &+ (n &* n) &* 31) % 97, w = 14 + Double(a) * 0.95
                    guard a % 3 != 0 else { continue }
                    let r = CGRect(x: s.width - w, y: Double(n) * 2, width: w, height: a % 5 == 0 ? 1.6 : 0.8)
                    c.fill(Path(r), with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.42)]), startPoint: CGPoint(x: r.minX, y: 0), endPoint: CGPoint(x: r.maxX, y: 0)))
                }
            case .streaks:
                for x in stride(from: 0.0, to: s.width, by: 29) {
                    c.fill(Path(CGRect(x: x, y: 0, width: 3, height: s.height)), with: .color(.white.opacity(0.05)))
                    c.fill(Path(CGRect(x: x + 11, y: 0, width: 2, height: s.height)), with: .color(.black.opacity(0.10)))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct PageTexture: View {
    let look: Look
    var body: some View {
        Canvas { c, s in
            let ink = Color(hex: look.text)
            switch look.pagePattern {
            case .none: break
            case .grid:
                var p = Path()
                for x in stride(from: 21.5, to: s.width, by: 22) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: s.height)) }
                for y in stride(from: 21.5, to: s.height, by: 22) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: s.width, y: y)) }
                c.stroke(p, with: .color(ink.opacity(0.08)), lineWidth: 1)
            case .seeds:
                var p = Path(), n = 0
                for y in stride(from: 9.0, to: s.height, by: 13) {
                    for x in stride(from: n % 2 == 0 ? 8.0 : 25, to: s.width, by: 34) {
                        let shift = Double((Int(x) * 7 + n * 13) % 9) - 4
                        p.addEllipse(in: CGRect(x: x + shift, y: y + shift / 3, width: 2.0, height: 2.6))
                    }
                    n += 1
                }
                c.fill(p, with: .color(ink.opacity(0.15)))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
