import AppKit
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

struct PropertiesSheet: View {
    let items: [FileItem]
    let done: () -> Void
    @State private var total: String?
    @State private var hash: String?
    @State private var hashing = false
    var body: some View {
        let one = items.count == 1 ? items[0] : nil
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: Theme.icon(one?.kind ?? .other, size: 30)).frame(width: 40)
                Text(one?.name ?? Fmt.count(items.count, "item")).font(.system(size: 15, weight: .semibold)).textSelection(.enabled).lineLimit(3)
            }
            Divider()
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
                if let one {
                    row("Type", one.typeName)
                    row("Location", Paths.parent(one.path))
                }
                row("Size", total ?? "Counting…")
                if let one {
                    row("Created", one.created.formatted(date: .long, time: .standard))
                    row("Modified", one.modified.formatted(date: .long, time: .standard))
                    row("Permissions", permissions(one.path))
                    if !one.isDir {
                        GridRow {
                            Text("SHA-256").foregroundStyle(Theme.secondary)
                            if let hash { Text(hash).font(.system(size: 11, design: .monospaced)).textSelection(.enabled) }
                            else {
                                Button(hashing ? "Calculating…" : "Calculate") {
                                    hashing = true
                                    Task { hash = await Task.detached { sha256(one.path) }.value ?? "Couldn't read the file"; hashing = false }
                                }.modifier(Clickable()).disabled(hashing)
                            }
                        }
                    }
                }
            }.font(.system(size: 12.5))
            HStack { Spacer(); Button("Done", action: done).modifier(Clickable()).keyboardShortcut(.defaultAction) }
        }
        .padding(22).frame(width: 460)
        .task {
            let list = items
            let r = await Task.detached { () -> (Int, Int64) in
                var f = 0, b: Int64 = 0
                for i in list { if i.isDir { let s = FolderSize.measure(i.path); f += s.files; b += s.bytes } else { f += 1; b += i.size } }
                return (f, b)
            }.value
            total = "\(Fmt.size(r.1)) (\(r.1.formatted()) bytes)" + (list.contains(where: \.isDir) || list.count > 1 ? ", \(Fmt.count(r.0, "file"))" : "")
        }
    }
    private func row(_ a: String, _ b: String) -> some View { GridRow { Text(a).foregroundStyle(Theme.secondary); Text(b).textSelection(.enabled) } }
    private func permissions(_ p: String) -> String {
        guard let a = try? FileManager.default.attributesOfItem(atPath: p), let m = a[.posixPermissions] as? Int else { return "Unknown" }
        let bits = "rwxrwxrwx".enumerated().map { m & (256 >> $0.offset) != 0 ? String($0.element) : "-" }.joined()
        return "\(bits), owned by \(a[.ownerAccountName] as? String ?? "unknown")"
    }
}
private func sha256(_ path: String) -> String? {
    guard let f = FileHandle(forReadingAtPath: path) else { return nil }
    var h = SHA256()
    while let d = try? f.read(upToCount: 4 << 20), !d.isEmpty { h.update(data: d) }
    return h.finalize().map { String(format: "%02x", $0) }.joined()
}

