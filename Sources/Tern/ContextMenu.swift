import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MenuEntry: Identifiable {
    enum Role { case item, line, submenu(String) }
    let id = UUID()
    var role: Role = .item
    var symbol = ""
    var title = ""
    var hint = ""
    var icon: NSImage?
    var enabled = true
    var action: () -> Void = {}
    static var line: MenuEntry { MenuEntry(role: .line) }
}

final class MenuState: ObservableObject {
    @Published var open: String?
    @Published var index = -1
    @Published var subIndex = -1
    var strip: [MenuEntry] = []
    var main: [MenuEntry] = []
    var subs: [String: [MenuEntry]] = [:]
    /// A submenu reached from another one takes its place; this names the one to go back to.
    var parents: [String: String] = [:]
    var subOnLeft = false
    /// How tall the panel is; submenus stay inside it.
    var room: CGFloat = 0
    var close: () -> Void = {}

    func choose(_ e: MenuEntry) {
        guard e.enabled else { return }
        if case .submenu(let s) = e.role { open = s; subIndex = 0; return }
        close()
        // The menu goes away first, so what the action opens gets the keyboard.
        DispatchQueue.main.async(execute: e.action)
    }
    func key(_ e: NSEvent) {
        func step(_ list: [MenuEntry], _ from: Int, _ d: Int) -> Int {
            guard list.contains(where: { usable($0) }) else { return -1 }
            var n = from
            repeat { n = (n + d + list.count) % list.count } while !usable(list[n])
            return n
        }
        let sub = open.flatMap { subs[$0] }
        switch e.keyCode {
        case 53: if open != nil { back() } else { close() }
        case 125, 126:
            let d = e.keyCode == 125 ? 1 : -1
            if let sub { subIndex = step(sub, subIndex < 0 && d < 0 ? 0 : subIndex, d) } else { index = step(main, index < 0 && d < 0 ? 0 : index, d) }
        case 124: if open == nil, main.indices.contains(index), case .submenu = main[index].role { choose(main[index]) }
        case 123: back()
        case 36, 76, 49:
            if let sub, sub.indices.contains(subIndex) { choose(sub[subIndex]) } else if open == nil, main.indices.contains(index) { choose(main[index]) }
        default: break
        }
    }
    private func back() {
        let from = open
        open = from.flatMap { parents[$0] }
        // Back on the entry it was opened from.
        subIndex = open.flatMap { subs[$0] }?.firstIndex { if case .submenu(let s) = $0.role { return s == from }; return false } ?? -1
    }
    private func usable(_ e: MenuEntry) -> Bool { if case .line = e.role { return false }; return e.enabled }
}

/// The app's own right-click menu: the four usual actions in a row on top, then the rest.
enum ContextMenu {
    private static let width: CGFloat = 264, subWidth: CGFloat = 230, pad: CGFloat = 16
    private static var panel: NSPanel?
    private static var monitors: [Any] = []

