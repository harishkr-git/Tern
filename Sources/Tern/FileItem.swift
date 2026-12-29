import Foundation
import UniformTypeIdentifiers

enum FileKind: String {
    case folder, image, video, audio, pdf, document, sheet, slides, text, markdown, code, archive, app, other
}

struct FileItem: Identifiable, Hashable {
    let path: String
    let name: String
    let isDir: Bool
    let isPackage: Bool
    let isLink: Bool
    let hidden: Bool
    let cloudOnly: Bool
    let size: Int64
    let modified: Date
    let created: Date
    let sortKey: String

    var id: String { path }
    var ext: String { Paths.ext(name) }
    /// A folder you can go into (apps and other bundles open instead).
    var browsable: Bool { isDir && !isPackage }
    var kind: FileKind { browsable ? .folder : Kinds.kind(ext: ext) }
    /// Photos view shows only these.
    var isPhoto: Bool { let k = kind; return k == .image || k == .video }
    var typeName: String { browsable ? "Folder" : Kinds.typeName(ext: ext) }
    var url: URL { URL(fileURLWithPath: path, isDirectory: isDir) }

    static func == (a: FileItem, b: FileItem) -> Bool {
        a.path == b.path && a.size == b.size && a.modified == b.modified && a.isDir == b.isDir && a.cloudOnly == b.cloudOnly
    }
    func hash(into h: inout Hasher) { h.combine(path) }
}

enum Paths {
    static let home = NSHomeDirectory()
    static func ext(_ name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        let e = name[name.index(after: dot)...]
        return e.isEmpty || e.contains(" ") ? "" : e.lowercased()
    }
    static func stem(_ name: String) -> String {
        let e = ext(name)
        return e.isEmpty ? name : String(name.dropLast(e.count + 1))
    }
    static func name(_ path: String) -> String {
        path == "/" ? "Macintosh HD" : (path as NSString).lastPathComponent
    }
    static func parent(_ path: String) -> String { (path as NSString).deletingLastPathComponent }
    static func join(_ dir: String, _ name: String) -> String { dir.hasSuffix("/") ? dir + name : dir + "/" + name }
    static func expand(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("file://"), let u = URL(string: t) { t = u.path }
        t = (t as NSString).expandingTildeInPath
        return (t as NSString).standardizingPath
    }
    /// True when `path` is `dir` or lies inside it.
    static func contains(_ dir: String, _ path: String) -> Bool {
        path == dir || path.hasPrefix(dir.hasSuffix("/") ? dir : dir + "/")
    }
    static func exists(_ path: String) -> Bool { var s = stat(); return lstat(path, &s) == 0 }
    /// Whether something is there, at the end of any links.
    static func reaches(_ path: String) -> Bool { var s = stat(); return stat(path, &s) == 0 }
    static func isDirectory(_ path: String) -> Bool {
        var s = stat()
        return stat(path, &s) == 0 && (s.st_mode & S_IFMT) == S_IFDIR
    }
    /// A name that isn't taken in `dir`: "report.pdf" becomes "report 2.pdf".
    static func free(_ dir: String, _ name: String, taken: Set<String> = []) -> String {
        func used(_ n: String) -> Bool { exists(join(dir, n)) || taken.contains(n.lowercased()) }
        if !used(name) { return name }
        let hasExt = !ext(name).isEmpty, original = (name as NSString).pathExtension, s = stem(name)
        var n = 2
        while true {
            let candidate = hasExt ? "\(s) \(n).\(original)" : "\(s) \(n)"
            if !used(candidate) { return candidate }
            n += 1
        }
    }
}

