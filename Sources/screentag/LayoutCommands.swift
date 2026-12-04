import AppKit
import ScreentagCore

extension CLI {
    static func layout(_ args: [String]) throws {
        let sub = args.first ?? "show"
        let rest = Array(args.dropFirst())
        switch sub {
        case "save": try layoutSave()
        case "show", "list", "ls": try layoutShow()
        case "restore", "apply":
            try layoutRestore(dryRun: rest.contains("--dry-run") || rest.contains("-n"))
        case "match":
            guard rest.count >= 2 else {
                throw CLIError("Usage: screentag layout match <n> <title text>   (or --any)")
            }
            let n = try windowNumber(rest[0])
            let text = rest.dropFirst().joined(separator: " ")
            let any = text == "--any" || text == "any"
            try editLayout { rules in
                try check(n, rules)
                rules[n - 1].match = any ? nil : text
            }
            print(any ? "Window \(n) now matches any window of its app."
                : "Window \(n) now matches windows with \"\(text)\" in the title.")
        case "rm", "remove":
            guard let first = rest.first else { throw CLIError("Usage: screentag layout rm <n>") }
            let n = try windowNumber(first)
            try editLayout { rules in
                try check(n, rules)
                rules.remove(at: n - 1)
            }
            print("Removed window \(n) from the layout.")
        case "clear":
            try editLayout { $0.removeAll() }
            print("Cleared the layout for this desk.")
        case "auto":
            guard let v = rest.first, ["on", "off"].contains(v) else {
                throw CLIError("Usage: screentag layout auto on|off")
            }
            try update { $0.autoRestoreLayout = (v == "on") }
            print(v == "on" ? "Layouts are restored automatically when you switch desks."
                : "Layouts are only restored with `screentag layout restore`.")
        default:
            throw CLIError("Unknown layout command '\(sub)'. See `screentag help layout`.")
        }
    }

    // MARK: Save / show / restore

    static func layoutSave() throws {
        try requireAccessibility()
        let rules = LayoutRunner.capture()
        guard !rules.isEmpty else {
            throw CLIError("Found no windows to save. Open your apps, then run this again.")
        }
        var previous = 0
        let name = try update { config in
            let name = try activeProfileForEditing(&config)
            previous = config.profiles[name]!.windows.count
            config.profiles[name]!.windows = rules
            return name
        }
        print("Saved \(rules.count) windows for \(Term.bold(name))"
            + (previous > 0 ? Term.dim(" (replacing \(previous))") : "") + ":\n")
        try layoutShow(header: false)
        printLayoutTips(rules)
    }

    static func printLayoutTips(_ rules: [WindowRule]) {
        let anyByApp = Dictionary(grouping: rules.filter { $0.match == nil }, by: \.appName).filter { $0.value.count > 1 }
        print("")
        if let (app, _) = anyByApp.first {
            print(Term.dim("\(app) windows are matched in order, preferring ones already on the right screen."))
            print(Term.dim("To pin one, give it title text: `screentag layout match <n> <text>`."))
        }
        print(Term.dim("Only windows on the desktops showing now are saved. Put them back with `screentag layout restore`."))
    }

    static func layoutShow(header: Bool = true) throws {
        let config = try ConfigStore.load()
        let screens = Displays.current()
        guard let active = Resolver.resolve(config, connected: Set(screens.map(\.id))),
              let profile = config.profiles[active.name]
        else {
            throw CLIError("This desk has no profile yet. Run `screentag setup`.")
        }
        if profile.windows.isEmpty {
            print("No layout saved for \(active.name). Save one with `screentag layout save`.")
            return
        }
        if header { print("Layout for \(Term.bold(active.name)):\n") }
        let rows = profile.windows.enumerated().map { i, rule -> [String] in
            [
                "\(i + 1)", rule.appName,
                rule.match.map { "\"\($0)\"" } ?? "any window",
                screenName(rule.screen, profile: profile, screens: screens),
                rule.frame.description,
            ]
        }
        printTable(header: ["#", "APP", "WINDOW", "SCREEN", "WHERE"], rows: rows)
    }

