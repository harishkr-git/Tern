import AppKit
import ImageIO
import QuickLookThumbnailing
import SwiftUI

/// Small pictures of files, made in the background and kept in memory.
final class Thumbs {
    static let shared = Thumbs()
    private let cache = NSCache<NSString, NSImage>()
    private var sizes: [String: CGSize] = [:]
    private var dates: [String: Date] = [:]
    private let queue = OperationQueue()
    init() { cache.countLimit = 3000; queue.maxConcurrentOperationCount = 4 }

    static func worth(_ i: FileItem) -> Bool { !i.cloudOnly && !i.browsable && [.image, .video, .pdf, .document, .sheet, .slides, .app].contains(i.kind) }
    private func key(_ i: FileItem, _ s: CGFloat) -> NSString { "\(i.path)|\(i.modified.timeIntervalSince1970)|\(Int(s))" as NSString }
    func cached(_ i: FileItem, _ s: CGFloat) -> NSImage? { cache.object(forKey: key(i, s)) }

    /// Calls back on the main thread, with nil when there's no picture for the file.
    func load(_ i: FileItem, _ s: CGFloat, _ done: @escaping (NSImage?) -> Void) {
        let k = key(i, s)
        if let c = cache.object(forKey: k) { done(c); return }
        if i.kind == .app {
            let icon = NSWorkspace.shared.icon(forFile: i.path)
            icon.size = NSSize(width: s, height: s)
            cache.setObject(icon, forKey: k)
            done(icon)
            return
        }
        let r = QLThumbnailGenerator.Request(fileAt: i.url, size: CGSize(width: s, height: s), scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: r) { rep, _ in
            let img = rep?.nsImage
            DispatchQueue.main.async { if let img { self.cache.setObject(img, forKey: k) }; done(img) }
        }
    }

    /// Pixel size and date taken, read from the picture's header.
    static func facts(_ path: String) -> (CGSize?, Date?) {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              var w = p[kCGImagePropertyPixelWidth] as? Double, var h = p[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else { return (nil, nil) }
        if let o = p[kCGImagePropertyOrientation] as? Int, o >= 5 { swap(&w, &h) }
        var taken: Date?
        if let e = p[kCGImagePropertyExifDictionary] as? [CFString: Any], let t = e[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            taken = f.date(from: t)
        }
        return (CGSize(width: w, height: h), taken)
    }
    func size(_ i: FileItem) -> CGSize? { sizes[i.path] }
    func date(_ i: FileItem) -> Date { dates[i.path] ?? i.modified }
    /// Reads the shapes of many pictures; `done` runs once they are all known.
    func measure(_ items: [FileItem], _ done: @escaping () -> Void) {
        let need = items.filter { sizes[$0.path] == nil && $0.kind == .image && !$0.cloudOnly }
        guard !need.isEmpty else { return }
        queue.addOperation {
            var found = [(CGSize?, Date?)](repeating: (nil, nil), count: need.count)
            found.withUnsafeMutableBufferPointer { b in
                let base = b
                DispatchQueue.concurrentPerform(iterations: need.count) { n in base[n] = Thumbs.facts(need[n].path) }
            }
            DispatchQueue.main.async {
                for (i, f) in zip(need, found) { self.sizes[i.path] = f.0 ?? CGSize(width: 1, height: 1); if let d = f.1 { self.dates[i.path] = d } }
                done()
            }
        }
    }
}

/// What both kinds of list share: menus, keys, dragging, dropping and renaming in place.
class ListBase: NSObject, NSTextFieldDelegate {
    unowned let browser: Browser
    let pane: Pane
    var version = -1
    var syncing = false
    private var style = ""
    /// True when colours, extensions or cut files changed, so the cells must be drawn again.
    func restyled() -> Bool {
        let d = Settings.shared.data
        let now = "\(Theme.dark)\(d.accent)\(d.darkStyle.rawValue)\(d.showExtensions)\(Browser.cut.change)\(Settings.shared.look?.hashValue ?? 0)"
        defer { style = now }
        return now != style
    }
    private var editor: NSTextField?
    private var editing: String?

    init(_ b: Browser, _ p: Pane) { browser = b; pane = p }

    var view: NSView { fatalError() }
    func nameRect(_ path: String) -> NSRect? { nil }
    func item(at p: NSPoint) -> FileItem? { nil }

    func focusPane() {
        if let n = browser.tab.panes.firstIndex(where: { $0.id == pane.id }), browser.tab.active != n { browser.tab.active = n }
    }
    func menu(_ e: NSEvent) {
        focusPane()
        let at = view.convert(e.locationInWindow, from: nil), hit = item(at: at)
        if let hit { if !pane.selection.contains(hit.path) { pane.selection = [hit.path] } } else { pane.selection = [] }
        guard let w = view.window else { return }
        ContextMenu.show(browser, at: w.convertPoint(toScreen: e.locationInWindow))
    }
    func key(_ e: NSEvent) -> Bool {
        focusPane()
        if browser.handleKey(e) { return true }
        guard let l = Jump.letters(e) else { return false }
        pane.jump(l)
        return true
    }
    func open() { browser.openItems(pane.selectedItems) }
    func hovering(_ i: FileItem?, left: Bool = false) {
        if left { HoverPick.cursorLeft() } else { HoverPick.cursor(over: i != nil) }
        if HoverPick.shared.onItem != (i != nil) { HoverPick.shared.onItem = i != nil }
        HoverPick.shared.over(i?.path, pane, browser, list: view)
    }

