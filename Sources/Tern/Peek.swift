import AppKit
import Quartz
import SwiftUI

/// Quick Look: Space shows the selected file, the arrows go through the folder, Return opens it. The window takes the shape of what's in it.
final class Peek: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = Peek()
    private(set) var item: FileItem?
    /// What's drawn. It follows `item` as soon as the file has been read.
    @Published private(set) var page: PeekPage?
    @Published private(set) var position = ""
    /// The window fills the screen until it's closed or the button is clicked again.
    @Published private(set) var full = false
    private weak var browser: Browser?
    private var run = 0, reading: Task<Void, Never>?, counting: Task<Void, Never>?
    /// Where the window was put last; when it's elsewhere, it was moved by hand.
    private var target = NSRect.zero
    private(set) var sizing = false
    private static let chrome: CGFloat = 78 // header, footer and their lines

    private(set) lazy var window: NSWindow? = {
        let w = PeekWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500), styleMask: [.titled, .resizable, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { w.standardWindowButton(b)?.isHidden = true }
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 420, height: 230)
        let v = NSHostingView(rootView: PeekView(peek: self))
        v.sizingOptions = [] // the window decides, not its content
        w.contentView = v
        w.delegate = self
        return w
    }()

    var visible: Bool { item != nil }
    func toggle(_ b: Browser) {
        if visible { close(); return }
        guard let i = b.pane.selectedItems.first else { return }
        browser = b
        show(i)
    }
    /// Keeps up when the selection changes in the list behind.
    func follow(_ b: Browser) { if visible, b === browser, let i = b.pane.selectedItems.first, i.path != item?.path { show(i) } }

    private var screen: NSScreen? { (window?.isVisible == true ? window?.screen : browser?.window?.screen) ?? NSScreen.main }
    private var room: NSSize {
        let v = screen?.visibleFrame.size ?? NSSize(width: 1200, height: 800)
        return NSSize(width: (v.width * 0.88).rounded(), height: (v.height * 0.9 - Peek.chrome).rounded())
    }
    func show(_ i: FileItem) {
        InfoTip.shared.hide()
        item = i
        let all = browser?.pane.shown ?? []
        position = all.firstIndex { $0.path == i.path }.map { "\(($0 + 1).formatted()) of \(all.count.formatted())" } ?? ""
        run += 1
        reading?.cancel(); counting?.cancel()
        let n = run, room = room, hidden = Settings.shared.data.showHidden, s = screen
        let pixels = max(s?.frame.width ?? 1500, s?.frame.height ?? 1500) * (s?.backingScaleFactor ?? 2)
        reading = Task { @MainActor [weak self] in
            var p = await Task.detached(priority: .userInitiated) { await PeekLoader.load(i, room: room, pixels: pixels, hidden: hidden) }.value
            guard let self, self.run == n else { return }
            if case .markdown(let t) = p.content, let h = MarkdownPage.height(t, width: min(p.size.width, room.width)) { p.size.height = min(max(h, 200), room.height) }
            self.present(p)
            if case .files = p.content, i.browsable { self.count(i, n) }
        }
        // A file that takes a while (a server, or one still in iCloud) says so; a quick one never flickers.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.run == n, self.item != nil, self.page?.item.path != i.path else { return }
            self.present(PeekPage(item: i, content: .loading, size: self.page?.size ?? PeekPage.small))
        }
    }
    private func count(_ i: FileItem, _ n: Int) {
        let there = page?.detail
        counting = Task.detached { [weak self] in
            let r = FolderSize.measure(i.path)
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in if let self, self.run == n { self.page?.detail = [there, r.files.formatted() + " files inside", Fmt.size(r.bytes)].compactMap { $0 }.joined(separator: " · ") } }
        }
    }
    private func present(_ p: PeekPage) {
        guard let w = window else { return }
        page = p
        w.title = p.item.name
        w.appearance = NSAppearance(named: Theme.dark ? .darkAqua : .aqua)
        w.backgroundColor = Theme.nsContent
        if w.isVisible { if !full { fit(animated: true) }; if !w.isKeyWindow { w.makeKeyAndOrderFront(nil) } }
        else {
            fit(animated: false)
            w.makeKeyAndOrderFront(nil)
            // No button starts with the focus ring; Tab still goes to them.
            DispatchQueue.main.async { w.makeFirstResponder(nil) }
        }
    }
    /// Puts the window around its content. It keeps its middle, so going through a folder doesn't make it wander.
    private func fit(animated: Bool) {
        guard let w = window, let p = page, let v = screen?.visibleFrame else { return }
        var f = v
        if !full {
            let around = !w.isVisible ? browser?.window?.frame ?? v : w.frame != target && !sizing ? w.frame : middle
            f.size = NSSize(width: max(min(p.size.width, v.width), w.minSize.width), height: max(min(p.size.height + Peek.chrome, v.height), w.minSize.height))
            f.origin = NSPoint(x: min(max(around.midX - f.width / 2, v.minX), v.maxX - f.width).rounded(), y: min(max(around.midY - f.height / 2, v.minY), v.maxY - f.height).rounded())
            if !w.isVisible || around != middle { middle = around }
        }
        target = f
        guard f != w.frame else { return }
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { w.setFrame(f, display: true); return }
        sizing = true
        moves += 1
        let n = moves
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.16
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            w.animator().setFrame(f, display: true)
        }, completionHandler: { [weak self] in if let self, self.moves == n { self.sizing = false } })
    }
    /// What the window is centred on. The edge of the screen may push a large one aside, but not those after it.
    private var middle = NSRect.zero
    private var moves = 0
    func toggleFull() { if !full, let w = window, w.frame != target, !sizing { middle = w.frame }; full.toggle(); fit(animated: true) }

    private func ended() { run += 1; reading?.cancel(); counting?.cancel(); item = nil; page = nil; full = false }
    func close() { ended(); window?.orderOut(nil); browser?.window?.makeKeyAndOrderFront(nil) }
    func windowWillClose(_ n: Notification) { ended() }
    func windowShouldZoom(_ w: NSWindow, toFrame f: NSRect) -> Bool { toggleFull(); return false }
    func open() { guard let i = item, let b = browser else { return }; close(); b.openItems([i]) }
    func step(_ d: Int) {
        guard let p = browser?.pane, let i = item, let n = p.shown.firstIndex(where: { $0.path == i.path }), p.shown.indices.contains(n + d) else { return }
        let next = p.shown[n + d]
        p.selection = [next.path]
        if !p.showsHome { p.reveal = next.path }
        show(next)
    }

    private final class PeekWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override func sendEvent(_ e: NSEvent) {
            if e.type == .keyDown, e.modifierFlags.isDisjoint(with: [.command, .control]) {
                switch e.keyCode {
                case 53, 49: Peek.shared.close(); return
                case 36, 76: Peek.shared.open(); return
                case 123, 126: Peek.shared.step(-1); return
                case 124, 125: Peek.shared.step(1); return
                default: break
                }
            }
            super.sendEvent(e)
        }
    }
}