enum Kinds {
    private static let table: [FileKind: String] = [
        .image: "png jpg jpeg gif webp heic heif tif tiff bmp svg ico icns avif raw cr2 cr3 nef arw dng orf rw2 raf psd",
        .video: "mp4 mov m4v avi mkv webm mpg mpeg wmv flv",
        .audio: "mp3 m4a wav aac flac aif aiff ogg opus wma mid",
        .pdf: "pdf",
        .document: "doc docx pages rtf odt epub",
        .sheet: "xls xlsx numbers csv tsv ods",
        .slides: "ppt pptx key odp",
        .text: "txt log rtfd text nfo",
        .markdown: "md markdown mdown",
        .code: "swift rs js ts jsx tsx json xml yml yaml toml html htm css scss py rb go c h cpp hpp m mm java kt sh zsh bash sql php lua pl ini cfg conf plist lock gradle vue",
        .archive: "zip 7z rar tar gz tgz bz2 tbz xz txz zst iso dmg pkg jar cab",
        .app: "app",
    ]
    private static let byExt: [String: FileKind] = {
        var d: [String: FileKind] = [:]
        for (k, list) in table { for e in list.split(separator: " ") { d[String(e)] = k } }
        return d
    }()
    static func kind(ext: String) -> FileKind { byExt[ext] ?? .other }
    static let extractable: Set<String> = ["zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "xz", "txz", "zst", "iso", "jar", "cab"]

    private static let names: [String: String] = [
        "xlsx": "Excel Spreadsheet", "xls": "Excel Spreadsheet", "docx": "Word Document", "doc": "Word Document",
        "pptx": "PowerPoint Presentation", "ppt": "PowerPoint Presentation", "pdf": "PDF Document", "txt": "Text Document",
        "md": "Markdown Document", "json": "JSON File", "zip": "ZIP Archive", "7z": "7-Zip Archive", "rar": "RAR Archive",
        "app": "Application", "log": "Log File", "dmg": "Disk Image", "csv": "CSV Table", "webp": "WebP Image",
    ]
    private static var cache: [String: String] = [:]
    private static var packages: [String: Bool] = ["": false]
    private static let lock = NSLock()

    static func typeName(ext: String) -> String {
        if ext.isEmpty { return "File" }
        if let n = names[ext] { return n }
        lock.lock(); defer { lock.unlock() }
        if let n = cache[ext] { return n }
        let up = ext.uppercased()
        let n: String
        switch kind(ext: ext) {
        case .image: n = "\(up) Image"
        case .video: n = "\(up) Video"
        case .audio: n = "\(up) Audio"
        case .archive: n = "\(up) Archive"
        case .code: n = "\(up) File"
        default: n = UTType(filenameExtension: ext)?.localizedDescription?.localizedCapitalized ?? "\(up) File"
        }
        cache[ext] = n
        return n
    }
    static func isPackage(ext: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let p = packages[ext] { return p }
        let p = UTType(filenameExtension: ext, conformingTo: .package).map { !$0.identifier.hasPrefix("dyn.") } ?? false
        packages[ext] = p
        return p
    }
}

struct FileError: LocalizedError {
    let code: Int32
    let path: String
    var denied: Bool { code == EPERM || code == EACCES }
    var errorDescription: String? {
        switch code {
        case EPERM, EACCES: return "macOS doesn't allow Tern to use “\(Paths.name(path))”."
        case ENOENT: return "“\(Paths.name(path))” isn't there any more."
        case ENOTDIR: return "“\(Paths.name(path))” isn't a folder."
        case EEXIST: return "“\(Paths.name(path))” already exists."
        case ENOSPC: return "There isn't enough free space for “\(Paths.name(path))”."
        case ETIMEDOUT, EHOSTDOWN, EHOSTUNREACH, ENETUNREACH: return "The server that holds “\(Paths.name(path))” doesn't answer."
        default: return "“\(Paths.name(path))”: \(String(cString: strerror(code)))"
        }
    }
}

enum Lister {
    /// Reads one folder. Always called away from the main thread.
    static func list(_ dir: String, stop: () -> Bool = { false }) throws -> [FileItem] {
        guard let d = opendir(dir) else { throw FileError(code: errno, path: dir) }
        defer { closedir(d) }
        let fd = dirfd(d)
        var out: [FileItem] = []
        var n = 0
        while let e = readdir(d) {
            n += 1
            if n & 1023 == 0, stop() { return out }
            let length = Int(e.pointee.d_namlen) + 1
            let name = withUnsafePointer(to: &e.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: length) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            var st = stat()
            guard fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            out.append(make(path: Paths.join(dir, name), name: name, st: st))
        }
        return out
    }

    static func item(_ path: String) -> FileItem? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        return make(path: path, name: Paths.name(path), st: st)
    }

    private static func make(path: String, name: String, st: stat) -> FileItem {
        let link = (st.st_mode & S_IFMT) == S_IFLNK
        var dir = (st.st_mode & S_IFMT) == S_IFDIR
        if link { dir = Paths.isDirectory(path) }
        // Safari in Applications is a hidden link to where macOS keeps it. Finder shows it all the same.
        let safari = link && dir && path.hasPrefix("/Applications/") && Paths.parent(path) == "/Applications" && Paths.ext(name) == "app"
        let hidden = name.hasPrefix(".") || (st.st_flags & UInt32(UF_HIDDEN)) != 0 && !safari
        let dataless = (st.st_flags & 0x4000_0000) != 0
        func date(_ t: timespec) -> Date { Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_nsec) / 1e9) }
        return FileItem(path: path, name: name, isDir: dir, isPackage: dir && Kinds.isPackage(ext: Paths.ext(name)), isLink: link,
                        hidden: hidden, cloudOnly: dataless, size: dir ? 0 : Int64(st.st_size),
                        modified: date(st.st_mtimespec), created: date(st.st_birthtimespec), sortKey: sortKey(name))
    }

    /// A key that sorts names the way people expect ("file 9" before "file 10") with plain string comparison.
    static func sortKey(_ name: String) -> String {
        let folded = name.utf8.allSatisfy { $0 < 128 } ? name.lowercased()
            : name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var out: [UInt8] = []
        out.reserveCapacity(folded.utf8.count + 4)
        var digits: [UInt8] = []
        func flush() {
            guard !digits.isEmpty else { return }
            let body = digits.drop { $0 == 48 }
            out.append(48 + UInt8(min(body.count, 9)))
            out.append(contentsOf: body)
            digits.removeAll(keepingCapacity: true)
        }
        for b in folded.utf8 {
            if b >= 48 && b <= 57 { digits.append(b) } else { flush(); out.append(b) }
        }
        flush()
        return String(decoding: out, as: UTF8.self)
    }
}

enum Fmt {
    static func size(_ n: Int64) -> String {
        if n < 1000 { return "\(n) B" }
        var v = Double(n), i = -1
        let units = ["KB", "MB", "GB", "TB", "PB"]
        while v >= 999.5 && i < units.count - 1 { v /= 1000; i += 1 }
        return v < 9.95 ? String(format: "%.1f %@", v, units[i]) : String(format: "%.0f %@", v, units[i])
    }
    private static func make(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.setLocalizedDateFormatFromTemplate(f)
        return d
    }
    private static let timeFormat = make("jmm")
    private static let fullFormat = make("yMMMdjmm")
    private static let monthFormat = make("yMMMM")
    static func date(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Today " + timeFormat.string(from: d) }
        if c.isDateInYesterday(d) { return "Yesterday " + timeFormat.string(from: d) }
        return fullFormat.string(from: d)
    }
    static func month(_ d: Date) -> String { monthFormat.string(from: d) }
    static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        "\(n.formatted()) \(n == 1 ? one : (many ?? one + "s"))"
    }
}
