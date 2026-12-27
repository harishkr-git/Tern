import AppKit
import SwiftUI

/// "Open with a single click" as Windows does it: resting the pointer on an item selects it, and with ⌃ adds it or takes it off.
final class HoverPick: ObservableObject {
    static let shared = HoverPick()
    /// How long the pointer rests before the item is selected; Windows waits as long.
    static let delay = 0.4
    /// Whether an item of a list lies under the pointer.
    @Published var onItem = false
    /// The pointer is on a column title, where a click sorts.
    @Published var onHeader = false
    private var path: String?
    private var wait: DispatchWorkItem?

    static var on: Bool { Settings.shared.data.singleClick }
    static var underline: Bool { on && Settings.shared.data.underlineNames != false }
    static func cursor(over: Bool) { (on && over ? NSCursor.pointingHand : .arrow).set() }

    func over(_ new: String?, _ pane: Pane, _ browser: Browser, list: NSView? = nil) {
        guard new != path else { return }
        wait?.cancel()
        wait = nil
        path = new
        guard HoverPick.on, let new else { return }
        let w = DispatchWorkItem { [weak self, weak pane, weak browser, weak list] in
            guard let self, let pane, let browser, self.path == new else { return }
            self.pick(new, pane, browser, list)
        }
        wait = w
        DispatchQueue.main.asyncAfter(deadline: .now() + HoverPick.delay, execute: w)
    }
    /// Another page is on show, so nothing is under the pointer until it moves.
    func forget() { wait?.cancel(); wait = nil; path = nil; if onHeader { onHeader = false } }
    /// The pointer left this item; it may be over the next one already.
    func left(_ old: String, _ pane: Pane, _ browser: Browser) { if path == old { over(nil, pane, browser) } }
    private func pick(_ p: String, _ pane: Pane, _ browser: Browser, _ list: NSView?) {
        guard HoverPick.on, NSEvent.pressedMouseButtons == 0, pane.renaming == nil, pane.shows(p), !ContextMenu.isOpen, browser.sheet == nil, browser.window?.isKeyWindow == true else { return }
        let keys = NSEvent.modifierFlags
        if keys.contains(.control) {
            pane.selection.formSymmetricDifference([p])
        } else if keys.isDisjoint(with: [.command, .shift, .option]), !pane.selection.contains(p) {
            // An item that's already selected keeps the others, so a group can be dragged or right-clicked.
            pane.selection = [p]
        } else { return }
        if let n = browser.tab.panes.firstIndex(where: { $0.id == pane.id }), browser.tab.active != n { browser.tab.active = n }
        // The keyboard follows, unless something is being typed.
        if let list, let w = browser.window, !(w.firstResponder is NSTextView) { w.makeFirstResponder(list) }
        Peek.shared.follow(browser)
    }
}

/// The hand over items that open with one click. From macOS 15 SwiftUI decides the pointer and takes back what NSCursor sets.
struct HandPointer: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content.pointerStyle(on ? .link : nil) } else { content }
    }
}
/// The hand over a control that does something when clicked. A disabled one keeps the arrow, so this goes before `.disabled`.
struct Clickable: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View { content.modifier(HandPointer(on: enabled)) }
}
/// The text cursor over a place where a click starts typing.
struct TextPointer: ViewModifier {
    func body(content: Content) -> some View { if #available(macOS 15, *) { content.pointerStyle(.horizontalText) } else { content } }
}
struct ListPointer: ViewModifier {
    @ObservedObject var pick = HoverPick.shared
    @ObservedObject var settings = Settings.shared
    func body(content: Content) -> some View { content.modifier(HandPointer(on: pick.onItem && settings.data.singleClick || pick.onHeader)) }
}

/// What a drag out of Tern may do. Some apps, VLC among them, take a file only if `generic` is offered, as Finder does.
enum DragOut {
    static let inside: NSDragOperation = [.copy, .move]
    static let outside: NSDragOperation = [.copy, .move, .link, .generic]
}

/// The mouse for a row drawn in SwiftUI: clicks, right clicks, dragging files out and the pointer. Scrolling and drops go through.
struct RowMouse: NSViewRepresentable {
    var files: () -> [String]
    var hand: () -> Bool = { false }
    var hover: (Bool) -> Void = { _ in }
    var right: ((NSPoint) -> Void)?
    var tip: () -> FileItem? = { nil }
    var tipFolder = false
    var click: (Int, NSEvent.ModifierFlags) -> Void

    final class V: NSView, NSDraggingSource {
        var row: RowMouse?
        private var start: NSPoint?
        override func hitTest(_ p: NSPoint) -> NSView? {
            guard let e = NSApp.currentEvent, e.type == .leftMouseDown || (e.type == .rightMouseDown && row?.right != nil) else { return nil }
            return super.hitTest(p)
        }
        override func rightMouseDown(with e: NSEvent) { if let w = window { row?.right?(w.convertPoint(toScreen: e.locationInWindow)) } }
        override func mouseDown(with e: NSEvent) {
            if e.modifierFlags.contains(.control), row?.right != nil { rightMouseDown(with: e); return }
            start = e.locationInWindow
        }
        override func mouseUp(with e: NSEvent) { if start != nil { start = nil; row?.click(e.clickCount, e.modifierFlags) } }
        override func mouseDragged(with e: NSEvent) {
            guard let s = start, hypot(e.locationInWindow.x - s.x, e.locationInWindow.y - s.y) > 4 else { return }
            start = nil
            let at = convert(e.locationInWindow, from: nil)
            let items = (row?.files() ?? []).enumerated().map { n, p -> NSDraggingItem in
                let d = NSDraggingItem(pasteboardWriter: NSURL(fileURLWithPath: p))
                let icon = NSWorkspace.shared.icon(forFile: p), off = CGFloat(min(n, 6)) * 4
                d.setDraggingFrame(NSRect(x: at.x - 16 + off, y: at.y - 16 - off, width: 32, height: 32), contents: icon)
                return d
            }
            if !items.isEmpty { beginDraggingSession(with: items, event: e, source: self) }
        }
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { c == .withinApplication ? DragOut.inside : DragOut.outside }

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { InfoTip.shared.gone(self) } }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
        override func mouseMoved(with e: NSEvent) { InfoTip.shared.over(row?.tip(), bounds, self, folder: row?.tipFolder == true); row?.hover(true); if row?.hand() == true { NSCursor.pointingHand.set() } }
        override func cursorUpdate(with e: NSEvent) { if row?.hand() == true { NSCursor.pointingHand.set() } else { super.cursorUpdate(with: e) } }
        override func mouseExited(with e: NSEvent) { InfoTip.shared.over(nil, .zero, self); row?.hover(false); if row?.hand() == true { NSCursor.arrow.set() } }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.row = self; return v }
    func updateNSView(_ v: V, context: Context) { v.row = self }
}
