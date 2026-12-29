import AppKit
import SwiftUI

/// Where the app asks for the hand. Only noted down for the window test.
enum HandMark {
    static var kept = false
    final class V: NSView { var on = false; override func hitTest(_ p: NSPoint) -> NSView? { nil } }
    struct Spot: NSViewRepresentable {
        let on: Bool
        func makeNSView(context: Context) -> V { let v = V(); v.on = on; return v }
        func updateNSView(_ v: V, context: Context) { v.on = on }
    }
}

/// Goes through everything on show that can be clicked and looks at the pointer over it. The controls come from macOS's own list for VoiceOver, so a new one that was forgotten shows up by itself.
enum HandCheck {
    struct Control { let name: String, role: String, enabled: Bool, box: NSRect }
    private static let roles: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXLink", "AXSlider", "AXColorWell", "AXDisclosureTriangle", "AXIncrementor"]

    /// SwiftUI makes that list only while someone asks for it.
    static func listen(_ on: Bool) { (NSApp as NSObject).accessibilitySetValue(on, forAttribute: .init(rawValue: "AXEnhancedUserInterface")) }

    static func controls(_ w: NSWindow) -> [Control] {
        var found: [Control] = []
        // SwiftUI's own nodes don't say they follow the protocol, but answer the same questions.
        func ask(_ o: NSObject, _ q: String) -> Any? { o.responds(to: NSSelectorFromString(q)) ? o.value(forKey: q) : nil }
        // A text or a picture that takes clicks without saying it's a button.
        func presses(_ o: NSObject, _ role: String) -> Bool { ["AXStaticText", "AXImage", "AXGroup"].contains(role) && o.accessibilityActionNames().contains(.press) }
        func walk(_ o: NSObject, _ deep: Int) {
            // The lists set their pointer themselves; other checks see to that.
            if o is PointedView || deep > 40 { return }
            let role = ask(o, "accessibilityRole") as? String ?? ""
            if roles.contains(role) || presses(o, role), let f = (ask(o, "accessibilityFrame") as? NSValue)?.rectValue, f.width > 0 {
                let name = ["accessibilityLabel", "accessibilityTitle", "accessibilityHelp"].lazy.compactMap { ask(o, $0) as? String }.first { !$0.isEmpty } ?? "?"
                found.append(Control(name: name, role: role, enabled: ask(o, "isAccessibilityEnabled") as? Bool ?? true, box: w.convertFromScreen(f)))
            }
            if role == "AXScrollBar" { return } // its parts say they are buttons, and it's only there with some mice
            if role == "AXIncrementor" { return } // its arrows say they are off even when they work
            for c in ask(o, "accessibilityChildren") as? [NSObject] ?? [] { walk(c, deep + 1) }
        }
        if let v = w.contentView { walk(v, 0) }
        return found
    }
    /// What's wrong with the pointer in the window, if anything, and how many controls were looked at.
    static func look(_ w: NSWindow, list: NSView?) -> (seen: Int, wrong: [String]) {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let marks = w.contentView.map(all)?.compactMap { $0 as? HandMark.V }.map { ($0.on, $0.convert($0.bounds, to: nil)) } ?? [], found = controls(w)
        var wrong: [String] = []
        if let list { w.makeFirstResponder(list) }
        for c in found {
            let mid = NSPoint(x: c.box.midX, y: c.box.midY), what = "“\(c.name)” (\(c.role.dropFirst(2)) at \(Int(mid.x)),\(Int(mid.y)))"
            // The smallest one is the innermost, and that one decides.
            let hand = marks.filter { $0.1.insetBy(dx: -1, dy: -1).contains(mid) }.min { $0.1.width * $0.1.height < $1.1.width * $1.1.height }?.0 ?? false
            if hand != c.enabled { wrong.append(what + (c.enabled ? " has no hand" : " is off but has a hand")); continue }
            // Nothing else may take the hand away, least of all a list with the keyboard, which hears of every move.
            guard c.enabled, w.contentView?.bounds.contains(mid) == true else { continue }
            func move(_ x: CGFloat) {
                guard let e = NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: mid.x + x, y: mid.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
                w.sendEvent(e)
            }
            move(0)
            NSCursor.pointingHand.set()
            move(1)
            if NSCursor.current != .pointingHand { wrong.append(what + " loses its hand") }
        }
        return (found.count, wrong)
    }
}
