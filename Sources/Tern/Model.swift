import AppKit
import Combine
import DiskArbitration
import NetFS
import SwiftUI
import UniformTypeIdentifiers

enum Row {
    case header(String)
    case item(FileItem)
    var item: FileItem? { if case .item(let i) = self { return i } else { return nil } }
}

enum CompareMark: String { case onlyHere = "Only here", newer = "Newer", older = "Older", differs = "Different size" }

struct Column1: Identifiable { // one column of the Columns view
    let id: String
    var items: [FileItem]
}

/// One folder view: where it is, what it lists, how it looks and what is selected.
final class Pane: ObservableObject, Identifiable {
    static let homePath = ""
    let id = UUID()
    @Published private(set) var path: String
    @Published private(set) var rows: [Row] = []
    private(set) var items: [FileItem] = []
    /// What Photos view keeps out of the list, so the window can say that it's still there.
    private(set) var leftOut = LeftOut()
    /// The view this folder had before Photos, for the way back.
    private var beforePhotos: (path: String, mode: ViewMode)?
    /// All of the folder's items, whichever view it's in.
    var everything: [FileItem] { prefs.mode == .photos ? all.filter { Settings.shared.data.showHidden || !$0.hidden } : items }
    private(set) var rowOf: [String: Int] = [:]
    @Published private(set) var version = 0
    @Published var selection: Set<String> = [] { didSet { if selection != oldValue { selectionChanged() } } }
    @Published private(set) var selectedSize: Int64 = 0
    @Published private(set) var loading = false
    @Published private(set) var error: FileError?
    /// The person asked for a refresh: the list dims for a moment, so it shows even when nothing changed.
    @Published private(set) var refreshing = false
    @Published private(set) var refreshes = 0
    private var refreshStart = Date.distantPast
    @Published private(set) var prefs = ViewPrefs()
    @Published var search = "" { didSet { if search != oldValue { queueSearch() } } }
    @Published var everywhere = false { didSet { if everywhere != oldValue, !search.isEmpty { queueSearch() } } }
    @Published private(set) var searching = false
    @Published private(set) var marks: [String: CompareMark] = [:]
    @Published private(set) var columns: [Column1] = []
    @Published var renaming: String?
    /// Asks the list to bring this item into view.
    @Published var reveal: String?
    /// Where the list was scrolled to; nil is the top.
    var scroll: NSPoint?
    var anchor: String?
    /// The letters typed to get to a file.
    var jumping = Jump()

    private var all: [FileItem] = []
    private var backStack: [String] = [], forwardStack: [String] = []
    private var generation = 0, loaded = 0, arrangeRun = 0
    private var watcher: DispatchSourceFileSystemObject?, watched: String?
    private var refreshQueued = false, searchTimer: DispatchWorkItem?
    private var selectNext: [String] = []
    private var bag: Set<AnyCancellable> = []
    var onNavigate: ((String, String) -> Void)?

