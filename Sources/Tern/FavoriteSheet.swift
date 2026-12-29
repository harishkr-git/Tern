import SwiftUI

/// What the person changed about a favorite, in Tern only; nil is the folder's own.
struct FavoriteLook: Codable, Equatable {
    var name: String?
    var symbol: String?
    var color: String?

    static let symbols = ["folder", "briefcase", "house", "building.2", "person.2", "creditcard", "cart", "chart.bar",
                          "calendar", "doc.text", "book", "graduationcap", "pencil", "paintbrush", "camera", "photo",
                          "play.rectangle", "music.note", "gamecontroller", "airplane", "car", "heart", "star", "flag",
                          "bolt", "flame", "leaf", "wrench", "hammer", "terminal", "globe", "archivebox"]
    static let colors = [("Red", "d9534f"), ("Orange", "e0813a"), ("Yellow", "dba236"), ("Green", "44944c"), ("Teal", "2a9586"), ("Blue", "4a86d8"), ("Purple", "8b6fd0"), ("Pink", "cf5f9e")]
}

/// Gives a favorite its own name, icon and color.
struct FavoriteSheet: View {
    let path: String
    let done: () -> Void
    @State private var name: String
    @State private var look: FavoriteLook
    init(path: String, done: @escaping () -> Void) {
        self.path = path
        self.done = done
        _name = State(initialValue: Settings.shared.favoriteName(path))
        _look = State(initialValue: Settings.shared.data.favoriteLooks?[path] ?? FavoriteLook())
    }
    private var changed: FavoriteLook {
        var l = look
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        l.name = n.isEmpty || n == Paths.name(path) ? nil : n
        return l
    }
    private func save() { Settings.shared.setFavoriteLook(changed, for: path); done() }
    var body: some View {
        let own = FavoriteTile.standard(path).0, symbol = look.symbol ?? own
        let ownTint = FavoriteTile.standardTint(path, in: .side), tint = look.color.map { Color(hex: $0) } ?? ownTint
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                // On the sidebar's color, as that's where it goes.
                Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(tint).frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Settings.shared.look.map { Color(hex: $0.side[0]) } ?? Theme.card)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    TextField(Paths.name(path), text: $name).textFieldStyle(.roundedBorder).font(.system(size: 13)).onSubmit(save).accessibilityLabel("Name")
                    Text(path).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Text("Icon").font(.system(size: 12, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                ForEach((FavoriteLook.symbols.contains(own) ? [] : [own]) + FavoriteLook.symbols, id: \.self) { s in
                    Button { look.symbol = s == own ? nil : s } label: {
                        Image(systemName: s).font(.system(size: 15)).foregroundStyle(Theme.text).frame(maxWidth: .infinity).frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: 6).fill(s == symbol ? Theme.selection : .clear))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(s == symbol ? Theme.text : .clear)).contentShape(Rectangle())
                    }.buttonStyle(.plain).modifier(Clickable()).accessibilityLabel(s.replacingOccurrences(of: ".", with: " ")).accessibilityAddTraits(s == symbol ? .isSelected : [])
                }
            }
            Text("Color").font(.system(size: 12, weight: .semibold))
            HStack(spacing: 5) {
                automatic
                ForEach(FavoriteLook.colors, id: \.1) { c in dot(Color(hex: c.1), c.0, on: look.color == c.1) { look.color = c.1 } }
                Spacer(minLength: 4)
                ColorPicker("Another color", selection: Binding(get: { tint }, set: { c in
                    // The color panel repeats the color it's given, sometimes a hair off; that isn't a change.
                    let h = Hue.hex(c)
                    if zip(Hue.parts(h), Hue.parts(Hue.hex(tint))).contains(where: { abs($0 - $1) > 1 }) { look.color = h }
                }), supportsOpacity: false).labelsHidden().modifier(Clickable())
                HexField(title: "Color", hex: Hue.hex(tint)) { if $0 != Hue.hex(tint) { look.color = $0 } }
            }
            Text(look.color == nil ? "No color of its own: it follows the theme. Pick one to change that." : "It has this color in every theme.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            Text("Only Tern shows this. The folder itself keeps its name and icon.").font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
            HStack {
                Button("Reset") { look = FavoriteLook(); name = Paths.name(path) }.modifier(Clickable()).disabled(changed == FavoriteLook())
                Spacer()
                Button("Cancel", action: done).modifier(Clickable()).keyboardShortcut(.cancelAction)
                Button("Save", action: save).modifier(Clickable()).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 470)
    }
    /// Not a colored dot, which would look like a color to pick.
    private var automatic: some View {
        Button { look.color = nil } label: {
            Text("Theme").font(.system(size: 11.5)).padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(Theme.raised))
                .padding(2).overlay(Capsule().stroke(look.color == nil ? Theme.text : .clear, lineWidth: 2)).contentShape(Capsule())
        }.buttonStyle(.plain).modifier(Clickable()).help("Follow the theme").accessibilityLabel("Follow the theme").accessibilityAddTraits(look.color == nil ? .isSelected : [])
    }
    private func dot(_ c: Color, _ name: String, on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Circle().fill(c).frame(width: 18, height: 18).padding(3).overlay(Circle().stroke(on ? Theme.text : .clear, lineWidth: 2)).contentShape(Circle())
        }.buttonStyle(.plain).modifier(Clickable()).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
