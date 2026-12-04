import AppKit
import ScreentagCore

/// The background process (`screentag run`). Watches the mouse and Spaces and flashes labels.
@MainActor
final class Daemon {
    private var config = Config()
    private let flasher = Flasher()
    private var lastScreenID: String?
    private var monitors: [Any] = []
    /// The profile in use, to notice switching desks.
    private var activeProfile: String?
    /// Set when the desk changed and its layout should be restored once the screens settle.
    private var pendingRestore: String?
    private var restoreGeneration = 0
    private var askedForAccessibility = false

    func run() -> Never {
        if let other = Daemon.runningPID(), other != getpid() {
            log("already running (pid \(other)); exiting")
            exit(0)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        reload()
        writePID()
        lastScreenID = Displays.underMouse()?.id
        activeProfile = Resolver.resolve(config, connected: Displays.connectedIDs)?.name

        // Mouse moves anywhere on screen. Global mouse monitors need no special permission.
        if let m = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged],
            handler: { _ in MainActor.assumeIsolated { Daemon.shared?.mouseMoved() } })
        {
            monitors.append(m)
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { Daemon.shared?.spaceChanged() } }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { Daemon.shared?.screensChanged() } }

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init(Signals.reload), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Daemon.shared?.reload() }
        }
        dnc.addObserver(forName: .init(Signals.flash), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Daemon.shared?.flashUnderMouse(force: true) }
        }

        log("running (pid \(getpid())), config \(ConfigStore.configURL.path)")
        app.run()
        exit(0)
    }

    static var shared: Daemon?

    private func mouseMoved() {
        guard let screen = Displays.underMouse(), screen.id != lastScreenID else { return }
        lastScreenID = screen.id
        flash(screen)
    }

    private func spaceChanged() {
        guard config.style.flashOnSpaceChange else { return }
        // Give the window server a moment to report the new desktop as current.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            self?.flashUnderMouse(force: false)
        }
    }

    private func screensChanged() {
        lastScreenID = Displays.underMouse()?.id
        let active = Resolver.resolve(config, connected: Displays.connectedIDs)?.name
        log("screens changed; profile: \(active ?? "none")")
        if active != activeProfile {
            activeProfile = active
            pendingRestore = active
        }
        // macOS sends several of these while monitors connect, and moves windows around itself.
        // Wait until things have been quiet for a few seconds before putting windows back.
        if pendingRestore != nil { scheduleDeskArrival() }
    }

    private func scheduleDeskArrival() {
        restoreGeneration += 1
        let gen = restoreGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.restoreGeneration == gen, let name = self.pendingRestore else { return }
            self.pendingRestore = nil
            guard Resolver.resolve(self.config, connected: Displays.connectedIDs)?.name == name else { return }
            self.arrivedAtDesk(name)
        }
    }

    private func arrivedAtDesk(_ name: String) {
        if config.autoRestoreLayout, let rules = config.profiles[name]?.windows, !rules.isEmpty {
            if Windows.trusted(prompt: !askedForAccessibility) {
                let outcomes = LayoutRunner.restore(rules)
                let moved = outcomes.filter { $0.kind == .moved }.count
                let missing = outcomes.filter { $0.kind == .noWindow }.count
                log("desk \(name): restored layout, \(moved) moved, \(missing) not open")
            } else {
                askedForAccessibility = true
                log("desk \(name): can't restore the layout without Accessibility permission for screentag")
            }
        }
        // Show every screen's label once, so you know where you are.
        guard config.enabled else { return }
        let desktops = Displays.desktops()
        for screen in Displays.current() {
            let desktop = desktops[screen.id]?.current
            if let label = Resolver.label(for: screen.id, desktop: desktop, in: config, connected: Displays.connectedIDs) {
                flasher.flash(label, title: Displays.title(for: screen, desktop: desktop), on: screen, style: config.style)
            }
        }
    }

    private func flashUnderMouse(force: Bool) {
        guard let screen = Displays.underMouse() else { return }
        lastScreenID = screen.id
        flash(screen, force: force)
    }

    private func flash(_ screen: Screen, force: Bool = false) {
        guard config.enabled || force else { return }
        let desktop = Displays.desktops()[screen.id]?.current
        guard let label = Resolver.label(
            for: screen.id, desktop: desktop, in: config, connected: Displays.connectedIDs)
        else { return }
        flasher.flash(
            label, title: Displays.title(for: screen, desktop: desktop), on: screen, style: config.style)
    }

    private func reload() {
        do {
            config = try ConfigStore.load()
            log("config loaded")
        } catch {
            log("\(error)")
        }
    }

    private func writePID() {
        try? FileManager.default.createDirectory(at: ConfigStore.directory, withIntermediateDirectories: true)
        try? "\(getpid())\n".write(to: ConfigStore.pidURL, atomically: true, encoding: .utf8)
    }

    private func log(_ message: String) {
        FileHandle.standardError.write(Data("screentag: \(message)\n".utf8))
    }

    /// PID of the running daemon, if any.
    nonisolated static func runningPID() -> Int32? {
        guard let text = try? String(contentsOf: ConfigStore.pidURL, encoding: .utf8),
              let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 0, kill(pid, 0) == 0
        else { return nil }
        return pid
    }
}