    init(_ path: String) {
        self.path = path
        JobCenter.shared.finished.sink { [weak self] made in
            guard let self else { return }
            let mine = made.filter { Paths.parent($0) == self.path }
            if !mine.isEmpty { self.selectNext = mine }
            self.load(keep: true)
        }.store(in: &bag)
        Settings.shared.$data.map(\.showHidden).removeDuplicates().dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.arrange() }
        }.store(in: &bag)
        load(keep: false)
    }
    deinit { watcher?.cancel() }

    var isHome: Bool { path == Pane.homePath }
    /// Home itself is on show, not the results of a search from there.
    var showsHome: Bool { isHome && !isSearch }
    var title: String { isHome ? "Home" : path == Paths.home ? "Home folder" : Paths.name(path) }
    var canBack: Bool { !backStack.isEmpty }
    var canForward: Bool { !forwardStack.isEmpty }
    var canUp: Bool { !isHome }
    var isSearch: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }
    /// The recently opened files on show on Home. They can be selected and used like those in a folder.
    var homeItems: [FileItem] = []
    /// The favorites and drives on Home. They can be selected and opened, but not moved or deleted from there.
    var homePlaces: Set<String> = []
    /// What the arrow keys go through in Quick Look.
    var shown: [FileItem] { showsHome ? homeItems : items }
    var selectedItems: [FileItem] {
        if showsHome { return homeItems.filter { selection.contains($0.path) } }
        if prefs.mode == .columns && !isSearch { return columns.flatMap(\.items).filter { selection.contains($0.path) } }
        return selection.compactMap { rowOf[$0] }.sorted().compactMap { rows[$0].item }
    }
    var selectedPaths: [String] { selectedItems.map(\.path) }
    /// Where new files and pastes go: the folder on show, or the last open column.
    var target: String { isHome ? selectedItems.first.map { Paths.parent($0.path) } ?? path : prefs.mode == .columns && !isSearch ? (columns.last?.id ?? path) : path }

    /// Whether the item is on show, in the list or in one of the columns.
    func shows(_ p: String) -> Bool { showsHome ? homePlaces.contains(p) || homeItems.contains { $0.path == p } : rowOf[p] != nil || columns.contains { $0.items.contains { $0.path == p } } }

    /// Where a search result lies, as seen from the folder being searched.
    func place(of i: FileItem) -> String {
        let p = Paths.parent(i.path), root = isHome ? Paths.home : path
        if !everywhere, Paths.contains(root, p) { return p == root ? "" : String(p.dropFirst(root == "/" ? 1 : root.count + 1)) }
        return p.hasPrefix(Paths.home) ? "~" + p.dropFirst(Paths.home.count) : p
    }

    // MARK: Going places

    func go(_ to: String, record: Bool = true) {
        guard to != path else { load(keep: true); return }
        let from = path
        if record { backStack.append(path); forwardStack = [] }
        path = to
        reset()
        onNavigate?(from, to)
    }
    private func reset() {
        InfoTip.shared.hide()
        HoverPick.shared.forget()
        refreshing = false
        search = ""; selection = []; scroll = nil; anchor = nil; renaming = nil; marks = [:]
        arrangeRun += 1
        all = []; items = []; rows = []; rowOf = [:]; columns = []; version += 1
        load(keep: false)
    }
    func back() { guard let p = backStack.popLast() else { return }; forwardStack.append(path); move(p) }
    func forward() { guard let p = forwardStack.popLast() else { return }; backStack.append(path); move(p) }
    private func move(_ p: String) {
        let from = path
        path = p
        if Paths.parent(from) == p { selectNext = [from] }
        reset()
        onNavigate?(from, p)
    }
    /// Goes to the folder that holds this item and selects it there.
    func visit(_ item: String) {
        selectNext = [item]
        go(Paths.parent(item))
    }
    /// Selects these in the folder on show, once it has been read again, as they may be new.
    func point(at paths: [String]) {
        if isSearch { search = "" }
        selectNext = paths
        load(keep: true)
    }
    func up() {
        guard !isHome else { return }
        let from = path
        if path == "/" || Paths.parent(path) == "/Volumes" { go(Pane.homePath); return }
        selectNext = [from]
        go(Paths.parent(path))
    }

    // MARK: Listing

    func refresh() {
        refreshes += 1
        refreshing = true
        refreshStart = Date()
        load(keep: true)
        if isHome || isSearch { refreshed() }
    }
    /// The folder has been read. The dimming lasts long enough to be seen.
    private func refreshed() {
        guard refreshing else { return }
        let n = refreshes
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 0.2 - Date().timeIntervalSince(refreshStart))) { [weak self] in
            if let self, self.refreshes == n { self.refreshing = false }
        }
    }
    func load(keep: Bool) {
        generation += 1
        let g = generation, p = path
        if isHome { watcher?.cancel(); watcher = nil; watched = nil; loading = false; error = nil; return }
        if !keep { prefs = Settings.shared.prefs(for: p); error = nil }
        if isSearch { if keep { dropMissing() }; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            if let self, self.generation == g, self.loaded != g, !keep { self.loading = true }
        }
        // A folder that was removed and made again needs a new watch, so a plain reload renews it after an error.
        let watching = watched == p && watcher != nil && error == nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fresh = watching ? nil : self?.makeWatcher(p)
            let result = Result { try Lister.list(p, stop: { self.map { $0.generation != g } ?? true }) }
            DispatchQueue.main.async {
                guard let self, self.generation == g else { fresh?.cancel(); return }
                self.loaded = g
                self.refreshed()
                if let fresh { self.watcher?.cancel(); self.watcher = fresh; self.watched = p }
                switch result {
                case .success(let list):
                    self.error = nil
                    if keep && self.selectNext.isEmpty && list == self.all { self.loading = false; self.refreshColumns(); return }
                    self.all = list
                    self.arrange()
                    self.refreshColumns()
                case .failure(let e):
                    self.arrangeRun += 1
                    self.all = []
                    self.publish([], [], [:])
                    self.loading = false
                    self.error = e as? FileError ?? FileError(code: EIO, path: p)
                }
            }
        }
    }

    /// Opens a folder for watching, away from the main thread. It starts before the folder is read, so no change falls in between.
    private func makeWatcher(_ p: String) -> DispatchSourceFileSystemObject? {
        let fd = open(p, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        s.setCancelHandler { close(fd) }
        s.setEventHandler { [weak self] in
            guard let self, self.path == p, !self.refreshQueued else { return }
            self.refreshQueued = true
            // A burst of changes makes one refresh.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.refreshQueued = false; self.load(keep: true) }
        }
        s.resume()
        return s
    }

    /// Sorts and groups away from the main thread, then shows the result.
    private func arrange() {
        arrangeRun += 1
        let g = arrangeRun, list = all, p = prefs, hidden = Settings.shared.data.showHidden, flat = isSearch
        let work = { () -> (([Row], [FileItem], [String: Int]), LeftOut) in (Pane.arranged(list, p, hidden: hidden || flat), p.mode == .photos ? LeftOut(list, hidden: hidden || flat) : LeftOut()) }
        if list.count < 2000 {
            let (r, out) = work()
            leftOut = out
            publish(r.0, r.1, r.2)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let (r, out) = work()
            DispatchQueue.main.async { if let self, self.arrangeRun == g { self.leftOut = out; self.publish(r.0, r.1, r.2) } }
        }
    }
    private func publish(_ r: [Row], _ i: [FileItem], _ index: [String: Int]) {
        rows = r; items = i; rowOf = index
        loading = false
        let wanted = selectNext.filter { index[$0] != nil }
        if !wanted.isEmpty {
            selection = Set(wanted)
            reveal = wanted.first
            selectNext = []
        } else if prefs.mode != .columns || isSearch {
            let kept = selection.filter { index[$0] != nil }
            if kept != selection { selection = kept } else { selectionChanged() }
        }
        version += 1
    }

    static func arranged(_ list: [FileItem], _ p: ViewPrefs, hidden: Bool) -> ([Row], [FileItem], [String: Int]) {
        var items = hidden ? list : list.filter { !$0.hidden }
        // What isn't shown mustn't be in the list either, or Select All and Delete would reach it.
        if p.mode == .photos { items = items.filter(\.isPhoto) }
        items = sorted(items, p)
        var rows: [Row] = []
        rows.reserveCapacity(items.count)
        let group = p.mode == .photos ? .none : p.group
        if group == .none {
            rows = items.map { .item($0) }
        } else {
            var order: [String] = [], buckets: [String: [FileItem]] = [:]
            let now = Date()
            for i in items {
                let k = groupName(i, group, now)
                if buckets[k] == nil { order.append(k) }
                buckets[k, default: []].append(i)
            }
            if group == .type || group == .letter { order.sort { a, b in a != b && (a == "Folder" || (b != "Folder" && a.localizedStandardCompare(b) == .orderedAscending)) } }
            items = []
            for k in order { rows.append(.header(k)); for i in buckets[k]! { rows.append(.item(i)); items.append(i) } }
        }
        var index: [String: Int] = [:]
        index.reserveCapacity(items.count)
        for (n, r) in rows.enumerated() { if let i = r.item { index[i.path] = n } }
        return (rows, items, index)
    }
    static func sorted(_ list: [FileItem], _ p: ViewPrefs) -> [FileItem] {
        func byName(_ a: FileItem, _ b: FileItem) -> Bool { a.sortKey == b.sortKey ? a.name < b.name : a.sortKey < b.sortKey }
        func less(_ a: FileItem, _ b: FileItem) -> Bool {
            if a.browsable != b.browsable { return a.browsable }
            let (x, y) = p.ascending ? (a, b) : (b, a)
            switch p.sort {
            case .name: return byName(x, y)
            case .modified: return a.modified == b.modified ? byName(a, b) : x.modified < y.modified
            case .created: return a.created == b.created ? byName(a, b) : x.created < y.created
            case .size: return a.size == b.size ? byName(a, b) : x.size < y.size
            case .type: return a.typeName == b.typeName ? byName(a, b) : x.typeName < y.typeName
            }
        }
        return list.sorted(by: less)
    }
    private static func groupName(_ i: FileItem, _ g: GroupKey, _ now: Date) -> String {
        switch g {
        case .none: return ""
        case .type: return i.typeName
        case .letter: return i.name.first.map { $0.isLetter ? String($0).uppercased() : "#" } ?? "#"
        case .size:
            if i.isDir { return "Folders" }
            return i.size == 0 ? "Empty" : i.size < 100_000 ? "Small (under 100 KB)" : i.size < 10_000_000 ? "Medium (under 10 MB)" : i.size < 1_000_000_000 ? "Large (under 1 GB)" : "Huge"
        case .modified:
            let c = Calendar.current
            if c.isDateInToday(i.modified) { return "Today" }
            if c.isDateInYesterday(i.modified) { return "Yesterday" }
            if now.timeIntervalSince(i.modified) < 7 * 86400 { return "Last 7 days" }
            return Fmt.month(i.modified)
        }
    }

    func setPrefs(_ change: (inout ViewPrefs) -> Void) {
        var p = prefs
        change(&p)
        guard p != prefs else { return }
        let toColumns = p.mode == .columns && prefs.mode != .columns
        if prefs.mode == .columns && p.mode != .columns { columns = []; selection = [] }
        if p.mode == .photos && prefs.mode != .photos { beforePhotos = (path, prefs.mode) }
        prefs = p
        if !isHome { Settings.shared.remember(p, for: path) }
        if toColumns { selection = [] }
        arrange()
        refreshColumns()
    }
    /// Out of Photos, back to the view before it.
    func leavePhotos() { setPrefs { $0.mode = beforePhotos.flatMap { $0.path == path ? $0.mode : nil } ?? .details } }
    func sort(by k: SortKey) { setPrefs { if $0.sort == k { $0.ascending.toggle() } else { $0.sort = k; $0.ascending = k == .name || k == .type } } }

    private func selectionChanged() {
        var n: Int64 = 0
        for s in selection { if let r = rowOf[s], let i = rows[r].item { n += i.size } }
        selectedSize = n
    }

    // MARK: Columns

    func pick(_ i: FileItem, column c: Int) {
        guard columns.indices.contains(c) else { return }
        columns = Array(columns[...c])
        selection = [i.path]
        if i.browsable { columns.append(Column1(id: i.path, items: [])); fillColumn(i.path) }
    }
    private func refreshColumns() {
        guard prefs.mode == .columns, !isSearch else { return }
        if columns.first?.id != path { columns = [Column1(id: path, items: items)] } else { columns[0].items = items }
        for c in columns.dropFirst() { fillColumn(c.id) }
    }
    private func fillColumn(_ p: String) {
        let prefs = prefs, hidden = Settings.shared.data.showHidden
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let list = (try? Lister.list(p)).map { Pane.sorted(hidden ? $0 : $0.filter { !$0.hidden }, prefs) }
            DispatchQueue.main.async {
                guard let self, let n = self.columns.firstIndex(where: { $0.id == p }) else { return }
                if let list { self.columns[n].items = list } else { self.columns = Array(self.columns[..<n]) }
            }
        }
    }

    // MARK: Search

    private func queueSearch() {
        searchTimer?.cancel()
        generation += 1
        guard isSearch else { searching = false; all = []; load(keep: false); return }
        let w = DispatchWorkItem { [weak self] in self?.runSearch() }
        searchTimer = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }
    private func runSearch() {
        let q = SearchQuery(search)
        generation += 1
        searchRun += 1
        all = []
        guard !q.isEmpty else { publish([], [], [:]); return }
        searching = true
        let run = searchRun, root = isHome ? Paths.home : path, whole = everywhere, hidden = Settings.shared.data.showHidden
        let stop = { [weak self] in self.map { $0.searchRun != run || !$0.isSearch } ?? true }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let add: ([FileItem]) -> Void = { more in
                DispatchQueue.main.async { if let self, !stop() { self.all += more; self.arrange() } }
            }
            if whole { SearchEngine.everywhere(q, hidden: hidden, stop: stop, found: add) }
            else { SearchEngine.folder(root, q, hidden: hidden, stop: stop, found: add) }
            DispatchQueue.main.async { if let self, self.searchRun == run { self.searching = false; self.arrange() } }
        }
    }
    private var searchRun = 0
    /// After a change on disk, search results that are gone leave the list.
    private func dropMissing() {
        let list = all, run = searchRun
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let there = list.compactMap { Lister.item($0.path) }
            DispatchQueue.main.async {
                guard let self, self.searchRun == run, self.all.count == list.count else { return }
                self.all = there
                self.arrange()
            }
        }
    }

    // MARK: Compare

    func compare(with other: Pane?) {
        guard let other, !isHome, !other.isHome else { if !marks.isEmpty { marks = [:]; version += 1 }; return }
        var there: [String: FileItem] = [:]
        for i in other.everything { there[i.name] = i }
        var m: [String: CompareMark] = [:]
        for i in everything {
            guard let o = there[i.name] else { m[i.path] = .onlyHere; continue }
            if i.isDir || o.isDir { continue }
            let gap = i.modified.timeIntervalSince(o.modified)
            if abs(gap) > 2 { m[i.path] = gap > 0 ? .newer : .older } else if i.size != o.size { m[i.path] = .differs }
        }
        if m != marks { marks = m; version += 1 }
    }
}

