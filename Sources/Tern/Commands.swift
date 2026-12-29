import AppKit

struct Shortcut: Equatable {
    var key: String
    var cmd = false, shift = false, opt = false, ctrl = false

    init?(_ text: String) {
        let parts = text.split(separator: "+", omittingEmptySubsequences: true).map(String.init)
        guard let last = parts.last else { return nil }
        key = last
        for p in parts.dropLast() {
            switch p {
            case "cmd": cmd = true
            case "shift": shift = true
            case "opt": opt = true
            case "ctrl": ctrl = true
            default: return nil
            }
        }
    }

    private static let codes: [UInt16: String] = [
        36: "return", 76: "return", 48: "tab", 49: "space", 51: "delete", 53: "escape", 117: "forwarddelete",
        123: "left", 124: "right", 125: "down", 126: "up", 115: "home", 119: "end",
        122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6", 98: "f7", 100: "f8", 101: "f9", 109: "f10",
    ]
    init(event e: NSEvent) {
        if let k = Shortcut.codes[e.keyCode] {
            key = k
        } else {
            // The unshifted character, so ⇧⌘. is "." and not ">".
            key = (e.characters(byApplyingModifiers: []) ?? e.charactersIgnoringModifiers ?? "").lowercased()
            if key == "+" { key = "plus" }
        }
        let f = e.modifierFlags
        cmd = f.contains(.command); shift = f.contains(.shift); opt = f.contains(.option); ctrl = f.contains(.control)
    }

    var stored: String { (cmd ? "cmd+" : "") + (shift ? "shift+" : "") + (opt ? "opt+" : "") + (ctrl ? "ctrl+" : "") + key }
    var flags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if cmd { f.insert(.command) }
        if shift { f.insert(.shift) }
        if opt { f.insert(.option) }
        if ctrl { f.insert(.control) }
        return f
    }
    /// Only shortcuts with ⌘ or ⌃ go in the menu bar; plain keys would take letters away from text fields.
    var menuKey: String? {
        guard cmd || ctrl else { return nil }
        func fn(_ c: Int) -> String { String(UnicodeScalar(UInt32(c))!) }
        switch key {
        case "return": return "\r"
        case "tab": return "\t"
        case "space": return " "
        case "delete": return "\u{8}"
        case "escape": return "\u{1b}"
        case "up": return fn(NSUpArrowFunctionKey)
        case "down": return fn(NSDownArrowFunctionKey)
        case "left": return fn(NSLeftArrowFunctionKey)
        case "right": return fn(NSRightArrowFunctionKey)
        case "plus": return "+"
        default: return key.count == 1 ? (shift ? key.uppercased() : key) : nil
        }
    }
    var label: String {
        let names = ["return": "↩", "tab": "⇥", "space": "Space", "delete": "⌫", "forwarddelete": "⌦", "escape": "esc",
                     "up": "↑", "down": "↓", "left": "←", "right": "→", "plus": "+"]
        return (ctrl ? "⌃" : "") + (opt ? "⌥" : "") + (shift ? "⇧" : "") + (cmd ? "⌘" : "") + (names[key] ?? key.uppercased())
    }
}

enum Cmd: String, CaseIterable {
    case newWindow, newTab, closeTab, reopenTab, newFolder, newFile, open, showContents, openInTab, quickLook, properties
    case compress, extract, addToShelf, terminal, reveal, share
    case undo, redo, cut, copy, paste, duplicate, makeAlias, rename, batchRename, trash, deleteForever, copyPath, selectAll, invertSelection
    case find, findEverywhere
    case details, list, icons, columns, photos, toggleHidden, toggleSidebar, toggleDetails, split, sync, compare, editLayout, refresh
    case back, forward, up, home, address, nextTab, previousTab, otherPane, connect
    case settings

    var title: String {
        switch self {
        case .newWindow: return "New Window"
        case .newTab: return "New Tab"
        case .closeTab: return "Close Tab"
        case .reopenTab: return "Reopen Closed Tab"
        case .newFolder: return "New Folder"
        case .newFile: return "New Text File"
        case .open: return "Open"
        case .showContents: return "Show Package Contents"
        case .openInTab: return "Open in New Tab"
        case .quickLook: return "Quick Look"
        case .properties: return "Properties"
        case .compress: return "Compress"
        case .extract: return "Extract Here"
        case .addToShelf: return "Add to Shelf"
        case .terminal: return "Open in Terminal"
        case .reveal: return "Show in Finder"
        case .share: return "Share…"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .cut: return "Cut"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .duplicate: return "Duplicate"
        case .makeAlias: return "Make Link"
        case .rename: return "Rename"
        case .batchRename: return "Batch Rename…"
        case .trash: return "Move to Trash"
        case .deleteForever: return "Delete Permanently…"
        case .copyPath: return "Copy Path"
        case .selectAll: return "Select All"
        case .invertSelection: return "Invert Selection"
        case .find: return "Search This Folder"
        case .findEverywhere: return "Search This Mac"
        case .details: return "Details"
        case .list: return "List"
        case .icons: return "Icons"
        case .columns: return "Columns"
        case .photos: return "Photos"
        case .toggleHidden: return "Show Hidden Files"
        case .toggleSidebar: return "Show Sidebar"
        case .toggleDetails: return "Show Details Pane"
        case .split: return "Split View"
        case .sync: return "Browse Both Panes in Sync"
        case .compare: return "Compare Panes"
        case .editLayout: return "Edit Layout"
        case .refresh: return "Refresh"
        case .back: return "Back"
        case .forward: return "Forward"
        case .up: return "Up One Folder"
        case .home: return "Home"
        case .address: return "Go to Address…"
        case .nextTab: return "Next Tab"
        case .previousTab: return "Previous Tab"
        case .otherPane: return "Switch to Other Pane"
        case .connect: return "Connect to Server…"
        case .settings: return "Settings…"
        }
    }

