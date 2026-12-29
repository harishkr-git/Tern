import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A flat icon button that lights up under the pointer, like the original's.
struct IconButton: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let symbol: String
    let help: String
    var on = false
    var disabled = false
    var size: CGFloat = 13
    /// Each step turns the symbol round once.
    var turns = 0
    let action: () -> Void
    @State private var over = false
    @Environment(\.region) private var region
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).foregroundStyle(on ? region.accent : region.text)
                .rotationEffect(.degrees(still ? 0 : Double(turns) * 360)).animation(.easeInOut(duration: 0.5), value: turns)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 5).fill(on ? region.lit : over && !disabled ? region.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(Clickable()).opacity(disabled ? 0.35 : 1).disabled(disabled).help(help).accessibilityLabel(help)
        .onHover { over = $0 }
    }
}
struct MenuIcon<Content: View>: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let symbol: String
    let help: String
    @ViewBuilder let content: () -> Content
    @Environment(\.region) private var region
    var body: some View {
        Menu(content: content) { Image(systemName: symbol).font(.system(size: 13)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(region.text).foregroundStyle(region.text)
            .frame(width: 28, height: 28).modifier(Clickable()).help(help).accessibilityLabel(help)
    }
}

struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct WindowBackdrop: View {
    @ObservedObject var settings = Settings.shared
    var body: some View {
        ZStack {
            switch settings.backdrop {
            case .acrylic: Blur(); chrome.opacity(settings.data.look == nil ? 0.55 : 0.8)
            case .solid: chrome
            case .tint: chrome; LinearGradient(colors: [Theme.accent.opacity(0.32), Theme.accent.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .image:
                chrome
                if let i = Backgrounds.image(settings.data.backgroundImage ?? Backgrounds.standard) ?? Backgrounds.image(Backgrounds.standard) {
                    GeometryReader { g in Image(nsImage: i).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped() }
                    chrome.opacity(settings.data.look == nil ? 0.45 : 0.7)
                }
            }
        }.ignoresSafeArea()
    }
    @ViewBuilder private var chrome: some View { if let l = settings.look { SidePaint(look: l) } else { Theme.chrome } }
}
enum Backgrounds {
    private static var last: (String, NSImage)?
    static func image(_ p: String) -> NSImage? {
        if let last, last.0 == p { return last.1 }
        guard let i = NSImage(contentsOfFile: file(p)) else { return nil }
        last = (p, i)
        return i
    }
    /// Pictures inside the app are saved by name, so the app can be moved.
    private static let mark = "tern:"
    static let standard = mark + "Heather slope"
    private static let folder = Bundle.main.resourceURL?.appendingPathComponent("Wallpapers").path ?? ""
    static let builtIn: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".jpg") }.sorted().map { mark + $0.dropLast(4) }
    static func isBuiltIn(_ p: String) -> Bool { p.hasPrefix(mark) }
    static func file(_ p: String) -> String { isBuiltIn(p) ? Paths.join(folder, p.dropFirst(mark.count) + ".jpg") : p }
    static func name(_ p: String) -> String { isBuiltIn(p) ? String(p.dropFirst(mark.count)) : Paths.name(p) }
    private static var tiles: [String: NSImage] = [:]
    static func small(_ p: String) -> NSImage? {
        if let i = tiles[p] { return i }
        guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: file(p)) as CFURL, nil),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 260, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let n = NSImage(cgImage: i, size: .zero)
        tiles[p] = n
        return n
    }
}

struct WindowView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var settings = Settings.shared
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            WindowBackdrop()
            VStack(spacing: 0) {
                TopBar(browser: browser, pane: browser.pane).modifier(InRegion(region: .top))
                    .background { if let t = settings.look?.top { Color(hex: t) } }
                HStack(spacing: 0) {
                    if settings.data.showSidebar { Sidebar(browser: browser, tab: browser.tab).modifier(InRegion(region: .side)).frame(width: 228)
                        .background { if let l = settings.look, l.sidePattern != .none { SideTexture(look: l) } } }
                    Group {
                        if browser.showSettings { SettingsView(browser: browser) } else { TabView1(browser: browser, tab: browser.tab) }
                    }
                    .background { if let l = settings.look, l.pagePattern != .none { PageTexture(look: l) } }
                    .background(Theme.content.opacity(settings.backdrop == .solid ? 1 : 0.94))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: settings.data.showSidebar ? 8 : 0))
                    .shadow(color: .black.opacity(0.10), radius: 3, x: -1)
                }
            }
        }
        // Over the window, not part of it: the window would grow with every row.
        .overlay(alignment: .bottomTrailing) { JobsPanel().padding(16) }
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .ignoresSafeArea()
        .sheet(item: $browser.sheet) { s in
            switch s {
            case .properties(let i): PropertiesSheet(items: i) { browser.sheet = nil }
            case .batchRename(let i): BatchRenameSheet(items: i) { browser.sheet = nil }
            case .connect: ConnectSheet { a in browser.sheet = nil; if let a { browser.connect(a) } }
            case .favorite(let p): FavoriteSheet(path: p) { browser.sheet = nil }
            case .defaultApp(let f, let t): DefaultAppSheet(file: f, type: t) { browser.sheet = nil }
            }
        }
        .alert("Tern", isPresented: Binding(get: { browser.message != nil }, set: { if !$0 { browser.message = nil } })) {
            Button("OK") { browser.message = nil }
        } message: { Text(browser.message ?? "") }
        .preferredColorScheme(settings.look != nil ? (Theme.dark ? .dark : .light) : settings.data.theme == .system ? nil : settings.data.theme == .dark ? .dark : .light)
    }
}

