import AppKit
import SwiftUI

/// Every theme in one place, each as a small window in its colors, with the person's changes. One of them is always the chosen one.
struct LookGallery: View {
    @ObservedObject var settings = Settings.shared
    var body: some View {
        let d = settings.data, darkKey = Looks.darkKey(d), light = Looks.shown("light", d)!, dark = Looks.shown(darkKey, d)!
        VStack(alignment: .leading, spacing: 14) {
            group("Standard") {
                ForEach(ThemeMode.allCases, id: \.self) { m in
                    tile(m.rawValue, m == .system ? "Light or dark, as your Mac is" : m.rawValue, on: d.look == nil && d.theme == m, keys: m == .light ? ["light"] : m == .dark ? [darkKey] : []) { settings.use(nil); settings.data.theme = m } sample: {
                        if m == .system { LookSample(look: light).overlay(LookSample(look: dark).mask(HStack(spacing: 0) { Color.clear; Color.black })) } else { LookSample(look: m == .dark ? dark : light) }
                    }
                }
            }
            group("Color") {
                ForEach(Looks.all) { l in
                    let now = l.id == Looks.skylight ? Looks.skylight + "-" + Looks.phases[Looks.phase(Looks.hour())] : l.id
                    tile(l.name, l.note, on: d.look == l.id, keys: Looks.keys(l.id)) { settings.use(l.id) } sample: { LookSample(look: Looks.shown(now, d) ?? l) }
                }
            }
        }.padding(.top, 10)
    }
    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], alignment: .leading, spacing: 10, content: c)
        }.accessibilityElement(children: .contain).accessibilityLabel("\(title) themes")
    }
    @ViewBuilder private func tile<C: View>(_ name: String, _ note: String, on: Bool, keys: [String], _ pick: @escaping () -> Void, @ViewBuilder sample: () -> C) -> some View {
        let changed = settings.isChanged(keys)
        let button = Button(action: pick) {
            VStack(spacing: 5) {
                sample().frame(height: 54).clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line))
                    .overlay(alignment: .bottomTrailing) {
                        if on { Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(Theme.card, Theme.text).font(.system(size: 15)).padding(4) }
                    }
                    .padding(3).overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Theme.text : .clear, lineWidth: 2))
                HStack(spacing: 4) {
                    Text(name).font(.system(size: 11.5, weight: on ? .semibold : .regular)).lineLimit(1)
                    if changed { Image(systemName: "pencil").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Theme.secondary) }
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(Clickable()).help(changed ? note + " Changed by you." : note).accessibilityLabel(changed ? "\(name), changed" : name).accessibilityAddTraits(on ? .isSelected : [])
        if changed { button.contextMenu { Button("Reset to Default…") { settings.askToReset(keys, name) } } } else { button }
    }
}
struct LookSample: View {
    let look: Look
    private func line(_ c: String, _ w: CGFloat) -> some View { Capsule().fill(Color(hex: c)).frame(width: w, height: 4) }
    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                SidePaint(look: look)
                if look.sidePattern != .none { SideTexture(look: look) }
                VStack(alignment: .leading, spacing: 5) { ForEach(Array([20.0, 14, 18, 12].enumerated()), id: \.offset) { n, w in line(look.head(n), w) } }.opacity(0.85).padding(.leading, 8).padding(.top, 18)
                if let t = look.top { Color(hex: t).frame(height: 11) }
            }.frame(width: 38)
            ZStack(alignment: .topLeading) {
                Color(hex: look.page)
                if look.pagePattern != .none { PageTexture(look: look) }
                VStack(alignment: .leading, spacing: 5) {
                    line(look.folder, 40)
                    line(look.kinds[0], 30)
                    Canvas { c, s in
                        var l = look
                        if l.style == .soft { l.style = .solid } // too faint to see at this size
                        c.withCGContext { Mark.draw($0, CGRect(origin: .zero, size: s), radius: 2, flipped: true, look: l) }
                    }.frame(height: 11)
                    line(look.kinds[1], 36)
                    line(look.kinds[2], 24)
                }.padding(8).padding(.top, look.top == nil ? 2 : 8)
                if let t = look.top { Color(hex: t).frame(height: 11) }
            }
        }
    }
}

