import SwiftUI

/// What the details pane says about a selected folder besides its type, dates and location.
struct FolderFacts: Equatable {
    struct Tag: Equatable { let name: String; let color: Int }
    var tags: [Tag] = []
    var opened: Date?
    var access = ""

    static func read(_ path: String) -> FolderFacts {
        var f = FolderFacts()
        f.tags = tags(path)
        f.opened = MDItemCreate(nil, path as CFString).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
        f.access = access(path)
        return f
    }
    static func access(_ path: String) -> String {
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: path) else { return "You can't open it" }
        return fm.isWritableFile(atPath: path) ? "You can read and change it" : "You can read it but not change it"
    }
    /// Finder keeps each tag as its name, a line break and the number of its color.
    static func tags(_ path: String) -> [Tag] {
        let key = "com.apple.metadata:_kMDItemUserTags", n = getxattr(path, key, nil, 0, 0, 0)
        guard n > 0 else { return [] }
        var d = Data(count: n)
        let got = d.withUnsafeMutableBytes { getxattr(path, key, $0.baseAddress, n, 0, 0) }
        guard got == n, let l = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String] else { return [] }
        return l.map { let p = $0.split(separator: "\n", maxSplits: 1); return Tag(name: String(p.first ?? ""), color: p.count > 1 ? Int(p[1]) ?? 0 : 0) }.filter { !$0.name.isEmpty }
    }
    static func color(_ n: Int) -> Color {
        let all: [Color] = [.clear, .gray, .green, .purple, .blue, .yellow, .red, .orange]
        return all.indices.contains(n) ? all[n] : .clear
    }
}

struct FolderCount: Equatable {
    var folders = 0, files = 0, bytes: Int64 = 0, unread = 0
    var size: String { Fmt.size(bytes) + (unread > 0 ? " or more" : "") }
    var contents: String {
        if folders + files == 0 { return unread > 0 ? "Can't be read" : "Empty" }
        return [folders > 0 ? Fmt.count(folders, "folder") : nil, files > 0 ? Fmt.count(files, "file") : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// A folder that takes longer than this is counted only when asked, so that looking around costs little.
    static let patience = 0.5
    /// Everything inside, at any depth. Nil if it was called off or took too long.
    static func of(_ path: String, within limit: TimeInterval) async -> FolderCount? {
        let work = Task.detached(priority: .userInitiated) { () -> FolderCount? in
            guard let r = FolderSize.measure(path, within: limit), !Task.isCancelled else { return nil }
            return FolderCount(folders: r.folders, files: r.files, bytes: r.bytes, unread: r.unread)
        }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }
    /// The home folder, its Library, whole disks and the libraries of Photos, Music and TV are counted only when asked: they take long, and macOS may ask for permission on the way.
    static func waits(_ path: String, home: String = Paths.home) -> Bool {
        let p = (path as NSString).resolvingSymlinksInPath, h = (home as NSString).resolvingSymlinksInPath, library = h + "/Library", ext = Paths.ext(p).lowercased()
        if ["photoslibrary", "musiclibrary", "tvlibrary"].contains(ext) { return true }
        return p == "/" || (h + "/").hasPrefix(p + "/") || p == library || p.hasPrefix(library + "/") && p.hasPrefix(library + "/Mobile Documents") == false
            || p == "/Volumes" || p == "/System" || (p as NSString).deletingLastPathComponent == "/Volumes" || p.hasPrefix("/System/Volumes") && ext != "app" // Safari lives there
    }
}
