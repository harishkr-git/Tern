import Security
import SwiftUI

/// Asks GitHub for the newest release, when the person clicks and once a day when Tern starts. Nothing is downloaded before the person says so.
final class Updates: ObservableObject {
    static let shared = Updates()
    static let project = URL(string: "https://github.com/harishkr-git/tern")!
    static let releases = project.appendingPathComponent("releases")
    static let latest = releases.appendingPathComponent("latest")
    static let problems = project.appendingPathComponent("issues")
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    enum State: Equatable { case idle, checking, current, newer(String), failed(String)
        case working(String, String) // the version, and what is being done
        case stuck(String, String) // the version, and why it couldn't be installed
    }
    @Published private(set) var state = State.idle
    typealias Answer = (Data?, URLResponse?, Error?) -> Void
    /// The tests answer in GitHub's place.
    var ask: (@escaping Answer) -> Void = { done in
        if let t = Updates.trial { return done(try? Data(contentsOf: t.appendingPathComponent("latest.json")), HTTPURLResponse(url: Updates.latest, statusCode: 200, httpVersion: nil, headerFields: nil), nil) }
        var r = URLRequest(url: URL(string: "https://api.github.com/repos/harishkr-git/tern/releases/latest")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("Tern", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral) // keeps no cookies or cache
        session.dataTask(with: r, completionHandler: done).resume()
        session.finishTasksAndInvalidate()
    }

    var found: Bool { switch state { case .newer, .working, .stuck: true; default: false } }
    private var quiet = false
    private var task: Task<Void, Never>?

    /// Once a day at the start, unless turned off. A failure says nothing and is tried again at the next start.
    func start(_ now: Date = Date()) {
        let d = Settings.shared.data
        guard d.autoUpdate ?? true else { return }
        // What an earlier check found still counts, until that version is the one running.
        if let v = d.updateFound, let theirs = Updates.parts(v), (Updates.parts(Updates.version) ?? []).lexicographicallyPrecedes(theirs) { state = .newer(v) }
        if let last = d.updateChecked, Calendar.current.isDate(last, inSameDayAs: now) { return }
        check(quietly: true)
    }
    func check(quietly: Bool = false) {
        if !quietly { quiet = false } // a click during the quiet check wants to see the answer
        if case .working = state { return }
        guard state != .checking else { return }
        quiet = quietly
        let before = state
        state = .checking
        ask { data, response, error in
            let s = Updates.read(data, (response as? HTTPURLResponse)?.statusCode, error, mine: Updates.version)
            DispatchQueue.main.async {
                if case .failed = s { self.state = self.quiet ? before : s; return }
                self.state = s
                Settings.shared.data.updateChecked = Date()
                if case .newer(let v) = s { Settings.shared.data.updateFound = v; if self.quiet { self.offer(v) } } else { Settings.shared.data.updateFound = nil }
            }
        }
    }
    var busy: Bool { if case .working = state { true } else { false } }

    /// Asks once about each version, and not in the middle of something.
    private func offer(_ v: String) {
        guard state == .newer(v), Settings.shared.data.updateAsked != v else { return }
        // The window test goes on while the person types in another app.
        let calm = BrowserWindow.alwaysKey || NSApp.isActive && NSEvent.pressedMouseButtons == 0 && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 2
        guard calm, !Updates.occupied, !ContextMenu.isOpen, !(NSApp.keyWindow?.firstResponder is NSTextView) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.offer(v) }
            return
        }
        Settings.shared.data.updateAsked = v
        let can = Updates.canReplace
        let a = Dialog.run("Tern \(v) is available", can ? "You have \(Updates.version). Tern downloads the new version, checks that it's genuine and starts again." : "You have \(Updates.version). The download page opens in your browser.",
                           symbol: "arrow.down.circle", buttons: [can ? "Update and Restart" : "Download…", "Later"])
        if a.button == 0 { accept() }
    }
    /// The tests put their own here.
    lazy var accept: () -> Void = { [unowned self] in if Updates.canReplace { install() } else { NSWorkspace.shared.open(Updates.latest) } }

    static func read(_ data: Data?, _ status: Int?, _ error: Error?, mine: String) -> State {
        if error != nil { return .failed("Couldn't reach GitHub. Check your internet connection and try again.") }
        if status == 403 || status == 429 { return .failed("GitHub is getting too many requests from your network. Try again in an hour.") }
        struct Release: Decodable { let tag_name: String }
        guard status == 200, let data, let r = try? JSONDecoder().decode(Release.self, from: data), let theirs = parts(r.tag_name) else { return .failed("GitHub gave no usable answer. Try again later.") }
        return (parts(mine) ?? []).lexicographicallyPrecedes(theirs) ? .newer(theirs.map(String.init).joined(separator: ".")) : .current
    }
    /// "v0.10.0" as numbers, always three or more, so 0.10 comes after 0.9 and 1.0 equals 1.0.0.
    static func parts(_ v: String) -> [Int]? {
        let words = v.drop { $0 == "v" || $0 == "V" }.split(separator: ".", omittingEmptySubsequences: false), n = words.compactMap { Int($0) }
        guard !n.isEmpty, n.count == words.count, n.allSatisfy({ $0 >= 0 }) else { return nil }
        return n + Array(repeating: 0, count: max(0, 3 - n.count))
    }
}