/// Changes the theme on screen, in place.
struct LookEditor: View {
    @ObservedObject var settings = Settings.shared
    private var look: Look { settings.shownLook }
    /// What the changes go to, where the name of the theme doesn't say it.
    private var note: String {
        let d = settings.data
        if d.look == Looks.skylight { return "Changes its \(Looks.phases[Looks.phase(Looks.hour())]) colors. The rest of the day keeps its own." }
        if d.look == nil, d.theme == .system { return "Changes \(look.name), which your Mac is showing now." }
        return "Changes show at once, and can be undone with a reset."
    }
    var body: some View {
        let l = look, keys = settings.keysInUse
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Text(note).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Button("Reset to Default") { settings.askToReset(keys, settings.data.look.flatMap { id in Looks.all.first { $0.id == id }?.name } ?? l.name) }
                    .modifier(Clickable()).disabled(!settings.isChanged(keys)).help("Back to the colors this theme came with")
            }.frame(height: 22)
            let bad = l.hardToRead
            if !bad.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "eye.trianglebadge.exclamationmark").foregroundStyle(Theme.text)
                    Text("Hard to read: \(bad.joined(separator: ", ")).")
                    Button("Fix") { settings.edit { $0.makeReadable() } }.modifier(Clickable()).help("Picks text colors that stand out")
                }
            }
            group("Sidebar") {
                well("Top", { $0.side[0] }) { $0.side[0] = $1; $0.follow() }
                well("Middle", { $0.side.count > 2 ? $0.side[1] : Hue.mix($0.side[0], $0.side[1], 0.5) }) { $0.side[1] = $1; $0.follow() }
                well("Bottom", { $0.side[$0.side.count - 1] }) { $0.side[$0.side.count - 1] = $1; $0.follow() }
                well("Text", { $0.sideText }) { $0.sideText = $1; $0.heads = [] }
                well("Top bar", { $0.topColor }) { $0.top = $1 }
                choice("Pattern", \.sidePattern, SidePattern.allCases)
            }
            group("Files") {
                well("Page", { $0.page }) { $0.page = $1; $0.follow() }
                well("Cards", { $0.card }) { $0.card = $1 }
                well("Text", { $0.text }) { $0.text = $1 }
                well("Accent", { $0.accent }) { $0.accent = $1 }
                well("Drive bars", { $0.bars.first ?? $0.accent }) { $0.bars = [$1] }
                well("Bottom bar", { $0.bottomColor }) { $0.bottom = $1 }
                choice("Pattern", \.pagePattern, PagePattern.allCases)
            }
            group("Selection") {
                Picker("", selection: Binding(get: { look.style }, set: { v in settings.edit { $0.style = v; $0.extra = nil; $0.fitSelection() } })) { ForEach(SelectStyle.allCases, id: \.self) { Text($0.rawValue) } }
                    .labelsHidden().fixedSize().modifier(FreshMenu()).modifier(Clickable()).accessibilityLabel("Selection style")
                SelectSample(look: l)
                if let c = l.style.own {
                    let now = l.chosen == c.chosen && (l.extra ?? []) == c.extra
                    Button(now ? "Use Theme Colors" : "Use \(l.style.rawValue) Colors") {
                        settings.edit { mine in
                            let f = Looks.original(mine.id)
                            mine.chosen = now ? f?.chosen ?? [] : c.chosen
                            mine.extra = now || c.extra.isEmpty ? nil : c.extra
                            mine.fitSelection()
                        }
                    }.modifier(Clickable()).help(now ? "Colors this selection like the rest of the theme" : "The colors this style was designed in")
                }
                if let e = l.style.ends {
                    // Blended from one color into the other; the colors between them stay.
                    well(e.0, { $0.ends[0] }) { l, c in if l.chosen.count < 2 { l.chosen = [c, l.ends[0]] } else { l.chosen[0] = c } }
                    well(e.1, { $0.ends[$0.ends.count - 1] }) { l, c in if l.chosen.count < 2 { l.chosen = [l.ends[0], c] } else { l.chosen[l.chosen.count - 1] = c } }
                }
                ForEach(Array(l.style.details.enumerated()), id: \.element) { n, t in well(t, { $0.detail(n) }) { $0.setDetail(n, $1) } }
            }
            group("Icons") {
                well("Folders", { $0.folder }) { $0.folder = $1 }
                ForEach(Array(["Pictures", "Music", "Documents", "Tables", "Code"].enumerated()), id: \.offset) { n, t in well(t, { $0.kinds[n] }) { $0.kinds[n] = $1 } }
            }
            Toggle("Glowing icons", isOn: Binding(get: { look.glow }, set: { v in settings.edit { $0.glow = v } })).toggleStyle(GlowStrip()).padding(.leading, 66)
        }.font(.system(size: 11.5)).controlSize(.small).padding(.top, 6).tint(Theme.text) // the accent may be too pale for the buttons while it is being picked
    }
    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).frame(width: 58, height: 22, alignment: .leading)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 4, content: c)
        }
    }
    private func well(_ title: String, _ get: @escaping (Look) -> String, _ set: @escaping (inout Look, String) -> Void) -> some View {
        let pick = { (h: String) in
            guard get(look) != h else { return }
            settings.edit { set(&$0, h); $0.settle() }
        }
        return HStack(spacing: 5) {
            Text(title).lineLimit(1).frame(width: 62, alignment: .leading)
            ColorPicker(title, selection: Binding(get: { Color(hex: get(look)) }, set: { c in
                // The color panel repeats the color it's given, sometimes a hair off; that isn't a change.
                let h = Hue.hex(c)
                if zip(Hue.parts(h), Hue.parts(get(look))).contains(where: { abs($0 - $1) > 1 }) { pick(h) }
            }), supportsOpacity: false).labelsHidden().modifier(Clickable())
            HexField(title: title, hex: get(look), pick: pick)
        }.frame(height: 22)
    }
    private func choice<T: Hashable & RawRepresentable>(_ title: String, _ key: WritableKeyPath<Look, T>, _ all: [T]) -> some View where T.RawValue == String {
        HStack(spacing: 5) {
            Text(title).frame(width: 62, alignment: .leading)
            Picker("", selection: Binding(get: { look[keyPath: key] }, set: { v in settings.edit { $0[keyPath: key] = v } })) { ForEach(all, id: \.self) { Text($0.rawValue) } }.labelsHidden().fixedSize().modifier(FreshMenu()).modifier(Clickable())
        }.frame(height: 22)
    }
}
/// The switch for glowing icons, with the theme's own icons to show what it does. They light up under the pointer too.
struct GlowStrip: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Strip(on: configuration.$isOn) }
    private struct Strip: View {
        @Binding var on: Bool
        @State private var over = false
        @ObservedObject private var look = Settings.shared // redrawn when the colors change
        var body: some View {
            let lit = on || over
            Button { on.toggle() } label: {
                HStack(spacing: 12) {
                    HStack(spacing: 11) {
                        ForEach([FileKind.folder, .image, .audio, .document, .sheet, .code], id: \.self) { k in
                            let c = Color(nsColor: Theme.tint(k))
                            Image(nsImage: Theme.icon(k, size: 17)).shadow(color: lit ? c.opacity(0.9) : .clear, radius: lit ? 4 : 0).shadow(color: lit ? c.opacity(0.6) : .clear, radius: lit ? 9 : 0)
                        }
                    }.padding(.horizontal, 12).frame(height: 34).background(RoundedRectangle(cornerRadius: 6).fill(Theme.content))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Glowing icons").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("Files and folders shine in their own color").font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Capsule().fill(on ? Theme.accent : Theme.text.opacity(0.28)).frame(width: 32, height: 19)
                        .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1, y: 0.5).padding(2) }
                }.padding(6).padding(.trailing, 6)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent.opacity(on ? 0.16 : over ? 0.1 : 0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.accent.opacity(lit ? 0.75 : 0.35)))
                    .contentShape(RoundedRectangle(cornerRadius: 9))
            }.buttonStyle(.plain).modifier(Clickable()).onHover { over = $0 }.animation(.easeOut(duration: 0.18), value: lit)
                .accessibilityElement(children: .ignore).accessibilityLabel("Glowing icons").accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isButton).accessibilityAction { on.toggle() }
        }
    }
}
/// A selected folder as the lists show it, since Settings covers them.
struct SelectSample: View {
    let look: Look
    var name = "Photos"
    var body: some View {
        let c = Color(hex: look.onFill)
        HStack(spacing: 6) {
            Image(systemName: "folder.fill").foregroundStyle(look.fill.isEmpty ? Color(hex: look.folder) : c)
            Text(name).foregroundStyle(c)
            Spacer(minLength: 0)
        }.padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 26)
            .background(Canvas { g, s in g.withCGContext { Mark.draw($0, CGRect(origin: .zero, size: s), radius: 5, flipped: true, look: look) } }.id(look.hashValue))
            .padding(3).background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: look.page))).overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.line))
            .accessibilityHidden(true)
    }
}

