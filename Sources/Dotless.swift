// Dotless — quit Finder, hide the Dock's running dots, or hide the Dock entirely.
// Every change is reversible: Dotless remembers your original settings and "Restore" puts them back.
import SwiftUI
import AppKit

// MARK: - Preferences of other apps (read via CFPreferences, written via /usr/bin/defaults)

enum Prefs {
    static func value(_ key: String, _ domain: String) -> Any? {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString)
    }
    static func bool(_ key: String, _ domain: String) -> Bool? { (value(key, domain) as? NSNumber)?.boolValue }
    static func double(_ key: String, _ domain: String) -> Double? { (value(key, domain) as? NSNumber)?.doubleValue }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus } catch { return -1 }
    }
    static func write(_ domain: String, _ key: String, bool v: Bool) { run("/usr/bin/defaults", ["write", domain, key, "-bool", v ? "true" : "false"]) }
    static func write(_ domain: String, _ key: String, float v: Double) { run("/usr/bin/defaults", ["write", domain, key, "-float", String(v)]) }
    static func delete(_ domain: String, _ key: String) { run("/usr/bin/defaults", ["delete", domain, key]) }

    /// Put a saved original value back, or remove the key if there was none.
    static func restore(_ domain: String, _ key: String, _ original: Any?) {
        switch original {
        case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): write(domain, key, bool: n.boolValue)
        case let n as NSNumber: write(domain, key, float: n.doubleValue)
        default: delete(domain, key)
        }
    }
    static func restartDock() { run("/usr/bin/killall", ["Dock"]) }
}

// MARK: - Model

@MainActor
final class Model: ObservableObject {
    nonisolated static let dock = "com.apple.dock", finder = "com.apple.finder"
    nonisolated static let finderID = "com.apple.finder"
    nonisolated static let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    @Published var finderRunning = true
    /// "Quit Finder" is a mode: while on, Finder is quit again whenever its last window closes.
    @Published var keepFinderClosed = false
    @Published var dotsHidden = false
    @Published var dockHidden = false
    @Published var busy = false

    private let store = UserDefaults.standard
    private var observers: [NSObjectProtocol] = []
    private var watcher: Timer?
    private var finderLaunchedAt = Date.distantPast
    private var emptyTicks = 0
    private var sawWindow = true       // a real Finder window has been open since Finder launched (true at start: treat as "closed")
    private var openedWindow = false   // Dotless already opened one for this launch