enum BatchNamer {
    /// `{name}` is the old name, `{n}` a counter ({nnn} pads it with zeros) and `{date}` the day it was changed.
    static func names(_ items: [FileItem], pattern: String, find: String, replace: String, start: Int) -> [String] {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        return items.enumerated().map { k, i in
            let ext = i.browsable || i.ext.isEmpty ? "" : "." + (i.name as NSString).pathExtension
            var old = i.browsable ? i.name : Paths.stem(i.name)
            if !find.isEmpty { old = old.replacingOccurrences(of: find, with: replace) }
            var s = pattern.isEmpty ? "{name}" : pattern
            while let r = s.range(of: "\\{n+\\}", options: .regularExpression) {
                s.replaceSubrange(r, with: String(format: "%0\(s[r].count - 2)d", start + k))
            }
            s = s.replacingOccurrences(of: "{date}", with: day.string(from: i.modified))
            return s.replacingOccurrences(of: "{name}", with: old) + ext
        }
    }
}
struct BatchRenameSheet: View {
    let items: [FileItem]
    let done: () -> Void
    @State private var pattern = "{name}"
    @State private var find = ""
    @State private var replace = ""
    @State private var start = 1
    var body: some View {
        let names = BatchNamer.names(items, pattern: pattern, find: find, replace: replace, start: start)
        let twice = Set(Dictionary(grouping: zip(items, names).map { (Paths.parent($0.path) + "/" + $1).lowercased() }, by: { $0 }).filter { $1.count > 1 }.keys)
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename \(Fmt.count(items.count, "item"))").font(.system(size: 15, weight: .semibold))
            Form {
                TextField("New name", text: $pattern)
                TextField("Find", text: $find)
                TextField("Replace with", text: $replace)
                Stepper("Start counting at \(start)", value: $start, in: 0...99999)
            }
            Text("{name} is the old name, {n} or {nnn} a counter, {date} the day it was changed.").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            List(Array(zip(items, names).enumerated()), id: \.offset) { _, p in
                HStack {
                    Text(p.0.name).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right").font(.system(size: 9))
                    Text(p.1).foregroundStyle(twice.contains((Paths.parent(p.0.path) + "/" + p.1).lowercased()) ? Color.red : Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                }.lineLimit(1).truncationMode(.middle).font(.system(size: 12))
            }.frame(height: 220)
            HStack {
                if !twice.isEmpty { Text("Some names would be the same.").foregroundStyle(.red).font(.system(size: 12)) }
                Spacer()
                Button("Cancel", action: done).modifier(Clickable()).keyboardShortcut(.cancelAction)
                Button("Rename") {
                    let pairs = zip(items, names).map { (path: $0.path, name: $1) }
                    done()
                    JobCenter.shared.start("Renaming \(Fmt.count(pairs.count, "item"))") { Ops.rename(pairs, job: $0) }
                }.modifier(Clickable()).keyboardShortcut(.defaultAction).disabled(!twice.isEmpty)
            }
        }.padding(22).frame(width: 560)
    }
}

