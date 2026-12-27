import AppKit
import SwiftUI

/// Tests of everything that touches files, run on a scratch folder: `Tern --self-test <empty folder>`.
enum SelfTest {
    static func run(in base: String) -> Int32 {
        let root = Paths.join(base, "tern-test-\(UUID().uuidString.prefix(8))"), fm = FileManager.default
        var passed = 0, failed = 0
        func check(_ name: String, _ ok: Bool, _ note: @autoclosure () -> String = "") {
            if ok { passed += 1; print("ok    \(name)") } else { failed += 1; print("FAIL  \(name)  \(note())") }
        }
        func p(_ s: String) -> String { Paths.join(root, s) }
        func write(_ s: String, _ text: String) {
            try? fm.createDirectory(atPath: Paths.parent(p(s)), withIntermediateDirectories: true)
            fm.createFile(atPath: p(s), contents: Data(text.utf8))
        }
        func read(_ s: String) -> String? { fm.contents(atPath: p(s)).map { String(decoding: $0, as: UTF8.self) } }
        func undo(_ redo: Bool = false) { if let e = History.shared.take(redo: redo) { History.shared.run(e, redo: redo, job: Job("t")) } }
        let never: (String, Int) -> (Conflict, Bool) = { _, _ in (.cancel, false) }

        try? fm.createDirectory(atPath: p(".trash"), withIntermediateDirectories: true)
        Ops.testTrash = p(".trash")
        write("a/one.txt", "one"); write("a/sub/two.txt", "two"); write("a/file 10.txt", "x"); write("a/file 9.txt", "y"); write("a/.hidden", "h"); write("a/Émile.txt", "é")
        try? fm.createDirectory(atPath: p("b"), withIntermediateDirectories: true)
        symlink("one.txt", p("a/link"))
        chmod(p("a/one.txt"), 0o640)

        let list = (try? Lister.list(p("a"))) ?? []
        check("lists every entry", list.count == 7, "\(list.map(\.name))")
        let shown = Pane.arranged(list, ViewPrefs(), hidden: false).1.map(\.name)
        check("folders first, natural order, hidden left out", shown == ["sub", "Émile.txt", "file 9.txt", "file 10.txt", "link", "one.txt"], "\(shown)")
        check("a missing folder gives an error", (try? Lister.list(p("nope"))) == nil)

        var j = Job("copy")
        Ops.transfer([p("a")], into: p("b"), move: false, job: j, ask: never)
        check("copies a tree", read("b/a/sub/two.txt") == "two" && read("a/sub/two.txt") == "two", "\(j.failures)")
        check("keeps links as links", (try? fm.destinationOfSymbolicLink(atPath: p("b/a/link"))) == "one.txt")
        check("keeps permissions", ((try? fm.attributesOfItem(atPath: p("b/a/one.txt")))?[.posixPermissions] as? Int) == 0o640)
        undo(); check("undo takes the copy away", !Paths.exists(p("b/a")) && read("a/one.txt") == "one")
        undo(true); check("redo brings it back", read("b/a/one.txt") == "one")

        write("b/one.txt", "OLD")
        Ops.transfer([p("a/one.txt")], into: p("b"), move: false, job: Job("k")) { _, _ in (.keepBoth, false) }
        check("keep both", read("b/one.txt") == "OLD" && read("b/one 2.txt") == "one")
        Ops.transfer([p("a/one.txt")], into: p("b"), move: false, job: Job("s")) { _, _ in (.skip, false) }
        check("skip changes nothing", read("b/one.txt") == "OLD" && !Paths.exists(p("b/one 3.txt")))
        Ops.transfer([p("a/one.txt")], into: p("b"), move: false, job: Job("r")) { _, _ in (.replace, false) }
        check("replace", read("b/one.txt") == "one")
        undo(); check("undo of replace restores the old file", read("b/one.txt") == "OLD", read("b/one.txt") ?? "gone")
        Ops.transfer([p("a/file 9.txt")], into: p("b"), move: true, job: Job("m"), ask: never)
        check("moves", !Paths.exists(p("a/file 9.txt")) && read("b/file 9.txt") == "y")
        undo(); check("undo of move", read("a/file 9.txt") == "y" && !Paths.exists(p("b/file 9.txt")))
        Ops.transfer([p("a/file 9.txt")], into: p("a"), move: false, job: Job("d"), ask: never)
        check("duplicate gets a new name", read("a/file 9 2.txt") == "y")
        j = Job("in")
        Ops.transfer([p("a")], into: p("a/sub"), move: true, job: j, ask: never)
        check("a folder can't go inside itself", !j.failures.isEmpty && read("a/one.txt") == "one")
        write("n/n/inner.txt", "deep")
        Ops.transfer([p("n/n")], into: root, move: true, job: Job("nest")) { _, _ in (.replace, false) }
        check("replacing a folder with its own content keeps the content", read("n 2/inner.txt") == "deep" || read("n/inner.txt") == "deep")

        Ops.copyTree([(p("a/one.txt"), p("b/one.txt"))], job: j)
        check("the copier never overwrites", read("b/one.txt") == "OLD")

        write("r/1.txt", "1"); write("r/2.txt", "2"); write("r/3.txt", "3")
        Ops.rename([(p("r/1.txt"), "2.txt"), (p("r/2.txt"), "1.txt")], job: Job("swap"))
        check("batch rename can swap names", read("r/1.txt") == "2" && read("r/2.txt") == "1")
        undo(); check("undo of batch rename", read("r/1.txt") == "1" && read("r/2.txt") == "2")
        j = Job("clash")
        Ops.rename([(p("r/1.txt"), "3.txt")], job: j)
        check("rename refuses a taken name", !j.failures.isEmpty && read("r/3.txt") == "3" && read("r/1.txt") == "1")
        Ops.rename([(p("r/3.txt"), "THREE.txt")], job: Job("c")); Ops.rename([(p("r/THREE.txt"), "three.txt")], job: Job("c"))
        check("changing only capitals", ((try? fm.contentsOfDirectory(atPath: p("r"))) ?? []).contains("three.txt"))
        j = Job("bad"); Ops.rename([(p("r/1.txt"), "x/y")], job: j); check("rename refuses a slash", !j.failures.isEmpty)

        Ops.trash([p("r/1.txt")], job: Job("t")); check("moves to the Trash", !Paths.exists(p("r/1.txt")))
        undo(); check("undo of Trash", read("r/1.txt") == "1")
        Ops.deleteForever([p("r/2.txt")], job: Job("x")); check("deletes permanently", !Paths.exists(p("r/2.txt")))

        j = Job("zip")
        let zip = Ops.compress([p("a/one.txt"), p("a/sub"), p("a/Émile.txt")], job: j)
        check("makes a zip", zip == p("a/a.zip"), "\(zip ?? "nil") \(j.failures)")
        if let zip {
            check("lists a zip", Ops.archiveList(zip).contains { $0.hasSuffix("sub/two.txt") })
            Ops.extract(zip, into: p("b"), job: j)
            check("extracts it", ((try? Lister.list(p("b/a 2"))) ?? []).count == 3 && read("b/a 2/sub/two.txt") == "two", "\(j.failures)")
        }
        write("bad.zip", "not a zip"); j = Job("bad"); Ops.extract(p("bad.zip"), into: root, job: j)
        check("a broken archive is reported", !j.failures.isEmpty)

        var apps: [String] = []
        SearchEngine.everywhere(SearchQuery("terminal type:app"), hidden: false, stop: { false }) { apps += $0.map(\.path) }
        check("search the whole Mac", apps.contains { $0.hasSuffix("/Terminal.app") }, "\(apps.prefix(3)) (is Spotlight on?)")

        func find(_ q: String) -> [String] {
            var out: [String] = []
            SearchEngine.folder(p("a"), SearchQuery(q), hidden: false, stop: { false }) { out += $0.map(\.name) }
            return out.sorted()
        }
        check("search by word, in subfolders", find("two") == ["two.txt"])
        check("search ignores accents and case", find("EMILE") == ["Émile.txt"])
        check("search by wildcard", find("file*.txt").count == 3, "\(find("file*.txt"))")
        check("search or, not", find("one.txt | two") == ["one.txt", "two.txt"] && !find("ext:txt !file").contains("file 9.txt"))
        check("search by type and size", find("type:folder") == ["sub"] && find("ext:txt size:<2 file").count == 3, "\(find("ext:txt size:<2 file"))")
        check("search inside files", find("content:TWO") == ["two.txt"])
        check("search by date", find("two date:today") == ["two.txt"] && find("two date:<2020").isEmpty)
        check("sizes in searches", SearchQuery.bytes("1.5gb") == 1_500_000_000 && SearchQuery.bytes("x") == nil)

        let items = ["b.JPG", "a.JPG"].enumerated().map { n, s -> FileItem in write("p/\(s)", "\(n)"); return Lister.item(p("p/\(s)"))! }
        check("batch names", BatchNamer.names(items, pattern: "Trip {nn} {name}", find: "a", replace: "z", start: 9) == ["Trip 09 b.JPG", "Trip 10 z.JPG"])
        check("free names", Paths.free(p("p"), "a.JPG") == "a 2.JPG" && Paths.free(p("p"), "new.txt") == "new.txt")
        check("shortcuts read back", Shortcut("cmd+shift+n")?.stored == "cmd+shift+n" && Shortcut("cmd+shift+n")?.label == "⇧⌘N")
        let used = Cmd.allCases.compactMap { $0.standard.isEmpty ? nil : $0.standard }
        // Settings written before the menu could be changed must still be read, with nothing lost.
        var before = SettingsData(); before.accent = 3
        let old = (try? JSONEncoder().encode(before)).flatMap { try? JSONDecoder().decode(SettingsData.self, from: $0) }
        check("settings without own menu entries still load", old?.accent == 3 && old?.menuActions == nil)
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800), card = NSSize(width: 200, height: 100), at = NSPoint(x: 990, y: 400)
        let low = NSRect(x: 900, y: 10, width: 120, height: 120), high = NSRect(x: 400, y: 500, width: 120, height: 120)
        let under = NSRect(origin: InfoTip.place(card, high, at, screen), size: card), over = NSRect(origin: InfoTip.place(card, low, at, screen), size: card)
        check("the info card sits under an item, or above it at the bottom of the screen", under.maxY - InfoCard.pad < high.minY && under.midX == high.midX && over.minY + InfoCard.pad > low.maxY && screen.contains(over))
        check("the menu starts with only Open Terminal here", MenuAction.standard.map(\.name) == ["Open Terminal here"])
        let git = try? JSONDecoder().decode(MenuAction.self, from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"gitBash","name":"Git Bash here","target":"","on":true}"#.utf8))
        check("a saved Git Bash entry becomes Open Terminal here", git?.kind == .terminal && git?.renewed.name == "Open Terminal here")
        write("it's a \"dir\"/x y.txt", "x")
        let own = MenuAction(kind: .command, name: "t", target: "print -r -- \"$PWD|$1\" > out.txt; exit"), dir = p("it's a \"dir\"")
        write("run.command", own.script(in: dir, files: [Paths.join(dir, "x y.txt")]))
        let sh = Process(); sh.executableURL = URL(fileURLWithPath: "/bin/zsh"); sh.arguments = [p("run.command")]; sh.standardOutput = FileHandle.nullDevice; sh.standardError = FileHandle.nullDevice
        try? sh.run(); sh.waitUntilExit()
        let out = read("it's a \"dir\"/out.txt") ?? ""
        check("an own command runs in its folder with the files", out.contains("it's a \"dir\"|") && out.contains("x y.txt") && !fm.fileExists(atPath: p("run.command")), out)
        let space = NSSize(width: 1400, height: 800)
        func fit(_ w: CGFloat, _ h: CGFloat) -> PictureFit { PictureFit(NSSize(width: w, height: h), room: space) }
        check("a photo fills the window without bars", fit(6000, 4000).size == NSSize(width: 1200, height: 800) && fit(3000, 4000).size == NSSize(width: 600, height: 800))
        check("a small picture isn't blown up", fit(600, 400).scale == 1 && fit(600, 400).size == NSSize(width: 600, height: 400))
        check("an icon grows by whole steps", fit(16, 16).scale == 8 && fit(48, 48).scale == 2)
        check("a long screenshot is as wide as can be read", fit(1170, 9000).tall && fit(1170, 9000).size == NSSize(width: 760, height: 800) && !fit(1170, 2532).tall)
        check("JSON on one line is spread out in order", PeekLoader.indented("{\"b\":[1,2],\"a\":\"x, {y}: \\\" z\",\"empty\":{},\"last\":true}") == "{\n  \"b\": [\n    1,\n    2\n  ],\n  \"a\": \"x, {y}: \\\" z\",\n  \"empty\": {},\n  \"last\": true\n}")
        let short = PeekLoader.measure("Buy milk", wrap: true), wide = PeekLoader.measure(String(repeating: "word ", count: 60), wrap: true)
        check("a text's window follows its lines", short.size.width == 480 && short.lines == 1 && wide.size.width == 900 && PeekLoader.measure(String(repeating: "a\n", count: 90), wrap: false).size.height > 1000)
        func words(_ n: String, _ d: Data, sure: Bool = false) -> String? { FileManager.default.createFile(atPath: p(n), contents: d); return Lister.item(p(n)).flatMap { PeekLoader.text($0, sure: sure) } }
        check("text is told from other files by its content", words("t1", Data("héllo".utf8)) == "héllo" && words("t2", Data([1, 0, 2, 3])) == nil && words("t3", Data()) == "" && words("t4", Data([0xFF, 0xFE, 0x41, 0])) == "A" && words("t5", Data([0x63, 0x61, 0x66, 0xE9]), sure: true) == "café" && words("t6", Data([0x63, 0xE9])) == nil)
        check("no two commands share a shortcut", Set(used).count == used.count)