/// A color's code, to type, paste or copy. A whole code counts at once; a short one, like #0af, on Return.
struct HexField: View {
    let title: String, hex: String
    let pick: (String) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool
    private var shown: String { "#" + hex.uppercased() }
    private func finish() {
        if let h = Hue.typed(text) { pick(h); text = "#" + h.uppercased() } else { text = shown }
    }
    var body: some View {
        TextField("", text: $text).textFieldStyle(.roundedBorder).font(.system(size: 11, design: .monospaced)).frame(width: 64)
            .focused($typing).autocorrectionDisabled()
            .onAppear { text = shown }
            .onChange(of: hex) { if Hue.typed(text) != hex { text = shown } }
            .onChange(of: text) { if text.filter(\.isHexDigit).count == 6, let h = Hue.typed(text) { pick(h) } }
            .onChange(of: typing) { if !typing { finish() } }
            .onSubmit(finish)
            .accessibilityLabel("\(title), color code")
    }
}

/// The pictures that come with Tern, for behind the window, and the person's own.
struct WallpaperPicker: View {
    @ObservedObject var settings = Settings.shared
    var body: some View {
        let now = settings.data.backgroundImage ?? Backgrounds.standard
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(Backgrounds.builtIn, id: \.self) { id in tile(id, Backgrounds.name(id), on: now == id) { settings.data.backgroundImage = id } }
            if !Backgrounds.isBuiltIn(now) { tile(now, Backgrounds.name(now), on: true) {} }
            Button {
                let o = NSOpenPanel()
                o.allowedContentTypes = [.image]
                if o.runModal() == .OK, let p = o.url?.path { settings.data.backgroundImage = p }
            } label: {
                Image(systemName: "plus").frame(maxWidth: .infinity).frame(height: 48).background(RoundedRectangle(cornerRadius: 6).stroke(Theme.line)).contentShape(Rectangle())
            }.buttonStyle(.plain).modifier(Clickable()).help("Choose a picture of your own").accessibilityLabel("Choose a picture of your own")
        }.padding(.top, 8)
    }
    private func tile(_ id: String, _ name: String, on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Color.clear.frame(height: 48).overlay { if let i = Backgrounds.small(id) { Image(nsImage: i).resizable().scaledToFill() } else { Image(systemName: "photo") } }
                .clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? Theme.text : Theme.line, lineWidth: on ? 2 : 1)).contentShape(Rectangle())
        }.buttonStyle(.plain).modifier(Clickable()).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A menu button keeps the text color it was made with, which can't be seen once the window goes from dark to light. This makes it anew.
struct FreshMenu: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View { content.id(scheme) }
}
