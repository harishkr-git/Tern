// Makes the invented home folder that the pictures in the README show: swift docs/make-demo.swift <empty folder>
// Every picture is drawn here, so nothing in it belongs to anybody else.
import AppKit

let root = CommandLine.arguments[1], fm = FileManager.default
struct Dice { var s: UInt64; mutating func next(_ a: Double = 0, _ b: Double = 1) -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return a + (b - a) * Double(s >> 33) / Double(1 << 31) } }

func path(_ s: String) -> String { root + "/" + s }
func dir(_ s: String) { try! fm.createDirectory(atPath: path(s), withIntermediateDirectories: true) }
func put(_ s: String, _ d: Data) { dir((s as NSString).deletingLastPathComponent); try! d.write(to: URL(fileURLWithPath: path(s))) }
func text(_ s: String, _ t: String) { put(s, Data(t.utf8)) }
func age(_ s: String, _ days: Double) { try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -days * 86400)], ofItemAtPath: path(s)) }
func hex(_ h: String, _ a: CGFloat = 1) -> NSColor { let v = UInt32(h, radix: 16)!; return NSColor(srgbRed: CGFloat(v >> 16) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a) }

struct Scene { let name: String, w: Int, h: Int, top: String, low: String, far: String, near: String, sun: (Double, Double, Double, String)?, stars: Bool, sea: Bool, birds: Int }

