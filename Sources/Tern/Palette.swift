import AppKit
import SwiftUI

/// A command as the palette lists it.
struct PaletteEntry: Identifiable {
    let id: String
    var symbol = ""
    var icon: NSImage?
    let title: String
    /// Other words people use for it.
    var also = ""
    var hint = ""
    /// For something that is switched on and off.
    var on: Bool?
    let run: () -> Void

    /// How well typed words fit, 0 being best, and the letters to show in bold. Nil when they don't.
    func match(_ typed: String) -> (score: Int, bold: [Range<String.Index>])? {
        let words = typed.split(separator: " ").map(String.init), how: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        guard let first = words.first else { return (0, []) }
        if let r = title.range(of: words.joined(separator: " "), options: how.union(.anchored)) { return (0, [r]) }
        var starts: [String.Index] = []
        title.enumerateSubstrings(in: title.startIndex..., options: .byWords) { _, r, _, _ in starts.append(r.lowerBound) }
        // Every typed word begins a word of the title, in the same order.
        var bold: [Range<String.Index>] = [], left = starts[...]
        for w in words {
            guard let n = left.firstIndex(where: { title.range(of: w, options: how.union(.anchored), range: $0..<title.endIndex) != nil }) else { break }
            bold.append(title.range(of: w, options: how.union(.anchored), range: left[n]..<title.endIndex)!)
            left = left[(n + 1)...]
        }
        if bold.count == words.count { return (1, bold) }
        let others = also.split(separator: " ")
        if words.allSatisfy({ w in others.contains { $0.range(of: w, options: how.union(.anchored)) != nil } }) { return (2, []) }
        if first.count > 1, words.allSatisfy({ title.range(of: $0, options: how) != nil }) { return (3, words.compactMap { title.range(of: $0, options: how) }) }
        return nil
    }
}

/// A box over the window that finds any command by its name.
enum Palette {
    struct Section { let title: String; let entries: [PaletteEntry] }

    private static let looks: [Cmd: (String, String)] = [
        .newWindow: ("macwindow.badge.plus", ""), .newTab: ("plus.square", ""), .closeTab: ("xmark.square", ""), .reopenTab: ("arrow.uturn.left.square", ""),
        .newFolder: ("folder.badge.plus", "create make directory"), .newFile: ("doc.badge.plus", "create make"), .open: ("arrow.up.forward.app", "launch"),
        .showContents: ("shippingbox", "app"), .openInTab: ("plus.rectangle.on.rectangle", ""), .quickLook: ("eye", "preview"), .properties: ("info.circle", "get info details permissions"),
        .compress: ("archivebox", "zip archive"), .extract: ("archivebox", "unzip unpack archive"), .addToShelf: ("tray", "collect"), .terminal: ("terminal", "shell console"),
        .reveal: ("macwindow", "reveal"), .share: ("square.and.arrow.up", "send airdrop mail"), .undo: ("arrow.uturn.backward", ""), .redo: ("arrow.uturn.forward", ""),
        .cut: ("scissors", "move"), .copy: ("doc.on.doc", ""), .paste: ("clipboard", ""), .duplicate: ("plus.square.on.square", "copy"), .makeAlias: ("arrow.up.right", "alias shortcut symlink"),
        .rename: ("pencil", "name"), .batchRename: ("character.cursor.ibeam", "many"), .trash: ("trash", "delete remove"), .deleteForever: ("trash.slash", "remove erase"),
        .copyPath: ("link", "address location"), .selectAll: ("checklist", "everything"), .invertSelection: ("circle.lefthalf.filled", ""), .find: ("magnifyingglass", "find filter"),
        .findEverywhere: ("magnifyingglass", "find everywhere spotlight"), .details: ("list.bullet.rectangle", "view table"), .list: ("list.bullet", "view"), .icons: ("square.grid.2x2", "view grid"),
        .columns: ("rectangle.split.3x1", "view"), .photos: ("photo.on.rectangle", "view pictures images"), .toggleHidden: ("eye.slash", "hide dotfiles invisible"), .toggleSidebar: ("sidebar.left", "hide"),
        .toggleDetails: ("sidebar.right", "hide preview"), .split: ("rectangle.split.2x1", "two dual panes"), .sync: ("arrow.triangle.2.circlepath", ""), .compare: ("arrow.left.arrow.right", "difference"),
        .editLayout: ("slider.horizontal.3", "customize toolbar sidebar"), .refresh: ("arrow.clockwise", "reload"), .back: ("chevron.left", ""), .forward: ("chevron.right", ""),
        .up: ("arrow.up", "parent"), .home: ("house", "start"), .address: ("text.cursor", "path folder"), .nextTab: ("arrow.right.square", ""), .previousTab: ("arrow.left.square", ""),
        .otherPane: ("rectangle.righthalf.inset.filled", ""), .connect: ("server.rack", "network smb share"), .settings: ("gearshape", "preferences options theme colors"),
    ]
    static func symbol(_ c: Cmd) -> String { looks[c]?.0 ?? "" }