struct ConnectSheet: View {
    let done: (String?) -> Void
    @State private var address = "smb://"
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect to a server").font(.system(size: 15, weight: .semibold))
            TextField("smb://server/share", text: $address).onSubmit { done(address) }
            Text("Windows and Mac shares (smb), WebDAV (https), NFS and FTP. macOS asks for the name and password.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            HStack { Spacer(); Button("Cancel") { done(nil) }.modifier(Clickable()).keyboardShortcut(.cancelAction); Button("Connect") { done(address) }.modifier(Clickable()).keyboardShortcut(.defaultAction) }
        }.padding(22).frame(width: 420)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var settings = Settings.shared
    enum Page: String, CaseIterable { case look = "Theme and color", general = "General", menu = "Right-click menu", keys = "Keyboard", about = "About" }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Page.allCases, id: \.self) { p in
                    Button { browser.settingsPage = p } label: {
                        Text(p.rawValue).font(.system(size: 13, weight: browser.settingsPage == p ? .semibold : .regular))
                            .padding(.horizontal, 12).frame(height: 30).background(RoundedRectangle(cornerRadius: 6).fill(browser.settingsPage == p ? Theme.selection : .clear)).contentShape(Rectangle())
                    }.buttonStyle(.plain).modifier(Clickable())
                }
                Spacer()
                IconButton(symbol: "xmark", help: "Close settings", size: 11) { browser.showSettings = false }
            }.padding(.horizontal, 14).frame(height: 48)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch browser.settingsPage {
                    case .look: look
                    case .general: general
                    case .menu: MenuActionsPage()
                    case .keys: ShortcutsPage()
                    case .about: about
                    }
                }.frame(maxWidth: 720, alignment: .leading).padding(20).frame(maxWidth: .infinity)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func card<C: View>(_ symbol: String, _ title: String, _ note: String? = nil, @ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 20).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13.5))
                if let note { Text(note).font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
                c()
            }
            Spacer(minLength: 0)
        }.padding(16).background(RoundedRectangle(cornerRadius: 8).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
    }

    @ViewBuilder private var look: some View {
        card("circle.lefthalf.filled", "Theme") {
            HStack(spacing: 12) {
                ForEach(ThemeMode.allCases, id: \.self) { m in
                    Button { settings.data.theme = m } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: 0) {
                                if m != .dark { mini(Color(nsColor: NSColor(hex: "f4f4f6")), Color(nsColor: NSColor(hex: "dcd8df"))) }
                                if m != .light { mini(Color(nsColor: NSColor(hex: "1c1c1e")), Color(nsColor: NSColor(hex: "34322f"))) }
                            }.frame(width: 96, height: 60).clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(settings.data.theme == m ? Theme.accent : Theme.line, lineWidth: settings.data.theme == m ? 2 : 1))
                            Text(m.rawValue).font(.system(size: 12, weight: settings.data.theme == m ? .semibold : .regular))
                        }
                    }.buttonStyle(.plain).modifier(Clickable()).accessibilityAddTraits(settings.data.theme == m ? .isSelected : [])
                }
            }.padding(.top, 8)
        }
        card("moon", "Dark style", "Used with Dark and System") {
            Picker("", selection: $settings.data.darkStyle) { ForEach(DarkStyle.allCases, id: \.self) { Text($0.rawValue) } }.labelsHidden().fixedSize().modifier(Clickable()).padding(.top, 4)
        }
        card("drop", "Accent color", "Selection, focus and buttons") {
            HStack(spacing: 11) {
                ForEach(accents.indices, id: \.self) { n in
                    let c = Color(nsColor: NSColor(hex: Theme.dark ? accents[n].dark : accents[n].light))
                    Button { settings.data.accent = n } label: {
                        Circle().fill(c).frame(width: 22, height: 22).padding(3).overlay(Circle().stroke(settings.data.accent == n ? c : .clear, lineWidth: 2))
                    }.buttonStyle(.plain).modifier(Clickable()).help(accents[n].name).accessibilityLabel(accents[n].name).accessibilityAddTraits(settings.data.accent == n ? .isSelected : [])
                }
            }.padding(.top, 6)
            Text(accents[min(settings.data.accent, accents.count - 1)].name).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
        }
        card("macwindow", "Window background", "Behind the sidebar and the top bar") {
            HStack {
                Picker("", selection: $settings.data.backdrop) { ForEach(Backdrop.allCases, id: \.self) { Text($0.rawValue) } }.labelsHidden().fixedSize().modifier(Clickable())
                if settings.data.backdrop == .image {
                    Button("Choose picture…") {
                        let o = NSOpenPanel()
                        o.allowedContentTypes = [.image]
                        if o.runModal() == .OK { settings.data.backgroundImage = o.url?.path }
                    }.modifier(Clickable())
                    if let p = settings.data.backgroundImage { Text(Paths.name(p)).font(.system(size: 12)).foregroundStyle(Theme.secondary) }
                }
            }.padding(.top, 4)
        }
    }
    private func mini(_ page: Color, _ side: Color) -> some View {
        HStack(spacing: 0) {
            side.frame(maxWidth: 18)
            ZStack(alignment: .topLeading) { page; VStack(alignment: .leading, spacing: 5) { ForEach(0..<4, id: \.self) { n in Capsule().fill(n == 1 ? Theme.accent : Color.gray.opacity(0.45)).frame(width: 24, height: 4) } }.padding(8) }
        }
    }

    @ViewBuilder private var general: some View {
        card("doc", "Files") {
            Toggle("Show hidden files", isOn: $settings.data.showHidden).modifier(Clickable())
            Toggle("Show file name extensions", isOn: $settings.data.showExtensions).modifier(Clickable())
            Toggle("Open with a single click", isOn: $settings.data.singleClick).modifier(Clickable())
            Toggle("Underline names under the pointer", isOn: Binding(get: { settings.data.underlineNames ?? true }, set: { settings.data.underlineNames = $0 }))
                .modifier(Clickable()).disabled(!settings.data.singleClick).padding(.leading, 20)
            Toggle("Ask before moving to the Trash", isOn: $settings.data.confirmTrash).modifier(Clickable())
        }.toggleStyle(.checkbox).font(.system(size: 13))
        card("macwindow", "Window") {
            Toggle("Bring back my tabs when Tern starts", isOn: $settings.data.restoreTabs).modifier(Clickable())
            Toggle("Show the sidebar", isOn: $settings.data.showSidebar).modifier(Clickable())
            Toggle("Show the details pane", isOn: $settings.data.showDetails).modifier(Clickable())
            HStack {
                Button("Edit layout") { browser.showSettings = false; browser.editing = true }.modifier(Clickable())
                Button("Reset layout") {
                    let d = SettingsData()
                    settings.data.tools = d.tools; settings.data.hiddenTools = d.hiddenTools
                    settings.data.sections = d.sections; settings.data.hiddenSections = d.hiddenSections
                    settings.data.favorites = d.favorites
                }.modifier(Clickable())
            }.padding(.top, 6)
        }.toggleStyle(.checkbox).font(.system(size: 13))
        card("lock", "Protected folders", "macOS keeps the Trash and other apps' data private until you allow Tern to read them.") {
            Button("Open Privacy Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!) }.modifier(Clickable()).padding(.top, 4)
        }
    }
    private var about: some View {
        card("bird", "Tern", "A fast file explorer for the Mac") {
            Text("Its design and features follow Arke, a file explorer for Windows and Linux by Koimsurai, as its public page shows them. Tern is separate work: it contains none of Arke's code and isn't made or endorsed by Arke's author.\n\nTern has no accounts, ads or telemetry. It goes online only to reach servers you connect to yourself.")
                .font(.system(size: 12.5)).lineSpacing(2).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ShortcutsPage: View {
    @ObservedObject var settings = Settings.shared
    @State private var recording: Cmd?
    @State private var clash: String?
    @State private var monitor: Any?
    var body: some View {
        HStack {
            Text(clash ?? "Click a shortcut, then press the new keys. Esc keeps the old one, ⌫ removes it.").foregroundStyle(clash == nil ? Theme.secondary : .red).font(.system(size: 12))
            Spacer()
            Button("Reset all") { settings.data.shortcuts = [:]; App.shared.rebuildMenu() }.modifier(Clickable())
        }
        ForEach(Cmd.menus, id: \.0) { title, groups in
            Text(title).font(.system(size: 13, weight: .semibold)).padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(groups.flatMap { $0 }, id: \.self) { c in
                    HStack {
                        Text(c.title).font(.system(size: 13))
                        Spacer()
                        Button(recording == c ? "Press keys…" : c.hint.isEmpty ? "None" : c.hint) { record(c) }.modifier(Clickable()).font(.system(size: 12))
                    }.padding(.horizontal, 14).frame(height: 34)
                }
            }.background(RoundedRectangle(cornerRadius: 8).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
        }
        .onDisappear(perform: stop)
    }
    private func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; recording = nil }
    private func record(_ c: Cmd) {
        stop()
        clash = nil
        recording = c
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let s = Shortcut(event: e)
            defer { stop() }
            if s.key == "escape" { return nil }
            if s.key == "delete", s.flags.isEmpty { settings.data.shortcuts[c.rawValue] = ""; App.shared.rebuildMenu(); return nil }
            if let other = Cmd.matching(s), other != c { clash = "\(s.label) already belongs to “\(other.title)”."; return nil }
            if s.flags.isDisjoint(with: [.command, .control]), s.key.count == 1 { clash = "Letters need ⌘ or ⌃, because typing jumps to a file."; return nil }
            settings.data.shortcuts[c.rawValue] = s.stored
            App.shared.rebuildMenu()
            return nil
        }
    }
}
