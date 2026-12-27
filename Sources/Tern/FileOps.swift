import AppKit
import Combine

/// One running file operation, shown in the jobs panel. It can be paused, resumed and cancelled.
final class Job: ObservableObject, Identifiable {
    enum State { case running, paused, done, failed, cancelled }
    let id = UUID()
    let title: String
    @Published private(set) var detail = ""
    @Published private(set) var fraction: Double?
    @Published private(set) var state: State = .running
    @Published private(set) var problems: [String] = []

    private let cond = NSCondition()
    private var paused = false, stopped = false
    private var total: Int64 = 0, done: Int64 = 0, lastPost = 0.0
    private var found: [String] = []

    init(_ title: String) { self.title = title }

    var isCancelled: Bool { cond.lock(); defer { cond.unlock() }; return stopped }
    /// Waits while the job is paused; false means it was cancelled.
    func proceed() -> Bool {
        cond.lock(); defer { cond.unlock() }
        while paused && !stopped { cond.wait() }
        return !stopped
    }
    func togglePause() {
        cond.lock(); paused.toggle(); let p = paused; cond.broadcast(); cond.unlock()
        state = p ? .paused : .running
    }
    func cancel() { cond.lock(); stopped = true; cond.broadcast(); cond.unlock() }

    func expect(_ units: Int64) { cond.lock(); total += units; cond.unlock() }
    func advance(_ units: Int64, _ name: String) {
        cond.lock()
        done += units
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastPost > 0.08 else { cond.unlock(); return }
        lastPost = now
        let f = total > 0 ? min(1, Double(done) / Double(total)) : nil
        cond.unlock()
        DispatchQueue.main.async { self.fraction = f; self.detail = name }
    }
    func note(_ e: Error) {
        cond.lock()
        if found.count < 200 { found.append(e.localizedDescription) }
        cond.unlock()
    }
    var failures: [String] { cond.lock(); defer { cond.unlock() }; return found }
    fileprivate func finish() {
        problems = failures
        state = isCancelled ? .cancelled : (problems.isEmpty ? .done : .failed)
        fraction = 1
        detail = state == .cancelled ? "Cancelled" : (problems.isEmpty ? "Done" : Fmt.count(problems.count, "problem"))
    }
}

/// Undo and redo. A step only ever moves something back or puts it in the Trash, so undoing can't destroy a file.
final class History {
    enum Step { case move(from: String, to: String), trash(String) }
    struct Entry { let title: String; let steps: [Step] }
    static let shared = History()
    private var undos: [Entry] = [], redos: [Entry] = []
    private let lock = NSLock()

    var undoTitle: String? { lock.lock(); defer { lock.unlock() }; return undos.last?.title }
    var redoTitle: String? { lock.lock(); defer { lock.unlock() }; return redos.last?.title }

    /// `steps` are what undoes the operation, in the order to run them.
    func add(_ title: String, _ steps: [Step]) {
        guard !steps.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        undos.append(Entry(title: title, steps: steps))
        if undos.count > 100 { undos.removeFirst() }
        redos = []
    }
    func take(redo: Bool) -> Entry? { lock.lock(); defer { lock.unlock() }; return redo ? redos.popLast() : undos.popLast() }

    /// Runs an entry and stores what reverses it on the other stack.
    func run(_ e: Entry, redo: Bool, job: Job) {
        var inverse: [Step] = []
        for s in e.steps {
            do {
                switch s {
                case .move(let from, let to):
                    try Ops.moveOne(from, to, job: job)
                    inverse.append(.move(from: to, to: from))
                case .trash(let p):
                    inverse.append(.move(from: try Ops.trashOne(p), to: p))
                }
            } catch { job.note(error) }
        }
        guard !inverse.isEmpty else { return }
        let back = Entry(title: e.title, steps: inverse.reversed())
        lock.lock()
        if redo { undos.append(back) } else { redos.append(back) }
        lock.unlock()
    }
}

enum Conflict { case replace, keepBoth, skip, cancel }

enum Ops {
    // MARK: Single steps (safe to call from any thread)

