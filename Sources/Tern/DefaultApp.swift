import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Which app opens a kind of file, for the whole Mac: the same setting as "Change All" in Finder's Get Info.
enum DefaultApp {
    /// The kind macOS keeps the setting for. Files without an extension have none of their own.
    static func type(of f: FileItem) -> UTType? {
        guard !f.ext.isEmpty, f.kind != .app else { return nil }
        return (try? f.url.resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: f.ext)
    }
    /// macOS asks the person itself before it changes anything, and names every extension that goes along. The window test puts its own answer here.
    static var change: (URL, UTType, @escaping (Error?) -> Void) -> Void = { app, type, done in
        NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type) { e in DispatchQueue.main.async { done(e) } }
    }
    /// The answer "Keep" comes back as an error.
    static func cancelled(_ e: NSError) -> Bool {
        (e.domain == NSCocoaErrorDomain && e.code == NSUserCancelledError) || (e.domain == NSOSStatusErrorDomain && e.code == -128) || (e.userInfo[NSUnderlyingErrorKey] as? NSError).map(cancelled) == true
    }
    static func name(_ app: URL) -> String { Paths.stem(app.lastPathComponent) }
    static func icon(_ app: URL, _ size: CGFloat) -> NSImage {
        let i = NSWorkspace.shared.icon(forFile: app.path)
        i.size = NSSize(width: size, height: size)
        return i
    }
    /// Any app at all, picked by the person.
    static func pick() -> URL? {
        let o = NSOpenPanel()
        o.directoryURL = URL(fileURLWithPath: "/Applications")
        o.allowedContentTypes = [.application]
        return o.runModal() == .OK ? o.url : nil
    }
    /// Files without an extension have a kind here too, which most of them share.
    private static func kind(_ f: FileItem) -> String { (try? f.url.resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey]))?.contentType?.identifier ?? f.ext }
    /// The apps picked with "Choose another app…" for files of this kind, as long as they are there.
    static func picked(for f: FileItem) -> [URL] {
        guard let all = Settings.shared.data.openWith, !all.isEmpty else { return [] }
        return (all[kind(f)] ?? []).filter(Paths.exists).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
    static func remember(_ app: URL, for f: FileItem) {
        var all = Settings.shared.data.openWith ?? [:]
        let k = kind(f)
        all[k] = Array(([app.path] + (all[k] ?? []).filter { $0 != app.path }).prefix(4))
        Settings.shared.data.openWith = all
    }
    /// The text editor, for a file no app claims but whose start is text. Reads very little, and nothing that would first have to be downloaded.
    static func editor(for f: FileItem) -> URL? {
        var s = stat()
        guard stat(f.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_flags & 0x4000_0000 == 0, PeekLoader.text(f, sure: false, most: 16 << 10) != nil else { return nil }
        return NSWorkspace.shared.urlForApplication(toOpen: .plainText)
    }
}

/// Picks the app that opens every file of a type, and says how it went.
struct DefaultAppSheet: View {
    let file: FileItem, type: UTType
    let done: () -> Void
    @State private var apps: [URL]
    @State private var now: URL?
    @State private var picked: URL?
    @State private var waiting = false
    @State private var saved = false
    @State private var problem: String?
    @FocusState private var focus: URL?
    init(file: FileItem, type: UTType, done: @escaping () -> Void) {
        self.file = file
        self.type = type
        self.done = done
        let best = NSWorkspace.shared.urlForApplication(toOpen: type)
        let picked = DefaultApp.picked(for: file)
        var all = picked + NSWorkspace.shared.urlsForApplications(toOpen: file.url).filter { !picked.contains($0) }
        if let best { all.removeAll { $0 == best }; all.insert(best, at: 0) }
        _apps = State(initialValue: all)
        _now = State(initialValue: best)
        _picked = State(initialValue: best)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Which app should open .\(file.ext) files?").font(.system(size: 15, weight: .semibold))
                Text("This is for every .\(file.ext) file on this Mac, not just “\(file.name)”. macOS asks you to confirm.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .lineLimit(4).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ScrollView { VStack(spacing: 0) { ForEach(apps, id: \.self, content: row) } }.frame(height: CGFloat(min(apps.count, 6)) * 36)
                Theme.line.frame(height: 1).padding(.vertical, 4)
                Button {
                    guard let app = DefaultApp.pick() else { return }
                    if !apps.contains(app) { apps.insert(app, at: 0) }
                    choose(app)
                } label: { line(Image(systemName: "ellipsis").font(.system(size: 13)), "Choose another app…") }.buttonStyle(.plain).modifier(Clickable())
            }.disabled(waiting).padding(5).background(RoundedRectangle(cornerRadius: 8).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
            HStack(spacing: 8) {
                status.font(.system(size: 12)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if saved {
                    Button("Done", action: done).modifier(Clickable()).keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", action: done).modifier(Clickable()).keyboardShortcut(.cancelAction)
                    Button("Set as Default", action: save).modifier(Clickable()).keyboardShortcut(.defaultAction).disabled(waiting || picked == nil || picked == now)
                }
            }
        }.padding(22).frame(width: 440)
    }
    @ViewBuilder private var status: some View {
        if saved, let now { Label(".\(file.ext) files now open in \(DefaultApp.name(now))", systemImage: "checkmark.circle.fill") }
        else if waiting { Text("Waiting for your answer to macOS…").foregroundStyle(Theme.secondary) }
        else if let problem { Text(problem).foregroundStyle(Theme.secondary) }
    }
    private func row(_ app: URL) -> some View {
        Button { choose(app) } label: {
            line(Image(nsImage: DefaultApp.icon(app, 22)), DefaultApp.name(app), note: app == now ? "Default now" : nil, on: app == picked)
        }.buttonStyle(.plain).focused($focus, equals: app).modifier(Clickable()).help(app.path).accessibilityLabel(DefaultApp.name(app)).accessibilityAddTraits(app == picked ? .isSelected : [])
    }
    private func line<I: View>(_ icon: I, _ title: String, note: String? = nil, on: Bool = false) -> some View {
        HStack(spacing: 10) {
            icon.frame(width: 24)
            Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            if let note { Text(note).font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
            Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent).opacity(on ? 1 : 0)
        }.padding(.horizontal, 8).frame(height: 36).background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.selection : .clear)).contentShape(Rectangle())
    }
    private func choose(_ app: URL) { picked = app; focus = app; saved = false; problem = nil }
    private func save() {
        guard let app = picked else { return }
        waiting = true
        problem = nil
        DefaultApp.change(app, type) { e in
            waiting = false
            if let e { problem = DefaultApp.cancelled(e as NSError) ? "Nothing was changed." : "That didn’t work. \(e.localizedDescription)" }
            else { now = app; saved = true }
        }
    }
}