    static func state(_ b: Browser) -> MenuState {
        let s = MenuState(), p = b.pane, items = p.selectedItems, one = items.count == 1 ? items[0] : nil
        func cmd(_ c: Cmd, _ symbol: String, _ title: String? = nil) -> MenuEntry {
            MenuEntry(symbol: symbol, title: title ?? c.title, hint: c.hint, enabled: b.can(c)) { b.perform(c) }
        }
        let own = Settings.shared.menuActions.filter { $0.on && $0.usable }.map { a in MenuEntry(symbol: a.symbol, title: a.name, icon: a.icon) { a.run(b) } }
        // The entry of its own that opens Terminal takes the place of the built-in one.
        let builtIn = !Settings.shared.menuActions.contains { $0.on && $0.kind == .terminal } ? [cmd(.terminal, "terminal")] : []
        let customize = MenuEntry(symbol: "slider.horizontal.3", title: "Customize this menu…") { b.settingsPage = .menu; b.showSettings = true }
        if items.isEmpty {
            s.main = [cmd(.newFolder, "folder.badge.plus"), cmd(.newFile, "doc.badge.plus"), .line, cmd(.paste, "clipboard"), cmd(.selectAll, "checklist"), cmd(.undo, "arrow.uturn.backward"), .line,
                      MenuEntry(role: .submenu("view"), symbol: p.prefs.mode.symbol, title: "View"), MenuEntry(role: .submenu("sort"), symbol: "arrow.up.arrow.down", title: "Sort by"), .line,
                      cmd(.refresh, "arrow.clockwise")] + builtIn + (p.isHome ? [] : [favorite([p.target])]) + [cmd(.reveal, "macwindow"), cmd(.copyPath, "link"), cmd(.properties, "info.circle"), .line, customize]
            if !own.isEmpty, !p.isHome { s.main.insert(contentsOf: own + [.line], at: 3) }
            s.subs["view"] = ViewMode.allCases.map { m in MenuEntry(symbol: p.prefs.mode == m ? "checkmark" : m.symbol, title: m.rawValue) { p.setPrefs { $0.mode = m } } }
            s.subs["sort"] = SortKey.allCases.map { k in MenuEntry(symbol: p.prefs.sort == k ? "checkmark" : "", title: k.rawValue) { p.setPrefs { $0.sort = k } } }
            return s
        }
        s.strip = [cmd(.cut, "scissors"), cmd(.copy, "doc.on.doc"), cmd(items.count == 1 ? .rename : .batchRename, "pencil", "Rename"), cmd(.trash, "trash", "Delete")]
        s.main = [cmd(.open, "folder")]
        if b.can(.showContents) { s.main.append(cmd(.showContents, "shippingbox")) }
        if items.contains(where: \.browsable) { s.main.append(cmd(.openInTab, "plus.rectangle.on.rectangle")) }
        s.main.append(cmd(.quickLook, "eye"))
        if b.can(.extract) { s.main.append(cmd(.extract, "archivebox")) }
        s.main.append(cmd(.compress, "archivebox", "Compress to “\(Ops.archiveName(for: items.map(\.path)))”"))
        if let one, one.kind == .image {
            s.main += [.line, MenuEntry(symbol: "photo", title: "Set as Tern background") {
                Settings.shared.data.backgroundImage = one.path
                Settings.shared.backdrop = .image
            }]
        }
        s.main += [.line, MenuEntry(symbol: "folder.badge.plus", title: "Move to new folder") {
            let paths = items.map(\.path), dir = Paths.parent(paths[0])
            guard let name = b.ask("Name of the new folder", text: one.map { Paths.stem($0.name) } ?? "New folder", button: "Move") else { return }
            do { JobCenter.shared.transfer(paths, into: try Ops.create(folder: true, in: dir, name: name), move: true) } catch { b.message = error.localizedDescription }
        }, .line]
        if let one, !one.browsable {
            s.main.append(MenuEntry(role: .submenu("with"), symbol: "square.grid.2x2", title: "Open with"))
            let all = NSWorkspace.shared.urlsForApplications(toOpen: one.url)
            var with = apps(all, best: NSWorkspace.shared.urlForApplication(toOpen: one.url)) { b.launch(one, with: $0) }
            if let type = DefaultApp.type(of: one) {
                with.append(MenuEntry(role: .submenu("always"), symbol: "checkmark.seal", title: "Always open with"))
                s.parents["always"] = "with"
                s.subs["always"] = apps(all, best: NSWorkspace.shared.urlForApplication(toOpen: type)) { DefaultApp.set(b, one, type, $0) }
            }
            s.subs["with"] = with
        }
        if !own.isEmpty { s.main += own + [.line] }
        s.main += [cmd(.addToShelf, "tray")] + (items.allSatisfy(\.browsable) ? [favorite(items.map(\.path))] : []) + [cmd(.copyPath, "link"), cmd(.reveal, "macwindow"), cmd(.properties, "info.circle"), .line,
                   MenuEntry(role: .submenu("more"), title: "More options")]
        var more = [cmd(.duplicate, "plus.square.on.square"), cmd(.makeAlias, "arrow.up.right"), cmd(.batchRename, "character.cursor.ibeam"), .line, cmd(.share, "square.and.arrow.up")] + builtIn
        if let other = b.tab.other, !other.isHome {
            more += [.line, MenuEntry(symbol: "arrow.right.doc.on.clipboard", title: "Copy to other pane") { JobCenter.shared.transfer(items.map(\.path), into: other.path, move: false) },
                     MenuEntry(symbol: "arrow.right", title: "Move to other pane") { JobCenter.shared.transfer(items.map(\.path), into: other.path, move: true) }]
        }
        more += [.line, customize, .line, cmd(.deleteForever, "trash.slash")]
        s.subs["more"] = more
        return s
    }

