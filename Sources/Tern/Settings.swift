import AppKit
import SwiftUI

enum ThemeMode: String, Codable, CaseIterable { case light = "Light", dark = "Dark", system = "System" }
enum DarkStyle: String, Codable, CaseIterable { case dark = "Dark", gray = "Dark gray" }
enum Backdrop: String, Codable, CaseIterable { case acrylic = "Acrylic", solid = "Solid", tint = "Accent tint", image = "Picture" }

enum ViewMode: String, Codable, CaseIterable {
    case details = "Details", list = "List", icons = "Icons", columns = "Columns", photos = "Photos"
    var symbol: String {
        switch self {
        case .details: return "list.bullet"
        case .list: return "list.dash"
        case .icons: return "square.grid.2x2"
        case .columns: return "rectangle.split.3x1"
        case .photos: return "rectangle.3.group"
        }
    }
}
enum SortKey: String, Codable, CaseIterable { case name = "Name", modified = "Date modified", created = "Date created", size = "Size", type = "Type" }
enum GroupKey: String, Codable, CaseIterable { case none = "None", type = "Type", modified = "Date modified", size = "Size", letter = "First letter" }

extension ViewMode {
    /// The views that suit the short list of recently opened files on Home.
    static let forRecents: [ViewMode] = [.details, .list, .icons]
}

struct ViewPrefs: Codable, Equatable {
    var mode: ViewMode = .details
    var sort: SortKey = .name
    var ascending = true
    var group: GroupKey = .none
    var iconSize: Double = 96
    var columns: [SortKey] = [.name, .modified, .size, .type]
}

struct Accent { let name: String; let light: String; let dark: String }
let accents: [Accent] = [
    Accent(name: "Ember orange", light: "c2420b", dark: "fb923d"),
    Accent(name: "Blue", light: "0f72c5", dark: "1b85e3"),
    Accent(name: "Indigo", light: "5c5fc5", dark: "7178e3"),
    Accent(name: "Purple", light: "8f4fc7", dark: "a364dd"),
    Accent(name: "Pink", light: "c8267f", dark: "e24094"),
    Accent(name: "Red", light: "be2c30", dark: "e74a4b"),
    Accent(name: "Amber", light: "9a6206", dark: "c47d0f"),
]

enum ToolItem: String, Codable, CaseIterable {
    case cut, copy, paste, rename, trash, newFolder, sort, view, details, split
    var title: String {
        switch self {
        case .cut: return "Cut"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .rename: return "Rename"
        case .trash: return "Move to Trash"
        case .newFolder: return "New folder"
        case .sort: return "Sort and group"
        case .view: return "View"
        case .details: return "Details pane"
        case .split: return "Split view"
        }
    }
    var symbol: String {
        switch self {
        case .cut: return "scissors"
        case .copy: return "doc.on.doc"
        case .paste: return "clipboard"
        case .rename: return "pencil"
        case .trash: return "trash"
        case .newFolder: return "folder.badge.plus"
        case .sort: return "arrow.up.arrow.down"
        case .view: return "list.bullet"
        case .details: return "sidebar.right"
        case .split: return "rectangle.split.2x1"
        }
    }
}
enum SideSection: String, Codable, CaseIterable {
    case home = "Home", favorites = "Favorites", computer = "This Mac", network = "Network", tabs = "Tabs"
}

struct Workspace: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var tabs: [[String]]
}

