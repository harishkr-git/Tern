import AppKit
import SwiftUI

/// Tern's own question window, in place of the system's alert. It waits for an answer, as the alert did.
enum Dialog {
    struct Answer { let button: Int; let text: String; let checked: Bool }

    /// The first of `buttons` is the main one, for Return; Esc stands for the last unless `escape` says otherwise. Returns the number of the button that was chosen.
    static func run(_ title: String, _ text: String = "", symbol: String = "questionmark.circle", buttons: [String], critical: Bool = false,
                    field: String? = nil, check: String? = nil, escape: Int? = nil, over parent: NSWindow? = nil) -> Answer {
        let state = DialogState(text: field ?? "")
        let view = DialogView(state: state, title: title, note: text, symbol: symbol, buttons: buttons, critical: critical, hasField: field != nil, check: check) {
            NSApp.stopModal(withCode: .init($0))
        }
        let parent = parent ?? App.shared.activeBrowser?.window
        let host = NSHostingView(rootView: view)
        let p = DialogPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        let away = escape ?? buttons.count - 1
        p.away = away
        p.state = state
        p.hasField = field != nil
        p.title = title
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false // the card draws its own
        p.isReleasedWhenClosed = false
        p.appearance = parent?.appearance ?? NSAppearance(named: Theme.dark ? .darkAqua : .aqua)
        p.contentView = host
        if let f = parent?.frame { p.setFrameOrigin(NSPoint(x: (f.midX - p.frame.width / 2).rounded(), y: (f.midY - p.frame.height / 2 + 40).rounded())) } else { p.center() }
        NSCursor.arrow.set()
        let code = NSApp.runModal(for: p).rawValue
        p.orderOut(nil)
        parent?.makeKeyAndOrderFront(nil)
        return Answer(button: buttons.indices.contains(code) ? code : away, text: state.text, checked: state.checked)
    }

    private final class DialogPanel: NSPanel {
        var away = 0, hasField = false
        var state: DialogState?
        private var pressed: Int?
        override var canBecomeKey: Bool { true }
        override func sendEvent(_ e: NSEvent) {
            if e.type == .keyDown {
                if e.keyCode == 53 { NSApp.stopModal(withCode: .init(away)); return }
                if e.keyCode == 36 || e.keyCode == 76 { if !e.isARepeat { NSApp.stopModal(withCode: .init(0)) }; return }
            }
            // SwiftUI holds back clicks in here while the button that asked the question is still at work, so the panel answers them itself.
            if e.type == .leftMouseDown { pressed = button(e); if pressed != nil { return } }
            if e.type == .leftMouseUp, let n = pressed {
                pressed = nil
                if button(e) == n { NSApp.stopModal(withCode: .init(n)) }
                return
            }
            super.sendEvent(e)
        }
        private func button(_ e: NSEvent) -> Int? {
            let at = CGPoint(x: e.locationInWindow.x, y: frame.height - e.locationInWindow.y)
            return state?.boxes.first { $0.value.contains(at) }?.key
        }
        /// Shortcuts of the window behind must not act while a question is open; a text field keeps its editing keys.
        override func performKeyEquivalent(with e: NSEvent) -> Bool { hasField ? super.performKeyEquivalent(with: e) : true }
    }
}

fileprivate final class DialogState: ObservableObject {
    @Published var text: String
    @Published var checked = false
    /// Where the buttons are, from the panel's top left.
    var boxes: [Int: CGRect] = [:]
    init(text: String) { self.text = text }
}

private struct DialogView: View {
    @ObservedObject var state: DialogState
    let title: String, note: String, symbol: String
    let buttons: [String]
    let critical: Bool, hasField: Bool
    let check: String?
    let choose: (Int) -> Void
    @FocusState private var typing: Bool
    var body: some View {
        let tint = critical ? Color(nsColor: Theme.pick("be2c30", "e74a4b")) : Theme.accent
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(tint).frame(width: 40, height: 40).background(Circle().fill(tint.opacity(0.15)))
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    if !note.isEmpty { Text(note).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
                    if hasField {
                        TextField("", text: $state.text).textFieldStyle(.plain).font(.system(size: 13)).focused($typing)
                            .padding(.horizontal, 9).frame(height: 30).background(RoundedRectangle(cornerRadius: 6).fill(Theme.field))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.accent.opacity(0.7), lineWidth: 1.5)).padding(.top, 6)
                    }
                    if let check { Toggle(check, isOn: $state.checked).toggleStyle(.checkbox).modifier(Clickable()).font(.system(size: 12.5)).padding(.top, 6) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ForEach(Array(buttons.enumerated().reversed()), id: \.offset) { n, t in DialogButton(title: t, fill: n == 0 ? tint : nil) { choose(n) }.background(GeometryReader { g in let _ = state.boxes[n] = g.frame(in: .global); Color.clear }) }
            }
        }
        .padding(20).frame(width: 420).foregroundStyle(Theme.text)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card).shadow(color: .black.opacity(0.35), radius: 16, y: 6))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
        .padding(28)
        .onAppear { typing = hasField }
    }
}
private struct DialogButton: View {
    let title: String
    let fill: Color?
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: fill == nil ? .regular : .semibold)).padding(.horizontal, 16).frame(minWidth: 78).frame(height: 30)
                .foregroundStyle(fill == nil ? Theme.text : .white)
                .background(RoundedRectangle(cornerRadius: 6).fill(fill ?? Theme.raised)).brightness(over ? 0.06 : 0)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(fill == nil ? Theme.line : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(Clickable()).focusable(false).onHover { over = $0 }
    }
}