    static func layoutRestore(dryRun: Bool) throws {
        try requireAccessibility()
        let config = try ConfigStore.load()
        let screens = Displays.current()
        guard let active = Resolver.resolve(config, connected: Set(screens.map(\.id))),
              let profile = config.profiles[active.name]
        else {
            throw CLIError("This desk has no profile yet. Run `screentag setup`.")
        }
        guard !profile.windows.isEmpty else {
            throw CLIError("No layout saved for \(active.name). Save one with `screentag layout save`.")
        }

        let outcomes = LayoutRunner.restore(profile.windows, dryRun: dryRun)
        var counts: [LayoutRunner.Outcome.Kind: Int] = [:]
        for o in outcomes {
            counts[o.kind, default: 0] += 1
            let what = o.rule.appName + (o.rule.match.map { " \"\($0)\"" } ?? "")
            let screen = screenName(o.rule.screen, profile: profile, screens: screens)
            let line: String
            switch o.kind {
            case .moved: line = Term.green(dryRun ? "→ would move " : "✓ moved      ") + "\(what) → \(screen), \(o.rule.frame.description)"
            case .alreadyThere: line = Term.dim("· in place    \(what)")
            case .noWindow: line = Term.yellow("– not open    ") + what
            case .screenMissing: line = Term.yellow("– no screen   ") + "\(what) (its screen isn't connected)"
            case .refused: line = Term.yellow("✗ refused     ") + "\(what) (the app didn't allow the move)"
            }
            print(line)
        }
        var summary: [String] = []
        if let n = counts[.moved] { summary.append(dryRun ? "\(n) would move" : "\(n) moved") }
        if let n = counts[.alreadyThere] { summary.append("\(n) already in place") }
        if let n = counts[.noWindow] { summary.append("\(n) not open") }
        if let n = counts[.screenMissing] { summary.append("\(n) on a missing screen") }
        if let n = counts[.refused] { summary.append("\(n) refused") }
        print("\n" + summary.joined(separator: ", ") + ".")
    }

    // MARK: Helpers

    static func screenName(_ id: String, profile: Profile, screens: [Screen]) -> String {
        guard let s = screens.first(where: { $0.id == id }) else { return "(not connected)" }
        if let label = profile.displays[id]?.label, !label.isEmpty { return label }
        return "screen \(s.number)"
    }

    static func windowNumber(_ s: String) throws -> Int {
        guard let n = Int(s), n >= 1 else {
            throw CLIError("'\(s)' isn't a window number. See `screentag layout show`.")
        }
        return n
    }

    static func check(_ n: Int, _ rules: [WindowRule]) throws {
        guard n <= rules.count else {
            throw CLIError("There's no window \(n); the layout has \(rules.count). See `screentag layout show`.")
        }
    }

    static func editLayout(_ change: (inout [WindowRule]) throws -> Void) throws {
        try update { config in
            guard let active = Resolver.resolve(config, connected: Displays.connectedIDs) else {
                throw CLIError("This desk has no profile yet. Run `screentag setup`.")
            }
            try change(&config.profiles[active.name]!.windows)
        }
    }

    static func requireAccessibility() throws {
        if Windows.trusted(prompt: true) { return }
        let terminal: String = switch ProcessInfo.processInfo.environment["TERM_PROGRAM"] {
        case "Apple_Terminal": "Terminal"
        case "iTerm.app": "iTerm"
        case "vscode": "Visual Studio Code"
        case "ghostty": "Ghostty"
        case "WezTerm": "WezTerm"
        case let other?: other
        case nil: "your terminal app"
        }
        throw CLIError("""
            Moving windows needs Accessibility permission.
            macOS should have just asked. Turn on \(terminal) in
              System Settings → Privacy & Security → Accessibility
            then run this command again. (The background service asks for its own permission
            the first time it restores a layout.)
            """)
    }
}
