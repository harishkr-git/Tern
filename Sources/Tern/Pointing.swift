import AppKit
import SwiftUI

/// "Open with a single click" as Windows does it: resting the pointer on an item selects it, and with ⌃ adds it or takes it off.
final class HoverPick: ObservableObject {
    static let shared = HoverPick()
    /// How long the pointer rests before the item is selected. Windows waits 0.4 seconds; Settings can change it.
    static let standardDelay = 0.4, delays = 0.1...2.0
    static var delay: Double { min(max(Settings.shared.data.selectDelay ?? standardDelay, delays.lowerBound), delays.upperBound) }
    /// Whether an item of a list lies under the pointer.
    @Published var onItem = false
    /// The pointer is on a column title, where a click sorts.
    @Published var onHeader = false
    private var path: String?
    private var wait: DispatchWorkItem?

    static var on: Bool { Settings.shared.data.singleClick }
    static var underline: Bool { on && Settings.shared.data.underlineNames != false }
    static func cursor(over: Bool) { (on && over ? NSCursor.pointingHand : .arrow).set() }
    /// The pointer left a list, and what it's over now decides its shape. SwiftUI has done so already, and wouldn't put back a hand that's taken away here.
    static func cursorLeft() { if #available(macOS 15, *) {} else { NSCursor.arrow.set() } }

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
    private var settling: DispatchWorkItem?
    /// Scrolling brings another item under a pointer that rests, and macOS reports no move for that. Once the list stands still, the view there looks again.
    func watchScrolling() {
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            if let w = e.window as? BrowserWindow, e.scrollingDeltaX != 0 || e.scrollingDeltaY != 0 { self?.scrolled(w) }
            return e
        }
    }
    func scrolled(_ w: BrowserWindow, at spot: NSPoint? = nil) {
        forget()
        settling?.cancel()
        let s = DispatchWorkItem { [weak self, weak w] in
            guard let self, let w, NSEvent.pressedMouseButtons == 0 else { return }
            self.moved(w, to: spot ?? w.mouseLocationOutsideOfEventStream)
        }
        settling = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: s)
    }
    private weak var pointed: PointedView?
    /// The window tells of every move of the pointer. The lists' own tracking areas miss some, as macOS doesn't pass on all of them near the bottom of a list.
    func moved(_ w: BrowserWindow, to p: NSPoint) {
        guard w.isKeyWindow, let v = w.contentView else { return }
        if let l = pointed, l.window === w, l.holds(p), !l.isHiddenOrHasHiddenAncestor { l.look(at: p); return }
        let new = HoverPick.under(p, v)
        pointed?.leave()
        pointed = new
        new?.look(at: p)
    }
    /// The pointer went to another window.
    func gone() { pointed?.leave(); pointed = nil }
    private static func under(_ p: NSPoint, _ v: NSView) -> PointedView? {
        if v.isHidden { return nil }
        if let l = v as? PointedView { return l.holds(p) ? l : nil }
        if v is NSClipView, !v.bounds.contains(v.convert(p, from: nil)) { return nil }
        return v.subviews.reversed().lazy.compactMap { under(p, $0) }.first
    }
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

/// A view that knows which item lies at a point of its window. The one with the keyboard gets every move in the window, so it leaves alone those that aren't over it.
protocol PointedView: NSView {
    func look(at p: NSPoint)
    /// The pointer is somewhere else now.
    func leave()
}
extension PointedView {
    /// Only if it's true: macOS also says so while the pointer is still here. The window test isn't disturbed by the person's own mouse.
    func exited(_ e: NSEvent) { if !BrowserWindow.alwaysKey, !holds(e.locationInWindow) { leave() } }
    /// Whether the point of the window lies in the part that shows. That part alone won't do, as macOS lets it reach past the view.
    func holds(_ p: NSPoint) -> Bool { visibleRect.intersection(bounds).contains(convert(p, from: nil)) }
}

/// The hand over items that open with one click. From macOS 15 SwiftUI decides the pointer and takes back what NSCursor sets.
struct HandPointer: ViewModifier {
    let on: Bool
    /// A list has it for the item under the pointer, not for all of its area.
    var list = false
    func body(content: Content) -> some View {
        if HandMark.kept, !list { shape(content).background(HandMark.Spot(on: on)) } else { shape(content) }
    }
    @ViewBuilder private func shape(_ content: Content) -> some View {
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
    func body(content: Content) -> some View { content.modifier(HandPointer(on: pick.onItem && settings.data.singleClick || pick.onHeader, list: true)) }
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

    final class V: NSView, NSDraggingSource, PointedView {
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
        override func mouseEntered(with e: NSEvent) {
            // The window test moves a pointer of its own; the real one may be lying over the window.
            if BrowserWindow.alwaysKey { print("      (the real pointer is over \(row?.tip()?.name ?? "a row"))"); return }
            mouseMoved(with: e)
        }
        override func mouseMoved(with e: NSEvent) { if holds(e.locationInWindow) { look(at: e.locationInWindow) } }
        func look(at p: NSPoint) { InfoTip.shared.over(row?.tip(), bounds, self, folder: row?.tipFolder == true); row?.hover(true); if row?.hand() == true { NSCursor.pointingHand.set() } }
        override func cursorUpdate(with e: NSEvent) { if row?.hand() == true, holds(e.locationInWindow) { NSCursor.pointingHand.set() } else { super.cursorUpdate(with: e) } }
        override func mouseExited(with e: NSEvent) { exited(e) }
        func leave() { InfoTip.shared.over(nil, .zero, self); row?.hover(false); if row?.hand() == true { HoverPick.cursorLeft() } }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.row = self; return v }
    func updateNSView(_ v: V, context: Context) { v.row = self }
}