    // Dragging
    func paths(_ i: NSDraggingInfo) -> [String] {
        (i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.path)
    }
    func operation(_ i: NSDraggingInfo, into dir: String) -> NSDragOperation {
        guard !dir.isEmpty else { return [] }
        let p = paths(i)
        if p.isEmpty || p.contains(where: { Paths.contains($0, dir) }) { return [] }
        if p.allSatisfy({ Paths.parent($0) == dir }) && !NSEvent.modifierFlags.contains(.option) { return [] }
        return NSEvent.modifierFlags.contains(.option) ? .copy : i.draggingSourceOperationMask.contains(.move) ? .move : .copy
    }
    func accept(_ i: NSDraggingInfo, into dir: String) -> Bool {
        let p = paths(i)
        guard !p.isEmpty, !dir.isEmpty else { return false }
        DispatchQueue.main.async { Browser.drop(p, into: dir) }
        return true
    }

    // Renaming in place
    func syncRename() {
        guard pane.renaming != editing else { return }
        editor?.removeFromSuperview()
        editor = nil
        editing = pane.renaming
        guard let path = editing, var r = nameRect(path) else { return }
        r.size.width = max(r.width, 120)
        let f = NSTextField(string: Paths.name(path))
        f.frame = r.insetBy(dx: -4, dy: -1)
        f.font = .systemFont(ofSize: 13)
        f.delegate = self
        f.focusRingType = .none
        f.isBordered = true
        f.bezelStyle = .squareBezel
        f.cell?.isScrollable = true
        view.addSubview(f)
        editor = f
        view.window?.makeFirstResponder(f)
        let stem = Paths.isDirectory(path) ? Paths.name(path) : Paths.stem(Paths.name(path))
        f.currentEditor()?.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
    }
    private func endRename(save: Bool) {
        guard let f = editor, let path = editing else { return }
        let name = f.stringValue
        editor = nil
        editing = nil
        f.delegate = nil
        view.window?.makeFirstResponder(view)
        f.removeFromSuperview()
        pane.renaming = nil
        if save { browser.rename(path, to: name) }
    }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { endRename(save: true); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { endRename(save: false); return true }
        return false
    }
    func controlTextDidEndEditing(_ n: Notification) { endRename(save: true) }
}

// MARK: - Details

private final class DetailsTable: NSTableView, PointedView {
    weak var base: ListBase?
    var hover = -1 { didSet { if hover != oldValue { for r in [oldValue, hover] where r >= 0 && r < numberOfRows { mark(r) } } } }
    private func mark(_ r: Int) {
        rowView(atRow: r, makeIfNecessary: false)?.needsDisplay = true
        for c in 0..<numberOfColumns { (view(atColumn: c, row: r, makeIfNecessary: false) as? NameCell)?.underlined = r == hover && HoverPick.underline }
    }
    override func keyDown(with e: NSEvent) { if base?.key(e) != true { super.keyDown(with: e) } }
    override func menu(for e: NSEvent) -> NSMenu? { base?.menu(e); return nil }
    private var pressed: NSEvent?
    override func mouseDown(with e: NSEvent) {
        pressed = e
        base?.focusPane()
        super.mouseDown(with: e)
        // The table follows the mouse until it is let go, and then no mouseUp comes.
        if let now = NSApp.currentEvent, now.type == .leftMouseUp { released(now) }
    }
    override func mouseUp(with e: NSEvent) { super.mouseUp(with: e); released(e) }
    /// One click opens. The table's own action can come late, while it waits for a second click. A box drawn around rows isn't a click.
    private func released(_ e: NSEvent) {
        guard let d = pressed else { return }
        pressed = nil
        guard HoverPick.on, d.clickCount == 1, d.modifierFlags.isDisjoint(with: [.command, .shift]), hypot(e.locationInWindow.x - d.locationInWindow.x, e.locationInWindow.y - d.locationInWindow.y) < 5,
              let base, let i = base.item(at: convert(d.locationInWindow, from: nil)) else { return }
        base.browser.openItems([i])
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["hover"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: ["hover": true]))
    }
    override func mouseMoved(with e: NSEvent) { if holds(e.locationInWindow) { look(at: e.locationInWindow) } }
    func look(at spot: NSPoint) {
        let p = convert(spot, from: nil), i = visibleRect.contains(p) ? base?.item(at: p) : nil
        hover = i == nil ? -1 : row(at: p)
        base?.hovering(i)
    }
    override func cursorUpdate(with e: NSEvent) { if holds(e.locationInWindow) { HoverPick.cursor(over: base?.item(at: convert(e.locationInWindow, from: nil)) != nil) } }
    override func mouseExited(with e: NSEvent) { exited(e) }
    func leave() { hover = -1; base?.hovering(nil, left: true) }
    override func drawGrid(inClipRect r: NSRect) {}
}

private final class DetailsRow: NSTableRowView {
    var index = 0
    override var isEmphasized: Bool { get { true } set {} }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func drawBackground(in r: NSRect) {
        guard !isGroupRowStyle, !isSelected, let t = superview as? DetailsTable, t.hover == t.row(for: self) else { return }
        Theme.nsHover.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 5, yRadius: 5).fill()
    }
    override func drawSelection(in r: NSRect) {
        if let g = NSGraphicsContext.current?.cgContext { Mark.draw(g, bounds.insetBy(dx: 6, dy: 1), radius: 5, flipped: isFlipped) }
    }
    /// Some themes fill the selected row with a color that needs text of another.
    override var isSelected: Bool { didSet { if isSelected != oldValue { subviews.forEach(paint); needsLayout = true } } }
    /// Text stops before the flames, squares or barcode at the end of some selections.
    override func layout() {
        super.layout()
        let free = isSelected ? bounds.maxX - 6 - Mark.tail : .infinity
        for case let v as NSTableCellView in subviews {
            guard let c = v.constraints.first(where: { $0.identifier == "end" }) else { continue }
            let want = max(-v.frame.width + 8, min(-6, free - v.frame.maxX))
            if c.constant != want { c.constant = want }
        }
    }
    override func didAddSubview(_ v: NSView) { super.didAddSubview(v); if isSelected { paint(v) } }
    private func paint(_ v: NSView) {
        guard !isGroupRowStyle else { return }
        if let n = v as? NameCell { n.marked = isSelected } else if let c = v as? NSTableCellView { c.textField?.textColor = (isSelected ? Theme.nsOnMark : nil) ?? Theme.nsSecondary }
    }
    override func drawDraggingDestinationFeedback(in r: NSRect) {
        Theme.nsAccent.setStroke()
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 7, dy: 2), xRadius: 5, yRadius: 5)
        p.lineWidth = 2
        p.stroke()
    }
}