    /// Adds the folders to the favorites, or takes them off if all of them are there.
    private static func favorite(_ paths: [String]) -> MenuEntry {
        let there = paths.allSatisfy(Settings.shared.data.favorites.contains)
        return MenuEntry(symbol: there ? "pin.slash" : "pin", title: there ? "Remove from Favorites" : "Add to Favorites") { Settings.shared.favorite(paths, !there) }
    }

    /// The apps that can open a file, the default one first, and a way to pick any other.
    private static func apps(_ all: [URL], best: URL?, _ use: @escaping (URL) -> Void) -> [MenuEntry] {
        var list = all
        if let best { list.removeAll { $0 == best }; list.insert(best, at: 0) }
        return list.prefix(12).map { app in
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            return MenuEntry(title: Paths.stem(app.lastPathComponent) + (app == best ? " (default)" : ""), icon: icon) { use(app) }
        } + [.line, MenuEntry(symbol: "ellipsis", title: "Choose another app…") {
            let o = NSOpenPanel()
            o.directoryURL = URL(fileURLWithPath: "/Applications")
            o.allowedContentTypes = [.application]
            if o.runModal() == .OK, let app = o.url { use(app) }
        }]
    }

    static func show(_ b: Browser, at point: NSPoint, open: String? = nil) {
        hide()
        NSCursor.arrow.set()
        let s = state(b)
        s.close = hide
        s.open = open
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame, w = width + subWidth + pad * 3
        s.subOnLeft = point.x + width + subWidth + pad > area.maxX
        // The card's corner sits at the pointer, pushed back onto the screen where it would leave it.
        let cardX = min(point.x, area.maxX - width - 4)
        let x = s.subOnLeft ? cardX - subWidth - pad * 2 : cardX - pad
        // Submenus hang beside their row where the screen has room, and slide up along the menu where it doesn't. The menu itself moves only as far as it must.
        let below = min(point.y + pad, area.maxY) - area.minY
        let h = min(MenuView.height(s) + 60, area.height, max(MenuView.least(s) + 60, below))
        s.room = h
        let top = area.minY + max(below, h)
        let p = KeyPanel(contentRect: NSRect(x: x, y: top - h, width: w, height: h), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .popUpMenu
        p.appearance = b.window?.appearance
        p.contentView = NSHostingView(rootView: MenuView(state: s))
        p.orderFrontRegardless()
        p.makeKey()
        panel = p
        monitors = [
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { e in
                if e.type == .keyDown { s.key(e); return nil }
                if e.window !== p { hide(); return e.type == .leftMouseDown ? nil : e }
                return e
            },
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in hide() },
        ].compactMap { $0 }
    }
    static var isOpen: Bool { panel != nil }
    static func hide() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard let p = panel else { return }
        panel = nil
        p.orderOut(nil)
    }
    private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
}

/// Which app opens a kind of file, for the whole Mac: the same setting as "Change All" in Finder's Get Info.
enum DefaultApp {
    /// The kind macOS keeps the setting for. Files without an extension have none of their own.
    static func type(of f: FileItem) -> UTType? {
        guard !f.ext.isEmpty, f.kind != .app else { return nil }
        return (try? f.url.resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: f.ext)
    }
    /// macOS asks the person itself before it changes anything, and names every extension that goes along. The answer "Keep" comes back as an error.
    static func set(_ b: Browser, _ f: FileItem, _ type: UTType, _ app: URL) {
        guard NSWorkspace.shared.urlForApplication(toOpen: type) != app else { return }
        NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type) { e in
            DispatchQueue.main.async {
                guard let e, !cancelled(e as NSError) else { return }
                b.message = "\(Paths.stem(app.lastPathComponent)) couldn’t be made the default for .\(f.ext) files. \(e.localizedDescription)"
            }
        }
    }
    private static func cancelled(_ e: NSError) -> Bool {
        (e.domain == NSCocoaErrorDomain && e.code == NSUserCancelledError) || (e.domain == NSOSStatusErrorDomain && e.code == -128) || (e.userInfo[NSUnderlyingErrorKey] as? NSError).map(cancelled) == true
    }
}