        try? fm.createDirectory(atPath: p("many"), withIntermediateDirectories: true)
        DispatchQueue.concurrentPerform(iterations: 20_000) { n in fm.createFile(atPath: p("many/file \(n).txt"), contents: Data("\(n)".utf8)) }
        var t = CFAbsoluteTimeGetCurrent()
        let many = (try? Lister.list(p("many"))) ?? []
        let sorted = Pane.arranged(many, ViewPrefs(), hidden: false).1
        print(String(format: "time  list and sort 20,000 files: %.2f s", CFAbsoluteTimeGetCurrent() - t))
        check("20,000 files in order", sorted.count == 20_000 && sorted[10].name == "file 10.txt")
        t = CFAbsoluteTimeGetCurrent()
        j = Job("many")
        Ops.transfer([p("many")], into: p("b"), move: false, job: j, ask: never)
        print(String(format: "time  copy 20,000 files: %.2f s", CFAbsoluteTimeGetCurrent() - t))
        check("20,000 files copied", ((try? Lister.list(p("b/many"))) ?? []).count == 20_000 && read("b/many/file 777.txt") == "777", "\(j.failures.prefix(2))")
        j = Job("cancel"); j.cancel()
        Ops.transfer([p("many")], into: p("r"), move: true, job: j, ask: never)
        check("a cancelled move leaves the source", ((try? Lister.list(p("many"))) ?? []).count == 20_000)