struct SettingsData: Codable, Equatable {
    var theme: ThemeMode = .system
    var darkStyle: DarkStyle = .dark
    var accent = 0
    var backdrop: Backdrop = .acrylic
    var backgroundImage: String?
    var showHidden = false
    var showExtensions = true
    var restoreTabs = true
    var confirmTrash = false
    var singleClick = false
    var showSidebar = true
    var showDetails = true
    var tools: [ToolItem] = ToolItem.allCases
    var hiddenTools: Set<ToolItem> = [.paste, .newFolder]
    var sections: [SideSection] = SideSection.allCases
    var hiddenSections: Set<SideSection> = []
    var favorites: [String] = SettingsData.standardFavorites
    var shelf: [String] = []
    var lastTabs: [[String]] = []
    var lastTab: Int?
    /// Names, icons and colors given to favorites, by the folder's path.
    var favoriteLooks: [String: FavoriteLook]?
    var workspaces: [Workspace] = []
    var recents: [String] = []
    var shortcuts: [String: String] = [:]
    /// Nil until changed. Anything added here after the first release must be optional, or older settings files can no longer be read.
    var menuActions: [MenuAction]?
    var recentView: ViewMode?
    var recentsHidden: Bool?
    /// Whether names are underlined under the pointer when one click opens them; nil is yes.
    var underlineNames: Bool?
    /// Seconds the pointer rests on an item before that selects it, when one click opens; nil is the standard.
    var selectDelay: Double?
    /// The color theme in use, by its id; nil is Light, Dark or System.
    var look: String?
    /// The themes the person has changed, under the ids of the originals.
    var looks: [Look]?
    /// Only in older settings: an accent color picked in place of the theme's own.
    var lookAccent: Int?
    /// The window background while a color theme is in use; nil is the theme's own colors.
    var lookBackdrop: Backdrop?
    /// What was last chosen in the command palette, the newest first.
    var usedCommands: [String]?
    /// Whether Tern looks for a new version once a day when it starts; nil is yes.
    var autoUpdate: Bool?
    /// When GitHub last answered, and the newer version it named, if any.
    var updateChecked: Date?
    var updateFound: String?
    /// The version already asked about, as each is offered once.
    var updateAsked: String?
    /// Apps picked by hand to open a kind of file, the latest first, by macOS's name for the kind.
    var openWith: [String: [String]]?