    /// Renames without ever replacing what is at `to`; copies and then removes when the disk differs.
    static func moveOne(_ from: String, _ to: String, job: Job) throws {
        if renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 { return }
        var code = errno
        // The same file under a new capitalisation ("a.txt" to "A.txt") counts as existing on most Mac disks.
        if code == EEXIST, from != to, sameFile(from, to), Darwin.rename(from, to) == 0 { return }
        if code == ENOTSUP || code == EINVAL, !Paths.contains(from, to) {
            if Paths.exists(to) { throw FileError(code: EEXIST, path: to) }
            if Darwin.rename(from, to) == 0 { return }
            code = errno
        }
        guard code == EXDEV else { throw FileError(code: code, path: code == EEXIST ? to : from) }
        let before = job.failures.count
        copyTree([(from, to)], job: job)
        // The source is removed only when every part of it arrived.
        guard job.failures.count == before, !job.isCancelled else { throw FileError(code: ECANCELED, path: from) }
        try FileManager.default.removeItem(atPath: from)
    }
    private static func sameFile(_ a: String, _ b: String) -> Bool {
        var x = stat(), y = stat()
        return lstat(a, &x) == 0 && lstat(b, &y) == 0 && x.st_ino == y.st_ino && x.st_dev == y.st_dev && a.lowercased() == b.lowercased()
    }