func bird(_ x: Double, _ y: Double, _ s: Double, _ tilt: Double, _ c: NSColor) {
    let p = NSBezierPath()
    func at(_ a: Double, _ b: Double) -> NSPoint { NSPoint(x: x + (a * cos(tilt) - b * sin(tilt)) * s, y: y + (a * sin(tilt) + b * cos(tilt)) * s) }
    p.move(to: at(-1.5, 0.5)); p.curve(to: at(0, 0), controlPoint1: at(-1, 0.62), controlPoint2: at(-0.35, 0.4))
    p.curve(to: at(1.5, 0.62), controlPoint1: at(0.35, 0.45), controlPoint2: at(0.95, 0.75))
    p.curve(to: at(0.12, -0.2), controlPoint1: at(0.9, 0.5), controlPoint2: at(0.4, 0.2))
    p.line(to: at(0, -0.75)); p.line(to: at(-0.12, -0.2))
    p.curve(to: at(-1.5, 0.5), controlPoint1: at(-0.4, 0.2), controlPoint2: at(-0.95, 0.42)); p.close()
    c.setFill(); p.fill()
}
func draw(_ s: Scene, _ seed: UInt64) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s.w, pixelsHigh: s.h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    var d = Dice(s: seed &* 7919 &+ 17)
    for _ in 0..<5 { _ = d.next() }
    let W = Double(s.w), H = Double(s.h), U = min(W, H), shore = s.sea ? H * 0.34 : 0
    NSGradient(starting: hex(s.low), ending: hex(s.top))!.draw(in: NSRect(x: 0, y: H * 0.25, width: W, height: H * 0.75), angle: 90)
    hex(s.low).setFill(); NSRect(x: 0, y: 0, width: W, height: H * 0.25 + 1).fill()
    if s.stars { for _ in 0..<260 { NSColor.white.withAlphaComponent(d.next(0.2, 0.9)).setFill(); let q = U * d.next(0.0008, 0.0026); NSBezierPath(ovalIn: NSRect(x: d.next(0, W), y: d.next(H * 0.42, H), width: q * 2, height: q * 2)).fill() } }
    if let (x, y, q, c) = s.sun {
        let o = NSPoint(x: W * x, y: H * y), e = U * q
        NSGradient(colors: [hex(c, 0.75), hex(c, 0.22), hex(c, 0)], atLocations: [0, 0.3, 1], colorSpace: .sRGB)!.draw(fromCenter: o, radius: 0, toCenter: o, radius: e * 6, options: [])
        hex(c).blended(withFraction: 0.6, of: .white)!.setFill(); NSBezierPath(ovalIn: NSRect(x: o.x - e, y: o.y - e, width: e * 2, height: e * 2)).fill()
    }
    // Long thin clouds.
    if !s.stars { for _ in 0..<7 { let cw = W * d.next(0.2, 0.55), y = H * d.next(0.62, 0.95), x = W * d.next(-0.1, 0.8)
        NSGradient(colors: [NSColor.white.withAlphaComponent(0), NSColor.white.withAlphaComponent(d.next(0.1, 0.3)), NSColor.white.withAlphaComponent(0)])!.draw(in: NSBezierPath(ovalIn: NSRect(x: x, y: y, width: cw, height: H * d.next(0.008, 0.022))), angle: 0) } }
    // Ridges, each nearer one darker and rougher, with haze at its foot.
    let layers = 5
    for l in 0..<layers {
        let t = Double(l) / Double(layers - 1), base = shore + (H * 0.56 - shore) * (1 - t) * 0.72 + H * 0.05, amp = H * (0.10 - 0.035 * t)
        let c = hex(s.far).blended(withFraction: t, of: hex(s.near))!
        let f = (0..<7).map { (pow(1.9, Double($0)) * d.next(1.6, 2.6), d.next(0, 6.3), pow(0.52, Double($0))) }
        let p = NSBezierPath(); p.move(to: NSPoint(x: 0, y: shore))
        for x in stride(from: 0.0, through: W + 3, by: 3) { p.line(to: NSPoint(x: x, y: max(shore, base + f.reduce(0) { $0 + abs(sin(x / W * $1.0 + $1.1)) * $1.2 - $1.2 * 0.5 } * amp * 1.25))) }
        p.line(to: NSPoint(x: W + 3, y: shore)); p.close()
        NSGradient(starting: c.blended(withFraction: 0.45 * (1 - t) + 0.12, of: hex(s.low))!, ending: c)!.draw(in: p, angle: 90)
    }
    if s.sea {
        NSGradient(starting: hex(s.near).blended(withFraction: 0.25, of: hex(s.top))!, ending: hex(s.low).blended(withFraction: 0.25, of: hex(s.far))!)!.draw(in: NSRect(x: 0, y: 0, width: W, height: shore), angle: 90)
        for _ in 0..<170 { let k = pow(d.next(), 1.4), y = shore * (1 - k) - 1, gl = s.sun.map { abs(d.next(-1, 1)) * 0 + $0.0 } ?? 0.5, spread = d.next(-1, 1) * (0.05 + k * 0.5)
            let wv = W * d.next(0.02, 0.12) * (0.4 + k); (s.sun.map { hex($0.3) } ?? .white).withAlphaComponent(d.next(0.08, 0.38) * (1 - abs(spread))).setFill()
            NSBezierPath(ovalIn: NSRect(x: W * (gl + spread) - wv / 2, y: y, width: wv, height: max(1.4, U * 0.0035 * (0.5 + k)))).fill() }
    }
    for _ in 0..<s.birds { bird(W * d.next(0.15, 0.85), H * d.next(0.62, 0.9), U * d.next(0.012, 0.03), d.next(-0.3, 0.3), s.stars ? NSColor.white.withAlphaComponent(0.8) : hex(s.near, 0.9)) }
    return r
}
func jpg(_ s: String, _ r: NSBitmapImageRep) { put(s, r.representation(using: .jpeg, properties: [.compressionFactor: 0.86])!) }

