import Foundation

/// A window's position as fractions of its screen (0…1), measured from the screen's top-left corner.
/// Fractions rather than pixels, so a layout still fits on a monitor with another resolution.
public struct RelFrame: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    /// Plain-language description, e.g. "left half" or "x 10% y 5%, 60×80%".
    public var description: String {
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.05 }
        let tall = h > 0.85
        let wide = w > 0.9
        if near(x, 0), wide, tall { return "full screen" }
        if near(x, 0), near(w, 0.5), tall { return "left half" }
        if near(x, 0.5), near(w, 0.5), tall { return "right half" }
        if near(x, 0), near(w, 1 / 3), tall { return "left third" }
        if near(x, 1 / 3), near(w, 1 / 3), tall { return "middle third" }
        if near(x, 2 / 3), near(w, 1 / 3), tall { return "right third" }
        if near(x, 0), near(w, 2 / 3), tall { return "left two thirds" }
        if near(x, 1 / 3), near(w, 2 / 3), tall { return "right two thirds" }
        if wide, near(h, 0.5), y < 0.25 { return "top half" }
        if wide, near(h, 0.5), y >= 0.25 { return "bottom half" }
        func pct(_ v: Double) -> Int { Int((v * 100).rounded()) }
        return "x \(pct(x))% y \(pct(y))%, \(pct(w))×\(pct(h))%"
    }
}

/// Where one window goes at a desk.
public struct WindowRule: Codable, Equatable, Sendable {
    /// The app's bundle ID, e.g. com.microsoft.VSCode.
    public var app: String
    public var appName: String
    /// The window's title must contain this (case ignored). Nil means any window of the app.
    public var match: String?
    /// Display UUID of the screen the window goes to.
    public var screen: String
    public var frame: RelFrame
    /// The window's title when the layout was saved, for reference.
    public var savedTitle: String?

    public init(
        app: String, appName: String, match: String?, screen: String, frame: RelFrame, savedTitle: String?
    ) {
        self.app = app
        self.appName = appName
        self.match = match
        self.screen = screen
        self.frame = frame
        self.savedTitle = savedTitle
    }
}

/// A window that is open right now.
public struct OpenWindow: Equatable, Sendable {
    public var app: String
    public var title: String
    /// Display UUID of the screen it's on now.
    public var screen: String?

    public init(app: String, title: String, screen: String?) {
        self.app = app
        self.title = title
        self.screen = screen
    }
}

public enum LayoutPlanner {
    /// Code editors that put the project name in the window title.
    /// Value: true when the project is the last " — " part of the title (VS Code style), false when first (Zed).
    static let editors: [String: Bool] = [
        "com.microsoft.VSCode": true,
        "com.microsoft.VSCodeInsiders": true,
        "com.vscodium": true,
        "com.todesktop.230313mzl4w4u92": true, // Cursor
        "com.exafunction.windsurf": true,
        "dev.zed.Zed": false,
        "dev.zed.Zed-Preview": false,
    ]

    /// The title text that should identify a window next time, or nil to match any window of the app.
    /// Only editors get one by default: their titles carry the project name, which stays put.
    /// Browser and terminal titles change all the time, so matching on them would break.
    public static func defaultMatch(app: String, title: String) -> String? {
        guard let projectIsLast = editors[app] else { return nil }
        let parts = title.components(separatedBy: " — ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let part = projectIsLast ? parts.last : parts.first else { return nil }
        // VS Code adds markers like "[Extension Development Host]" or "(Workspace)".
        let cleaned = part
            .replacingOccurrences(of: #"\s*[\[(][^\])]*[\])]\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Pairs rules with open windows. Returns, for each rule, the index of the window it moves (or nil).
    ///
    /// Each window is used once. Rules with a title match go first (longest match first, so a more
    /// specific rule wins), then rules for "any window of the app". Among candidates, a window already
    /// on the rule's screen is preferred, so fewer windows jump between screens.
    public static func plan(_ rules: [WindowRule], windows: [OpenWindow]) -> [Int?] {
        var result = [Int?](repeating: nil, count: rules.count)
        var used = Set<Int>()

        func specificity(_ r: Int) -> Int {
            guard let m = rules[r].match, !m.isBlank else { return -1 }
            return m.count
        }
        // Most specific rules first. Within a group, first keep windows already on the right
        // screen, then hand out the rest.
        let groups = Dictionary(grouping: rules.indices, by: specificity)
        for key in groups.keys.sorted(by: >) {
            let group = groups[key]!.sorted()
            for sameScreenOnly in [true, false] {
                for r in group where result[r] == nil {
                    let rule = rules[r]
                    let pick = windows.indices.first { i in
                        guard !used.contains(i), windows[i].app == rule.app else { return false }
                        if sameScreenOnly, windows[i].screen != rule.screen { return false }
                        guard let match = rule.match, !match.isBlank else { return true }
                        return windows[i].title.localizedCaseInsensitiveContains(match)
                    }
                    if let pick {
                        result[r] = pick
                        used.insert(pick)
                    }
                }
            }
        }
        return result
    }
}