struct PeekView: View {
    @ObservedObject var peek: Peek
    var body: some View {
        VStack(spacing: 0) {
            if let p = peek.page {
                let i = p.item
                HStack(spacing: 10) {
                    Image(nsImage: Theme.icon(i.kind, size: 16)).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(i.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        Text([i.typeName, i.isDir ? nil : Fmt.size(i.size), p.detail, Fmt.date(i.modified)].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button("Open") { peek.open() }.modifier(Clickable())
                    IconButton(symbol: peek.full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", help: peek.full ? "Fit the file" : "Fill the screen", size: 11) { peek.toggleFull() }
                    IconButton(symbol: "xmark", help: "Close", size: 11) { peek.close() }
                }.padding(.horizontal, 14).frame(height: 48)
                Theme.line.frame(height: 1)
                PeekContent(page: p).id(key(p)).frame(maxWidth: .infinity, maxHeight: .infinity)
                Theme.line.frame(height: 1)
                HStack(spacing: 14) {
                    hint("← →", "Previous / next"); hint("↩", "Open"); hint("esc", "Close")
                    if case .picture(let x) = p.content, x.scale < 0.8, p.size.width > 620 { hint("double-click", "Actual size") }
                    Spacer()
                    Text(peek.position)
                }.font(.system(size: 11)).foregroundStyle(Theme.secondary).padding(.horizontal, 14).frame(height: 28)
            }
        }.foregroundStyle(Theme.text).background(Theme.content).ignoresSafeArea()
    }
    /// A new view for each file, and again when it has been read.
    private func key(_ p: PeekPage) -> String { if case .loading = p.content { return "… " + p.item.path } else { return p.item.path } }
    private func hint(_ k: String, _ t: String) -> some View {
        HStack(spacing: 5) { Text(k).padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 3).fill(Theme.hover)); Text(t) }
    }
}

enum FolderSize {
    static func measure(_ root: String) -> (files: Int, bytes: Int64) {
        var queue = [root], files = 0, bytes: Int64 = 0
        while let d = queue.popLast(), !Task.isCancelled {
            for i in (try? Lister.list(d)) ?? [] { if i.isDir && !i.isLink { queue.append(i.path) } else { files += 1; bytes += i.size } }
        }
        return (files, bytes)
    }
}
/// Draws the common parts of Markdown: headings, lists, checkboxes, tables, quotes and code.
struct MarkdownView: View {
    enum Block { case heading(Int, String), text(String), bullet(String, Int), check(Bool, String), quote(String), code(String), table([[String]]), rule }
    let blocks: [Block]
    init(source: String) { blocks = MarkdownView.parse(source) }