    static var standardFavorites: [String] {
        ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"].map { Paths.join(Paths.home, $0) }
    }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    @Published var data: SettingsData {
        willSet { let l = Looks.find(newValue); if l != look { look = l } } // before the views hear of the change
        didSet { if data != oldValue { scheduleSave(); followClock() } }
    }
    /// The color theme on screen, or nil with Light, Dark and System.
    private(set) var look: Look?
    private var clock: Timer?
    /// Skylight changes with the time of day.
    private func followClock() {
        guard data.look == Looks.skylight else { clock?.invalidate(); clock = nil; return }
        guard clock == nil else { return }
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.checkClock() }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }
    func checkClock() { if Looks.find(data) != look { data = data } }
    var backdrop: Backdrop {
        get { data.look == nil ? data.backdrop : data.lookBackdrop ?? .solid }
        set { if data.look == nil { data.backdrop = newValue } else { data.lookBackdrop = newValue } }
    }
    private var folders: [String: ViewPrefs] = [:]
    private var pending: DispatchWorkItem?
    private let dir: String

    private init() {
        // TERN_DATA points the tests at a folder of their own, so they never touch the person's settings.
        let dir = ProcessInfo.processInfo.environment["TERN_DATA"] ?? Paths.join(Paths.home, "Library/Application Support/Tern")
        self.dir = dir
        let read = { (name: String) -> Data? in FileManager.default.contents(atPath: Paths.join(dir, name)) }
        data = read("settings.json").flatMap { try? JSONDecoder().decode(SettingsData.self, from: $0) } ?? SettingsData()
        folders = read("folders.json").flatMap { try? JSONDecoder().decode([String: ViewPrefs].self, from: $0) } ?? [:]
        data.menuActions = data.menuActions?.map(\.renewed)
        // Buttons and sections added by a newer version join the end of a saved layout.
        data.tools += ToolItem.allCases.filter { !data.tools.contains($0) }
        data.sections += SideSection.allCases.filter { !data.sections.contains($0) }
        // Another name, so that nothing is lost of the themes that share one.
        if Looks.merge(&data) { try? FileManager.default.copyItem(atPath: Paths.join(dir, "settings.json"), toPath: Paths.join(dir, "settings-with-copied-themes.json")); scheduleSave() }
        look = Looks.find(data)
        followClock()
    }
    /// A changed Light or Dark fixes the window's appearance, so the Mac's own has to be watched.
    private var system: NSKeyValueObservation?
    func followSystem() { system = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { self?.checkClock() } }; checkClock() }

    /// Made once, so the standard entries keep their ids while they are being edited.
    private lazy var standardActions = MenuAction.standard
    var menuActions: [MenuAction] { data.menuActions ?? standardActions }

    /// How Home shows the recently opened files.
    var recentView: ViewMode {
        get { data.recentView ?? .list }
        set { data.recentView = newValue; data.recentsHidden = nil }
    }

    func prefs(for path: String) -> ViewPrefs {
        if let p = folders[path] { return p }
        var p = ViewPrefs()
        if path == Paths.join(Paths.home, "Pictures") { p.mode = .icons }
        if path == Paths.join(Paths.home, "Downloads") { p.sort = .modified; p.ascending = false }
        return p
    }
    func remember(_ p: ViewPrefs, for path: String) {
        guard folders[path] != p else { return }
        folders[path] = p
        scheduleSave()
    }
    func addRecent(_ path: String) {
        var r = data.recents.filter { $0 != path }
        r.insert(path, at: 0)
        data.recents = Array(r.prefix(40)) // Home shows the first 12 that are still there
    }

    /// Adds the folders to the favorites, or takes them off. The folders themselves stay as they are.
    func favorite(_ paths: [String], _ on: Bool) {
        if on { data.favorites += paths.filter { !data.favorites.contains($0) } } else {
            data.favorites.removeAll { paths.contains($0) }
            for p in paths { setFavoriteLook(FavoriteLook(), for: p) }
        }
    }
    func favoriteName(_ path: String) -> String { data.favoriteLooks?[path]?.name ?? Paths.name(path) }
    func setFavoriteLook(_ l: FavoriteLook, for path: String) {
        var all = data.favoriteLooks ?? [:]
        all[path] = l == FavoriteLook() ? nil : l
        data.favoriteLooks = all.isEmpty ? nil : all
    }
    /// The buttons and sections as they come. The favorites are the person's own list, not layout, and stay.
    func resetLayout() {
        let d = SettingsData()
        data.tools = d.tools; data.hiddenTools = d.hiddenTools
        data.sections = d.sections; data.hiddenSections = d.hiddenSections
    }

    private func scheduleSave() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.save() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    func save() {
        pending?.cancel()
        pending = nil
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(data).write(to: URL(fileURLWithPath: Paths.join(dir, "settings.json")), options: .atomic)
        try? e.encode(folders).write(to: URL(fileURLWithPath: Paths.join(dir, "folders.json")), options: .atomic)
    }
}

extension NSColor {
    convenience init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

/// Every colour the app draws with, measured from the original's pictures where they show it.
enum Theme {
    static var look: Look? { Settings.shared.look }
    static var dark: Bool {
        if let look { return look.dark }
        switch Settings.shared.data.theme {
        case .light: return false
        case .dark: return true
        case .system: return NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        }
    }
    private static var gray: Bool { Settings.shared.data.darkStyle == .gray }
    static func pick(_ light: String, _ dark: String, gray grayHex: String? = nil) -> NSColor {
        NSColor(hex: Theme.dark ? (gray ? (grayHex ?? dark) : dark) : light)
    }

    static var nsAccent: NSColor {
        if let look { return NSColor(hex: look.accent) }
        let a = accents[min(max(Settings.shared.data.accent, 0), accents.count - 1)]
        return NSColor(hex: dark ? a.dark : a.light)
    }
    static var nsContent: NSColor { look.map { NSColor(hex: $0.page) } ?? pick("f4f4f6", "1c1c1e", gray: "2b2b2d") }
    static var nsText: NSColor { look.map { NSColor(hex: $0.text) } ?? pick("1b1b1d", "f2f2f3") }
    static var nsSecondary: NSColor { look.map { NSColor(hex: $0.faint) } ?? pick("65656a", "a5a5ab") }
    static var nsSelection: NSColor { nsAccent.withAlphaComponent(dark ? 0.24 : 0.13) }
    static var nsHover: NSColor { (dark ? NSColor.white : .black).withAlphaComponent(look == nil ? 0.05 : 0.07) }
    static var nsLine: NSColor { (dark ? NSColor.white : .black).withAlphaComponent(look == nil ? 0.09 : 0.13) }
    /// The text of a selected file, where the theme covers the row with a color.
    static var nsOnMark: NSColor? { look.flatMap { $0.fill.isEmpty ? nil : NSColor(hex: $0.onFill) } }

