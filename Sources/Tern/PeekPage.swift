import AppKit
import AVFoundation
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// What Quick Look shows for one file, and the size that suits it.
struct PeekPage {
    enum Content { case loading, picture(Picture), video, song(Song), text(String, wrap: Bool), markdown(String), files([Entry]), system, note(String) }
    struct Entry { let name: String, kind: FileKind, note: String }
    struct Song { let title: String, artist: String?, cover: NSImage? }
    let item: FileItem
    var content: Content
    var size: NSSize
    /// A fact for the header, such as the dimensions or the number of pages.
    var detail: String?

    static let small = NSSize(width: 480, height: 250)
}

/// A decoded picture. It's first read as large as the screen needs; the full size follows on zooming in.
final class Picture {
    let url: URL, natural: NSSize, scale: CGFloat, tall: Bool, moving: Bool, alpha: Bool, index: Int
    var image: CGImage
    private(set) var full: Bool
    init(url: URL, natural: NSSize, fit: PictureFit, image: CGImage, moving: Bool, alpha: Bool, index: Int, full: Bool) {
        self.url = url; self.natural = natural; scale = fit.scale; tall = fit.tall; self.image = image
        self.moving = moving; self.alpha = alpha; self.index = index; self.full = full
    }
    /// A few big pixels stay sharp squares.
    var crisp: Bool { max(natural.width, natural.height) <= 128 }
    func loadFull(_ done: @escaping (CGImage) -> Void) {
        guard !full, !moving else { return }
        full = true
        let (u, n) = (url, index), side = min(max(natural.width, natural.height), 12000)
        DispatchQueue.global(qos: .userInitiated).async {
            guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = Picture.decode(s, n, side) else { return }
            DispatchQueue.main.async { self.image = i; done(i) }
        }
    }
    static func decode(_ s: CGImageSource, _ index: Int, _ side: CGFloat) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(s, index, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                       kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: Int(side)] as CFDictionary)
    }
}

/// How large a picture is shown and how large the window around it is.
struct PictureFit: Equatable {
    var scale: CGFloat, size: NSSize, tall = false
    init(_ n: NSSize, room: NSSize) {
        let least = PeekPage.small
        if n.height > n.width * 2.3, n.height > room.height, n.width > 200 {
            // A long screenshot is read from the top, at a width where its text is legible.
            let w = min(n.width, 760, room.width)
            scale = w / n.width; size = NSSize(width: max(w, least.width), height: room.height); tall = true
            return
        }
        let long = max(n.width, n.height)
        // Icons are enlarged by whole steps; everything else is at most its own size.
        scale = long < 128 ? max(1, (128 / long).rounded(.down)) : min(1, room.width / n.width, room.height / n.height)
        size = NSSize(width: max((n.width * scale).rounded(), least.width), height: max((n.height * scale).rounded(), least.height))
    }
}

enum PeekLoader {
    static let mono = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    static let inset = NSSize(width: 18, height: 16)
    private static let limit = 400_000

