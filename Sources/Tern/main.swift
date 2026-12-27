import AppKit
import SwiftUI

final class BrowserWindow: NSWindow, NSWindowDelegate {
    let browser: Browser
    init(_ b: Browser) {
        browser = b
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        title = "Tern"
        isReleasedWhenClosed = false
        minSize = NSSize(width: 760, height: 460)
        tabbingMode = .disallowed
        // An empty toolbar gives the window buttons the height of our own top bar.
        toolbar = NSToolbar()
        toolbar?.showsBaselineSeparator = false
        toolbarStyle = .unifiedCompact
        contentView = NSHostingView(rootView: WindowView(browser: b))
        b.window = self
        delegate = self
        center()
    }
    func windowWillClose(_ n: Notification) { App.shared.closed(self) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { MenuTarget.shared.handle(e) || super.performKeyEquivalent(with: e) }
    /// A list takes the focus from the search or address field when it's clicked. Home and Columns have no such list, so there the window does it.
    /// It waits for the button to come up, as losing the focus halfway would cancel the click.
    override func sendEvent(_ e: NSEvent) {
        if e.type == .leftMouseDown || e.type == .rightMouseDown { leaving = leavesField(e.locationInWindow) }
        super.sendEvent(e)
        guard e.type == .leftMouseUp || e.type == .rightMouseDown, let editor = leaving else { return }
        leaving = nil
        if firstResponder === editor { makeFirstResponder(nil) }
    }
    private weak var leaving: NSTextView?
    /// The field being typed in, if a click at this point is outside it and nothing there takes the focus.
    private func leavesField(_ p: NSPoint) -> NSTextView? {
        guard let editor = firstResponder as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSView, field.window === self,
              browser.pane.renaming == nil, browser.tab.panes.contains(where: { $0.showsHome || $0.prefs.mode == .columns || $0.error != nil }) else { return nil }
        // The icons beside the text belong to the field.
        var box = field.convert(field.bounds, to: nil).insetBy(dx: -30, dy: -8)
        box.size.width += 30
        return box.contains(p) ? nil : editor
    }
    /// Home has no list to take the keys, so they arrive here.
    override func keyDown(with e: NSEvent) { if !(browser.pane.showsHome && !browser.showSettings && browser.handleKey(e)) { super.keyDown(with: e) } }
    override func otherMouseUp(with e: NSEvent) {
        // The extra mouse buttons go back and forward.
        if e.buttonNumber == 3 { browser.pane.back() } else if e.buttonNumber == 4 { browser.pane.forward() } else { super.otherMouseUp(with: e) }
    }
}

final class App: NSObject, NSApplicationDelegate {
    static let shared = App()
    private(set) var windows: [BrowserWindow] = []
    private var pending: [[String]] = []
    private var ready = false

    var activeBrowser: Browser? { ((NSApp.keyWindow as? BrowserWindow) ?? (NSApp.mainWindow as? BrowserWindow) ?? windows.last)?.browser }

    @discardableResult
    func openWindow(tabs: [[String]]?) -> Browser {
        let w = BrowserWindow(Browser(tabs: tabs))
        if let last = windows.last { w.setFrameOrigin(NSPoint(x: last.frame.minX + 24, y: last.frame.minY - 24)) }
        windows.append(w)
        w.makeKeyAndOrderFront(nil)
        return w.browser
    }
    func closed(_ w: BrowserWindow) {
        // The hosted view still finishes its last pass, so the window is let go a moment later.
        DispatchQueue.main.async { self.windows.removeAll { $0 === w } }
    }
    func rebuildMenu() { NSApp.mainMenu = MenuTarget.build() }

    func applicationDidFinishLaunching(_ n: Notification) {
        rebuildMenu()
        ready = true
        let s = Settings.shared.data
        if !pending.isEmpty { openWindow(tabs: pending) } else { openWindow(tabs: s.restoreTabs && !s.lastTabs.isEmpty ? s.lastTabs : nil) }
        NSApp.activate(ignoringOtherApps: true)
    }
    /// Folders dropped on the icon, or opened with Tern from another app or a script (`open -a Tern folder`).
    func application(_ a: NSApplication, open urls: [URL]) {
        let folders = urls.filter(\.isFileURL).map { Paths.isDirectory($0.path) ? $0.path : Paths.parent($0.path) }
        guard ready else { pending += folders.map { [$0] }; return }
        if let b = activeBrowser { folders.forEach { b.open($0, inNewTab: true) } } else if !folders.isEmpty { openWindow(tabs: folders.map { [$0] }) }
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !v { openWindow(tabs: nil) }; return true }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        let busy = JobCenter.shared.jobs.filter { $0.state == .running || $0.state == .paused }
        guard !busy.isEmpty else { return .terminateNow }
        let q = Dialog.run("Quit while \(Fmt.count(busy.count, "operation is", "operations are")) running?", "What's already done stays done.", symbol: "hourglass", buttons: ["Keep Going", "Quit"], escape: 0)
        return q.button == 1 ? .terminateNow : .terminateCancel
    }
    func applicationWillTerminate(_ n: Notification) { Settings.shared.save() }
}

let args = CommandLine.arguments
if args.count >= 3, args[1] == "--self-test" { exit(SelfTest.run(in: URL(fileURLWithPath: args[2]).path)) }
if args.count >= 3, args[1] == "--make-icon" { exit(IconMaker.write(to: args[2])) }

let app = NSApplication.shared
app.setActivationPolicy(.regular)
if args.count >= 4, args[1] == "--pictures" {
    // Draws the window in each of its states to PNG files and quits; used to check the design.
    Pictures.start(folder: args[2], out: args[3])
} else if args.count >= 4, args[1] == "--previews" {
    Pictures.previews(folder: args[2], out: args[3])
} else if args.count >= 3, args[1] == "--showcase" {
    Showcase.start(out: args[2])
} else if args.count >= 3, args[1] == "--window-test" {
    WindowTest.start(in: URL(fileURLWithPath: args[2]).path)
} else {
    app.delegate = App.shared
}
app.run()
