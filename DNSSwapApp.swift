import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import ApplicationServices
import Sparkle

// MARK: - Localization
//
// All user-facing strings live in locales/{en,es}.lproj/Localizable.strings
// (see build.sh) and are referenced by semantic keys, e.g. "menu.settings".
//
// SwiftUI views use Text(LocalizedStringKey("key")). For AppKit-side strings
// (window titles, error messages built with string interpolation) we use
// NSLocalizedString, which resolves from the same .lproj files. A key missing
// from a language file falls back to the key itself, so a missing translation
// degrades visibly rather than showing an empty string.
/// Localized string for non-View contexts (AppKit window titles, messages
/// built with String(format:)). SwiftUI views use Text(LocalizedStringKey(…))
/// directly. Keys are defined in locales/*.lproj/Localizable.strings.
func loc(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

// MARK: - Accessibility identifiers
//
// Every interactive element carries an `.accessibilityIdentifier()` (a stable,
// machine-readable handle) plus an explicit `.accessibilityLabel()` — what
// VoiceOver reads, and what System Events matches elements by name. Without an
// explicit label SwiftUI buttons in this app expose no AXName at all, which
// breaks both screen-reader users and any automation that locates controls by
// name.
//
// Scheme: `<area>-<element>`, e.g. `onboarding-next`, `general-reset-onboarding`,
// `menu-settings`. Dynamic elements embed context: `manage-delete-2` (row 2's
// trash button), `menu-profile-Quad9` (a menu row).
//
// System Events has no `id` property, and SwiftUI labels don't reach its name
// matching through NSHostingController — so the reliable automation path is
// tools/a11y.swift, which finds elements by AXIdentifier (or title) via the
// Accessibility API and clicks them with CGEvent:
//   ./tools/a11y onboarding-next        # click a button by identifier
//   ./tools/a11y --title "Settings…"    # click a menu item by title
//   ./tools/a11y --dump                 # print the window tree with ids
// MARK: - DNS profiles

/// A switchable DNS profile. Each one maps to a macOS Network Location
/// created by setup.sh; switching locations is user-level (no sudo needed).
struct DNSProfile: Identifiable {
    let displayName: String
    let locationName: String   // must match the Network Location name exactly
    let servers: [String]      // expected DNS servers; empty = DHCP/default

    var id: String { locationName }
}

let profiles: [DNSProfile] = [
    DNSProfile(displayName: "DHCP Default", locationName: "DHCP Default", servers: []),
    DNSProfile(displayName: "Quad9",        locationName: "Quad9",        servers: ["9.9.9.9", "149.112.112.112"]),
    DNSProfile(displayName: "Google DNS",   locationName: "Google DNS",   servers: ["8.8.8.8", "8.8.4.4"]),
    DNSProfile(displayName: "Cloudflare",   locationName: "Cloudflare",   servers: ["1.1.1.1", "1.0.0.1"]),
    DNSProfile(displayName: "AdGuard DNS",  locationName: "AdGuard DNS",  servers: ["94.140.14.14", "94.140.15.15"]),
    DNSProfile(displayName: "OpenDNS",      locationName: "OpenDNS",      servers: ["208.67.222.222", "208.67.220.220"]),
    DNSProfile(displayName: "DNS4EU",       locationName: "DNS4EU",       servers: ["86.54.11.1", "86.54.11.201"]),
    DNSProfile(displayName: "NextDNS",      locationName: "NextDNS",      servers: ["45.90.28.0", "45.90.30.0"]),
]

let wifiService = "Wi-Fi"

/// One row in the menu bar dropdown: a built-in or user-added profile.
struct MenuRow: Identifiable {
    let name: String
    let locationName: String   // must match the Network Location name exactly
    let servers: [String]      // expected DNS servers; empty = DHCP/default
    let isCustom: Bool

    var id: String { locationName }
}

// MARK: - networksetup wrapper

enum NetworkSetup {
    static let binary = "/usr/sbin/networksetup"

    @discardableResult
    static func run(_ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    /// Current Network Location name (e.g. "Automatic", "Quad9").
    static func currentLocation() -> String? {
        let r = run(["-getcurrentlocation"])
        guard r.status == 0 else { return nil }
        let line = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? nil : line
    }

    /// All Network Locations, in menu order.
    static func listLocations() -> [String] {
        let r = run(["-listlocations"])
        guard r.status == 0 else { return [] }
        return r.output.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains("Error") }
    }

    /// DNS servers configured for the active location, via the Wi-Fi service.
    /// Returns nil on failure; ([], nil) means "none set (DHCP)".
    static func wifiDNSServers() -> (servers: [String], error: String?)? {
        let r = run(["-getdnsservers", wifiService])
        guard r.status == 0 else { return .none }
        let out = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.isEmpty || out.contains("There aren't any DNS Servers") {
            return ([], nil)
        }
        let servers = out.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains("Error") }
        return (servers, nil)
    }

    /// Switch to a Network Location. Returns (ok, error).
    static func switchTo(_ location: String) -> (ok: Bool, error: String?) {
        let r = run(["-switchtolocation", location])
        if r.status == 0 && !r.output.contains("Error") {
            return (true, nil)
        }
        let msg = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, msg.isEmpty ? "networksetup failed" : msg)
    }
}

// MARK: - State

/// Which pane the Settings window shows.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "General"
    case manage  = "Manage DNS Entries"
    case about   = "About"

    var id: String { rawValue }

    /// Localized pane name. `rawValue` stays English because it feeds
    /// accessibility identifiers (settings-sidebar-*) and a11y tooling, which
    /// must remain stable across languages. Keys are explicit — they cannot
    /// be derived from `rawValue`, which contains spaces for some panes.
    var titleKey: String {
        switch self {
        case .general: return "settings.sidebar.general"
        case .manage:  return "settings.sidebar.manage"
        case .about:   return "settings.sidebar.about"
        }
    }
}

@MainActor
final class NetworkState: ObservableObject {
    @Published var currentLocation: String = ""
    @Published var knownLocations: [String] = []
    @Published var wifiDNS: [String] = []
    @Published var lastError: String? = nil
    @Published var isSwitching = false
    @Published var customProfiles: [CustomDNSProfile] = []

    /// Whether the Settings scene should be open. The SwiftUI `WindowGroup(id:
    /// "settings")` scene owns the actual window; this flag is our source of
    /// truth for whether it *should* be up (set when we open it, cleared when
    /// the view disappears — i.e. when the user closes it).
    @Published var settingsOpen = false
    /// True while an `openWindow(id:)` call is in flight but SwiftUI hasn't
    /// created the window yet. Blocks duplicate opens from rapid clicks and
    /// keeps the menu item disabled during that brief window. Published so the
    /// button's disabled state updates immediately, not on the next refresh.
    @Published var settingsOpening = false
    /// True while an admin-privileges osascript is running (auth dialog up).
    var inPrivilegedOp = false

    private var timer: Timer?


    /// Which pane the Settings window shows.
    @Published var settingsSection: SettingsSection = .general

    /// Transient notice kinds shown in the menu after an action completes.
    enum MenuNotice: Equatable {
        case cacheCleared
        case cacheUnavailable
        case cacheFlushFailed
    }

    /// Transient green confirmation shown in the menu (e.g. after clearing cache).
    /// An enum rather than a String so auto-dismiss doesn't depend on matching
    /// a substring of a localized message (see clearDNSCache).
    @Published var notice: MenuNotice? = nil

    /// True when none of our profile locations exist yet (setup.sh not run).
    var needsSetup: Bool {
        !profiles.contains(where: { knownLocations.contains($0.locationName) })
    }

    /// Backstop: if the app regains focus while Settings should be open but its
    /// window isn't key (e.g. it ended up behind another app), raise it.
    private var activeObserver: Any?