/// The folders and files Photos view doesn't show.
struct LeftOut: Equatable {
    var folders = 0, files = 0
    var count: Int { folders + files }
    init() {}
    init(_ list: [FileItem], hidden: Bool) {
        for i in list where (hidden || !i.hidden) && !i.isPhoto { if i.browsable { folders += 1 } else { files += 1 } }
    }
    var text: String { [folders > 0 ? Fmt.count(folders, "folder") : nil, files > 0 ? Fmt.count(files, "file") : nil].compactMap { $0 }.joined(separator: " and ") }
}

final class Tab: ObservableObject, Identifiable {
    let id = UUID()
    @Published var panes: [Pane] { didSet { wire() } }
    @Published var active = 0
    @Published var sync = false
    @Published var compare = false { didSet { runCompare() } }
    private var bag: Set<AnyCancellable> = []

    init(_ paths: [String]) {
        panes = paths.isEmpty ? [Pane(Pane.homePath)] : paths.prefix(2).map { Pane($0) }
        wire()
    }
    var pane: Pane { panes[min(active, panes.count - 1)] }
    var other: Pane? { panes.count > 1 ? panes[active == 0 ? 1 : 0] : nil }
    var paths: [String] { panes.map(\.path) }

    private var following = false
    private func wire() {
        bag = []
        for (n, p) in panes.enumerated() {
            p.onNavigate = { [weak self] from, to in self?.follow(n, from, to) }
            p.$path.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }.store(in: &bag)
            p.$version.dropFirst().debounce(for: .milliseconds(60), scheduler: DispatchQueue.main)
                .sink { [weak self] _ in self?.runCompare() }.store(in: &bag)
        }
    }
    private func runCompare() {
        guard panes.count > 1 else { panes.first?.compare(with: nil); return }
        panes[0].compare(with: compare ? panes[1] : nil)
        panes[1].compare(with: compare ? panes[0] : nil)
    }
    /// Repeats the step one pane made (into a subfolder, or up) in the other, when it has the same folder.
    private func follow(_ n: Int, _ from: String, _ to: String) {
        guard sync, !following, panes.count > 1 else { return }
        let o = panes[1 - n]
        guard !o.isHome, !from.isEmpty, !to.isEmpty else { return }
        following = true
        defer { following = false }
        if Paths.contains(from, to) {
            let next = o.path + to.dropFirst(from == "/" ? 0 : from.count)
            if Paths.isDirectory(next) { o.go(next) }
        } else if Paths.contains(to, from) {
            let steps = from.split(separator: "/").count - to.split(separator: "/").count
            var p = o.path
            for _ in 0..<steps { p = Paths.parent(p) }
            o.go(p)
        }
    }
}

