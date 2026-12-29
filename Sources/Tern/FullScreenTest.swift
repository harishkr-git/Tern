import AppKit

/// Takes a window into full screen and back, with a picture of the real screen each time: `Tern --full-screen-test <folder> <out>`.
/// In full screen macOS puts a window's toolbar in a strip of its own, which once lay over the top bar.
enum FullScreenTest {
    static func start(folder: String, out: String) {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        CrashNote.install()
        // Whatever happens, the process ends.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { print("FAIL  took too long"); exit(2) }
        App.shared.rebuildMenu()
        let w = App.shared.openWindow(tabs: [[folder]]).window!
        NSApp.activate(ignoringOtherApps: true)
        var good = true
        func later(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
        func check(_ name: String, _ ok: Bool) { print((ok ? "ok    " : "FAIL  ") + name); good = good && ok }
        func shoot(_ name: String, _ o: NSWindow) {
            guard let i = Pictures.photo(o, sharp: true) else { return check("a picture of \(name)", false) }
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: Paths.join(out, name + ".png")))
        }
        /// Anything of ours lying over the top bar.
        func covering() -> [NSWindow] {
            let bar = NSRect(x: w.frame.minX, y: w.frame.maxY - 44, width: w.frame.width, height: 44)
            return NSApp.windows.filter { $0 !== w && $0.isVisible && $0.alphaValue > 0 && $0.frame.intersects(bar) }
        }
        later(1) {
            shoot("before", w)
            let frame = w.frame
            w.toggleFullScreen(nil)
            later(2.5) {
                check("the window is in full screen", w.styleMask.contains(.fullScreen))
                let over = covering()
                check("nothing covers the top bar \(over.map { "\(type(of: $0)) \($0.frame)" })", over.isEmpty)
                shoot("full", w)
                for (n, o) in over.enumerated() { shoot("over \(n + 1)", o) }
                w.toggleFullScreen(nil)
                later(2.5) {
                    check("the window is back as it was", !w.styleMask.contains(.fullScreen) && w.frame == frame)
                    check("the window buttons have their place again", w.toolbar?.isVisible == true)
                    shoot("after", w)
                    exit(good ? 0 : 1)
                }
            }
        }
    }
}