private final class FlatHeaderCell: NSTableHeaderCell {
    var direction: Bool?
    override func draw(withFrame f: NSRect, in v: NSView) {
        let s = NSMutableAttributedString(string: stringValue, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: direction == nil ? .regular : .semibold),
            .foregroundColor: direction == nil ? Theme.nsSecondary : Theme.nsText])
        if let direction { s.append(NSAttributedString(string: direction ? "  ⌃" : "  ⌄", attributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: Theme.nsSecondary])) }
        let w = s.size()
        let x = alignment == .right ? f.maxX - w.width - 6 : f.minX + (tag == 1 ? 32 : 4)
        s.draw(at: NSPoint(x: x, y: f.midY - w.height / 2))
    }
    override func highlight(_ flag: Bool, withFrame f: NSRect, in v: NSView) { draw(withFrame: f, in: v) }
}
private final class FlatHeader: NSTableHeaderView {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["hover"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: ["hover": true]))
    }
    private func over(_ e: NSEvent?) {
        // The edge between two columns changes their width, so it keeps its own pointer.
        let p = e.map { convert($0.locationInWindow, from: nil) }, c = p.map { column(at: $0) } ?? -1
        let on = c >= 0 && headerRect(ofColumn: c).insetBy(dx: 5, dy: 0).contains(p!)
        if HoverPick.shared.onHeader != on { HoverPick.shared.onHeader = on }
    }
    override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); over(e) }
    override func mouseMoved(with e: NSEvent) { super.mouseMoved(with: e); over(e) }
    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); over(nil) }
    override func draw(_ r: NSRect) {
        guard let t = tableView else { return }
        Theme.nsContent.setFill() // rows scroll by underneath
        bounds.fill()
        for (n, c) in t.tableColumns.enumerated() { c.headerCell.draw(withFrame: headerRect(ofColumn: n), in: self) }
        Theme.nsLine.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }
}

extension NSImageView {
    /// Lights a glyph up in the themes that glow.
    func glow(_ k: FileKind?, on: Bool) {
        guard let k, !on, Theme.look?.glow == true else { if shadow != nil { shadow = nil }; return }
        let s = NSShadow()
        s.shadowColor = Theme.tint(k).withAlphaComponent(0.95)
        s.shadowOffset = .zero
        s.shadowBlurRadius = 7
        wantsLayer = true
        clipsToBounds = false
        shadow = s
    }
}
/// The background of a file in the grid.
private final class MarkBox: NSView {
    var on = false { didSet { if on != oldValue { needsDisplay = true } } }
    var radius: CGFloat = 6
    override func draw(_ r: NSRect) { if on, let g = NSGraphicsContext.current?.cgContext { Mark.draw(g, bounds, radius: radius, flipped: isFlipped) } }
}

final class NameCell: NSTableCellView {
    let icon = NSImageView(), label = NSTextField(labelWithString: ""), badge = NSTextField(labelWithString: "")
    var shown: String?
    private var nameLength = 0, kind: FileKind?
    /// On a selected row.
    var marked = false { didSet { if marked != oldValue { paint() } } }
    private func paint() {
        let on = marked ? Theme.nsOnMark : nil, t = NSMutableAttributedString(attributedString: label.attributedStringValue), n = min(nameLength, t.length)
        t.addAttribute(.foregroundColor, value: on ?? Theme.nsText, range: NSRange(location: 0, length: n))
        t.addAttribute(.foregroundColor, value: on ?? Theme.nsSecondary, range: NSRange(location: n, length: t.length - n))
        label.attributedStringValue = t
        badge.textColor = on ?? (compared ? Theme.nsAccent : Theme.nsSecondary)
        if let kind { icon.image = Theme.icon(kind, size: 14, on: marked); icon.glow(kind, on: marked) }
    }
    private var compared = false
    /// The name is underlined under the pointer when one click opens it.
    var underlined = false {
        didSet {
            guard underlined != oldValue else { return }
            let t = NSMutableAttributedString(attributedString: label.attributedStringValue), r = NSRange(location: 0, length: min(nameLength, t.length))
            if underlined { t.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: r) } else { t.removeAttribute(.underlineStyle, range: r) }
            label.attributedStringValue = t
        }
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        label.lineBreakMode = .byTruncatingMiddle
        label.font = .systemFont(ofSize: 13)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        badge.font = .systemFont(ofSize: 10.5, weight: .medium)
        icon.unregisterDraggedTypes() // drops belong to the list, not to the picture
        icon.imageScaling = .scaleProportionallyDown
        label.maximumNumberOfLines = 1
        label.cell?.usesSingleLineMode = true
        let s = NSStackView(views: [icon, label, badge])
        s.spacing = 8
        s.translatesAutoresizingMaskIntoConstraints = false
        addSubview(s)
        textField = label
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18),
            s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), s.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            s.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }
    func fill(_ i: FileItem, mark: CompareMark?, cut: Bool, subtitle: String?) {
        shown = i.path
        let name = Settings.shared.data.showExtensions || i.browsable ? i.name : Paths.stem(i.name)
        let text = NSMutableAttributedString(string: name, attributes: [.foregroundColor: Theme.nsText, .font: NSFont.systemFont(ofSize: 13)])
        if let subtitle { text.append(NSAttributedString(string: "   " + subtitle, attributes: [.foregroundColor: Theme.nsSecondary, .font: NSFont.systemFont(ofSize: 11)])) }
        underlined = false
        nameLength = (name as NSString).length
        label.attributedStringValue = text
        kind = i.kind
        compared = mark != nil
        marked = false // the row says so again when it takes the cell
        icon.image = Theme.icon(i.kind, size: 14)
        icon.glow(i.kind, on: false)
        if i.kind == .app { Thumbs.shared.load(i, 18) { [weak self] in if let self, self.shown == i.path, let img = $0 { self.kind = nil; self.icon.image = img } } }
        badge.stringValue = mark?.rawValue ?? (i.cloudOnly ? "☁︎" : i.isLink ? "↗" : "")
        badge.textColor = mark == nil ? Theme.nsSecondary : Theme.nsAccent
        badge.isHidden = badge.stringValue.isEmpty
        alphaValue = cut || i.hidden ? 0.5 : 1
    }
}

