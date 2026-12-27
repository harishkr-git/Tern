import AppKit

/// Uses the real window the way a person does, with keys and clicks: `Tern --window-test <empty folder>`.
/// It has its own clipboard and Trash, so the person's stay as they are.
enum WindowTest {
    static func start(in base: String) {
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
        Ops.testTrash = bin
        Browser.board = NSPasteboard(name: .init(Paths.name(root)))
        Settings.shared.data.shelf = []
        App.shared.rebuildMenu()
        let b = App.shared.openWindow(tabs: [[root]]), w = b.window!
        var passed = 0, failed = 0, size = NSSize.zero
        var rested = false, dimmed = false, began = Date()

        func key(_ s: String, to window: NSWindow? = nil) {
            let k = Shortcut(s)!
            let special: [String: (UInt16, String)] = ["return": (36, "\r"), "space": (49, " "), "escape": (53, "\u{1b}"), "delete": (51, "\u{8}"),
                                                       "f2": (120, "\u{F705}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}")]
            let (code, chars) = special[k.key] ?? (UInt16(["c": 8, "v": 9, "x": 7, "z": 6, "a": 0, "t": 17, "w": 13, "\\": 42, "[": 33][k.key] ?? 0), k.key)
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
        func here(_ s: String) -> Bool { Paths.exists(p(s)) }

        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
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
        func click(_ name: String) { press(row(name), row(name)) }
        var boxed = false
        func box() {
            guard let t = list() as? NSTableView else { return }
            let last = t.convert(t.rect(ofRow: t.numberOfRows - 1), to: nil), first = t.convert(t.rect(ofRow: 0), to: nil)
            press(NSPoint(x: last.minX + 300, y: last.minY - 30), NSPoint(x: first.minX + 80, y: first.midY))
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
            return abs(s.width / s.height / want - 1) < 0.01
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
            ("a right click opens the menu", {
                pick("one.txt")
                guard let t = list() as? NSTableView, let n = b.pane.rowOf[p("beta/one.txt")] else { return }
                let r = t.convert(t.rect(ofRow: n), to: nil)
                if let e = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: r.minX + 60, y: r.midY), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { _ = t.menu(for: e) }
            }, { ContextMenu.isOpen }),
            ("and it closes", { ContextMenu.hide() }, { !ContextMenu.isOpen }),
            ("Open with offers the default app", { pick("one.txt") }, {
                let s = ContextMenu.state(b)
                return s.subs["with"]?.contains { $0.title == "Always open with" } == true && s.subs["always"]?.first?.title.hasSuffix("(default)") == true
            }),
            ("own entries are in both menus", { b.pane.selection = [] }, {
                let blank = ContextMenu.state(b).main.map(\.title)
                b.pane.selection = [p("alpha")]
                defer { b.pane.selection = [] }
                let item = ContextMenu.state(b), both = item.main + (item.subs["more"] ?? [])
                return blank.contains("Open Terminal here") && both.contains { $0.title == "Open Terminal here" } && !blank.contains("Open in Terminal") && !both.contains { $0.title == "Open in Terminal" }
            }),
            ("Customize opens its settings page", { b.pane.selection = []; ContextMenu.state(b).main.last?.action() }, { b.showSettings && b.settingsPage == .menu }),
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
            ("an app offers its contents", { try? fm.createDirectory(atPath: p("apps/Thing.app/Contents"), withIntermediateDirectories: true); b.pane.go(p("apps")) }, { names() == ["Thing.app"] }),
            ("and opens as a folder", { pick("Thing.app"); if b.can(.showContents) { b.perform(.showContents) } }, { b.pane.path == p("apps/Thing.app") && names() == ["Contents"] }),
            ("a plain folder doesn't offer that", { pick("Contents") }, { b.pane.selection.count == 1 && !b.can(.showContents) }),
            ("resting on an item selects it", { b.pane.go(p("beta")); b.pane.selection = []; Settings.shared.data.singleClick = true; w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }, { names().contains("b.txt") && w.isKeyWindow }),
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
            ("Home knows its files and places", {
                Settings.shared.data.underlineNames = nil
                Settings.shared.data.recentsHidden = nil
                Settings.shared.data.recents = [p("beta/b.txt"), p("beta/one.txt")]
                Settings.shared.data.favorites = [root]
                b.pane.go(Pane.homePath)
            }, { b.pane.homeItems.map(\.name) == ["b.txt", "one.txt"] && b.pane.homePlaces.contains(root) && homeRow(0) != nil }),
            ("resting on a recent file selects it", { restHome(0) }, { b.pane.selection == [p("beta/b.txt")] && b.pane.selectedPaths == [p("beta/b.txt")] }),
            ("and says what it is, under the row", {}, { InfoTip.shared.visible && InfoTip.shared.path == p("beta/b.txt") }),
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
            ("Columns with the search field", { b.pane.go(root); b.pane.setPrefs { $0.mode = .columns }; b.perform(.find) }, { typing() && !b.pane.columns.isEmpty }),
            ("a click in a column ends it", { tap(column(0, row: nil), 1) }, { !typing() }),
            ("Details with the search field", { b.pane.setPrefs { $0.mode = .details }; b.perform(.find) }, { typing() && list() is NSTableView }),
            ("a click in the list ends it, as ever", { click("one.txt") }, { !typing() }),
            ("20,000 files open", { b.pane.go(p("many")) }, { names().count == 20_000 }),
        ]
        for m in ViewMode.allCases where m != .details {
            steps.append(("\(m.rawValue) view of 20,000 files", { b.pane.setPrefs { $0.mode = m } }, { b.pane.prefs.mode == m && names().count == 20_000 }))
        }
        steps.append(("a folder removed by another program gives a message", {
            b.pane.go(p("alpha"))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { try? fm.removeItem(atPath: p("alpha")) }
        }, { b.pane.error != nil }))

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
                    print("ok    \(name)" + (name.contains("20,000") ? String(format: "  (%.2f s)", t) : ""))
                } else if t > 3 {
                    failed += 1
                    print("FAIL  \(name)  at \(Paths.name(b.pane.path)): \(names().prefix(6)), selected \(b.pane.selection.map(Paths.name)), focus \(w.firstResponder.map { String(describing: type(of: $0)) } ?? "none") \(b.message ?? "")")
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
