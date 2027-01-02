import AppKit
import SwiftUI

final class BrowserWindow: NSWindow, NSWindowDelegate {
    let browser: Browser
    /// The window test goes on while the person uses another app.
    static var alwaysKey = false
    override var isKeyWindow: Bool { BrowserWindow.alwaysKey || super.isKeyWindow }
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
        acceptsMouseMovedEvents = true
        center()
    }
    // In full screen macOS draws the toolbar as a strip over the top of the window, on top of our own bar. There are no window buttons to line up there, so it goes.
    func windowWillEnterFullScreen(_ n: Notification) { toolbar?.isVisible = false }
    func windowDidExitFullScreen(_ n: Notification) { toolbar?.isVisible = true }
    func windowDidFailToEnterFullScreen(_ w: NSWindow) { toolbar?.isVisible = true }
    func windowWillClose(_ n: Notification) { App.shared.closed(self) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { MenuTarget.shared.handle(e) || super.performKeyEquivalent(with: e) }
    /// A list takes the focus from the search or address field when it's clicked. Home and Columns have no such list, so there the window does it.
    /// It waits for the button to come up, as losing the focus halfway would cancel the click.
    override func sendEvent(_ e: NSEvent) {
        if e.type == .leftMouseDown || e.type == .rightMouseDown { leaving = leavesField(e.locationInWindow) }
        if !hand(e) { super.sendEvent(e) }
        if e.type == .mouseMoved { pointer(e) }
        guard e.type == .leftMouseUp || e.type == .rightMouseDown, let editor = leaving else { return }
        leaving = nil
        if firstResponder === editor { makeFirstResponder(nil) }
    }
    /// Moves come here even while the pointer is over another window, in front of this one or beside it. Those don't count.
    private func pointer(_ e: NSEvent) {
        let n = e.cgEvent?.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent) ?? 0
        if n == 0 || n == Int64(windowNumber) { HoverPick.shared.moved(self, to: e.locationInWindow) } else if !BrowserWindow.alwaysKey { HoverPick.shared.gone() }
    }
    private weak var held: NSView?
    /// macOS drops clicks on some views while another app is in front. During the window test they go to the view itself.
    private func hand(_ e: NSEvent) -> Bool {
        guard BrowserWindow.alwaysKey else { return false }
        if e.type == .leftMouseUp, let v = held { held = nil; v.mouseUp(with: e); return true }
        if e.type == .leftMouseDragged, let v = held { v.mouseDragged(with: e); return true }
        guard e.type == .leftMouseDown, !NSApp.isActive, let v = contentView?.superview?.hitTest(e.locationInWindow), !v.acceptsFirstMouse(for: e) else { return false }
        if v is NSTextField { makeFirstResponder(v); return true }
        held = v
        v.mouseDown(with: e)
        return true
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
    private var pending: [URL] = []
    private var ready = false

    var activeBrowser: Browser? { ((NSApp.keyWindow as? BrowserWindow) ?? (NSApp.mainWindow as? BrowserWindow) ?? front ?? windows.last)?.browser }
    /// The one used last, while another app is in front.
    private var front: BrowserWindow? { NSApp.orderedWindows.lazy.compactMap { $0 as? BrowserWindow }.first }

    @discardableResult
    func openWindow(tabs: [[String]]?, at front: Int = 0) -> Browser {
        let w = BrowserWindow(Browser(tabs: tabs, at: front))
        if let last = windows.last { w.setFrameOrigin(NSPoint(x: last.frame.minX + 24, y: last.frame.minY - 24)) }
        windows.append(w)
        w.makeKeyAndOrderFront(nil)
        // macOS gives the keyboard to the first button, which then has a ring around it from the start. A list takes it by itself; Home and Columns have none. Tab still goes to the buttons.
        DispatchQueue.main.async { if !(w.firstResponder is PointedView), !(w.firstResponder is NSTextView) { w.makeFirstResponder(nil) } }
        return w.browser
    }
    func closed(_ w: BrowserWindow) {
        // The hosted view still finishes its last pass, so the window is let go a moment later.
        DispatchQueue.main.async { self.windows.removeAll { $0 === w } }
    }
    func rebuildMenu() { NSApp.mainMenu = MenuTarget.build() }

    func applicationDidFinishLaunching(_ n: Notification) {
        rebuildMenu()
        Settings.shared.followSystem()
        HoverPick.shared.watchScrolling()
        ready = true
        let s = Settings.shared.data
        // A folder sent by another app joins the tabs of last time, which would be lost otherwise.
        if s.restoreTabs, !s.lastTabs.isEmpty { openWindow(tabs: s.lastTabs, at: s.lastTab ?? 0) } else if pending.isEmpty { openWindow(tabs: nil) }
        take(pending)
        pending = []
        NSApp.activate(ignoringOtherApps: true)
        // Once the window is up, so starting takes no longer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Updates.shared.start() }
    }
    /// Folders dropped on the icon, or opened with Tern from another app or a script (`open -a Tern folder`). Files come from "Show in Finder" in other apps, when Tern stands in for Finder.
    func application(_ a: NSApplication, open urls: [URL]) { if ready { take(urls) } else { pending += urls } }
    /// Shows each folder, and each file selected in the folder it's in.
    func take(_ urls: [URL]) {
        var folders: [String] = [], files: [String: [String]] = [:]
        for p in urls.filter(\.isFileURL).map(\.path) {
            // An app or another package is shown as one file, as in Finder.
            let whole = Lister.item(p).map { !$0.browsable } ?? true, folder = whole ? Paths.parent(p) : p
            if !folders.contains(folder) { folders.append(folder) }
            if whole { files[folder, default: []].append(p) }
        }
        for f in folders {
            let b = show(f)
            if let some = files[f] { b.pane.point(at: some) }
        }
    }
    /// The favorites, for a right click on the Dock icon. macOS puts the open windows above them.
    func applicationDockMenu(_ a: NSApplication) -> NSMenu? { MenuTarget.dock() }
    /// Goes to the tab that already shows the folder, or opens a new one.
    @discardableResult
    func show(_ folder: String) -> Browser {
        NSApp.activate(ignoringOtherApps: true)
        for b in [activeBrowser].compactMap({ $0 }) + windows.map(\.browser) {
            guard let t = b.tabs.first(where: { $0.paths == [folder] }) else { continue }
            b.current = t.id
            b.window?.makeKeyAndOrderFront(nil)
            return b
        }
        guard let b = activeBrowser else { return openWindow(tabs: [[folder]]) }
        b.open(folder, inNewTab: true)
        b.window?.makeKeyAndOrderFront(nil) // it may be in the Dock
        return b
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !v { openWindow(tabs: nil) }; return true }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        let busy = JobCenter.shared.jobs.filter { $0.state == .running || $0.state == .paused }
        guard !busy.isEmpty else { return .terminateNow }
        let q = Dialog.run("Quit while \(Fmt.count(busy.count, "operation is", "operations are")) running?", "What's already done stays done.", symbol: "hourglass", buttons: ["Keep Going", "Quit"], escape: 0)
        return q.button == 1 ? .terminateNow : .terminateCancel
    }
    func applicationWillTerminate(_ n: Notification) {
        // The window in front at the end counts, also one that was only just opened.
        activeBrowser?.saveTabs()
        Settings.shared.save()
    }
}