struct TopBar: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var browser: Browser
    @ObservedObject var pane: Pane
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 4) {
            Spacer().frame(width: 74) // the window's own three buttons sit here
            IconButton(symbol: "arrow.left", help: "Back  \(Cmd.back.hint)", disabled: !pane.canBack) { browser.perform(.back) }
            IconButton(symbol: "arrow.right", help: "Forward  \(Cmd.forward.hint)", disabled: !pane.canForward) { browser.perform(.forward) }
            IconButton(symbol: "arrow.clockwise", help: "Refresh  \(Cmd.refresh.hint)", turns: pane.refreshes) { browser.perform(.refresh) }
            IconButton(symbol: "pencil", help: "Edit layout", on: browser.editing) { browser.perform(.editLayout) }
            IconButton(symbol: "sidebar.left", help: "Sidebar  \(Cmd.toggleSidebar.hint)") { browser.perform(.toggleSidebar) }
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Region.top.secondary).font(.system(size: 12))
                TextField(pane.everywhere ? "Search this Mac" : "Search \(pane.title) (\(Cmd.find.hint))", text: $pane.search)
                    .textFieldStyle(.plain).font(.system(size: 13)).focused($focused)
                    .onExitCommand { if pane.search.isEmpty { focused = false } else { pane.search = "" } }
                    .accessibilityLabel("Search")
                if pane.searching { ProgressView().controlSize(.small).scaleEffect(0.7) }
                if pane.isSearch {
                    Button { pane.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Region.top.secondary) }.buttonStyle(.plain).modifier(Clickable()).help("Clear the search")
                }
                Menu {
                    Picker("Where", selection: $pane.everywhere) { Text("This folder").tag(false); Text("This Mac").tag(true) }.pickerStyle(.inline)
                    Section("Add a filter") {
                        ForEach([("Pictures", "type:image"), ("Documents", "type:document"), ("Folders", "type:folder"), ("Bigger than 10 MB", "size:>10mb"),
                                 ("Changed today", "date:today"), ("Changed this week", "date:week"), ("Text inside files", "content:")], id: \.1) { t, f in
                            Button(t) { pane.search += (pane.search.isEmpty || pane.search.hasSuffix(" ") ? "" : " ") + f; focused = true }
                        }
                    }
                } label: { Image(systemName: "line.3.horizontal.decrease").font(.system(size: 12)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Region.top.secondary).frame(width: 20).modifier(Clickable()).help("Where to search, and filters")
            }
            .padding(.horizontal, 10).frame(height: 28).frame(minWidth: 180, maxWidth: 350)
            .background(RoundedRectangle(cornerRadius: 6).fill(Region.top.field))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(focused ? Region.top.accent.opacity(0.7) : .clear, lineWidth: 1.5))
            Spacer(minLength: 12)
            Spacer().frame(width: 120)
        }
        .frame(height: 44).padding(.trailing, 8)
        .background(TitleStrip())
        .onChange(of: browser.focusSearch) { focused = true }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject var settings = Settings.shared
    @ObservedObject var volumes = Volumes.shared
    @State private var openShelf = false
    @AppStorage("computerOpen") private var computerOpen = true
    @AppStorage("networkOpen") private var networkOpen = true

    private var shown: [SideSection] { settings.data.sections.filter { !settings.data.hiddenSections.contains($0) } }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if browser.editing { arrange } else { ForEach(shown, id: \.self) { s in
                        section(s)
                        if s != shown.last { Region.side.line.frame(height: 1).padding(.vertical, 7).padding(.horizontal, 4) }
                    } }
                }.padding(.horizontal, 8).padding(.top, 4)
            }.scrollIndicators(.never)
            SideRow(symbol: "slider.horizontal.3", title: "Settings", selected: browser.showSettings) { browser.showSettings.toggle() }
                .overlay(alignment: .trailing) { UpdateDot().padding(.trailing, 10) }
                .padding(.horizontal, 8).padding(.vertical, 8)
        }
    }
    /// While the layout is edited the sections look as always, but a drag moves them and a click does nothing.
    private var arrange: some View {
        RearrangeStack(items: settings.data.sections.map(\.rawValue), gap: 15, fill: settings.look == nil ? Theme.card : Color(hex: settings.look!.side[0]), line: Region.side.line,
                       save: { settings.data.sections = $0.compactMap(SideSection.init) }) { id in
            if let s = SideSection(rawValue: id) {
                section(s).allowsHitTesting(false).accessibilityHidden(true)
                    .opacity(settings.data.hiddenSections.contains(s) ? 0.4 : 1)
                    .overlay(alignment: .topTrailing) { editTools(s) }
            }
        }
    }
    private func editTools(_ s: SideSection) -> some View {
        let hidden = settings.data.hiddenSections.contains(s)
        return HStack(spacing: 2) {
            IconButton(symbol: hidden ? "eye.slash" : "eye", help: hidden ? "Show \(s.rawValue)" : "Hide \(s.rawValue)", size: 11) {
                if hidden { settings.data.hiddenSections.remove(s) } else { settings.data.hiddenSections.insert(s) }
            }
            Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(Region.side.secondary).padding(.trailing, 6).help("Drag to move")
        }.background(RoundedRectangle(cornerRadius: 6).fill(settings.look == nil ? Theme.card : Color(hex: settings.look!.side[0])))
    }
    private func head(_ symbol: String, _ title: String, open: Binding<Bool>? = nil) -> some View {
        // Themes with colored headings go through them in the order of the sections.
        let n = ["Favorites": 0, "This Mac": 1, "Network": 2][title] ?? 3
        return HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).frame(width: 18)
            Text(title).font(.system(size: 13, weight: .semibold))
            if let open { Image(systemName: open.wrappedValue ? "chevron.down" : "chevron.right").font(.system(size: 9)).foregroundStyle(Region.side.secondary) }
            Spacer()
        }
        .foregroundStyle(settings.look.map { Color(hex: $0.head(n)) } ?? Theme.text)
        .padding(.leading, 8).frame(height: 28).contentShape(Rectangle())
        .onTapGesture { open?.wrappedValue.toggle() }
        .modifier(HandPointer(on: open != nil))
        .accessibilityElement(children: .combine).accessibilityAddTraits(open == nil ? .isHeader : .isButton)
    }

    @ViewBuilder private func section(_ s: SideSection) -> some View {
        switch s {
        case .home:
            SideRow(symbol: "house", title: "Home", tint: settings.data.look == nil ? Color(hex: "b97544") : nil, selected: browser.pane.isHome && !browser.showSettings) { browser.open(Pane.homePath) }
        case .favorites: favorites
        case .computer:
            VStack(alignment: .leading, spacing: 2) {
                head("desktopcomputer", "This Mac", open: $computerOpen)
                if computerOpen {
                    folder(Paths.home, "person", Paths.name(Paths.home))
                    folder("/Applications", "square.grid.3x3", "Applications")
                    ForEach(volumes.list.filter { $0.local && !$0.image }) { VolumeRow(v: $0, browser: browser) }
                    let images = volumes.list.filter(\.image)
                    if !images.isEmpty {
                        Text("Disk images").font(.system(size: 11)).foregroundStyle(Region.side.secondary).padding(.leading, 34).padding(.top, 6)
                        ForEach(images) { VolumeRow(v: $0, browser: browser) }
                    }
                }
            }
        case .network:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 0) {
                    head("globe", "Network", open: $networkOpen)
                    IconButton(symbol: "plus", help: "Connect to a server") { browser.perform(.connect) }
                }
                if networkOpen {
                    ForEach(volumes.list.filter { !$0.local }) { VolumeRow(v: $0, browser: browser) }
                }
            }
        case .tabs: tabs
        }
    }
    private func folder(_ path: String, _ symbol: String, _ title: String) -> some View {
        SideRow(symbol: symbol, title: title, selected: browser.pane.path == path && !browser.showSettings) { browser.open(path) }
            .modifier(FileDrop { Browser.drop($0, into: path) })
            .contextMenu { FavoriteMenu(path: path, browser: browser) }
    }

    private var favorites: some View {
        VStack(alignment: .leading, spacing: 2) {
            // A right click beside the favorites is about the list; one on a favorite is about that one.
            VStack(alignment: .leading, spacing: 2) {
            head("pin", "Favorites")
                .modifier(FileDrop { settings.favorite($0.filter(Paths.isDirectory), true) })
            Rearrange(items: settings.data.favorites, columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), gap: CGSize(width: 0, height: 4), across: { _ in 3 },
                      fill: settings.look == nil ? Theme.card : Color(hex: settings.look!.side[0]), save: { settings.data.favorites = $0 }) { p, lifted in
                if lifted { FavoriteTile(path: p, browser: browser) } else {
                    FavoriteTile(path: p, browser: browser).contextMenu { FavoriteMenu(path: p, browser: browser) }
                }
            }
            .modifier(FileDrop { settings.favorite($0.filter(Paths.isDirectory), true) })
            }.contentShape(Rectangle()).contextMenu { AddFavorite(browser: browser) }.zIndex(1) // a dragged one passes over the rows below
            SideRow(symbol: "trash", title: "Trash", selected: browser.pane.path == Paths.join(Paths.home, ".Trash")) { browser.open(Paths.join(Paths.home, ".Trash")) }
                .modifier(FileDrop { JobCenter.shared.trash($0) })
            SideRow(symbol: "tray", title: "Shelf", trailing: settings.data.shelf.isEmpty ? nil : "\(settings.data.shelf.count)", chevron: openShelf) { openShelf.toggle() }
                .modifier(FileDrop { browser.addToShelf($0); openShelf = true })
            if openShelf { shelf }
        }
    }
    private var shelf: some View {
        VStack(alignment: .leading, spacing: 1) {
            if settings.data.shelf.isEmpty { Text("Drop files here to collect them.").font(.system(size: 11.5)).foregroundStyle(Region.side.secondary).padding(.leading, 34).padding(.vertical, 4) }
            ForEach(settings.data.shelf, id: \.self) { p in
                HStack(spacing: 6) {
                    Image(nsImage: Theme.icon(Paths.isDirectory(p) ? .folder : Kinds.kind(ext: Paths.ext(p)), size: 11, in: .side)).frame(width: 14)
                    Text(Paths.name(p)).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button { settings.data.shelf.removeAll { $0 == p } } label: { Image(systemName: "xmark").font(.system(size: 8)) }.buttonStyle(.plain).modifier(Clickable()).help("Take off the shelf")
                }
                .padding(.leading, 34).padding(.trailing, 10).frame(height: 22).contentShape(Rectangle())
                // The button at the end keeps its own clicks.
                .overlay { RowMouse(files: { [p] }) { n, _ in if n == 2 { browser.open(Paths.parent(p)) } }.padding(.trailing, 28) }
            }
            if !settings.data.shelf.isEmpty {
                HStack(spacing: 10) {
                    Button("Copy here") { JobCenter.shared.transfer(settings.data.shelf, into: browser.pane.target, move: false) }.modifier(Clickable()).disabled(browser.pane.isHome)
                    Button("Move here") { JobCenter.shared.transfer(settings.data.shelf, into: browser.pane.target, move: true); settings.data.shelf = [] }.modifier(Clickable()).disabled(browser.pane.isHome)
                    Button("Clear") { settings.data.shelf = [] }.modifier(Clickable())
                }.buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(Region.side.accent).padding(.leading, 34).padding(.vertical, 4)
            }
        }
    }
    private var tabs: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                head("rectangle.stack", "Tabs")
                IconButton(symbol: "plus", help: "New tab  \(Cmd.newTab.hint)", size: 12) { browser.perform(.newTab) }
                IconButton(symbol: "square.on.square", help: "Duplicate tab", size: 11) { browser.addTab(browser.tab.paths) }
                Menu {
                    Button("Save These Tabs as a Workspace…") { browser.saveWorkspace() }
                    if !settings.data.workspaces.isEmpty {
                        Section("Workspaces") { ForEach(settings.data.workspaces) { w in Button(w.name) { browser.use(w) } } }
                        Menu("Delete Workspace") { ForEach(settings.data.workspaces) { w in Button(w.name) { settings.data.workspaces.removeAll { $0.id == w.id } } } }
                    }
                } label: { Image(systemName: "macwindow").font(.system(size: 11)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Region.side.text).frame(width: 28, height: 28).modifier(Clickable()).help("Workspaces")
            }
            ForEach(browser.tabs) { t in
                TabRow(tab: t, active: t.id == browser.current && !browser.showSettings, select: { browser.current = t.id }, close: { browser.close(t) })
                    .modifier(Movable(active: true, id: "tab:" + t.id.uuidString) { from in
                        if let f = browser.tabs.first(where: { "tab:" + $0.id.uuidString == from }) { browser.tabs.shift(f, before: t) { $0.id == $1.id } }
                    })
                    .contextMenu {
                        Button("Duplicate Tab") { browser.addTab(t.paths) }
                        Button("Close Other Tabs") { browser.tabs = [t]; browser.current = t.id }
                        Button("Close Tab") { browser.close(t) }
                    }
            }
        }
    }
}