    /// Everything that works right now, in the order of the menus, then the person's own.
    static func entries(_ b: Browser) -> (all: [PaletteEntry], own: [PaletteEntry]) {
        let cmds = (Cmd.menus.flatMap { $0.1.flatMap { $0 } } + [.settings]).filter { $0 != .palette && b.can($0) }
        var all = cmds.map { c in
            PaletteEntry(id: c.rawValue, symbol: symbol(c), title: c == .undo ? "Undo \(History.shared.undoTitle ?? "")" : c == .redo ? "Redo \(History.shared.redoTitle ?? "")" : c.title,
                         also: looks[c]?.1 ?? "", hint: c.hint, on: b.isOn(c)) { b.perform(c) }
        }
        all.append(PaletteEntry(id: "keys", symbol: "keyboard", title: "Keyboard Shortcuts", also: "keys help") { MenuTarget.shared.keys() })
        all.append(PaletteEntry(id: "updates", symbol: "arrow.down.circle", title: "Check for Updates…", also: "new version") { MenuTarget.shared.updates() })
        let own = b.pane.showsHome && b.pane.selectedItems.isEmpty ? [] : Settings.shared.menuActions.filter { $0.on && $0.usable }.map { a in
            PaletteEntry(id: a.id.uuidString, symbol: a.symbol, icon: a.icon, title: a.name) { a.run(b) }
        }
        return (all, own)
    }

    static func sections(_ b: Browser, _ typed: String, from e: (all: [PaletteEntry], own: [PaletteEntry]), used: [String]) -> [Section] {
        let every = e.all + e.own
        if !typed.trimmingCharacters(in: .whitespaces).isEmpty {
            // Equal ones: those used last come first, the rest stay as in the menus.
            let found = every.enumerated().compactMap { n, x in x.match(typed).map { (x, $0.score, used.firstIndex(of: x.id) ?? 1000 + n) } }
            return [Section(title: "", entries: found.sorted { ($0.1, $0.2) < ($1.1, $1.2) }.map(\.0))]
        }
        let recent = Array(used.compactMap { id in every.first { $0.id == id } }.prefix(3)), items = b.pane.selectedItems
        let here: [Cmd] = items.isEmpty ? [.newFolder, .paste, .find, .refresh] : [.open, .quickLook, .extract, .rename, .batchRename, .duplicate, .compress, .copyPath]
        let place = here.compactMap { c in e.all.first { $0.id == c.rawValue } }.filter { x in !recent.contains { $0.id == x.id } }.prefix(4)
        let own = e.own.filter { x in !recent.contains { $0.id == x.id } }, shown = Set((recent + place + own).map(\.id))
        return [Section(title: "Used recently", entries: recent),
                Section(title: items.count == 1 ? "For \(items[0].name)" : items.isEmpty ? "For this folder" : "For \(items.count) items", entries: Array(place)),
                Section(title: "Your own", entries: own), Section(title: "All commands", entries: e.all.filter { !shown.contains($0.id) })].filter { !$0.entries.isEmpty }
    }

    // MARK: The window

    private(set) static var panel: NSPanel?
    private(set) static var state: PaletteState?
    private static var watching: [Any] = [], leaving: NSObjectProtocol?
    static let width: CGFloat = 480, edge: CGFloat = 30

