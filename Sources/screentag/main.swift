import AppKit
import ScreentagCore

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

@MainActor
enum CLI {
    /// Kept alive for the whole run so fade-outs can finish.
    static let flasher = Flasher()

    static func main(_ args: [String]) throws {
        guard let command = args.first else { try overview(); return }
        let rest = Array(args.dropFirst())

        // `screentag <command> --help` shows that command's help.
        if rest.contains("--help") || rest.contains("-h"), let text = Help.topic(command) {
            print(text)
            return
        }

        switch command {
        case "help", "-h", "--help":
            if let name = rest.first {
                guard let text = Help.topic(name) else {
                    throw CLIError("No help for '\(name)'. Run `screentag help` to see all commands.")
                }
                print(text)
            } else {
                print(Help.overview)
            }
        case "version", "-v", "--version": print(version)
        case "setup", "guide": try Setup.run()
        case "list", "ls": try list()
        case "identify", "id": try identify()
        case "set": try set(rest)
        case "unset": try unset(rest)
        case "profile", "profiles": try profile(rest)
        case "layout", "layouts": try layout(rest)
        case "style": try style(rest)
        case "on": try update { $0.enabled = true }; print("Flashing on.")
        case "off": try update { $0.enabled = false }; print("Flashing off. Turn it back on with `screentag on`.")
        case "flash": try flashNow()
        case "status": try status()
        case "edit": try edit()
        case "run":
            Daemon.shared = Daemon()
            Daemon.shared!.run()
        default:
            let known = ["setup", "list", "identify", "set", "unset", "profile", "layout", "style",
                         "flash", "status", "edit", "help", "on", "off", "run", "version"]
            let guess = known.min { distance(command, $0) < distance(command, $1) }
            let hint = guess.flatMap { distance(command, $0) <= 2 ? " Did you mean `screentag \($0)`?" : nil } ?? ""
            throw CLIError("Unknown command '\(command)'.\(hint) Run `screentag help` to see all commands.")
        }
    }