struct SideRow: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let symbol: String
    let title: String
    var tint: Color?
    var trailing: String?
    var chevron: Bool?
    var selected = false
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(tint ?? Region.side.text).frame(width: 18)
                Text(title).font(.system(size: 13)).lineLimit(1)
                if let chevron { Image(systemName: chevron ? "chevron.down" : "chevron.right").font(.system(size: 9)).foregroundStyle(Region.side.secondary) }
                Spacer(minLength: 0)
                if let trailing { Text(trailing).font(.system(size: 11)).foregroundStyle(Region.side.secondary) }
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(SideFill(on: selected, over: over))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.modifier(HandPointer(on: true)) // the sidebar opens with one click in either mode
    }
}
struct FavoriteTile: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let path: String
    @ObservedObject var browser: Browser
    @State private var over = false
    static func symbol(_ path: String) -> String { Settings.shared.data.favoriteLooks?[path]?.symbol ?? standard(path).0 }
    static func standard(_ path: String) -> (String, String) {
        switch path {
        case Paths.join(Paths.home, "Desktop"): return ("display", "3c94a7")
        case Paths.join(Paths.home, "Downloads"): return ("arrow.down.circle", "44944c")
        case Paths.join(Paths.home, "Documents"): return ("doc.text", "5583cc")
        case Paths.join(Paths.home, "Pictures"): return ("photo", "af6ba7")
        case Paths.join(Paths.home, "Music"): return ("music.note", "2a9586")
        case Paths.join(Paths.home, "Movies"): return ("play.rectangle", "c3526d")
        default: return ("folder", "dba236")
        }
    }
    /// The glyph's color: in the sidebar a theme's text color, on Home the color of the kind of file.
    static func tint(_ path: String, in region: Region) -> Color {
        Settings.shared.data.favoriteLooks?[path]?.color.map { Color(hex: $0) } ?? standardTint(path, in: region)
    }
    static func standardTint(_ path: String, in region: Region) -> Color {
        let (symbol, hex) = standard(path)
        guard let l = Settings.shared.look else { return Color(hex: hex) }
        if region != .page { return Settings.shared.data.look == nil ? Color(hex: hex) : region.text }
        switch symbol {
        case "display": return Color(hex: l.kinds[4])
        case "arrow.down.circle": return Color(hex: l.kinds[3])
        case "doc.text": return Color(hex: l.kinds[2])
        case "photo", "play.rectangle": return Color(hex: l.kinds[0])
        case "music.note": return Color(hex: l.kinds[1])
        default: return Color(hex: l.folder)
        }
    }
    var body: some View {
        let symbol = FavoriteTile.symbol(path)
        // Not a button, as that would keep the mouse from dragging it.
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(FavoriteTile.tint(path, in: .side)).frame(height: 18)
            Text(Settings.shared.favoriteName(path)).font(.system(size: 11.5)).lineLimit(1)
        }
        .frame(maxWidth: .infinity).frame(height: 50)
        .background(SideFill(on: browser.pane.path == path, over: over))
        .contentShape(Rectangle()).onTapGesture { go() }
        .onHover { over = $0 }.modifier(HandPointer(on: true)).help(path)
        .modifier(FileDrop { Browser.drop($0, into: path) })
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { go() }
    }
    private func go() { browser.open(path, inNewTab: NSEvent.modifierFlags.contains(.command)) }
}
/// The right-click menu of a folder in the sidebar or on Home.
struct FavoriteMenu: View {
    let path: String
    let browser: Browser
    @ObservedObject private var settings = Settings.shared
    var body: some View {
        let there = settings.data.favorites.contains(path)
        Button("Open in New Tab") { browser.open(path, inNewTab: true) }
        Divider()
        Button(there ? "Remove from Favorites" : "Add to Favorites") { settings.favorite([path], !there) }
        if there {
            Button("Name, Icon and Color…") { browser.sheet = .favorite(path) }
        }
    }
}
/// Adds the folder on show, or any other.
struct AddFavorite: View {
    let browser: Browser
    @ObservedObject private var settings = Settings.shared
    var body: some View {
        let here = browser.pane.path
        if !browser.pane.isHome, !settings.data.favorites.contains(here) { Button("Add “\(Paths.name(here))” to Favorites") { settings.favorite([here], true) } }
        Button("Add a Folder…") {
            let o = NSOpenPanel()
            o.canChooseDirectories = true
            o.canChooseFiles = false
            o.allowsMultipleSelection = true
            o.prompt = "Add"
            if o.runModal() == .OK { settings.favorite(o.urls.map(\.path), true) }
        }
    }
}
struct VolumeRow: View {
    let v: Volume
    @ObservedObject var browser: Browser
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SideRow(symbol: v.symbol, title: v.name, trailing: v.total > 0 && !v.image ? Fmt.size(v.free) : nil, selected: browser.pane.path == v.id) { browser.open(v.id) }
                if v.ejectable {
                    IconButton(symbol: "eject", help: "Eject \(v.name)", size: 10) {
                        v.eject { browser.message = $0 }
                    }
                }
            }
            if v.total > 0, !v.image { UsageBar(v: v).padding(.leading, 34).padding(.trailing, 10) }
        }.contextMenu { FavoriteMenu(path: v.id, browser: browser) }
    }
}
extension Volume { var symbol: String { image ? "shippingbox" : local ? "internaldrive" : "server.rack" } }
struct UsageBar: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let v: Volume
    @Environment(\.region) private var region
    var body: some View {
        let used = v.total > 0 ? Double(v.total - v.free) / Double(v.total) : 0
        let colors = used > 0.92 ? [Color.red] : look.look?.bars.map { Color(hex: $0) } ?? [Theme.accent.opacity(0.75)], track = region.line // read out here, as the closure below isn't run again for a new color
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(LinearGradient(colors: colors.count == 1 ? colors + colors : colors, startPoint: .leading, endPoint: .trailing)).frame(width: max(3, g.size.width * used))
            }
        }.frame(height: 2.5).accessibilityLabel("\(Int(used * 100)) percent used")
    }
}
struct TabRow: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var tab: Tab
    let active: Bool
    let select: () -> Void, close: () -> Void
    @State private var over = false
    var body: some View {
        HStack(spacing: 8) {
            Group { if tab.pane.isHome { Image(systemName: "house").font(.system(size: 12)) } else { Image(nsImage: Theme.icon(.folder, size: 12, in: .side)) } }.frame(width: 18)
            Text(tab.panes.map(\.title).joined(separator: "  |  ")).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            if active || over {
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 9)).frame(width: 18, height: 18).contentShape(Rectangle()) }.buttonStyle(.plain).modifier(Clickable()).help("Close tab")
            }
        }
        .padding(.horizontal, 8).frame(height: 30)
        .background { if look.look != nil { SideFill(on: active, over: over) } }
        .background(RoundedRectangle(cornerRadius: 5).fill(look.look != nil ? .clear : active ? Region.side.chosen : over ? Region.side.hover : .clear).shadow(color: .black.opacity(active && look.look == nil ? 0.08 : 0), radius: 1, y: 1))
        .contentShape(Rectangle()).onTapGesture(perform: select).onHover { over = $0 }.modifier(HandPointer(on: true))
        .modifier(FileDrop { Browser.drop($0, into: tab.pane.path) })
        .accessibilityElement(children: .combine).accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }
}