    /// `room` is the largest content the screen has space for; `pixels` the number of pixels on the screen's longer side.
    static func load(_ i: FileItem, room: NSSize, pixels: CGFloat, hidden: Bool) async -> PeekPage {
        func page(_ c: PeekPage.Content, _ s: NSSize, _ d: String? = nil) -> PeekPage {
            PeekPage(item: i, content: c, size: NSSize(width: min(s.width, room.width), height: min(s.height, room.height)), detail: d)
        }
        func note(_ t: String, _ d: String? = nil) -> PeekPage { page(.note(t), PeekPage.small, d) }
        func words(_ s: String, wrap: Bool) -> PeekPage {
            if s.isEmpty { return note("This file is empty.") }
            let s = s.hasSuffix("\n") ? String(s.dropLast()) : s, m = measure(s, wrap: wrap)
            return page(.text(s, wrap: m.wrap), m.size, m.whole ? Fmt.count(m.lines, "line") : nil)
        }
        let openIn = NSWorkspace.shared.urlForApplication(toOpen: i.url).map { " Open it in \(Paths.stem($0.lastPathComponent))." } ?? ""

        switch i.kind {
        case .folder:
            do {
                let all = try Lister.list(i.path).filter { hidden || !$0.hidden }
                if all.isEmpty { return note("This folder is empty.") }
                let list = Pane.sorted(all, ViewPrefs()).prefix(1000).map { PeekPage.Entry(name: $0.name, kind: $0.kind, note: $0.isDir ? "" : Fmt.size($0.size)) }
                return page(.files(list), listSize(list), Fmt.count(all.count, "item"))
            } catch { return note(error.localizedDescription) }
        case .archive where Kinds.extractable.contains(i.ext):
            let all = Ops.archiveList(i.path).prefix(5000)
            let files = all.filter { !$0.hasSuffix("/") }
            if all.isEmpty { return note("The contents of this archive can't be listed.") }
            let list = (files.isEmpty ? Array(all) : files).map { l in
                PeekPage.Entry(name: Paths.name(l), kind: l.hasSuffix("/") ? .folder : Kinds.kind(ext: Paths.ext(Paths.name(l))), note: Paths.parent(l))
            }
            return page(.files(list), listSize(list), all.count == 5000 ? nil : Fmt.count(files.count, "file"))
        case .image:
            guard let (p, s) = picture(i, room, pixels) else { return note("This picture is damaged, or in a format macOS can't read.") }
            return page(.picture(p), s, i.ext == "svg" ? nil : "\(Int(p.natural.width)) × \(Int(p.natural.height))")
        case .video:
            let a = AVURLAsset(url: i.url)
            guard (try? await a.load(.isPlayable)) == true, let t = try? await a.loadTracks(withMediaType: .video).first, let (n, turn) = try? await t.load(.naturalSize, .preferredTransform) else {
                return note("macOS can't play \(i.ext.uppercased()) videos here.\(openIn)")
            }
            let r = NSRect(origin: .zero, size: n).applying(turn).size
            guard r.width > 0, r.height > 0 else { return note("This video is damaged.") }
            let k = min(room.width / r.width, room.height / r.height, max(1, 640 / r.width))
            return page(.video, NSSize(width: max(r.width * k, PeekPage.small.width), height: max(r.height * k, PeekPage.small.height)),
                        ["\(Int(r.width)) × \(Int(r.height))", await time(a)].compactMap { $0 }.joined(separator: " · "))
        case .audio:
            let a = AVURLAsset(url: i.url)
            guard (try? await a.load(.isPlayable)) == true else { return note("macOS can't play \(i.ext.uppercased()) files here.\(openIn)") }
            let tags = (try? await a.load(.commonMetadata)) ?? []
            func tag(_ k: AVMetadataIdentifier) async -> String? {
                guard let m = AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: k).first, let s = try? await m.load(.stringValue), !s.isEmpty else { return nil }
                return s
            }
            var cover: NSImage?
            if let m = AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: .commonIdentifierArtwork).first, let d = try? await m.load(.dataValue) { cover = NSImage(data: d) }
            let by = [await tag(.commonIdentifierArtist), await tag(.commonIdentifierAlbumName)].compactMap { $0 }.joined(separator: " · ")
            let title = await tag(.commonIdentifierTitle) ?? Paths.stem(i.name)
            return page(.song(.init(title: title, artist: by.isEmpty ? nil : by, cover: cover)), NSSize(width: 480, height: 190), await time(a))
        case .pdf:
            guard let d = PDFDocument(url: i.url) else { return note("This PDF is damaged.") }
            guard !d.isLocked, let p = d.page(at: 0) else { return page(.system, NSSize(width: 560, height: 400)) }
            var s = p.bounds(for: .cropBox).size
            if p.rotation % 180 != 0 { s = NSSize(width: s.height, height: s.width) }
            guard s.width > 0, s.height > 0 else { return page(.system, NSSize(width: 700, height: room.height)) }
            // The whole first page, at most half as large again as on paper.
            let k = min((room.height - 12) / s.height, room.width / s.width, 1.5)
            return page(.system, NSSize(width: max(s.width * k, PeekPage.small.width), height: max(s.height * k + 12, PeekPage.small.height)), Fmt.count(d.pageCount, "page"))
        case .markdown:
            guard let s = text(i, sure: true) else { return note("This file isn't text.") }
            return s.isEmpty ? note("This file is empty.") : page(.markdown(s), NSSize(width: 744, height: room.height))
        case .code, .text:
            guard i.ext != "rtfd", let s = text(i, sure: true) else { return i.ext == "rtfd" ? page(.system, NSSize(width: 700, height: room.height)) : note("This file isn't text.\(openIn)") }
            return words(i.ext == "json" ? indented(s) : s, wrap: i.kind == .text)
        case .sheet where i.ext == "csv" || i.ext == "tsv":
            guard let s = text(i, sure: true) else { return page(.system, NSSize(width: 900, height: 620)) }
            return s.isEmpty ? note("This file is empty.") : page(.system, tableSize(s, i.ext == "tsv" ? "\t" : ","))
        case .document where i.ext == "rtf":
            guard let d = try? Data(contentsOf: i.url), let s = NSAttributedString(rtf: d, documentAttributes: nil) else { return note("This document is damaged.") }
            return s.length == 0 ? note("This document is empty.") : page(.system, NSSize(width: 700, height: measure(s.string, wrap: true, columns: 105).size.height))
        case .document: return page(.system, NSSize(width: 700, height: room.height))
        case .sheet: return page(.system, NSSize(width: 960, height: 620))
        case .slides: return page(.system, NSSize(width: 960, height: 620))
        case .app:
            let v = Bundle(url: i.url)?.infoDictionary?["CFBundleShortVersionString"] as? String
            return note(v.map { "Version \($0)" } ?? "Application")
        case .archive, .other:
            let type = UTType(filenameExtension: i.ext)
            if i.ext.isEmpty, let s = text(i, sure: false) { return words(s, wrap: true) }
            if let type, type.conforms(to: .vCard) || type.conforms(to: .calendarEvent) { return page(.system, NSSize(width: 480, height: 520)) }
            if i.kind == .other, let s = await thumbnail(i) {
                let k = min(1, 700 / max(s.width, 1))
                return page(.system, NSSize(width: 700, height: max(s.height * k, 320)))
            }
            if i.size < 50_000_000, !i.isDir, let s = text(i, sure: false) { return words(s, wrap: true) }
            return note("There's no preview for this kind of file.\(openIn)")
        }
    }

    private static func time(_ a: AVAsset) async -> String? {
        guard let d = try? await a.load(.duration).seconds, d.isFinite, d > 0 else { return nil }
        return clock(d)
    }
    static func clock(_ d: Double) -> String {
        let s = d.isFinite ? Int(d.rounded()) : 0
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// The size of the system's own picture of the file, or nil when it has none and would only show an icon.
    private static func thumbnail(_ i: FileItem) async -> NSSize? {
        let r = QLThumbnailGenerator.Request(fileAt: i.url, size: NSSize(width: 700, height: 700), scale: 1, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r).nsImage.size
    }

    static func picture(_ i: FileItem, _ room: NSSize, _ pixels: CGFloat) -> (Picture, NSSize)? {
        if i.ext == "svg" {
            guard let v = NSImage(contentsOf: i.url), v.size.width > 0, v.size.height > 0 else { return nil }
            // A drawing has no size of its own, so it gets a comfortable one.
            let k = 480 / max(v.size.width, v.size.height), n = NSSize(width: v.size.width * k, height: v.size.height * k), sharp = CGFloat(4)
            var r = NSRect(x: 0, y: 0, width: n.width * sharp, height: n.height * sharp)
            guard let c = CGContext(data: nil, width: max(1, Int(r.width)), height: max(1, Int(r.height)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            r.size = NSSize(width: c.width, height: c.height)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            v.draw(in: r)
            NSGraphicsContext.restoreGraphicsState()
            guard let g = c.makeImage() else { return nil }
            let f = PictureFit(n, room: room)
            return (Picture(url: i.url, natural: n, fit: f, image: g, moving: false, alpha: true, index: 0, full: true), f.size)
        }
        guard let s = CGImageSourceCreateWithURL(i.url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(s)
        func info(_ n: Int) -> (NSSize, Bool)? {
            guard let p = CGImageSourceCopyPropertiesAtIndex(s, n, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? CGFloat, let h = p[kCGImagePropertyPixelHeight] as? CGFloat, w > 0, h > 0 else { return nil }
            return ((p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 ? NSSize(width: h, height: w) : NSSize(width: w, height: h), p[kCGImagePropertyHasAlpha] as? Bool == true)
        }
        var index = CGImageSourceGetPrimaryImageIndex(s)
        // An icon file holds many sizes; the largest is the best.
        if ["ico", "icns"].contains(i.ext) { index = (0..<count).max { (info($0)?.0.width ?? 0) < (info($1)?.0.width ?? 0) } ?? 0 }
        guard let (n, alpha) = info(index) else { return nil }
        let f = PictureFit(n, room: room), long = max(n.width, n.height), side = f.tall ? min(long, 12000) : min(long, pixels)
        guard let g = Picture.decode(s, index, side) else { return nil }
        return (Picture(url: i.url, natural: n, fit: f, image: g, moving: count > 1 && ["gif", "png", "webp"].contains(i.ext), alpha: alpha, index: index, full: side >= long), f.size)
    }

    /// The start of a text file; nil when it isn't text. Unless it's `sure` to be text, it has to be clean UTF-8.
    static func text(_ i: FileItem, sure: Bool, most: Int = limit) -> String? {
        guard let f = FileHandle(forReadingAtPath: i.path) else { return nil }
        guard let d = try? f.read(upToCount: most) else { return i.size == 0 ? "" : nil }
        if d.isEmpty { return "" }
        let more = i.size > Int64(most) ? "\n…" : ""
        if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]) { return String(data: d.count % 2 == 0 ? d : d.dropLast(), encoding: .utf16).map { $0 + more } }
        if d.starts(with: Data("bplist".utf8)), let p = try? PropertyListSerialization.propertyList(from: d, format: nil), let x = try? PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0) { return String(decoding: x, as: UTF8.self) }
        if d.contains(0) { return nil }
        // The cut may fall inside a character.
        for n in 0...(more.isEmpty ? 0 : 3) { if let s = String(data: d.dropLast(n), encoding: .utf8) { return s + more } }
        return sure ? String(data: d, encoding: .windowsCP1252).map { $0 + more } ?? String(decoding: d, as: UTF8.self) + more : nil
    }

    /// The window for a text: as wide as its longest line and as high as its lines, within reason.
    static func measure(_ s: String, wrap: Bool, columns: Int? = nil) -> (size: NSSize, wrap: Bool, lines: Int, whole: Bool) {
        let char = ("0" as NSString).size(withAttributes: [.font: mono]).width, high = NSLayoutManager().defaultLineHeight(for: mono)
        var lengths = s.split(separator: "\n", omittingEmptySubsequences: false).map { $0.utf8.count == 0 ? 0 : $0.count + 3 * $0.utf8.reduce(0) { $1 == 9 ? $0 + 1 : $0 } }
        if lengths.last == 0, lengths.count > 1 { lengths.removeLast() }
        let longest = lengths.max() ?? 0, wrap = wrap || longest > 1000, extra = inset.width * 2 + 14
        let width = min(max(CGFloat(longest) * char + extra, 480), wrap ? 900 : 1100)
        let across = columns ?? max(1, Int((width - extra) / char))
        let rows = wrap ? lengths.reduce(0) { $0 + max(1, ($1 + across - 1) / across) } : lengths.count
        return (NSSize(width: width.rounded(.up), height: max(CGFloat(rows) * high + inset.height * 2 + (wrap ? 0 : 8), 160).rounded(.up)), wrap, lengths.count, !s.hasSuffix("\n…"))
    }
    private static func listSize(_ l: [PeekPage.Entry]) -> NSSize { NSSize(width: 520, height: min(max(CGFloat(l.count) * 28 + 16, 160), 560)) }
    /// The system draws a table with columns as wide as their longest cell.
    private static func tableSize(_ s: String, _ mark: Character) -> NSSize {
        var widths: [Int] = [], rows = 0
        for l in s.split(whereSeparator: \.isNewline).prefix(300) {
            rows += 1
            var n = 0, cell = 0, quoted = false
            func end() { if n < widths.count { widths[n] = max(widths[n], cell) } else { widths.append(cell) }; n += 1; cell = 0 }
            for c in l { if c == "\"" { quoted.toggle() } else if c == mark, !quoted { end() } else { cell += 1 } }
            end()
        }
        return NSSize(width: min(max(CGFloat(widths.reduce(0) { $0 + min($1, 60) }) * 6.4 + CGFloat(widths.count) * 14 + 24, 480), 1200), height: min(max(CGFloat(rows) * 23.5 + 16, 200), 640))
    }

    /// JSON squeezed onto one line is spread out so it can be read; the order of its keys stays.
    static func indented(_ s: String) -> String {
        let c = Array(s.trimmingCharacters(in: .whitespacesAndNewlines))
        guard c.count > 40, !c.contains(where: \.isNewline) else { return s }
        var out = "", depth = 0, quoted = false, escaped = false, n = 0
        func line() { out += "\n" + String(repeating: "  ", count: depth) }
        while n < c.count {
            let x = c[n]
            n += 1
            if quoted {
                out.append(x)
                if escaped { escaped = false } else if x == "\\" { escaped = true } else if x == "\"" { quoted = false }
                continue
            }
            switch x {
            case "\"": quoted = true; out.append(x)
            case "{", "[":
                while n < c.count, c[n] == " " { n += 1 }
                out.append(x)
                if n < c.count, c[n] == "}" || c[n] == "]" { out.append(c[n]); n += 1 } else { depth += 1; line() }
            case "}", "]": depth = max(0, depth - 1); line(); out.append(x)
            case ",": out.append(x); line()
            case ":": out += ": "
            case " ", "\t": break
            default: out.append(x)
            }
        }
        return out
    }
}