struct Volume: Identifiable, Equatable {
    let id: String
    let name: String
    let total: Int64, free: Int64
    let local: Bool, ejectable: Bool
    /// An opened .dmg or .iso. It is a volume to macOS, though not a drive to anybody else.
    let image: Bool

    func eject(_ failed: @escaping (String) -> Void) {
        // An image is let go as a whole; only unmounting it would leave it attached to the Mac.
        FileManager.default.unmountVolume(at: URL(fileURLWithPath: id), options: image ? [.allPartitionsAndEjectDisk] : []) { e in
            if let e { DispatchQueue.main.async { failed(e.localizedDescription) } }
        }
    }
}
/// The Mac's disks and mounted servers, read in the background so an offline one can't hold up the window.
final class Volumes: ObservableObject {
    static let shared = Volumes()
    @Published private(set) var list: [Volume] = []
    private init() {
        refresh()
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
    }
    private var pretended = false
    /// For the pictures in the README.
    func pretend(_ v: [Volume]) { pretended = true; list = v }
    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsLocalKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsBrowsableKey]
            let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? []
            let session = DASessionCreate(nil)
            let v = urls.compactMap { u -> Volume? in
                // Volumes macOS keeps for itself, such as the private copy it runs a downloaded app from, stay out.
                guard let r = try? u.resourceValues(forKeys: Set(keys)), r.volumeIsBrowsable != false else { return nil }
                let important = r.volumeAvailableCapacityForImportantUsage ?? 0
                return Volume(id: u.path, name: r.volumeName ?? u.lastPathComponent, total: Int64(r.volumeTotalCapacity ?? 0),
                              free: important > 0 ? important : Int64(r.volumeAvailableCapacity ?? 0), local: r.volumeIsLocal ?? true,
                              ejectable: (r.volumeIsEjectable ?? false) || (r.volumeIsRemovable ?? false) || !(r.volumeIsLocal ?? true), image: Volumes.isImage(u, session))
            }
            DispatchQueue.main.async { if v != self.list, !self.pretended { self.list = v } }
        }
    }
    private static func isImage(_ u: URL, _ session: DASession?) -> Bool {
        guard let session, let disk = DADiskCreateFromVolumePath(nil, session, u as CFURL), let d = DADiskCopyDescription(disk) as? [CFString: Any] else { return false }
        return d[kDADiskDescriptionDeviceModelKey] as? String == "Disk Image" || d[kDADiskDescriptionDeviceProtocolKey] as? String == "Virtual Interface"
    }
}

