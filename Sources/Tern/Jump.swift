import AppKit

/// Typing in a list goes to the file whose name starts with those letters. The same letter again, however quickly, goes on to the next such file.
struct Jump {
    /// Letters typed within this many seconds of each other belong together.
    static let pause = 1.0
    private var typed = "", last = -10.0

    /// The letters a key adds, or nil when it's another kind of key.
    static func letters(_ e: NSEvent) -> String? {
        guard e.modifierFlags.isDisjoint(with: [.command, .control]), let c = e.characters, let u = c.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(u), !CharacterSet.whitespaces.contains(u), !(0xF700...0xF8FF).contains(u.value) else { return nil }
        return c
    }
    /// The place in the list to go to. `at` is where the selection is now.
    mutating func next(_ letters: String, at: Int?, count: Int, now: Double = ProcessInfo.processInfo.systemUptime, name: (Int) -> String?) -> Int? {
        if now - last > Jump.pause { typed = "" }
        last = now
        typed += letters
        let same = typed.dropFirst().allSatisfy { String($0).compare(String(typed.first!), options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        let want = same ? String(typed.prefix(1)) : typed
        // One letter goes on from the selected file. More of them may still mean that file itself.
        let from = at.map { same ? $0 + 1 : $0 } ?? 0
        for n in 0..<count {
            let i = (from + n) % count
            if name(i)?.range(of: want, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil { return i }
        }
        return nil
    }
}

extension Pane {
    /// Goes to the next file for these letters.
    func jump(_ letters: String) {
        let at = selection.compactMap { rowOf[$0] }.max()
        guard let n = jumping.next(letters, at: at, count: rows.count, name: { rows[$0].item?.name }), let i = rows[n].item else { return }
        selection = [i.path]
        reveal = i.path
    }
}