let L = (2400, 1600), P = (1600, 2200), Wd = (3000, 1500), S = (2000, 2000)
func scene(_ n: String, _ z: (Int, Int), _ top: String, _ low: String, _ far: String, _ near: String, _ sun: (Double, Double, Double, String)? = nil, stars: Bool = false, sea: Bool = false, birds: Int = 0) -> Scene { Scene(name: n, w: z.0, h: z.1, top: top, low: low, far: far, near: near, sun: sun, stars: stars, sea: sea, birds: birds) }
let scenes = [
    scene("Arrival at dawn", L, "4a6fa5", "ffd9b0", "c98f8f", "23304f", (0.66, 0.5, 0.045, "ffcf8a"), sea: true, birds: 7),
    scene("Basalt shore", P, "8fb8cf", "eef3ee", "9db4bd", "1f3340", sea: true, birds: 4),
    scene("Blue hour", Wd, "14254d", "7d9fd0", "5d79b0", "0c1530", stars: true, sea: true),
    scene("Colony from the cliff", L, "68b0c9", "f4f0d6", "8dbba9", "1d4a49", (0.25, 0.74, 0.035, "fff3c4"), sea: true, birds: 14),
    scene("Evening flight", S, "7a4d8f", "ffb38a", "c46f7f", "2d1f45", (0.5, 0.52, 0.06, "ffdf9e"), sea: true, birds: 9),
    scene("Fjord mist", P, "b9cdd3", "f7f6f0", "b7c9cb", "4b6a70"),
    scene("Glacier tongue", L, "4d8fc0", "e6f4f8", "a9d2e2", "2c5c7c", sea: true),
    scene("Harbour lights", Wd, "1a1f3d", "e08a5b", "6b4a66", "14142b", (0.18, 0.44, 0.03, "ffb066"), stars: true, sea: true),
    scene("Heather slope", L, "9cc5de", "fbe8ef", "c79bbd", "4f2f56", birds: 3),
    scene("Low sun", S, "ef8f5b", "ffe3a6", "d9825c", "4b2432", (0.62, 0.5, 0.07, "fff0b8"), birds: 5),
    scene("Midnight sun", Wd, "e7785f", "ffd78c", "b9606a", "2b1d3a", (0.4, 0.42, 0.05, "fff1a8"), sea: true, birds: 6),
    scene("Moss valley", P, "8cc6c1", "f0f6d8", "95bd84", "1f4a34", (0.72, 0.8, 0.04, "fffbd6")),
    scene("Northern ridge", L, "2f5d8c", "bfe0ea", "7fa8c4", "15304d"),
    scene("Quiet bay", L, "76c2c6", "fdf1dc", "9ac7bd", "22535b", (0.8, 0.62, 0.04, "fff2c9"), sea: true, birds: 5),
    scene("Star trail camp", P, "0c1434", "46598f", "34487c", "070b1c", stars: true),
    scene("Tundra in bloom", Wd, "7fb6dd", "fff0d9", "e2a98c", "6d3a2e", birds: 8),
]
DispatchQueue.concurrentPerform(iterations: scenes.count) { i in jpg("Pictures/Iceland/\(scenes[i].name).jpg", draw(scenes[i], UInt64(i + 3))) }
for (i, s) in scenes.enumerated() { age("Pictures/Iceland/\(s.name).jpg", 9 + Double(i) * 0.4) }
// What the window stands in front of in the pictures, and a background inside it.
jpg("Pictures/Wallpaper.jpg", draw(scene("", (2880, 1800), "2f6f86", "f6d9b8", "7fb2b5", "173b4a", (0.7, 0.56, 0.04, "fff0c4"), sea: true, birds: 0), 41))