    init() {
        refresh()
        startWatching()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Model.finderID else { return }
                MainActor.assumeIsolated {
                    if note.name == NSWorkspace.didLaunchApplicationNotification {
                        self?.finderLaunchedAt = Date(); self?.sawWindow = false; self?.openedWindow = false
                    }
                    self?.refresh()
                }
            })
        }
    }

    var anyOn: Bool { keepFinderClosed || dotsHidden || dockHidden }

    /// Finder's real windows (minimized and other-Space windows count; its thin menu-bar strips don't).
    nonisolated static func finderWindowCount() -> Int {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: finderID).first?.processIdentifier else { return 0 }
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.filter { w in
            guard (w[kCGWindowOwnerPID as String] as? Int32) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let width = (b["Width"] as? NSNumber)?.doubleValue, let height = (b["Height"] as? NSNumber)?.doubleValue else { return false }
            let onscreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let x = (b["X"] as? NSNumber)?.doubleValue ?? -1
            // Finder keeps an invisible 500×500 helper window at x = 0 after launch; it isn't a real window.
            if !onscreen && width == 500 && height == 500 && x == 0 { return false }
            return width > 120 && height > 120
        }.count
    }

    private func startWatching() {
        watcher = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        // Pick up changes made from the command line or another copy of Dotless.
        let keep = store.bool(forKey: "keepFinderClosed")
        if keep != keepFinderClosed { keepFinderClosed = keep }
        guard keepFinderClosed, !busy, finderRunning else { emptyTicks = 0; return }
        let windows = Model.finderWindowCount()
        if windows > 0 { sawWindow = true; emptyTicks = 0; return }
        if !sawWindow {
            // You opened Finder (e.g. from the Dock) but it came up without a window: give it one.
            if !openedWindow && Date().timeIntervalSince(finderLaunchedAt) > 0.8 { openedWindow = true; Model.openFinderWindow() }
            return
        }
        // Its last window closed: quit it again so the dot goes away.
        emptyTicks += 1
        if emptyTicks >= 2 { emptyTicks = 0; sawWindow = false; _ = work { await Model.quitFinder() } }
    }

    /// Opens a Finder window at the user's "New Finder windows show" location (home folder by default).
    static func openFinderWindow() {
        var url = FileManager.default.homeDirectoryForCurrentUser
        if let s = Prefs.value("NewWindowTargetPath", finder) as? String, let u = URL(string: s), u.isFileURL,
           FileManager.default.fileExists(atPath: u.path) { url = u }
        NSWorkspace.shared.open(url)
    }

    nonisolated static func quitFinder() async {
        // Adds "Quit Finder" (⌘Q) to Finder's menu and lets it quit cleanly, so the Dock won't relaunch it.
        if Prefs.bool("QuitMenuItem", finder) != true { Prefs.write(finder, "QuitMenuItem", bool: true) }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: finderID) { app.terminate() }
        for _ in 0..<30 where !NSRunningApplication.runningApplications(withBundleIdentifier: finderID).isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: finderID).isEmpty {
            Prefs.run("/usr/bin/osascript", ["-e", "tell application \"Finder\" to quit"])
        }
    }

    func refresh() {
        finderRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.finderID).isEmpty
        keepFinderClosed = store.bool(forKey: "keepFinderClosed")
        dotsHidden = Prefs.bool("show-process-indicators", Self.dock) == false
        dockHidden = Prefs.bool("autohide", Self.dock) == true && (Prefs.double("autohide-delay", Self.dock) ?? 0) >= 100
    }

    // Save the user's original value once, before Dotless touches a key.
    private func remember(_ domain: String, _ key: String) {
        let k = "orig.\(domain).\(key)"
        guard store.object(forKey: k + ".saved") == nil else { return }
        store.set(true, forKey: k + ".saved")
        if let v = Prefs.value(key, domain) { store.set(v, forKey: k) } else { store.removeObject(forKey: k) }
    }
    private func putBack(_ domain: String, _ key: String) {
        let k = "orig.\(domain).\(key)"
        guard store.bool(forKey: k + ".saved") else { return }
        Prefs.restore(domain, key, store.object(forKey: k))
        store.removeObject(forKey: k); store.removeObject(forKey: k + ".saved")
    }

    // MARK: Finder

    @discardableResult func setFinderClosed(_ closed: Bool) -> Task<Void, Never> {
        store.set(closed, forKey: "keepFinderClosed")
        keepFinderClosed = closed
        return work {
            if closed {
                await MainActor.run { self.remember(Self.finder, "QuitMenuItem") }
                await Model.quitFinder()
            } else {
                let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = false
                _ = try? await NSWorkspace.shared.openApplication(at: Self.finderURL, configuration: cfg)
            }
        }
    }

    // MARK: Dock

    @discardableResult func setDotsHidden(_ hide: Bool) -> Task<Void, Never> {
        return work {
            await MainActor.run { self.remember(Self.dock, "show-process-indicators") }
            if hide { Prefs.write(Self.dock, "show-process-indicators", bool: false) }
            else { await MainActor.run { self.putBack(Self.dock, "show-process-indicators") }
                   if Prefs.bool("show-process-indicators", Self.dock) == false { Prefs.delete(Self.dock, "show-process-indicators") } }
            Prefs.restartDock()
        }
    }

    @discardableResult func setDockHidden(_ hide: Bool) -> Task<Void, Never> {
        return work {
            await MainActor.run { self.remember(Self.dock, "autohide"); self.remember(Self.dock, "autohide-delay") }
            if hide {
                Prefs.write(Self.dock, "autohide", bool: true)
                Prefs.write(Self.dock, "autohide-delay", float: 1000) // the Dock waits ~17 minutes before showing
            } else {
                await MainActor.run { self.putBack(Self.dock, "autohide"); self.putBack(Self.dock, "autohide-delay") }
                if (Prefs.double("autohide-delay", Self.dock) ?? 0) >= 100 { Prefs.delete(Self.dock, "autohide-delay") }
            }
            Prefs.restartDock()
        }
    }

    @discardableResult func restoreAll() -> Task<Void, Never> {
        return work {
            await MainActor.run {
                self.store.set(false, forKey: "keepFinderClosed")
                for k in ["show-process-indicators", "autohide", "autohide-delay"] { self.putBack(Self.dock, k) }
                self.putBack(Self.finder, "QuitMenuItem")
            }
            Prefs.restartDock()
            if NSRunningApplication.runningApplications(withBundleIdentifier: Self.finderID).isEmpty {
                let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = false
                _ = try? await NSWorkspace.shared.openApplication(at: Self.finderURL, configuration: cfg)
            }
        }
    }

    private func work(_ job: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        busy = true
        return Task.detached {
            await job()
            try? await Task.sleep(for: .milliseconds(600))
            await MainActor.run { self.refresh(); self.busy = false }
        }
    }
}

// MARK: - UI

struct ToggleRow: View {
    let icon: String, title: String, detail: String
    @Binding var on: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(on ? Color.white : Color.secondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(on ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.08))))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: $on).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .contentShape(Rectangle())
        .onTapGesture { on.toggle() }
    }
}

struct FooterButton: View {
    let title: String
    var enabled = true
    var tint: Color? = nil
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: tint == nil ? .regular : .semibold))
            .foregroundStyle(tint ?? (enabled ? Color.primary.opacity(0.85) : Color.secondary.opacity(0.55)))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(tint.map { $0.opacity(0.13) } ?? Color.primary.opacity(hover && enabled ? 0.07 : 0)))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { if enabled { action() } }
    }
}

