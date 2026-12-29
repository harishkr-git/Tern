import AppKit
import SwiftUI

/// The card that says what a file is after the pointer has rested on it. It sits under the item, so it never covers the name.
final class InfoTip {
    static let shared = InfoTip()
    static let delay = 0.9
    private(set) var path: String?
    private var wait: DispatchWorkItem?, panel: NSPanel?, monitor: Any?
    private weak var owner: NSView?
    var visible: Bool { panel != nil }

    private init() { NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.hide() } }

    /// `area` is the item's place in `view`. Nil means the pointer left the items of that view.
    func over(_ i: FileItem?, _ area: NSRect, _ view: NSView, note: String? = nil, folder: Bool = false) {
        guard let i else { if owner === view { hide(); path = nil }; return }
        guard i.path != path || owner !== view else { return }
        hide()
        path = i.path
        owner = view
        // A click, a key or scrolling puts it away until the pointer reaches another item.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] e in self?.hide(); return e }
        let w = DispatchWorkItem { [weak self, weak view] in
            guard let self, let view, self.path == i.path, let window = view.window, window.isVisible, NSEvent.pressedMouseButtons == 0, !ContextMenu.isOpen else { return }
            let shown = area.intersection(view.visibleRect)
            guard !shown.isEmpty else { return } // it went out of sight meanwhile, and a card with no place crashes
            self.show(i, window.convertToScreen(view.convert(shown, to: nil)), note, folder, window)
        }
        wait = w
        DispatchQueue.main.asyncAfter(deadline: .now() + InfoTip.delay, execute: w)
    }
    /// The view was taken away, or shows another folder now.
    func gone(_ view: NSView) { if owner === view { hide(); path = nil } }
    func hide() {
        wait?.cancel()
        wait = nil
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        panel?.orderOut(nil)
        panel = nil
    }
    private func show(_ i: FileItem, _ item: NSRect, _ note: String?, _ folder: Bool, _ window: NSWindow) {
        guard let area = window.screen?.visibleFrame else { return }
        let v = NSHostingView(rootView: InfoCard(item: i, note: note, folder: folder)), size = v.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .popUpMenu
        p.appearance = window.appearance
        p.contentView = v
        p.setFrameOrigin(InfoTip.place(size, item, NSEvent.mouseLocation, area))
        p.orderFrontRegardless()
        panel = p
    }
    /// Under the item: centred on a tile, and near the pointer on a wide row. Above it where the screen ends.
    static func place(_ size: NSSize, _ item: NSRect, _ pointer: NSPoint, _ area: NSRect) -> NSPoint {
        let pad = InfoCard.pad, wide = item.width > size.width
        let x = wide ? min(max(pointer.x - 24, item.minX), item.maxX - size.width) : item.midX - size.width / 2
        let below = item.minY - size.height + pad - 4
        return NSPoint(x: min(max(x, area.minX), area.maxX - size.width), y: below + pad >= area.minY ? below : min(item.maxY - pad + 4, area.maxY - size.height))
    }
}

struct InfoCard: View {
    static let pad: CGFloat = 12 // room for the shadow
    let item: FileItem
    let note: String?
    /// Where it lies; said only where the files come from several folders.
    let folder: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(3)
            Text([item.typeName, item.isDir ? nil : Fmt.size(item.size), note].compactMap { $0 }.joined(separator: " · "))
            Text("Modified \(Fmt.date(item.modified))")
            if folder { Text(InfoCard.folder(item)).lineLimit(1).truncationMode(.middle) }
        }
        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
        .frame(maxWidth: 300, alignment: .leading).fixedSize()
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.card).shadow(color: .black.opacity(0.22), radius: 6, y: 2))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line))
        .padding(InfoCard.pad)
    }
    static func folder(_ i: FileItem) -> String {
        let p = Paths.parent(i.path)
        return Paths.contains(Paths.home, p) ? "~" + p.dropFirst(Paths.home.count) : p
    }
}