final class DetailsController: ListBase, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = DetailsTable()
    private var shownColumns: [SortKey] = []
    /// The rows as last given to the table. The pane may already be ahead, and the table must never ask about rows that went.
    private var rows: [Row] = []
    var width: CGFloat = 0
    override var view: NSView { table }

    override init(_ b: Browser, _ p: Pane) {
        super.init(b, p)
        table.base = self
        table.dataSource = self
        table.delegate = self
        table.headerView = FlatHeader(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
        table.rowHeight = 29
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.style = .plain
        table.backgroundColor = .clear
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = true
        table.allowsTypeSelect = false // Jump does that
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(DragOut.inside, forLocal: true)
        table.setDraggingSourceOperationMask(DragOut.outside, forLocal: false)
        table.setAccessibilityLabel("Files")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
    @objc private func scrolled() {
        table.hover = -1 // another row lies under the pointer now
        if shownPath == pane.path { pane.scroll = scroll.contentView.bounds.origin }
    }
    /// A narrow list, as in split view, keeps to the name and the date.
    private var wanted: [SortKey] {
        let all = pane.prefs.columns, w = width
        return w > 0 && w < 480 ? all.filter { $0 == .name || $0 == .modified } : all
    }
    private var shownPath: String?

    private func setColumns(_ keys: [SortKey]) {
        shownColumns = keys
        table.tableColumns.forEach(table.removeTableColumn)
        for k in keys {
            let c = NSTableColumn(identifier: .init(k.rawValue)), h = FlatHeaderCell(textCell: k.rawValue)
            h.tag = k == .name ? 1 : 0
            h.alignment = k == .size ? .right : .left
            c.headerCell = h
            c.minWidth = k == .name ? 150 : 60
            c.width = k == .name ? 200 : k == .size ? 78 : k == .type ? 140 : 160
            c.resizingMask = k == .name ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            table.addTableColumn(c)
        }
        table.sizeToFit()
    }

    func update() {
        if shownColumns != wanted { setColumns(wanted) }
        for c in table.tableColumns {
            (c.headerCell as? FlatHeaderCell)?.direction = c.identifier.rawValue == pane.prefs.sort.rawValue ? pane.prefs.ascending : nil
        }
        table.headerView?.needsDisplay = true
        syncing = true
        if restyled() || version != pane.version {
            version = pane.version
            rows = pane.rows
            table.hover = -1
            table.reloadData()
            if shownPath != pane.path, !rows.isEmpty {
                let at = pane.scroll, path = pane.path
                DispatchQueue.main.async { [self] in
                    if pane.reveal == nil { scroll.contentView.scroll(to: at ?? NSPoint(x: 0, y: -scroll.contentView.contentInsets.top)); scroll.reflectScrolledClipView(scroll.contentView) }
                    shownPath = path
                }
            }
        }
        let want = IndexSet(pane.selection.compactMap { pane.rowOf[$0] }.filter { $0 < rows.count })
        if table.selectedRowIndexes != want { table.selectRowIndexes(want, byExtendingSelection: false) }
        syncing = false
        if let r = pane.reveal, let n = pane.rowOf[r], n < rows.count {
            table.scrollRowToVisible(n)
            DispatchQueue.main.async { [self] in if pane.reveal == r { pane.reveal = nil } }
        }
        syncRename()
    }

    override func nameRect(_ path: String) -> NSRect? {
        guard let n = pane.rowOf[path], n < rows.count, let c = shownColumns.firstIndex(of: .name) else { return nil }
        table.scrollRowToVisible(n)
        var r = table.frameOfCell(atColumn: c, row: n)
        r.origin.x += 34; r.size.width -= 40; r.origin.y += 4; r.size.height = 21
        return r
    }
    override func item(at p: NSPoint) -> FileItem? { let n = table.row(at: p); return rows.indices.contains(n) ? rows[n].item : nil }

    @objc private func doubleClicked() { if table.clickedRow >= 0, !Settings.shared.data.singleClick { open() } }

    func numberOfRows(in t: NSTableView) -> Int { rows.count }
    func tableView(_ t: NSTableView, isGroupRow row: Int) -> Bool { rows[row].item == nil }
    func tableView(_ t: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].item != nil }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { DetailsRow() }
    func tableView(_ t: NSTableView, didClick c: NSTableColumn) { if let k = SortKey(rawValue: c.identifier.rawValue) { pane.sort(by: k) } }
    func tableViewColumnDidMove(_ n: Notification) {
        let keys = table.tableColumns.compactMap { SortKey(rawValue: $0.identifier.rawValue) }
        guard keys.count == pane.prefs.columns.count else { shownColumns = keys; return }
        shownColumns = keys
        pane.setPrefs { $0.columns = keys }
    }
    func tableViewSelectionDidChange(_ n: Notification) {
        guard !syncing else { return }
        pane.selection = Set(table.selectedRowIndexes.compactMap { rows[$0].item?.path })
        Peek.shared.follow(browser)
    }

    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        guard let i = rows[row].item else {
            let f = NSTextField(labelWithString: ""), v = NSView()
            if case .header(let s) = rows[row] { f.stringValue = s }
            f.font = .systemFont(ofSize: 12, weight: .semibold)
            f.textColor = Theme.nsSecondary
            f.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(f)
            NSLayoutConstraint.activate([f.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 10), f.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
            return v
        }
        guard let c, let k = SortKey(rawValue: c.identifier.rawValue) else { return nil }
        if k == .name {
            let v = t.makeView(withIdentifier: c.identifier, owner: nil) as? NameCell ?? { let v = NameCell(); v.identifier = c.identifier; return v }()
            v.fill(i, mark: pane.marks[i.path], cut: Browser.cut.paths.contains(i.path), subtitle: pane.isSearch ? pane.place(of: i) : nil)
            v.underlined = row == table.hover && HoverPick.underline // the pointer may have been here before the row was drawn
            return v
        }
        let v = t.makeView(withIdentifier: c.identifier, owner: nil) as? NSTableCellView ?? {
            let v = NSTableCellView(), f = NSTextField(labelWithString: "")
            v.identifier = c.identifier
            f.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            f.lineBreakMode = .byTruncatingTail
            f.alignment = k == .size ? .right : .left
            f.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(f)
            v.textField = f
            let end = f.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -6)
            end.identifier = "end"
            NSLayoutConstraint.activate([f.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 4), end, f.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
            return v
        }()
        v.textField?.textColor = Theme.nsSecondary
        switch k {
        case .modified: v.textField?.stringValue = Fmt.date(i.modified)
        case .created: v.textField?.stringValue = Fmt.date(i.created)
        case .size: v.textField?.stringValue = i.isDir ? "" : Fmt.size(i.size)
        default: v.textField?.stringValue = i.typeName
        }
        return v
    }

    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { rows[row].item.map { $0.url as NSURL } }
    func tableView(_ t: NSTableView, validateDrop i: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        if op == .on, rows.indices.contains(row), let f = rows[row].item, f.browsable { return operation(i, into: f.path) }
        t.setDropRow(-1, dropOperation: .on)
        return operation(i, into: pane.path)
    }
    func tableView(_ t: NSTableView, acceptDrop i: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let f = rows.indices.contains(row) ? rows[row].item : nil
        return accept(i, into: f?.browsable == true ? f!.path : pane.path)
    }
}