struct MenuView: View {
    @ObservedObject var state: MenuState
    private static func rows(_ l: [MenuEntry]) -> CGFloat { l.reduce(0) { h, e in if case .line = e.role { return h + 9 } else { return h + 29 } } }
    private static func main(_ s: MenuState) -> CGFloat { rows(s.main) + (s.strip.isEmpty ? 0 : 66) + 12 }
    private static func longest(_ s: MenuState) -> CGFloat { s.subs.values.map(rows).max() ?? 0 }
    /// With every submenu beside its own row.
    static func height(_ s: MenuState) -> CGFloat { max(main(s), main(s) + longest(s) - 60) }
    /// With the submenus slid up as far as needed.
    static func least(_ s: MenuState) -> CGFloat { max(main(s), longest(s) + 12) }
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            if state.subOnLeft { sub }
            card {
                if !state.strip.isEmpty {
                    HStack(spacing: 0) { ForEach(state.strip) { StripButton(entry: $0, state: state) } }.padding(.bottom, 4)
                    Theme.line.frame(height: 1).padding(.bottom, 4)
                }
                rows(state.main, main: true)
            }.frame(width: 264)
            if !state.subOnLeft { sub }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Theme.text)
    }
    @ViewBuilder private var sub: some View {
        if let o = state.open, let list = state.subs[o] {
            card { rows(list, main: false) }.frame(width: 230).padding(.top, offset(o))
        } else if state.subOnLeft { Color.clear.frame(width: 230, height: 1) }
    }
    private func offset(_ o: String) -> CGFloat {
        var y: CGFloat = state.strip.isEmpty ? 0 : 66
        for e in state.main {
            if case .submenu(let s) = e.role, s == state.parents[o] ?? o { break }
            if case .line = e.role { y += 9 } else { y += 29 }
        }
        // A submenu near the bottom opens upwards enough to stay whole.
        let own = (state.subs[o] ?? []).reduce(CGFloat(12)) { h, e in if case .line = e.role { return h + 9 } else { return h + 29 } }
        return max(0, min(y, (state.room > 0 ? state.room - 40 : MenuView.height(state) + 20) - own))
    }
    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0, content: c).padding(6)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.card).shadow(color: .black.opacity(0.24), radius: 9, y: 3))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.line))
    }
    private func rows(_ list: [MenuEntry], main: Bool) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { n, e in
            if case .line = e.role { Theme.line.frame(height: 1).padding(.vertical, 4) }
            else { MenuRow(entry: e, state: state, n: n, main: main) }
        }
    }
}
private struct StripButton: View {
    let entry: MenuEntry
    let state: MenuState
    @State private var over = false
    var body: some View {
        Button { state.choose(entry) } label: {
            VStack(spacing: 6) {
                Image(systemName: entry.symbol).font(.system(size: 14)).frame(height: 16)
                Text(entry.title).font(.system(size: 11))
            }.frame(maxWidth: .infinity).frame(height: 52).background(RoundedRectangle(cornerRadius: 5).fill(over ? Theme.hover : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(HandPointer(on: entry.enabled)).opacity(entry.enabled ? 1 : 0.35).onHover { over = $0 && entry.enabled }
    }
}
private struct MenuRow: View {
    let entry: MenuEntry
    @ObservedObject var state: MenuState
    let n: Int, main: Bool
    private var opens: String? { if case .submenu(let s) = entry.role { return s } else { return nil } }
    var body: some View {
        let lit = (main ? state.index == n && state.open == nil : state.subIndex == n) || (opens != nil && state.open.map { state.parents[$0] ?? $0 } == opens)
        Button { state.choose(entry) } label: {
            HStack(spacing: 9) {
                Group { if let i = entry.icon { Image(nsImage: i) } else if !entry.symbol.isEmpty { Image(systemName: entry.symbol).font(.system(size: 12.5)) } else { Color.clear } }.frame(width: 18, height: 16)
                Text(entry.title).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 6)
                if opens != nil { Image(systemName: "chevron.right").font(.system(size: 9)) } else { Text(entry.hint).font(.system(size: 11)).foregroundStyle(Theme.secondary) }
            }
            .padding(.horizontal, 8).frame(height: 29).background(RoundedRectangle(cornerRadius: 5).fill(lit ? Theme.hover : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(HandPointer(on: entry.enabled)).opacity(entry.enabled ? 1 : 0.4)
        .onHover { over in
            guard over else { return }
            if main { state.index = n; if let o = opens { state.open = o; state.subIndex = -1 } else if state.open != nil { state.open = nil } } else { state.subIndex = n }
        }
    }
}
