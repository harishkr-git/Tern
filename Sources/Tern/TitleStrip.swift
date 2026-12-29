import AppKit
import SwiftUI

/// The empty parts of the top bar act as the title bar they cover: dragging moves the window, and a double click does what System Settings says it should.
struct TitleStrip: NSViewRepresentable {
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) {}

    final class V: NSView {
        private var down: TimeInterval?
        /// Both clicks have to land here. The second of two quick clicks on Back may, once Back is off.
        private var twice = false
        /// Where the window was before a double click made it large.
        private var before: NSRect?
        override var mouseDownCanMoveWindow: Bool { false } // or the clicks don't all arrive
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) {
            twice = e.clickCount == 2 && down.map { e.timestamp - $0 <= NSEvent.doubleClickInterval } == true
            down = e.clickCount == 1 ? e.timestamp : nil
        }
        override func mouseDragged(with e: NSEvent) {
            twice = false
            down = nil
            window?.performDrag(with: e)
        }
        override func mouseUp(with e: NSEvent) {
            guard twice, let w = window, !w.styleMask.contains(.fullScreen) else { return }
            twice = false
            let grows = !["Minimize", "None"].contains(UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "")
            if grows, w.isZoomed, let old = before {
                before = nil
                w.setFrame(old, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
                return
            }
            if grows, !w.isZoomed { before = w.frame }
            // The window's frame knows the setting: fill, zoom, minimize or nothing.
            w.contentView?.superview?.mouseUp(with: e)
        }
    }
}
