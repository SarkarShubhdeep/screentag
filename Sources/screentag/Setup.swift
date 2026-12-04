import AppKit
import ScreentagCore

/// `screentag setup`: a guided walk through labelling the desk you're at.
@MainActor
enum Setup {
    struct Cancelled: Error, CustomStringConvertible {
        var description: String { "Setup stopped. Anything already confirmed is saved." }
    }

    static func run() throws {
        guard Term.interactive else {
            throw CLIError("""
                `screentag setup` asks questions, so it needs an interactive terminal.
                In scripts use `screentag profile new` and `screentag set` instead.
                """)
        }
        NSApplication.shared.setActivationPolicy(.accessory)

        var config = try ConfigStore.load()
        let screens = Displays.current()
        let connected = Set(screens.map(\.id))
        let desktops = Displays.desktops()
        let flasher = CLI.flasher

        print(Term.bold("screentag setup"))
        print(Term.dim("Press Enter to keep what's in [brackets], type - to clear it, Ctrl-C to stop."))

        // 1. Screens
        Term.heading("1. Your screens")
        for s in screens {
            flasher.hold("\(s.number)", title: s.name, on: s, style: config.style)
            print("  \(Term.bold("\(s.number)"))  \(s.name)")
        }
        pump()
        print(Term.dim("  Each screen now shows its number. They're counted left to right."))

        // 2. Which desk
        Term.heading("2. This desk")
        let exact = config.profiles.keys.sorted().first {
            Set(config.profiles[$0]!.displays.keys) == connected
        }
        let name: String
        if let exact {
            print("  These screens are already set up as \(Term.bold(exact)). Let's update it.")
            name = exact
        } else {
            if !config.profiles.isEmpty {
                print(Term.dim("  You have profiles for other desks: \(config.profiles.keys.sorted().joined(separator: ", "))."))
            }
            name = try askProfileName(config: config, screenCount: screens.count)
        }
        var profile = config.profiles[name] ?? Profile()
        if let pinned = config.pinnedProfile, pinned != name {
            print("  screentag is set to always use \(Term.bold(pinned)).")
            if try confirm("  Switch back to picking the desk by its screens, so this one is used here?", default: true) {
                config.pinnedProfile = nil
            }
        }

        // 3. Screen labels
        Term.heading("3. Screen labels")
        for s in screens {
            var entry = profile.displays[s.id] ?? DisplayEntry(name: s.name)
            let answer = try ask("  Screen \(s.number) \(Term.dim("(\(s.name))"))", current: entry.label)
            entry.label = answer
            profile.displays[s.id] = entry
        }

        // 4. Desktop labels
        let multi = screens.filter { (desktops[$0.id]?.count ?? 0) > 1 }
        if Spaces.available, !multi.isEmpty {
            Term.heading("4. Desktop labels (optional)")
            print(Term.dim("  Desktops are counted left to right as in Mission Control. A desktop without"))
            print(Term.dim("  its own label shows the screen's label."))
            let hasSome = multi.contains { !(profile.displays[$0.id]?.desktops.isEmpty ?? true) }
            if try confirm("  Label single desktops?", default: hasSome) {
                for s in multi {
                    let info = desktops[s.id]!
                    var entry = profile.displays[s.id]!
                    for d in 1...info.count {
                        let showing = info.current == d ? Term.dim(" (showing now)") : ""
                        let answer = try ask("  Screen \(s.number), desktop \(d)\(showing)", current: entry.desktops[String(d)])
                        entry.desktops[String(d)] = answer
                    }
                    profile.displays[s.id] = entry
                }
            }
        }

        config.profiles[name] = profile
        try ConfigStore.save(config)
        CLI.notifyDaemon()
        flasher.clearHeld()
        print(Term.green("\n  ✓ Saved labels for \(name)."))

        // 5. Window layout
        Term.heading("5. Window layout (optional)")
        print(Term.dim("  screentag can remember where your windows are at this desk and put them back"))
        print(Term.dim("  when you come back to it. Arrange your windows first if they aren't in place."))
        let existing = profile.windows.count
        let question = existing > 0
            ? "  Replace the saved layout (\(existing) windows) with where windows are now?"
            : "  Save where your windows are now?"
        if try confirm(question, default: existing == 0) {
            do {
                print("")
                try CLI.layoutSave()
            } catch {
                print(Term.yellow("  \(error)"))
                print(Term.dim("  You can do this later with `screentag layout save`."))
            }
        }

        // 6. Background service
        Term.heading("6. Run in the background")
        if let pid = Daemon.runningPID() {
            print(Term.green("  ✓ screentag is running") + Term.dim(" (pid \(pid))."))
        } else if let brew = brewPath(), installedByBrew {
            if try confirm("  Start screentag now and at every login? (brew services start screentag)", default: true) {
                let ok = runCommand(brew, ["services", "start", "screentag"])
                print(ok ? Term.green("  ✓ Started.") : Term.yellow("  Couldn't start it. Try `brew services start screentag`."))
            }
        } else {
            print("  Start it with \(Term.cmd("screentag run")) (keep that terminal open),")
            print("  or install with Homebrew and use \(Term.cmd("brew services start screentag")).")
        }

        print("\n" + Term.bold("All set.") + " Move your mouse to another screen to see its label.")
        print(Term.dim("Run `screentag setup` again any time, or `screentag` to see what's going on."))

        // A last preview of the labels on every screen.
        let finalDesktops = Displays.desktops()
        var shown = false
        for s in screens {
            let desktop = finalDesktops[s.id]?.current
            if let label = profile.displays[s.id]?.label(forDesktop: desktop) {
                flasher.flash(label, title: Displays.title(for: s, desktop: desktop), on: s, style: config.style)
                shown = true
            }
        }
        if shown { CLI.runBriefly(Flasher.totalTime(config.style)) }
    }

    // MARK: Questions

    static func askProfileName(config: Config, screenCount: Int) throws -> String {
        var suggestion = screenCount == 1 ? "laptop" : (config.profiles.isEmpty ? "desk" : "desk\(config.profiles.count + 1)")
        var n = config.profiles.count + 1
        while config.profiles[suggestion] != nil {
            n += 1
            suggestion = "desk\(n)"
        }
        while true {
            guard let answer = Term.ask("  Name this desk (e.g. office, home)", default: suggestion) else { throw Cancelled() }
            let name = answer.trimmingCharacters(in: .whitespaces)
            if name.isEmpty || name == "-" { print("  Please give it a name."); continue }
            if config.profiles[name] != nil {
                if try confirm("  \(name) is already used for other screens. Replace it?", default: false) { return name }
                continue
            }
            return name
        }
    }

    /// Asks for a label. Enter keeps `current`, "-" clears it. Returns nil for "no label".
    static func ask(_ question: String, current: String?) throws -> String? {
        guard let answer = Term.ask(question, default: current ?? "") else { throw Cancelled() }
        if answer == "-" || answer.isEmpty { return nil }
        return answer
    }

    static func confirm(_ question: String, default yes: Bool) throws -> Bool {
        guard let answer = Term.confirm(question, default: yes) else { throw Cancelled() }
        return answer
    }

    // MARK: Helpers

    /// Lets the window server draw the held cards before we block waiting for input.
    static func pump() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    }

    static var installedByBrew: Bool {
        (Bundle.main.executablePath.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } ?? "")
            .contains("/Cellar/screentag/")
    }

    static func brewPath() -> String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func runCommand(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        } catch {
            return false
        }
    }
}
