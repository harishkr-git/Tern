import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// An entry the person adds to the right-click menu, such as "Open Terminal here" or "Open in Visual Studio Code".
struct MenuAction: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case app, command
        /// Was "Git Bash here" at first. The saved word stays, as a settings file with an unknown one can't be read at all.
        case terminal = "gitBash"
    }
    var id = UUID()
    var kind: Kind
    var name: String
    /// The app's path, or what to type in Terminal.
    var target = ""
    var on = true

    static func app(_ path: String) -> MenuAction { MenuAction(kind: .app, name: "Open in \(Paths.stem(Paths.name(path)))", target: path) }
    static let terminal = MenuAction(kind: .terminal, name: "Open Terminal here")
    /// Entries saved as "Git Bash here" take the new name; one the person chose stays.
    var renewed: MenuAction {
        var a = self
        if kind == .terminal, name == "Git Bash here" { a.name = MenuAction.terminal.name }
        return a
    }

    /// Editors and terminals worth offering, as far as they are on this Mac.
    static var known: [String] {
        ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.sublimetext.4", "dev.zed.Zed", "com.apple.dt.Xcode", "com.jetbrains.intellij", "com.jetbrains.pycharm",
         "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "com.github.GitHubClient", "com.DanPristupov.Fork"]
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
    }
    /// What the menu has until the person changes it: only what every Mac has. Other apps are offered under "Add an app".
    static let standard = [terminal]

    var icon: NSImage? {
        guard kind == .app, usable else { return nil }
        let i = NSWorkspace.shared.icon(forFile: target)
        i.size = NSSize(width: 16, height: 16)
        return i
    }
    var symbol: String { kind == .app ? "app.dashed" : kind == .command ? "chevron.left.forwardslash.chevron.right" : "terminal" }
    var usable: Bool {
        switch kind {
        case .app: return Paths.exists(target)
        case .command: return !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .terminal: return true
        }
    }

    /// An app gets the selected items, or the folder itself when nothing is selected. A command runs in the selected folder, or the one that is open.
    func run(_ b: Browser) {
        if kind == .terminal { b.perform(.terminal); return }
        let p = b.pane, items = p.selectedItems, dir = p.target
        let failed = { (e: Error) in DispatchQueue.main.async { b.message = "“\(name)” didn’t work. \(e.localizedDescription)" } }
        if kind == .app {
            let urls = items.isEmpty ? [URL(fileURLWithPath: dir, isDirectory: true)] : items.map(\.url)
            NSWorkspace.shared.open(urls, withApplicationAt: URL(fileURLWithPath: target), configuration: NSWorkspace.OpenConfiguration()) { _, e in if let e { failed(e) } }
            return
        }
        do {
            let file = try MenuAction.write(script(in: items.count == 1 && items[0].browsable ? items[0].path : dir, files: items.map(\.path)))
            guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
            NSWorkspace.shared.open([file], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, e in if let e { failed(e) } }
        } catch { failed(error) }
    }

    // MARK: Terminal

    private static func write(_ text: String) throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("tern-\(UUID().uuidString.prefix(8)).command")
        try Data(text.utf8).write(to: u)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: u.path)
        return u
    }
    private static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    /// Terminal runs this file, which removes itself first. The window stays open afterwards, in the same folder.
    func script(in dir: String, files: [String]) -> String {
        """
        #!/bin/zsh
        rm -f -- "$0"
        cd -- \(MenuAction.quoted(dir)) || exec "${SHELL:-/bin/zsh}" -l
        set -- \(files.map(MenuAction.quoted).joined(separator: " "))
        clear
        \(target)
        exec "${SHELL:-/bin/zsh}" -l

        """
    }
}

/// The settings page where the entries are added, named, ordered and removed.
struct MenuActionsPage: View {
    @ObservedObject var settings = Settings.shared
    private var list: [MenuAction] { settings.menuActions }
    var body: some View {
        HStack {
            Text("Your own entries in the right-click menu, for folders, files and empty space.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            Spacer()
            Button("Reset") { settings.data.menuActions = nil }.modifier(Clickable()).disabled(settings.data.menuActions == nil)
        }
        VStack(spacing: 0) {
            if list.isEmpty { Text("Nothing added yet.").font(.system(size: 13)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).frame(height: 52) }
            ForEach(Array(list.enumerated()), id: \.element.id) { n, a in
                if n > 0 { Theme.line.frame(height: 1) }
                row(a, n)
            }
        }.background(RoundedRectangle(cornerRadius: 8).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
        HStack(spacing: 8) {
            Menu("Add an app") {
                ForEach(MenuAction.known.filter { k in !list.contains { $0.target == k } }, id: \.self) { p in Button(Paths.stem(Paths.name(p))) { add(.app(p)) } }
                Divider()
                Button("Choose another app…", action: choose)
            }.fixedSize().modifier(Clickable())
            Button("Add a command") { add(MenuAction(kind: .command, name: "New command")) }.modifier(Clickable())
            if !list.contains(where: { $0.kind == .terminal }) { Button("Add Terminal") { add(.terminal) }.modifier(Clickable()) }
        }.padding(.top, 4)
        Text("An app opens the selected files, or the folder. A command runs in Terminal, in that folder; write \"$@\" where the selected files should go.\nExample: \(Text("du -sh \"$@\"").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.text)) shows how much space the selected files take.")
            .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
    }
    private func row(_ a: MenuAction, _ n: Int) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: bind(a, \.on)).labelsHidden().toggleStyle(.checkbox).modifier(Clickable()).accessibilityLabel("Show \(a.name)").help("Show in the menu")
            Group { if let i = a.icon { Image(nsImage: i) } else { Image(systemName: a.symbol).font(.system(size: 13)) } }.frame(width: 20)
            TextField("Name", text: bind(a, \.name)).textFieldStyle(.roundedBorder).frame(width: 200)
            switch a.kind {
            case .command: TextField("Type a command", text: bind(a, \.target)).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
            case .app: Text(a.usable ? Paths.name(a.target) : "\(Paths.name(a.target)) isn’t there any more").font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            case .terminal: Text("Terminal, in that folder").font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                IconButton(symbol: "chevron.up", help: "Move up", disabled: n == 0, size: 11) { edit { $0.swapAt(n, n - 1) } }
                IconButton(symbol: "chevron.down", help: "Move down", disabled: n == list.count - 1, size: 11) { edit { $0.swapAt(n, n + 1) } }
                IconButton(symbol: "trash", help: "Remove", size: 11) { edit { $0.removeAll { $0.id == a.id } } }
            }
        }.padding(.horizontal, 14).frame(height: 46)
    }
    private func edit(_ change: (inout [MenuAction]) -> Void) { var l = list; change(&l); settings.data.menuActions = l }
    private func add(_ a: MenuAction) { edit { $0.append(a) } }
    private func bind<T>(_ a: MenuAction, _ k: WritableKeyPath<MenuAction, T>) -> Binding<T> {
        Binding(get: { (list.first { $0.id == a.id } ?? a)[keyPath: k] }, set: { v in edit { l in if let n = l.firstIndex(where: { $0.id == a.id }) { l[n][keyPath: k] = v } } })
    }
    private func choose() {
        let o = NSOpenPanel()
        o.directoryURL = URL(fileURLWithPath: "/Applications")
        o.allowedContentTypes = [.application]
        if o.runModal() == .OK, let p = o.url?.path { add(.app(p)) }
    }
}