/// Accepts files dragged from a list or from other apps.
struct FileDrop: ViewModifier {
    let action: ([String]) -> Void
    @State private var over = false
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: 5).stroke(over ? Theme.accent : .clear, lineWidth: 2))
            .onDrop(of: [.fileURL], isTargeted: $over) { providers in
                let g = DispatchGroup(), lock = NSLock()
                var got: [Int: String] = [:]
                for (n, p) in providers.enumerated() {
                    g.enter()
                    _ = p.loadObject(ofClass: URL.self) { u, _ in
                        if let u, u.isFileURL { lock.lock(); got[n] = u.path; lock.unlock() }
                        g.leave()
                    }
                }
                g.notify(queue: .main) { let l = got.sorted { $0.key < $1.key }.map(\.value); if !l.isEmpty { action(l) } }
                return true
            }
    }
}
/// Lets a part of the window be dragged onto another to change their order.
struct Movable: ViewModifier {
    let active: Bool
    let id: String
    let move: (String) -> Void
    func body(content: Content) -> some View {
        if active {
            content.draggable(id).dropDestination(for: String.self) { ids, _ in ids.first.map { if $0 != id { move($0) } }; return true }
        } else { content }
    }
}
extension Array {
    mutating func shift(_ x: Element, before y: Element, _ same: (Element, Element) -> Bool) {
        guard let from = firstIndex(where: { same($0, x) }), let to = firstIndex(where: { same($0, y) }), from != to else { return }
        let e = remove(at: from)
        insert(e, at: to)
    }
}
extension Array where Element: Equatable {
    mutating func shift(_ x: Element, before y: Element) { shift(x, before: y, ==) }
}

// MARK: - Content

struct TabView1: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject var settings = Settings.shared
    var body: some View {
        VStack(spacing: 0) {
            if tab.panes.count > 1 { splitBar }
            HStack(spacing: 0) {
                ForEach(Array(tab.panes.enumerated()), id: \.element.id) { n, p in
                    if n > 0 { Theme.line.frame(width: 1) }
                    PaneView(browser: browser, tab: tab, pane: p, active: tab.panes.count == 1 || tab.active == n)
                        .simultaneousGesture(TapGesture().onEnded { if tab.active != n { tab.active = n } })
                }
                if settings.data.showDetails, tab.panes.count == 1, !tab.pane.isHome {
                    Theme.line.frame(width: 1)
                    DetailsPane(browser: browser, pane: tab.pane).frame(width: 206)
                }
            }
        }
    }
    private var splitBar: some View {
        HStack(spacing: 14) {
            Toggle("Browse in sync", isOn: $tab.sync).modifier(Clickable())
            Toggle("Compare", isOn: $tab.compare).modifier(Clickable())
            if tab.compare {
                let l = tab.panes[0].marks, r = tab.panes[1].marks
                Text("\(l.values.filter { $0 == .onlyHere }.count) only left · \(r.values.filter { $0 == .onlyHere }.count) only right · \(l.values.filter { $0 != .onlyHere }.count) differ")
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button { browser.toggleSplit() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).modifier(Clickable()).help("Close split view")
        }
        .toggleStyle(.checkbox).font(.system(size: 12)).padding(.horizontal, 14).frame(height: 30)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }
}

struct PaneView: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject var pane: Pane
    let active: Bool
    var body: some View {
        VStack(spacing: 0) {
            PaneBar(browser: browser, pane: pane, narrow: tab.panes.count > 1)
            Group {
                if pane.isHome && !pane.isSearch { HomeView(browser: browser, pane: pane) }
                else if let e = pane.error { ErrorView(error: e, pane: pane) }
                else { list }
            }
            // Dims at once and comes back gently.
            .opacity(pane.refreshing ? 0.55 : 1).animation(.easeOut(duration: pane.refreshing ? 0.08 : 0.3), value: pane.refreshing)
            StatusBar(pane: pane)
        }
        .opacity(active ? 1 : 0.86)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    @ViewBuilder private var list: some View {
        ZStack {
            if pane.prefs.mode == .details || (pane.isSearch && pane.prefs.mode != .photos && pane.prefs.mode != .icons) { GeometryReader { g in DetailsList(browser: browser, width: g.size.width, pane: pane).modifier(ListPointer()) }.id(pane.id) }
            else if pane.prefs.mode == .columns { ColumnsView(browser: browser, pane: pane) }
            else {
                HStack(spacing: 0) {
                    GridList(browser: browser, pane: pane).modifier(ListPointer()).id(pane.id)
                    if pane.prefs.mode == .photos { Timeline(pane: pane) }
                }
            }
            if pane.loading { ProgressView().controlSize(.small) }
            else if pane.items.isEmpty && pane.leftOut.count > 0 && !pane.searching { NoPhotos(pane: pane) }
            else if pane.items.isEmpty && !pane.searching && pane.version > 0 {
                Text(pane.isSearch ? "Nothing matches “\(pane.search)”." : "This folder is empty.").foregroundStyle(Theme.secondary).font(.system(size: 13)).allowsHitTesting(false)
            }
        }
    }
}

/// Photos view in a folder without any: says that the files are still there, and leads back to them.
struct NoPhotos: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var pane: Pane
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle").font(.system(size: 34)).foregroundStyle(Theme.secondary)
            Text(pane.isSearch ? "No photos or videos among the results" : "No photos or videos in this folder").font(.system(size: 15, weight: .semibold))
            Text("Photos view shows only photos and videos.\n\(pane.leftOut.text) \(pane.leftOut.count == 1 ? "is" : "are") still here, just not shown.")
                .foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            Button("Show All Items") { pane.leavePhotos() }.modifier(Clickable()).controlSize(.large).padding(.top, 6)
        }.font(.system(size: 13)).padding(20)
    }
}

/// The months and years beside the photos; a click goes there.
struct Timeline: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var pane: Pane
    var body: some View {
        let dates = Set(pane.items.filter { $0.kind == .image || $0.kind == .video }.map { Fmt.month(Thumbs.shared.date($0)) })
        let first = Dictionary(pane.items.map { (Fmt.month(Thumbs.shared.date($0)), Thumbs.shared.date($0)) }, uniquingKeysWith: max)
        let months = dates.sorted { (first[$0] ?? .distantPast) > (first[$1] ?? .distantPast) }
        ScrollView {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(months, id: \.self) { m in
                    Button(m) { pane.anchor = m; pane.objectWillChange.send() }.buttonStyle(.plain).modifier(Clickable()).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
            }.padding(.vertical, 12).padding(.trailing, 10)
        }.frame(width: 104).scrollIndicators(.never)
    }
}

