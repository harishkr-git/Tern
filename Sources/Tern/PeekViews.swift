import AVKit
import Quartz
import SwiftUI

struct PeekContent: View {
    let page: PeekPage
    var body: some View {
        switch page.content {
        case .loading: ProgressView().controlSize(.small)
        case .picture(let p): PictureView(picture: p, ideal: page.size)
        case .video, .system: SystemPreview(path: page.item.path)
        case .song(let s): SongView(song: s, url: page.item.url)
        case .text(let t, let wrap): TextPage(text: t, wrap: wrap)
        case .markdown(let t): ScrollView { MarkdownPage(source: t) }.background(Theme.card)
        case .files(let l):
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(l.enumerated()), id: \.offset) { _, e in
                        HStack(spacing: 9) {
                            Image(nsImage: Theme.icon(e.kind, size: 14)).frame(width: 20)
                            Text(e.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                            Spacer(minLength: 12)
                            Text(e.note).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.head)
                        }.padding(.horizontal, 16).frame(height: 28)
                    }
                }.padding(.vertical, 8)
            }
        case .note(let t):
            VStack(spacing: 6) {
                if page.item.browsable { Image(nsImage: Theme.icon(.folder, size: 72)).frame(height: 96) }
                else { Image(nsImage: NSWorkspace.shared.icon(forFile: page.item.path)).resizable().frame(width: 96, height: 96) }
                Text(page.item.name).font(.system(size: 14, weight: .semibold)).lineLimit(2).padding(.top, 6)
                Text(t).font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
            }.multilineTextAlignment(.center).padding(20)
        }
    }
}

struct MarkdownPage: View {
    let source: String
    var body: some View { MarkdownView(source: source).frame(maxWidth: 680, alignment: .leading).padding(32).frame(maxWidth: .infinity) }
    /// The height at the given width. A long text fills any screen, so it isn't measured.
    static func height(_ s: String, width: CGFloat) -> CGFloat? {
        s.utf8.count > 12_000 ? nil : NSHostingController(rootView: MarkdownPage(source: s)).sizeThatFits(in: NSSize(width: width, height: 100_000)).height
    }
}

struct SongView: View {
    let song: PeekPage.Song
    let url: URL
    @State private var player: AVPlayer?
    @State private var at = 0.0
    @State private var length = 0.0
    @State private var playing = false
    @State private var dragging = false
    private let clock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                Group {
                    if let c = song.cover { Image(nsImage: c).resizable().scaledToFill() }
                    else { Image(systemName: "music.note").font(.system(size: 34)).foregroundStyle(tint).frame(maxWidth: .infinity, maxHeight: .infinity).background(tint.opacity(0.14)) }
                }.frame(width: 92, height: 92).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                    if let a = song.artist { Text(a).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                IconButton(symbol: playing ? "pause.fill" : "play.fill", help: playing ? "Pause" : "Play", size: 15) { toggle() }
                Text(PeekLoader.clock(at)).frame(width: 40, alignment: .trailing)
                Slider(value: $at, in: 0...max(length, 0.1)) { on in dragging = on; if !on { player?.seek(to: CMTime(seconds: at, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) } }
                    .controlSize(.small).tint(Theme.accent).modifier(Clickable()).accessibilityLabel("Position")
                Text(PeekLoader.clock(length)).frame(width: 40, alignment: .leading)
            }.font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 20).frame(maxWidth: 640)
        .onAppear { player = AVPlayer(url: url); player?.play(); playing = true }
        .onDisappear { player?.pause(); player = nil }
        .onReceive(clock) { _ in
            guard let p = player, let i = p.currentItem else { return }
            if i.duration.seconds.isFinite { length = i.duration.seconds }
            if !dragging { at = min(p.currentTime().seconds, max(length, 0.1)) }
            playing = p.rate > 0
        }
    }
    private var tint: Color { Color(nsColor: Theme.tint(.audio)) }
    private func toggle() {
        guard let p = player else { return }
        if p.rate > 0 { p.pause() } else { if length > 0, p.currentTime().seconds >= length - 0.2 { p.seek(to: .zero) }; p.play() }
        playing = p.rate > 0
    }
}