// MARK: - Icons, List and Photos

private final class Grid: NSCollectionView, PointedView {
    weak var base: ListBase?
    override func keyDown(with e: NSEvent) { if base?.key(e) != true { super.keyDown(with: e) } }
    override func menu(for e: NSEvent) -> NSMenu? { base?.menu(e); return nil }
    private var pressed: NSEvent?
    override func mouseDown(with e: NSEvent) {
        base?.focusPane()
        pressed = e
        super.mouseDown(with: e)
        // The view may follow the mouse until it is let go, and then no mouseUp comes.
        if let now = NSApp.currentEvent, now.type == .leftMouseUp { released(now) }
    }
    override func mouseUp(with e: NSEvent) { super.mouseUp(with: e); released(e) }
    /// Opens what was clicked. A press that turned into a drag isn't a click.
    private func released(_ e: NSEvent) {
        guard let d = pressed else { return }
        pressed = nil
        guard hypot(e.locationInWindow.x - d.locationInWindow.x, e.locationInWindow.y - d.locationInWindow.y) < 5, d.modifierFlags.isDisjoint(with: [.command, .shift]),
              let base, let i = base.item(at: convert(d.locationInWindow, from: nil)) else { return }
        if HoverPick.on { if d.clickCount == 1 { base.browser.openItems([i]) } } else if d.clickCount == 2 { base.open() }
    }

    var hover: String? { didSet { if hover != oldValue { for c in visibleItems() { if let c = c as? GridCell { c.hovered = c.path == hover && HoverPick.on } } } } }
    private func tip(_ i: FileItem?) {
        let c = i.flatMap { i in visibleItems().lazy.compactMap { $0 as? GridCell }.first { $0.path == i.path } }
        InfoTip.shared.over(c == nil ? nil : i, c?.view.frame ?? .zero, self, note: c?.note, folder: base?.pane.isSearch == true)
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { InfoTip.shared.gone(self) } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["hover"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: ["hover": true]))
    }
    private func under(_ spot: NSPoint) -> FileItem? { let p = convert(spot, from: nil); return visibleRect.contains(p) ? base?.item(at: p) : nil }
    override func mouseMoved(with e: NSEvent) { if holds(e.locationInWindow) { look(at: e.locationInWindow) } }
    /// With nothing in it, a message and its button may lie over it, and the pointer is theirs.
    private var vacant: Bool { base?.pane.items.isEmpty == true && base?.pane.leftOut.count ?? 0 > 0 }
    func look(at spot: NSPoint) { if vacant { return }; let i = under(spot); hover = i?.path; base?.hovering(i); tip(i) }
    override func cursorUpdate(with e: NSEvent) { if !vacant, holds(e.locationInWindow) { HoverPick.cursor(over: under(e.locationInWindow) != nil) } }
    override func mouseExited(with e: NSEvent) { exited(e) }
    func leave() { hover = nil; base?.hovering(nil, left: true); tip(nil) }
}

