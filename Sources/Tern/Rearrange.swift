import SwiftUI

/// A grid whose tiles are dragged to change their order. The tile follows the pointer, the others make room, and an outlined gap shows where it goes. Away from the grid, or with Esc, it returns to its place.
struct Rearrange<Tile: View>: View {
    let items: [String]
    let columns: [GridItem]
    let gap: CGSize
    /// How many tiles fit beside each other in a grid of this width.
    let across: (CGFloat) -> Int
    /// What lies behind a lifted tile, so the ones it passes don't shine through.
    let fill: Color
    let save: ([String]) -> Void
    /// The tile; true for the one under the pointer, which needs no menu and takes no drops.
    @ViewBuilder let tile: (String, Bool) -> Tile

    @State private var order: [String]?
    @State private var held: String?
    @State private var spot = CGPoint.zero
    @State private var grab = CGSize.zero
    @State private var size = CGSize.zero
    @State private var lifted = false
    /// Esc was pressed, and the button is still down.
    @State private var given = false
    @State private var keys: Any?
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var still

    private var shown: [String] { order ?? items }
    private var wide: Int { max(1, across(size.width)) }
    private var cell: CGSize {
        let rows = CGFloat((shown.count + wide - 1) / wide), n = CGFloat(wide)
        return CGSize(width: max(1, (size.width - gap.width * (n - 1)) / n), height: max(1, (size.height - gap.height * (rows - 1)) / max(rows, 1)))
    }
    private func corner(_ n: Int) -> CGPoint { CGPoint(x: CGFloat(n % wide) * (cell.width + gap.width), y: CGFloat(n / wide) * (cell.height + gap.height)) }
    private var slide: Animation? { still ? nil : .spring(response: 0.32, dampingFraction: 0.82) }

    var body: some View {
        LazyVGrid(columns: columns, spacing: gap.height) {
            ForEach(shown, id: \.self) { p in
                tile(p, false).opacity(held == p ? 0 : 1)
                    .background { if held == p { hole } }
                    .highPriorityGesture(DragGesture(minimumDistance: 5, coordinateSpace: .named(space)).onChanged { drag(p, $0) }.onEnded { _ in drop(p) })
            }
        }
        .coordinateSpace(.named(space))
        .background { GeometryReader { g in Color.clear.onAppear { size = g.size }.onChange(of: g.size) { size = $1 } } }
        .overlay(alignment: .topLeading) {
            if let held {
                tile(held, true).frame(width: cell.width, height: cell.height)
                    .background(RoundedRectangle(cornerRadius: 8).fill(fill))
                    .scaleEffect(lifted && !still ? 1 + min(0.07, 7 / cell.width) : 1).shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: 9, y: 4)
                    .offset(x: spot.x, y: spot.y).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .zIndex(held == nil ? 0 : 1)
        .onChange(of: items) { if held != nil, Set(items) != Set(shown) { stop() } }
        .onDisappear { stop() }
    }
    private var hole: some View {
        RoundedRectangle(cornerRadius: 7).fill(Theme.accent.opacity(0.14))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))).padding(1)
    }

    private func drag(_ p: String, _ g: DragGesture.Value) {
        guard !given else { return }
        if held != p || !lifted {
            guard let n = shown.firstIndex(of: p) else { return }
            let c = corner(n)
            grab = CGSize(width: g.startLocation.x - c.x, height: g.startLocation.y - c.y)
            order = shown
            held = p
            spot = c
            withAnimation(slide) { lifted = true }
            if keys == nil { keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in if e.keyCode == 53 { given = true; settle(items); return nil }; return e } }
        }
        spot = CGPoint(x: g.location.x - grab.width, y: g.location.y - grab.height)
        let next = place(p)
        if next != order { withAnimation(slide) { order = next } }
    }
    /// The order with the tile at the place its middle is over.
    private func place(_ p: String) -> [String] {
        let mid = CGPoint(x: spot.x + cell.width / 2, y: spot.y + cell.height / 2)
        guard CGRect(origin: .zero, size: size).insetBy(dx: -cell.width / 2, dy: -cell.height * 0.8).contains(mid) else { return items }
        let x = min(max(Int(mid.x / (cell.width + gap.width)), 0), wide - 1), y = max(Int(mid.y / (cell.height + gap.height)), 0)
        var l = items.filter { $0 != p }
        l.insert(p, at: min(y * wide + x, l.count))
        return l
    }
    private func drop(_ p: String) {
        if given { given = false } else if held == p, let order { settle(order) }
    }
    /// The tile glides into its gap, and only then takes its place in the grid again.
    private func settle(_ final: [String]) {
        guard let p = held, let n = final.firstIndex(of: p) else { stop(); return }
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        if final != items { save(final) }
        withAnimation(slide ?? .linear(duration: 0.01)) { order = final; spot = corner(n); lifted = false } completion: {
            if held == p, !lifted { held = nil; order = nil } // not if it has been picked up again
        }
    }
    private func stop() {
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil; held = nil; order = nil; lifted = false
    }
}

/// Blocks of any height below each other, dragged to change their order as in `Rearrange`. The list scrolls along when a block is held near its top or bottom edge.
struct RearrangeStack<Block: View>: View {
    let items: [String]
    let gap: CGFloat
    /// What lies behind a lifted block.
    let fill: Color
    let line: Color
    let save: ([String]) -> Void
    @ViewBuilder let block: (String) -> Block