    static var accent: Color { Color(nsColor: nsAccent) }
    static var content: Color { Color(nsColor: nsContent) }
    static var text: Color { Color(nsColor: nsText) }
    static var secondary: Color { Color(nsColor: nsSecondary) }
    static var selection: Color { Color(nsColor: nsSelection) }
    static var hover: Color { Color(nsColor: nsHover) }
    static var line: Color { Color(nsColor: nsLine) }
    static var onMark: Color? { nsOnMark.map { Color(nsColor: $0) } }
    static var chrome: Color { Color(nsColor: pick("e3dfe6", "2a2826", gray: "3a3a3c")) }
    static var card: Color { Color(nsColor: look.map { NSColor(hex: $0.card) } ?? pick("fdfdfd", "2c2b2a", gray: "3a3a3c")) }
    static var raised: Color { Color(nsColor: pick("f7f6f8", "3a3836", gray: "4a4a4c")) }
    static var field: Color { Color(nsColor: nsHover) }

    static func tint(_ k: FileKind) -> NSColor {
        if let look { return NSColor(hex: look.tint(k)) }
        switch k {
        case .folder: return NSColor(hex: "ecb946")
        case .image: return NSColor(hex: "af6ba7")
        case .video: return NSColor(hex: "c3526d")
        case .audio: return NSColor(hex: "2a9586")
        case .pdf: return NSColor(hex: "c9463d")
        case .document: return NSColor(hex: "5583cc")
        case .sheet: return NSColor(hex: "44944c")
        case .slides: return NSColor(hex: "d07a35")
        case .markdown: return NSColor(hex: "3c94a7")
        case .code: return NSColor(hex: "64809b")
        case .archive: return NSColor(hex: "b98336")
        case .text, .other, .app: return NSColor(hex: "8a8d94")
        }
    }
    static func symbol(_ k: FileKind) -> String {
        switch k {
        case .folder: return "folder.fill"
        case .image: return "photo.fill"
        case .video: return "play.rectangle.fill"
        case .audio: return "music.note"
        case .pdf: return "doc.richtext.fill"
        case .document: return "doc.text.fill"
        case .sheet: return "tablecells.fill"
        case .slides: return "chart.bar.doc.horizontal.fill"
        case .markdown: return "doc.plaintext.fill"
        case .code: return "curlybraces.square.fill"
        case .archive: return "archivebox.fill"
        case .text: return "doc.text"
        case .app: return "app.fill"
        case .other: return "doc"
        }
    }
    private static var icons: [String: NSImage] = [:]
    /// The small coloured glyph for a kind of file (main thread only).
    /// On a selected row that the theme fills with a color, it takes the color of the text.
    static func icon(_ k: FileKind, size: CGFloat, on: Bool = false, in region: Region = .page) -> NSImage {
        let color = (on ? nsOnMark : nil) ?? (region != .page && Settings.shared.data.look != nil ? NSColor(region.text) : tint(k))
        let key = "\(k.rawValue)\(size)\(look == nil ? "" : "\(color)")"
        if let i = icons[key] { return i }
        if icons.count > 400 { icons = [:] } // colors being tried out by hand leave many behind
        let conf = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        let shape = NSImage(systemSymbolName: symbol(k), accessibilityDescription: k.rawValue)?.withSymbolConfiguration(conf) ?? NSImage()
        // Coloured over its own shape, which keeps the cut-out details of the symbol.
        let i = NSImage(size: shape.size, flipped: false) { r in
            shape.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
        i.accessibilityDescription = k.rawValue
        icons[key] = i
        return i
    }
}