    var standard: String {
        switch self {
        case .newWindow: return "cmd+n"
        case .newTab: return "cmd+t"
        case .closeTab: return "cmd+w"
        case .reopenTab: return "cmd+shift+t"
        case .newFolder: return "cmd+shift+n"
        case .newFile: return "cmd+opt+n"
        case .open: return "return"
        case .openInTab: return "cmd+return"
        case .quickLook: return "space"
        case .properties: return "cmd+i"
        case .addToShelf: return "cmd+shift+a"
        case .undo: return "cmd+z"
        case .redo: return "cmd+shift+z"
        case .cut: return "cmd+x"
        case .copy: return "cmd+c"
        case .paste: return "cmd+v"
        case .duplicate: return "cmd+d"
        case .rename: return "f2"
        case .batchRename: return "shift+f2"
        case .trash: return "cmd+delete"
        case .deleteForever: return "cmd+opt+delete"
        case .copyPath: return "cmd+opt+c"
        case .selectAll: return "cmd+a"
        case .invertSelection: return "cmd+shift+i"
        case .find: return "cmd+f"
        case .findEverywhere: return "cmd+shift+f"
        case .details: return "cmd+1"
        case .list: return "cmd+2"
        case .icons: return "cmd+3"
        case .columns: return "cmd+4"
        case .photos: return "cmd+5"
        case .toggleHidden: return "cmd+shift+."
        case .toggleSidebar: return "cmd+opt+s"
        case .toggleDetails: return "cmd+opt+p"
        case .split: return "cmd+\\"
        case .refresh: return "cmd+r"
        case .back: return "cmd+["
        case .forward: return "cmd+]"
        case .up: return "cmd+up"
        case .home: return "cmd+shift+h"
        case .address: return "cmd+l"
        case .nextTab: return "ctrl+tab"
        case .previousTab: return "ctrl+shift+tab"
        case .otherPane: return "f6"
        case .connect: return "cmd+k"
        case .settings: return "cmd+,"
        default: return ""
        }
    }

    var shortcut: Shortcut? { Shortcut(Settings.shared.data.shortcuts[rawValue] ?? standard) }
    var hint: String { shortcut?.label ?? "" }
    static func matching(_ s: Shortcut) -> Cmd? { allCases.first { $0.shortcut == s } }

    static let menus: [(String, [[Cmd]])] = [
        ("File", [[.newWindow, .newTab, .newFolder, .newFile], [.open, .showContents, .openInTab, .quickLook, .properties],
                  [.compress, .extract, .addToShelf, .share], [.terminal, .reveal], [.closeTab, .reopenTab]]),
        ("Edit", [[.undo, .redo], [.cut, .copy, .paste, .duplicate, .makeAlias, .copyPath], [.rename, .batchRename],
                  [.trash, .deleteForever], [.selectAll, .invertSelection], [.find, .findEverywhere]]),
        ("View", [[.details, .list, .icons, .columns, .photos], [.toggleHidden, .toggleSidebar, .toggleDetails],
                  [.split, .sync, .compare], [.editLayout, .refresh]]),
        ("Go", [[.back, .forward, .up, .home, .address], [.nextTab, .previousTab, .otherPane], [.connect]]),
    ]
}

final class MenuTarget: NSObject, NSMenuItemValidation {
    static let shared = MenuTarget()