    /// The tests put a folder of their own here, so they never touch the person's Trash.
    static var testTrash: String?
    /// Moves to the Trash and returns where it went.
    static func trashOne(_ path: String) throws -> String {
        if let t = testTrash {
            let to = Paths.join(t, UUID().uuidString)
            guard renamex_np(path, to, UInt32(RENAME_EXCL)) == 0 else { throw FileError(code: errno, path: path) }
            return to
        }
        var out: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &out)
        return out?.path ?? path
    }

    private struct Entry { let src: String; let dst: String; let size: Int64; let link: Bool }

    /// Copies whole trees, several files at once. It never overwrites: an existing target is reported as a problem.
    static func copyTree(_ pairs: [(String, String)], job: Job) {
        var dirs: [(String, String)] = [], files: [Entry] = []
        func scan(_ s: String, _ d: String) {
            guard job.proceed() else { return }
            var st = stat()
            guard lstat(s, &st) == 0 else { job.note(FileError(code: errno, path: s)); return }
            switch st.st_mode & S_IFMT {
            case S_IFDIR:
                dirs.append((s, d))
                do {
                    guard let h = opendir(s) else { throw FileError(code: errno, path: s) }
                    var names: [String] = []
                    while let e = readdir(h) {
                        let n = Int(e.pointee.d_namlen) + 1
                        let name = withUnsafePointer(to: &e.pointee.d_name) {
                            $0.withMemoryRebound(to: CChar.self, capacity: n) { String(cString: $0) }
                        }
                        if name != "." && name != ".." { names.append(name) }
                    }
                    closedir(h)
                    for n in names { scan(Paths.join(s, n), Paths.join(d, n)) }
                } catch { job.note(error) }
            case S_IFREG: files.append(Entry(src: s, dst: d, size: Int64(st.st_size), link: false))
            case S_IFLNK: files.append(Entry(src: s, dst: d, size: 0, link: true))
            default: job.note(FileError(code: ENOTSUP, path: s)) // sockets and devices
            }
        }
        for (s, d) in pairs { scan(s, d) }
        // Each file counts a little on its own, so thousands of tiny files still move the bar.
        job.expect(files.reduce(0) { $0 + $1.size + 4096 })
        for (s, d) in dirs {
            guard job.proceed() else { return }
            if mkdir(d, 0o700) != 0 { job.note(FileError(code: errno, path: d)); _ = s }
        }
        DispatchQueue.concurrentPerform(iterations: files.count) { i in
            guard job.proceed() else { return }
            let f = files[i]
            do { try copyFile(f, job) } catch { if !job.isCancelled { job.note(error) } }
            job.advance(4096, Paths.name(f.src))
        }
        // Dates and permissions of folders go last, because adding files changes them.
        for (s, d) in dirs.reversed() { _ = copyfile(s, d, nil, copyfile_flags_t(COPYFILE_METADATA)) }
    }

    private final class CopyContext {
        let job: Job; let name: String; var seen: Int64 = 0
        init(_ j: Job, _ n: String) { job = j; name = n }
    }
    private static let progress: copyfile_callback_t = { what, stage, state, _, _, ctx in
        guard let ctx else { return COPYFILE_CONTINUE }
        let c = Unmanaged<CopyContext>.fromOpaque(ctx).takeUnretainedValue()
        if what == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS {
            var n: off_t = 0
            copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &n)
            c.job.advance(n - c.seen, c.name)
            c.seen = n
        }
        return c.job.proceed() ? COPYFILE_CONTINUE : COPYFILE_QUIT
    }
    private static func copyFile(_ f: Entry, _ job: Job) throws {
        let ctx = CopyContext(job, Paths.name(f.src))
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(progress, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(ctx).toOpaque())
        // On the same APFS disk this shares the data instead of copying it, which is instant.
        if copyfile(f.src, f.dst, state, copyfile_flags_t(COPYFILE_CLONE_FORCE | COPYFILE_NOFOLLOW)) == 0 {
            job.advance(f.size, ctx.name)
            return
        }
        if errno == EEXIST { throw FileError(code: EEXIST, path: f.dst) }
        let flags = COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW
        if copyfile(f.src, f.dst, state, copyfile_flags_t(flags)) != 0 {
            let code = errno
            // Only a file this call created is cleaned up, never one that was already there.
            if code != EEXIST { unlink(f.dst) }
            throw FileError(code: code, path: code == EEXIST ? f.dst : f.src)
        }
        job.advance(f.size - ctx.seen, ctx.name)
        withExtendedLifetime(ctx) {}
    }

    // MARK: Whole operations (run on a background thread)

    /// Copies or moves items into a folder. `ask` decides about names that are taken.
    @discardableResult
    static func transfer(_ sources: [String], into dir: String, move: Bool, job: Job, ask: (String, Int) -> (Conflict, Bool)) -> [String] {
        var undo: [History.Step] = [], results: [String] = [], forAll: Conflict?
        var plan: [(String, String)] = [], taken: Set<String> = []
        for (i, s) in sources.enumerated() {
            guard Paths.exists(s) else { job.note(FileError(code: ENOENT, path: s)); continue }
            if Paths.isDirectory(s), Paths.contains(s, dir) {
                job.note(NSError(domain: "Tern", code: 1, userInfo: [NSLocalizedDescriptionKey: "“\(Paths.name(s))” can't go inside itself."]))
                continue
            }
            var name = Paths.name(s)
            // Replacing a folder with something that lives inside it would throw the source away too.
            let holdsSource = Paths.contains(Paths.join(dir, name), s)
            if Paths.parent(s) == dir {
                if move { continue } // already there
                name = Paths.free(dir, name, taken: taken)
            } else if taken.contains(name.lowercased()) {
                name = Paths.free(dir, name, taken: taken)
            } else if Paths.exists(Paths.join(dir, name)) {
                var c = forAll
                if c == nil {
                    let (choice, all) = ask(name, sources.count - i)
                    c = choice
                    if all { forAll = choice }
                }
                switch c! {
                case .cancel: job.cancel(); return []
                case .skip: continue
                case .keepBoth: name = Paths.free(dir, name, taken: taken)
                case .replace where holdsSource: name = Paths.free(dir, name, taken: taken)
                case .replace:
                    // What gets replaced goes to the Trash, so it can come back.
                    do {
                        let there = Paths.join(dir, name)
                        undo.append(.move(from: try trashOne(there), to: there))
                    } catch { job.note(error); continue }
                }
            }
            taken.insert(name.lowercased())
            plan.append((s, Paths.join(dir, name)))
        }
        if move {
            for (s, d) in plan {
                guard job.proceed() else { break }
                do {
                    try moveOne(s, d, job: job)
                    undo.insert(.move(from: d, to: s), at: 0)
                    results.append(d)
                } catch { if !job.isCancelled { job.note(error) } }
                job.advance(0, Paths.name(s))
            }
        } else {
            let fresh = plan.filter { !Paths.exists($0.1) }
            copyTree(fresh, job: job)
            for (_, d) in fresh where Paths.exists(d) { undo.insert(.trash(d), at: 0); results.append(d) }
        }
        History.shared.add(move ? "Move" : "Copy", undo)
        return results
    }

    static func trash(_ paths: [String], job: Job) {
        var undo: [History.Step] = []
        job.expect(Int64(paths.count))
        for p in paths {
            guard job.proceed() else { break }
            do { undo.append(.move(from: try trashOne(p), to: p)) } catch { job.note(error) }
            job.advance(1, Paths.name(p))
        }
        History.shared.add("Move to Trash", undo)
    }

    static func deleteForever(_ paths: [String], job: Job) {
        job.expect(Int64(paths.count))
        for p in paths {
            guard job.proceed() else { return }
            do { try FileManager.default.removeItem(atPath: p) } catch { job.note(error) }
            job.advance(1, Paths.name(p))
        }
    }

    static func checkName(_ name: String) throws {
        let bad: String?
        if name.trimmingCharacters(in: .whitespaces).isEmpty { bad = "The name can't be empty." }
        else if name.contains("/") || name.contains("\0") { bad = "A name can't contain “/”." }
        else if name == "." || name == ".." { bad = "“\(name)” is reserved." }
        else if name.utf8.count > 255 { bad = "That name is too long." }
        else { bad = nil }
        if let bad { throw NSError(domain: "Tern", code: 2, userInfo: [NSLocalizedDescriptionKey: bad]) }
    }

    /// Renames any number of files. Names may be swapped among themselves: everything steps aside first.
    @discardableResult
    static func rename(_ pairs: [(path: String, name: String)], job: Job) -> [String] {
        let changes = pairs.filter { Paths.name($0.path) != $0.name }
        do {
            for c in changes { try checkName(c.name) }
            if changes.count == 1 {
                let c = changes[0], to = Paths.join(Paths.parent(c.path), c.name)
                try moveOne(c.path, to, job: job)
                History.shared.add("Rename", [.move(from: to, to: c.path)])
                return [to]
            }
            let leaving = Set(changes.map(\.path)), targets = changes.map { Paths.join(Paths.parent($0.path), $0.name) }
            guard Set(targets.map { $0.lowercased() }).count == targets.count else {
                throw NSError(domain: "Tern", code: 3, userInfo: [NSLocalizedDescriptionKey: "Two files would get the same name."])
            }
            for (c, t) in zip(changes, targets) where Paths.exists(t) && !leaving.contains(t) && t.lowercased() != c.path.lowercased() {
                throw FileError(code: EEXIST, path: t)
            }
        } catch { job.note(error); return [] }

        var aside: [(orig: String, temp: String, target: String)] = [], undo1: [History.Step] = [], undo2: [History.Step] = [], out: [String] = []
        for c in changes {
            let dir = Paths.parent(c.path), temp = Paths.join(dir, ".tern-rename-\(UUID().uuidString)")
            do { try moveOne(c.path, temp, job: job); aside.append((c.path, temp, Paths.join(dir, c.name))) } catch { job.note(error) }
        }
        for a in aside {
            do {
                try moveOne(a.temp, a.target, job: job)
                undo1.append(.move(from: a.target, to: a.temp))
                undo2.append(.move(from: a.temp, to: a.orig))
                out.append(a.target)
            } catch {
                job.note(error)
                try? moveOne(a.temp, a.orig, job: job)
            }
        }
        History.shared.add("Rename", undo1 + undo2)
        return out
    }

    static func create(folder: Bool, in dir: String, name: String) throws -> String {
        try checkName(name)
        let p = Paths.join(dir, Paths.free(dir, name))
        if folder {
            guard mkdir(p, 0o755) == 0 else { throw FileError(code: errno, path: p) }
        } else {
            let fd = Darwin.open(p, O_CREAT | O_EXCL | O_WRONLY, 0o644)
            guard fd >= 0 else { throw FileError(code: errno, path: p) }
            close(fd)
        }
        History.shared.add(folder ? "New Folder" : "New File", [.trash(p)])
        return p
    }

    // MARK: Archives, through the system's own libarchive tool

    static func run(_ tool: String, _ args: [String], in dir: String? = nil, job: Job? = nil) -> (code: Int32, out: String, err: String) {
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        if let dir { p.currentDirectoryURL = URL(fileURLWithPath: dir, isDirectory: true) }
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, "", error.localizedDescription) }
        let watch = DispatchSource.makeTimerSource(queue: .global())
        watch.schedule(deadline: .now() + 0.2, repeating: 0.2)
        watch.setEventHandler { if job?.isCancelled == true, p.isRunning { p.terminate() } }
        watch.resume()
        var e = Data()
        let g = DispatchGroup()
        DispatchQueue.global().async(group: g) { e = err.fileHandleForReading.readDataToEndOfFile() }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        g.wait()
        p.waitUntilExit()
        watch.cancel()
        return (p.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
    }
    private static func toolError(_ text: String) -> NSError {
        let line = text.split(separator: "\n").first.map { $0.replacingOccurrences(of: "bsdtar: ", with: "") } ?? "The archive tool stopped."
        return NSError(domain: "Tern", code: 4, userInfo: [NSLocalizedDescriptionKey: line])
    }

    static func archiveName(for paths: [String]) -> String {
        guard let first = paths.first else { return "Archive.zip" }
        if paths.count == 1 { return (Paths.isDirectory(first) ? Paths.name(first) : Paths.stem(Paths.name(first))) + ".zip" }
        return Paths.name(Paths.parent(first)) + ".zip"
    }
    @discardableResult
    static func compress(_ paths: [String], job: Job) -> String? {
        guard let first = paths.first else { return nil }
        let dir = Paths.parent(first), out = Paths.join(dir, Paths.free(dir, archiveName(for: paths)))
        let temp = Paths.join(dir, ".tern-\(UUID().uuidString).zip")
        let r = run("/usr/bin/bsdtar", ["--no-mac-metadata", "-a", "-cf", temp] + paths.map { "./" + Paths.name($0) }, in: dir, job: job)
        do {
            guard r.code == 0, !job.isCancelled else { throw toolError(r.err) }
            try moveOne(temp, out, job: job)
            History.shared.add("Compress", [.trash(out)])
            return out
        } catch {
            unlink(temp)
            if !job.isCancelled { job.note(error) }
            return nil
        }
    }
    @discardableResult
    static func extract(_ archive: String, into dir: String, job: Job) -> String? {
        var stem = Paths.stem(Paths.name(archive))
        if Paths.ext(stem) == "tar" { stem = Paths.stem(stem) }
        do {
            // A folder of its own, so an archive can't replace anything next to it.
            let out = Paths.join(dir, Paths.free(dir, stem))
            guard mkdir(out, 0o755) == 0 else { throw FileError(code: errno, path: out) }
            let r = run("/usr/bin/bsdtar", ["-xf", archive, "-C", out], job: job)
            History.shared.add("Extract", [.trash(out)])
            if r.code != 0, !job.isCancelled { job.note(toolError(r.err)) }
            return out
        } catch { job.note(error); return nil }
    }
    static func archiveList(_ archive: String) -> [String] {
        run("/usr/bin/bsdtar", ["-tf", archive]).out.split(separator: "\n").map(String.init)
    }
}