    static func parse(_ s: String) -> [Block] {
        var out: [Block] = [], para: [String] = [], table: [[String]] = [], code: [String]?
        func flush() {
            if !para.isEmpty { out.append(.text(para.joined(separator: " "))); para = [] }
            if !table.isEmpty { out.append(.table(table)); table = [] }
        }
        for raw in s.components(separatedBy: .newlines) {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("```") { if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }; continue }
            if code != nil { code!.append(raw); continue }
            if l.hasPrefix("|") {
                if !para.isEmpty { flush() }
                let cells = l.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { table.append(cells) }
                continue
            }
            if !table.isEmpty { flush() }
            let hashes = l.prefix { $0 == "#" }.count, indent = raw.prefix { $0 == " " || $0 == "\t" }.count / 2
            if l.isEmpty { flush() }
            else if (1...6).contains(hashes), l.dropFirst(hashes).hasPrefix(" ") { flush(); out.append(.heading(hashes, String(l.dropFirst(hashes + 1)))) }
            else if l == "---" || l == "***" { flush(); out.append(.rule) }
            else if l.lowercased().hasPrefix("- [x] ") { flush(); out.append(.check(true, String(l.dropFirst(6)))) }
            else if l.hasPrefix("- [ ] ") { flush(); out.append(.check(false, String(l.dropFirst(6)))) }
            else if l.hasPrefix("- ") || l.hasPrefix("* ") || l.hasPrefix("+ ") { flush(); out.append(.bullet("•  " + l.dropFirst(2), indent)) }
            else if let d = l.firstIndex(of: "."), d != l.startIndex, l[..<d].allSatisfy(\.isNumber), l[l.index(after: d)...].hasPrefix(" ") { flush(); out.append(.bullet(l, indent)) }
            else if l.hasPrefix(">") { flush(); out.append(.quote(l.dropFirst().trimmingCharacters(in: .whitespaces))) }
            else { para.append(l) }
        }
        if let code { out.append(.code(code.joined(separator: "\n"))) }
        flush()
        return out
    }
    private func inline(_ s: String) -> Text { Text((try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .heading(let n, let t): inline(t).font(.system(size: [24, 19, 16, 14, 13, 13][n - 1], weight: .semibold)).padding(.top, n < 3 ? 8 : 4)
                case .text(let t): inline(t).font(.system(size: 13.5)).lineSpacing(3)
                case .bullet(let t, let n): inline(t).font(.system(size: 13.5)).padding(.leading, CGFloat(n) * 16 + 6)
                case .check(let on, let t):
                    HStack(spacing: 8) { Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Theme.secondary); inline(t).font(.system(size: 13.5)) }
                case .quote(let t): inline(t).font(.system(size: 13.5)).foregroundStyle(Theme.secondary).padding(.leading, 12).overlay(alignment: .leading) { Theme.line.frame(width: 3) }
                case .code(let t): Text(t).font(.system(size: 12, design: .monospaced)).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 6).fill(Theme.hover))
                case .rule: Theme.line.frame(height: 1)
                case .table(let rows):
                    Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { r, cells in
                            GridRow {
                                ForEach(Array(cells.enumerated()), id: \.offset) { _, c in
                                    inline(c).font(.system(size: 13, weight: r == 0 ? .semibold : .regular)).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(r == 0 ? Theme.hover : .clear)
                                }
                            }
                            Theme.line.frame(height: 1)
                        }
                    }.overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.line))
                }
            }
        }.textSelection(.enabled)
    }
}