let trip = "Documents/Tern expedition"
for d in ["Drafts", "Interviews", "Maps", "Permits", "Website"] { dir("\(trip)/\(d)") }
for n in ["Blue hour", "Colony from the cliff", "Evening flight", "Glacier tongue", "Midnight sun", "Quiet bay"] { try! fm.createDirectory(atPath: path("\(trip)/Photos"), withIntermediateDirectories: true); try! fm.copyItem(atPath: path("Pictures/Iceland/\(n).jpg"), toPath: path("\(trip)/Photos/\(n).jpg")) }
try! fm.copyItem(atPath: path("Pictures/Iceland/Arrival at dawn.jpg"), toPath: path("\(trip)/Cover.jpg"))
text("\(trip)/Field guide.md", """
# Following the Arctic tern

The Arctic tern flies from **pole to pole** and back every year, and so sees more daylight than any other animal.

## Before you go

- [x] Permit for the colony
- [x] Long lens and rain cover
- [ ] Charge the recorder
- [ ] Hat with a flag, as terns dive at the highest point

## Where we count

| Place | Nests | Best time |
| --- | --- | --- |
| Basalt shore | 340 | early morning |
| Quiet bay | 125 | any |
| Glacier tongue | 60 | after rain |

> Keep to the path. The eggs look exactly like the stones around them.

""")
text("\(trip)/Packing list.txt", "Packing list\n\nTent and warm sleeping bag\nBinoculars, 10 x 42\nRecorder and spare batteries\nRain jacket\nHat with a flag\nNotebook and two pencils\n")
text("\(trip)/Nest counts.csv", "Date,Place,Nests,Chicks,Weather\n" + (1...28).map { "2026-06-\(String(format: "%02d", $0)),\(["Basalt shore", "Quiet bay", "Glacier tongue"][$0 % 3]),\([338, 124, 61][$0 % 3] + $0 % 5),\($0 * 7 % 90),\(["Clear", "Rain", "Fog", "Wind"][$0 % 4])" }.joined(separator: "\n") + "\n")
text("\(trip)/Tracker.swift", """
import Foundation

/// One bird, with the places its ring was read.
struct Tern: Identifiable {
    let id: String
    var sightings: [Sighting] = []

    /// How far it flew, in kilometres.
    var distance: Double {
        zip(sightings, sightings.dropFirst())
            .map { $0.distance(to: $1) }
            .reduce(0, +)
    }
}

struct Sighting {
    let day: Date
    let latitude, longitude: Double

    func distance(to other: Sighting) -> Double {
        let r = 6371.0, k = Double.pi / 180
        let a = sin((other.latitude - latitude) * k / 2)
        let b = sin((other.longitude - longitude) * k / 2)
        let h = a * a + cos(latitude * k) * cos(other.latitude * k) * b * b
        return 2 * r * asin(sqrt(h))
    }
}

""")
text("\(trip)/route.json", "{\"name\":\"Westfjords loop\",\"days\":9,\"stops\":[{\"place\":\"Basalt shore\",\"nights\":3},{\"place\":\"Quiet bay\",\"nights\":2},{\"place\":\"Glacier tongue\",\"nights\":3}],\"ferry\":true}")
text("\(trip)/Drafts/Chapter 1.md", "# The first egg\n\nIt was raining when we found the colony.\n")
text("\(trip)/Drafts/Chapter 2.md", "# Wings\n\nA tern weighs about as much as an apple.\n")
text("\(trip)/Interviews/Harbour master.txt", "Q: When do the terns arrive?\nA: The second week of May. You hear the colony before you see it.\n")
text("\(trip)/Permits/Colony permit.txt", "Permit to enter the colony, June 2026.\n")
text("\(trip)/Website/index.html", "<!doctype html><title>Tern expedition</title><h1>Tern expedition</h1>\n")
for i in 1...12 { let r = draw(scenes[(i * 5) % scenes.count], UInt64(100 + i)); jpg("Desktop/Camera card/DSC_0\(410 + i).jpg", r) }
// A copy with a few differences, for the two panes.
try! fm.createDirectory(atPath: path("Documents/Backup"), withIntermediateDirectories: true)
let copy = "Documents/Backup/Tern expedition"
try! fm.copyItem(atPath: path(trip), toPath: path(copy))
try! fm.removeItem(atPath: path("\(copy)/Tracker.swift")); try! fm.removeItem(atPath: path("\(copy)/Website"))
text("\(copy)/Packing list.txt", "Packing list\n\nTent\n"); text("\(copy)/Old notes.txt", "Notes from last year.\n")
let days: [(String, Double)] = [("Drafts", 2), ("Interviews", 6), ("Maps", 12), ("Permits", 30), ("Photos", 1), ("Website", 4), ("Cover.jpg", 1.2), ("Field guide.md", 0.1), ("Packing list.txt", 3), ("Nest counts.csv", 0.4), ("Tracker.swift", 2.2), ("route.json", 8)]
for (n, a) in days { age("\(trip)/\(n)", a); if n != "Field guide.md" { age("\(copy)/\(n)", n == "Packing list.txt" ? 40 : a) } }
age("\(copy)/Field guide.md", 5)
for d in ["Downloads", "Music", "Movies"] { dir(d) }
for (n, c) in [("Ferry timetable.txt", "Ferry timetable, summer.\n"), ("Tide table.csv", "Day,High,Low\nMon,06:12,12:20\n")] { text("Downloads/\(n)", c) }