// MARK: - Installing

extension Updates {
    struct Problem: Error { let why: String }
    /// A folder standing in for GitHub in `--update-test`. What comes from it must be signed like any other update.
    static let trial = CommandLine.arguments.dropFirst().first == "--update-test" ? CommandLine.arguments.dropFirst(2).first.map { URL(fileURLWithPath: $0) } : nil

    /// How macOS knows this app, if it's by a certificate. A copy built without one can't tell a genuine update, so it doesn't install any.
    static let signer: SecRequirement? = {
        var me: SecCode?, still: SecStaticCode?, r: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &still) == errSecSuccess, let still,
              SecCodeCopyDesignatedRequirement(still, [], &r) == errSecSuccess, let r, SecRequirementCopyString(r, [], &text) == errSecSuccess, let text else { return nil }
        return (text as String).contains("certificate leaf") ? r : nil
    }()
    private static var home: URL { Bundle.main.bundleURL }
    /// Not from a disk image, nor from the hidden copy macOS runs before an app is moved to Applications.
    static var canReplace: Bool {
        signer != nil && home.pathExtension == "app" && !home.path.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: home.deletingLastPathComponent().path)
    }
    /// Something a restart would interrupt.
    static var occupied: Bool {
        NSApp.modalWindow != nil || NSApp.windows.contains { $0.attachedSheet != nil || ($0 as? BrowserWindow)?.browser.pane.renaming != nil }
            || JobCenter.shared.jobs.contains { $0.state == .running || $0.state == .paused }
    }

    func cancel() { task?.cancel() }
    func install() {
        guard case .newer(let v) = state, let signer = Updates.signer, Updates.canReplace else { return }
        state = .working(v, "Downloading Tern \(v)…")
        task = Task { @MainActor in
            var room: URL?
            defer { if let room { try? FileManager.default.removeItem(at: room) } }
            do {
                // On the same disk as the app, so the two can change places in one step.
                let r = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Updates.home, create: true)
                room = r
                let new = try await Updates.fetch(into: r, signer: signer)
                while Updates.occupied {
                    state = .working(v, "Ready. Waiting for you to finish what's running or open…")
                    try await Task.sleep(nanoseconds: 500_000_000)
                }
                try Task.checkCancellation()
                guard renamex_np(new.path, Updates.home.path, UInt32(RENAME_SWAP)) == 0 else { throw Problem(why: "macOS didn't let Tern replace itself.") }
                try? FileManager.default.removeItem(at: r) // the old version is in there now
                Updates.reopen()
            } catch is CancellationError { state = .newer(v) } catch let e as URLError {
                state = e.code == .cancelled ? .newer(v) : .stuck(v, "The download didn't finish. Nothing was changed.")
            } catch { state = .stuck(v, "\((error as? Problem)?.why ?? "The update couldn't be installed.") Nothing was changed.") }
        }
    }

    /// Downloads and unpacks the newest version, and gives it back only if it's signed by the same certificate as this one.
    private static func fetch(into room: URL, signer: SecRequirement) async throws -> URL {
        let from = trial?.appendingPathComponent("Tern.app.zip") ?? latest.appendingPathComponent("download/Tern.app.zip")
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpAdditionalHeaders = ["User-Agent": "Tern"]
        let session = URLSession(configuration: c)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(from: from)
        defer { try? FileManager.default.removeItem(at: file) }
        if let r = response as? HTTPURLResponse, r.statusCode != 200 { throw Problem(why: "GitHub didn't have the file.") }
        try Task.checkCancellation()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", file.path, room.path]
        p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        let new = room.appendingPathComponent("Tern.app")
        guard p.terminationStatus == 0 else { throw Problem(why: "The download was damaged.") }
        try verify(new, signer: signer)
        return new
    }
    private static func verify(_ new: URL, signer: SecRequirement) throws {
        var code: SecStaticCode?
        let all = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code, SecStaticCodeCheckValidity(code, all, signer) == errSecSuccess else {
            throw Problem(why: "The download isn't signed by Tern's maker, so it wasn't used.")
        }
        // Read only now that the signature vouches for it. An old version passed off as new stops here.
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard let theirs = (info?["CFBundleShortVersionString"] as? String).flatMap(parts), (parts(version) ?? []).lexicographicallyPrecedes(theirs) else {
            throw Problem(why: "The download isn't newer than this version.")
        }
        if let least = info?["LSMinimumSystemVersion"] as? String, let n = parts(least),
           !ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: n[0], minorVersion: n[1], patchVersion: n[2])) { throw Problem(why: "It needs macOS \(least) or later.") }
    }
    /// Quits, and has the new version opened once this one is gone.
    private static func reopen() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        let own = ProcessInfo.processInfo.environment["TERN_DATA"].map { ["--env", "TERN_DATA=" + $0] } ?? []
        p.arguments = ["-c", "p=$1; shift; n=0; while kill -0 $p 2>/dev/null; do n=$((n+1)); [ $n -gt 150 ] && exit; sleep 0.1; done; exec /usr/bin/open \"$@\"", "sh", "\(getpid())"] + own + [home.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// Marks where a new version is waiting: on Settings in the sidebar, and there on About.
struct UpdateDot: View {
    @ObservedObject private var updates = Updates.shared
    var body: some View {
        if updates.found { Circle().fill(Theme.accent).frame(width: 7, height: 7).help("A new version of Tern is available").accessibilityLabel("A new version is available") }
    }
}

struct UpdateLine: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var updates = Updates.shared
    var body: some View {
        HStack(spacing: 10) {
            if case .newer = updates.state, Updates.canReplace {
                Button("Update and Restart") { updates.install() }.buttonStyle(.borderedProminent).modifier(Clickable())
            } else if updates.found, !updates.busy {
                Button("Download…") { NSWorkspace.shared.open(Updates.latest) }.buttonStyle(.borderedProminent).modifier(Clickable()).help("Opens the release page in your browser")
            }
            if case .working = updates.state { Button("Cancel") { updates.cancel() }.modifier(Clickable()) } else {
                Button("Check for Updates") { updates.check() }.disabled(updates.state == .checking).modifier(Clickable())
            }
            switch updates.state {
            case .idle: EmptyView()
            case .checking: ProgressView().controlSize(.small); Text("Asking GitHub…").foregroundStyle(Theme.secondary)
            case .current: Label("You have the newest version.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.secondary)
            case .newer(let v): Text("Version \(v) is available.").fontWeight(.semibold)
            case .working(_, let what): ProgressView().controlSize(.small); Text(what).foregroundStyle(Theme.secondary)
            case .failed(let why), .stuck(_, let why): Text(why).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }.font(.system(size: 12.5)).padding(.top, 8)
        Toggle("Check once a day when Tern starts", isOn: Binding(get: { settings.data.autoUpdate ?? true }, set: { settings.data.autoUpdate = $0 }))
            .toggleStyle(.checkbox).font(.system(size: 13)).modifier(Clickable()).padding(.top, 6)
    }
}
