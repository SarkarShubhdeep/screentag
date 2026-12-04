import Foundation

let version = "0.3.0"

enum Help {
    static var overview: String {
        let b = Term.bold
        return """
        \(b("screentag \(version)")): know which screen and desktop you're on.

        \(b("GET STARTED"))
          screentag setup                    Guided setup: label screens and desktops, save a layout
          screentag                          What's going on right now

        \(b("LABELS"))
          list                               Screens, desktops and their labels
          identify                           Flash each screen's number on it
          set <screen> [--desktop N] <label> Label a screen, or one desktop of it
          unset <screen> [--desktop N]       Remove a label

        \(b("PROFILES")) (one per desk; picked by which screens are plugged in)
          profile new <name> [labels…]       Save the connected screens as a profile
          profile list | use <name>|auto | rm <name>

        \(b("LAYOUTS")) (put windows back in place when you switch desks)
          layout save | show | restore | match <n> <text> | rm <n> | auto on|off

        \(b("EVERYDAY"))
          flash | on | off | status | style | edit

        Details and examples: \(Term.cmd("screentag help <command>")), e.g. \(Term.cmd("screentag help layout")).
        """
    }

    static let topics: [String: String] = [
        "setup": """
        screentag setup   (also: screentag guide)

        Walks you through setting up the desk you're at:
          1. Shows a big number on each screen so you know which is which.
          2. Asks for a label for each screen (Enter keeps the current one).
          3. Optionally asks for labels for single desktops.
          4. Optionally saves where your windows are, so they can be put back later.
          5. Offers to start screentag in the background.

        Run it again any time to change things. At a new desk it creates a new profile.
        """,
        "set": """
        screentag set <screen> <label>
        screentag set <screen> --desktop <N|current> <label>
        screentag unset <screen> [--desktop N]

        <screen> is the number from `screentag list` (screens are counted left to right),
        a screen's name, or the first characters of its ID.
        Desktops are counted left to right as in Mission Control; `current` means the one
        showing now. A desktop without its own label shows the screen's label.

        Examples:
          screentag set 1 "work 1"
          screentag set 2 --desktop 3 "email"
          screentag set 2 -d current "music"
          screentag unset 2 --desktop 3
        """,
        "profile": """
        screentag profile new <name> [labels…]
        screentag profile list
        screentag profile use <name>      always use this profile
        screentag profile use auto        pick by which screens are plugged in (default)
        screentag profile rm <name>

        A profile is one desk: its screens, their labels, desktop labels and window layout.
        screentag uses the profile whose screens are exactly the ones plugged in, or else the
        one sharing the most screens.

        Example (labels go to screens 1, 2, 3 left to right):
          screentag profile new office "work 1" home "work 2"
        """,
        "layout": """
        screentag layout save              remember where every window is, for this desk
        screentag layout show              list the saved windows, numbered
        screentag layout restore [--dry-run]
                                           move windows back to where they were saved
        screentag layout match <n> <text>  window n must have <text> in its title
        screentag layout match <n> --any   window n can be any window of its app
        screentag layout rm <n> | clear    forget one window, or all of them
        screentag layout auto on|off       restore automatically when you switch desks (default on)

        Windows are matched by app, and by title text when you set one. Code editors
        (VS Code, Cursor, Zed…) get the project name as their title text automatically, so
        the "timehuddle" VS Code window goes to its screen and the "huddle" one to another.
        Browser titles change too often to match on; their windows are handed out in order,
        preferring the ones already on the right screen. Use `layout match` to pin one.

        Needs Accessibility permission (macOS asks the first time). Windows are moved between
        screens and resized; macOS doesn't allow moving them to another desktop, and it only
        reports windows on the desktops showing now. Full-screen and minimised windows are
        left alone.
        """,
        "style": """
        screentag style                    show the current look
        screentag style [--duration S] [--fade S] [--font NAME] [--size N]
                        [--position center|top|bottom] [--space-change on|off] [--prompt on|off]

        Each change flashes a preview. --space-change off flashes only when you move to
        another screen, not when you switch desktops.

        Example:
          screentag style --size 56 --position top --font "JetBrains Mono"
        """,
        "list": """
        screentag list

        Shows connected screens (numbered left to right), their labels, the desktops on each
        screen and the active profile. `screentag identify` flashes each screen's number on it.
        """,
        "run": """
        screentag run

        Runs screentag in the foreground. Normally `brew services start screentag` does this
        for you in the background and at every login. Stop it with `brew services stop screentag`;
        pause flashing without stopping it with `screentag off`.
        """,
    ]

    static let aliases: [String: String] = [
        "guide": "setup", "unset": "set", "profiles": "profile", "layouts": "layout",
        "identify": "list", "ls": "list", "status": "run", "on": "run", "off": "run",
        "desktop": "set", "desktops": "set",
    ]

    static func topic(_ name: String) -> String? {
        topics[aliases[name] ?? name]
    }
}
