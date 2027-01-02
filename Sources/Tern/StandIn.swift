import AppKit
import SwiftUI

/// Tern in place of Finder when other apps show a file in its folder, as browsers do with a download. This is one setting for the whole Mac.
/// It is read from macOS each time and not kept with Tern's own, as anything else may change it too.
/// The app that opens folders is another setting, and macOS 26 refuses to change that one (error -50), for any app.
final class StandIn: ObservableObject {
    static let shared = StandIn()
    static let id = "app.tern.explorer"
    /// "Show in Finder" in other apps goes to Tern.
    @Published private(set) var files = false
    @Published private(set) var problem: String?

    // What the Mac is asked and told. The window test puts its own answers here.
    /// The app that shows files for others; nil is Finder.
    static var viewer: () -> String? = { CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String }
    static var setViewer: (String?) -> Bool = {
        CFPreferencesSetValue(key, $0 as CFString?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
    /// Only an app in a place of its own can be named: not one built for a test, nor the passing copy macOS makes of an app that was never moved out of its download.
    static var installed: () -> Bool = { Bundle.main.bundleIdentifier == id && !Bundle.main.bundlePath.contains("/AppTranslocation/") }
    private static let key = "NSFileViewer" as CFString

    func refresh() { files = StandIn.viewer() == StandIn.id }
    func showFiles(_ on: Bool) {
        let done = StandIn.setViewer(on ? StandIn.id : nil)
        refresh()
        problem = done && files == on ? nil : "macOS didn’t make the change."
    }

    /// Tern's own "Show in Finder" still goes to Finder. macOS looks the setting up once, at the first use, so this comes at the start.
    /// An empty name gives Finder; its real name gives nothing at all. Another file manager the person chose stays.
    static func keepFinder() {
        if let v = viewer(), v != id { return }
        var d = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        d[key as String] = ""
        UserDefaults.standard.setVolatileDomain(d, forName: UserDefaults.argumentDomain)
    }
}

struct StandInToggle: View {
    @ObservedObject private var s = StandIn.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("Use Tern instead of Finder", isOn: Binding(get: { s.files }, set: s.showFiles)).modifier(Clickable()).help("Apps that are open may need to be restarted first").disabled(!StandIn.installed())
            if !StandIn.installed() { note("Move Tern to your Applications folder to use this.") } else if let p = s.problem { note(p) }
        }
        .padding(.top, 4)
        .onAppear { s.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in s.refresh() }
    }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
}