    static func toggle(_ b: Browser) {
        if panel != nil { hide(); return }
        guard let w = b.window, w.attachedSheet == nil, NSApp.modalWindow == nil else { NSSound.beep(); return }
        InfoTip.shared.hide()
        let s = PaletteState(b)
        let area = w.contentLayoutRect, high = min(480, w.frame.height - 130)
        s.room = high - 86
        let p = Box(contentRect: NSRect(x: (w.frame.midX - width / 2 - edge).rounded(), y: w.frame.minY + area.maxY - 40 - high - edge, width: width + edge * 2, height: high + edge * 2),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.state = s
        p.title = "Command Palette"
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false // the card draws its own
        p.isReleasedWhenClosed = false
        p.appearance = w.appearance
        p.contentView = NSHostingView(rootView: PaletteView(state: s))
        panel = p
        state = s
        w.addChildWindow(p, ordered: .above)
        p.makeKey()
        watching = [
            // A click beside it only closes it, as with a menu.
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
                if e.window !== p { hide(); return nil }
                return e
            },
        ].compactMap { $0 }
        leaving = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in hide() }
    }
    static func hide() {
        watching.forEach(NSEvent.removeMonitor)
        watching = []
        if let l = leaving { NotificationCenter.default.removeObserver(l); leaving = nil }
        guard let p = panel else { return }
        panel = nil
        state = nil
        let w = p.parent
        w?.removeChildWindow(p)
        p.orderOut(nil)
        if NSApp.isActive { w?.makeKey() }
    }
    static func run(_ e: PaletteEntry) {
        let used = (Settings.shared.data.usedCommands ?? []).filter { $0 != e.id }
        Settings.shared.data.usedCommands = Array(([e.id] + used).prefix(8))
        hide()
        // It goes away first, so what the command opens gets the keyboard.
        DispatchQueue.main.async(execute: e.run)
    }

    private final class Box: NSPanel {
        weak var state: PaletteState?
        override var canBecomeKey: Bool { true }
        override func sendEvent(_ e: NSEvent) {
            // Return and the arrows belong to an input method while it's at work on a word.
            if e.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true, let s = state {
                switch e.keyCode {
                case 53: Palette.hide(); return
                case 36, 76: if !e.isARepeat, let x = s.current { Palette.run(x) }; return
                case 125: s.step(1); return
                case 126: s.step(-1); return
                case 48: return
                default: break
                }
            }
            super.sendEvent(e)
        }
        /// The window behind keeps its shortcuts to itself meanwhile; the text field has its editing keys.
        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            guard e.type == .keyDown, let c = Cmd.matching(Shortcut(event: e)) else { return super.performKeyEquivalent(with: e) }
            if c == .palette { Palette.hide(); return true }
            return ![.cut, .copy, .paste, .selectAll, .undo, .redo].contains(c) || super.performKeyEquivalent(with: e)
        }
    }
}

final class PaletteState: ObservableObject {
    private let browser: Browser
    private let known: (all: [PaletteEntry], own: [PaletteEntry]), used: [String]
    @Published var text = "" { didSet { if text != oldValue { fill() } } }
    @Published private(set) var sections: [Palette.Section] = []
    @Published var index = 0
    /// How tall the list may get.
    var room: CGFloat = 400
    /// Set while the keys move the mark, so the list follows it.
    private(set) var byKeys = false
    private var mouse = NSEvent.mouseLocation
    var flat: [PaletteEntry] { sections.flatMap(\.entries) }
    var current: PaletteEntry? { let f = flat; return f.indices.contains(index) ? f[index] : nil }

    init(_ b: Browser) {
        browser = b
        known = Palette.entries(b)
        used = Settings.shared.data.usedCommands ?? []
        fill()
    }
    private func fill() {
        sections = Palette.sections(browser, text, from: known, used: used)
        index = 0
        mouse = NSEvent.mouseLocation
    }
    func step(_ d: Int) {
        let n = flat.count
        guard n > 0 else { return }
        byKeys = true
        mouse = NSEvent.mouseLocation
        index = (index + d + n) % n
    }
    /// A row that merely slid under a resting pointer doesn't take the mark.
    func over(_ n: Int) {
        guard NSEvent.mouseLocation != mouse else { return }
        byKeys = false
        index = n
    }
}

