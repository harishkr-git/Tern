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

        func release(_ tag: String, _ status: Int = 200, mine: String = "0.9.0") -> Updates.State { Updates.read(Data("{\"tag_name\":\"\(tag)\"}".utf8), status, nil, mine: mine) }
        check("a newer release is found", release("v0.10.0") == .newer("0.10.0") && release("v1.0") == .newer("1.0.0"))
        check("the same or an older one isn't", release("v0.9.0") == .current && release("0.9") == .current && release("v0.8.7") == .current)
        let odd: [Updates.State] = [release("nightly"), release("v2.0.0", 403), release("v2.0.0", 404), Updates.read(Data("<html>".utf8), 200, nil, mine: "1.0"), Updates.read(nil, nil, URLError(.notConnectedToInternet), mine: "1.0")]
        check("anything else says what went wrong", odd.allSatisfy { if case .failed = $0 { true } else { false } }, "\(odd)")

        let list = (try? Lister.list(p("a"))) ?? []
        check("lists every entry", list.count == 7, "\(list.map(\.name))")
        let shown = Pane.arranged(list, ViewPrefs(), hidden: false).1.map(\.name)
        check("folders first, natural order, hidden left out", shown == ["sub", "Émile.txt", "file 9.txt", "file 10.txt", "link", "one.txt"], "\(shown)")
        var album = ViewPrefs(); album.mode = .photos
        let mixed = ["shot.JPG", "clip.mov", "notes.txt", ".secret.txt"].map { FileItem(path: "/x/" + $0, name: $0, isDir: false, isPackage: false, isLink: false, hidden: $0.hasPrefix("."), cloudOnly: false, size: 1, modified: Date(), created: Date(), sortKey: $0) } + list.filter { $0.name == "sub" }
        let seen = Pane.arranged(mixed, album, hidden: false).1.map(\.name), rest = LeftOut(mixed, hidden: false)
        check("Photos view lists only pictures and videos, and counts the rest", Set(seen) == ["shot.JPG", "clip.mov"] && rest.folders == 1 && rest.files == 1 && LeftOut(mixed, hidden: true).files == 2 && rest.text == "1 folder and 1 file", "\(seen) \(rest)")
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
        let box = p("facts")
        for d in ["in/deep", "empty"] { try? FileManager.default.createDirectory(atPath: Paths.join(box, d), withIntermediateDirectories: true) }
        for (f, n) in [("1.bin", 700), ("in/2.bin", 900), ("in/deep/.3.bin", 1400)] { FileManager.default.createFile(atPath: Paths.join(box, f), contents: Data(count: n)) }
        try? FileManager.default.createSymbolicLink(atPath: Paths.join(box, "in/loop"), withDestinationPath: box)
        func counted(_ d: String) -> FolderCount { let r = FolderSize.measure(d); return FolderCount(folders: r.folders, files: r.files, bytes: r.bytes, unread: r.unread) }
        let whole = counted(box)
        check("a folder's size counts everything inside, links not followed", whole.folders == 3 && whole.files == 4 && whole.bytes == 3000, "\(whole)")
        let crowd = Paths.join(box, "empty/crowd")
        try? FileManager.default.createDirectory(atPath: crowd, withIntermediateDirectories: true)
        for n in 0..<3000 { FileManager.default.createFile(atPath: Paths.join(crowd, "a rather long name, é, number \(n)"), contents: Data(count: n % 7)) }
        try? FileManager.default.createSymbolicLink(atPath: Paths.join(crowd, "to a file"), withDestinationPath: Paths.join(box, "1.bin"))
        try? FileManager.default.createSymbolicLink(atPath: Paths.join(crowd, "to nothing"), withDestinationPath: "/nowhere")
        let quick = FolderSize.bulk(crowd), slow = FolderSize.plain(crowd)
        check("the quick way to count agrees with the plain one", quick != nil && quick! == slow! && quick!.files == 3002 && quick!.bytes > 8000, "\(String(describing: quick)) \(String(describing: slow))")
        check("counting gives up when it takes too long", FolderSize.measure(box, within: -1) == nil && FolderSize.measure(box, within: 60) != nil)
        check("apps are counted at once, photo and music libraries only when asked", !FolderCount.waits("/Applications/Any.app") && !FolderCount.waits("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app") && FolderCount.waits("/System/Volumes/Data") && FolderCount.waits(Paths.home + "/Pictures/Photos Library.photoslibrary"))
        check("Safari shows in Applications, other hidden things don't", Lister.item("/Applications/Safari.app").map { !$0.hidden && $0.isPackage } ?? true && Lister.item("/usr")?.hidden == true)
        try? FileManager.default.removeItem(atPath: crowd)
        check("its contents in words", whole.contents == "3 folders, 4 files" && counted(Paths.join(box, "empty")).contents == "Empty" && counted(Paths.join(box, "in/deep")).contents == "1 file")
        chmod(Paths.join(box, "in/deep"), 0)
        let shut = counted(box)
        check("a folder that can't be read makes the size a least one", shut.unread == 1 && shut.size.hasSuffix(" or more") && FolderFacts.access(Paths.join(box, "in/deep")) == "You can't open it", "\(shut)")
        chmod(Paths.join(box, "in/deep"), 0o500)
        check("permissions in words", FolderFacts.access(box) == "You can read and change it" && FolderFacts.access(Paths.join(box, "in/deep")) == "You can read it but not change it")
        chmod(Paths.join(box, "in/deep"), 0o755)
        let marks = try! PropertyListSerialization.data(fromPropertyList: ["Work\n4", "Plain"], format: .binary, options: 0)
        _ = marks.withUnsafeBytes { setxattr(box, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, marks.count, 0, 0) }
        check("Finder tags with their colors", FolderFacts.tags(box) == [.init(name: "Work", color: 4), .init(name: "Plain", color: 0)] && FolderFacts.tags(p("a")).isEmpty)
        let ln = p("links"), lm = FileManager.default
        try? lm.createDirectory(atPath: Paths.join(ln, "Reports"), withIntermediateDirectories: true)
        lm.createFile(atPath: Paths.join(ln, "report.pdf"), contents: Data(count: 2500))
        for (n, to) in [("soft.pdf", "report.pdf"), ("chain.pdf", "soft.pdf"), ("up", "Reports/../Reports"), ("broken.txt", "gone.txt"), ("ring", "ring"), ("server.pdf", "/Volumes/Tern has no such disk/a.pdf")] {
            try? lm.createSymbolicLink(atPath: Paths.join(ln, n), withDestinationPath: to)
        }
        func facts(_ n: String) -> LinkFacts { Lister.item(Paths.join(ln, n)).map(LinkFacts.read) ?? LinkFacts() }
        for (t, n) in [("report.pdf", "alias"), ("Reports", "alias to folder"), ("lost.txt", "lost alias")] {
            let u = URL(fileURLWithPath: Paths.join(ln, t))
            if t == "lost.txt" { lm.createFile(atPath: u.path, contents: nil) }
            if let d = try? u.bookmarkData(options: .suitableForBookmarkFile) { try? URL.writeBookmarkData(d, to: URL(fileURLWithPath: Paths.join(ln, n))) }
            if t == "lost.txt" { try? lm.removeItem(at: u) }
        }
        check("a link names its original and that one's size", ["soft.pdf", "chain.pdf"].allSatisfy { let f = facts($0); return f.type == "Link to PDF Document" && f.path == Paths.join(ln, "report.pdf") && f.original?.size == 2500 } && facts("up").type == "Link to Folder", "\(facts("chain.pdf"))")
        check("a broken link says so, one to a disk that's away doesn't", facts("broken.txt").type == "Broken link" && facts("broken.txt").path == Paths.join(ln, "gone.txt") && facts("ring").type == "Broken link" && facts("server.pdf").type == "Link" && facts("server.pdf").state == .away)
        check("Finder aliases too", facts("alias").type == "Alias to PDF Document" && facts("alias").original?.size == 2500 && facts("alias to folder").type == "Alias to Folder" && facts("lost alias").type == "Broken alias" && facts("lost alias").path.map(Paths.name) == "lost.txt", "\(facts("alias")) \(facts("lost alias"))")
        try? lm.linkItem(atPath: Paths.join(ln, "report.pdf"), toPath: Paths.join(ln, "second.pdf"))
        check("a file with two names", facts("report.pdf").others == 1 && facts("report.pdf").kind == .none && facts("Reports") == LinkFacts())
        check("home, Library and disks wait to be asked", ["/", "/Users", "/Users/x", "/Users/x/Library", "/Users/x/Library/Mail", "/Volumes/Disk"].allSatisfy { FolderCount.waits($0, home: "/Users/x") }
              && !["/Users/x/Documents", "/Users/x/Libraryish", "/Volumes/Disk/a", "/Applications", "/Users/x/Library/Mobile Documents/a"].contains { FolderCount.waits($0, home: "/Users/x") })
        check("sizes in searches", SearchQuery.bytes("1.5gb") == 1_500_000_000 && SearchQuery.bytes("x") == nil)

        let items = ["b.JPG", "a.JPG"].enumerated().map { n, s -> FileItem in write("p/\(s)", "\(n)"); return Lister.item(p("p/\(s)"))! }
        check("batch names", BatchNamer.names(items, pattern: "Trip {nn} {name}", find: "a", replace: "z", start: 9) == ["Trip 09 b.JPG", "Trip 10 z.JPG"])
        check("free names", Paths.free(p("p"), "a.JPG") == "a 2.JPG" && Paths.free(p("p"), "new.txt") == "new.txt")
        check("shortcuts read back", Shortcut("cmd+shift+n")?.stored == "cmd+shift+n" && Shortcut("cmd+shift+n")?.label == "⇧⌘N")
        var j1 = Jump()
        let some = ["alpha", "Étude", "fig", "Fog", "forest", "lake"]
        func go(_ l: String, _ at: Int?, _ t: Double) -> Int? { j1.next(l, at: at, count: some.count, now: t) { some[$0] } }
        check("the same letter goes on through the files and round", [go("f", nil, 0), go("f", 2, 0.05), go("F", 3, 0.1), go("f", 4, 0.15)] == [2, 3, 4, 2])
        check("different letters make one name", [go("f", 0, 5), go("o", 2, 5.1), go("r", 3, 5.2)] == [2, 3, 4])
        check("a pause starts over, and accents don't matter", [go("e", 4, 9), go("x", 1, 12)] == [1, nil])
        func e(_ t: String, _ also: String = "") -> PaletteEntry { PaletteEntry(id: t, title: t, also: also) {} }
        let hid = e("Show Hidden Files", "dotfiles")
        check("the palette finds commands by the start of their words", ["show hid", "hid", "sh f", "dot", "idd", "f sh", "x"].map { hid.match($0)?.score } == [0, 1, 1, 2, 3, nil, nil])
        check("and marks the letters", hid.match("sh f")?.bold.map { String(hid.title[$0]) } == ["Sh", "F"])
        check("every command has a picture", Cmd.allCases.allSatisfy { $0 == .palette || NSImage(systemSymbolName: Palette.symbol($0), accessibilityDescription: nil) != nil })
        let used = Cmd.allCases.compactMap { $0.standard.isEmpty ? nil : $0.standard }
        // Settings written before the menu could be changed must still be read, with nothing lost.
        var before = SettingsData(); before.accent = 3
        let old = (try? JSONEncoder().encode(before)).flatMap { try? JSONDecoder().decode(SettingsData.self, from: $0) }
        check("settings without own menu entries still load", old?.accent == 3 && old?.menuActions == nil)
        check("old settings files know no color theme", old?.look == nil && old?.looks == nil && old.flatMap(Looks.find) == nil)
        let every = Looks.all.filter { $0.id != Looks.skylight } + [6, 12, 18, 23].map(Looks.sky)
        for l in every where !l.hardToRead.isEmpty { print("  \(l.name) \(l.accent): \(l.hardToRead)") }
        check("every color theme can be read", every.allSatisfy { $0.hardToRead.isEmpty })
        let bars = every.filter { Hue.contrast($0.faint, Hue.mix($0.accent, $0.page, StatusBar.tint($0.dark))) < 4.5 }
        check("the bottom bar can be read in every theme", bars.isEmpty, bars.map { "\($0.name) \(Hue.contrast($0.faint, Hue.mix($0.accent, $0.page, StatusBar.tint($0.dark))))" }.joined(separator: ", "))
        var barred = every[0]
        let untouched = barred.bottom == nil && barred.bottomText == barred.faint
        check("any color picked for the bottom bar can be read on", untouched && every.allSatisfy { l in ["000000", "ffffff", "777777", "808080", "ff0000", "00ff00", "0000ff", "ffe066", "c2125f", l.page, l.accent].allSatisfy { c in var x = l; x.bottom = c; return x.bottomColor == c && Hue.contrast(x.bottomText, c) >= 4.5 } })
        barred.accent = "123456"
        check("a bottom bar left alone follows the accent", barred.bottomColor != every[0].bottomColor && barred.bottom == nil)
        check("every color theme is complete", Set(every.map(\.id)).count == Looks.all.count && every.allSatisfy { l in l.kinds.count == 5 && (l.side + l.bars + l.kinds + l.chosen + l.heads + [l.page, l.card, l.text, l.faint, l.sideText, l.sideNote, l.accent, l.folder]).allSatisfy { $0.count == 6 && UInt32($0, radix: 16) != nil } })
        check("color codes are read as people write them", Hue.typed(" #8BDCFF\n") == "8bdcff" && Hue.typed("8bdcff") == "8bdcff" && Hue.typed("#0aF") == "00aaff" && ["", "#", "12345", "#12345g", "1234567", "##123456"].allSatisfy { Hue.typed($0) == nil })
        var night = SettingsData(); night.look = "oil-slick"; night.lookAccent = 1
        let folded = Looks.merge(&night)
        check("an accent color picked before is kept", folded && night.lookAccent == nil && night.looks?.count == 1 && Looks.find(night)?.accent == accents[1].dark && Looks.find(night)?.fill == [accents[1].dark])
        var mine = every[0]; mine.id = every[0].id; mine.side = ["101010", "808080", "f5f5f5"]; mine.sideText = "777777"; mine.page = "8a8a8a"; mine.card = "f0f0f0"; mine.text = "808080"; mine.style = .solid; mine.chosen = ["8a8a8a"]
        let spoilt = mine.hardToRead.count
        mine.makeReadable()
        check("a theme that can't be read is put right", spoilt >= 2 && mine.hardToRead.isEmpty)
        var styled = true
        for l in every { for st in SelectStyle.allCases { for own in [false, true] {
            var x = l; x.style = st
            if own { guard let c = st.own else { continue }; x.chosen = c.chosen; x.extra = c.extra }
            x.fitSelection()
            if own || st.own != nil, x.hardToRead.contains("selected files") { styled = false; print("  \(l.name), \(st.rawValue), own colors \(own)") }
        } } }
        check("names can be read on every selection style", styled)
        if Bundle.main.bundlePath.hasSuffix(".app") { check("the pictures are in the app", Backgrounds.builtIn.count == 17 && Backgrounds.builtIn.contains(Backgrounds.standard) && Backgrounds.builtIn.allSatisfy { Backgrounds.small($0) != nil }) }
        check("every style has colors for all its parts", SelectStyle.allCases.allSatisfy { st in st.own.map { $0.extra.count == st.details.count } ?? st.details.isEmpty })
        mine.style = .burnt; mine.setDetail(1, "123456")
        check("a style's other colors can be picked one by one", mine.extra?.count == 2 && mine.detail(1) == "123456")
        night.looks = [mine]; night.look = mine.id
        let kept = (try? JSONEncoder().encode(night)).flatMap { try? JSONDecoder().decode(SettingsData.self, from: $0) }
        check("a changed theme is saved whole", kept?.looks == [mine] && kept.flatMap(Looks.find) == mine)
        // Copies made before themes were changed in place.
        func copy(_ id: String, _ from: String?, _ accent: String, _ base: Look) -> Look { var l = base; l.id = "own-" + id; l.name = "My " + l.name; l.from = from; l.accent = accent; return l }
        let gl = Looks.original("glacier", night)!, plainDark = Looks.original("dark", night)!
        var before2 = SettingsData()
        before2.looks = [copy("a", "glacier", "111111", gl), copy("b", "glacier", "222222", gl), copy("c", nil, "333333", plainDark), copy("d", "skylight", "444444", Looks.sky(at: 23)), copy("e", "mariana", Looks.original("mariana", night)!.accent, Looks.original("mariana", night)!)]
        before2.look = "own-a"
        let merged = Looks.merge(&before2), ids = Dictionary(uniqueKeysWithValues: (before2.looks ?? []).map { ($0.id, $0.accent) })
        check("copied themes become the changed originals", merged && before2.look == "glacier" && ids == ["glacier": "111111", "dark": "333333", "skylight-night": "444444"] && before2.looks?.allSatisfy { !$0.name.hasPrefix("My ") } == true && Looks.find(before2)?.accent == "111111", "\(ids)")
        var inUse = SettingsData(); inUse.looks = [copy("c", nil, "333333", plainDark)]; inUse.look = "own-c"
        _ = Looks.merge(&inUse)
        check("a copy of Dark that's in use becomes Dark", inUse.look == nil && inUse.theme == .dark && Looks.find(inUse)?.accent == "333333" && !Looks.merge(&inUse))
        night.look = "gone"
        check("a theme that's gone leaves the plain look", Looks.find(night) == nil)
        let s = Settings.shared, saved = s.data
        s.data.look = Looks.skylight; Looks.hour = { 12 }; s.checkClock()
        let noon = Theme.dark
        Looks.hour = { 23 }; s.checkClock()
        check("Skylight follows the clock", !noon && Theme.dark)
        s.data = SettingsData()
        s.use("kingfisher"); s.edit { $0.accent = "123456" }; s.edit { $0.folder = "654321" }
        check("a theme is changed in place", s.data.look == "kingfisher" && s.look?.name == "Kingfisher" && s.look?.accent == "123456" && s.look?.folder == "654321" && s.data.looks?.count == 1 && s.isChanged(["kingfisher"]))
        s.use("mariana"); s.edit { $0.page = "ffffff" }; s.use("kingfisher")
        check("each theme keeps its own changes", s.look?.accent == "123456" && s.data.looks?.count == 2)
        s.reset(s.keysInUse)
        check("a reset brings back that theme only", s.look == Looks.original("kingfisher") && !s.isChanged(["kingfisher"]) && s.isChanged(["mariana"]))
        s.reset(["mariana"]); s.edit { $0.page = "ffffff" }; let was = Looks.original("kingfisher")!.page; s.edit { $0.page = was }
        check("a change taken back by hand leaves the theme unchanged", s.data.looks == nil)
        s.use(nil); s.data.theme = .dark; s.edit { $0.page = "101010" }
        let onDark = s.look?.page; s.data.theme = .light
        check("Dark can be changed without changing Light", onDark == "101010" && s.look == nil && s.isChanged(["dark"]))
        s.data.theme = .dark; s.pickAccent(2)
        check("the accent dots change a changed Dark too", s.look?.accent == accents[2].dark && s.look?.page == "101010")
        s.reset(s.keysInUse)
        check("and Dark can be reset", s.look == nil && s.data.looks == nil)
        s.use("glacier"); s.pickAccent(3); let picked = s.look?.accent; s.pickAccent(nil)
        check("the theme's own accent comes back", picked == accents[3].dark && s.data.looks == nil)
        Looks.hour = { 12 }; s.use(Looks.skylight); s.edit { $0.accent = "123456" }; Looks.hour = { 23 }; s.checkClock()
        check("Skylight still follows the clock when changed", s.look?.accent == "ffe3a0" && s.isChanged(s.keysInUse))
        Looks.hour = { Calendar.current.component(.hour, from: Date()) }
        s.data = saved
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
    /// A tern in flight on a folder.
    private static func draw() {
        func color(_ h: String, _ a: CGFloat = 1) -> NSColor { NSColor(hex: h).withAlphaComponent(a) }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r) }
        // Shadows are measured in pixels, whatever the scale of the drawing.
        let k = NSGraphicsContext.current?.cgContext.ctm.a ?? 1
        func shaded(_ c: NSColor, _ blur: CGFloat, _ down: CGFloat, _ f: () -> Void) {
            NSGraphicsContext.saveGraphicsState()
            let s = NSShadow()
            s.shadowColor = c; s.shadowBlurRadius = blur * k; s.shadowOffset = NSSize(width: 0, height: -down * k)
            s.set(); f()
            NSGraphicsContext.restoreGraphicsState()
        }
        let tile = box(100, 100, 824, 824, 185)
        NSGradient(colors: [color("e6dcff"), color("f6f2ff"), color("ffffff")])?.draw(in: tile, angle: 78)
        NSGraphicsContext.saveGraphicsState()
        tile.addClip()
        let sun = NSPoint(x: 330, y: 880)
        NSGradient(starting: color("ffffff", 0.5), ending: color("ffffff", 0))?.draw(fromCenter: sun, radius: 0, toCenter: sun, radius: 560, options: [])
        let grid = NSBezierPath()
        grid.lineWidth = 3
        for i in 1..<12 {
            let at = 100 + CGFloat(i) * 824 / 12
            grid.move(to: NSPoint(x: at, y: 100)); grid.line(to: NSPoint(x: at, y: 924))
            grid.move(to: NSPoint(x: 100, y: at)); grid.line(to: NSPoint(x: 924, y: at))
        }
        color("7a4ff0", 0.10).setStroke(); grid.stroke()
        let rim = box(103, 103, 818, 818, 182)
        rim.lineWidth = 7
        color("7a4ff0", 0.28).setStroke(); rim.stroke()
        NSGraphicsContext.restoreGraphicsState()

        let folder = NSBezierPath(), l: CGFloat = 193, r: CGFloat = 831, b: CGFloat = 246, t: CGFloat = 716, tab: CGFloat = 812, c: CGFloat = 68
        folder.move(to: NSPoint(x: l + c, y: b))
        folder.appendArc(from: NSPoint(x: r, y: b), to: NSPoint(x: r, y: t), radius: c)
        folder.appendArc(from: NSPoint(x: r, y: t), to: NSPoint(x: l, y: t), radius: c)
        folder.line(to: NSPoint(x: 550, y: t))
        folder.curve(to: NSPoint(x: 440, y: tab), controlPoint1: NSPoint(x: 495, y: t), controlPoint2: NSPoint(x: 495, y: tab))
        folder.appendArc(from: NSPoint(x: l, y: tab), to: NSPoint(x: l, y: b), radius: c)
        folder.appendArc(from: NSPoint(x: l, y: b), to: NSPoint(x: r, y: b), radius: c)
        folder.close()
        shaded(color("2a0f7a", 0.5), 48, 22) { color("4a1fc8").setFill(); folder.fill() }
        NSGradient(colors: [color("4a1fc8"), color("7a30e8"), color("b52fd6")])?.draw(in: folder, angle: 80)
        folder.lineWidth = 5
        color("ffffff", 0.4).setStroke(); folder.stroke()

        // The bird: each part is a start and curves of two handles and an end.
        let parts: [(CGPoint, [[CGFloat]], String, String)] = [
            (CGPoint(x: 560, y: 520), [[590, 640, 660, 770, 800, 850], [740, 740, 690, 600, 650, 490]], "b9cbe0", "dbe6f3"), // the far wing
            (CGPoint(x: 792, y: 578), [[830, 575, 870, 555, 900, 528], [860, 530, 820, 535, 794, 540]], "ff4a1f", "ff7a3c"), // the bill
            (CGPoint(x: 800, y: 560), [[770, 610, 700, 615, 640, 575], [540, 520, 400, 480, 190, 330], [300, 365, 350, 375, 392, 378], [340, 330, 300, 290, 262, 232], [400, 330, 520, 370, 620, 430], [700, 470, 770, 500, 800, 560]], "dfe9f5", "ffffff"), // body and tail
            (CGPoint(x: 806, y: 562), [[775, 622, 690, 622, 655, 575], [700, 580, 760, 575, 806, 562]], "0d1b33", "1b2f55"), // the cap
            (CGPoint(x: 650, y: 540), [[560, 660, 400, 800, 180, 850], [300, 750, 380, 600, 500, 450], [560, 430, 630, 460, 650, 540]], "c9d9ec", "ffffff"), // the near wing
        ]
        var place = AffineTransform(translationByX: 505, byY: 470)
        place.scale(0.68)
        place.translate(x: -535, y: -545)
        for (start, curves, low, high) in parts {
            let p = NSBezierPath()
            p.move(to: start)
            for q in curves { p.curve(to: NSPoint(x: q[4], y: q[5]), controlPoint1: NSPoint(x: q[0], y: q[1]), controlPoint2: NSPoint(x: q[2], y: q[3])) }
            p.close()
            p.transform(using: place)
            shaded(color("2a0f7a", 0.55), 20, 9) { color(low).setFill(); p.fill() }
            NSGradient(starting: color(low), ending: color(high))?.draw(in: p, angle: 80)
        }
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
        shot("photos-some") { b.open(folder) ; b.pane.setPrefs { $0.mode = .photos } }
        shot("photos-none") { b.open(Paths.join(folder, "Interviews")); b.pane.setPrefs { $0.mode = .photos } }
        shot("photos-none-dark") { Settings.shared.data.theme = .dark }
        shot("list") { Settings.shared.data.theme = .light; b.pane.setPrefs { $0.mode = .details }; b.open(folder); b.pane.setPrefs { $0.mode = .list } }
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
        shot("settings") { b.settingsPage = .look; b.showSettings = true }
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
    /// The window in every color theme.
    static func looks(folder: String, out: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        CrashNote.install()
        DispatchQueue.main.asyncAfter(deadline: .now() + 100) { exit(2) }
        App.shared.rebuildMenu()
        let gb: Int64 = 1_000_000_000, s = Settings.shared
        Volumes.shared.pretend([Volume(id: "/", name: "Macintosh HD", total: 994 * gb, free: 412 * gb, local: true, ejectable: false, image: false),
                                Volume(id: "/Volumes/Studio server", name: "Studio server", total: 8000 * gb, free: 5100 * gb, local: false, ejectable: true, image: false)])
        let b = App.shared.openWindow(tabs: [[folder], [Paths.join(folder, "Photos")]]), w = b.window!
        b.current = b.tabs[0].id
        w.setContentSize(NSSize(width: 1180, height: 740))
        func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
        func down(_ y: CGFloat) {
            guard let v = views(w.contentView!).compactMap({ $0 as? NSScrollView }).max(by: { $0.frame.width < $1.frame.width }), let d = v.documentView else { return }
            v.contentView.scroll(to: NSPoint(x: 0, y: min(y, d.frame.height - v.contentView.bounds.height)))
            v.reflectScrolledClipView(v.contentView)
        }
        var steps: [(String, () -> Void)] = Looks.all.map { l in (l.id, { s.use(l.id); if let i = b.pane.items.first(where: { $0.name.hasPrefix("Cover") }) { b.pane.selection = [i.path] } }) }
        for (n, h) in [("dawn", 6), ("day", 12), ("dusk", 18), ("night", 23)] { steps.append(("skylight-" + n, { Looks.hour = { h }; s.checkClock() })) }
        for id in ["glacier", "night-market", "oil-slick", "riso-print"] { steps.append((id + "-icons", { s.use(id); b.pane.setPrefs { $0.mode = .icons } })) }
        steps.append(("mariana-list", { s.use("mariana"); b.pane.setPrefs { $0.mode = .list } }))
        steps.append(("glacier-columns", { s.use("glacier"); b.pane.setPrefs { $0.mode = .columns } }))
        for id in ["glacier", "dragonfruit", "cyanotype"] { steps.append((id + "-home", { s.use(id); b.open(Pane.homePath) })) }
        steps.append(("settings", { b.settingsPage = .look; b.showSettings = true; s.use("glacier") }))
        steps.append(("settings-own", { s.edit { $0.style = .ember } }))
        steps.append(("settings-hard", { s.edit { $0.page = "e8f4f4"; $0.follow() } }))
        steps.append(("settings-editor", { s.edit { $0.sideText = "9fd8f0"; $0.settle() }; down(520) }))
        steps.append(("settings-end", { down(2000) }))
        steps.append(("glacier-menu", { b.showSettings = false; s.use("glacier"); b.open(folder); b.pane.setPrefs { $0.mode = .details }; ContextMenu.show(b, at: NSPoint(x: w.frame.midX, y: w.frame.midY + 200)) }))
        steps.append(("plain", { ContextMenu.hide(); b.settingsPage = .look; b.showSettings = true; s.use(nil); s.data.theme = .light; s.data.accent = 1 }))
        steps.append(("plain-details", { b.showSettings = false; b.open(folder); b.pane.setPrefs { $0.mode = .details } }))
        if CommandLine.arguments.last == "styles" {
            // Every selection style, in its own colors and in the theme's.
            steps = []
            func style(_ x: SelectStyle, own: Bool) { s.use("glacier"); s.data.looks = nil; s.edit { $0.style = x; if own, let c = x.own { $0.chosen = c.chosen; $0.extra = c.extra.isEmpty ? nil : c.extra } } }
            for x in SelectStyle.allCases where x.own != nil {
                for own in [true, false] { steps.append(("style-\(x)" + (own ? "" : "-theme"), { style(x, own: own); if let i = b.pane.items.first(where: { $0.name.hasPrefix("Cover") }) { b.pane.selection = [i.path] } })) }
            }
            for x in [SelectStyle.ember, .flames, .burnt, .wave, .ticket, .marker] { steps.append(("style-\(x)-icons", { style(x, own: true); b.pane.setPrefs { $0.mode = .icons } })) }
            for (id, p) in [("glacier", "Northern ridge"), ("dragonfruit", "Evening flight")] { steps.append(("wall-" + id, { s.use(id); s.data.lookBackdrop = .image; s.data.backgroundImage = "tern:" + p; b.pane.setPrefs { $0.mode = .details } })) }
            steps.append(("wall-light", { s.use(nil); s.data.theme = .light; s.data.backdrop = .image; s.data.backgroundImage = nil }))
            steps.append(("wall-settings", { b.settingsPage = .look; b.showSettings = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { down(3000) } }))
            steps.append(("style-tail", { b.showSettings = false; s.data.lookBackdrop = nil; style(.ember, own: true); if let i = b.pane.items.first(where: { $0.name.hasPrefix("Field") }) { b.pane.selection = [i.path] } }))
            steps.append(("style-settings", { s.use("glacier"); s.data.looks = nil; b.settingsPage = .look; b.showSettings = true }))
            steps.append(("style-settings-open", { down(430) }))
            for (id, y) in [("top", 0.0), ("end", 3000)] {
                for (n, set) in [("system", { s.use(nil); s.data.theme = .system }), ("light", { s.use(nil); s.data.theme = .light }), ("glacier", { s.use("glacier") }), ("own", { s.use("glacier"); s.edit { $0.style = .ember; $0.fitSelection() } })] as [(String, () -> Void)] {
                    steps.append(("page-\(n)-\(id)", { s.data.looks = nil; s.use("saffron-plum"); s.edit { $0.style = .ember }; set(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { down(y) } }))
                }
            }
            steps.append(("style-settings-own", { style(.burnt, own: true) }))
        }
        func next() {
            guard !steps.isEmpty else { exit(0) }
            let (name, set) = steps.removeFirst()
            set()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                let shown = name.hasSuffix("menu") ? NSApp.windows.first { $0 is NSPanel && $0.isVisible } ?? w : w
                if let i = photo(shown, sharp: true) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: Paths.join(out, name + ".png"))) }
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