enum Sheet: Identifiable {
    case properties([FileItem]), batchRename([FileItem]), connect, favorite(String), defaultApp(FileItem, UTType)
    var id: String { switch self { case .properties: return "p"; case .batchRename: return "b"; case .connect: return "c"; case .favorite: return "f"; case .defaultApp: return "d" } }
}

/// Everything one window shows.
final class Browser: ObservableObject {
    @Published var tabs: [Tab] { didSet { wire(); saveTabs() } }
    @Published var current: UUID { didSet { showSettings = false; saveTabs(); nameWindow() } }
    @Published var showSettings = false { didSet { if !showSettings { settingsPage = .general } } }
    @Published var settingsPage = SettingsView.Page.general
    @Published var editing = false
    @Published var sheet: Sheet?
    @Published var focusSearch = 0
    @Published var focusAddress = 0
    @Published var message: String?
    weak var window: NSWindow? { didSet { nameWindow() } }
    private var closed: [[String]] = []
    private var bag: Set<AnyCancellable> = []
    /// The clipboard; the tests use one of their own.
    static var board = NSPasteboard(name: .general)
    static var cut: (paths: Set<String>, change: Int) = ([], -1)

    init(tabs paths: [[String]]?, at front: Int = 0) {
        let t = (paths ?? [[Pane.homePath]]).map { Tab($0) }
        let first = t.isEmpty ? [Tab([])] : t
        tabs = first
        current = first[first.indices.contains(front) ? front : 0].id
        wire()
    }
    private func wire() {
        bag = []
        for t in tabs {
            t.objectWillChange.sink { [weak self] in
                DispatchQueue.main.async { self?.objectWillChange.send(); self?.saveTabs(); self?.nameWindow() }
            }.store(in: &bag)
        }
    }
    /// For the next start: the tabs and which one is in front.
    func saveTabs() {
        guard window != nil else { return }
        let p = tabs.map(\.paths), n = tabs.firstIndex { $0.id == current } ?? 0
        if Settings.shared.data.lastTabs != p { Settings.shared.data.lastTabs = p }
        if Settings.shared.data.lastTab ?? 0 != n { Settings.shared.data.lastTab = n }
    }

