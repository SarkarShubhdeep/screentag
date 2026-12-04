import Foundation

/// Where the flash appears on a screen.
public enum Position: String, Codable, CaseIterable, Sendable {
    case center, top, bottom
}

/// How the flash looks and behaves.
public struct Style: Codable, Equatable, Sendable {
    /// Seconds the label stays fully visible.
    public var duration: Double = 1.2
    /// Seconds for the fade in (fade out takes a little longer).
    public var fade: Double = 0.25
    /// Font name. Falls back to the system monospaced font if it isn't installed.
    public var font: String = "Menlo"
    public var size: Double = 44
    public var position: Position = .center
    /// Also flash when you switch Spaces on the same screen.
    public var flashOnSpaceChange: Bool = true
    /// Show a `❯` prompt in front of the label.
    public var prompt: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Style()
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? d.duration
        fade = try c.decodeIfPresent(Double.self, forKey: .fade) ?? d.fade
        font = try c.decodeIfPresent(String.self, forKey: .font) ?? d.font
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? d.size
        position = try c.decodeIfPresent(Position.self, forKey: .position) ?? d.position
        flashOnSpaceChange = try c.decodeIfPresent(Bool.self, forKey: .flashOnSpaceChange) ?? d.flashOnSpaceChange
        prompt = try c.decodeIfPresent(Bool.self, forKey: .prompt) ?? d.prompt
    }
}

/// One screen inside a profile.
public struct DisplayEntry: Codable, Equatable, Sendable {
    /// The screen's name when it was added (for humans reading the config).
    public var name: String
    /// Shown on every desktop of this screen that has no label of its own.
    public var label: String?
    /// Labels for single desktops, keyed by desktop number ("1", "2", …) counted left to right.
    public var desktops: [String: String]

    public init(name: String, label: String? = nil, desktops: [String: String] = [:]) {
        self.name = name
        self.label = label
        self.desktops = desktops
    }

    private enum CodingKeys: String, CodingKey { case name, label, desktops }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        label = try c.decodeIfPresent(String.self, forKey: .label)
        desktops = try c.decodeIfPresent([String: String].self, forKey: .desktops) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(label, forKey: .label)
        if !desktops.isEmpty { try c.encode(desktops, forKey: .desktops) }
    }

    /// The label for a desktop: its own if set, otherwise the screen's.
    public func label(forDesktop desktop: Int?) -> String? {
        if let desktop, let own = desktops[String(desktop)], !own.isBlank { return own }
        if let label, !label.isBlank { return label }
        return nil
    }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespaces).isEmpty }
}

/// A set of screens and their labels, e.g. "office" or "home".
public struct Profile: Codable, Equatable, Sendable {
    /// Keyed by the display's stable UUID.
    public var displays: [String: DisplayEntry]
    /// Where windows go at this desk (saved with `screentag layout save`).
    public var windows: [WindowRule]

    public init(displays: [String: DisplayEntry] = [:], windows: [WindowRule] = []) {
        self.displays = displays
        self.windows = windows
    }

    private enum CodingKeys: String, CodingKey { case displays, windows }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displays = try c.decodeIfPresent([String: DisplayEntry].self, forKey: .displays) ?? [:]
        windows = try c.decodeIfPresent([WindowRule].self, forKey: .windows) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(displays, forKey: .displays)
        if !windows.isEmpty { try c.encode(windows, forKey: .windows) }
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    /// When set, this profile is always used. When nil, the profile is picked from the connected screens.
    public var pinnedProfile: String?
    public var style: Style = Style()
    public var profiles: [String: Profile] = [:]
    /// Put windows back where the layout says when the profile changes (you switch desks).
    public var autoRestoreLayout: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        pinnedProfile = try c.decodeIfPresent(String.self, forKey: .pinnedProfile)
        style = try c.decodeIfPresent(Style.self, forKey: .style) ?? Style()
        profiles = try c.decodeIfPresent([String: Profile].self, forKey: .profiles) ?? [:]
        autoRestoreLayout = try c.decodeIfPresent(Bool.self, forKey: .autoRestoreLayout) ?? true
    }
}

public enum ConfigStore {
    public static var directory: URL {
        let env = ProcessInfo.processInfo.environment
        if let xdg = env["XDG_CONFIG_HOME"], !xdg.isEmpty {
            return URL(fileURLWithPath: xdg).appendingPathComponent("screentag")
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/screentag")
    }

    public static var configURL: URL { directory.appendingPathComponent("config.json") }
    public static var pidURL: URL { directory.appendingPathComponent("daemon.pid") }

    public static func load(from url: URL = configURL) throws -> Config {
        guard FileManager.default.fileExists(atPath: url.path) else { return Config() }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return Config() }
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch {
            throw ConfigError.unreadable(url.path, String(describing: error))
        }
    }

    public static func save(_ config: Config, to url: URL = configURL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(config)
        data.append(0x0A)
        try data.write(to: url, options: .atomic)
    }
}

public enum ConfigError: Error, CustomStringConvertible {
    case unreadable(String, String)

    public var description: String {
        switch self {
        case let .unreadable(path, detail):
            return "Couldn't read \(path). Fix the JSON or delete the file.\n\(detail)"
        }
    }
}

/// Names of the distributed notifications the CLI uses to talk to the running daemon.
public enum Signals {
    public static let reload = "dev.screentag.reload"
    public static let flash = "dev.screentag.flash"
}