    func start() {
        customProfiles = CustomStore.load()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.settingsOpen {
                        self.raiseSettingsWindow()
                    }
                }
            }
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        if let loc = NetworkSetup.currentLocation() {
            currentLocation = loc
        } else {
            lastError = loc("network.error.couldNotReadLocation")
        }
        knownLocations = NetworkSetup.listLocations()
        if let dns = NetworkSetup.wifiDNSServers(), let error = dns.error {
            lastError = error
        } else if let dns = NetworkSetup.wifiDNSServers() {
            wifiDNS = dns.servers
        }
        // Resync a stale open flag: if SwiftUI silently dropped the Settings
        // window without firing onDisappear, clear it so the menu item can be
        // used again. Skipped while an open attempt is in flight.
        if settingsOpen && !settingsOpening && settingsWindow() == nil {
            settingsOpen = false
        }
    }

    /// The Settings window, if SwiftUI's scene has one up right now.
    /// The title comparison uses the same localized constant that
    /// navigationTitle renders (see SettingsView), so it keeps matching when
    /// the UI language changes between launches.
    private func settingsWindow() -> NSWindow? {
        let expectedTitle = loc("window.settings.title")
        return NSApp.windows.first(where: { $0.title == expectedTitle })
    }

    /// Brings a window to the front and activates the app. Menu bar apps don't
    /// get key focus by default, so windows can otherwise land behind others.
    private func raise(_ w: NSWindow) {
        w.orderFrontRegardless()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Re-raise and activate the Settings window. After an auth dialog closes,
    /// focus returns to whatever app was frontmost, leaving our window behind
    /// others even though it's still visible — this puts it back on top.
    func raiseSettingsWindow() {
        guard settingsOpen else { return }
        if let w = settingsWindow() {
            raise(w)
        }
    }

    /// After an admin auth dialog closes, macOS hands focus back to whatever
    /// app was frontmost (often Finder). Raise now *and* again a beat later so
    /// we win that race — the delayed pass only fires if we're not already
    /// frontmost, so it never steals focus unnecessarily.
    private func refocusSettingsAfterAuth() {
        raiseSettingsWindow()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard settingsOpen, let w = settingsWindow() else { return }
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != Bundle.main.bundleIdentifier {
                raise(w)
            }
        }
    }

    /// Single entry point for opening Settings from the menu. Guards against
    /// duplicate windows (SwiftUI can create a second one if openWindow is
    /// called while the scene is mid-transition), and forces the new window to
    /// the foreground — menu bar apps don't get key focus by default, so it can
    /// otherwise land behind other windows.
    func openSettings(initialSection: SettingsSection = .general,
                       openScene: @escaping (String) -> Void) {
        // Belt-and-suspenders: if a Settings window somehow exists while our
        // flags say otherwise (SwiftUI lifecycle desync), raise it instead of
        // asking SwiftUI for another one — that's how duplicates appeared.
        if let w = settingsWindow() {
            settingsOpen = true
            settingsSection = initialSection // switch panes live on an open window
            raise(w)
            return
        }
        guard !settingsOpen && !settingsOpening else { return }
        settingsSection = initialSection
        settingsOpening = true
        openScene("settings")
        forceRaiseSettingsToForeground()
    }

    /// SwiftUI creates the Settings window asynchronously after openWindow(id:),
    /// and it can land behind other windows. Poll until it exists, then bring it
    /// to the front and activate the app. Also clears the in-flight flag so a
    /// failed open attempt doesn't wedge the UI (refresh() resyncs afterwards).
    private func forceRaiseSettingsToForeground() {
        Task { @MainActor in
            for _ in 0..<20 {
                if let w = settingsWindow() {
                    settingsOpening = false
                    centerSettingsWindow()
                    raise(w)
                    return
                }
                try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
            }
            settingsOpening = false // open attempt failed; refresh() will resync the flag
        }
    }

    /// Centers the Settings window within its screen's visible area (menu bar /
    /// Dock excluded). Called once per open; later focus re-raises don't move it.
    private func centerSettingsWindow() {
        guard let w = settingsWindow(), let s = w.screen ?? NSScreen.main else { return }
        let vf = s.visibleFrame
        let size = w.frame.size
        w.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2))
    }

    /// Disable the menu item while a Settings window is actually up (or being
    /// opened). Checking for the real window — not just the flag — means it also
    /// self-heals if SwiftUI silently drops the window.
    var settingsButtonDisabled: Bool {
        settingsOpen && (settingsWindow() != nil || settingsOpening)
    }

    func select(location: String) {
        guard !isSwitching else { return }
        isSwitching = true
        let result = NetworkSetup.switchTo(location)
        if let error = result.error {
            lastError = String(format: loc("network.error.couldNotSwitch"), location, error)
        } else {
            lastError = nil
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000) // let macOS apply the location
            refresh()
            isSwitching = false
        }
    }

    // MARK: - Custom profiles

    /// Built-in profile rows shown in the menu (in order).
    var builtInMenuRows: [MenuRow] {
        profiles.map { MenuRow(name: $0.displayName, locationName: $0.locationName,
                               servers: $0.servers, isCustom: false) }
    }

    /// Custom profile rows shown in the menu (in order).
    var customMenuRows: [MenuRow] {
        customProfiles.map { MenuRow(name: $0.name, locationName: $0.name,
                                     servers: $0.servers, isCustom: true) }
    }

    /// Resolves the active profile (built-in or custom) from the current location.
    func profileFor(location: String) -> (name: String, servers: [String])? {
        if let p = profiles.first(where: { $0.locationName == location }) {
            return (p.displayName, p.servers)
        }
        if let c = customProfiles.first(where: { $0.name == location }) {
            return (c.name, c.servers)
        }
        return nil
    }



    func addCustom(name: String, servers: [String], onComplete: @escaping (String?) -> Void) {
        inPrivilegedOp = true
        // Make our app frontmost *before* the auth dialog appears: when it
        // closes, macOS returns focus to whatever was frontmost at that moment,
        // so raising only after completion loses the race to Finder.
        raiseSettingsWindow()
        // Applying a location's DNS needs admin once; run it off the main thread.
        // The entry is only committed to the list after the privileged step
        // succeeds — cancelling the password dialog leaves nothing changed.
        let profile = CustomDNSProfile(name: name, servers: servers)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = ProfileApplier.apply(profile: profile)
            guard let self else { return }
            Task { @MainActor in
                if result == nil {
                    self.inPrivilegedOp = false
                    var list = self.customProfiles
                    if let idx = list.firstIndex(where: { $0.name == name }) {
                        list[idx].servers = servers
                    } else {
                        list.append(profile)
                    }
                    self.customProfiles = list
                    try? CustomStore.save(list)
                    self.lastError = nil
                    self.refresh()
                    self.refocusSettingsAfterAuth()
                    onComplete(nil)
                } else {
                    self.inPrivilegedOp = false
                    let cancelled = (result ?? "").lowercased().contains("cancel")
                    self.lastError = cancelled
                        ? String(format: loc("custom.addCancelled"), name)
                        : String(format: loc("custom.applyFailed"), name)
                    self.refocusSettingsAfterAuth()
                    onComplete(self.lastError)
                }
            }
        }
    }

    func deleteCustom(_ profile: CustomDNSProfile) {
        inPrivilegedOp = true
        // See addCustom: pre-raise so the post-auth focus handoff lands on us.
        raiseSettingsWindow()
        // Removing a location needs admin; run it off the main thread and only
        // commit the list change once the privileged step actually succeeds, so
        // cancelling the password dialog leaves everything untouched.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = ProfileApplier.delete(profile: profile)
            guard let self else { return }
            Task { @MainActor in
                if result == nil {
                    self.inPrivilegedOp = false
                    var list = self.customProfiles
                    list.removeAll { $0.name == profile.name }
                    self.customProfiles = list
                    try? CustomStore.save(list)
                    self.lastError = nil
                    self.refresh()
                    self.refocusSettingsAfterAuth()
                } else {
                    self.inPrivilegedOp = false
                    let cancelled = (result ?? "").lowercased().contains("cancel")
                    self.lastError = cancelled
                        ? String(format: loc("custom.removeCancelled"), profile.name)
                        : String(format: loc("custom.removeFailed"), profile.name)
                    self.refocusSettingsAfterAuth()
                }
            }
        }
    }



    /// Opens System Settings > Network (verified URL scheme on macOS 13–26).
    func openNetworkSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.network") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Moves a custom entry up/down; order persists and drives menu order too.
    func moveCustom(_ index: Int, by delta: Int) {
        var list = customProfiles
        let target = index + delta
        guard target >= 0 && target < list.count else { return }
        list.swapAt(index, target)
        customProfiles = list
        try? CustomStore.save(list)
    }

    /// Flushes the macOS DNS cache via `dscacheutil -flushcache` (no elevation
    /// needed). Shows a transient confirmation in the menu on success.
    func clearDNSCache() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/dscacheutil")
        process.arguments = ["-flushcache"]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            notice = .cacheUnavailable
            return
        }
        if process.terminationStatus == 0 {
            notice = .cacheCleared
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if notice == .cacheCleared { notice = nil }
            }
        } else {
            notice = .cacheFlushFailed
        }
    }

}

// MARK: - Custom DNS profiles

/// A user-added profile. `name` doubles as the macOS Network Location name.
struct CustomDNSProfile: Codable, Identifiable {
    var name: String
    var servers: [String]   // primary first; secondary optional

    var id: String { name }
}

/// Persists custom profiles next to the app's other data.
enum CustomStore {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/DNS Swap/custom-profiles.json")