final class GridCell: NSCollectionViewItem {
    private let pic = NSImageView(), label = NSTextField(wrappingLabelWithString: ""), box = MarkBox()
    private(set) var path = "", note: String?
    private var mode = ViewMode.icons, name = "", kind: FileKind?, glyph: CGFloat = 14
    var hovered = false { didSet { if hovered != oldValue { drawName(); highlight(isSelected) } } }
    private func drawName() {
        guard hovered, HoverPick.underline else { label.stringValue = name; return }
        let p = NSMutableParagraphStyle()
        p.alignment = label.alignment
        p.lineBreakMode = label.lineBreakMode
        label.attributedStringValue = NSAttributedString(string: name, attributes: [.font: label.font ?? .systemFont(ofSize: 12.5), .foregroundColor: label.textColor ?? Theme.nsText, .paragraphStyle: p, .underlineStyle: NSUnderlineStyle.single.rawValue])
    }
    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        box.wantsLayer = true
        view.addSubview(box)
        view.addSubview(pic)
        view.addSubview(label)
        pic.unregisterDraggedTypes() // drops belong to the list, not to the picture
        pic.wantsLayer = true
        label.isSelectable = false // a wrapping label is selectable, which shows the text cursor over the name
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byTruncatingMiddle
        label.cell?.truncatesLastVisibleLine = true
    }
    func fill(_ i: FileItem, _ m: ViewMode, size: CGFloat, mark: CompareMark?) {
        path = i.path
        mode = m
        name = Settings.shared.data.showExtensions || i.browsable ? i.name : Paths.stem(i.name)
        hovered = false
        label.stringValue = name
        label.textColor = Theme.nsText
        label.font = .systemFont(ofSize: 12.5)
        label.alignment = m == .icons ? .center : .left
        label.maximumNumberOfLines = m == .icons ? 2 : 1
        label.isHidden = m == .photos
        note = mark?.rawValue
        view.alphaValue = i.hidden || Browser.cut.paths.contains(i.path) ? 0.5 : 1
        view.setAccessibilityLabel(i.name)
        glyph = m == .list ? 14 : min(size * 0.55, 90)
        kind = i.kind
        pic.image = Theme.icon(i.kind, size: glyph)
        pic.imageScaling = .scaleProportionallyDown
        pic.layer?.cornerRadius = m == .list ? 0 : 4
        pic.glow(i.kind, on: false)
        pic.layer?.masksToBounds = Theme.look?.glow != true
        box.needsDisplay = true
        if m != .list || i.kind == .app, Thumbs.worth(i) {
            let want = m == .photos ? max(view.bounds.width, view.bounds.height, 200) : m == .list ? 18 : size
            Thumbs.shared.load(i, want.rounded(.up)) { [weak self] img in
                guard let self, self.path == i.path, let img else { return }
                self.kind = nil
                self.pic.glow(nil, on: false)
                self.pic.layer?.masksToBounds = true
                self.pic.image = img
                self.pic.imageScaling = .scaleProportionallyUpOrDown
            }
        }
        highlight(isSelected)
        view.needsLayout = true
        layoutParts()
    }
    override func viewDidLayout() { super.viewDidLayout(); layoutParts() }
    private func layoutParts() {
        let b = view.bounds
        switch mode {
        case .list:
            pic.frame = NSRect(x: 8, y: (b.height - 18) / 2, width: 18, height: 18)
            label.frame = NSRect(x: 34, y: (b.height - 17) / 2, width: b.width - 40, height: 17)
            box.frame = b
        case .photos:
            pic.frame = b
            box.frame = b
        default:
            pic.frame = NSRect(x: 8, y: 42, width: b.width - 16, height: b.height - 50)
            label.frame = NSRect(x: 4, y: 4, width: b.width - 8, height: 34)
            box.frame = b
        }
        box.radius = mode == .photos ? 4 : 6
        box.layer?.cornerRadius = box.radius
    }
    private func highlight(_ selected: Bool) {
        box.on = selected && mode != .photos
        box.layer?.backgroundColor = selected || !hovered ? nil : Theme.nsHover.cgColor
        let ink = (selected ? Theme.nsOnMark : nil) ?? Theme.nsText
        if label.textColor != ink { label.textColor = ink; drawName() }
        if let kind, Theme.look != nil { pic.image = Theme.icon(kind, size: glyph, on: selected); pic.glow(kind, on: selected) }
        view.layer?.cornerRadius = 4
        view.layer?.borderWidth = selected && mode == .photos ? 3 : 0
        view.layer?.borderColor = Theme.nsAccent.cgColor
    }
    override var isSelected: Bool { didSet { highlight(isSelected) } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { if highlightState == .asDropTarget { highlight(true) } else { highlight(isSelected || highlightState == .forSelection) } } }
}