let args = CommandLine.arguments
if args.count >= 3, args[1] == "--self-test" { exit(SelfTest.run(in: URL(fileURLWithPath: args[2]).path)) }
if args.count >= 3, args[1] == "--make-icon" { exit(IconMaker.write(to: args[2])) }

let app = NSApplication.shared
StandIn.keepFinder()
app.setActivationPolicy(.regular)
if args.count >= 4, args[1] == "--pictures" {
    // Draws the window in each of its states to PNG files and quits; used to check the design.
    Pictures.start(folder: args[2], out: args[3])
} else if args.count >= 4, args[1] == "--looks" {
    Pictures.looks(folder: args[2], out: args[3])
} else if args.count >= 4, args[1] == "--previews" {
    Pictures.previews(folder: args[2], out: args[3])
} else if args.count >= 3, args[1] == "--showcase" {
    Showcase.start(out: args[2])
} else if args.count >= 4, args[1] == "--full-screen-test" {
    // Apart from the window test, as it takes over the screen for a few seconds.
    FullScreenTest.start(folder: args[2], out: args[3])
} else if args.count >= 3, args[1] == "--update-test" {
    // Updates itself from a folder with latest.json and Tern.app.zip, as from GitHub, and starts again.
    app.delegate = App.shared
    Updates.shared.check()
    var said = Updates.State.idle
    Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
        let s = Updates.shared.state
        if s != said { said = s; print(s) }
        switch s { case .newer: Updates.shared.install(); if !Updates.shared.busy { print("can't replace itself"); exit(1) }; case .stuck, .failed, .current: exit(1); default: break }
    }
} else if args.count >= 3, args[1] == "--window-test" {
    WindowTest.start(in: URL(fileURLWithPath: args[2]).path)
} else if args.count >= 3, args[1] == "--pointer-test" {
    // Only the part of the window test that goes through everything that can be clicked.
    WindowTest.start(in: URL(fileURLWithPath: args[2]).path, pointerOnly: true)
} else {
    app.delegate = App.shared
}
app.run()