struct PaletteView: View {
    @ObservedObject var state: PaletteState
    @FocusState private var typing: Bool
    private static let row: CGFloat = 32, head: CGFloat = 27
    private var tall: CGFloat { state.sections.reduce(12) { $0 + CGFloat($1.entries.count) * Self.row + ($1.title.isEmpty ? 0 : Self.head) } }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "command").font(.system(size: 15)).foregroundStyle(Theme.secondary)
                TextField("Type a command", text: $state.text).textFieldStyle(.plain).font(.system(size: 17)).focused($typing).accessibilityLabel("Command")
            }.padding(.horizontal, 17).frame(height: 50)
            Theme.line.frame(height: 1)
            if state.flat.isEmpty {
                Text("No command called “\(state.text)”").font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle).padding(.horizontal, 17).frame(height: 64)
            } else { list }
            Theme.line.frame(height: 1)
            HStack(spacing: 18) { Text("↩ Run"); Text("↑ ↓ Choose"); Text("esc Close"); Spacer() }
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).padding(.horizontal, 17).frame(height: 33)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 13))
        .background(RoundedRectangle(cornerRadius: 13).fill(Theme.card).shadow(color: .black.opacity(0.35), radius: 16, y: 7))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Theme.line))
        .frame(width: Palette.width).padding(Palette.edge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { typing = true }
    }
    private var list: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let starts = state.sections.reduce(into: [0]) { $0.append($0.last! + $1.entries.count) }
                    ForEach(Array(state.sections.enumerated()), id: \.element.title) { s, part in
                        if !part.title.isEmpty {
                            Text(part.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                                .padding(.horizontal, 11).padding(.top, 8).frame(height: Self.head, alignment: .center)
                        }
                        ForEach(Array(part.entries.enumerated()), id: \.element.id) { n, e in
                            PaletteRow(entry: e, typed: state.text, on: state.index == starts[s] + n, over: { state.over(starts[s] + n) }).frame(height: Self.row).id(e.id)
                        }
                    }
                }.padding(6)
            }
            .frame(height: min(tall, state.room))
            .onChange(of: state.index) { if state.byKeys, let c = state.current { reader.scrollTo(state.index == 0 ? state.flat[0].id : c.id) } }
            .onChange(of: state.text) { if let f = state.flat.first { reader.scrollTo(f.id, anchor: .top) } }
        }
    }
}
private struct PaletteRow: View {
    let entry: PaletteEntry
    let typed: String
    let on: Bool
    let over: () -> Void
    private var title: Text {
        var t = AttributedString(entry.title)
        for r in entry.match(typed)?.bold ?? [] { if let a = Range(r, in: t) { t[a].font = .system(size: 13, weight: .bold) } }
        return Text(t)
    }
    var body: some View {
        let ink = on ? Palette.onAccent : nil
        Button { Palette.run(entry) } label: {
            HStack(spacing: 10) {
                Group { if let i = entry.icon { Image(nsImage: i) } else { Image(systemName: entry.symbol).font(.system(size: 12.5)) } }.frame(width: 20, height: 16)
                title.font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if entry.on == true { Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).accessibilityLabel("On") }
                Text(entry.hint).font(.system(size: 11.5)).foregroundStyle(ink ?? Theme.secondary)
            }
            .foregroundStyle(ink ?? Theme.text)
            .padding(.horizontal, 11).frame(maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).modifier(Clickable()).onHover { if $0 { over() } }
    }
}
extension Palette {
    /// Black or white, whichever reads better on the accent color.
    static var onAccent: Color {
        guard let c = Theme.nsAccent.usingColorSpace(.sRGB) else { return .white }
        func light(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * light(c.redComponent) + 0.7152 * light(c.greenComponent) + 0.0722 * light(c.blueComponent) > 0.4 ? .black : .white
    }
}
