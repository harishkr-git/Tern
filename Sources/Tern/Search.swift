import Foundation

/// The search language: words must all match, `|` means or, `!` means not, quotes keep spaces, `*` and `?` are wildcards,
/// and ext:, type:, size:, date: and content: narrow it down.
struct SearchQuery {
    indirect enum Term {
        case text(String), wildcard(NSRegularExpression), ext(Set<String>), kind(Set<FileKind>)
        case size((Int64) -> Bool), date((Date) -> Bool), content(String), not(Term)
    }
    /// Any of these groups may match; inside a group every term must.
    private(set) var groups: [[Term]] = []
    private(set) var plainWords: [String] = []
    var isEmpty: Bool { groups.isEmpty }
    var needsContent: Bool {
        groups.joined().contains { if case .content = $0 { return true } else if case .not(.content) = $0 { return true } else { return false } }
    }

    init(_ input: String, now: Date = Date()) {
        var current: [Term] = []
        for token in SearchQuery.tokens(input) {
            if token == "|" {
                if !current.isEmpty { groups.append(current); current = [] }
            } else if let t = SearchQuery.term(token, now) {
                current.append(t)
                if case .text(let w) = t { plainWords.append(w) }
            }
        }
        if !current.isEmpty { groups.append(current) }
    }

    private static func tokens(_ s: String) -> [String] {
        var out: [String] = [], cur = "", quoted = false
        for c in s {
            if c == "\"" { quoted.toggle() }
            else if !quoted && c == " " { if !cur.isEmpty { out.append(cur); cur = "" } }
            else if !quoted && c == "|" { if !cur.isEmpty { out.append(cur); cur = "" }; out.append("|") }
            else { cur.append(c) }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    private static func term(_ token: String, _ now: Date) -> Term? {
        if token.hasPrefix("!") { return term(String(token.dropFirst()), now).map { .not($0) } }
        if let colon = token.firstIndex(of: ":"), colon != token.startIndex {
            let key = token[..<colon].lowercased(), value = String(token[token.index(after: colon)...])
            if ["ext", "type", "kind", "size", "date", "modified", "dm", "content"].contains(key) {
                if value.isEmpty { return nil } // still typing
                switch key {
                case "ext": return .ext(Set(value.lowercased().split(whereSeparator: { ";,".contains($0) }).map(String.init)))
                case "type", "kind": return kinds(value).map { .kind($0) }
                case "size": return size(value).map { .size($0) }
                case "content": return .content(value)
                default: return date(value, now).map { .date($0) }
                }
            }
        }
        if token.contains("*") || token.contains("?") {
            let p = NSRegularExpression.escapedPattern(for: fold(token)).replacingOccurrences(of: "\\*", with: ".*").replacingOccurrences(of: "\\?", with: ".")
            return (try? NSRegularExpression(pattern: "^\(p)$")).map { .wildcard($0) }
        }
        return token.isEmpty ? nil : .text(fold(token))
    }

    private static func kinds(_ v: String) -> Set<FileKind>? {
        switch v.lowercased() {
        case "folder", "folders", "dir": return [.folder]
        case "image", "images", "picture", "pictures", "photo", "photos", "pic": return [.image]
        case "video", "videos", "movie", "movies": return [.video]
        case "audio", "music", "sound": return [.audio]
        case "document", "documents", "doc", "docs": return [.document, .pdf, .sheet, .slides, .text, .markdown]
        case "pdf": return [.pdf]
        case "archive", "archives", "zip": return [.archive]
        case "code": return [.code]
        case "app", "apps", "application": return [.app]
        default: return nil
        }
    }

    private static func comparison(_ v: String) -> (String, String) {
        for op in [">=", "<=", ">", "<", "="] where v.hasPrefix(op) { return (op, String(v.dropFirst(op.count))) }
        return ("", v)
    }
    static func bytes(_ v: String) -> Int64? {
        let t = v.lowercased(), digits = t.prefix { $0.isNumber || $0 == "." }
        guard let n = Double(digits) else { return nil }
        let factor: Double
        switch t.dropFirst(digits.count) {
        case "", "b": factor = 1
        case "k", "kb": factor = 1e3
        case "m", "mb": factor = 1e6
        case "g", "gb": factor = 1e9
        case "t", "tb": factor = 1e12
        default: return nil
        }
        return Int64(min(n * factor, 9e18))
    }
    private static func size(_ v: String) -> ((Int64) -> Bool)? {
        switch v.lowercased() {
        case "empty": return { $0 == 0 }
        case "small": return { $0 < 1_000_000 }
        case "large": return { $0 > 100_000_000 }
        case "huge": return { $0 > 1_000_000_000 }
        default: break
        }
        if let r = v.range(of: ".."), let a = bytes(String(v[..<r.lowerBound])), let b = bytes(String(v[r.upperBound...])) { return { $0 >= a && $0 <= b } }
        let (op, rest) = comparison(v)
        guard let n = bytes(rest) else { return nil }
        switch op {
        case ">": return { $0 > n }
        case ">=": return { $0 >= n }
        case "<": return { $0 < n }
        case "<=": return { $0 <= n }
        default: return { $0 == n }
        }
    }
    private static func date(_ v: String, _ now: Date) -> ((Date) -> Bool)? {
        let c = Calendar.current, today = c.startOfDay(for: now)
        func since(_ unit: Calendar.Component) -> ((Date) -> Bool)? { c.dateInterval(of: unit, for: now).map { i in { $0 >= i.start } } }
        switch v.lowercased() {
        case "today": return { $0 >= today }
        case "yesterday": let y = c.date(byAdding: .day, value: -1, to: today)!; return { $0 >= y && $0 < today }
        case "week", "thisweek": return since(.weekOfYear)
        case "month", "thismonth": return since(.month)
        case "year", "thisyear": return since(.year)
        default: break
        }
        let (op, rest) = comparison(v)
        let parts = rest.split(separator: "-").compactMap { Int($0) }
        guard (1...3).contains(parts.count), parts[0] > 1900,
              let start = c.date(from: DateComponents(year: parts[0], month: parts.count > 1 ? parts[1] : 1, day: parts.count > 2 ? parts[2] : 1)),
              let end = c.date(byAdding: parts.count == 1 ? .year : parts.count == 2 ? .month : .day, value: 1, to: start) else { return nil }
        switch op {
        case ">": return { $0 >= end }
        case ">=": return { $0 >= start }
        case "<": return { $0 < start }
        case "<=": return { $0 < end }
        default: return { $0 >= start && $0 < end }
        }
    }

    func matches(_ i: FileItem) -> Bool {
        let name = SearchQuery.fold(i.name)
        return groups.contains { g in g.allSatisfy { SearchQuery.test($0, i, name) } }
    }
    private static func test(_ t: Term, _ i: FileItem, _ name: String) -> Bool {
        switch t {
        case .text(let w): return name.contains(w)
        case .wildcard(let r): return r.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
        case .ext(let e): return !i.isDir && e.contains(i.ext)
        case .kind(let k): return k.contains(i.kind)
        case .size(let f): return !i.isDir && f(i.size)
        case .date(let f): return f(i.modified)
        case .content(let w): return SearchQuery.file(i, contains: w)
        case .not(let n): return !test(n, i, name)
        }
    }
    /// Looks inside a file for text, ignoring case. Files over 50 MB and ones still in iCloud are skipped.
    private static func file(_ i: FileItem, contains w: String) -> Bool {
        guard !i.isDir, !i.cloudOnly, i.size > 0, i.size < 50_000_000,
              let d = try? Data(contentsOf: URL(fileURLWithPath: i.path), options: .mappedIfSafe) else { return false }
        if d.prefix(4096).contains(0) { return false } // not text
        return String(decoding: d, as: UTF8.self).range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

enum SearchEngine {
    static let limit = 20_000

    /// Walks a folder and its subfolders, handing over results as they are found.
    static func folder(_ root: String, _ q: SearchQuery, hidden: Bool, stop: @escaping () -> Bool, found: ([FileItem]) -> Void) {
        var queue = [root], at = 0, batch: [FileItem] = [], total = 0, last = CFAbsoluteTimeGetCurrent()
        while at < queue.count, !stop(), total < limit {
            let dir = queue[at]
            at += 1
            if at > 4096 { queue.removeFirst(at); at = 0 }
            guard let items = try? Lister.list(dir, stop: stop) else { continue }
            for i in items where hidden || !i.hidden {
                if stop() || total >= limit { break }
                if q.matches(i) { batch.append(i); total += 1 }
                if i.browsable && !i.isLink { queue.append(i.path) }
            }
            let now = CFAbsoluteTimeGetCurrent()
            if !batch.isEmpty, now - last > 0.15 { found(batch); batch = []; last = now }
        }
        if !batch.isEmpty, !stop() { found(batch) }
    }

    /// Asks the Mac's own index, which is always current, and filters its answer with the full query.
    static func everywhere(_ q: SearchQuery, hidden: Bool, stop: @escaping () -> Bool, found: ([FileItem]) -> Void) {
        guard let mdq = MDQueryCreate(kCFAllocatorDefault, spotlight(q) as CFString, nil, nil) else { return }
        MDQuerySetSearchScope(mdq, [kMDQueryScopeComputer] as CFArray, 0)
        MDQuerySetMaxCount(mdq, limit)
        guard MDQueryExecute(mdq, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return }
        var batch: [FileItem] = []
        for n in 0..<MDQueryGetResultCount(mdq) {
            if stop() { return }
            guard let raw = MDQueryGetResultAtIndex(mdq, n) else { continue }
            let md = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(md, kMDItemPath) as? String, let i = Lister.item(path) else { continue }
            if (hidden || !i.hidden) && q.matches(i) { batch.append(i) }
            if batch.count >= 500 { found(batch); batch = [] }
        }
        if !batch.isEmpty { found(batch) }
    }

    static func spotlight(_ q: SearchQuery) -> String {
        func quote(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "*", with: "\\*") }
        let ors = q.groups.map { g -> String in
            var ands: [String] = []
            for t in g {
                switch t {
                case .text(let w): ands.append("kMDItemFSName == \"*\(quote(w))*\"cd")
                case .ext(let e): ands.append("(" + e.sorted().map { "kMDItemFSName == \"*.\(quote($0))\"c" }.joined(separator: " || ") + ")")
                case .content(let w): ands.append("kMDItemTextContent == \"*\(quote(w))*\"cd")
                default: break // checked on the results
                }
            }
            return ands.isEmpty ? "kMDItemFSName == \"*\"" : "(" + ands.joined(separator: " && ") + ")"
        }
        return ors.joined(separator: " || ")
    }
}