final class GridHeader: NSView, NSCollectionViewElement {
    let label = NSTextField(labelWithString: "")
    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.frame = NSRect(x: 14, y: 6, width: max(0, frame.width - 28), height: 16)
        label.autoresizingMask = [.width]
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Pictures in their own shapes, none cropped: each one joins the column that is shortest so far.
final class PhotosLayout: NSCollectionViewLayout {
    var ratio: (IndexPath) -> CGFloat = { _ in 1 }
    private var frames: [[NSCollectionViewLayoutAttributes]] = [], headers: [NSCollectionViewLayoutAttributes] = [], height: CGFloat = 0
    override func prepare() {
        frames = []; headers = []
        guard let c = collectionView else { return }
        let gap: CGFloat = 3, side: CGFloat = 12, width = max(200, c.bounds.width - side * 2)
        let n = max(2, Int(width / 190)), w = (width - gap * CGFloat(n - 1)) / CGFloat(n)
        var y: CGFloat = 0
        for s in 0..<c.numberOfSections {
            let h = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, with: IndexPath(item: 0, section: s))
            h.frame = NSRect(x: 0, y: y, width: c.bounds.width, height: 30)
            headers.append(h)
            var tops = [CGFloat](repeating: y + 30, count: n), list: [NSCollectionViewLayoutAttributes] = []
            for i in 0..<c.numberOfItems(inSection: s) {
                let p = IndexPath(item: i, section: s), a = NSCollectionViewLayoutAttributes(forItemWith: p)
                let col = tops.indices.min { tops[$0] < tops[$1] }!, hh = (w / min(max(ratio(p), 0.3), 4)).rounded()
                a.frame = NSRect(x: side + CGFloat(col) * (w + gap), y: tops[col], width: w, height: hh)
                tops[col] += hh + gap
                list.append(a)
            }
            frames.append(list)
            y = tops.max()! + 8
        }
        height = y
    }
    override var collectionViewContentSize: NSSize { NSSize(width: collectionView?.bounds.width ?? 0, height: height) }
    override func layoutAttributesForElements(in r: NSRect) -> [NSCollectionViewLayoutAttributes] {
        headers.filter { $0.frame.intersects(r) } + frames.joined().filter { $0.frame.intersects(r) }
    }
    override func layoutAttributesForItem(at p: IndexPath) -> NSCollectionViewLayoutAttributes? { frames.indices.contains(p.section) && frames[p.section].indices.contains(p.item) ? frames[p.section][p.item] : nil }
    override func layoutAttributesForSupplementaryView(ofKind k: String, at p: IndexPath) -> NSCollectionViewLayoutAttributes? { headers.indices.contains(p.section) ? headers[p.section] : nil }
    override func shouldInvalidateLayout(forBoundsChange b: NSRect) -> Bool { b.width != collectionView?.bounds.width }
}