        try? fm.removeItem(atPath: root)
        print("\(passed) passed, \(failed) failed")
        return failed == 0 ? 0 : 1
    }
}

/// Draws the app icon: a tern over an open folder.
enum IconMaker {
    static func write(to dir: String) -> Int32 {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
            let px = points * scale
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return 1 }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let t = NSAffineTransform()
            t.scale(by: CGFloat(px) / 1024)
            t.concat()
            draw()
            NSGraphicsContext.restoreGraphicsState()
            guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
            let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
            do { try png.write(to: URL(fileURLWithPath: Paths.join(dir, name))) } catch { return 1 }
        }
        return 0
    }
    private static func draw() {
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
        NSGradient(starting: NSColor(hex: "2f6f86"), ending: NSColor(hex: "8fc7cf"))?.draw(in: tile, angle: 90)
        let back = NSBezierPath(roundedRect: NSRect(x: 250, y: 270, width: 524, height: 330), xRadius: 44, yRadius: 44)
        back.append(NSBezierPath(roundedRect: NSRect(x: 250, y: 500, width: 230, height: 150), xRadius: 40, yRadius: 40))
        back.windingRule = .nonZero
        NSColor(hex: "dba236").setFill(); back.fill()
        NSColor(hex: "f3c95f").setFill()
        NSBezierPath(roundedRect: NSRect(x: 250, y: 270, width: 524, height: 262), xRadius: 44, yRadius: 44).fill()
        let bird = NSBezierPath()
        bird.move(to: NSPoint(x: 250, y: 760))
        bird.curve(to: NSPoint(x: 520, y: 590), controlPoint1: NSPoint(x: 390, y: 770), controlPoint2: NSPoint(x: 470, y: 700))
        bird.curve(to: NSPoint(x: 800, y: 790), controlPoint1: NSPoint(x: 580, y: 710), controlPoint2: NSPoint(x: 670, y: 790))
        bird.curve(to: NSPoint(x: 545, y: 470), controlPoint1: NSPoint(x: 690, y: 700), controlPoint2: NSPoint(x: 620, y: 590))
        bird.curve(to: NSPoint(x: 440, y: 400), controlPoint1: NSPoint(x: 520, y: 430), controlPoint2: NSPoint(x: 480, y: 410))
        bird.curve(to: NSPoint(x: 465, y: 545), controlPoint1: NSPoint(x: 470, y: 450), controlPoint2: NSPoint(x: 480, y: 500))
        bird.curve(to: NSPoint(x: 250, y: 760), controlPoint1: NSPoint(x: 420, y: 650), controlPoint2: NSPoint(x: 350, y: 720))
        bird.close()
        NSColor.white.setFill(); bird.fill()
    }
}