    static func build() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String) -> NSMenu {
            let item = NSMenuItem(), menu = NSMenu(title: title)
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        func command(_ c: Cmd) -> NSMenuItem {
            let i = NSMenuItem(title: c.title, action: #selector(MenuTarget.run(_:)), keyEquivalent: "")
            i.target = shared
            i.representedObject = c.rawValue
            if let s = c.shortcut, let k = s.menuKey { i.keyEquivalent = k; i.keyEquivalentModifierMask = s.flags }
            return i
        }
        let app = add("Tern")
        func own(_ m: NSMenu, _ title: String, _ s: Selector, _ key: String = "", _ page: URL? = nil) {
            let i = m.addItem(withTitle: title, action: s, keyEquivalent: key)
            i.target = shared
            i.representedObject = page
        }
        own(app, "About Tern", #selector(about))
        own(app, "Check for Updates…", #selector(updates))
        app.addItem(.separator())
        app.addItem(command(.settings))
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Tern", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Tern", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for (title, groups) in Cmd.menus {
            let m = add(title)
            for (i, g) in groups.enumerated() {
                if i > 0 { m.addItem(.separator()) }
                g.forEach { m.addItem(command($0)) }
            }
        }
        let window = add("Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window
        let help = add("Help")
        own(help, "Tern Help", #selector(web(_:)), "?", Updates.project)
        own(help, "Keyboard Shortcuts", #selector(keys))
        help.addItem(.separator())
        own(help, "Release Notes", #selector(web(_:)), "", Updates.releases)
        own(help, "Report a Problem…", #selector(web(_:)), "", Updates.problems)
        help.addItem(.separator())
        own(help, "Check for Updates…", #selector(updates))
        own(help, "About Tern", #selector(about))
        NSApp.helpMenu = help // macOS adds its search field, which finds any menu command
        return main
    }

    static func dock() -> NSMenu {
        let m = NSMenu(), places = Settings.shared.data.favorites
        if places.isEmpty { return m }
        m.addItem(withTitle: "Favorites", action: nil, keyEquivalent: "")
        for p in places {
            let i = m.addItem(withTitle: Settings.shared.favoriteName(p), action: #selector(place(_:)), keyEquivalent: "")
            i.target = shared
            i.representedObject = p
        }
        return m
    }
    @objc private func place(_ sender: NSMenuItem) { if let p = sender.representedObject as? String { App.shared.show(p) } }

    private func settings(_ page: SettingsView.Page) {
        let b = App.shared.activeBrowser ?? App.shared.openWindow(tabs: nil)
        b.window?.makeKeyAndOrderFront(nil) // it may be in the Dock
        b.settingsPage = page
        b.showSettings = true
    }
    @objc private func about() { settings(.about) }
    @objc private func keys() { settings(.keys) }
    @objc private func updates() { settings(.about); Updates.shared.check() }
    @objc private func web(_ sender: NSMenuItem) { if let u = sender.representedObject as? URL { NSWorkspace.shared.open(u) } }

    @objc func run(_ sender: NSMenuItem) {
        if let c = (sender.representedObject as? String).flatMap(Cmd.init) { run(c, sender) }
    }
    /// Runs the command whose shortcut is exactly these keys. Left to itself, the menu bar can take ⌘A for ⇧⌘A.
    func handle(_ e: NSEvent) -> Bool {
        let s = Shortcut(event: e)
        guard e.type == .keyDown, s.menuKey != nil, let c = Cmd.matching(s) else { return false }
        if allowed(c) { run(c, nil) } else { NSSound.beep() }
        return true
    }
    private func allowed(_ c: Cmd) -> Bool {
        if NSApp.keyWindow?.firstResponder is NSTextView, [.cut, .copy, .paste, .selectAll, .undo, .redo, .trash].contains(c) { return true }
        return App.shared.activeBrowser?.can(c) ?? [.newWindow, .newTab, .settings].contains(c)
    }
    private func run(_ c: Cmd, _ sender: Any?) {
        // Text fields keep the usual editing keys.
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            let standard: [Cmd: Selector] = [.cut: #selector(NSText.cut(_:)), .copy: #selector(NSText.copy(_:)), .paste: #selector(NSText.paste(_:)),
                                             .selectAll: #selector(NSText.selectAll(_:)), .undo: Selector(("undo:")), .redo: Selector(("redo:")),
                                             .trash: #selector(NSResponder.deleteToBeginningOfLine(_:)), .up: #selector(NSResponder.moveToBeginningOfDocument(_:))]
            if let s = standard[c] { NSApp.sendAction(s, to: c == .undo || c == .redo ? nil : text, from: sender); return }
        }
        if c == .newWindow { App.shared.openWindow(tabs: nil); return }
        (App.shared.activeBrowser ?? App.shared.openWindow(tabs: nil)).perform(c)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let c = (item.representedObject as? String).flatMap(Cmd.init) else { return true }
        guard let b = App.shared.activeBrowser else { return [.newWindow, .newTab, .settings].contains(c) }
        let d = Settings.shared.data
        switch c {
        case .toggleHidden: item.state = d.showHidden ? .on : .off
        case .toggleSidebar: item.state = d.showSidebar ? .on : .off
        case .toggleDetails: item.state = d.showDetails ? .on : .off
        case .split: item.state = b.tab.panes.count > 1 ? .on : .off
        case .sync: item.state = b.tab.sync ? .on : .off
        case .compare: item.state = b.tab.compare ? .on : .off
        case .undo: item.title = History.shared.undoTitle.map { "Undo \($0)" } ?? "Undo"
        case .redo: item.title = History.shared.redoTitle.map { "Redo \($0)" } ?? "Redo"
        default: break
        }
        return allowed(c)
    }
}