/// Plain text in the system's text view, which stays quick with long files.
struct TextPage: NSViewRepresentable {
    let text: String
    let wrap: Bool
    func makeNSView(context: Context) -> NSScrollView {
        let s = FromTop(), t = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        s.documentView = t
        s.hasVerticalScroller = true
        t.autoresizingMask = [.width]
        t.isVerticallyResizable = true
        t.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        t.isEditable = false
        t.isRichText = false
        t.layoutManager?.allowsNonContiguousLayout = true
        t.textContainerInset = NSSize(width: PeekLoader.inset.width - 5, height: PeekLoader.inset.height)
        s.autohidesScrollers = true
        if !wrap {
            s.hasHorizontalScroller = true
            t.isHorizontallyResizable = true
            t.textContainer?.widthTracksTextView = false
            t.textContainer?.size = t.maxSize
        }
        let p = NSMutableParagraphStyle()
        p.tabStops = []
        p.defaultTabInterval = ("0000" as NSString).size(withAttributes: [.font: PeekLoader.mono]).width
        t.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [.font: PeekLoader.mono, .paragraphStyle: p, .foregroundColor: Theme.nsText]))
        if !wrap { t.autoresizingMask = [] }
        s.hold()
        t.backgroundColor = NSColor(Theme.card)
        s.backgroundColor = t.backgroundColor
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {}
    /// While its window changes size, the text view scrolls to its first letter and loses the margin. Until then it's held at the corner.
    private final class FromTop: NSScrollView {
        private let born = Date()
        private var used = false
        func hold() {
            contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: contentView)
        }
        override func scrollWheel(with e: NSEvent) { used = true; super.scrollWheel(with: e) }
        @objc private func moved() {
            guard !used, Date().timeIntervalSince(born) < 0.6, contentView.bounds.origin != .zero else { return }
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
        }
    }
}

struct SystemPreview: NSViewRepresentable {
    let path: String
    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal)!
        v.shouldCloseWithWindow = false
        v.autostarts = true
        v.previewItem = URL(fileURLWithPath: path) as NSURL
        return v
    }
    func updateNSView(_ v: QLPreviewView, context: Context) {}
    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}

/// A picture that fits the window. Pinch or double-click to zoom, drag or scroll to look around.
struct PictureView: NSViewRepresentable {
    let picture: Picture
    let ideal: NSSize
    func makeNSView(context: Context) -> Canvas { Canvas(picture, ideal) }
    func updateNSView(_ v: Canvas, context: Context) {}
    static func dismantleNSView(_ v: Canvas, coordinator: ()) { v.ended = true }

    final class Canvas: NSScrollView {
        private let picture: Picture, ideal: NSSize, sheet = NSView(), image = CALayer()
        private var last = NSSize.zero, zoomed = false, grab: NSPoint?
        private(set) var fit: CGFloat = 1
        var isZoomed: Bool { zoomed }
        var ended = false

