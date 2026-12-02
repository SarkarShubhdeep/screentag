# screentag

Know which screen and desktop you're on. When your mouse moves to another screen, or you switch desktops (Spaces), screentag briefly flashes that screen's or desktop's label in a small terminal-style card, such as `❯ work 1`.

- No permissions needed: no Accessibility and no Screen Recording.
- Profiles for each setup. The profile whose screens are plugged in is picked automatically, so the office monitors show `work 1` / `work 2` / `home` and the laptop alone shows `base`.
- Everything is done from the terminal, and settings are one JSON file.

## Install

```bash
brew install sarkarshubhdeep/tap/screentag
brew services start screentag
```

`brew services` keeps it running in the background and starts it at login. Requires macOS 14 or later.

## Set up

```bash
screentag list                                   # numbered screens, left to right
screentag identify                               # flash each screen's number on it
screentag profile new office "work 1" "work 2" home
```

Labels go to screens 1, 2, 3… in order. Change one later with `screentag set 2 "work 2"`.

At home or on the laptop alone, make another profile:

```bash
screentag profile new laptop base
```

screentag uses the profile whose screens are exactly the connected ones. If none matches exactly, it uses the profile sharing the most screens.

## Desktop labels

Give single desktops on a screen their own label. Desktops are counted left to right, like in Mission Control:

```bash
screentag set 1 --desktop 1 "code"
screentag set 1 --desktop 2 "email"
screentag set 1 --desktop current "music"   # the desktop showing now
screentag unset 1 --desktop 2
```

A desktop without its own label shows the screen's label. `screentag list` shows every desktop and which one is showing.

Labels follow a desktop's position, so turn off System Settings → Desktop & Dock → "Automatically rearrange Spaces based on most recent use". If you drag desktops into a new order in Mission Control, the labels stay with the positions.

macOS has no public API for reading the current desktop, so screentag reads it through private SkyLight functions (the ones yabai and Hammerspoon use). They only read, and need no permissions or SIP changes. If a macOS update removes them, `screentag status` says so and screen labels keep working.

## Commands

| Command | What it does |
|---|---|
| `list` | Screens, labels, the active profile and which screen the mouse is on |
| `identify` | Flash each screen's number and name |
| `set <screen> <label>` / `unset <screen>` | Label a screen in the active profile. `<screen>` is a number, a name or an ID prefix |
| `set <screen> --desktop N <label>` / `unset <screen> --desktop N` | Label one desktop of a screen. `N` is a number or `current` |
| `profile new <name> [labels…]` | Save the connected screens as a profile |
| `profile list` / `profile rm <name>` | Show or delete profiles |
| `profile use <name>` / `profile use auto` | Always use one profile, or go back to automatic |
| `style` | Show or change the look (below) |
| `on` / `off` | Pause flashing without stopping the daemon |
| `flash` | Flash the current screen's label now |
| `status` | Daemon running? Which profile? Where's the config? |
| `edit` | Open the config in `$EDITOR` |
| `run` | Run the daemon in the foreground (what `brew services` runs) |

### Style

```bash
screentag style --duration 1.5 --size 56 --position top --font "JetBrains Mono"
screentag style --space-change off   # only flash when moving between screens
screentag style --prompt off         # hide the ❯
```

Each change flashes a preview.

## Config

`~/.config/screentag/config.json` (or `$XDG_CONFIG_HOME/screentag/config.json`). The CLI edits it and tells the daemon to reload, so changes apply right away. Screens are identified by their display UUID, so labels survive unplugging and reboots.

## Notes

- For one Space per screen, turn on System Settings → Desktop & Dock → "Displays have separate Spaces". Also turn off "Automatically rearrange Spaces based on most recent use".
- Logs: `$(brew --prefix)/var/log/screentag.log`.

## Develop

```bash
swift build
.build/debug/screentag run      # foreground daemon
```

Tests use Swift Testing (`swift test`), which needs full Xcode. Command Line Tools alone can't run them.

## Releasing

1. Tag and push: `git tag v0.1.0 && git push origin v0.1.0`
2. Get the tarball checksum:
   `curl -sL https://github.com/SarkarShubhdeep/screentag/archive/refs/tags/v0.1.0.tar.gz | shasum -a 256`
3. Bump `version` in `Sources/screentag/main.swift` before tagging. Put `url` and `sha256` into `packaging/homebrew/screentag.rb` and copy it to `Formula/screentag.rb` in the `SarkarShubhdeep/homebrew-tap` repo.
