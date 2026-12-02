import Foundation

/// Which desktop (Space) each screen is showing.
///
/// macOS has no public API for this, so it reads the window server's own list through
/// SkyLight (the functions yabai and Hammerspoon use). They only read, and need no permissions
/// or SIP changes. They're looked up at runtime, so if a macOS update removes them,
/// `available` is false and screentag falls back to screen labels.
enum Spaces {
    struct ScreenSpaces {
        /// Number of regular desktops on the screen (full-screen apps not counted).
        var count: Int
        /// The desktop showing now, counted from 1, or nil while a full-screen app is showing.
        var current: Int?
    }

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private struct API: @unchecked Sendable {
        let connection: MainConnection
        let copy: CopyManagedDisplaySpaces
    }

    private static let api: API? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let conn = dlsym(handle, "SLSMainConnectionID") ?? dlsym(handle, "CGSMainConnectionID"),
              let copy = dlsym(handle, "SLSCopyManagedDisplaySpaces") ?? dlsym(handle, "CGSCopyManagedDisplaySpaces")
        else { return nil }
        return API(
            connection: unsafeBitCast(conn, to: MainConnection.self),
            copy: unsafeBitCast(copy, to: CopyManagedDisplaySpaces.self))
    }()

    static var available: Bool { api != nil }

    /// Desktops for each screen, keyed by display UUID. When "Displays have separate Spaces"
    /// is off, macOS reports one shared list; it is returned under every screen ID given.
    static func snapshot(screenIDs: [String]) -> [String: ScreenSpaces] {
        guard let api, let raw = api.copy(api.connection())?.takeRetainedValue(),
              let displays = raw as? [[String: Any]]
        else { return [:] }

        var result: [String: ScreenSpaces] = [:]
        for display in displays {
            guard let id = display["Display Identifier"] as? String else { continue }
            let spaces = display["Spaces"] as? [[String: Any]] ?? []
            // type 0 is a regular desktop; full-screen apps are type 4.
            let desktops = spaces.filter { ($0["type"] as? Int) == 0 }.compactMap { spaceID($0) }
            let currentID = (display["Current Space"] as? [String: Any]).flatMap(spaceID)
            let current = currentID.flatMap { desktops.firstIndex(of: $0) }.map { $0 + 1 }
            let info = ScreenSpaces(count: desktops.count, current: current)

            if id == "Main" {
                for screenID in screenIDs where result[screenID] == nil { result[screenID] = info }
            } else {
                result[id.uppercased()] = info
            }
        }
        return result
    }

    private static func spaceID(_ space: [String: Any]) -> Int? {
        (space["ManagedSpaceID"] as? Int) ?? (space["id64"] as? Int)
    }
}