struct ColumnsView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var pane: Pane
    @ObservedObject var settings = Settings.shared
    @State private var hot: String?
    private func focus() { if let n = browser.tab.panes.firstIndex(where: { $0.id == pane.id }), browser.tab.active != n { browser.tab.active = n } }
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(pane.columns.enumerated()), id: \.element.id) { n, c in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(c.items) { i in
                                    let on = pane.selection.contains(i.path) || pane.columns.contains { $0.id == i.path }
                                    HStack(spacing: 7) {
                                        KindIcon(i.kind, size: 13, on: on).frame(width: 18)
                                        Text(i.name).font(.system(size: 13)).underline(hot == i.path && HoverPick.underline).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 0)
                                        if i.browsable { Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle((on ? Theme.onMark : nil) ?? Theme.secondary) }
                                    }
                                    .padding(.horizontal, 8).frame(height: 27)
                                    .foregroundStyle((on ? Theme.onMark : nil) ?? Theme.text)
                                    .background(MarkFill(on: on, over: hot == i.path)).opacity(i.hidden ? 0.5 : 1)
                                    .contentShape(Rectangle())
                                    .modifier(FileDrop { Browser.drop($0, into: i.browsable ? i.path : c.id) })
                                    .overlay {
                                        RowMouse(files: { pane.selection.contains(i.path) ? pane.selectedPaths : [i.path] }, hand: { HoverPick.on }, hover: { over in
                                            if over { hot = i.path } else if hot == i.path { hot = nil }
                                            if over { HoverPick.shared.over(i.path, pane, browser) } else { HoverPick.shared.left(i.path, pane, browser) }
                                        }, right: { p in
                                            focus()
                                            if !pane.selection.contains(i.path) { pane.pick(i, column: n) }
                                            ContextMenu.show(browser, at: p)
                                        }, tip: { i }) { clicks, keys in
                                            focus()
                                            if keys.contains(.command) { pane.selection.formSymmetricDifference([i.path]); return }
                                            if clicks == 1 { pane.pick(i, column: n) }
                                            // One click on a folder already opens its column.
                                            if clicks == 2 && !HoverPick.on || clicks == 1 && HoverPick.on && !i.browsable { browser.openItems([i]) }
                                        }
                                    }
                                    .modifier(HandPointer(on: settings.data.singleClick))
                                }
                            }.padding(6)
                        }
                        .frame(width: 230).contentShape(Rectangle()).modifier(FileDrop { Browser.drop($0, into: c.id) }).id(c.id)
                        Theme.line.frame(width: 1)
                    }
                }
            }
            .onChange(of: pane.columns.count) { if let l = pane.columns.last { withAnimation { reader.scrollTo(l.id, anchor: .trailing) } } }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct ErrorView: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let error: FileError
    @ObservedObject var pane: Pane
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: error.denied ? "lock" : "exclamationmark.triangle").font(.system(size: 30)).foregroundStyle(Theme.secondary)
            Text(error.localizedDescription).font(.system(size: 14, weight: .medium))
            if error.denied {
                Text("Turn on Tern under Full Disk Access to see protected folders such as the Trash.").foregroundStyle(Theme.secondary)
                Button("Open Privacy Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!) }.modifier(Clickable())
            }
            Button("Try Again") { pane.refresh() }.modifier(Clickable())
        }.font(.system(size: 12.5)).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct StatusBar: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var pane: Pane
    var body: some View {
        let own = Theme.look.flatMap { l in l.bottom.map { (back: $0, text: l.bottomText) } }
        HStack(spacing: 14) {
            if !pane.isHome || pane.isSearch {
                Text(pane.isSearch && pane.items.count >= SearchEngine.limit ? "First \(SearchEngine.limit.formatted()) results" : pane.leftOut.count > 0 ? "\(pane.items.count.formatted()) of \(Fmt.count(pane.items.count + pane.leftOut.count, pane.isSearch ? "result" : "item")) shown" : Fmt.count(pane.items.count, pane.isSearch ? "result" : "item"))
                if pane.leftOut.count > 0 && pane.selection.isEmpty { Text("Photos view shows only photos and videos") }
                if !pane.selection.isEmpty { Text(selected) }
            }
            Spacer()
            if pane.prefs.mode == .icons, !pane.isHome {
                Slider(value: Binding(get: { pane.prefs.iconSize }, set: { v in pane.setPrefs { $0.iconSize = v } }), in: 48...240, step: 16).controlSize(.mini).frame(width: 100).modifier(Clickable()).accessibilityLabel("Icon size")
            }
        }
        .font(.system(size: 11.5)).foregroundStyle(own.map { Color(hex: $0.text) } ?? Theme.secondary).lineLimit(1).padding(.horizontal, 16).frame(height: 28)
        // A breath of the theme's own accent, so the bar stands apart from the files above it.
        .background(own.map { Color(hex: $0.back) } ?? Theme.accent.opacity(StatusBar.tint(Theme.dark))).overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .environment(\.colorScheme, own.map { Hue.light($0.back) < 0.2 } ?? Theme.dark ? .dark : .light)
    }
    static func tint(_ dark: Bool) -> Double { dark ? 0.12 : 0.09 }
    private var selected: String {
        var t = ["\(pane.selection.count.formatted()) selected"]
        if pane.selectedSize > 0 { t.append(Fmt.size(pane.selectedSize)) }
        if pane.selection.count == 1, let i = pane.selectedItems.first { t += ["Modified \(Fmt.date(i.modified))", "Created \(Fmt.date(i.created))"] }
        return t.joined(separator: " · ")
    }
}

struct PaneBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var pane: Pane
    @ObservedObject var settings = Settings.shared
    let narrow: Bool
    var body: some View {
        HStack(spacing: 2) {
            IconButton(symbol: "arrow.up", help: "Up one folder  \(Cmd.up.hint)", disabled: !pane.canUp) { run(.up) }
            AddressBar(browser: browser, pane: pane).padding(.horizontal, 4)
            if narrow && !browser.editing {
                MenuIcon(symbol: "ellipsis", help: "More") { ForEach(tools.filter { ![.sort, .view, .details, .split].contains($0) }, id: \.self) { t in if let c = command(t) { Button(c.title) { run(c) } } } }
            }
            ForEach(narrow && !browser.editing ? tools.filter { [.sort, .view, .split].contains($0) } : tools, id: \.self) { t in
                tool(t)
                    .opacity(settings.data.hiddenTools.contains(t) ? 0.35 : 1)
                    .overlay(alignment: .topTrailing) {
                        if browser.editing {
                            let hidden = settings.data.hiddenTools.contains(t)
                            Button { if hidden { settings.data.hiddenTools.remove(t) } else { settings.data.hiddenTools.insert(t) } } label: {
                                Image(systemName: hidden ? "plus.circle.fill" : "minus.circle.fill").font(.system(size: 11)).foregroundStyle(hidden ? Color.green : .red)
                            }.buttonStyle(.plain).modifier(Clickable()).offset(x: 3, y: -4).help(hidden ? "Show \(t.title)" : "Hide \(t.title)")
                        }
                    }
                    .modifier(Movable(active: browser.editing, id: "tool:" + t.rawValue) { from in
                        if let f = ToolItem.allCases.first(where: { "tool:" + $0.rawValue == from }) { withAnimation { settings.data.tools.shift(f, before: t) } }
                    })
            }
            if browser.editing { Button("Done") { browser.editing = false }.modifier(Clickable()).controlSize(.small).padding(.leading, 6) }
        }
        .padding(.horizontal, 10).frame(height: 48)
    }
    private var tools: [ToolItem] { browser.editing ? settings.data.tools : settings.data.tools.filter { !settings.data.hiddenTools.contains($0) } }
    private func run(_ c: Cmd) {
        if let n = browser.tab.panes.firstIndex(where: { $0.id == pane.id }) { browser.tab.active = n }
        browser.perform(c)
    }
    private func command(_ t: ToolItem) -> Cmd? {
        switch t {
        case .cut: return .cut
        case .copy: return .copy
        case .paste: return .paste
        case .rename: return .rename
        case .trash: return .trash
        case .newFolder: return .newFolder
        case .details: return .toggleDetails
        case .split: return .split
        case .sort, .view: return nil
        }
    }
    @ViewBuilder private func tool(_ t: ToolItem) -> some View {
        switch t {
        case .sort:
            MenuIcon(symbol: t.symbol, help: t.title) {
                Picker("Sort by", selection: Binding(get: { pane.prefs.sort }, set: { k in pane.setPrefs { $0.sort = k } })) { ForEach(SortKey.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.inline)
                Picker("Order", selection: Binding(get: { pane.prefs.ascending }, set: { a in pane.setPrefs { $0.ascending = a } })) { Text("Ascending").tag(true); Text("Descending").tag(false) }.pickerStyle(.inline)
                Picker("Group by", selection: Binding(get: { pane.prefs.group }, set: { g in pane.setPrefs { $0.group = g } })) { ForEach(GroupKey.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.menu)
            }
        case .view:
            if pane.showsHome {
                MenuIcon(symbol: settings.recentView.symbol, help: t.title) {
                    Picker("Recently opened", selection: Binding(get: { settings.recentView }, set: { settings.recentView = $0 })) { ForEach(ViewMode.forRecents, id: \.self) { Label($0.rawValue, systemImage: $0.symbol).tag($0) } }.pickerStyle(.inline)
                    Toggle("Show Recently Opened", isOn: Binding(get: { settings.data.recentsHidden != true }, set: { settings.data.recentsHidden = $0 ? nil : true }))
                }
            } else { MenuIcon(symbol: pane.prefs.mode.symbol, help: t.title) {
                Picker("View", selection: Binding(get: { pane.prefs.mode }, set: { m in pane.setPrefs { $0.mode = m } })) { ForEach(ViewMode.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.symbol).tag($0) } }.pickerStyle(.inline)
                Menu("Columns") {
                    ForEach(SortKey.allCases.filter { $0 != .name }, id: \.self) { k in
                        Toggle(k.rawValue, isOn: Binding(get: { pane.prefs.columns.contains(k) }, set: { on in pane.setPrefs { if on { $0.columns.append(k) } else { $0.columns.removeAll { $0 == k } } } }))
                    }
                }
                Toggle("Show Hidden Files", isOn: $settings.data.showHidden)
            } }
        default:
            let c = command(t)!
            IconButton(symbol: t.symbol, help: "\(t.title)  \(c.hint)", on: t == .details ? settings.data.showDetails : t == .split && browser.tab.panes.count > 1,
                       disabled: !browser.editing && !(t == .details || t == .split || browser.can(c))) { if !browser.editing { run(c) } }
        }
    }
}