    /// Flat companion file read by `setup.sh --sync-custom` (no JSON parsing in bash).
    static var txtURL: URL { url.deletingPathExtension().appendingPathExtension("txt") }

    static func load() -> [CustomDNSProfile] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([CustomDNSProfile].self, from: data) else { return [] }
        return decoded
    }

    static func save(_ profiles: [CustomDNSProfile]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = url.appendingPathExtension("tmp")
        try encoder.encode(profiles).write(to: tmp)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try FileManager.default.moveItem(at: tmp, to: url)

        // Flat companion for setup.sh --sync-custom
        let lines = profiles.map { p in
            [p.name, p.servers.joined(separator: ",")].joined(separator: "\t")
        }.joined(separator: "\n")
        try (lines + "\n").data(using: .utf8)?.write(to: txtURL)
    }
}

// MARK: - Privileged apply

/// Creating/updating a Network Location's DNS requires admin once per profile.
/// We use the standard macOS authorization dialog via `osascript`; if that fails,
/// the user can run `sudo bash setup.sh --sync-custom` instead.
enum ProfileApplier {
    private static func escape(_ s: String) -> String { s.replacingOccurrences(of: "'", with: "''") }

    /// Create (if missing) + set DNS for a custom profile's location.
    static func apply(profile: CustomDNSProfile) -> String? {
        let ips = profile.servers.map { "'\(escape($0))'" }.joined(separator: " ")
        let name = escape(profile.name)
        let script = """
        do shell script "networksetup -createlocation '\(name)' populate 2>/dev/null || true; networksetup -switchtolocation '\(name)'; networksetup -setdnsservers 'Wi-Fi' \(ips)" with administrator privileges
        """
        return runOsascript(script)
    }

    /// Switch away, then remove a custom profile's location.
    static func delete(profile: CustomDNSProfile) -> String? {
        let name = escape(profile.name)
        let script = "do shell script \"networksetup -switchtolocation 'DHCP Default'; networksetup -deletelocation '\(name)'\" with administrator privileges"
        return runOsascript(script)
    }

    private static func runOsascript(_ script: String) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run(); process.waitUntilExit() } catch {
            return error.localizedDescription
        }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if process.terminationStatus == 0 && !out.contains("error") { return nil }
        let msg = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return msg.isEmpty ? "osascript failed" : msg
    }
}

// MARK: - Settings window

/// Hosted by the `WindowGroup(id: "settings")` scene in DNSSwapApp. Opening it
/// sets `state.settingsOpen`; closing it (red button) fires `.onDisappear`,
/// which clears the flag so we know it's no longer supposed to be up.
struct SettingsView: View {
    @ObservedObject var state: NetworkState

    var body: some View {
        HStack(spacing: 0) {
            sidebar(width: 188)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(LocalizedStringKey(state.settingsSection.titleKey))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .kerning(1.2)
                    switch state.settingsSection {
                    case .general: GeneralPaneView()
                    case .manage: ManagePaneView(state: state)
                    case .about: AboutPaneView()
                    }
                }
                .padding(20)
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        // Minimum size, not fixed: the window opens at 680×470 but stays
        // resizable, and content fills whatever space exists. A *fixed* frame
        // makes SwiftUI center the content inside an oversized default-sized
        // window, which showed up as huge margins around the sidebar.
        .frame(minWidth: 680, minHeight: 470)
        // Sets the window title so NetworkState can find and raise this window
        // via NSApp.windows — SwiftUI doesn't expose scene windows directly.
        // The localized title must match NetworkState.settingsWindow()'s lookup.
        .navigationTitle(LocalizedStringKey("window.settings.title"))
        .onDisappear { state.settingsOpen = false }
    }

    private func sidebar(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsSection.allCases) { section in
                Button { state.settingsSection = section } label: {
                    HStack(spacing: 10) {
                        chip(for: section)
                        Text(LocalizedStringKey(section.titleKey)).font(.system(size: 13, weight: .medium))
                            .foregroundColor(state.settingsSection == section ? .white : .primary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    // Make the whole cell — including the empty area beside the
                    // label — part of the tap target, not just chip + text.
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(state.settingsSection == section
                              ? Color(red: 0.16, green: 0.75, blue: 0.34) : Color.clear)
                )
                // Side margins so the selection pill never touches sidebar edges
                .padding(.horizontal, 8)
                // Identifier stays English (rawValue-derived) so a11y tooling and
                // tests are locale-independent; the label is localized.
                .accessibilityIdentifier("settings-sidebar-" + section.rawValue.lowercased().replacingOccurrences(of: " ", with: "-"))
                .accessibilityLabel(Text(LocalizedStringKey(section.titleKey)))
            }
            Spacer()
        }
        .padding(.vertical, 16)
        .frame(width: width)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private func chip(for section: SettingsSection) -> some View {
        let (symbol, color, glyphName): (String, Color, String?) = {
            switch section {
            case .general: return ("gearshape.fill", Color(red: 0.42, green: 0.35, blue: 0.86), "sidebar-general")
            case .manage: return ("list.bullet", Color(red: 0.95, green: 0.55, blue: 0.10), "sidebar-manage")
            case .about: return ("info.circle.fill", Color(red: 0.20, green: 0.48, blue: 0.95), "sidebar-about")
            }
        }()
        let glyph = glyphName.flatMap { SidebarGlyphs.image(named: $0) }
        return ZStack {
            RoundedRectangle(cornerRadius: 7).fill(color)
            if let img = glyph {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 16, height: 16)
            } else {
                // Fallback if the PNG assets are missing from the bundle.
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: 26, height: 26)
    }
}

/// General pane — app behavior settings.
struct GeneralPaneView: View {
    @StateObject private var loginItems = LoginItemsModel()

    /// Set after Reset is pressed; swaps the button for a confirmation until
    /// the Settings window closes. The welcome window itself opens at next launch.
    @State private var didResetOnboarding = false

    /// Persists the Automatic Updates preference; UpdateManager mirrors it
    /// into Sparkle's scheduler. Defaults on, matching the reference.
    @AppStorage("dnsswap.automaticUpdatesEnabled") private var automaticUpdates = true

    // Matches the sidebar selection green used for toggles/accents.
    static let accent = Color(red: 0.16, green: 0.75, blue: 0.34)

    /// App's short version (e.g. "1.0"), shown under "Current version".
    private var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            card {
                settingRow(
                    titleKey: "general.startAtLogin.title",
                    subtitleKey: "general.startAtLogin.subtitle"
                ) { toggle }
            }

            if let err = loginItems.errorMessage {
                Text(err).font(.system(size: 10)).foregroundColor(.red)
            }

            Text(LocalizedStringKey("general.loginItemsNote"))
                .font(.system(size: 10)).foregroundColor(.secondary)
                .onAppear { loginItems.syncOnAppear() }

            Divider()

            sectionHeader(LocalizedStringKey("general.section.onboarding"))

            card {
                settingRow(
                    titleKey: "general.firstRunWelcome.title",
                    subtitleKey: "general.firstRunWelcome.subtitle"
                ) {
                    if didResetOnboarding {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(Self.accent)
                            Text(LocalizedStringKey("general.willAppearNextLaunch"))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                    } else {
                        resetOnboardingButton
                    }
                }
            }

            Divider()

            sectionHeader(LocalizedStringKey("general.section.updates"))

            card {
                settingRow(
                    titleKey: "general.automaticUpdates.title",
                    subtitleKey: "general.automaticUpdates.subtitle"
                ) { autoToggle }
                Divider()
                settingRow(
                    titleKey: "general.currentVersion.title",
                    subtitleView: Text(currentVersion)
                ) { checkNowButton }
            }

            if UpdateManager.isHomebrewInstall {
                Text(LocalizedStringKey("general.homebrewNote"))
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
    }

    /// Small uppercase section header, matching the menu/pane style.
    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(.secondary)
            .kerning(1.2)
            .padding(.top, 4)
    }

    private var toggle: some View {
        Toggle(isOn: Binding(
            get: { loginItems.isEnabled },
            set: { loginItems.set($0) }
        )) {}
        .toggleStyle(.switch)
        .tint(Self.accent)
        .accessibilityIdentifier("general-start-at-login")
        .accessibilityLabel(loc("general.startAtLogin.title"))
    }

    /// Automatic Updates switch. Persists the preference and mirrors it into
    /// Sparkle's scheduler (UpdateManager). The pane is recreated on every
    /// open, so syncing on appear keeps the manager in step with stored state.
    private var autoToggle: some View {
        Toggle(isOn: $automaticUpdates) {}
            .toggleStyle(.switch)
            .tint(Self.accent)
            .onChange(of: automaticUpdates) { newValue in
                UpdateManager.shared.setAutomaticChecks(newValue)
            }
            .onAppear { UpdateManager.shared.setAutomaticChecks(automaticUpdates) }
            .disabled(UpdateManager.isHomebrewInstall)
            .accessibilityIdentifier("general-automatic-updates")
            .accessibilityLabel(loc("general.automaticUpdates.title"))
    }

