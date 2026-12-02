import AppKit

/// A connected screen, numbered left to right starting at 1.
struct Screen {
    let number: Int
    let id: String
    let name: String
    let screen: NSScreen

    var shortID: String { String(id.prefix(8)) }
}

@MainActor
enum Displays {
    static func current() -> [Screen] {
        NSScreen.screens
            .sorted { a, b in
                a.frame.minX != b.frame.minX ? a.frame.minX < b.frame.minX : a.frame.minY < b.frame.minY
            }
            .enumerated()
            .map { i, s in Screen(number: i + 1, id: id(of: s), name: s.localizedName, screen: s) }
    }

    static var connectedIDs: Set<String> { Set(current().map(\.id)) }

    /// The screen the mouse pointer is on.
    static func underMouse() -> Screen? {
        let point = NSEvent.mouseLocation
        let screens = current()
        return screens.first { NSMouseInRect(point, $0.screen.frame, false) }
            ?? screens.first { $0.screen == NSScreen.main }
    }

    /// A stable ID for a screen that survives unplugging and reboots.
    static func id(of screen: NSScreen) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else {
            return "unknown-\(screen.localizedName)"
        }
        let displayID = CGDirectDisplayID(number.uint32Value)
        if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
           let string = CFUUIDCreateString(nil, uuid) as String? {
            return string
        }
        return "display-\(displayID)"
    }

    /// Finds a screen by number ("2"), ID prefix ("37D8") or name ("DELL U2720Q").
    static func find(_ query: String) -> Screen? {
        let screens = current()
        if let n = Int(query) { return screens.first { $0.number == n } }
        let q = query.lowercased()
        if let byName = screens.first(where: { $0.name.lowercased() == q }) { return byName }
        if q.count >= 4 { return screens.first { $0.id.lowercased().hasPrefix(q) } }
        return nil
    }
}

extension Displays {
    /// Desktop info for every connected screen, keyed by screen ID.
    static func desktops() -> [String: Spaces.ScreenSpaces] {
        Spaces.snapshot(screenIDs: current().map(\.id))
    }

    /// Card title: the screen's name, plus the desktop number when known.
    static func title(for screen: Screen, desktop: Int?) -> String {
        desktop.map { "\(screen.name)  ·  desktop \($0)" } ?? screen.name
    }
}
