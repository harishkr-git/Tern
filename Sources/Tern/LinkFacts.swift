import Foundation

/// What the details pane says about a link: a soft link, a Finder alias, or a file that has other names as well.
struct LinkFacts: Equatable {
    enum Kind { case none, link, alias }
    enum State { case there, gone, away }
    var kind = Kind.none
    /// Where it leads. Nil for an alias that doesn't say.
    var path: String?
    var original: FileItem?
    var state = State.there
    /// How many other names the same file has.
    var others = 0

    /// Called away from the main thread. Never connects to a server.
    static func read(_ i: FileItem) -> LinkFacts {
        var f = LinkFacts()
        if i.isLink {
            f.kind = .link
            f.path = follow(i.path)
        } else {
            guard !i.isDir, !i.cloudOnly else { return f }
            var s = stat()
            if lstat(i.path, &s) == 0, s.st_nlink > 1 { f.others = Int(s.st_nlink) - 1 }
            guard (try? i.url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true else { return f }
            f.kind = .alias
            f.path = (try? URL(resolvingAliasFileAt: i.url, options: [.withoutUI, .withoutMounting]))?.path
                ?? (try? URL.bookmarkData(withContentsOf: i.url)).flatMap { URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: $0)?.path }
        }
        f.original = f.path.flatMap(Lister.item).flatMap { $0.isLink && !Paths.reaches($0.path) ? nil : $0 }
        if f.original == nil { f.state = f.path.map(away) == true ? .away : .gone }
        return f
    }
    var type: String {
        let name = kind == .alias ? "Alias" : "Link"
        if let original { return "\(name) to \(original.typeName)" }
        return state == .away ? name : "Broken \(name.lowercased())"
    }

    /// The end of a chain of links, as they say it themselves: /tmp stays /tmp.
    private static func follow(_ start: String) -> String? {
        var p = start
        for _ in 0..<32 {
            guard let to = try? FileManager.default.destinationOfSymbolicLink(atPath: p) else { return p }
            p = to.hasPrefix("/") ? to : Paths.join(Paths.parent(p), to)
            while p.count > 1, p.hasSuffix("/") { p.removeLast() }
            // ".." counts from where a folder really is.
            guard p.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) else { continue }
            let name = Paths.name(p)
            if name == ".." || name == "." { p = real(p) ?? p } else if let dir = real(Paths.parent(p)) { p = Paths.join(dir, name) }
        }
        return p // They lead in a circle.
    }
    private static func real(_ p: String) -> String? {
        guard let c = realpath(p, nil) else { return nil }
        defer { free(c) }
        return String(cString: c)
    }
    /// On a disk or server that isn't connected.
    private static func away(_ p: String) -> Bool {
        let parts = p.split(separator: "/")
        return parts.count > 1 && parts[0] == "Volumes" && !Paths.exists("/Volumes/" + parts[1])
    }
}
