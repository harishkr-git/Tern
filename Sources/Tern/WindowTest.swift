import AppKit

/// Uses the real window the way a person does, with keys and clicks: `Tern --window-test <empty folder>`.
/// It has its own clipboard and Trash, so the person's stay as they are.
enum WindowTest {
    static func start(in base: String, pointerOnly: Bool = false) {
        let root = Paths.join(base, "tern-window-\(UUID().uuidString.prefix(8))"), bin = root + "-trash", fm = FileManager.default
        func p(_ s: String) -> String { Paths.join(root, s) }
        for d in [p("alpha/inner"), p("beta/inner"), p("many"), bin] { try? fm.createDirectory(atPath: d, withIntermediateDirectories: true) }
        for f in ["one.txt", "two.txt", "alpha/a.txt", "beta/b.txt"] { fm.createFile(atPath: p(f), contents: Data(f.utf8)) }
        DispatchQueue.concurrentPerform(iterations: 20_000) { n in fm.createFile(atPath: p("many/file \(n).txt"), contents: nil) }
        func paint(_ name: String, _ wide: Int, _ high: Int) {
            let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.setFillColor(NSColor.systemTeal.cgColor); c.fill(CGRect(x: 0, y: 0, width: wide, height: high))
            try? NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: p("alpha/inner/" + name)))
        }
        paint("1 wide.png", 3000, 2000); paint("2 tall.png", 2000, 3000); paint("3 icon.png", 16, 16)
        fm.createFile(atPath: p("alpha/inner/4 broken.png"), contents: Data("not a picture".utf8))
        fm.createFile(atPath: p("alpha/inner/5 code.swift"), contents: Data(String(repeating: String(repeating: "let x = 1; ", count: 20) + "\n", count: 200).utf8))
        CrashNote.install()
        BrowserWindow.alwaysKey = true
        HandMark.kept = true
        Ops.testTrash = bin
        Browser.board = NSPasteboard(name: .init(Paths.name(root)))
        Settings.shared.data.shelf = []
        App.shared.rebuildMenu()
        let b = App.shared.openWindow(tabs: [[root]]), w = b.window!
        w.ignoresMouseEvents = true // the person's own clicks; the test's come through the app's queue
        var passed = 0, failed = 0, size = NSSize.zero
        var asked = 0
        var rests: Double?
        /// A place near the bottom of the lists.
        let low = NSPoint(x: 420, y: 60)
        var rested = false, dimmed = false, began = Date()

        func key(_ s: String, to window: NSWindow? = nil) {
            let k = Shortcut(s)!
            let special: [String: (UInt16, String)] = ["return": (36, "\r"), "space": (49, " "), "escape": (53, "\u{1b}"), "delete": (51, "\u{8}"),
                                                       "f2": (120, "\u{F705}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}")]
            let (code, chars) = special[k.key] ?? (UInt16(["c": 8, "v": 9, "x": 7, "z": 6, "a": 0, "t": 17, "w": 13, "\\": 42, "[": 33, "p": 35, "f": 3][k.key] ?? 0), k.key)
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: k.flags, timestamp: 0, windowNumber: (window ?? w).windowNumber, context: nil,
                                           characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
            if k.menuKey != nil { _ = w.performKeyEquivalent(with: e) } else { (window ?? w).sendEvent(e) }
        }
        func list() -> NSView? {
            func walk(_ v: NSView) -> NSView? { v is NSTableView || v is NSCollectionView ? v : v.subviews.lazy.compactMap(walk).first }
            return walk(w.contentView!)
        }
        func focus() { if let l = list() { w.makeFirstResponder(l) } }
        func pick(_ n: String) { b.pane.selection = [Paths.join(b.pane.path, n)]; focus() }
        func names() -> [String] { b.pane.items.map(\.name) }
        func choose(_ menu: String, _ item: String) {
            guard let m = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == menu }), let n = m.items.firstIndex(where: { $0.title == item }) else { return }
            m.performActionForItem(at: n)
        }
        func menuPick(_ title: String) { ContextMenu.state(b).main.first { $0.title == title }?.action() }
        /// The middle of a favorite in the sidebar's first row.
        func tile(_ n: Int) -> NSPoint { NSPoint(x: 42 + 70 * CGFloat(n), y: w.frame.height - 146) }
        /// The heading of a section while the layout is edited, found by the eye beside it.
        func section(_ s: SideSection) -> NSPoint {
            let eye = HandCheck.controls(w).first { $0.name == "Hide \(s.rawValue)" || $0.name == "Show \(s.rawValue)" }
            return NSPoint(x: 90, y: eye?.box.midY ?? 0)
        }
        /// The scroll view of the sidebar, and how far it has gone.
        func sideList() -> NSScrollView? { all(w.contentView!).compactMap { $0 as? NSScrollView }.first { let r = $0.convert($0.bounds, to: nil); return r.minX < 5 && r.width < 260 } }
        func scrolled() -> CGFloat { sideList()?.contentView.bounds.minY ?? -1 }
        func beside(_ s: SideSection, _ dy: CGFloat) -> NSPoint { let p = section(s); return NSPoint(x: p.x, y: p.y + dy) }
        func here(_ s: String) -> Bool { Paths.exists(p(s)) }

        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        func settingsPage() -> NSScrollView? { all(w.contentView!).compactMap { $0 as? NSScrollView }.filter { ($0.documentView?.frame.height ?? 0) > 700 }.max { $0.frame.width < $1.frame.width } }
        /// Clicks the main button of the question that is about to open.
        func answer() {
            later(0.8) {
                guard let d = NSApp.modalWindow else { print("      no question"); return }
                for (kind, wait) in [(NSEvent.EventType.leftMouseDown, 0.01), (.leftMouseUp, 0.09)] {
                    later(wait) { NSApp.postEvent(NSEvent.mouseEvent(with: kind, location: NSPoint(x: d.frame.width - 87, y: 63), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: d.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false) }
                }
                later(1.2) { if NSApp.modalWindow === d { print("      still open"); NSApp.stopModal(withCode: .init(1)) } }
            }
        }
        /// Goes on while a question is open.
        func later(_ t: Double, _ f: @escaping () -> Void) { RunLoop.main.add(Timer(timeInterval: t, repeats: false) { _ in f() }, forMode: .common) }
        func wells() -> [NSColorWell] { all(w.contentView!).compactMap { $0 as? NSColorWell }.sorted { $0.convert(NSPoint.zero, to: nil).y > $1.convert(NSPoint.zero, to: nil).y } }
        /// Through the question, answered with Reset.
        func reset() {
            let t = Timer(timeInterval: 0.3, repeats: false) { _ in NSApp.stopModal(withCode: .init(0)) }
            RunLoop.main.add(t, forMode: .common)
            Settings.shared.askToReset(Settings.shared.keysInUse, "Glacier")
            began = Date()
        }
        /// Long enough for a late change to show itself.
        func calm() -> Bool { Date().timeIntervalSince(began) > 0.8 }
        /// Whether the bar below the files is the yellow of the test, in a picture of the window.
        func barColor() -> Bool? {
            guard let i = Pictures.photo(w) else { return nil }
            let scale = CGFloat(i.height) / w.frame.height
            guard let c = NSBitmapImageRep(cgImage: i).colorAt(x: i.width / 2, y: i.height - Int(14 * scale))?.usingColorSpace(.sRGB) else { return nil }
            // Each display shows the yellow a little differently; the bar's own colors are far from it on all of them.
            return c.redComponent > 0.9 && abs(c.greenComponent - 0.88) < 0.08 && c.blueComponent < 0.65
        }
        /// The first field that shows this, read from the top left.
        func code(_ t: String) -> NSTextField? {
            func at(_ v: NSView) -> NSPoint { v.convert(NSPoint.zero, to: nil) }
            return all(w.contentView!).compactMap { $0 as? NSTextField }.filter { $0.stringValue == t }.min { let a = at($0), b = at($1); return abs(a.y - b.y) > 5 ? a.y > b.y : a.x < b.x }
        }
        func fill(_ t: String, over old: String) {
            guard let f = code(old) else { return }
            w.makeFirstResponder(f)
            (w.firstResponder as? NSTextView)?.insertText(t, replacementRange: NSRange(location: 0, length: old.count))
        }
        func drop(_ files: [String], at spot: NSPoint) { FakeDrag(files, at: spot, in: w).land() }
        /// The middle of a row; no name means the empty space under the last one.
        func spot(_ name: String?) -> NSPoint {
            if let t = list() as? NSTableView {
                let r = name.flatMap { b.pane.rowOf[p($0)] }.map { t.rect(ofRow: $0) } ?? NSRect(x: 0, y: t.rect(ofRow: t.numberOfRows - 1).maxY + 30, width: 200, height: 20)
                return t.convert(NSPoint(x: r.minX + 80, y: r.midY), to: nil)
            }
            guard let g = list() as? NSCollectionView, let n = names().firstIndex(where: { $0 == name }),
                  let r = g.collectionViewLayout?.layoutAttributesForItem(at: IndexPath(item: n, section: 0))?.frame else { return .zero }
            return g.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
        }
        func column(_ n: Int, row: Int?) -> NSPoint {
            let c = all(w.contentView!).compactMap { $0 as? NSScrollView }.filter { abs($0.frame.width - 230) < 1 }.map { $0.convert($0.bounds, to: nil) }.sorted { $0.minX < $1.minX }
            guard c.indices.contains(n) else { return .zero }
            return NSPoint(x: c[n].minX + 90, y: row.map { c[n].maxY - 6 - 27 * CGFloat($0) - 13 } ?? c[n].minY + 20)
        }

        func mouse(_ t: NSEvent.EventType, _ at: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func row(_ name: String) -> NSPoint {
            guard let t = list() as? NSTableView, let n = b.pane.rowOf[Paths.join(b.pane.path, name)] else { return .zero }
            let r = t.rect(ofRow: n)
            return t.convert(NSPoint(x: r.minX + 60, y: r.midY), to: nil)
        }
        /// A move of the pointer, as the window gets it.
        func move(_ at: NSPoint) { w.sendEvent(mouse(.mouseMoved, at)) }
        /// The file whose row the bottom bar cuts through.
        func cut() -> String? {
            guard let t = list() as? NSTableView else { return nil }
            let n = t.row(at: t.convert(NSPoint(x: 420, y: 30), from: nil))
            return names().indices.contains(n) && t.convert(t.rect(ofRow: n), to: nil).minY < 28 ? p("many/" + names()[n]) : nil
        }
        var homePath: String?, kept = false
        /// The last file on Home that shows above the bottom bar.
        func lastShown() -> RowMouse.V? { all(w.contentView!).compactMap { $0 as? RowMouse.V }.filter { $0.convert($0.bounds, to: nil).maxY > 34 }.min { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY } }
        func lowest() -> String? { (list() as? NSTableView).flatMap { t in let n = t.row(at: t.convert(low, from: nil)); return names().indices.contains(n) ? names()[n] : nil } }
        var gridPath: String?
        /// The lowest tile that shows whole, and its file.
        func gridLow() -> (NSPoint, String)? {
            guard let g = list() as? NSCollectionView else { return nil }
            return g.visibleItems().compactMap { i in
                let r = i.view.convert(i.view.bounds, to: nil)
                return r.minY < 30 ? nil : g.indexPath(for: i).map { (NSPoint(x: r.midX, y: r.midY), b.pane.items[$0.item].path) }
            }.min { $0.0.y < $1.0.y }
        }
        func hover(_ name: String) { list()?.mouseMoved(with: mouse(.mouseMoved, row(name))) }
        func underlined() -> [String] { all(w.contentView!).compactMap { $0 as? NameCell }.filter(\.underlined).compactMap { $0.shown.map(Paths.name) } }
        /// The later events wait in the queue, where the list looks for them while the button is down.
        func press(_ from: NSPoint, _ to: NSPoint) {
            if from != to { NSApp.postEvent(mouse(.leftMouseDragged, to), atStart: false) }
            NSApp.postEvent(mouse(.leftMouseUp, to), atStart: false)
            w.sendEvent(mouse(.leftMouseDown, from))
        }
        /// The recently opened files on Home, from the top.
        func homeRow(_ n: Int) -> RowMouse.V? {
            let l = all(w.contentView!).compactMap { $0 as? RowMouse.V }.sorted { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY }
            return l.indices.contains(n) ? l[n] : nil
        }
        func restHome(_ n: Int) { if let v = homeRow(n) { let r = v.convert(v.bounds, to: nil); v.mouseMoved(with: mouse(.mouseMoved, NSPoint(x: r.minX + 60, y: r.midY))) } }
        /// The first favorite on Home, and the first recent item.
        var card: NSPoint { NSPoint(x: 356, y: w.frame.height - 166) }
        var recent: NSPoint { homeRow(0).map { let r = $0.convert($0.bounds, to: nil); return NSPoint(x: r.minX + 60, y: r.midY) } ?? .zero }
        /// Through the app's own queue, as real clicks come, and with the button down for a moment, as a finger does it.
        func tap(_ at: NSPoint, _ count: Int) {
            func post(_ t: NSEvent.EventType) {
                NSApp.postEvent(NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)!, atStart: false)
            }
            let start = Double(count - 1) * 0.12
            DispatchQueue.main.asyncAfter(deadline: .now() + start) { post(.leftMouseDown) }
            DispatchQueue.main.asyncAfter(deadline: .now() + start + 0.06) { post(.leftMouseUp) }
        }
        /// The button goes down at the first point, the mouse passes the others, and `let go` is up to the caller.
        func drag(_ way: [NSPoint], release: Bool = true) {
            func post(_ t: NSEvent.EventType, _ at: NSPoint, _ after: Double) { later(after) { NSApp.postEvent(mouse(t, at), atStart: false) } }
            var t = 0.05
            post(.leftMouseDown, way[0], 0)
            for (a, z) in zip(way, way.dropFirst()) {
                for n in 1...8 { let f = CGFloat(n) / 8; post(.leftMouseDragged, NSPoint(x: a.x + (z.x - a.x) * f, y: a.y + (z.y - a.y) * f), t); t += 0.02 }
            }
            if release { post(.leftMouseUp, way.last!, t + 0.05) }
        }
        /// The names in "Open with" for a file.
        func with(_ f: String) -> [String] { b.pane.selection = [p(f)]; return ContextMenu.state(b).subs["with"]?.map(\.title) ?? [] }
        /// What the window for the default app asked macOS for, and the way to answer. Nothing on this Mac is changed.
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app", isDirectory: true)
        var change: (URL, (Error?) -> Void)?
        let real = DefaultApp.change
        /// The same for standing in for Finder.
        let mac = (StandIn.installed, StandIn.viewer, StandIn.setViewer)
        var viewer: String?
        var tabsBefore = 0, home: UUID?
        func apps() -> [String] {
            let u = URL(fileURLWithPath: p("beta/one.txt")), best = NSWorkspace.shared.urlForApplication(toOpen: .plainText)
            return NSWorkspace.shared.urlsForApplications(toOpen: u).filter { $0 != best }.prefix(3).map(DefaultApp.name)
        }
        func inSheet(_ n: String) -> HandCheck.Control? { w.attachedSheet.flatMap { HandCheck.controls($0).first { $0.name == n } } }
        func sheetHas(_ n: String, on: Bool? = nil) -> Bool { inSheet(n).map { on == nil || $0.enabled == on } == true }
        func sheetTap(_ n: String) {
            guard let s = w.attachedSheet, let c = inSheet(n) else { return }
            for (t, after) in [(NSEvent.EventType.leftMouseDown, 0.05), (.leftMouseUp, 0.12)] {
                later(after) { NSApp.postEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: c.box.midX, y: c.box.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: s.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false) }
            }
        }
        /// A place on the top bar, so far from its right end.
        func bar(_ x: CGFloat) -> NSPoint { NSPoint(x: w.frame.width - x, y: w.frame.height - 22) }
        var spotHeld = NSPoint.zero, full = NSRect.zero
        /// What HandCheck last found.
        var hands: (seen: Int, wrong: [String]) = (0, []), looked = Date.distantPast
        /// Everything clickable in the window has the hand; at least `least` things must be there.
        func handy(_ least: Int, _ window: NSWindow? = nil) -> Bool {
            let now = Date()
            guard now.timeIntervalSince(began) > 0.45, now.timeIntervalSince(looked) > 0.3 else { return false }
            hands = HandCheck.look(window ?? w, list: window == nil ? list() : nil)
            looked = Date()
            return hands.seen >= least && hands.wrong.isEmpty
        }
        func click(_ name: String) { press(row(name), row(name)) }
        var boxed = false
        func box() {
            guard let t = list() as? NSTableView else { return }
            let last = t.convert(t.rect(ofRow: t.numberOfRows - 1), to: nil), first = t.convert(t.rect(ofRow: 0), to: nil)
            press(NSPoint(x: last.minX + 300, y: last.minY - 30), NSPoint(x: first.minX + 80, y: first.midY))
        }

        /// A second of silence.
        func sound() -> Data {
            func n(_ v: UInt32, _ size: Int) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0.prefix(size)) } }
            var d = Data("RIFF".utf8)
            d += n(16036, 4); d += Data("WAVEfmt ".utf8)
            for (v, size) in [(16, 4), (1, 2), (1, 2), (8000, 4), (16000, 4), (2, 2), (16, 2)] as [(UInt32, Int)] { d += n(v, size) }
            d += Data("data".utf8); d += n(16000, 4); d += Data(count: 16000)
            return d
        }
        func typing() -> Bool { (w.firstResponder as? NSTextView)?.isFieldEditor == true }
        func fieldBox() -> NSRect { ((w.firstResponder as? NSTextView)?.delegate as? NSView).map { $0.convert($0.bounds, to: nil) } ?? .zero }
        /// In the search field at the top.
        var fieldPoint: NSPoint { NSPoint(x: w.frame.width / 2 - 40, y: w.frame.height - 22) }
        func canvas() -> PictureView.Canvas? { Peek.shared.window?.contentView.map(all)?.compactMap { $0 as? PictureView.Canvas }.first }
        func peeks(_ n: String) -> Bool { Peek.shared.window?.isVisible == true && Peek.shared.page?.item.name == n }
        func codeAt() -> NSPoint? { Peek.shared.window?.contentView.map(all)?.compactMap { $0 as? NSTextView }.first?.enclosingScrollView?.contentView.bounds.origin }
        /// The picture's part of the Quick Look window has the picture's own proportions.
        func shape(_ want: CGFloat) -> Bool {
            guard Peek.shared.window?.isVisible == true, !Peek.shared.sizing, let s = canvas()?.frame.size, s.height > 0 else { return false }
            return abs(s.width / s.height / want - 1) < 0.03 // on a small screen the least width makes a tall one a little wider
        }
        var steps: [(String, () -> Void, () -> Bool)] = [
            ("the folder is listed", {}, { names() == ["alpha", "beta", "many", "one.txt", "two.txt"] && list() is NSTableView }),
            ("Return opens a folder", { pick("alpha"); key("return") }, { b.pane.path == p("alpha") && names() == ["inner", "a.txt"] }),
            ("Up goes back out and selects it", { key("cmd+up") }, { b.pane.path == root && b.pane.selection == [p("alpha")] }),
            ("Back", { key("cmd+[") }, { b.pane.path == p("alpha") }),
            ("Up again", { key("cmd+up") }, { b.pane.path == root && names().count == 5 }),
            ("the arrow keys move the selection", { pick("alpha") }, { (list() as? NSTableView)?.selectedRow == 0 }),
            ("down one", { key("down") }, { b.pane.selection == [p("beta")] }),
            ("Space opens Quick Look", { pick("one.txt"); key("space") }, { peeks("one.txt") }),
            ("the arrows go on in Quick Look", { key("down", to: Peek.shared.window) }, { peeks("two.txt") && b.pane.selection == [p("two.txt")] }),
            ("Esc closes it", { key("escape", to: Peek.shared.window) }, { !Peek.shared.visible }),
            ("F2 starts renaming", { pick("one.txt"); key("f2") }, { (w.firstResponder as? NSTextView)?.string == "one.txt" }),
            ("typing and Return rename the file", {
                (w.firstResponder as? NSTextView)?.insertText("first", replacementRange: NSRange(location: NSNotFound, length: 0))
                key("return")
            }, { names().contains("first.txt") && here("first.txt") && !here("one.txt") }),
            ("Undo gives the name back", { focus(); key("cmd+z") }, { names().contains("one.txt") && !names().contains("first.txt") }),
            ("Redo", { focus(); key("cmd+shift+z") }, { names().contains("first.txt") && here("first.txt") }),
            ("and Undo once more", { focus(); key("cmd+z") }, { names().contains("one.txt") && !here("first.txt") }),
            ("Copy and Paste", { pick("one.txt"); key("cmd+c"); b.pane.go(p("beta")); key("cmd+v") }, { names().contains("one.txt") && here("one.txt") }),
            ("back to the first folder", { b.pane.go(root) }, { names().contains("two.txt") }),
            ("Cut and Paste move the file", { pick("two.txt"); key("cmd+x"); b.pane.go(p("beta")); key("cmd+v") }, { names().contains("two.txt") && !here("two.txt") && here("beta/two.txt") }),
            ("Move to Trash", { pick("two.txt"); key("cmd+delete") }, { !names().contains("two.txt") && !here("beta/two.txt") }),
            ("Undo takes it out again", { key("cmd+z") }, { here("beta/two.txt") && b.pane.selection == [p("beta/two.txt")] }),
            ("Select All", { focus(); key("cmd+a") }, { b.pane.selection.count == 4 }),
            ("nothing went on the shelf", {}, { Settings.shared.data.shelf.isEmpty }),
            ("Add to Shelf", { pick("one.txt"); key("cmd+shift+a") }, { Settings.shared.data.shelf == [p("beta/one.txt")] }),
            ("a change by another program shows up", { fm.createFile(atPath: p("beta/new.txt"), contents: nil) }, { names().contains("new.txt") }),
            ("a double click on the top bar does what macOS is set to", { full = w.frame; tap(bar(60), 1); tap(bar(60), 2) }, { calm() && (w.frame != full) == (UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") != "None") }),
            ("another one puts the window back", { tap(bar(60), 1); tap(bar(60), 2) }, { calm() && w.frame == full }),
            ("two clicks apart don't count", { tap(bar(60), 1); later(NSEvent.doubleClickInterval + 0.2) { tap(bar(60), 1) } }, { Date().timeIntervalSince(began) > 1.4 && w.frame == full }),
            ("nor does one on a button and one beside it", { tap(NSPoint(x: 124, y: w.frame.height - 22), 1); tap(bar(60), 2) }, { calm() && w.frame == full }),
            ("a right click opens the menu", {
                pick("one.txt")
                guard let t = list() as? NSTableView, let n = b.pane.rowOf[p("beta/one.txt")] else { return }
                let r = t.convert(t.rect(ofRow: n), to: nil)
                if let e = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: r.minX + 60, y: r.midY), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { _ = t.menu(for: e) }
            }, { ContextMenu.isOpen }),
            ("no button in it has the keyboard's blue box", {}, { calm() && ContextMenu.isOpen && !ContextMenu.boxed }),
            ("and it closes", { ContextMenu.hide() }, { !ContextMenu.isOpen }),
            ("Open with offers the default app", { pick("one.txt") }, {
                let s = ContextMenu.state(b)
                let l = s.subs["with"] ?? []
                return l.first?.title.hasSuffix("(default)") == true && l.suffix(2).map(\.title) == ["Choose another app…", "Set default app…"] && l.allSatisfy { if case .submenu = $0.role { false } else { true } }
            }),
            ("a file no app claims offers the text editor if it is text", {
                try? fm.createDirectory(atPath: p("odd"), withIntermediateDirectories: true)
                // Finder's mark on its own files: a type of four spaces, which no app opens.
                for (n, d) in [("text", Data("plain words".utf8)), ("data", Data([0, 1, 2, 0]))] {
                    fm.createFile(atPath: p("odd/" + n), contents: d)
                    let mark = [UInt8](repeating: 32, count: 8) + [UInt8](repeating: 0, count: 24)
                    setxattr(p("odd/" + n), "com.apple.FinderInfo", mark, 32, 0, 0)
                }
                b.pane.go(p("odd"))
            }, {
                guard names().contains("text"), NSWorkspace.shared.urlsForApplications(toOpen: URL(fileURLWithPath: p("odd/text"))).isEmpty, let e = NSWorkspace.shared.urlForApplication(toOpen: .plainText) else { return false }
                return with("odd/text") == [DefaultApp.name(e), "", "Choose another app…"]
            }),
            ("and says so if it isn't", {}, { with("odd/data") == ["No app on this Mac opens this file", "", "Choose another app…"] }),
            ("an app picked by hand is offered again", {
                fm.createFile(atPath: p("odd/.plain"), contents: Data("x".utf8)); fm.createFile(atPath: p("odd/.other"), contents: Data("y".utf8))
                HandCheck.listen(false)
                DefaultApp.remember(calculator, for: Lister.item(p("odd/.plain"))!)
                b.pane.refresh()
            }, {
                guard let plain = Lister.item(p("odd/.plain")), let other = Lister.item(p("odd/.other")) else { return false }
                return DefaultApp.picked(for: plain) == [calculator] && DefaultApp.picked(for: other) == [calculator] && NSWorkspace.shared.urlsForApplications(toOpen: plain.url).contains(calculator) == false
            }),
            ("but not for another kind, nor once it is gone", {}, {
                let before = with("odd/data")
                Settings.shared.data.openWith = Settings.shared.data.openWith?.mapValues { _ in ["/Applications/Not there.app"] }
                return before.first == "No app on this Mac opens this file" && DefaultApp.picked(for: Lister.item(p("odd/.plain"))!).isEmpty
            }),
            ("it comes right after the default app", { DefaultApp.remember(calculator, for: Lister.item(p("beta/one.txt"))!); b.pane.go(p("beta")) }, {
                guard names().contains("one.txt") else { return false }
                let l = with("beta/one.txt")
                return l.first?.hasSuffix("(default)") == true && l.dropFirst().first == "Calculator" && l.filter { $0 == "Calculator" }.count == 1
            }),
            ("Set default app… opens its window", {
                Settings.shared.data.openWith = nil
                HandCheck.listen(true)
                DefaultApp.change = { a, _, d in change = (a, d) }
                b.pane.go(p("beta")); later(0.5) { pick("one.txt"); ContextMenu.state(b).subs["with"]?.last?.action() }
            }, { sheetHas("Cancel") && sheetHas("Set as Default", on: false) }),
            ("its buttons have the hand", {}, { w.attachedSheet.map { handy(3, $0) } == true }),
            ("another app can be picked", { sheetTap(apps().last ?? "") }, { sheetHas("Set as Default", on: true) && change == nil }),
            ("it waits for the answer to macOS", { sheetTap("Set as Default") }, { change.map { DefaultApp.name($0.0) } == apps().last && sheetHas("Set as Default", on: false) }),
            ("a no changes nothing", { change?.1(CocoaError(.userCancelled)); change = nil }, { sheetHas("Set as Default", on: true) && !sheetHas("Done") }),
            ("a yes is confirmed", { sheetTap("Set as Default"); later(0.5) { change?.1(nil) } }, { sheetHas("Done") && !sheetHas("Cancel") }),
            ("Done closes it", { sheetTap("Done") }, { b.sheet == nil && w.attachedSheet == nil }),
            ("Esc closes it too", { b.sheet = .defaultApp(Lister.item(p("beta/one.txt"))!, .plainText); later(0.8) { if let s = w.attachedSheet { key("escape", to: s) } } }, { calm() && b.sheet == nil && w.attachedSheet == nil }),
            ("the real setting is back in use", { HandCheck.listen(false); DefaultApp.change = real }, { true }),
            ("a file shown by another app is selected in a new tab", {
                try? fm.createDirectory(atPath: p("sent/Thing.app"), withIntermediateDirectories: true)
                for n in 1...3 { fm.createFile(atPath: p("sent/\(n).txt"), contents: nil) }
                tabsBefore = b.tabs.count; home = b.current
                App.shared.take([URL(fileURLWithPath: p("sent/2.txt"))])
            }, { b.tabs.count == tabsBefore + 1 && b.pane.path == p("sent") && b.pane.selection == [p("sent/2.txt")] }),
            ("a newer one uses the same tab, also from Settings and a search", {
                b.pane.search = "1"; b.showSettings = true
                later(0.4) { fm.createFile(atPath: p("sent/new.zip"), contents: nil); App.shared.take([URL(fileURLWithPath: p("sent/new.zip"))]) }
            }, { calm() && b.tabs.count == tabsBefore + 1 && !b.showSettings && !b.pane.isSearch && b.pane.selection == [p("sent/new.zip")] }),
            ("an app is shown, not entered", { App.shared.take([URL(fileURLWithPath: p("sent/Thing.app"))]) }, { b.pane.path == p("sent") && b.pane.selection == [p("sent/Thing.app")] }),
            ("a folder from another app opens, once", { for _ in 0..<2 { App.shared.take([URL(fileURLWithPath: p("sent"), isDirectory: true)]) } }, { calm() && b.pane.path == p("sent") && b.tabs.count == tabsBefore + 1 }),
            ("its tab closes", { b.close(b.tab); b.current = home! }, { b.tabs.count == tabsBefore && b.current == home }),
            ("Tern can stand in for Finder", {
                StandIn.installed = { true }; StandIn.viewer = { viewer }; StandIn.setViewer = { viewer = $0; return true }
                HandCheck.listen(true)
                b.settingsPage = .general; b.showSettings = true
                later(0.5) { if let c = HandCheck.controls(w).first(where: { $0.name == "Use Tern for “Show in Finder”" }) { press(NSPoint(x: c.box.minX + 8, y: c.box.midY), NSPoint(x: c.box.minX + 8, y: c.box.midY)) } else { print("      no switch") } }
            }, { viewer == StandIn.id && StandIn.shared.files }),
            ("and gives that back", { StandIn.shared.showFiles(false) }, { viewer == nil && !StandIn.shared.files }),
            ("the Mac's own settings are back in use", {
                (StandIn.installed, StandIn.viewer, StandIn.setViewer) = mac
                HandCheck.listen(false); b.showSettings = false
            }, { !b.showSettings }),
            ("own entries are in both menus", { b.pane.selection = [] }, {
                let blank = ContextMenu.state(b).main.map(\.title)
                b.pane.selection = [p("alpha")]
                defer { b.pane.selection = [] }
                let item = ContextMenu.state(b), both = item.main + (item.subs["more"] ?? [])
                return blank.contains("Open Terminal here") && both.contains { $0.title == "Open Terminal here" } && !blank.contains("Open in Terminal") && !both.contains { $0.title == "Open in Terminal" }
            }),
            ("Settings opens on General, the first page", { b.perform(.settings) }, { b.showSettings && b.settingsPage == .general && SettingsView.Page.allCases.prefix(2) == [.general, .look] }),
            ("and closes", { b.perform(.settings) }, { !b.showSettings }),
            ("Customize opens its settings page", { b.pane.selection = []; ContextMenu.state(b).main.last?.action() }, { b.showSettings && b.settingsPage == .menu }),
            ("About Tern opens its page in Settings", { b.showSettings = false; choose("Help", "About Tern") }, { b.showSettings && b.settingsPage == .about }),
            ("Keyboard Shortcuts opens its page", { choose("Help", "Keyboard Shortcuts") }, { b.showSettings && b.settingsPage == .keys }),
            ("Check for Updates finds a newer version", {
                b.showSettings = false
                Updates.shared.ask = { $0(Data("{\"tag_name\":\"v99.0.0\"}".utf8), HTTPURLResponse(url: Updates.latest, statusCode: 200, httpVersion: nil, headerFields: nil), nil) }
                choose("Tern", "Check for Updates…")
            }, { b.showSettings && b.settingsPage == .about && Updates.shared.state == .newer("99.0.0") }),
            ("the next start that day doesn't ask again", { asked = 0; Updates.shared.ask = { asked += 1; $0(nil, nil, URLError(.notConnectedToInternet)) }; Updates.shared.start() }, { calm() && asked == 0 && Updates.shared.found }),
            ("nor any day once it's turned off", { Settings.shared.data.autoUpdate = false; Updates.shared.start(Date() + 86_400) }, { calm() && asked == 0 }),
            ("the next day it does, and says nothing when offline", { Settings.shared.data.autoUpdate = nil; Updates.shared.start(Date() + 86_400) }, { calm() && asked == 1 && Updates.shared.state == .newer("99.0.0") }),
            ("a click does say so", { choose("Help", "Check for Updates…") }, { if case .failed = Updates.shared.state { asked == 2 } else { false } }),
            ("a newer version found at the start is offered", {
                asked = 0
                Updates.shared.accept = { asked += 1 }
                Updates.shared.ask = { $0(Data("{\"tag_name\":\"v99.0.0\"}".utf8), HTTPURLResponse(url: Updates.latest, statusCode: 200, httpVersion: nil, headerFields: nil), nil) }
                w.makeFirstResponder(nil)
                answer()
                Updates.shared.start(Date() + 86_400)
            }, { asked == 1 && Settings.shared.data.updateAsked == "99.0.0" }),
            ("but only once", { Updates.shared.start(Date() + 86_400) }, { calm() && NSApp.modalWindow == nil && asked == 1 && Updates.shared.found }),
            ("Customize is open for a built-in theme", { Settings.shared.use("glacier"); b.settingsPage = .look; b.showSettings = true }, { !Settings.shared.isChanged(["glacier"]) && settingsPage() != nil }),
            ("its colors show as codes", { settingsPage()?.documentView?.scroll(NSPoint(x: 0, y: 520)) }, { code("#E2FDFF") != nil }),
            ("a typed code changes the color at once", { fill("#Ff8a3C", over: "#E2FDFF") }, { Settings.shared.look?.side.first == "ff8a3c" }),
            ("in the theme itself", {}, { Settings.shared.data.look == "glacier" && Settings.shared.data.looks?.map(\.id) == ["glacier"] }),
            ("a short code counts on Return", { fill("0af", over: "#B9ECFF"); key("return") }, { Settings.shared.look?.side[1] == "00aaff" && code("#00AAFF") != nil }),
            ("the bottom bar has a color of its own", { if let c = Settings.shared.look?.bottomColor { fill("#FFE066", over: "#" + c.uppercased()) } }, { Settings.shared.look?.bottom == "ffe066" }),
            ("a wrong code goes back to the color", { fill("#12xyz", over: "#8BD9FB"); key("return") }, { Settings.shared.look?.side[2] == "8bd9fb" && code("#8BD9FB") != nil && code("#12xyz") == nil }),
            ("a reset works while a color is being typed", { fill("#12", over: "#8BD9FB"); reset() }, { calm() && Settings.shared.look?.side.first == "e2fdff" && Settings.shared.data.looks == nil }),
            ("changing it again", { fill("#Ff8a3C", over: "#E2FDFF") }, { Settings.shared.look?.side.first == "ff8a3c" }),
            ("with the color window open", { wells().first?.activate(true); NSColorPanel.shared.color = NSColor(hex: "3366cc") }, { calm() && Settings.shared.look?.side.first != "ff8a3c" }),
            ("a reset works too", { reset() }, { calm() && Settings.shared.data.looks == nil }),
            ("one more change", { NSColorPanel.shared.close(); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); Settings.shared.edit { $0.side[0] = "d8f8f0" } }, { calm() && code("#D8F8F0") != nil && NSApp.isActive }),
            ("clicks on Reset to Default and on Reset undo it", {
                guard let f = wells().first else { return }
                // The button is at the right end, in the row above the first colors.
                let r = f.convert(f.bounds, to: nil), card = settingsPage().map { $0.convert($0.bounds, to: nil) } ?? .zero
                tap(NSPoint(x: card.midX + 280, y: r.midY + 31), 1)
                answer()
            }, { Settings.shared.look?.side.first == "e2fdff" && Settings.shared.data.looks == nil }),
            ("choosing another theme changes neither", { Settings.shared.use("mariana") }, { calm() && Settings.shared.data.look == "mariana" && Settings.shared.data.looks == nil }),
            ("a click on Glowing icons switches the glow", {
                settingsPage()?.documentView?.scroll(NSPoint(x: 0, y: 5000))
                // The strip is below the last colors.
                later(0.4) { if let l = wells().last { let r = l.convert(l.bounds, to: nil); tap(NSPoint(x: r.midX, y: r.midY - 43), 1) } }
            }, { calm() && Settings.shared.look?.glow == false && Settings.shared.isChanged(["mariana"]) }),
            ("and a reset brings it back", { Settings.shared.data.looks = nil }, { Settings.shared.look?.glow == true }),
            ("the color window closes", { NSColorPanel.shared.close(); wells().forEach { $0.deactivate() } }, { !NSColorPanel.shared.isVisible }),
            ("the bottom bar shows its color", { b.showSettings = false; Settings.shared.edit { $0.bottom = "ffe066" } }, { barColor() == true }),
            ("and goes back with the theme", { Settings.shared.data.looks = nil }, { calm() && barColor() == false }),
            ("and the theme can go again", { w.makeFirstResponder(nil); Settings.shared.use(nil) }, { Settings.shared.look == nil && Settings.shared.data.looks == nil }),
            ("and settings close", { b.showSettings = false }, { !b.showSettings }),
            ("New Tab", { key("cmd+t") }, { b.tabs.count == 2 && b.pane.isHome }),
            ("Home shows recent files as icons", { b.perform(.icons) }, { Settings.shared.recentView == .icons && b.pane.prefs.mode != .icons && !b.can(.columns) }),
            ("as details", { b.perform(.details) }, { Settings.shared.recentView == .details }),
            ("and choosing a view shows them again", { Settings.shared.data.recentsHidden = true; b.perform(.list) }, { Settings.shared.recentView == .list && Settings.shared.data.recentsHidden != true }),
            ("Close Tab", { key("cmd+w") }, { b.tabs.count == 1 }),
            ("Split View", { b.pane.go(p("alpha")); key("cmd+\\") }, { b.tab.panes.count == 2 && b.tab.active == 1 }),
            ("sync follows into the same subfolder", { b.pane.go(p("beta")); b.tab.sync = true; b.pane.go(p("beta/inner")) }, { b.tab.panes[0].path == p("alpha/inner") }),
            ("Compare marks what differs", { b.tab.sync = false; b.tab.panes[0].go(p("alpha")); b.pane.go(p("beta")); b.tab.compare = true },
             { b.pane.marks[p("beta/b.txt")] == .onlyHere && b.pane.marks[p("beta/inner")] == nil }),
            ("closing the split", { key("cmd+\\") }, { b.tab.panes.count == 1 }),
            ("search finds files in subfolders", { b.pane.go(root); b.pane.search = "b.txt" }, { names() == ["b.txt"] && !b.pane.searching }),
            ("clearing the search brings the folder back", { b.pane.search = "" }, { names().contains("many") }),
            ("a file to drag", { fm.createFile(atPath: p("drag.txt"), contents: nil) }, { names().contains("drag.txt") }),
            ("dropped on a folder in Details, it moves there", { drop([p("drag.txt")], at: spot("beta")) }, { here("beta/drag.txt") && !here("drag.txt") && !names().contains("drag.txt") }),
            ("dropped on the empty space, it comes back", { drop([p("beta/drag.txt")], at: spot(nil)) }, { names().contains("drag.txt") && !here("beta/drag.txt") }),
            ("a folder dropped on itself stays", { drop([p("beta")], at: spot("beta")); Browser.drop([p("beta")], into: p("beta/inner")) }, { here("beta/b.txt") && !here("beta/inner/beta") }),
            ("Icons view", { b.pane.setPrefs { $0.mode = .icons } }, { list() is NSCollectionView && spot("beta") != .zero }),
            ("no text cursor over the names", {}, { let t = list().map { all($0).compactMap { $0 as? NSTextField } } ?? []; return !t.isEmpty && !t.contains(where: \.isSelectable) }),
            ("dropped on a folder in Icons, it moves there", { drop([p("drag.txt")], at: spot("beta")) }, { here("beta/drag.txt") && !here("drag.txt") }),
            ("Columns view", { b.pane.setPrefs { $0.mode = .columns }; b.pane.selection = [] }, { list() == nil && !b.pane.columns.isEmpty && column(0, row: 1) != .zero }),
            ("dropped on a column, it moves there", { drop([p("beta/drag.txt")], at: column(0, row: nil)) }, { here("drag.txt") && !here("beta/drag.txt") && names().contains("drag.txt") }),
            ("dropped where it already is, it stays", { drop([p("drag.txt")], at: column(0, row: nil)) }, { here("drag.txt") && names().filter { $0.hasPrefix("drag") }.count == 1 }),
            ("dropped on a folder in Columns, it moves there", { drop([p("drag.txt")], at: column(0, row: 1)) }, { here("beta/drag.txt") && !here("drag.txt") }),
            ("Details again", { b.pane.setPrefs { $0.mode = .details } }, { list() is NSTableView }),
            ("going to a link's original selects it", { b.pane.go(p("apps")); b.pane.visit(p("beta/b.txt")) }, { b.pane.path == p("beta") && b.pane.selection == [p("beta/b.txt")] }),
            ("in the same folder too", { b.pane.visit(p("beta/inner")) }, { b.pane.path == p("beta") && b.pane.selection == [p("beta/inner")] }),
            ("an app offers its contents", { try? fm.createDirectory(atPath: p("apps/Thing.app/Contents"), withIntermediateDirectories: true); b.pane.go(p("apps")) }, { names() == ["Thing.app"] }),
            ("and opens as a folder", { pick("Thing.app"); if b.can(.showContents) { b.perform(.showContents) } }, { b.pane.path == p("apps/Thing.app") && names() == ["Contents"] }),
            ("a plain folder doesn't offer that", { pick("Contents") }, { b.pane.selection.count == 1 && !b.can(.showContents) }),
            ("resting on an item selects it", { b.pane.go(p("beta")); b.pane.selection = []; Settings.shared.data.singleClick = true; w.orderFront(nil) }, { names().contains("b.txt") && w.isKeyWindow }),
            ("a list with the keyboard leaves the pointer over the sidebar alone", {
                w.makeFirstResponder(list())
                move(NSPoint(x: 113, y: w.frame.height - 145))
                NSCursor.pointingHand.set()
                move(NSPoint(x: 114, y: w.frame.height - 146))
                kept = w.firstResponder === list() && NSCursor.current == .pointingHand
            }, { kept }),
            ("the name is underlined and then selected", { hover("b.txt") }, { b.pane.selection == [p("beta/b.txt")] && underlined() == ["b.txt"] }),
            ("a box drawn around files opens none of them", { let had = Settings.shared.data.recents; box(); boxed = Settings.shared.data.recents == had }, { boxed && b.pane.path == p("beta") }),
            ("one click opens a folder", { click("inner") }, { b.pane.path == p("beta/inner") }),
            ("many jobs leave the window its size", {
                size = w.frame.size
                (1...20).forEach { JobCenter.shared.start("Test \($0)") { _ in [] } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { rested = JobCenter.shared.jobs.count >= 20 }
            }, { rested && w.frame.size == size }),
            ("a folder in Icons view", { b.pane.go(p("beta")); b.pane.setPrefs { $0.mode = .icons } }, { list() is NSCollectionView && names().contains("b.txt") && (list() as? NSCollectionView)?.item(at: 1) != nil }),
            ("it shows in Icons view", { if let g = list() as? NSCollectionView, let c = g.item(at: 1) { let r = g.convert(c.view.frame, to: nil); g.mouseMoved(with: mouse(.mouseMoved, NSPoint(x: r.midX, y: r.midY))) } }, { InfoTip.shared.visible }),
            ("and Settings takes it away", { b.showSettings = true }, { !InfoTip.shared.visible }),
            ("back in Details", { b.showSettings = false; b.pane.setPrefs { $0.mode = .details } }, { list() is NSTableView }),
            ("the underline can be turned off", { b.pane.go(p("beta")); Settings.shared.data.underlineNames = false }, { names().contains("b.txt") }),
            ("then resting only selects", { b.pane.selection = []; HoverPick.shared.forget(); hover("b.txt") }, { b.pane.selection == [p("beta/b.txt")] && underlined().isEmpty }),
            ("a longer wait can be set", { rests = nil; Settings.shared.data.selectDelay = 1.2; b.pane.selection = []; HoverPick.shared.forget(); hover("b.txt") }, {
                if rests == nil, !b.pane.selection.isEmpty { rests = Date().timeIntervalSince(began) }
                return rests.map { $0 > 1.1 } == true
            }),
            ("a long list shows its last row only in part", { Settings.shared.data.selectDelay = nil; b.pane.go(p("many")) }, { calm() && (list() as? NSTableView)?.numberOfRows == 20_000 && cut() != nil }),
            ("the pointer at the bottom bar selects that file", { b.pane.selection = []; move(NSPoint(x: 420, y: 30)) }, { b.pane.selection.first.map { $0 == cut() } == true && b.pane.selection.count == 1 }),
            ("and highlights the next one above", { move(NSPoint(x: 420, y: 60)) }, { b.pane.selection.first.map { b.pane.rowOf[$0] == b.pane.rowOf[cut()!]! - 1 } == true }),
            ("a long list, scrolled to its end", { Settings.shared.data.selectDelay = nil; b.pane.go(p("many")) }, { names().count == 20_000 && (list() as? NSTableView)?.numberOfRows == 20_000 && calm() }),
            ("selects the file that comes to lie under the pointer near the bottom", {
                (list() as? NSTableView)?.scrollRowToVisible(19_999)
                later(0.1) { HoverPick.shared.scrolled(b.window as! BrowserWindow, at: low) }
            }, { lowest().map { b.pane.selection == [p("many/" + $0)] && b.pane.rowOf[p("many/" + $0)]! > 19_900 } == true }),
            ("a file that went out of sight gets no card, and no crash", { let i = b.pane.items[0], l = list()!; InfoTip.shared.over(i, NSRect(x: 0, y: -900, width: 50, height: 20), l) }, { Date().timeIntervalSince(began) > 1.2 && !InfoTip.shared.visible }),
            ("in Icons too", { b.pane.selection = []; b.pane.setPrefs { $0.mode = .icons }; later(0.8) { (list() as? NSCollectionView)?.scroll(NSPoint(x: 0, y: 9_999)); later(0.3) { if let g = gridLow() { gridPath = g.1; HoverPick.shared.scrolled(b.window as! BrowserWindow, at: g.0) } } } }, { b.pane.selection.count == 1 && b.pane.selection.first == gridPath && b.pane.rowOf[gridPath!]! > 100 }),
            ("and in Details again", { b.pane.setPrefs { $0.mode = .details }; b.pane.selection = [] }, { list() is NSTableView }),
            ("Home knows its files and places", {
                Settings.shared.data.underlineNames = nil
                Settings.shared.data.recentsHidden = nil
                Settings.shared.data.recents = [p("beta/b.txt"), p("beta/one.txt")]
                Settings.shared.data.favorites = [root]
                b.pane.go(Pane.homePath)
            }, { b.pane.homeItems.map(\.name) == ["b.txt", "one.txt"] && b.pane.homePlaces.contains(root) && homeRow(0) != nil }),
            ("resting on a recent file selects it", { restHome(0) }, { b.pane.selection == [p("beta/b.txt")] && b.pane.selectedPaths == [p("beta/b.txt")] }),
            ("and says what it is, under the row", {}, { InfoTip.shared.visible && InfoTip.shared.path == p("beta/b.txt") }),
            ("Home with more files than fit", { Settings.shared.data.recents = (0..<12).map { p("many/file \($0).txt") } }, { b.pane.homeItems.count == 12 && calm() }),
            ("the pointer at the bottom bar selects there too", { b.pane.selection = []; let v = lastShown(); homePath = v?.row?.tip()?.path; if let v { let r = v.convert(v.bounds, to: nil); move(NSPoint(x: r.minX + 60, y: max(r.minY, 28) + 3)) } }, { homePath != nil && b.pane.selection == [homePath!] }),
            ("the shorter list again", { Settings.shared.data.recents = [p("beta/b.txt"), p("beta/one.txt")] }, { b.pane.homeItems.count == 2 && calm() }),
            ("scrolling Home does the same", { b.pane.selection = []; HoverPick.shared.scrolled(b.window as! BrowserWindow, at: recent) }, { b.pane.selection == [p("beta/b.txt")] }),
            ("Space shows it in Quick Look", { w.makeFirstResponder(nil); key("space") }, { peeks("b.txt") && !InfoTip.shared.visible }),
            ("the arrows go on there too", { key("down", to: Peek.shared.window) }, { peeks("one.txt") && b.pane.selection == [p("beta/one.txt")] }),
            ("and Esc closes it", { key("escape", to: Peek.shared.window) }, { !Peek.shared.visible && w.isKeyWindow }),
            ("a favorite can be opened but not deleted from Home", { b.pane.selection = [root] }, { b.can(.open) && !b.can(.trash) && !b.can(.cut) && !b.can(.rename) }),
            ("Return opens it", { w.makeFirstResponder(nil); key("return") }, { b.pane.path == root }),
            ("two clicks again", { Settings.shared.data.singleClick = false; b.pane.go(root) }, { names().contains("many") }),
            ("Home with double clicks", { Settings.shared.data.recents = [p("beta")]; b.pane.go(Pane.homePath) }, { b.pane.homeItems.count == 1 && homeRow(0) != nil }),
            ("one click on a favorite only selects it", { tap(card, 1) }, { b.pane.isHome && b.pane.selection == [root] }),
            ("one click on a recent item too", { tap(recent, 1) }, { b.pane.isHome && b.pane.selection == [p("beta")] }),
            ("a click beside them selects nothing", { tap(NSPoint(x: 700, y: w.frame.height - 100), 1) }, { b.pane.isHome && b.pane.selection.isEmpty }),
            ("two clicks open the recent item", { tap(recent, 1); tap(recent, 2) }, { b.pane.path == p("beta") }),
            ("Home once more", { b.pane.go(Pane.homePath) }, { b.pane.isHome && homeRow(0) != nil }),
            ("two clicks open the favorite", { tap(card, 1); tap(card, 2) }, { b.pane.path == root }),
            ("Home with single click", { Settings.shared.data.singleClick = true; b.pane.go(Pane.homePath) }, { b.pane.isHome && homeRow(0) != nil }),
            ("one click opens the favorite", { tap(card, 1) }, { b.pane.path == root }),
            ("double clicks for the rest", { Settings.shared.data.singleClick = false }, { names().contains("many") }),
            ("a folder of pictures", { b.pane.go(p("alpha/inner")) }, { names().count == 5 }),
            ("Quick Look takes the shape of a wide picture", { pick("1 wide.png"); key("space") }, { shape(3000.0 / 2000) && canvas() != nil }),
            ("and of a tall one", { key("down", to: Peek.shared.window) }, { shape(2000.0 / 3000) }),
            ("a double click shows its own size", { canvas()?.toggleZoom(at: .zero) }, { canvas().map { $0.isZoomed && abs($0.magnification - 1) < 0.01 } == true }),
            ("another brings it back", { canvas()?.toggleZoom(at: .zero) }, { canvas().map { !$0.isZoomed && abs($0.magnification - $0.fit) < 0.01 } == true }),
            ("an icon gets a small window", { key("down", to: Peek.shared.window) }, { !Peek.shared.sizing && Peek.shared.window?.frame.width == 480 && canvas()?.magnification == 8 }),
            ("a damaged picture says so", { key("down", to: Peek.shared.window) }, { if case .note = Peek.shared.page?.content { return true } else { return false } }),
            ("it can fill the screen", { Peek.shared.toggleFull() }, { !Peek.shared.sizing && Peek.shared.window?.frame == Peek.shared.window?.screen?.visibleFrame }),
            ("and stays so for the next file", { key("up", to: Peek.shared.window) }, { canvas() != nil && Peek.shared.window?.frame == Peek.shared.window?.screen?.visibleFrame }),
            ("and goes back around the file", { Peek.shared.toggleFull() }, { !Peek.shared.sizing && Peek.shared.window?.frame.width == 480 }),
            ("code starts at its first letter", { b.pane.go(p("alpha/inner")); pick("5 code.swift"); Peek.shared.follow(b) }, { !Peek.shared.sizing && codeAt().map { $0.x == 0 && $0.y == 0 } == true && Date().timeIntervalSince(began) > 0.5 }),
            ("closing it lets the picture go", { key("escape", to: Peek.shared.window) }, { !Peek.shared.visible && Peek.shared.page == nil && Peek.shared.window?.isVisible == false }),
            ("Refresh dims the list though nothing changed", { b.pane.selection = [p("alpha/inner/1 wide.png")]; b.perform(.refresh); dimmed = b.pane.refreshing }, { dimmed && !b.pane.refreshing && b.pane.selection == [p("alpha/inner/1 wide.png")] && names().count == 5 }),
            ("and Home", { b.pane.go(Pane.homePath); b.perform(.refresh); dimmed = b.pane.refreshing }, { dimmed && !b.pane.refreshing }),
            ("the search field on Home takes the focus", { b.pane.go(Pane.homePath); b.perform(.find) }, { b.pane.showsHome && typing() }),
            ("a click on its icon keeps it", { tap(NSPoint(x: fieldBox().minX - 12, y: fieldBox().midY), 1) }, { Date().timeIntervalSince(began) > 0.3 && typing() }),
            ("a click beside the cards on Home ends it", { tap(NSPoint(x: 700, y: w.frame.height - 100), 1) }, { !typing() && b.pane.showsHome }),
            ("the address field too", { b.perform(.address) }, { typing() }),
            ("a click there ends it as well", { tap(NSPoint(x: 700, y: w.frame.height - 100), 1) }, { !typing() && b.pane.showsHome }),
            ("a click on a card while searching works at once", { Settings.shared.data.favorites = [root]; b.perform(.find) }, { typing() }),
            ("and selects it", { b.pane.selection = []; tap(card, 1) }, { !typing() && b.pane.selection == [root] }),
            ("from the search field straight to the address", { b.perform(.find) }, { typing() }),
            ("which takes the typing", { let f = fieldBox(); tap(NSPoint(x: f.midX, y: w.frame.height - 58), 1) }, { typing() && fieldBox().midY < w.frame.height - 44 }),
            ("and gives it back", { tap(fieldPoint, 1) }, { Date().timeIntervalSince(began) > 0.3 && typing() && fieldBox().midY > w.frame.height - 44 }),
            ("Columns with the search field", { b.pane.go(root); b.pane.setPrefs { $0.mode = .columns }; b.perform(.find) }, { typing() && !b.pane.columns.isEmpty && column(0, row: nil) != .zero && calm() }),
            ("a click in a column ends it", { tap(column(0, row: nil), 1) }, { !typing() }),
            ("Details with the search field", { b.pane.setPrefs { $0.mode = .details }; b.perform(.find) }, { typing() && list() is NSTableView }),
            ("a click in the list ends it, as ever", { click("one.txt") }, { !typing() }),
            ("the window goes by its folder", { b.pane.go(p("beta")) }, { w.title == "beta" }),
            ("the Dock menu lists the favorites", { Settings.shared.data.favorites = [p("alpha"), root] }, {
                let m = MenuTarget.dock().items
                return m.map(\.title) == ["Favorites", "alpha", Paths.name(root)] && m.first?.action == nil && m.allSatisfy { $0.action == nil || $0.target != nil }
            }),
            ("one from there opens in a new tab", { MenuTarget.dock().performActionForItem(at: 1) }, { b.tabs.count == 2 && b.pane.path == p("alpha") && w.title == "alpha" }),
            ("or goes to the tab that has it", { b.current = b.tabs[0].id; MenuTarget.dock().performActionForItem(at: 1) }, { calm() && b.tabs.count == 2 && b.pane.path == p("alpha") }),
            ("the tab in front is remembered", {}, { Settings.shared.data.lastTabs == [[p("beta")], [p("alpha")]] && Settings.shared.data.lastTab == 1 && Browser(tabs: Settings.shared.data.lastTabs, at: 1).pane.path == p("alpha") }),
            ("closing the tab names the window again", { b.close(b.tab) }, { b.tabs.count == 1 && w.title == "beta" }),
            ("back in the first folder", { b.pane.go(root); fm.createFile(atPath: p("pinned.txt"), contents: nil) }, { names().contains("pinned.txt") }),
            ("a folder's menu takes it off the favorites", { Settings.shared.data.favorites = [p("alpha"), root]; pick("alpha"); menuPick("Remove from Favorites") }, { Settings.shared.data.favorites == [root] }),
            ("and puts it back", { menuPick("Add to Favorites") }, { Settings.shared.data.favorites == [root, p("alpha")] }),
            ("files have no such entry", { pick("one.txt") }, { !ContextMenu.state(b).main.contains { $0.title.contains("Favorites") } }),
            ("the empty space stands for the folder on show", { b.pane.go(p("beta")); b.pane.selection = []; menuPick("Add to Favorites") }, { Settings.shared.data.favorites == [root, p("alpha"), p("beta")] }),
            ("the first folder, all at rest", { b.pane.go(root) }, { calm() && names().contains("pinned.txt") }),
            // A real click, as the one after the shortcut in press() gets lost.
            ("a click in the list", { tap(row("one.txt"), 1) }, { calm() && b.pane.selection == [p("one.txt")] }),
            ("a click in the sidebar still opens one", { tap(tile(1), 1) }, { b.pane.path == p("alpha") }),
            ("a favorite held over another place isn't moved yet", { b.pane.go(root); drag([tile(2), tile(0)], release: false) }, { calm() && Settings.shared.data.favorites == [root, p("alpha"), p("beta")] }),
            ("let go, it stays there, and nothing opens", { NSApp.postEvent(mouse(.leftMouseUp, tile(0)), atStart: false) }, { calm() && Settings.shared.data.favorites == [p("beta"), root, p("alpha")] && b.pane.path == root }),
            ("the Dock menu follows", {}, { MenuTarget.dock().items.map(\.title) == ["Favorites", "beta", Paths.name(root), "alpha"] }),
            ("let go away from the favorites, it returns", { drag([tile(0), tile(1), NSPoint(x: 600, y: 300)]) }, { calm() && Settings.shared.data.favorites == [p("beta"), root, p("alpha")] && here("beta") }),
            ("Esc gives up", { drag([tile(0), tile(2)], release: false); later(0.4) { NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!, atStart: false) }; later(0.6) { NSApp.postEvent(mouse(.leftMouseUp, tile(2)), atStart: false) } }, { Date().timeIntervalSince(began) > 1.2 && Settings.shared.data.favorites == [p("beta"), root, p("alpha")] }),
            ("on Home they are dragged too", { b.pane.go(Pane.homePath); later(0.5) { drag([card, NSPoint(x: card.x + 220, y: card.y)]) } }, { Settings.shared.data.favorites == [root, p("beta"), p("alpha")] && b.pane.isHome }),
            ("and a click there still opens one", { tap(card, 1) }, { b.pane.path == root || b.pane.selection == [root] }),
            ("as many as before, in another order", { b.pane.go(root); Settings.shared.data.favorites = [p("alpha"), root, p("beta")] }, { calm() }),
            ("the favorites come to rest", {}, { calm() }),
            ("a file dropped on one still goes into the folder", { drop([p("pinned.txt")], at: tile(2)) }, { here("beta/pinned.txt") && Settings.shared.data.favorites.count == 3 }),
            ("a folder dropped on the heading is added", { Settings.shared.data.favorites = [root]; drop([p("beta")], at: NSPoint(x: tile(0).x, y: tile(0).y + 41)) }, { Settings.shared.data.favorites == [root, p("beta")] && here("beta") }),
            ("a favorite takes a name, an icon and a color", { Settings.shared.setFavoriteLook(FavoriteLook(name: "Work", symbol: "briefcase", color: "4a86d8"), for: p("beta")) }, {
                MenuTarget.dock().items.map(\.title) == ["Favorites", Paths.name(root), "Work"] && FavoriteTile.symbol(p("beta")) == "briefcase" && Hue.hex(FavoriteTile.tint(p("beta"), in: .side)) == "4a86d8" && here("beta") && !here("Work")
            }),
            ("they can be read back from the settings file", {}, { (try? JSONDecoder().decode(SettingsData.self, from: JSONEncoder().encode(Settings.shared.data))) == Settings.shared.data }),
            ("every icon on offer exists", {}, { FavoriteLook.symbols.allSatisfy { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } }),
            ("its window opens", { b.sheet = .favorite(p("beta")) }, { w.attachedSheet.map { s in all(s.contentView!).contains { ($0 as? NSTextField)?.stringValue == "Work" } } == true }),
            ("a new name is typed and saved with Return", {
                guard let s = w.attachedSheet, let f = all(s.contentView!).compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue == "Work" }) else { return }
                s.makeFirstResponder(f)
                (s.firstResponder as? NSTextView)?.insertText("Bills", replacementRange: NSRange(location: 0, length: 4))
                later(0.4) { key("return", to: s) }
            }, { b.sheet == nil && w.attachedSheet == nil && Settings.shared.data.favoriteLooks?[p("beta")] == FavoriteLook(name: "Bills", symbol: "briefcase", color: "4a86d8") }),
            ("editing the layout leaves the sections as they are", { b.editing = true; HandCheck.listen(true) }, { calm() && section(.tabs).y > 0 && section(.home).y - section(.computer).y > 150 }),
            ("a click on a favorite does nothing then", { tap(tile(0), 1) }, { calm() && b.pane.path == root }),
            ("a section held over another place isn't moved yet", { let to = beside(.home, 4); drag([section(.computer), to], release: false); later(0.6) { spotHeld = to } }, { calm() && Settings.shared.data.sections == SideSection.allCases }),
            ("let go, it stays there", { NSApp.postEvent(mouse(.leftMouseUp, spotHeld), atStart: false) }, { calm() && Settings.shared.data.sections == [.computer, .home, .favorites, .network, .tabs] }),
            ("held by a favorite, the whole section moves", { let f = beside(.favorites, -45); drag([f, NSPoint(x: f.x, y: f.y + section(.computer).y - section(.favorites).y + 4)]) }, { calm() && Settings.shared.data.sections == [.favorites, .computer, .home, .network, .tabs] && Settings.shared.data.favorites.count == 2 }),
            ("dragged to the bottom, it goes last", { drag([section(.favorites), NSPoint(x: 90, y: 70)]) }, { calm() && Settings.shared.data.sections == [.computer, .home, .network, .tabs, .favorites] }),
            ("let go away from the sections, it returns", { drag([section(.home), section(.computer), NSPoint(x: 600, y: 300)]) }, { calm() && Settings.shared.data.sections == [.computer, .home, .network, .tabs, .favorites] }),
            ("a short window", { full = w.frame; var f = w.frame; f.size.height = 460; f.origin.y = full.maxY - 460; w.setFrame(f, display: true) }, { calm() && scrolled() == 0 && (sideList()?.documentView?.frame.height ?? 0) > (sideList()?.contentView.bounds.height ?? 0) + 20 }),
            ("held at its lower edge, the sections scroll along", { drag([section(.computer), NSPoint(x: 90, y: 62)], release: false) }, { Date().timeIntervalSince(began) > 1.8 && scrolled() > 20 && Settings.shared.data.sections.first == .computer }),
            ("and it goes last", { NSApp.postEvent(mouse(.leftMouseUp, NSPoint(x: 90, y: 62)), atStart: false) }, { calm() && Settings.shared.data.sections == [.home, .network, .tabs, .favorites, .computer] }),
            ("a tall window again", { Settings.shared.data.sections = [.computer, .home, .network, .tabs, .favorites]; w.setFrame(full, display: true) }, { calm() }),
            ("the eye hides a section", { tap(NSPoint(x: 188, y: section(.network).y), 1) }, { calm() && Settings.shared.data.hiddenSections == [.network] && Settings.shared.data.sections.count == 5 }),
            ("done editing", { b.editing = false; HandCheck.listen(false) }, { calm() }),
            ("Reset layout leaves the favorites alone", { Settings.shared.data.hiddenSections = [.network]; Settings.shared.data.tools.reverse(); Settings.shared.resetLayout() }, {
                Settings.shared.data.favorites == [root, p("beta")] && Settings.shared.favoriteName(p("beta")) == "Bills" && Settings.shared.data.hiddenSections.isEmpty && Settings.shared.data.tools == ToolItem.allCases
            }),
            ("taking it off forgets its name", { Settings.shared.favorite([p("beta")], false) }, { Settings.shared.data.favorites == [root] && Settings.shared.data.favoriteLooks == nil }),
            ("no favorites, no Dock list", { Settings.shared.data.favorites = [] }, { MenuTarget.dock().items.isEmpty }),
            ("the command palette opens over a folder", { b.pane.go(root); b.pane.setPrefs { $0.mode = .details }; Settings.shared.data.usedCommands = nil; later(0.4) { pick("one.txt"); key("cmd+shift+p") } }, {
                Palette.panel?.isVisible == true && (Palette.panel?.firstResponder as? NSTextView) != nil && Palette.state?.sections.map(\.title) == ["For one.txt", "Your own", "All commands"] }),
            ("the hand over the palette's commands", {}, { handy(6, Palette.panel) }),
            ("the palette leaves out what can't be done", {}, { let l = Palette.state?.flat.map(\.id) ?? []; return l.contains("copy") && !l.contains("compare") && !l.contains("palette") && Set(l).count == l.count }),
            ("typing finds a command", { for c in ["s", "p"] { key(c, to: Palette.panel) } }, { Palette.state?.text == "sp" && Palette.state?.current?.id == "split" }),
            ("Return runs it", { key("return", to: Palette.panel) }, { Palette.panel == nil && b.tab.panes.count == 2 && Settings.shared.data.usedCommands == ["split"] }),
            ("it comes first the next time, with a check mark", { key("cmd+shift+p") }, { Palette.state?.current.map { $0.id == "split" && $0.on == true } == true && Palette.state?.sections.first?.title == "Used recently" }),
            ("Compare Panes is there now", { for c in ["c", "o", "m"] { key(c, to: Palette.panel) } }, { Palette.state?.flat.contains { $0.id == "compare" } == true }),
            ("a word nothing fits", { Palette.state?.text = "qqq" }, { Palette.state?.flat.isEmpty == true }),
            ("Return does nothing then", { key("return", to: Palette.panel) }, { Palette.panel != nil }),
            ("the arrows move the mark and go round", { Palette.state?.text = ""; key("down", to: Palette.panel); key("down", to: Palette.panel); key("up", to: Palette.panel); key("up", to: Palette.panel); key("up", to: Palette.panel) }, { Palette.state.map { $0.index == $0.flat.count - 1 } == true }),
            ("Esc closes the palette", { key("escape", to: Palette.panel) }, { Palette.panel == nil && b.tab.panes.count == 2 }),
            ("a click on a command runs it", { key("cmd+shift+p"); later(0.5) {
                guard let q = Palette.panel, let c = HandCheck.controls(q).first(where: { $0.name.hasPrefix("Split View") }) else { return }
                for (t, after) in [(NSEvent.EventType.leftMouseDown, 0.05), (.leftMouseUp, 0.12)] {
                    later(after) { NSApp.postEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: c.box.midX, y: c.box.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: q.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false) }
                }
            } }, { Palette.panel == nil && b.tab.panes.count == 1 }),
            ("a click beside it only closes it", { pick("one.txt"); key("cmd+shift+p"); later(0.3) { tap(row("two.txt"), 1) } }, { Date().timeIntervalSince(began) > 0.7 && Palette.panel == nil && b.pane.selection == [p("one.txt")] }),
            ("on Home it offers what works there", { b.pane.go(Pane.homePath); later(0.4) { b.pane.selection = []; key("cmd+shift+p") } }, { Palette.state.map { s in !s.flat.contains { $0.id == "newFolder" } && s.flat.contains { $0.id == "settings" } } == true }),
            ("the shortcut closes it again", { if let q = Palette.panel { _ = q.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: q.windowNumber, context: nil, characters: "P", charactersIgnoringModifiers: "P", isARepeat: false, keyCode: 35)!) } }, { Palette.panel == nil }),
            ("Photos view where there are none says so", { b.pane.go(root); later(0.5) { b.pane.selection = [p("one.txt")]; b.pane.setPrefs { $0.mode = .photos } } }, { b.pane.path == root && names().isEmpty && b.pane.leftOut.files >= 1 && b.pane.leftOut.folders >= 2 && HandCheck.controls(w).contains { $0.name.hasPrefix("Show All Items") } }),
            ("Select All there takes nothing unseen", { b.perform(.selectAll) }, { calm() && b.pane.selection.isEmpty }),
            ("a click on Show All Items brings all back", {
                guard let c = HandCheck.controls(w).first(where: { $0.name.hasPrefix("Show All Items") }) else { return }
                tap(NSPoint(x: c.box.midX, y: c.box.midY), 1)
            }, { b.pane.prefs.mode == .details && names().contains("one.txt") && b.pane.leftOut.count == 0 }),
            ("among photos, Select All takes only the photos", { b.pane.go(p("alpha/inner")); later(0.5) { b.pane.setPrefs { $0.mode = .photos }; b.perform(.selectAll) } }, { b.pane.selection.count == 4 && !b.pane.selection.contains(p("alpha/inner/5 code.swift")) && b.pane.leftOut.files == 1 }),
            ("and Details again", { b.pane.leavePhotos() }, { b.pane.prefs.mode == .details && names().count == 5 }),
            ("20,000 files open", { b.pane.go(p("many")) }, { names().count == 20_000 }),
            ("a letter goes to the first file with it", { b.pane.setPrefs { $0.mode = .details }; b.pane.selection = []; focus(); key("f") }, { b.pane.selection == [p("many/" + names()[0])] }),
            ("the same letter goes on at once, every time", { for _ in 1...60 { key("f") } }, { b.pane.selection == [p("many/" + names()[60])] && (list() as? NSTableView).map { $0.selectedRow == 60 && $0.rows(in: $0.visibleRect).contains(60) } == true }),
            ("as icons too", { b.pane.setPrefs { $0.mode = .icons }; later(0.5) { focus(); key("f"); key("f") } }, { b.pane.selection == [p("many/" + names()[62])] && (list() as? NSCollectionView)?.selectionIndexPaths.first?.item == 62 }),
        ]
        for m in ViewMode.allCases where m != .details {
            steps.append(("\(m.rawValue) view of 20,000 files", { b.pane.setPrefs { $0.mode = m } }, { b.pane.prefs.mode == m && names().count == 20_000 }))
        }
        steps.append(("a folder removed by another program gives a message", {
            b.pane.go(p("alpha"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { try? fm.removeItem(atPath: p("alpha")) }
        }, { b.pane.error != nil }))

        if pointerOnly { steps = [] }
        // Last, as the list for VoiceOver slows the window a little.
        let hand: [(String, () -> Void, () -> Bool)] = [
            ("the hand: a folder", {
                HandCheck.listen(true)
                for d in ["hand/sub", "locked"] { try? fm.createDirectory(atPath: p(d), withIntermediateDirectories: true) }
                for n in 1...3 { fm.createFile(atPath: p("hand/\(n).txt"), contents: Data("text".utf8)) }
                try? sound().write(to: URL(fileURLWithPath: p("hand/4 sound.wav")))
                asked = 0
                let s = Settings.shared
                s.data.singleClick = true; s.data.showSidebar = true; s.data.showDetails = true; s.data.recentsHidden = nil
                s.data.favorites = [root, p("hand")]; s.data.recents = [p("hand/1.txt"), p("hand/2.txt")]
                w.setContentSize(NSSize(width: 1180, height: 740))
                b.pane.go(p("hand"))
                later(0.2) { b.pane.selection = [p("hand/1.txt")] }
            }, { handy(25) }),
            ("the hand: a folder in Icons view", { b.pane.setPrefs { $0.mode = .icons } }, { handy(25) }),
            ("the hand: Columns", { b.pane.setPrefs { $0.mode = .columns } }, { handy(20) }),
            ("the hand: Photos", { b.pane.setPrefs { $0.mode = .photos } }, { handy(20) }),
            ("the hand: List", { b.pane.setPrefs { $0.mode = .list } }, { handy(20) }),
            ("the hand: searching", { b.pane.setPrefs { $0.mode = .details }; b.pane.search = "txt" }, { handy(20) }),
            ("the hand: the shelf and more tabs", { b.pane.search = ""; b.addToShelf([p("hand/1.txt"), p("hand/2.txt")]); b.addTab([p("hand")]) }, { handy(25) }),
            ("the hand: jobs", { (1...2).forEach { JobCenter.shared.start("Hand \($0)") { _ in Thread.sleep(forTimeInterval: 1.6); return [] } } }, { handy(25) }),
            ("the hand: editing the layout", { Settings.shared.data.shelf = []; b.close(b.tab); b.editing = true }, { handy(30) }),
            ("the hand: two folders side by side", { b.editing = false; b.toggleSplit(); b.tab.compare = true }, { handy(25) }),
            ("the hand: a folder that can't be opened", { b.toggleSplit(); try? fm.setAttributes([.posixPermissions: 0], ofItemAtPath: p("locked")); b.pane.go(p("locked")) }, { b.pane.error != nil && handy(15) }),
            ("the hand: Home", { b.pane.go(Pane.homePath) }, { handy(20) }),
        ]
        steps += hand
        for v in ViewMode.forRecents { steps.append(("the hand: Home, recent files as \(v.rawValue)", { Settings.shared.recentView = v }, { handy(20) })) }
        for g in SettingsView.Page.allCases { steps.append(("the hand: Settings, \(g.rawValue)", { b.showSettings = true; b.settingsPage = g }, { handy(g == .about ? 12 : 20) })) }
        for (n, s) in [("Properties", { Sheet.properties([Lister.item(p("hand/1.txt"))!]) }), ("Batch Rename", { .batchRename([Lister.item(p("hand/1.txt"))!, Lister.item(p("hand/2.txt"))!]) }), ("connecting", { .connect }), ("a favorite's look", { .favorite(p("hand")) }), ("the default app", { .defaultApp(Lister.item(p("hand/1.txt"))!, .plainText) })] as [(String, () -> Sheet)] {
            steps.append(("the hand: \(n)", { b.showSettings = false; b.sheet = s() }, { w.attachedSheet.map { handy(1, $0) } == true }))
            steps.append(("\(n) closes", { b.sheet = nil }, { w.attachedSheet == nil }))
        }
        let rest: [(String, () -> Void, () -> Bool)] = [
            ("the hand: a question", {
                hands = (0, [])
                later(0.9) { if let d = NSApp.modalWindow { began = .distantPast; looked = .distantPast; asked = handy(2, d) ? 1 : 0 }; NSApp.stopModal(withCode: .init(1)) }
                _ = Dialog.run("A question", "With a box to tick.", buttons: ["Yes", "No"], check: "Don't ask again")
            }, { asked == 1 }),
            ("the hand: Quick Look", { b.pane.go(p("hand")); later(0.4) { pick("1.txt"); Peek.shared.toggle(b) } }, { peeks("1.txt") && Peek.shared.window.map { handy(3, $0) } == true }),
            ("the hand: Quick Look with sound", { Peek.shared.show(Lister.item(p("hand/4 sound.wav"))!) }, { peeks("4 sound.wav") && Peek.shared.window.map { handy(4, $0) } == true }),
            ("Quick Look closes", { Peek.shared.close(); HandCheck.listen(false); try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p("locked")) }, { !Peek.shared.visible }),
        ]
        steps += rest

        func next() {
            guard !steps.isEmpty else {
                for made in [root, bin] { try? fm.removeItem(atPath: made) }
                print("\(passed) passed, \(failed) failed")
                exit(failed == 0 ? 0 : 1)
            }
            let (name, act, ok) = steps.removeFirst(), start = CFAbsoluteTimeGetCurrent()
            began = Date()
            act()
            func look() {
                let t = CFAbsoluteTimeGetCurrent() - start
                if ok() {
                    passed += 1
                    print("ok    \(name)" + (name.contains("20,000") ? String(format: "  (%.2f s)", t) : name.hasPrefix("the hand") ? "  (\(hands.seen) controls)" : ""))
                } else if t > 3 {
                    failed += 1
                    print("FAIL  \(name)  at \(Paths.name(b.pane.path)): \(names().prefix(6)), selected \(b.pane.selection.map(Paths.name)), focus \(w.firstResponder.map { String(describing: type(of: $0)) } ?? "none") \(b.message ?? "")\(NSApp.isActive ? "" : " (another app was in front)")")
                    if name.hasPrefix("the hand") { print("      \(hands.seen) controls; " + (hands.wrong.isEmpty ? "too few" : hands.wrong.joined(separator: "\n      "))) }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: look)
                    return
                }
                DispatchQueue.main.async(execute: next)
            }
            DispatchQueue.main.async(execute: look)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: next)
    }
}