/// First click arms it ("Quit?" in red), second click quits. Disarms after 3 s.
struct QuitButton: View {
    @State private var armed: Bool
    @State private var disarm: Task<Void, Never>?
    init(armed: Bool = false) { _armed = State(initialValue: armed) }
    var body: some View {
        FooterButton(title: armed ? "Quit?" : "Quit", tint: armed ? .red : nil) {
            if armed { NSApp.terminate(nil); return }
            withAnimation(.easeOut(duration: 0.15)) { armed = true }
            disarm?.cancel()
            disarm = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.15)) { armed = false } }
            }
        }
    }
}

struct Panel: View {
    @EnvironmentObject var m: Model
    var quitArmed = false
    private var activeCount: Int { [m.keepFinderClosed, m.dotsHidden, m.dockHidden].filter { $0 }.count }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Dotless").font(.system(size: 13, weight: .semibold))
                Spacer()
                if m.busy {
                    ProgressView().controlSize(.mini)
                } else {
                    Text(activeCount == 0 ? "Default" : "\(activeCount) on")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(activeCount == 0 ? Color.secondary : Color.white)
                        .padding(.horizontal, 7).frame(height: 18)
                        .background(Capsule().fill(activeCount == 0 ? AnyShapeStyle(Color.primary.opacity(0.07)) : AnyShapeStyle(Color.accentColor.gradient)))
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 28)

            VStack(spacing: 0) {
                ToggleRow(icon: "face.smiling", title: "Quit Finder",
                          detail: !m.keepFinderClosed ? "Also hides desktop icons" : (m.finderRunning ? "Quits again when you close it" : "Reopen it from the Dock"),
                          on: Binding(get: { m.keepFinderClosed }, set: { m.setFinderClosed($0) }))
                Divider().padding(.leading, 46)
                ToggleRow(icon: "circle.dotted", title: "Hide running dots", detail: "Under every app in the Dock",
                          on: Binding(get: { m.dotsHidden }, set: { m.setDotsHidden($0) }))
                Divider().padding(.leading, 46)
                ToggleRow(icon: "dock.rectangle", title: "Hide the Dock", detail: "Until you switch it off",
                          on: Binding(get: { m.dockHidden }, set: { m.setDockHidden($0) }))
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
            .disabled(m.busy)
            .padding(.top, 6)

            Divider().padding(.vertical, 6).padding(.horizontal, 4)
            HStack(spacing: 0) {
                FooterButton(title: "Restore defaults", enabled: activeCount > 0 && !m.busy) { m.restoreAll() }
                Spacer()
                QuitButton(armed: quitArmed)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(width: 300)
        .background { Button("") { NSApp.terminate(nil) }.keyboardShortcut("q").opacity(0) }
    }
}

// MARK: - Entry: menu bar app, or a command when given one (handy for scripts and Shortcuts)

@main
enum Entry {
    static let commands = ["status", "quit-finder", "open-finder", "hide-dots", "show-dots", "hide-dock", "show-dock", "restore", "preview"]
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first, commands.contains(cmd) else { DotlessApp.main(); return }
        MainActor.assumeIsolated {
            let m = Model()
            Task { @MainActor in
                switch cmd {
                case "quit-finder": await m.setFinderClosed(true).value
                case "open-finder": await m.setFinderClosed(false).value
                case "hide-dots": await m.setDotsHidden(true).value
                case "show-dots": await m.setDotsHidden(false).value
                case "hide-dock": await m.setDockHidden(true).value
                case "show-dock": await m.setDockHidden(false).value
                case "restore": await m.restoreAll().value
                case "preview":
                    if args.contains("dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
                    if args.contains("on") { m.keepFinderClosed = true; m.finderRunning = false; m.dotsHidden = true }
                    let host = NSHostingView(rootView: Panel(quitArmed: args.contains("armed")).environmentObject(m))
                    let size = host.fittingSize
                    let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
                    fx.material = .menu; fx.state = .active; fx.blendingMode = .behindWindow
                    fx.wantsLayer = true; fx.layer?.cornerRadius = 12; fx.layer?.masksToBounds = true
                    host.frame = fx.bounds; fx.addSubview(host)
                    let w = NSWindow(contentRect: fx.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                    w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true
                    w.contentView = fx; w.center(); w.orderFrontRegardless()
                    print("window \(w.windowNumber)"); fflush(stdout)
                    try? await Task.sleep(for: .seconds(3))
                    exit(0)
                default: break
                }
                m.refresh()
                print("finder: \(m.finderRunning ? "running" : "closed")  dots: \(m.dotsHidden ? "hidden" : "shown")  dock: \(m.dockHidden ? "hidden" : "shown")")
                exit(0)
            }
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApp.run()
    }
}

struct DotlessApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        MenuBarExtra {
            Panel().environmentObject(model)
        } label: {
            Image(systemName: model.anyOn ? "circle.slash" : "circle.dotted")
        }
        .menuBarExtraStyle(.window)
    }
}