struct AddressBar: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var browser: Browser
    @ObservedObject var pane: Pane
    @State private var typing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    private var parts: [(String, String)] {
        if pane.isHome { return [("Home", Pane.homePath)] }
        var out: [(String, String)] = [], p = pane.path
        while true {
            if p == Paths.home { out.insert(("Home folder", p), at: 0); break }
            out.insert((Paths.name(p), p), at: 0)
            if p == "/" || Paths.parent(p) == "/Volumes" { break }
            p = Paths.parent(p)
        }
        return out
    }
    var body: some View {
        HStack(spacing: 0) {
            if typing {
                TextField("Folder or address", text: $text).textFieldStyle(.plain).font(.system(size: 13)).focused($focused).padding(.horizontal, 10)
                    .onSubmit(submit).onExitCommand { typing = false }
                    .onChange(of: focused) { if !focused { typing = false } }
                    .onAppear { focused = true }
            } else {
                GeometryReader { g in
                    let keep = max(1, Int(g.size.width / 105)), all = parts, shown = Array(all.suffix(keep))
                    HStack(spacing: 1) {
                        if shown.count < all.count {
                            Menu { ForEach(all.dropLast(shown.count).reversed(), id: \.1) { n, p in Button(n) { pane.go(p) } } } label: { Text("…") }
                                .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Theme.text).frame(width: 22).modifier(Clickable())
                            chevron
                        }
                        ForEach(Array(shown.enumerated()), id: \.element.1) { n, c in
                            Crumb(title: c.0, bold: n == shown.count - 1) { pane.go(c.1) }
                                .modifier(FileDrop { Browser.drop($0, into: c.1) })
                            if n < shown.count - 1 { chevron }
                        }
                        Color.clear.contentShape(Rectangle()).onTapGesture { edit() }.modifier(TextPointer())
                    }.padding(.horizontal, 6).frame(height: g.size.height)
                }
            }
        }
        .frame(height: 30).frame(minWidth: 80, maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.field))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(typing ? Theme.accent.opacity(0.7) : .clear, lineWidth: 1.5))
        .onChange(of: browser.focusAddress) { if browser.pane.id == pane.id { edit() } }
        .clipped()
    }
    private var chevron: some View { Image(systemName: "chevron.right").font(.system(size: 8, weight: .medium)).foregroundStyle(Theme.secondary).frame(width: 12) }
    private func edit() { text = pane.path; typing = true }
    private func submit() {
        let t = text.trimmingCharacters(in: .whitespaces)
        typing = false
        if t.isEmpty { return }
        if t.contains("://") && !t.hasPrefix("file://") || t.hasPrefix("\\\\") { browser.connect(t); return }
        let p = Paths.expand(t)
        if Paths.isDirectory(p) { pane.go(p) }
        else if let i = Lister.item(p) { browser.openItems([i]) }
        else { browser.message = "There's nothing at “\(t)”." }
    }
}
struct Crumb: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let title: String
    let bold: Bool
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: bold ? .semibold : .regular)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 6).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 4).fill(over ? Theme.hover : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(Clickable()).onHover { over = $0 }
    }
}

// MARK: - Details pane