    /// The window doesn't show its title, but macOS lists it in the Dock, the Window menu and Mission Control.
    private func nameWindow() {
        let t = tab.panes.map(\.title).joined(separator: " | ")
        if let window, window.title != t { window.title = t }
    }

    var tab: Tab { tabs.first { $0.id == current } ?? tabs[0] }
    var pane: Pane { tab.pane }

    // MARK: Tabs

    func open(_ path: String, inNewTab: Bool = false) {
        showSettings = false
        if inNewTab { addTab([path]) } else { pane.go(path) }
    }
    func addTab(_ paths: [String]) {
        let t = Tab(paths)
        let at = (tabs.firstIndex { $0.id == current } ?? tabs.count - 1) + 1
        tabs.insert(t, at: at)
        current = t.id
    }
    func close(_ t: Tab) {
        guard let n = tabs.firstIndex(where: { $0.id == t.id }) else { return }
        closed.append(t.paths)
        if tabs.count == 1 { window?.performClose(nil); return }
        tabs.remove(at: n)
        if current == t.id { current = tabs[min(n, tabs.count - 1)].id }
    }
    func stepTab(_ d: Int) {
        let n = tabs.firstIndex { $0.id == current } ?? 0
        current = tabs[(n + d + tabs.count) % tabs.count].id
    }
    func use(_ w: Workspace) {
        guard !w.tabs.isEmpty else { return }
        let t = w.tabs.map { Tab($0) }
        tabs = t
        current = t[0].id
    }
    func saveWorkspace() {
        guard let name = ask("Save these tabs as a workspace", text: "Workspace \(Settings.shared.data.workspaces.count + 1)", button: "Save") else { return }
        Settings.shared.data.workspaces.append(Workspace(name: name, tabs: tabs.map(\.paths)))
    }

    // MARK: Opening