final class GridController: ListBase, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    let scroll = NSScrollView()
    private let grid = Grid()
    private(set) var sections: [(title: String, items: [FileItem])] = []
    private var place: [String: IndexPath] = [:]
    private var prefs = ViewPrefs()
    override var view: NSView { grid }
    private var mode: ViewMode { pane.prefs.mode == .columns ? .list : pane.prefs.mode }

    override init(_ b: Browser, _ p: Pane) {
        super.init(b, p)
        grid.base = self
        grid.dataSource = self
        grid.delegate = self
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.allowsEmptySelection = true
        grid.backgroundColors = [.clear]
        grid.registerForDraggedTypes([.fileURL])
        grid.setDraggingSourceOperationMask(DragOut.inside, forLocal: true)
        grid.setDraggingSourceOperationMask(DragOut.outside, forLocal: false)
        grid.setAccessibilityLabel("Files")
        scroll.documentView = grid
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        setLayout()
    }
    private var shownPath: String?
    @objc private func scrolled() {
        grid.hover = nil
        if shownPath == pane.path { pane.scroll = scroll.contentView.bounds.origin }
    }
    private func setLayout() {
        if mode == .photos {
            let l = PhotosLayout()
            l.ratio = { [weak self] p in
                guard let self, self.sections.indices.contains(p.section), let s = Thumbs.shared.size(self.sections[p.section].items[p.item]) else { return 1 }
                return s.width / s.height
            }
            grid.collectionViewLayout = l
        } else {
            let l = NSCollectionViewFlowLayout(), s = pane.prefs.iconSize
            l.itemSize = mode == .list ? NSSize(width: 230, height: 27) : NSSize(width: s + 28, height: s + 54)
            l.minimumInteritemSpacing = 6
            l.minimumLineSpacing = mode == .list ? 1 : 8
            l.sectionInset = NSEdgeInsets(top: 8, left: 12, bottom: 12, right: 12)
            grid.collectionViewLayout = l
        }
        // The collection view forgets its cells when it gets its first layout, so they're registered after it.
        grid.register(GridCell.self, forItemWithIdentifier: .init("cell"))
        grid.register(GridHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, withIdentifier: .init("head"))
    }
    private func build() {
        if mode == .photos {
            // Newest month first; only pictures and videos belong here.
            let list = pane.items.filter { $0.kind == .image || $0.kind == .video }.map { ($0, Thumbs.shared.date($0)) }.sorted { $0.1 > $1.1 }
            sections = []
            for (i, d) in list {
                let m = Fmt.month(d)
                if sections.last?.title == m { sections[sections.count - 1].items.append(i) } else { sections.append((m, [i])) }
            }
        } else {
            sections = []
            for r in pane.rows {
                switch r {
                case .header(let t): sections.append((t, []))
                case .item(let i): if sections.isEmpty { sections.append(("", [])) }; sections[sections.count - 1].items.append(i)
                }
            }
        }
        place = [:]
        for (s, sec) in sections.enumerated() { for (n, i) in sec.items.enumerated() { place[i.path] = IndexPath(item: n, section: s) } }
    }
    func update() {
        let recolored = restyled(), reshaped = prefs.mode != pane.prefs.mode || prefs.iconSize != pane.prefs.iconSize
        prefs = pane.prefs
        syncing = true
        if version != pane.version || reshaped || recolored {
            version = pane.version
            // The view must know the new sections before a new layout asks about them.
            grid.deselectAll(nil)
            grid.hover = nil
            build()
            grid.reloadData()
            if reshaped { setLayout(); grid.reloadData() }
            if mode == .photos {
                Thumbs.shared.measure(pane.items) { [weak self] in
                    guard let self, self.mode == .photos else { return }
                    self.build()
                    self.grid.reloadData()
                    self.grid.collectionViewLayout?.invalidateLayout()
                }
            }
            if shownPath != pane.path, !sections.isEmpty {
                let at = pane.scroll, path = pane.path
                DispatchQueue.main.async { [self] in
                    if pane.reveal == nil { scroll.contentView.scroll(to: at ?? .zero); scroll.reflectScrolledClipView(scroll.contentView) }
                    shownPath = path
                }
            }
        }
        let want = Set(pane.selection.compactMap { place[$0] })
        if grid.selectionIndexPaths != want { grid.selectionIndexPaths = want }
        syncing = false
        if let r = pane.reveal, let p = place[r] {
            grid.scrollToItems(at: [p], scrollPosition: .nearestHorizontalEdge)
            DispatchQueue.main.async { [self] in if pane.reveal == r { pane.reveal = nil } }
        }
        if let a = pane.anchor, let s = sections.firstIndex(where: { $0.title == a }) {
            if let f = grid.collectionViewLayout?.layoutAttributesForSupplementaryView(ofKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: s))?.frame {
                grid.scroll(NSPoint(x: 0, y: f.minY))
            }
            pane.anchor = nil
        }
        syncRename()
    }

    override func nameRect(_ path: String) -> NSRect? {
        guard mode != .photos, let p = place[path], let f = grid.collectionViewLayout?.layoutAttributesForItem(at: p)?.frame else { return nil }
        return mode == .list ? NSRect(x: f.minX + 34, y: f.minY + 3, width: f.width - 40, height: 21) : NSRect(x: f.minX + 4, y: f.maxY - 36, width: f.width - 8, height: 21)
    }
    override func item(at p: NSPoint) -> FileItem? { grid.indexPathForItem(at: p).map { sections[$0.section].items[$0.item] } }

    func numberOfSections(in c: NSCollectionView) -> Int { sections.count }
    func collectionView(_ c: NSCollectionView, numberOfItemsInSection s: Int) -> Int { sections[s].items.count }
    func collectionView(_ c: NSCollectionView, itemForRepresentedObjectAt p: IndexPath) -> NSCollectionViewItem {
        let cell = c.makeItem(withIdentifier: .init("cell"), for: p) as! GridCell, i = sections[p.section].items[p.item]
        cell.fill(i, mode, size: pane.prefs.iconSize, mark: pane.marks[i.path])
        return cell
    }
    func collectionView(_ c: NSCollectionView, viewForSupplementaryElementOfKind k: String, at p: IndexPath) -> NSView {
        let h = c.makeSupplementaryView(ofKind: k, withIdentifier: .init("head"), for: p) as! GridHeader
        h.label.stringValue = sections[p.section].title
        h.label.textColor = Theme.nsText
        return h
    }
    func collectionView(_ c: NSCollectionView, layout: NSCollectionViewLayout, referenceSizeForHeaderInSection s: Int) -> NSSize {
        sections[s].title.isEmpty ? .zero : NSSize(width: c.bounds.width, height: 28)
    }
    private func changed() {
        guard !syncing else { return }
        pane.selection = Set(grid.selectionIndexPaths.map { sections[$0.section].items[$0.item].path })
        Peek.shared.follow(browser)
    }
    func collectionView(_ c: NSCollectionView, didSelectItemsAt p: Set<IndexPath>) { changed() }
    func collectionView(_ c: NSCollectionView, didDeselectItemsAt p: Set<IndexPath>) { changed() }

    func collectionView(_ c: NSCollectionView, pasteboardWriterForItemAt p: IndexPath) -> NSPasteboardWriting? { sections[p.section].items[p.item].url as NSURL }
    func collectionView(_ c: NSCollectionView, validateDrop i: NSDraggingInfo, proposedIndexPath p: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation op: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        let at = p.pointee as IndexPath
        if op.pointee == .on, sections.indices.contains(at.section), sections[at.section].items.indices.contains(at.item), sections[at.section].items[at.item].browsable {
            return operation(i, into: sections[at.section].items[at.item].path)
        }
        op.pointee = .before
        return operation(i, into: pane.path)
    }
    func collectionView(_ c: NSCollectionView, acceptDrop i: NSDraggingInfo, indexPath p: IndexPath, dropOperation op: NSCollectionView.DropOperation) -> Bool {
        let f = op == .on && sections.indices.contains(p.section) && sections[p.section].items.indices.contains(p.item) ? sections[p.section].items[p.item] : nil
        return accept(i, into: f?.browsable == true ? f!.path : pane.path)
    }
}

struct DetailsList: NSViewRepresentable {
    let browser: Browser
    let width: CGFloat // a new width can change which columns fit
    @ObservedObject var pane: Pane
    @ObservedObject var settings = Settings.shared
    func makeCoordinator() -> DetailsController { DetailsController(browser, pane) }
    func makeNSView(context c: Context) -> NSScrollView {
        DispatchQueue.main.async { if browser.pane.id == pane.id, !(browser.window?.firstResponder is NSTextView) { browser.window?.makeFirstResponder(c.coordinator.view) } }
        return c.coordinator.scroll
    }
    func updateNSView(_ v: NSScrollView, context c: Context) { c.coordinator.width = width; c.coordinator.update() }
}
struct GridList: NSViewRepresentable {
    let browser: Browser
    @ObservedObject var pane: Pane
    @ObservedObject var settings = Settings.shared
    func makeCoordinator() -> GridController { GridController(browser, pane) }
    func makeNSView(context c: Context) -> NSScrollView {
        DispatchQueue.main.async { if browser.pane.id == pane.id, !(browser.window?.firstResponder is NSTextView) { browser.window?.makeFirstResponder(c.coordinator.view) } }
        return c.coordinator.scroll
    }
    func updateNSView(_ v: NSScrollView, context c: Context) { c.coordinator.update() }
}