struct DetailsPane: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var browser: Browser
    @ObservedObject var pane: Pane
    @State private var image: NSImage?
    @State private var pixels: CGSize?
    @State private var facts: FolderFacts?
    @State private var count: FolderCount?
    /// The folder that `facts` and `count` belong to.
    @State private var counted = ""
    /// The folder whose size was asked for with the button, and those that take too long without asking.
    @State private var asked = ""
    @State private var slow: Set<String> = []
    @State private var link: LinkFacts?
    /// The item that `link` belongs to.
    @State private var linked = ""
    var body: some View {
        let items = pane.selectedItems, i = items.count == 1 ? items[0] : nil
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.hover)
                    if let image, i != nil { Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 4)) }
                    else { KindIcon(i?.kind ?? (items.isEmpty ? .folder : .other), size: 52) }
                }.frame(height: 130)
                HStack(spacing: 8) {
                    KindIcon(i?.kind ?? .folder, size: 13)
                    Text(i?.name ?? (items.isEmpty ? pane.title : Fmt.count(items.count, "item"))).font(.system(size: 13, weight: .semibold)).lineLimit(3)
                }
                if !items.isEmpty {
                    HStack(spacing: 2) {
                        Spacer()
                        IconButton(symbol: "arrow.up.forward.square", help: "Open") { browser.perform(.open) }
                        IconButton(symbol: "square.and.arrow.up", help: "Share") { browser.perform(.share) }
                        IconButton(symbol: "link", help: "Copy path") { browser.perform(.copyPath) }
                        IconButton(symbol: "info.circle", help: "Properties") { browser.perform(.properties) }
                    }
                }
                Text("Info").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    if let i {
                        let l = linked == i.path ? link : nil, leads = l.map { $0.kind != .none } ?? i.isLink
                        // The size is that of the original; a link's own few bytes tell nothing.
                        let real = leads ? l?.original : i
                        fact("doc", "Type", leads ? l?.type ?? "Link" : i.typeName)
                        if leads, let l, let p = l.path {
                            line("arrow.turn.down.right", "Points to") {
                                if l.state == .there {
                                    Button { pane.visit(p) } label: { Text(p).font(.system(size: 12)).underline().multilineTextAlignment(.leading).lineLimit(4) }
                                        .buttonStyle(.plain).modifier(Clickable()).help("Go to the original")
                                } else {
                                    Text(p).font(.system(size: 12)).textSelection(.enabled).lineLimit(4)
                                    Text(l.state == .away ? "Can't be reached" : "Not there any more").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                                }
                            }
                        }
                        if let real, !real.isDir { fact("internaldrive", "Size", Fmt.size(real.size)) }
                        if let real, real.isDir, !real.cloudOnly {
                            let c = counted == i.path ? count : nil
                            if c == nil, asked != i.path, slow.contains(real.path) || FolderCount.waits(real.path) {
                                line("internaldrive", "Size") { Button("Calculate") { asked = i.path }.modifier(Clickable()).font(.system(size: 12)).padding(.top, 2) }
                            } else {
                                fact("internaldrive", "Size", c?.size ?? "Counting…")
                                // What an app or another package is made of is its own affair.
                                if real.browsable { fact("number", "Contents", c?.contents ?? "Counting…") }
                            }
                        }
                        if let l, l.others > 0 { fact("link", "Hard link", "Also under \(Fmt.count(l.others, "other name"))") }
                        if let p = pixels { fact("viewfinder", "Dimensions", "\(Int(p.width)) × \(Int(p.height))") }
                        fact("calendar", "Date created", Fmt.date(i.created))
                        fact("clock", "Date modified", Fmt.date(i.modified))
                        if i.browsable, counted == i.path, let f = facts {
                            if let d = f.opened { fact("eye", "Last opened", Fmt.date(d)) }
                            if !f.tags.isEmpty {
                                line("tag", "Tags") {
                                    ForEach(f.tags, id: \.name) { t in
                                        HStack(spacing: 5) {
                                            if t.color > 0 { Circle().fill(FolderFacts.color(t.color)).frame(width: 9, height: 9) }
                                            Text(t.name).font(.system(size: 12)).lineLimit(1)
                                        }
                                    }
                                }
                            }
                            fact("lock", "Permissions", f.access)
                        }
                        fact("folder", "Location", Paths.parent(i.path))
                        if i.cloudOnly { fact("icloud", "iCloud", "Not downloaded") }
                    } else if !items.isEmpty {
                        fact("internaldrive", "Size", Fmt.size(items.reduce(0) { $0 + $1.size }))
                        fact("folder", "Folders", "\(items.filter(\.browsable).count)")
                        fact("doc", "Files", "\(items.filter { !$0.browsable }.count)")
                    } else {
                        fact("number", "Contents", Fmt.count(pane.items.count + pane.leftOut.count, "item"))
                        fact("folder", "Location", pane.path)
                    }
                }
            }.padding(12)
        }
        .scrollIndicators(.never)
        .task(id: i.map { "\($0.path)\($0.modified)\(pane.refreshes)\(asked == $0.path)" }) {
            if asked != i?.path { asked = "" }
            guard let i else { return }
            let l = await Task.detached { LinkFacts.read(i) }.value
            if Task.isCancelled { return }
            link = l; linked = i.path
            guard let real = l.kind == .none ? i : l.original, real.isDir, !real.cloudOnly else { return }
            // The pointer may only be passing over it on the way to another.
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return }
            let f = i.browsable ? await Task.detached { FolderFacts.read(i.path) }.value : nil
            if Task.isCancelled { return }
            if counted != i.path { count = nil }
            facts = f; counted = i.path
            let wanted = asked == i.path
            if !wanted, slow.contains(real.path) || FolderCount.waits(real.path) { return }
            let c = await FolderCount.of(real.path, within: wanted ? .infinity : FolderCount.patience)
            if Task.isCancelled { return }
            if let c { count = c } else { count = nil; slow.insert(real.path) }
        }
        .task(id: i.map { "\($0.path)\($0.modified)" }) {
            image = nil
            pixels = nil
            guard let i, !i.browsable, !i.cloudOnly else { return }
            Thumbs.shared.load(i, 360) { img in if pane.selection == [i.path] { image = img } }
            if i.kind == .image { let f = await Task.detached { Thumbs.facts(i.path).0 }.value; if pane.selection == [i.path] { pixels = f } }
        }
    }
    private func fact(_ symbol: String, _ name: String, _ value: String) -> some View {
        line(symbol, name) { Text(value).font(.system(size: 12)).textSelection(.enabled).lineLimit(4) }
    }
    private func line<V: View>(_ symbol: String, _ name: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Theme.secondary).frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                value()
            }
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var pane: Pane
    @ObservedObject var settings = Settings.shared
    @ObservedObject var volumes = Volumes.shared
    @State private var recents: [FileItem] = []
    @State private var hot: String?
    private func known() {
        pane.homeItems = settings.data.recentsHidden == true ? [] : recents
        pane.homePlaces = Set(settings.data.favorites + volumes.list.map(\.id))
    }
    /// Files that were deleted, renamed or are on a disk that's away aren't offered. Looked up in the background, as a server may be slow.
    private func refreshRecents() {
        let all = settings.data.recents
        DispatchQueue.global(qos: .userInitiated).async {
            let there = Array(all.lazy.compactMap(Lister.item).prefix(12))
            DispatchQueue.main.async { if all == settings.data.recents, there != recents { recents = there } }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Favorites").font(.system(size: 13, weight: .semibold))
                    Rearrange(items: settings.data.favorites, columns: HomeView.columns, gap: CGSize(width: 10, height: 10), across: HomeView.across,
                              fill: Theme.card, save: { settings.data.favorites = $0 }) { p, lifted in
                        if lifted { favorite(p) } else {
                            favorite(p).modifier(FileDrop { Browser.drop($0, into: p) }).contextMenu { FavoriteMenu(path: p, browser: browser) }
                        }
                    }
                }.contentShape(Rectangle()).contextMenu { AddFavorite(browser: browser) }.zIndex(1)
                block("Drives") {
                    ForEach(volumes.list.filter { !$0.image }) { v in
                        card(v.id) {
                            Image(systemName: v.symbol).font(.system(size: 18)).frame(width: 28)
                            VStack(alignment: .leading, spacing: 5) {
                                name(v.name, v.id)
                                UsageBar(v: v)
                                Text("\(Fmt.size(v.free)) free of \(Fmt.size(v.total))").font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                            }
                        }.contextMenu { FavoriteMenu(path: v.id, browser: browser) }
                    }
                }
                let images = volumes.list.filter(\.image)
                if !images.isEmpty {
                    block("Disk images") {
                        ForEach(images) { v in
                            card(v.id) {
                                Image(systemName: v.symbol).font(.system(size: 18)).frame(width: 28)
                                name(v.name, v.id).padding(.trailing, 24)
                            }.overlay(alignment: .trailing) { IconButton(symbol: "eject", help: "Eject \(v.name)", size: 11) { v.eject { browser.message = $0 } }.padding(.trailing, 8) }
                        }
                    }
                }
                if !recents.isEmpty { RecentFiles(browser: browser, pane: pane, files: recents) }
            }.padding(20)
            .background { Color.clear.contentShape(Rectangle()).onTapGesture { pane.selection = [] } }
        }
        .onAppear { known(); refreshRecents() }
        .onChange(of: recents) { known() }
        .onChange(of: settings.data.recentsHidden) { known() }
        .onChange(of: settings.data.favorites) { known() }
        .onDisappear { InfoTip.shared.hide() }
        .onChange(of: pane.refreshes) { refreshRecents() }
        .onChange(of: settings.data.recents) { refreshRecents() }
        .onChange(of: volumes.list) { known(); refreshRecents() }
        .onReceive(JobCenter.shared.finished) { _ in refreshRecents() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshRecents() }
    }
    private static let columns = [GridItem(.adaptive(minimum: 190), spacing: 10)]
    private static func across(_ width: CGFloat) -> Int { Int((width + 10) / 200) }
    private func favorite(_ p: String) -> some View {
        card(p) {
            Image(systemName: FavoriteTile.symbol(p)).font(.system(size: 20)).foregroundStyle(FavoriteTile.tint(p, in: .page)).frame(width: 28)
            name(settings.favoriteName(p), p)
        }
    }
    private func block<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold))
            LazyVGrid(columns: HomeView.columns, spacing: 10, content: c)
        }
    }
    private func name(_ s: String, _ path: String) -> some View { Text(s).font(.system(size: 13)).underline(hot == path && HoverPick.underline).lineLimit(1) }
    private func card<C: View>(_ path: String, @ViewBuilder content: () -> C) -> some View {
        Button {
            // Without single click the first click selects and the second opens, as in a folder. A press by keyboard or VoiceOver opens.
            if !HoverPick.on, let e = NSApp.currentEvent, e.type == .leftMouseUp, e.clickCount < 2 {
                if let n = browser.tab.panes.firstIndex(where: { $0.id == pane.id }), browser.tab.active != n { browser.tab.active = n }
                pane.selection = [path]
            } else { pane.go(path) }
        } label: {
            HStack(spacing: 10) { content(); Spacer(minLength: 0) }.padding(12).frame(minHeight: 56)
                .background(RoundedRectangle(cornerRadius: 8).fill(pane.selection.contains(path) ? Theme.selection : hot == path ? Theme.hover : .clear))
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line)).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(HandPointer(on: settings.data.singleClick))
        .onHover { over in
            if over { hot = path; HoverPick.shared.over(path, pane, browser) } else { if hot == path { hot = nil }; HoverPick.shared.left(path, pane, browser) }
        }
    }
}