    /// Edit distance, for "did you mean" hints.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var prev = row[0]
            row[0] = i
            for j in 1...max(b.count, 1) where !b.isEmpty {
                let tmp = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = tmp
            }
        }
        return row[b.count]
    }

    /// What `screentag` with no arguments shows: the state of things and what to do next.
    static func overview() throws {
        let config = try ConfigStore.load()
        let screens = Displays.current()
        let active = Resolver.resolve(config, connected: Set(screens.map(\.id)))
        let profile = active.flatMap { config.profiles[$0.name] }
        let running = Daemon.runningPID() != nil

        var state = running ? Term.green("running") : Term.yellow("not running")
        if running, !config.enabled { state += ", " + Term.yellow("flashing off") }
        print("\(Term.bold("screentag \(version)"))  ·  \(state)")

        guard let active, let profile else {
            print("")
            if config.profiles.isEmpty {
                print("No labels yet. Set up this desk in a minute with \(Term.cmd("screentag setup")).")
            } else {
                print("This desk has no profile yet (you have \(config.profiles.count) for other desks).")
                print("Set it up with \(Term.cmd("screentag setup")).")
            }
            return
        }

        print("Desk: \(Term.bold(active.name))  \(Term.dim(describe(active).replacingOccurrences(of: active.name + " ", with: "")))")
        print("")
        let desktops = Displays.desktops()
        let mouse = Displays.underMouse()?.id
        for s in screens {
            let entry = profile.displays[s.id]
            let label = entry?.label ?? "-"
            var line = "  \(s.number)  \(label.padding(toLength: max(10, label.count), withPad: " ", startingAt: 0))  \(Term.dim(s.name))"
            if let d = desktops[s.id], let current = d.current, d.count > 1 || !(entry?.desktops.isEmpty ?? true) {
                line += Term.dim("  ·  desktop \(current) of \(d.count)")
                if let own = entry?.desktops[String(current)] { line += Term.dim(" (\(own))") }
            }
            if s.id == mouse { line += "  ← mouse" }
            print(line)
        }
        print("")
        if profile.windows.isEmpty {
            print("Layout: none saved. \(Term.dim("Save where your windows are with")) \(Term.cmd("screentag layout save")).")
        } else {
            let auto = config.autoRestoreLayout ? "restored automatically at this desk" : "auto-restore off"
            print("Layout: \(profile.windows.count) windows, \(auto).")
        }

        print("")
        if !running {
            print("Start it: \(Term.cmd("brew services start screentag"))  \(Term.dim("(or `screentag run`)"))")
        }
        print(Term.dim("Change labels: `screentag setup`  ·  all commands: `screentag help`"))
    }

    // MARK: Screens

    static func list() throws {
        let config = try ConfigStore.load()
        let screens = Displays.current()
        let connected = Set(screens.map(\.id))
        let active = Resolver.resolve(config, connected: connected)
        let profile = active.flatMap { config.profiles[$0.name] }
        let mouse = Displays.underMouse()?.id
        let desktops = Displays.desktops()

        let rows = screens.map { s -> [String] in
            let label = profile?.displays[s.id]?.label ?? "-"
            return ["\(s.number)", label, s.name, s.shortID, s.id == mouse ? "← mouse" : ""]
        }
        printTable(header: ["#", "LABEL", "SCREEN", "ID", ""], rows: rows)

        for s in screens {
            let info = desktops[s.id]
            let entry = profile?.displays[s.id]
            let labeled = (entry?.desktops.keys.compactMap { Int($0) } ?? []).max() ?? 0
            let count = max(info?.count ?? 0, labeled)
            guard count > 1 || labeled > 0 else { continue }
            print("\nScreen \(s.number) desktops:")
            var desktopRows: [[String]] = []
            for d in 1...count {
                var label = entry?.desktops[String(d)] ?? "-"
                if label == "-", let screenLabel = entry?.label { label = "(\(screenLabel))" }
                var note = info?.current == d ? "← showing" : ""
                if let info, d > info.count { note = "(no such desktop right now)" }
                desktopRows.append(["  \(d)", label, note])
            }
            printTable(header: nil, rows: desktopRows)
        }

        print("")
        print("Profile: \(describe(active))")
        if !Spaces.available { print("Desktop labels are unavailable on this macOS version; screen labels still work.") }
        if !config.enabled { print("Flashing is off. Turn it on with `screentag on`.") }
    }

    static func identify() throws {
        let style = try ConfigStore.load().style
        let desktops = Displays.desktops()
        for s in Displays.current() {
            let desktop = desktops[s.id]?.current
            let text = desktop.map { "\(s.number) · desktop \($0)" } ?? "\(s.number)"
            flasher.flash(text, title: "\(s.name)  ·  \(s.shortID)", on: s, style: style)
        }
        runBriefly(Flasher.totalTime(style))
    }

    /// Pulls `--desktop N` / `-d N` (or `current`) out of the arguments.
    static func takeDesktop(_ args: inout [String], usage: String) throws -> Int? {
        guard let i = args.firstIndex(where: { $0 == "--desktop" || $0 == "-d" }) else { return nil }
        guard i + 1 < args.count else { throw CLIError("--desktop needs a number, or `current`.") }
        let value = args[i + 1]
        args.removeSubrange(i...(i + 1))
        if value == "current" || value == "here" {
            guard Spaces.available else { throw CLIError("Can't read desktops on this macOS version.") }
            guard let first = args.first else { throw CLIError(usage) }
            let s = try findScreen(first)
            guard let current = Displays.desktops()[s.id]?.current else {
                throw CLIError("Screen \(s.number) is showing a full-screen app, not a desktop.")
            }
            return current
        }
        guard let n = Int(value), n >= 1 else { throw CLIError("'\(value)' isn't a desktop number.") }
        return n
    }

    static func set(_ args: [String]) throws {
        let usage = "Usage: screentag set <screen> [--desktop N|current] <label>"
        var args = args
        let desktop = try takeDesktop(&args, usage: usage)
        guard args.count >= 2 else { throw CLIError(usage) }
        let screen = try findScreen(args[0])
        let label = args.dropFirst().joined(separator: " ")
        let name = try update { config in
            let name = try activeProfileForEditing(&config)
            var entry = config.profiles[name]!.displays[screen.id] ?? DisplayEntry(name: screen.name)
            if let desktop {
                entry.desktops[String(desktop)] = label
            } else {
                entry.label = label
            }
            config.profiles[name]!.displays[screen.id] = entry
            return name
        }
        let target = desktop.map { "Screen \(screen.number), desktop \($0)" } ?? "Screen \(screen.number)"
        print("\(target) (\(screen.name)) → \"\(label)\" in profile '\(name)'.")
        if desktop != nil, !Spaces.available {
            print("Note: desktops can't be read on this macOS version, so the screen label will show instead.")
        }
    }

    static func unset(_ args: [String]) throws {
        let usage = "Usage: screentag unset <screen> [--desktop N|current]"
        var args = args
        let desktop = try takeDesktop(&args, usage: usage)
        guard args.count == 1 else { throw CLIError(usage) }
        let screen = try findScreen(args[0])
        let name = try update { config in
            let name = try activeProfileForEditing(&config)
            if let desktop {
                config.profiles[name]!.displays[screen.id]?.desktops[String(desktop)] = nil
            } else {
                config.profiles[name]!.displays[screen.id]?.label = nil
            }
            return name
        }
        let target = desktop.map { "screen \(screen.number), desktop \($0)" } ?? "screen \(screen.number)"
        print("Removed the label of \(target) in profile '\(name)'.")
    }

    // MARK: Profiles

    static func profile(_ args: [String]) throws {
        let sub = args.first ?? "list"
        let rest = Array(args.dropFirst())
        switch sub {
        case "list", "ls": try profileList()
        case "new", "add", "create":
            guard let name = rest.first else { throw CLIError("Usage: screentag profile new <name> [labels…]") }
            try profileNew(name, labels: Array(rest.dropFirst()))
        case "use", "pin":
            guard let name = rest.first else { throw CLIError("Usage: screentag profile use <name>|auto") }
            try update { config in
                if name == "auto" {
                    config.pinnedProfile = nil
                } else {
                    guard config.profiles[name] != nil else { throw CLIError("No profile named '\(name)'.") }
                    config.pinnedProfile = name
                }
            }
            print(name == "auto" ? "Profile picked automatically from connected screens." : "Always using '\(name)'.")
        case "rm", "remove", "delete":
            guard let name = rest.first else { throw CLIError("Usage: screentag profile rm <name>") }
            try update { config in
                guard config.profiles.removeValue(forKey: name) != nil else {
                    throw CLIError("No profile named '\(name)'.")
                }
                if config.pinnedProfile == name { config.pinnedProfile = nil }
            }
            print("Deleted profile '\(name)'.")
        default:
            throw CLIError("Unknown profile command '\(sub)'. Use new, list, use or rm.")
        }
    }

    static func profileNew(_ name: String, labels: [String]) throws {
        let screens = Displays.current()
        if labels.count > screens.count {
            throw CLIError("\(labels.count) labels given but only \(screens.count) screens are connected.")
        }
        try update { config in
            if config.profiles[name] != nil {
                throw CLIError("Profile '\(name)' already exists. Remove it first or use `screentag set`.")
            }
            var profile = Profile()
            for s in screens {
                let label = s.number <= labels.count ? labels[s.number - 1] : nil
                profile.displays[s.id] = DisplayEntry(name: s.name, label: label)
            }
            config.profiles[name] = profile
        }
        print("Created profile '\(name)' with \(screens.count) screen(s).")
        try list()
        if labels.isEmpty { print("\nLabel screens with `screentag set <#> <label>`.") }
    }

    static func profileList() throws {
        let config = try ConfigStore.load()
        if config.profiles.isEmpty {
            print("No profiles yet. Create one with `screentag profile new <name>`.")
            return
        }
        let active = Resolver.resolve(config, connected: Displays.connectedIDs)
        for name in config.profiles.keys.sorted() {
            let p = config.profiles[name]!
            var tags: [String] = []
            if active?.name == name { tags.append("active") }
            if config.pinnedProfile == name { tags.append("pinned") }
            let suffix = tags.isEmpty ? "" : "  (\(tags.joined(separator: ", ")))"
            print("\(name)\(suffix)")
            for (id, entry) in p.displays.sorted(by: { $0.value.name < $1.value.name }) {
                print("    \(entry.label ?? "-")  ·  \(entry.name)  ·  \(id.prefix(8))")
                for (d, label) in entry.desktops.sorted(by: { (Int($0.key) ?? 0) < (Int($1.key) ?? 0) }) {
                    print("        desktop \(d): \(label)")
                }
            }
        }
    }

    // MARK: Style

    static func style(_ args: [String]) throws {
        if args.isEmpty {
            let s = try ConfigStore.load().style
            print("""
            duration      \(s.duration)s
            fade          \(s.fade)s
            font          \(s.font)\(NSFont(name: s.font, size: 12) == nil ? " (not installed, using system mono)" : "")
            size          \(s.size)
            position      \(s.position.rawValue)
            space-change  \(s.flashOnSpaceChange ? "on" : "off")
            prompt        \(s.prompt ? "on" : "off")
            """)
            return
        }
        var i = 0
        func value() throws -> String {
            i += 1
            guard i < args.count else { throw CLIError("Missing value for \(args[i - 1]).") }
            return args[i]
        }
        func number() throws -> Double {
            let v = try value()
            guard let d = Double(v), d >= 0 else { throw CLIError("'\(v)' isn't a number.") }
            return d
        }
        func toggle() throws -> Bool {
            switch try value() {
            case "on", "true", "yes": return true
            case "off", "false", "no": return false
            case let v: throw CLIError("'\(v)' should be on or off.")
            }
        }
        var s = try ConfigStore.load().style
        while i < args.count {
            switch args[i] {
            case "--duration": s.duration = try number()
            case "--fade": s.fade = try number()
            case "--font": s.font = try value()
            case "--size": s.size = max(8, try number())
            case "--position":
                let v = try value()
                guard let p = Position(rawValue: v) else { throw CLIError("Position must be center, top or bottom.") }
                s.position = p
            case "--space-change": s.flashOnSpaceChange = try toggle()
            case "--prompt": s.prompt = try toggle()
            default: throw CLIError("Unknown option '\(args[i])'. Run `screentag help`.")
            }
            i += 1
        }
        try update { $0.style = s }
        try flashNow()
    }

    // MARK: Daemon

    static func status() throws {
        let config = try ConfigStore.load()
        if let pid = Daemon.runningPID() {
            print("Daemon: running (pid \(pid))")
        } else {
            print("Daemon: not running. Start it with `brew services start screentag` (or `screentag run`).")
        }
        print("Flashing: \(config.enabled ? "on" : "off")")
        print("Profile: \(describe(Resolver.resolve(config, connected: Displays.connectedIDs)))")
        if let active = Resolver.resolve(config, connected: Displays.connectedIDs),
           let windows = config.profiles[active.name]?.windows.count, windows > 0 {
            print("Layout: \(windows) windows" + (config.autoRestoreLayout ? ", restored when you arrive at this desk" : ", auto-restore off"))
        } else {
            print("Layout: none saved for this desk")
        }
        print("Window control: \(Windows.trusted(prompt: false) ? "allowed" : "not allowed yet (needed for layouts)")")
        print("Desktop labels: \(Spaces.available ? "available" : "unavailable on this macOS version")")
        print("Config: \(ConfigStore.configURL.path)")
    }

    static func flashNow() throws {
        if Daemon.runningPID() != nil {
            DistributedNotificationCenter.default().postNotificationName(
                .init(Signals.flash), object: nil, userInfo: nil, deliverImmediately: true)
            return
        }
        let config = try ConfigStore.load()
        guard let screen = Displays.underMouse() else { return }
        let desktop = Displays.desktops()[screen.id]?.current
        let label = Resolver.label(
            for: screen.id, desktop: desktop, in: config, connected: Displays.connectedIDs)
        guard let label else {
            print("Screen \(screen.number) has no label. Set one with `screentag set \(screen.number) <label>`.")
            return
        }
        flasher.flash(
            label, title: Displays.title(for: screen, desktop: desktop), on: screen, style: config.style)
        runBriefly(Flasher.totalTime(config.style))
    }

    static func edit() throws {
        if !FileManager.default.fileExists(atPath: ConfigStore.configURL.path) {
            try ConfigStore.save(Config())
        }
        let path = ConfigStore.configURL.path
        let editor = ProcessInfo.processInfo.environment["VISUAL"]
            ?? ProcessInfo.processInfo.environment["EDITOR"]
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        if let editor, !editor.isEmpty {
            p.arguments = ["-c", "\(editor) \"$1\"", "sh", path]
        } else {
            p.arguments = ["-c", "open -t \"$1\"", "sh", path]
        }
        try p.run()
        p.waitUntilExit()
        _ = try ConfigStore.load() // Report broken JSON right away.
        notifyDaemon()
    }

    // MARK: Helpers

    /// Loads, changes and saves the config, then tells the daemon to reload.
    @discardableResult
    static func update<T>(_ change: (inout Config) throws -> T) throws -> T {
        var config = try ConfigStore.load()
        let result = try change(&config)
        try ConfigStore.save(config)
        notifyDaemon()
        return result
    }

    static func notifyDaemon() {
        DistributedNotificationCenter.default().postNotificationName(
            .init(Signals.reload), object: nil, userInfo: nil, deliverImmediately: true)
    }

    /// The profile `set`/`unset` should change. Creates "default" when there are no profiles yet.
    static func activeProfileForEditing(_ config: inout Config) throws -> String {
        if let active = Resolver.resolve(config, connected: Displays.connectedIDs) { return active.name }
        if config.profiles.isEmpty {
            config.profiles["default"] = Profile()
            return "default"
        }
        throw CLIError("""
            No profile matches the connected screens. Create one for this setup:
              screentag profile new <name>
            """)
    }

    static func findScreen(_ query: String) throws -> Screen {
        guard let s = Displays.find(query) else {
            throw CLIError("No screen '\(query)'. Run `screentag list` to see screen numbers.")
        }
        return s
    }

    static func describe(_ active: ActiveProfile?) -> String {
        guard let active else { return "none (no profile matches these screens)" }
        switch active.reason {
        case .pinned: return "\(active.name) (pinned)"
        case .exactMatch: return "\(active.name) (matches connected screens)"
        case .bestOverlap: return "\(active.name) (closest match to connected screens)"
        }
    }

    static func printTable(header: [String]?, rows: [[String]]) {
        let all = (header.map { [$0] } ?? []) + rows
        guard let columns = all.first?.indices else { return }
        let widths = columns.map { col in all.map { $0[col].count }.max() ?? 0 }
        for row in all {
            let line = row.enumerated().map { i, cell in
                cell.padding(toLength: widths[i], withPad: " ", startingAt: 0)
            }.joined(separator: "   ")
            print(String(line.reversed().drop(while: { $0 == " " }).reversed()))
        }
    }

    /// Runs the app just long enough for a flash to play, then exits.
    static func runBriefly(_ seconds: Double) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.1) { exit(0) }
        app.run()
        exit(0)
    }
}

do {
    try MainActor.assumeIsolated {
        _ = NSApplication.shared
        try CLI.main(Array(CommandLine.arguments.dropFirst()))
    }
} catch {
    FileHandle.standardError.write(Data("screentag: \(error)\n".utf8))
    exit(1)
}
