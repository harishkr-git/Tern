import AppKit
import SwiftUI

/// Takes the pictures in the README: `docs/pictures.sh` starts Tern with an invented home folder and `--showcase <out>`.
/// The drives are invented too, so nothing about the Mac it runs on is in them.
enum Showcase {
    private struct Shot { let name: String, wait: Double, set: () -> Void }

    static func start(out: String) {
        guard ProcessInfo.processInfo.environment["TERN_DATA"] != nil, ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil else {
            print("Run docs/pictures.sh instead, so your own files stay out of the pictures.")
            exit(1)
        }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        CrashNote.install()
        DispatchQueue.main.asyncAfter(deadline: .now() + 150) { exit(2) }
        App.shared.rebuildMenu()
        let gb: Int64 = 1_000_000_000
        Volumes.shared.pretend([
            Volume(id: "/", name: "Macintosh HD", total: 994 * gb, free: 412 * gb, local: true, ejectable: false, image: false),
            Volume(id: "/Volumes/Field drive", name: "Field drive", total: 2000 * gb, free: 640 * gb, local: true, ejectable: true, image: false),
            Volume(id: "/Volumes/Studio server", name: "Studio server", total: 8000 * gb, free: 5100 * gb, local: false, ejectable: true, image: false),
        ])
        let docs = Paths.join(Paths.home, "Documents"), trip = Paths.join(docs, "Tern expedition"), iceland = Paths.join(Paths.home, "Pictures/Iceland"), wall = Paths.join(Paths.home, "Pictures/Wallpaper.jpg")
        let s = Settings.shared
        s.data.theme = .light
        s.data.accent = 1
        s.data.backdrop = .acrylic
        s.data.recents = ["Pictures/Iceland/Evening flight.jpg", "Documents/Tern expedition/Field guide.md", "Pictures/Iceland/Glacier tongue.jpg", "Documents/Tern expedition/Tracker.swift", "Pictures/Iceland/Low sun.jpg",
                          "Documents/Tern expedition/Dawn chorus.mp3", "Pictures/Iceland/Quiet bay.jpg", "Documents/Tern expedition/Nest counts.csv"].map { Paths.join(Paths.home, $0) }
        s.data.menuActions = MenuAction.standard + MenuAction.known.prefix(1).map(MenuAction.app) + [MenuAction(kind: .command, name: "Show space used", target: "du -sh \"$@\"")]

        // One favorite of Mira's own, with its own name, icon and color.
        s.data.favorites = SettingsData.standardFavorites.filter { !$0.hasSuffix("Movies") } + [trip]
        s.data.favoriteLooks = [trip: FavoriteLook(name: "Expedition", symbol: "leaf", color: "44944c")]

        guard let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }), let paper = NSImage(contentsOfFile: wall) else { exit(1) }
        // Behind the window, so the see-through parts blur this and not the desktop.
        let behind = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        behind.contentView = NSImageView(image: paper)
        (behind.contentView as? NSImageView)?.imageScaling = .scaleAxesIndependently
        behind.isReleasedWhenClosed = false
        behind.orderFrontRegardless()

        let b = App.shared.openWindow(tabs: [[trip], [Paths.join(Paths.home, "Desktop/Camera card")], [Paths.join(Paths.home, "Downloads")]]), w = b.window!
        b.current = b.tabs[0].id
        w.setContentSize(NSSize(width: 1180, height: 740))
        let v = screen.visibleFrame
        w.setFrameOrigin(NSPoint(x: v.midX - w.frame.width / 2, y: v.midY - w.frame.height / 2))
        NSApp.activate(ignoringOtherApps: true)

        func select(_ part: String) { if let i = b.pane.items.first(where: { $0.name.hasPrefix(part) }) { b.pane.selection = [i.path] } }
        func later(_ t: Double = 0.6, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
        func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
        func tap(_ x: CGFloat, _ fromTop: CGFloat) {
            for (t, wait) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseUp, 0.06)] {
                later(wait) { NSApp.postEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: w.frame.height - fromTop), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false) }
            }
        }
        var shots: [Shot] = []
        func shot(_ name: String, _ wait: Double = 1, _ set: @escaping () -> Void) { shots.append(Shot(name: name, wait: wait, set: set)) }

        shot("details", 1.4) { select("Cover") }
        shot("folder-size", 1.6) { select("Photos") }
        shot("menu", 1.2) { select("Field guide"); ContextMenu.show(b, at: NSPoint(x: w.frame.minX + 470, y: w.frame.maxY - 250)) }
        shot("menu-folder", 1.2) { b.pane.selection = []; ContextMenu.show(b, at: NSPoint(x: w.frame.minX + 470, y: w.frame.maxY - 270), open: "view") }
        shot("palette", 1.4) { ContextMenu.hide(); s.data.usedCommands = ["split", "batchRename", "toggleHidden"]; select("Cover"); later(0.4) { Palette.toggle(b) } }
        shot("batch-rename", 1.8) {
            ContextMenu.hide(); Palette.hide()
            b.open(iceland)
            later(0.4) { b.sheet = .batchRename(b.pane.items); later { if let t = w.attachedSheet?.firstResponder as? NSTextView { t.selectAll(nil); t.insertText("Iceland {nn} {name}", replacementRange: t.selectedRange()) } } }
        }
        shot("icons", 1.6) { b.sheet = nil; b.pane.setPrefs { $0.mode = .icons; $0.iconSize = 128 }; later { select("Evening") } }
        shot("info-card", 2.2) {
            b.pane.selection = []
            later(0.4) {
                guard let c = views(w.contentView!).compactMap({ $0 as? NSCollectionView }).first, let n = b.pane.items.firstIndex(where: { $0.name.hasPrefix("Colony") }), let a = c.layoutAttributesForItem(at: IndexPath(item: n, section: 0)) else { return }
                InfoTip.shared.over(b.pane.items[n], a.frame, c)
            }
        }
        shot("photos", 1.8) { InfoTip.shared.hide(); b.pane.setPrefs { $0.mode = .photos } }
        shot("list", 1) { b.open(trip); b.pane.setPrefs { $0.mode = .list } }
        shot("columns", 1.6) { b.pane.setPrefs { $0.mode = .columns }; later { if let i = b.pane.columns.first?.items.first(where: { $0.name == "Photos" }) { b.pane.pick(i, column: 0) } } }
        shot("grouped", 1.2) { b.open(trip); b.pane.setPrefs { $0.mode = .details; $0.group = .type } }
        shot("split", 1.8) { b.pane.setPrefs { $0.group = .none }; b.pane.selection = []; b.toggleSplit(); b.pane.go(Paths.join(docs, "Backup/Tern expedition")); b.tab.compare = true }
        shot("search", 1.8) { b.tab.compare = false; b.toggleSplit(); b.pane.go(docs); b.pane.search = "type:image size:>150kb | ext:md" }
        shot("copying", 1.3) {
            b.pane.search = ""
            b.open(trip)
            for (title, name, part) in [("Moving 86 items to “Field drive”", "DSC_0417.jpg", 240), ("Copying 1,204 items to “Backup”", "Midnight sun.jpg", 640)] {
                JobCenter.shared.start(title) { j in
                    j.expect(1000)
                    j.advance(Int64(part - 1), name); Thread.sleep(forTimeInterval: 0.1); j.advance(1, name)
                    while j.proceed() { Thread.sleep(forTimeInterval: 0.05) }
                    return []
                }
            }
        }
        shot("shelf", 1.4) {
            JobCenter.shared.jobs.forEach { $0.cancel(); JobCenter.shared.dismiss($0) }
            b.addToShelf(["Cover.jpg", "Field guide.md", "Nest counts.csv"].map { Paths.join(trip, $0) })
            tap(60, 271)
        }
        shot("layout-editor", 1.2) { tap(60, 271); s.data.shelf = []; b.editing = true }
        shot("home", 1.6) { b.editing = false; b.open(Pane.homePath); s.recentView = .icons }
        shot("settings-menu", 1.2) { b.settingsPage = .menu; b.showSettings = true }
        shot("settings-look", 1.2) { b.settingsPage = .look }
        shot("theme-dark", 1.6) { b.showSettings = false; s.data.theme = .dark; b.open(iceland); b.pane.setPrefs { $0.mode = .icons }; later { select("Star") } }
        shot("palette-dark", 1.4) { Palette.toggle(b); Palette.state?.text = "co" }
        shot("theme-gray", 1.4) { Palette.hide(); s.data.darkStyle = .gray; s.data.accent = 0; s.data.backdrop = .solid; b.open(trip); later { select("Cover") } }
        shot("theme-picture", 1.4) { s.data.theme = .light; s.data.accent = 4; s.data.backdrop = .image; s.data.backgroundImage = Paths.join(iceland, "Heather slope.jpg") }
        shot("theme-tint", 1.4) { s.data.accent = 3; s.data.backdrop = .tint }
        // Every color theme, with the same folder and file.
        for l in Looks.all where l.id != Looks.skylight { shot("color-\(l.id)", 1.1) { b.showSettings = false; s.data.favoriteLooks?[trip]?.color = nil; s.use(l.id); select("Cover") } }
        for (n, h) in [("dawn", 6), ("day", 12), ("dusk", 18), ("night", 23)] { shot("color-skylight-\(n)", 1.1) { Looks.hour = { h }; s.use(Looks.skylight); s.checkClock(); select("Cover") } }
        shot("customize", 1.6) {
            b.settingsPage = .look; b.showSettings = true
            s.use("mariana")
            s.edit { $0.style = .ember; if let c = SelectStyle.ember.own { $0.chosen = c.chosen; $0.extra = c.extra }; $0.side = ["5b2a86", "3a1f6b", "120a2e"]; $0.follow(); $0.accent = "ff9d4d"; $0.bottom = "ffb347" }
            later(0.5) { if let v = views(w.contentView!).compactMap({ $0 as? NSScrollView }).max(by: { $0.frame.width < $1.frame.width }) { v.documentView?.scroll(NSPoint(x: 0, y: 5000)) } }
        }
        shot("customized", 1.4) { b.showSettings = false; select("Cover") }
        shot("wallpaper", 1.4) { s.data.looks = nil; s.use("glacier"); s.data.lookBackdrop = .image; s.data.backgroundImage = Paths.join(iceland, "Northern ridge.jpg"); b.open(iceland); b.pane.setPrefs { $0.mode = .icons }; later { select("Star") } }
        shot("styles", 1.2) {
            s.data.lookBackdrop = nil
            let g = Looks.original("glacier")!
            let view = VStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { c in
                            let st = SelectStyle.allCases[r * 4 + c]
                            SelectSample(look: { var l = g; l.style = st; if let o = st.own { l.chosen = o.chosen; l.extra = o.extra.isEmpty ? nil : o.extra }; l.fitSelection(); return l }(), name: st.rawValue).frame(width: 200)
                        }
                    }
                }
            }.font(.system(size: 13, weight: .medium)).padding(20).background(Color(hex: g.page))
            let v = NSHostingView(rootView: view), h = NSWindow(contentRect: NSRect(origin: w.frame.origin, size: v.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            h.contentView = v; h.isReleasedWhenClosed = false; h.hasShadow = false
            h.orderFrontRegardless()
            sheet = h
        }
        // One Quick Look window that takes the shape of each file.
        for (n, f) in ["Cover", "Field guide", "Nest counts", "Tracker", "Dawn chorus", "Sunrise", "Permits.zip", "Packing"].enumerated() {
            shot("look-\(n + 1)", 1.9) {
                if n == 0 { sheet?.orderOut(nil); s.use(nil); s.data.theme = .light; s.data.accent = 1; s.data.backdrop = .acrylic; b.open(trip) }
                later(n == 0 ? 0.5 : 0) { select(f); if n == 0 { Peek.shared.toggle(b) } else { Peek.shared.follow(b) } }
            }
        }
        shot("look-9", 2.4) { b.open(iceland); later(0.5) { select("Basalt"); Peek.shared.follow(b) } }

        // With TERN_SHOTS, ends after the last one asked for.
        let only = ProcessInfo.processInfo.environment["TERN_SHOTS"].map { Set($0.split(separator: ",").map(String.init)) }
        func next(_ n: Int) {
            guard n < shots.count, only.map({ o in shots[n...].contains { o.contains($0.name) } }) ?? true else { exit(0) }
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil) }
            shots[n].set()
            later(shots[n].wait) {
                let name = shots[n].name
                if !NSApp.isActive { print("\(name): another app was in front") }
                if only?.contains(name) != false, let i = name == "styles" ? sheet.flatMap({ Pictures.photo($0, sharp: true) }) : picture(w, paper, behind, whole: name.hasPrefix("look") ? v : nil) {
                    try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: Paths.join(out, name + ".png")))
                }
                next(n + 1)
            }
        }
        later(1.5) { next(0) }
    }

    private static var sheet: NSWindow?
    /// The window and whatever is open above it, on the wallpaper and at the screen's full sharpness.
    private static func picture(_ w: NSWindow, _ paper: NSImage, _ behind: NSWindow, whole: NSRect?) -> CGImage? {
        // macOS gives a panel no place in the order; one that belongs to a window is right above it.
        func depth(_ x: NSWindow) -> Int { x.orderedIndex == .max && x.parent != nil ? 1 : -x.orderedIndex }
        let open = NSApp.windows.filter { $0.isVisible && $0 !== behind && $0.alphaValue > 0 && $0.frame.width > 40 }.sorted { ($0.level.rawValue, depth($0)) < ($1.level.rawValue, depth($1)) }
        let area = whole ?? w.frame.insetBy(dx: -52, dy: -52), scale: CGFloat = 2
        guard let g = CGContext(data: nil, width: Int(area.width * scale), height: Int(area.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.interpolationQuality = .high
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
        g.scaleBy(x: scale, y: scale)
        let fill = max(area.width / paper.size.width, area.height / paper.size.height), size = NSSize(width: paper.size.width * fill, height: paper.size.height * fill)
        paper.draw(in: NSRect(x: (area.width - size.width) / 2, y: (area.height - size.height) / 2, width: size.width, height: size.height))
        for o in open {
            guard let i = Pictures.photo(o, sharp: true) else { continue }
            g.saveGState()
            if o.hasShadow { g.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 34 * scale, color: NSColor.black.withAlphaComponent(0.42).cgColor) }
            g.draw(i, in: o.frame.offsetBy(dx: -area.minX, dy: -area.minY))
            g.restoreGState()
        }
        return g.makeImage()
    }
}