    @State private var order: [String]?
    @State private var held: String?
    /// The pointer, and the lifted block's top.
    @State private var pointer = CGPoint.zero
    @State private var top: CGFloat = 0
    @State private var grab: CGFloat = 0
    @State private var heights: [String: CGFloat] = [:]
    @State private var width: CGFloat = 1
    @State private var over: String?
    @State private var lifted = false
    @State private var given = false
    @State private var keys: Any?
    @State private var clock: Timer?
    @State private var scroll = ScrollFinder.Box()
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var still

    private var shown: [String] { order ?? items }
    private var slide: Animation? { still ? nil : .spring(response: 0.32, dampingFraction: 0.82) }
    private func start(of p: String, in l: [String]) -> CGFloat { l.prefix { $0 != p }.reduce(0) { $0 + (heights[$1] ?? 0) + gap } }

    var body: some View {
        VStack(spacing: gap) {
            ForEach(shown, id: \.self) { p in
                block(p).opacity(held == p ? 0 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { GeometryReader { g in Color.clear.onAppear { heights[p] = g.size.height; width = g.size.width }.onChange(of: g.size) { heights[p] = $1.height; width = $1.width } } }
                    .background { if held == p { hole } else if held == nil, over == p { RoundedRectangle(cornerRadius: 7).fill(line.opacity(0.45)) } }
                    .overlay(alignment: .bottom) { if p != shown.last { line.frame(height: 1).padding(.horizontal, 4).offset(y: (gap + 1) / 2) } }
                    .contentShape(Rectangle().inset(by: -gap / 2)) // the space between two blocks belongs to them as well
                    .onHover { if $0 { over = p } else if over == p { over = nil } }
                    .highPriorityGesture(DragGesture(minimumDistance: 5, coordinateSpace: .named(space)).onChanged { drag(p, $0) }.onEnded { _ in drop(p) })
            }
        }
        .coordinateSpace(.named(space))
        .background(ScrollFinder(box: scroll))
        .overlay(alignment: .top) {
            if let held {
                block(held).frame(maxWidth: .infinity, alignment: .leading).frame(height: heights[held])
                    .background(RoundedRectangle(cornerRadius: 8).fill(fill))
                    .scaleEffect(lifted && !still ? 1 + 7 / width : 1).shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: 9, y: 4)
                    .offset(y: top).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onChange(of: items) { if held != nil, Set(items) != Set(shown) { stop() } }
        .onDisappear { stop() }
    }
    private var hole: some View {
        RoundedRectangle(cornerRadius: 7).fill(Theme.accent.opacity(0.14))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
    }

    private func drag(_ p: String, _ g: DragGesture.Value) {
        guard !given else { return }
        if held != p || !lifted {
            top = start(of: p, in: shown)
            grab = g.startLocation.y - top
            order = shown
            held = p
            withAnimation(slide) { lifted = true }
            if keys == nil { keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in if e.keyCode == 53 { given = true; settle(items); return nil }; return e } }
            clock?.invalidate()
            let t = Timer(timeInterval: 1 / 60, repeats: true) { _ in follow() }
            RunLoop.main.add(t, forMode: .common)
            clock = t
        }
        pointer = g.location
        move()
    }
    private func move() {
        guard let p = held else { return }
        top = pointer.y - grab
        let next = place(p)
        if next != order { withAnimation(slide) { order = next } }
    }
    /// A block changes places with its neighbor once it covers half of that one, however tall the two are.
    private func place(_ p: String) -> [String] {
        guard pointer.x > -40, pointer.x < width + 60 else { return items }
        var l = items.filter { $0 != p }, y: CGFloat = 0, n = 0
        for o in l {
            let h = heights[o] ?? 0
            if top <= y + h / 2 { break }
            y += h + gap
            n += 1
        }
        l.insert(p, at: n)
        return l
    }
    private func follow() {
        guard held != nil, lifted, let s = scroll.view?.enclosingScrollView, let d = s.documentView, let v = scroll.view else { return }
        let clip = s.contentView, at = clip.convert(v.convert(NSPoint(x: 0, y: v.isFlipped ? pointer.y : v.bounds.height - pointer.y), to: nil), from: nil).y, seen = clip.bounds, edge: CGFloat = 32
        let into = at < seen.minY + edge ? at - seen.minY - edge : at > seen.maxY - edge ? at - seen.maxY + edge : 0
        guard into != 0 else { return }
        let y = min(max(seen.minY + max(-1, min(1, into / edge)) * 9, 0), max(0, d.frame.height - seen.height)), by = y - seen.minY
        guard abs(by) > 0.1 else { return }
        clip.scroll(to: NSPoint(x: seen.minX, y: y))
        s.reflectScrolledClipView(clip)
        pointer.y += by
        move()
    }
    private func drop(_ p: String) {
        if given { given = false } else if held == p, let order { settle(order) }
    }
    /// The block glides into its gap, and only then takes its place again.
    private func settle(_ final: [String]) {
        guard let p = held else { stop(); return }
        letGo()
        if final != items { save(final) }
        withAnimation(slide ?? .linear(duration: 0.01)) { order = final; top = start(of: p, in: final); lifted = false } completion: {
            if held == p, !lifted { held = nil; order = nil }
        }
    }
    private func letGo() {
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        clock?.invalidate(); clock = nil
    }
    private func stop() { letGo(); held = nil; order = nil; lifted = false }
}
/// Finds the scroll view around a SwiftUI view.
private struct ScrollFinder: NSViewRepresentable {
    final class Box { weak var view: NSView? }
    let box: Box
    func makeNSView(context: Context) -> NSView { let v = NSView(); box.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { box.view = v }
}