/// Opens the window off to the side, puts it in each state and saves what it draws.
enum Pictures {
    static func start(folder: String, out: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        CrashNote.install()
        // Whatever happens, the process ends.
        DispatchQueue.main.asyncAfter(deadline: .now() + 50) { exit(2) }
        App.shared.rebuildMenu()
        Settings.shared.data.theme = .light
        Settings.shared.data.backdrop = .solid
        let b = App.shared.openWindow(tabs: [[folder]]), w = b.window!
        w.setContentSize(NSSize(width: 1180, height: 740))
        func select(_ part: String) { if let i = b.pane.items.first(where: { $0.name.contains(part) }) { b.pane.selection = [i.path] } }
        var steps: [(String, () -> NSView?)] = []
        func shot(_ name: String, _ set: @escaping () -> Void) { steps.append((name, { set(); return w.contentView })) }
        shot("details") { select("Cover") }
        steps.append(("menu", {
            let v = NSHostingView(rootView: MenuView(state: ContextMenu.state(b)).background(Theme.content))
            v.frame = NSRect(x: 0, y: 0, width: 530, height: 560)
            let holder = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
            holder.contentView = v
            holder.orderFrontRegardless()
            keep = holder
            return v
        }))
        shot("refresh") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) { b.perform(.refresh) } }
        shot("icons") { b.open(Paths.join(folder, "Photos")); b.pane.setPrefs { $0.mode = .icons } }
        shot("photos") { b.pane.setPrefs { $0.mode = .photos } }
        shot("list") { b.open(folder); b.pane.setPrefs { $0.mode = .list } }
        shot("columns") { b.pane.setPrefs { $0.mode = .columns }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if let i = b.pane.columns.first?.items.first(where: { $0.name == "Photos" }) { b.pane.pick(i, column: 0) } } }
        shot("split") { b.pane.setPrefs { $0.mode = .details }; b.toggleSplit(); b.pane.go(Paths.join(folder, "Photos")); b.pane.setPrefs { $0.mode = .icons }; b.tab.compare = true }
        shot("search") { b.toggleSplit(); b.pane.go(folder); b.pane.search = "type:image a" }
        shot("grouped") { b.pane.search = ""; b.pane.setPrefs { $0.group = .type } }
        shot("rename") { b.pane.setPrefs { $0.group = .none }; select("Meeting"); b.perform(.rename) }
        shot("layout") { b.pane.renaming = nil; b.editing = true }
        shot("home") { b.editing = false; b.open(Pane.homePath) }
        shot("home-icons") { b.perform(.icons) }
        shot("home-details") { b.perform(.details) }
        shot("home-hidden") { Settings.shared.data.recentsHidden = true }
        shot("settings") { b.showSettings = true }
        shot("blurred") { b.showSettings = false; Settings.shared.data.backdrop = .acrylic; b.open(folder) }
        shot("dark") { Settings.shared.data.backdrop = .solid;  Settings.shared.data.theme = .dark; b.showSettings = false; b.open(folder); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { select("Cover") } }
        steps.append(("quicklook", { select("README"); Peek.shared.toggle(b); return Peek.shared.window?.contentView }))

        func next() {
            guard !steps.isEmpty else { exit(0) }
            let (name, set) = steps.removeFirst()
            let v = set()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if let w = v?.window, let image = photo(w) {
                    let rep = NSBitmapImageRep(cgImage: image)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: Paths.join(out, name + ".png")))
                }
                next()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: next)
    }
    /// Draws Quick Look for each file in a folder, to see how it suits every kind of file.
    static func previews(folder: String, out: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        CrashNote.install()
        DispatchQueue.main.asyncAfter(deadline: .now() + 170) { exit(2) }
        App.shared.rebuildMenu()
        Settings.shared.data.backdrop = .solid
        Settings.shared.data.theme = ProcessInfo.processInfo.environment["TERN_THEME"] == "dark" ? .dark : .light
        let b = App.shared.openWindow(tabs: [[folder]])
        func next(_ left: ArraySlice<FileItem>) {
            guard let i = left.first else { exit(0) }
            b.pane.selection = [i.path]
            if Peek.shared.visible { Peek.shared.follow(b) } else { Peek.shared.toggle(b) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                if let w = Peek.shared.window, let image = photo(w) {
                    print("\(i.name)\t\(Int(w.frame.width))x\(Int(w.frame.height)) at \(Int(w.frame.midX)),\(Int(w.frame.midY))")
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: Paths.join(out, i.name + ".png")))
                }
                next(left.dropFirst())
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { 
            // Several runs may share the work: TERN_PART=1/3 takes the first third.
            let part = (ProcessInfo.processInfo.environment["TERN_PART"] ?? "1/1").split(separator: "/").compactMap { Int($0) }
            next(ArraySlice(b.pane.items.enumerated().filter { $0.offset % part[1] == part[0] - 1 }.map(\.element)))
        }
    }
    private static var keep: NSWindow?
    /// The app's own window as the screen shows it. The system function is looked up by name because the SDK hides it.
    static func photo(_ w: NSWindow, sharp: Bool = false) -> CGImage? {
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        typealias Shoot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        return unsafeBitCast(f, to: Shoot.self)(.null, 8, UInt32(w.windowNumber), 1 | (sharp ? 8 : 16))?.takeRetainedValue()
    }
}

/// In the test modes, says what went wrong before a crash ends the run.
enum CrashNote {
    static func install() {
        setlinebuf(stdout)
        typealias Hook = @convention(c) (AnyObject) -> AnyObject
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_setExceptionPreprocessor") {
            _ = unsafeBitCast(f, to: (@convention(c) (Hook) -> OpaquePointer?).self)({ e in
                FileHandle.standardError.write(Data("exception: \(e)\n\(Thread.callStackSymbols.prefix(30).joined(separator: "\n"))\n".utf8))
                return e
            })
        }
        signal(SIGTRAP) { _ in
            var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 40)
            backtrace_symbols_fd(&frames, backtrace(&frames, 40), 2)
            _exit(133)
        }
    }
}