        init(_ p: Picture, _ i: NSSize) {
            picture = p; ideal = i
            super.init(frame: .zero)
            drawsBackground = false
            contentView = Middle()
            contentView.drawsBackground = false
            sheet.frame = NSRect(origin: .zero, size: p.natural)
            sheet.layer = CALayer()
            sheet.wantsLayer = true
            image.frame = sheet.bounds
            image.contents = p.image
            image.minificationFilter = .trilinear
            if p.crisp { image.magnificationFilter = .nearest }
            sheet.layer?.addSublayer(image)
            documentView = sheet
            allowsMagnification = true
            hasVerticalScroller = true; hasHorizontalScroller = true
            autohidesScrollers = true; scrollerStyle = .overlay
            setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel(p.url.lastPathComponent)
            NotificationCenter.default.addObserver(self, selector: #selector(pinched), name: NSScrollView.didEndLiveMagnifyNotification, object: self)
            if p.moving {
                CGAnimateImageAtURLWithBlock(p.url as CFURL, nil) { [weak self] _, frame, stop in
                    guard let self, !self.ended else { stop.pointee = true; return }
                    self.put(frame)
                }
            }
        }
        required init?(coder: NSCoder) { nil }
        private func put(_ i: CGImage) { CATransaction.begin(); CATransaction.setDisableActions(true); image.contents = i; CATransaction.commit() }

        override func layout() { super.layout(); if bounds.size != last { last = bounds.size; if !zoomed { refit() } } }
        private func refit() {
            let n = picture.natural, v = bounds.size
            guard v.width > 0, v.height > 0 else { return }
            // In a window made larger by hand the picture grows with it.
            let larger = !Peek.shared.sizing && (v.width > ideal.width + 1 || v.height > ideal.height + 1)
            fit = picture.tall ? min(picture.scale, v.width / n.width) : min(v.width / n.width, v.height / n.height, larger ? .infinity : picture.scale)
            // The lower limit may never pass the upper one, not even in between.
            minMagnification = 0.001
            maxMagnification = max(8, fit * 4)
            minMagnification = min(fit, v.height / n.height)
            magnification = fit
            if picture.tall { contentView.scroll(to: NSPoint(x: 0, y: n.height - v.height / fit)); reflectScrolledClipView(contentView) }
            if picture.alpha { sheet.layer?.backgroundColor = Canvas.squares(8 / fit) }
        }
        /// Light and dark squares show where a picture is see-through.
        private static func squares(_ side: CGFloat) -> CGColor {
            let i = NSImage(size: NSSize(width: side * 2, height: side * 2), flipped: false) { r in
                (Theme.dark ? NSColor(white: 0.20, alpha: 1) : .white).setFill(); r.fill()
                (Theme.dark ? NSColor(white: 0.26, alpha: 1) : NSColor(white: 0.90, alpha: 1)).setFill()
                NSRect(x: 0, y: 0, width: side, height: side).fill(); NSRect(x: side, y: side, width: side, height: side).fill()
                return true
            }
            return NSColor(patternImage: i).cgColor
        }
        @objc private func pinched() { zoomed = abs(magnification - fit) > fit * 0.02; if zoomed { sharpen() } }
        private func sharpen() { picture.loadFull { [weak self] in self?.put($0) } }
        /// Between fitting the window and the picture's own size, or twice the size when it already has that.
        func toggleZoom(at p: NSPoint) {
            zoomed.toggle()
            if zoomed { sharpen() }
            animator().setMagnification(zoomed ? (fit < 0.8 ? 1 : fit * 2) : fit, centeredAt: p)
        }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with e: NSEvent) {
            if e.clickCount == 2 { grab = nil; toggleZoom(at: contentView.convert(e.locationInWindow, from: nil)) } else { grab = e.locationInWindow }
        }
        override func mouseDragged(with e: NSEvent) {
            guard let g = grab else { return }
            let p = e.locationInWindow, o = contentView.bounds.origin
            grab = p
            contentView.scroll(to: contentView.constrainBoundsRect(NSRect(origin: NSPoint(x: o.x - (p.x - g.x) / magnification, y: o.y - (p.y - g.y) / magnification), size: contentView.bounds.size)).origin)
            reflectScrolledClipView(contentView)
        }
        override func mouseUp(with e: NSEvent) { grab = nil }
    }
    /// Keeps a picture smaller than the window in the middle.
    private final class Middle: NSClipView {
        override func constrainBoundsRect(_ b: NSRect) -> NSRect {
            var r = super.constrainBoundsRect(b)
            guard let d = documentView?.frame else { return r }
            if r.width > d.width { r.origin.x = (d.width - r.width) / 2 }
            if r.height > d.height { r.origin.y = (d.height - r.height) / 2 }
            return r
        }
    }
}