    /// "Check Now" — runs a Sparkle update check (menu equivalent: Check for
    /// Updates…). Checks the built-in appcast feed; see README → Updates.
    /// Styled as a filled accent pill to match the reference.
    private var checkNowButton: some View {
        Button(loc("general.checkNow")) { UpdateManager.shared.checkForUpdates() }
            .buttonStyle(.plain)
            .disabled(UpdateManager.isHomebrewInstall)
            .accessibilityIdentifier("general-check-now")
            .accessibilityLabel(loc("general.checkNow"))
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Self.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(Self.accent.opacity(0.12)))
    }

    /// Clears the onboarding-completed flag. Always enabled — pressing it when
    /// already clear is a harmless no-op that re-arms the wizard; the welcome
    /// window then opens automatically at next launch (see AppDelegate's hook).
    private var resetOnboardingButton: some View {
        Button(loc("general.resetOnboarding")) {
            UserDefaults.standard.removeObject(forKey: OnboardingKeys.done)
            didResetOnboarding = true
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("general-reset-onboarding")
        .accessibilityLabel(loc("general.resetOnboarding.label"))
        .font(.system(size: 12, weight: .medium))
        .foregroundColor(Self.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(Self.accent.opacity(0.12)))
    }

    /// A settings row in the Forel style: bold title, gray subtitle, trailing control.
    /// Key-based variant: title and subtitle come from Localizable.strings.
    private func settingRow(titleKey: String, subtitleKey: String? = nil,
                            @ViewBuilder trailing: () -> some View) -> some View {
        row(title: Text(LocalizedStringKey(titleKey)).font(.system(size: 13, weight: .semibold)),
            subtitle: subtitleKey.map { Text(LocalizedStringKey($0)).font(.system(size: 10)).foregroundColor(.secondary) },
            trailing: trailing)
    }

    /// View-builder variant for rows whose subtitle is dynamic (e.g. version).
    private func settingRow(titleKey: String, subtitleView: Text,
                            @ViewBuilder trailing: () -> some View) -> some View {
        row(title: Text(LocalizedStringKey(titleKey)).font(.system(size: 13, weight: .semibold)),
            subtitle: subtitleView,
            trailing: trailing)
    }

    private func row(title: Text, subtitle: Text?,
                     @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                title
                if let subtitle { subtitle }
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
    }
}

// MARK: - Updates (Sparkle)

/// Sparkle update-feed configuration.
///
/// The built-in feed is served by GitHub Pages from this repo's main branch
/// (enable once via the repo's Settings → Pages → Source: main). A per-user
/// override stored under the UserDefaults key below replaces the built-in
/// feed (e.g. for testing a private appcast):
///   defaults write com.skottles.dnsswap dnsswap.updateFeedURL https://example.com/appcast.xml
/// To remove the override: defaults delete com.skottles.dnsswap dnsswap.updateFeedURL
enum UpdateKeys {
    /// UserDefaults key for an optional custom appcast feed URL override.
    static let feedURL = "dnsswap.updateFeedURL"

    /// Built-in appcast feed. Release zips are attached to GitHub releases
    /// under this repo; see release.sh and README → Updates.
    static let defaultFeedURL = "https://skottles.github.io/DNS-Swap/appcast.xml"
}

/// Thin wrapper around Sparkle's SPUStandardUpdaterController. The controller
/// is created lazily on first use, so users who never check for updates pay no
/// startup cost. Sparkle asks the delegate below for the feed URL at check
/// time; reading it from UserDefaults lets you point DNS Swap at your own
/// appcast without rebuilding.
final class UpdateManager: NSObject, SPUUpdaterDelegate {
    static let shared = UpdateManager()

    /// True when running from a Homebrew cask install (a path under a Caskroom
    /// directory). Homebrew owns updates for cask installs, so Sparkle is
    /// disabled here — UI hidden/disabled and the scheduler stopped — to avoid
    /// conflicting with `brew upgrade`. See README → Updates.
    static var isHomebrewInstall: Bool { Bundle.main.bundlePath.contains("/Caskroom/") }

    private var controller: SPUStandardUpdaterController?

    /// Sparkle's delegate hook for the feed URL (preferred over setFeedURL:,
    /// which is deprecated in Sparkle 2). Uses the built-in GitHub Pages feed
    /// unless a per-user override is set.
    func feedURLString(for updater: SPUUpdater) -> String? {
        if let url = UserDefaults.standard.string(forKey: UpdateKeys.feedURL), !url.isEmpty { return url }
        return UpdateKeys.defaultFeedURL
    }

    private func controllerOrMake() -> SPUStandardUpdaterController {
        if let c = controller { return c }
        let made = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        controller = made
        return made
    }

    /// Manual update check — the "Check Now" button and the menu item.
    /// Checks the built-in appcast feed (or a per-user override); see
    /// README → Updates.
    func checkForUpdates() {
        // Homebrew owns updates for cask installs; never check from Sparkle.
        guard !UpdateManager.isHomebrewInstall else { return }
        let c = controllerOrMake()
        // startUpdater is a no-op if already started; Sparkle requires it
        // before checkForUpdates can run.
        c.startUpdater()
        c.checkForUpdates(nil)
    }

    /// Mirrors the "Automatic updates" preference into Sparkle's scheduler.
    func setAutomaticChecks(_ enabled: Bool) {
        controllerOrMake().updater.automaticallyChecksForUpdates = enabled && !UpdateManager.isHomebrewInstall
    }

}

/// Tracks the "Start at Login" login-item registration via SMAppService.
@MainActor
final class LoginItemsModel: ObservableObject {
    @Published var isEnabled = false
    @Published var errorMessage: String? = nil
    private var refreshTimer: Timer?

    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    /// Called when the General pane appears. The model is recreated on every
    /// window open/close (and pane switch), so without this the toggle would
    /// always start off even when the login item is actually registered.
    /// Re-checks shortly after too — SMAppService's status can lag a moment.
    func syncOnAppear() {
        refresh()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = enabled ? loc("general.loginItemRegisterFailed") : loc("general.loginItemRemoveFailed")
            return
        }
        errorMessage = nil
        // Status can lag a moment after registering/unregistering; re-check shortly.
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }
}

/// Add / remove / re-order custom DNS entries. Order persists and drives the
/// menu bar list order too.
struct ManagePaneView: View {
    @ObservedObject var state: NetworkState
    @State private var showAddForm = false
    @State private var name = ""
    @State private var primary = ""
    @State private var secondary = ""
    @State private var errorMsg: String?