    func openItems(_ items: [FileItem]) {
        let folders = items.filter(\.browsable), files = items.filter { !$0.browsable }
        if files.count > 15, !confirm("Open \(files.count) files at once?", "Each one opens in its own app.", "Open") { return }
        if folders.count == 1 && files.isEmpty { pane.go(folders[0].path) } else { folders.forEach { open($0.path, inNewTab: true) } }
        for f in files { launch(f) }
    }
    /// Opens a file in its own app or in the one given. Every way to open a file comes through here, so Home knows about it.
    func launch(_ f: FileItem, with app: URL? = nil) {
        Settings.shared.addRecent(f.path)
        if let app { NSWorkspace.shared.open([f.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) } else { NSWorkspace.shared.open(f.url) }
    }

    // MARK: Commands

    func can(_ c: Cmd) -> Bool {
        let p = pane, n = p.showsHome ? p.selectedItems.count : p.selection.count, single = n == 1
        switch c {
        case .open where p.showsHome: return !p.selection.isEmpty
        case .open, .openInTab, .quickLook, .compress, .addToShelf, .share, .cut, .copy, .duplicate, .makeAlias, .batchRename, .trash, .deleteForever: return n > 0
        case .rename: return single
        case .showContents: return single && p.selectedItems.first?.isPackage == true
        case .extract: return p.selectedItems.contains { Kinds.extractable.contains($0.ext) }
        case .paste: return !p.isHome && !pasteboardPaths().isEmpty
        case .newFolder, .newFile, .terminal, .reveal, .copyPath, .properties: return !p.isHome || n > 0
        case .undo: return History.shared.undoTitle != nil
        case .redo: return History.shared.redoTitle != nil
        case .back: return p.canBack
        case .forward: return p.canForward
        case .up: return p.canUp
        case .reopenTab: return !closed.isEmpty
        case .sync, .compare, .otherPane: return tab.panes.count > 1
        case .details, .list, .icons: return true
        case .columns, .photos: return !p.showsHome
        default: return true
        }
    }

    /// For commands that switch something on and off, whether it's on.
    func isOn(_ c: Cmd) -> Bool? {
        let d = Settings.shared.data
        switch c {
        case .toggleHidden: return d.showHidden
        case .toggleSidebar: return d.showSidebar
        case .toggleDetails: return d.showDetails
        case .split: return tab.panes.count > 1
        case .sync: return tab.sync
        case .compare: return tab.compare
        default: return nil
        }
    }

    func perform(_ c: Cmd) {
        guard can(c) else { NSSound.beep(); return }
        let p = pane, paths = p.selectedPaths, items = p.selectedItems, dir = p.target
        let jobs = JobCenter.shared
        switch c {
        case .newWindow: App.shared.openWindow(tabs: nil)
        case .newTab: addTab([Pane.homePath])
        case .closeTab: if showSettings { showSettings = false } else { close(tab) }
        case .reopenTab: if let t = closed.popLast() { addTab(t) }
        case .newFolder, .newFile:
            guard !p.isHome else { return }
            do {
                let made = try Ops.create(folder: c == .newFolder, in: dir, name: c == .newFolder ? "New folder" : "New file.txt")
                p.load(keep: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { p.selection = [made]; p.reveal = made; p.renaming = made }
            } catch { message = error.localizedDescription }
        case .open:
            if p.showsHome, items.isEmpty { if let place = p.selection.first { p.go(place) } } else { openItems(items) }
        case .showContents: if let i = items.first { p.go(i.path) }
        case .openInTab: items.filter(\.browsable).forEach { open($0.path, inNewTab: true) }
        case .quickLook: Peek.shared.toggle(self)
        case .properties: sheet = .properties(items.isEmpty ? [Lister.item(p.path)].compactMap { $0 } : items)
        case .compress: jobs.start("Compressing to “\(Ops.archiveName(for: paths))”") { [Ops.compress(paths, job: $0)].compactMap { $0 } }
        case .extract:
            for i in items where Kinds.extractable.contains(i.ext) {
                jobs.start("Extracting “\(i.name)”") { [Ops.extract(i.path, into: Paths.parent(i.path), job: $0)].compactMap { $0 } }
            }
        case .addToShelf: addToShelf(paths)
        case .terminal:
            let folder = items.first(where: \.browsable)?.path ?? dir
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                NSWorkspace.shared.open([URL(fileURLWithPath: folder, isDirectory: true)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
        case .reveal: NSWorkspace.shared.activateFileViewerSelecting((paths.isEmpty ? [dir] : paths).map { URL(fileURLWithPath: $0) })
        case .share:
            if let v = window?.contentView {
                let at = v.convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
                NSSharingServicePicker(items: items.map(\.url)).show(relativeTo: NSRect(origin: at, size: CGSize(width: 1, height: 1)), of: v, preferredEdge: .minY)
            }
        case .undo: jobs.undo(redo: false)
        case .redo: jobs.undo(redo: true)
        case .cut, .copy:
            copyToPasteboard(paths)
            Browser.cut = c == .cut ? (Set(paths), Browser.board.changeCount) : ([], -1)
            tab.panes.forEach { $0.objectWillChange.send() }
        case .paste:
            let from = pasteboardPaths(), move = Browser.cut.change == Browser.board.changeCount
            if move { Browser.cut = ([], -1); Browser.board.clearContents() }
            jobs.transfer(from, into: dir, move: move)
        case .duplicate: for (folder, group) in Dictionary(grouping: paths, by: Paths.parent) { jobs.transfer(group, into: folder, move: false) }
        case .makeAlias:
            for s in paths {
                let d = Paths.parent(s), to = Paths.join(d, Paths.free(d, Paths.name(s)))
                if symlink(s, to) == 0 { History.shared.add("Make Link", [.trash(to)]) } else { message = FileError(code: errno, path: to).localizedDescription }
            }
            p.load(keep: true)
        case .rename:
            guard p.showsHome else { p.renaming = paths.first; return }
            // Home has no list to type in.
            guard let i = items.first, let name = ask("Rename", text: i.name, button: "Rename") else { return }
            rename(i.path, to: name)
            let new = Paths.join(Paths.parent(i.path), name)
            if !Paths.exists(i.path), Paths.exists(new) { Settings.shared.data.recents = Settings.shared.data.recents.map { $0 == i.path ? new : $0 } }
        case .batchRename: sheet = .batchRename(items)
        case .trash:
            if Settings.shared.data.confirmTrash, !confirm("Move \(describe(items)) to the Trash?", "You can undo this.", "Move to Trash") { return }
            jobs.trash(paths)
        case .deleteForever:
            guard confirm("Delete \(describe(items)) permanently?", "This can't be undone.", "Delete", critical: true) else { return }
            jobs.start("Deleting \(Fmt.count(paths.count, "item"))") { Ops.deleteForever(paths, job: $0); return [] }
        case .copyPath:
            Browser.board.clearContents()
            Browser.board.setString((paths.isEmpty ? [dir] : paths).joined(separator: "\n"), forType: .string)
        case .selectAll: p.selection = Set(p.items.map(\.path))
        case .invertSelection: p.selection = Set(p.items.map(\.path)).subtracting(p.selection)
        case .find: p.everywhere = false; focusSearch += 1
        case .findEverywhere: p.everywhere = true; focusSearch += 1
        case .details: setView(.details, p)
        case .list: setView(.list, p)
        case .icons: setView(.icons, p)
        case .columns: p.setPrefs { $0.mode = .columns }
        case .photos: p.setPrefs { $0.mode = .photos }
        case .toggleHidden: Settings.shared.data.showHidden.toggle()
        case .toggleSidebar: Settings.shared.data.showSidebar.toggle()
        case .toggleDetails: Settings.shared.data.showDetails.toggle()
        case .split: toggleSplit()
        case .sync: tab.sync.toggle()
        case .compare: tab.compare.toggle()
        case .editLayout: editing.toggle()
        case .refresh: p.refresh(); Volumes.shared.refresh()
        case .back: p.back()
        case .forward: p.forward()
        case .up: p.up()
        case .home: open(Pane.homePath)
        case .address: focusAddress += 1
        case .nextTab: stepTab(1)
        case .previousTab: stepTab(-1)
        case .otherPane: tab.active = 1 - tab.active
        case .connect: sheet = .connect
        case .settings: showSettings.toggle()
        case .palette: Palette.toggle(self)
        }
    }

    /// On Home the view is that of the recently opened files.
    func setView(_ m: ViewMode, _ p: Pane) { if p.showsHome { Settings.shared.recentView = m } else { p.setPrefs { $0.mode = m } } }

    func toggleSplit() {
        let t = tab
        if t.panes.count > 1 {
            t.compare = false; t.sync = false
            t.panes.remove(at: 1 - t.active)
            t.active = 0
        } else {
            t.panes.append(Pane(t.pane.path))
            t.active = 1
        }
    }
    func addToShelf(_ paths: [String]) {
        let have = Settings.shared.data.shelf
        Settings.shared.data.shelf = have + paths.filter { !have.contains($0) }
    }

    /// Files dropped on a folder: moved on the same disk, copied to another one, and always copied with ⌥.
    static func drop(_ paths: [String], into dir: String, copy: Bool? = nil) {
        // A folder can't go into itself, and dropping something where it already is leaves it alone.
        let paths = paths.filter { !Paths.contains($0, dir) && (Paths.parent($0) != dir || copy ?? NSEvent.modifierFlags.contains(.option)) }
        guard !dir.isEmpty, let first = paths.first else { return }
        var a = stat(), b = stat()
        let same = stat(first, &a) == 0 && stat(dir, &b) == 0 && a.st_dev == b.st_dev
        JobCenter.shared.transfer(paths, into: dir, move: !(copy ?? (NSEvent.modifierFlags.contains(.option) || !same)))
    }

    func rename(_ path: String, to name: String) {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty, new != Paths.name(path) else { return }
        let job = Job("Rename")
        let made = Ops.rename([(path, new)], job: job)
        if let e = job.failures.first { message = e }
        JobCenter.shared.finished.send(made)
    }

    // MARK: Pasteboard and questions

    private func copyToPasteboard(_ paths: [String]) {
        Browser.board.clearContents()
        Browser.board.writeObjects(paths.map { NSURL(fileURLWithPath: $0) })
    }
    func pasteboardPaths() -> [String] {
        (Browser.board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.path)
    }
    private func describe(_ i: [FileItem]) -> String { i.count == 1 ? "“\(i[0].name)”" : Fmt.count(i.count, "item") }
    func confirm(_ title: String, _ text: String, _ button: String, critical: Bool = false) -> Bool {
        Dialog.run(title, text, symbol: critical ? "trash.slash" : button == "Move to Trash" ? "trash" : "questionmark", buttons: [button, "Cancel"], critical: critical, over: window).button == 0
    }
    func ask(_ title: String, text: String, button: String) -> String? {
        let a = Dialog.run(title, symbol: "pencil", buttons: [button, "Cancel"], field: text, over: window)
        guard a.button == 0 else { return nil }
        let t = a.text.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }

    func connect(_ address: String) {
        var a = address.trimmingCharacters(in: .whitespaces)
        if a.hasPrefix("\\\\") { a = "smb:" + a.replacingOccurrences(of: "\\", with: "/") }
        if !a.contains("://") { a = "smb://" + a }
        guard let u = URL(string: a), let scheme = u.scheme?.lowercased(), u.host != nil else { message = "That isn't a server address."; return }
        guard ["smb", "afp", "nfs", "http", "https", "ftp", "cifs"].contains(scheme) else { message = "Tern can't connect to “\(scheme)” servers yet."; return }
        var request: AsyncRequestID?
        let code = NetFSMountURLAsync(u as CFURL, nil, nil, nil, nil, nil, &request, .main) { [weak self] status, _, points in
            Volumes.shared.refresh()
            if status == 0, let p = (points as? [String])?.first { self?.open(p) }
            else if status > 0, status != ECANCELED { self?.message = "Couldn't connect to \(u.host ?? "the server"): \(String(cString: strerror(status)))" }
        }
        if code != 0 { message = "Couldn't connect to \(u.host ?? "the server")." }
    }

    /// Plain keys (Space, Return, F2…) reach commands from the file lists; false lets the list handle the key.
    func handleKey(_ e: NSEvent) -> Bool {
        let s = Shortcut(event: e)
        guard let c = Cmd.matching(s), s.menuKey == nil, can(c) else { return false }
        perform(c)
        return true
    }
}