/// The recently opened files on Home. The heading folds them away; the buttons beside it change the view.
struct RecentFiles: View {
    @ObservedObject var browser: Browser
    @ObservedObject var pane: Pane
    @ObservedObject var settings = Settings.shared
    let files: [FileItem]
    @State private var hot: String?
    var body: some View {
        let hidden = settings.data.recentsHidden == true
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                Button { settings.data.recentsHidden = hidden ? nil : true } label: {
                    HStack(spacing: 6) {
                        Text("Recently opened").font(.system(size: 13, weight: .semibold))
                        Image(systemName: hidden ? "chevron.right" : "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondary)
                    }.frame(height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).modifier(Clickable()).help(hidden ? "Show recently opened files" : "Hide recently opened files")
                Spacer()
                if !hidden {
                    ForEach(ViewMode.forRecents, id: \.self) { m in
                        IconButton(symbol: m == .details ? "tablecells" : m.symbol, help: "\(m.rawValue) view", on: settings.recentView == m) { settings.recentView = m }
                    }
                }
            }
            if !hidden {
                switch settings.recentView {
                case .icons:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], alignment: .leading, spacing: 10) { ForEach(files) { i in entry(i) { RecentTile(file: i, underlined: hot == i.path && HoverPick.underline, on: pane.selection.contains(i.path)) } } }
                case .details:
                    details(Text("Name"), Text("Folder"), Text("Date modified"), Text("Size")).font(.system(size: 11)).foregroundStyle(Theme.secondary).padding(.horizontal, 6).frame(height: 22)
                    Theme.line.frame(height: 1)
                    ForEach(files) { i in
                        entry(i) {
                            details(HStack(spacing: 8) { glyph(i); name(i) }, Text(InfoCard.folder(i)), Text(Fmt.date(i.modified)), Text(i.isDir ? "" : Fmt.size(i.size)))
                                .font(.system(size: 12)).padding(.horizontal, 6).frame(height: 28)
                        }
                    }
                default:
                    ForEach(files) { i in
                        entry(i) {
                            HStack(spacing: 8) {
                                glyph(i)
                                name(i)
                                Text(InfoCard.folder(i)).font(.system(size: 11)).foregroundStyle((pane.selection.contains(i.path) ? Theme.onMark : nil) ?? Theme.secondary)
                                Spacer(minLength: 0)
                            }.padding(.horizontal, 6).frame(height: 26)
                        }
                    }
                }
            }
        }.lineLimit(1).truncationMode(.middle)
    }
    private func glyph(_ i: FileItem) -> some View { KindIcon(i.kind, size: 13, on: pane.selection.contains(i.path)).frame(width: 18) }
    private func details<A: View, B: View, C: View, D: View>(_ name: A, _ folder: B, _ date: C, _ size: D) -> some View {
        HStack(spacing: 12) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            folder.frame(maxWidth: .infinity, alignment: .leading)
            date.frame(width: 150, alignment: .leading)
            size.frame(width: 64, alignment: .trailing)
        }
    }
    private func open(_ i: FileItem) {
        if let now = Lister.item(i.path) { browser.openItems([now]) } else { browser.message = "“\(i.name)” isn't there any more."; settings.data.recents.removeAll { $0 == i.path } }
    }
    private func focus() { if let n = browser.tab.panes.firstIndex(where: { $0.id == pane.id }), browser.tab.active != n { browser.tab.active = n } }
    private func name(_ i: FileItem) -> some View { Text(i.name).font(.system(size: 13)).underline(hot == i.path && HoverPick.underline) }
    /// Selected, opened, dragged and right-clicked like a file in a folder.
    private func entry<C: View>(_ i: FileItem, @ViewBuilder _ content: () -> C) -> some View {
        content().foregroundStyle((pane.selection.contains(i.path) ? Theme.onMark : nil) ?? Theme.text).background(MarkFill(on: pane.selection.contains(i.path), over: hot == i.path)).contentShape(Rectangle())
            .overlay {
                RowMouse(files: { pane.selection.contains(i.path) ? pane.selectedPaths : [i.path] }, hand: { HoverPick.on }, hover: { over in
                    if over { hot = i.path; HoverPick.shared.over(i.path, pane, browser) } else { if hot == i.path { hot = nil }; HoverPick.shared.left(i.path, pane, browser) }
                }, right: { p in
                    focus()
                    if !pane.selection.contains(i.path) { pane.selection = [i.path] }
                    ContextMenu.show(browser, at: p)
                }, tip: { i }, tipFolder: true) { clicks, keys in
                    focus()
                    if keys.contains(.command) { pane.selection.formSymmetricDifference([i.path]) }
                    else if clicks == (HoverPick.on ? 1 : 2) { open(i) } else if clicks == 1 { pane.selection = [i.path] }
                }
            }
            .modifier(HandPointer(on: settings.data.singleClick))
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { open(i) }
    }
}
/// A preview of the file, or the glyph of its kind where there is none.
private struct RecentTile: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    let file: FileItem, underlined: Bool, on: Bool
    @State private var image: NSImage?
    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let image { Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 4)) }
                else { KindIcon(file.kind, size: 44, on: on) }
            }.frame(height: 84)
            Text(file.name).font(.system(size: 12)).underline(underlined).multilineTextAlignment(.center).lineLimit(2).frame(height: 32, alignment: .top)
        }
        .padding(8).frame(maxWidth: .infinity)
        .task(id: file) {
            image = nil
            if Thumbs.worth(file) { Thumbs.shared.load(file, 96) { image = $0 } }
        }
    }
}

// MARK: - Jobs

struct JobsPanel: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var center = JobCenter.shared
    var body: some View {
        if !center.jobs.isEmpty {
            ViewThatFits(in: .vertical) { rows; ScrollView { rows } }
            .frame(width: 330).background(RoundedRectangle(cornerRadius: 9).fill(Theme.card).shadow(color: .black.opacity(0.22), radius: 12, y: 4))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.line))
        }
    }
    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(center.jobs) { j in
                JobRow(job: j)
                if j.id != center.jobs.last?.id { Theme.line.frame(height: 1) }
            }
        }
    }
}
struct JobRow: View {
    @ObservedObject private var look = Settings.shared // redrawn when the colors change
    @ObservedObject var job: Job
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(job.title).font(.system(size: 12.5, weight: .medium)).lineLimit(2)
                Spacer()
                if job.state == .running || job.state == .paused {
                    IconButton(symbol: job.state == .paused ? "play.fill" : "pause.fill", help: job.state == .paused ? "Resume" : "Pause", size: 10) { job.togglePause() }
                    IconButton(symbol: "xmark", help: "Cancel", size: 10) { job.cancel() }
                } else { IconButton(symbol: "xmark", help: "Dismiss", size: 10) { JobCenter.shared.dismiss(job) } }
            }
            if job.state == .running || job.state == .paused {
                if let f = job.fraction { ProgressView(value: f) } else { ProgressView().progressViewStyle(.linear) }
            }
            Text(job.state == .paused ? "Paused" : job.detail).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
            ForEach(job.problems.prefix(4), id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(.red).lineLimit(2) }
            if job.problems.count > 4 { Text("and \(job.problems.count - 4) more").font(.system(size: 11)).foregroundStyle(Theme.secondary) }
        }.padding(12)
    }
}