    private func reset() { name = ""; primary = ""; secondary = ""; errorMsg = nil }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && isIPv4(primary) && (secondary.isEmpty || isIPv4(secondary))
    }

    private func isIPv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { $0.count <= 3 && Int($0).map { $0 >= 0 && $0 <= 255 } == true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(LocalizedStringKey("manage.title")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(showAddForm ? loc("manage.cancel") : loc("manage.addEntry")) {
                    if showAddForm { reset(); showAddForm = false } else { showAddForm = true }
                }
                .buttonStyle(.plain).foregroundColor(.accentColor)
                .accessibilityIdentifier(showAddForm ? "manage-cancel-form" : "manage-add-entry")
                .accessibilityLabel(showAddForm ? loc("manage.cancel") : loc("manage.addEntry"))
            }

            if showAddForm {
                addCard
            }

            if state.customProfiles.isEmpty && !showAddForm {
                Text(String(format: loc("manage.emptyList"), loc("manage.addEntry")))
                    .font(.system(size: 11)).foregroundColor(.secondary)
            } else {
                listCard
            }
        }
    }

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(LocalizedStringKey("manage.formTitle")).font(.system(size: 12, weight: .semibold))
            TextField(LocalizedStringKey("manage.namePlaceholder"), text: $name).textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("manage-name-field")
                .accessibilityLabel(loc("manage.nameLabel"))
            HStack {
                Text(LocalizedStringKey("manage.primaryLabel")).font(.system(size: 11))
                TextField(LocalizedStringKey("manage.primaryPlaceholder"), text: $primary).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("manage-primary-field")
                    .accessibilityLabel(loc("manage.primaryFieldLabel"))
            }
            HStack {
                Text(LocalizedStringKey("manage.secondaryLabel")).font(.system(size: 11))
                TextField(LocalizedStringKey("manage.secondaryPlaceholder"), text: $secondary).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("manage-secondary-field")
                    .accessibilityLabel(loc("manage.secondaryFieldLabel"))
            }
            if let err = errorMsg {
                Text(err).font(.system(size: 11)).foregroundColor(.red)
            }
            HStack {
                Button(loc("manage.save")) {
                    guard isValid else { errorMsg = loc("manage.validationError"); return }
                    var servers = [primary]
                    if !secondary.isEmpty { servers.append(secondary) }
                    state.addCustom(name: name.trimmingCharacters(in: .whitespaces), servers: servers) { err in
                        if err == nil { reset(); showAddForm = false } else { errorMsg = err }
                    }
                }
                .disabled(!isValid)
                .accessibilityIdentifier("manage-save")
                .accessibilityLabel(loc("manage.save"))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
    }

    private var listCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(state.customProfiles.enumerated()), id: \.element.id) { idx, profile in
                HStack(spacing: 8) {
                    Button { state.moveCustom(idx, by: -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.plain).disabled(idx == 0).foregroundColor(.secondary)
                        .accessibilityIdentifier("manage-move-up-\(idx)")
                        .accessibilityLabel(loc("manage.moveUp"))
                    Button { state.moveCustom(idx, by: 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.plain).disabled(idx == state.customProfiles.count - 1).foregroundColor(.secondary)
                        .accessibilityIdentifier("manage-move-down-\(idx)")
                        .accessibilityLabel(loc("manage.moveDown"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name).font(.system(size: 12, weight: .medium))
                        Text(profile.servers.joined(separator: ", ")).font(.system(size: 10)).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button { state.deleteCustom(profile) } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).foregroundColor(.red)
                        .accessibilityIdentifier("manage-delete-\(idx)")
                        .accessibilityLabel(String(format: loc("manage.delete"), profile.name))
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                Divider()
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
    }
}

/// Version / build / copyright / GitHub info.
struct AboutPaneView: View {
    private var versionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "—"
    }
    private var buildString: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "—"
    }

    var body: some View {
        VStack(spacing: 0) {
            row(LocalizedStringKey("about.version")) { Text(versionString).font(.system(size: 12)) }
            Divider()
            row(LocalizedStringKey("about.build")) { Text(buildString).font(.system(size: 12)) }
            Divider()
            row(LocalizedStringKey("about.copyright")) { Text(loc("about.copyright")).font(.system(size: 12)).foregroundColor(.secondary) }
            Divider()
            row(LocalizedStringKey("about.githubRepository")) {
                Button(loc("about.githubLink")) {
                    if let url = URL(string: "https://github.com/skottles") { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.plain).foregroundColor(Color(red: 0.16, green: 0.45, blue: 0.92))
                .accessibilityIdentifier("about-github-link")
                .accessibilityLabel(loc("about.githubLinkLabel"))
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
    }

    private func row(_ label: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        HStack {
            Text(label).font(.system(size: 12))
            Spacer()
            value()
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }
}

// MARK: - Menu bar icon (template PNG, auto-adapting)

/// Loads the bundled menu-bar icon as a *template* image. macOS renders template
/// images with its own menu-bar color — black on light menu bars, white on dark
/// ones — per display, exactly like SF Symbols and other apps' status icons.
/// This avoids appearance-logic bugs (e.g. NSApp.effectiveAppearance not
/// matching the menu bar actually drawn on a secondary display).
enum MenuBarIcons {
    static func image() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "icon-template", withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        // 18pt is the standard status-item icon height in a 24pt menu bar.
        img.size = NSSize(width: 18, height: 18)
        img.isTemplate = true
        return img
    }
}

// MARK: - Settings sidebar glyphs (pre-rendered Iconoir PNGs)

/// Loads bundled white-on-transparent glyph PNGs used inside the colored
/// sidebar chips of the Settings pane. Artwork: Iconoir icons (MIT license,
/// see README Credits). SF Symbols remain as a fallback if assets are missing.
enum SidebarGlyphs {
    static func image(named name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let img = NSImage(contentsOf: url) else { return nil }
        return img
    }
}

struct MenuBarIconView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let img = MenuBarIcons.image() {
                Image(nsImage: img)
                    .accessibilityIdentifier("menu-bar-icon")
                    .accessibilityLabel("DNS Swap menu")
            } else {
                // Fallback if the PNG assets are missing from the bundle.
                Image(systemName: "network")
                    .resizable()
                    .frame(width: 16, height: 16)
            }
        }
        .onAppear {
            // The label renders at startup, so this runs once per launch and
            // gives the pop-up NSMenu a way to open the SwiftUI Settings window.
            MenuBarLocator.openSettingsScene = { id in openWindow(id: id) }
        }
    }
}

struct MenuContentView: View {
    @ObservedObject var state: NetworkState
    @Environment(\.openWindow) private var openWindow

    private var statusText: String {
        if let profile = state.profileFor(location: state.currentLocation) {
            if profile.servers.isEmpty {
                return String(format: loc("menu.status.activeDHCP"), profile.name)
            }
            return String(format: loc("menu.status.active"), profile.name,
                           profile.servers.joined(separator: ", "))
        }
        if !state.knownLocations.isEmpty {
            return String(format: loc("menu.status.customLocation"), state.currentLocation)
        }
        return loc("menu.status.noLocations")
    }