/// Runs operations in the background and keeps the list the jobs panel shows.
final class JobCenter: ObservableObject {
    static let shared = JobCenter()
    @Published private(set) var jobs: [Job] = []
    /// Told when files changed, with the paths to select.
    let finished = PassthroughSubject<[String], Never>()

    func start(_ title: String, _ work: @escaping (Job) -> [String]) {
        let job = Job(title)
        jobs.insert(job, at: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            let made = work(job)
            DispatchQueue.main.async {
                job.finish()
                self.finished.send(made)
                if job.state == .done || job.state == .cancelled {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.dismiss(job) }
                }
            }
        }
    }
    func dismiss(_ job: Job) { jobs.removeAll { $0.id == job.id } }

    func transfer(_ paths: [String], into dir: String, move: Bool) {
        guard !paths.isEmpty else { return }
        let verb = move ? "Moving" : "Copying"
        start("\(verb) \(Fmt.count(paths.count, "item")) to “\(Paths.name(dir))”") { job in
            Ops.transfer(paths, into: dir, move: move, job: job) { name, left in
                DispatchQueue.main.sync { JobCenter.askConflict(name, in: dir, more: left > 1) }
            }
        }
    }
    private static func askConflict(_ name: String, in dir: String, more: Bool) -> (Conflict, Bool) {
        let a = Dialog.run("“\(name)” already exists in “\(Paths.name(dir))”.", "If you replace it, the one that's there now goes to the Trash.", symbol: "doc.on.doc",
                           buttons: ["Keep Both", "Replace", "Skip", "Cancel"], check: more ? "Do this for all" : nil)
        let c: [Conflict] = [.keepBoth, .replace, .skip, .cancel]
        return (c[a.button], a.checked)
    }
    func trash(_ paths: [String]) { start("Moving \(Fmt.count(paths.count, "item")) to the Trash") { Ops.trash(paths, job: $0); return [] } }
    func undo(redo: Bool) {
        guard let e = History.shared.take(redo: redo) else { return }
        start("\(redo ? "Redoing" : "Undoing") \(e.title)") { job in
            History.shared.run(e, redo: redo, job: job)
            return e.steps.compactMap { if case .move(_, let to) = $0 { return to } else { return nil } }
        }
    }
}