    /// Small uppercase section header, matching the Settings pane style.
    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(.secondary)
            .kerning(1.2)
            .padding(.top, 4)
    }

    /// Localized label for a menu notice (see NetworkState.MenuNotice).
    private func noticeText(_ notice: NetworkState.MenuNotice) -> String {
        switch notice {
        case .cacheCleared:       return loc("menu.notice.cacheCleared")
        case .cacheUnavailable:   return loc("menu.notice.cacheUnavailable")
        case .cacheFlushFailed:   return loc("menu.notice.cacheFlushFailed")
        }
    }

    private var dnsSubtitle: String? {
        guard let profile = state.profileFor(location: state.currentLocation) else { return nil }
        if profile.servers.isEmpty { return loc("menu.subtitle.dhcp") }
        return String(format: loc("menu.subtitle.expected"), profile.servers.joined(separator: ", "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(statusText)
                .font(.system(size: 12, weight: .semibold))
            if let sub = dnsSubtitle {
                Text(sub).font(.system(size: 11)).foregroundColor(.secondary)
            }
            if state.needsSetup {
                Text(LocalizedStringKey("menu.needsSetup"))
                    .font(.system(size: 11))
                    .foregroundColor(.yellow)
            }
            if let err = state.lastError {
                Text(err).font(.system(size: 11)).foregroundColor(.red)
            }
            if let note = state.notice {
                Text(noticeText(note)).font(.system(size: 11)).foregroundColor(.green)
            }

            Divider()

            sectionHeader(LocalizedStringKey("menu.section.builtin"))
            ForEach(state.builtInMenuRows) { row in
                Button(action: { state.select(location: row.locationName) }) {
                    Label {
                        Text(row.name)
                    } icon: {
                        if state.currentLocation == row.locationName {
                            Image(systemName: "checkmark")
                                .foregroundColor(.green)
                        } else {
                            Image(systemName: "circle")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("menu-profile-" + row.locationName.replacingOccurrences(of: " ", with: "-"))
                .accessibilityLabel(row.name)
            }

            // Custom section is always shown; the Add item sits at the bottom
            // of the list once entries exist (and is the only row when empty).
            Divider()
            sectionHeader(LocalizedStringKey("menu.section.custom"))
            ForEach(state.customMenuRows) { row in
                Button(action: { state.select(location: row.locationName) }) {
                    Label {
                        Text(row.name)
                    } icon: {
                        if state.currentLocation == row.locationName {
                            Image(systemName: "checkmark")
                                .foregroundColor(.green)
                        } else {
                            Image(systemName: "circle")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("menu-profile-" + row.locationName.replacingOccurrences(of: " ", with: "-"))
                .accessibilityLabel(row.name)
            }
            Button(action: {
                state.openSettings(initialSection: .manage) { id in MenuBarLocator.openSettingsScene?(id) }
            }) {
                Label {
                    Text(LocalizedStringKey("menu.addCustomDNS"))
                } icon: {
                    Image(systemName: "plus.circle")
                        .foregroundColor(.secondary)
                }
            }
            .accessibilityIdentifier("menu-add-custom-dns")
            .accessibilityLabel(loc("menu.addCustomDNS"))

            Divider()

            // One grouped section for app-level actions (no dividers between them).
            Button(action: {
                state.openSettings { id in MenuBarLocator.openSettingsScene?(id) }
            }) {
                Label {
                    Text(LocalizedStringKey("menu.settings"))
                } icon: {
                    Image(systemName: "gearshape")
                        .foregroundColor(.secondary)
                }
            }
            .disabled(state.settingsButtonDisabled)
            .accessibilityIdentifier("menu-settings")
            .accessibilityLabel(loc("menu.settings"))

            Button(action: { state.openNetworkSettings() }) {
                Label {
                    Text(LocalizedStringKey("menu.openNetworkSettings"))
                } icon: {
                    Image(systemName: "gearshape")
                        .foregroundColor(.secondary)
                }
            }
            .accessibilityIdentifier("menu-open-network-settings")
            .accessibilityLabel(loc("menu.openNetworkSettings"))

            Button(action: { state.clearDNSCache() }) {
                Label {
                    Text(LocalizedStringKey("menu.clearCache"))
                } icon: {
                    Image(systemName: "arrow.clockwise.circle")
                        .foregroundColor(.secondary)
                }
            }
            .accessibilityIdentifier("menu-clear-dns-cache")
            .accessibilityLabel(loc("menu.clearCache"))

            if !UpdateManager.isHomebrewInstall {
                Button(action: { UpdateManager.shared.checkForUpdates() }) {
                    Label {
                        Text(LocalizedStringKey("menu.checkForUpdates"))
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundColor(.secondary)
                    }
                }
                .accessibilityIdentifier("menu-check-for-updates")
                .accessibilityLabel(loc("menu.checkForUpdates"))
            }

            Divider()

            HStack(spacing: 24) {
                Button(loc("menu.refresh")) { state.refresh() }
                    .accessibilityIdentifier("menu-refresh")
                    .accessibilityLabel(loc("menu.refresh"))
                Button(loc("menu.quit")) { NSApplication.shared.terminate(nil) }
                    .accessibilityIdentifier("menu-quit")
                    .accessibilityLabel(loc("menu.quit"))
            }
            .font(.system(size: 11))
        }
        .padding(10)
    }
}

/// Opens the DNS Swap menu as a real native NSMenu positioned at the status
/// item's icon. The menu bar ignores injected mouse clicks on current macOS
/// builds (verified: not even the Apple menu responds), so we can't click the
/// icon. Instead we use the same technique Amphetamine uses: pop up a real
/// NSMenu at the icon's screen location via NSMenu's positioning API, anchored
/// to a transparent, click-through "focus window" that is destroyed when the
/// menu closes. The result is a genuine system menu — checkmarks, separators,
/// and click-outside dismissal come from the OS itself.
@MainActor
enum MenuBarLocator {
    /// Shared menu state, assigned once at launch (see DNSSwapApp.init).
    static weak var state: NetworkState?

    /// Bridge used to open the SwiftUI-owned Settings window from menu actions:
    /// the menu is built outside any SwiftUI view, so it has no access to the
    /// openWindow environment. Set from MenuBarIconView.onAppear (the label
    /// renders at startup, so this runs once per launch).
    static var openSettingsScene: ((String) -> Void)?

    /// The hosted menu window currently showing; nil when the menu is closed.
    private static var hostWindow: NSWindow?

    /// Event monitors / observers that dismiss the hosted menu.
    private static var dismissMonitors: [Any] = []
    private static var dismissObservers: [NSObjectProtocol] = []

    /// When the hosted menu was opened; clicks in the same event-loop tick are
    /// ignored so opening via the locate button doesn't instantly close it.
    private static var openedAt = Date()

    // MARK: Accessibility helpers

    private static func attr(_ element: AXUIElement, _ name: String) -> Any? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func find(identifier: String, in element: AXUIElement) -> AXUIElement? {
        if (attr(element, "AXIdentifier") as? String) == identifier { return element }
        for child in (attr(element, "AXChildren") as? [Any] ?? []) {
            let any = child as AnyObject
            // Skip anything that isn't a UI element (avoids a bad cast).
            guard CFGetTypeID(any) == AXUIElementGetTypeID() else { continue }
            if let found = find(identifier: identifier, in: child as! AXUIElement) { return found }
        }
        return nil
    }

    /// Screen-space frame of the status item's icon, or nil if the icon isn't
    /// in the accessibility tree yet. NOTE: AX reports menu bar elements with a
    /// top-left origin (the icon's y is ~7.5, measured from the top), which is
    /// the opposite of the bottom-left origin NSWindow/popUp expects.
    private static func iconScreenFrame() -> NSRect? {
        let ax = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        for _ in 0..<20 {
            if let target = find(identifier: "menu-bar-icon", in: ax),
               let posAny = attr(target, "AXPosition"), let sizeAny = attr(target, "AXSize") {
                var pos = CGPoint.zero, size = CGSize.zero
                let p = posAny as! AXValue, s = sizeAny as! AXValue
                if AXValueGetValue(p, AXValueType(rawValue: kAXValueCGPointType)!, &pos),
                   AXValueGetValue(s, AXValueType(rawValue: kAXValueCGSizeType)!, &size) {
                    return NSRect(x: pos.x, y: pos.y, width: size.width, height: size.height)
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return nil
    }

    static func open() {
        guard let state = state else { return }
        // If a previous menu is still anchored (its close event never fired
        // on one observed macOS run), tear the old anchor down instead of
        // stacking a second one — and never block opening because of it.
        if hostWindow != nil { cleanup() }
        let frame = iconScreenFrame()
            ?? (NSScreen.main.map { NSRect(x: $0.frame.maxX - 116, y: 8,
                                           width: 16, height: 16) } ?? .zero)
        showHostedMenu(state: state, iconRect: frame)
    }

    // MARK: Hosted menu (reuses the SwiftUI menu the icon click shows)

    /// Shows the same SwiftUI `MenuContentView` the menu bar icon click shows,
    /// hosted in a menu-styled window anchored below the icon. Reusing the real
    /// SwiftUI content (instead of a native NSMenu) keeps the look identical:
    /// dark menu material, custom icons, and the "Active: …" status header.
    private static func showHostedMenu(state: NetworkState, iconRect: NSRect) {
        guard let screen = NSScreen.main else { return }
        state.refresh() // keep the status header current, like the real menu

        let contentWidth: CGFloat = 240
        let window = makeHostWindow(on: screen)

        // Rounded, shadowed, menu-material panel.
        let shadowView = MenuShadowView()
        let panel = MenuPanel()
        shadowView.addSubview(panel)

        // The real SwiftUI menu content, hosted outside any SwiftUI scene.
        let host = NSHostingView(rootView: MenuContentView(state: state))
        panel.effect.addSubview(host)

        let contentHeight = measureHostHeight(host: host, width: contentWidth - 24)
        let panelHeight = contentHeight + 20 // 10pt top + 10pt bottom padding
        let shadowMargin: CGFloat = 10

        window.contentView = shadowView
        window.setContentSize(NSSize(width: contentWidth + shadowMargin * 2,
                                     height: panelHeight + shadowMargin * 2))
        shadowView.configure(withPanel: panel,
                             panelSize: NSSize(width: contentWidth, height: panelHeight),
                             margin: shadowMargin)
        host.frame = NSRect(x: 12, y: 10, width: contentWidth - 24, height: contentHeight)

        // Anchor the panel just below the icon, clamped to the screen.
        let x = min(max(screen.frame.minX + 8, iconRect.midX - contentWidth / 2),
                    screen.frame.maxX - contentWidth - 8)
        let iconBottomBL = screen.frame.maxY - (iconRect.minY + iconRect.height)
        // The window's TOP must sit just below the icon (it extends downward).
        // In bottom-left origin, origin.y is the window's bottom, so subtract
        // the full window height from the desired top.
        let windowHeight = panelHeight + shadowMargin * 2
        let origin = CGPoint(x: x - shadowMargin, y: (iconBottomBL - 2) - windowHeight)
        window.setFrameOrigin(origin)
        window.makeKeyAndOrderFront(nil)

        hostWindow = window
        openedAt = Date()
        installDismissMonitors()
    }

    /// Natural height of the hosted SwiftUI content for a given width.
    private static func measureHostHeight(host: NSView, width: CGFloat) -> CGFloat {
        host.frame = NSRect(x: 0, y: 0, width: width, height: 1)
        host.displayIfNeeded()
        let h = host.fittingSize.height
        return h > 1 ? h : 120
    }

    /// Borderless window that can become key so the hosted menu receives input.
    private static func makeHostWindow(on screen: NSScreen) -> NSWindow {
        let window = KeyableBorderlessWindow(contentRect: screen.frame,
                                              styleMask: .borderless,
                                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .popUpMenu
        window.isReleasedWhenClosed = false
        return window
    }

    /// Installs monitors that dismiss the hosted menu.
    private static func installDismissMonitors() {
        let mouse = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseUp, .keyDown]) { (ev: NSEvent?) -> NSEvent? in
            // Ignore the click that opened the menu (same event-loop tick).
            guard Date().timeIntervalSince(openedAt) > 0.3 else { return ev }
            if ev?.type == .keyDown, ev?.keyCode == 53 { DispatchQueue.main.async { cleanup() } }
            if ev?.type == .leftMouseUp { DispatchQueue.main.async { cleanup() } }
            return ev
        }
        if let m = mouse { dismissMonitors.append(m) }
        let global = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { _ in
            guard Date().timeIntervalSince(openedAt) > 0.3 else { return }
            DispatchQueue.main.async { cleanup() }
        }
        if let g = global { dismissMonitors.append(g) }
        // Dismiss when the app deactivates (clicking another app / Cmd-Tab).
        let resign = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { cleanup() }
        }
        dismissObservers.append(resign)
    }

    /// Tears down the hosted menu window and its dismissal monitors.
    fileprivate static func cleanup() {
        for m in dismissMonitors { NSEvent.removeMonitor(m) }
        dismissMonitors.removeAll()
        for o in dismissObservers { NotificationCenter.default.removeObserver(o) }
        dismissObservers.removeAll()
        hostWindow?.close()
        hostWindow = nil
    }
}

/// Borderless window that can become key so the hosted menu receives input.
private final class KeyableBorderlessWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Rounded, shadowed, menu-material background panel.
private final class MenuPanel: NSView {
    let effect = NSVisualEffectView()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        addSubview(effect)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Casts a soft shadow under the rounded panel (the window is a touch larger
/// than the panel so the shadow isn't clipped).
private final class MenuShadowView: NSView {
    func configure(withPanel panel: NSView, panelSize: NSSize, margin: CGFloat) {
        panel.frame = NSRect(x: margin, y: margin, width: panelSize.width, height: panelSize.height)
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        layer?.shadowPath = CGPath(roundedRect: panel.frame, cornerWidth: 10, cornerHeight: 10, transform: nil)
    }
}

// MARK: - Onboarding

/// UserDefaults key that marks onboarding as completed/dismissed.
enum OnboardingKeys {
    static let done = "dnsswap.onboardingCompleted"
}

/// One step of the first-run wizard. Title/subtitle/body are semantic keys
/// into Localizable.strings (see locales/); refine translations there without
/// touching layout code.
struct OnboardingStep {
    let titleKey: String
    let subtitleKey: String
    let bodyKeys: [String]
    /// Optional screenshot shown as the step artwork (bundled as
    /// `onboard-<name>.png` in Resources); falls back to the app icon.
    var screenshotName: String? = nil
}

/// Temporary onboarding sizing/centering debug logger. Remove once sizing is
/// verified.
/// Reports the onboarding content's laid-out height (fixed 680 width, height
/// intrinsic) so the window can be resized to fit it reliably — NSHostingView
/// does NOT re-measure for a changed frame, so fittingSize goes stale.
struct OnboardHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Amphetamine-style onboarding window shown on first launch. Step 1 uses the
/// app icon as artwork; steps 2–4 show UI screenshots (bundled as
/// `onboard-<name>.png`). Each step has its own button set:
/// 1) Next · 2) Previous+Next · 3) Previous+Next · 4) Previous+End.
struct OnboardingView: View {
    private static let steps: [OnboardingStep] = [
        .init(titleKey: "onboarding.step1.title", subtitleKey: "onboarding.step1.subtitle",
              bodyKeys: ["onboarding.step1.body1", "onboarding.step1.body2"]),
        .init(titleKey: "onboarding.step2.title", subtitleKey: "onboarding.step2.subtitle",
              bodyKeys: ["onboarding.step2.body"],
              screenshotName: "onboard-04-menu"),
        .init(titleKey: "onboarding.step3.title", subtitleKey: "onboarding.step3.subtitle",
              bodyKeys: ["onboarding.step3.body"],
              screenshotName: "onboard-05-settings-auth"),
        .init(titleKey: "onboarding.step4.title", subtitleKey: "onboarding.step4.subtitle",
              bodyKeys: ["onboarding.step4.body1", "onboarding.step4.body2"],
              screenshotName: "onboard-06-custom-active"),
    ]

    @State private var step = 0
    @State private var dontShowAgain = false

    /// Notified after every step change so the AppDelegate can resize the
    /// window to the new content height (the window grows to fit, no scroll).
    var onStepChanged: ((Int) -> Void)? = nil

    private var isLast: Bool { step == Self.steps.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            // Artwork + headline (UI screenshots for steps 2–4; icon for step 1)
            VStack(spacing: 14) {
                Spacer(minLength: 6)
                if let shot = Self.steps[step].screenshotName,
                   let url = Bundle.main.url(forResource: shot, withExtension: "png"),
                   let img = NSImage(contentsOf: url) {
                    // Fit inside the content area, but never upscale: images
                    // smaller than the bounds render at their natural (100%)
                    // size, the same way Preview shows them.
                    let maxW: CGFloat = 470, maxH: CGFloat = 570
                    let s = min(maxW / img.size.width, maxH / img.size.height, 1.0)
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: img.size.width * s, height: img.size.height * s)
                        .cornerRadius(10)
                        .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                        .accessibilityIdentifier("onboarding-artwork")
                        .accessibilityLabel(loc("onboarding.artworkScreenshot"))
                } else {
                    iconView(size: 150)
                        .frame(width: 150, height: 150)
                        .accessibilityIdentifier("onboarding-artwork")
                        .accessibilityLabel(loc("onboarding.artworkIcon"))
                }
                Text(LocalizedStringKey(Self.steps[step].titleKey))
                    .font(.system(size: 26, weight: .semibold))
                    .accessibilityIdentifier("onboarding-title")
                Text(LocalizedStringKey(Self.steps[step].subtitleKey))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("onboarding-subtitle")
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 28)   // balances the space below the divider

            // Inset divider so it doesn't run edge-to-edge, like the example.
            Divider()
                .padding(.horizontal, 40)

            // Body copy — grows to fit; the window resizes per step instead
            // of scrolling. Steps without paragraphs but with an action
            // button get the button centered here (Amphetamine style).
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Self.steps[step].bodyKeys, id: \.self) { key in
                    bodyParagraph(loc(key))
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 28)   // matches the space above the divider

            // Footer bar: checkbox left, step buttons right
            HStack {
                Toggle(LocalizedStringKey("onboarding.dontShowAgain"), isOn: $dontShowAgain)
                    .font(.system(size: 12))
                    .accessibilityIdentifier("onboarding-dont-show-again")
                    .accessibilityLabel(loc("onboarding.dontShowAgain"))
                    .onChange(of: dontShowAgain) { newValue in
                        // Persist both directions: checking suppresses future
                        // launches, unchecking re-enables them.
                        UserDefaults.standard.set(newValue, forKey: OnboardingKeys.done)
                    }
                Spacer()
                if step > 0 {
                    Button(loc("onboarding.previous")) { prev() }
                        .accessibilityIdentifier("onboarding-previous")
                        .accessibilityLabel(loc("onboarding.previous"))
                }
                Button(isLast ? loc("onboarding.end") : loc("onboarding.next")) { isLast ? finish() : next() }
                    .accessibilityIdentifier(isLast ? "onboarding-end" : "onboarding-next")
                    .accessibilityLabel(isLast ? loc("onboarding.end") : loc("onboarding.next"))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        // Fixed width only — height grows to fit each step's content; the
        // AppDelegate resizes the window on step changes (see resizeWelcome).
        // The window's empty title bar is transparent and background-colored
        // (see AppDelegate.styleWelcomeWindow), so it blends into this panel.
        .frame(width: 680)
        .background(Color(white: 0.93))
        // No navigationTitle here: SwiftUI re-applying it on step changes made
        // AppKit reset the hidden title bar to visible mid-walkthrough. The
        // window title is set manually in AppDelegate for closeWindow()/reuse
        // lookups, so nothing needs this hook.
    }

    private func next() { step = min(step + 1, Self.steps.count - 1); onStepChanged?(step) }
    private func prev() { step = max(step - 1, 0); onStepChanged?(step) }

    /// Renders one body paragraph. Paragraphs that mention the GitHub URL
    /// render that token as a clickable link (same style as the About pane);
    /// everything else is plain, wrapping text.
    @ViewBuilder
    private func bodyParagraph(_ text: String) -> some View {
        let token = "github.com/skottles"
        if text.contains(token),
           let r = text.range(of: token),
           let url = URL(string: "https://github.com/skottles") {
            HStack(spacing: 0) {
                Text(String(text[..<r.lowerBound]))
                Button(token) { NSWorkspace.shared.open(url) }
                    .buttonStyle(.plain)
                    .foregroundColor(Color(red: 0.16, green: 0.45, blue: 0.92))
                    .accessibilityIdentifier("onboarding-github-link")
                    .accessibilityLabel("GitHub repository (github.com/skottles)")
                Text(String(text[r.upperBound...]))
            }
            .font(.system(size: 13))
        } else {
            Text(text)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
        }
    }


    /// Hides the welcome window. Whether future launches are suppressed is
    /// decided by the "Don't show this window again" checkbox.
    private func finish() {
        UserDefaults.standard.set(dontShowAgain, forKey: OnboardingKeys.done)
        closeWindow()
    }

    /// Hides the welcome window instead of closing it. Closing an
    /// NSHostingController-hosted NSWindow crashes inside AppKit's
    /// _NSWindowTransformAnimation teardown (EXC_BAD_ACCESS — see crash
    /// reports from 2026-12-14), so we orderOut and reuse the window if it's
    /// ever needed again.
    private func closeWindow() {
        NSApp.windows.first(where: { $0.title == loc("window.welcome.title") })?.orderOut(nil)
    }

    /// The app icon artwork, used as the step illustration.
    private func iconView(size: CGFloat) -> some View {
        Group {
            if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
               let img = NSImage(contentsOf: url) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "network")
                    .font(.system(size: size * 0.5))
            }
        }
    }
}

// MARK: - App

@main
struct DNSSwapApp: App {
    // SwiftUI's MenuBarExtra defers view lifecycle callbacks (.task/.onAppear)
    // until the user interacts with the menu, so first-launch onboarding can't
    // be opened from a scene hook. This delegate opens it at real app launch.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let manager = NetworkState()

    init() {
        if CommandLine.arguments.contains("--status") {
            Self.printStatusCLI()
            exit(0)
        }
        MenuBarLocator.state = manager
        let stateToStart = manager
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            stateToStart.start()
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(state: manager)
                .onAppear { manager.refresh() }
        } label: {
            MenuBarIconView()
        }

        // SwiftUI-owned Settings window. Opening it sets state.settingsOpen;
        // the red close button fires .onDisappear in SettingsView, which clears
        // the flag. After an auth dialog dismisses we re-raise it via
        // raiseSettingsWindow() (see NetworkState).
        WindowGroup(id: "settings") {
            SettingsView(state: manager)
        }
    }

    /// CLI mode (`DNSSwap --status`): print current state and exit. Used for testing.
    private static func printStatusCLI() {
        let loc = NetworkSetup.currentLocation() ?? "<unreadable>"
        let locations = NetworkSetup.listLocations().joined(separator: ", ")
        var dnsLine = "none (DHCP)"
        if let dns = NetworkSetup.wifiDNSServers() {
            if let err = dns.error {
                dnsLine = "error: \(err)"
            } else if !dns.servers.isEmpty {
                dnsLine = dns.servers.joined(separator: ", ")
            }
        }
        let active = profiles.first(where: { $0.locationName == loc })?.displayName ?? "none (custom location)"
        print("Current location: \(loc)")
        print("Known locations:  \(locations.isEmpty ? "<none>" : locations)")
        print("Wi-Fi DNS:        \(dnsLine)")
        print("Active profile:   \(active)")
    }
}

// MARK: - App delegate (first-launch onboarding)

/// Opens the first-run onboarding window at app launch. SwiftUI's MenuBarExtra
/// defers view lifecycle callbacks until the user interacts with the menu, so
/// a scene-level hook can't run at startup; this delegate hosts OnboardingView
/// in its own NSWindow instead. styleWindow()/closeWindow() inside OnboardingView
/// find and manage it by title ("Welcome"), exactly as before.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.migrateLegacyDefaultsIfNeeded()
        let done = UserDefaults.standard.bool(forKey: OnboardingKeys.done)
        guard !done else { return }
        Self.openOnboardingWindow()
    }

    /// One-time carry-over of settings from the pre-rename bundle ID
    /// (com.scott.dnsswap) into com.skottles.dnsswap. Per-key "only if absent"
    /// makes it idempotent and safe to run every launch; window-frame keys are
    /// skipped because they belong to scenes that no longer exist.
    private static func migrateLegacyDefaultsIfNeeded() {
        let legacy = "com.scott.dnsswap"
        guard let old = UserDefaults.standard.persistentDomain(forName: legacy), !old.isEmpty else { return }
        for (key, value) in old where !key.hasPrefix("NSWindow Frame")
            && UserDefaults.standard.object(forKey: key) == nil {
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    /// A menu bar agent should never quit just because its last window closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private static func openOnboardingWindow() {
        // Reuse an existing hidden welcome window if one is around (defensive;
        // the delegate normally fires once per launch).
        if let existing = NSApp.windows.first(where: { $0.title == loc("window.welcome.title") }) {
            existing.orderFront(nil)
            return
        }
        // A real titled window gives macOS chrome (rounded corners + shadow);
        // styleWelcomeWindow makes the empty title bar transparent and paints
        // it the content background color, so the window reads as one seamless
        // panel and the whole frame can be centered directly.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = loc("window.welcome.title") // closeWindow()/reuse lookup match on this title
        window.contentViewController = NSHostingController(rootView: OnboardingView(onStepChanged: { _ in
            Self.resizeWelcome(window)
        }))
        Self.styleWelcomeWindow(window) // wizard styling before first display
        window.makeKeyAndOrderFront(nil)
        // Size the first step precisely once its content is laid out.
        Self.resizeWelcome(window)
    }

    /// Centers and sizes the welcome window like a system wizard: keeps real
    /// window chrome (rounded corners + shadow) but makes the empty title bar
    /// transparent and background-colored, then positions it. Called
    /// synchronously before first display.
    private static func styleWelcomeWindow(_ window: NSWindow) {
        // Keep a real titled window (rounded corners + drop shadow) but hide
        // the title bar's controls and text. Make the bar transparent and paint
        // it the window background color so the empty strip blends into the
        // content: the window reads as one seamless rounded panel (Amphetamine
        // style) and the whole frame — which is then exactly the visible window
        // — can be centered directly.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(white: 0.93, alpha: 1) // matches OnboardingView's background
        // Hide the traffic-light buttons too, so the bar stays completely
        // empty like the Amphetamine example; End dismisses the wizard.
        for button in [NSWindow.ButtonType.closeButton,
                        NSWindow.ButtonType.miniaturizeButton,
                        NSWindow.ButtonType.zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        let size = NSSize(width: 680, height: 520)
        if let s = window.screen ?? NSScreen.main {
            let vf = s.visibleFrame
            window.setFrame(NSRect(x: vf.midX - size.width / 2,
                                   y: vf.midY - size.height / 2,
                                   width: size.width, height: size.height), display: true)
        } else {
            window.setContentSize(size)
        }
    }

    /// Grows or shrinks the welcome window to fit the current step's content.
    /// Called from OnboardingView's step-change callback plus shortly after
    /// launch, so the window tracks content instead of scrolling. Keeps the
    /// frame centered on screen when resizing.
    private static func resizeWelcome(_ window: NSWindow) {
        // NSHostingView does not re-measure synchronously after a state change,
        // so read the content's fitted size only after the new step has been
        // laid out (~0.12s). Reading earlier returns the previous step's size.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard let vc = window.contentViewController as? NSHostingController<OnboardingView> else { return }
            let fit = vc.view.fittingSize
            guard fit.width > 100, fit.height > 100 else { return } // not laid out yet
            guard let screen = window.screen ?? NSScreen.main else { return }
            let vf = screen.visibleFrame
            // The hidden title bar occupies space ABOVE the content area. Size
            // the content area to exactly fit this step (AppKit adds the title
            // bar on top automatically), then center the CONTENT — not the whole
            // frame — on the visible frame. Centering the whole frame instead
            // leaves the title-bar strip pushing the visible content below the
            // screen's vertical center, which reads as "off center" vertically.
            let contentH = fit.height
            // The hidden title bar occupies space ABOVE the content area. Read
            // its real height from the window geometry (it is constant for this
            // window style) instead of assuming a fixed value.
            let titleBarH = max(0, window.frame.height
                - window.contentRect(forFrameRect: window.frame).height)
            // The title bar is transparent and painted the same color as the
            // content background, so the whole frame IS the visible window:
            // center the FRAME on the visible frame and the content lands on
            // screen center as well.
            let frameH = contentH + titleBarH
            window.animator().setFrame(NSRect(
                x: vf.midX - 680 / 2,
                y: vf.midY - frameH / 2,
                width: 680,
                height: frameH), display: true)
        }
    }
}