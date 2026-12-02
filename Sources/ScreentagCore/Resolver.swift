/// Why a profile is active.
public enum ProfileReason: Equatable, Sendable {
    /// Chosen with `screentag profile use <name>`.
    case pinned
    /// Its screens are exactly the connected screens.
    case exactMatch
    /// It shares the most screens with the connected screens.
    case bestOverlap
}

public struct ActiveProfile: Equatable, Sendable {
    public var name: String
    public var reason: ProfileReason
}

public enum Resolver {
    /// Picks the profile to use for the connected screens.
    ///
    /// 1. A pinned profile always wins (if it still exists).
    /// 2. Otherwise the profile whose screens are exactly the connected ones.
    /// 3. Otherwise the profile sharing the most connected screens (ties go alphabetically).
    /// 4. Otherwise nothing.
    public static func resolve(_ config: Config, connected: Set<String>) -> ActiveProfile? {
        if let pinned = config.pinnedProfile, config.profiles[pinned] != nil {
            return ActiveProfile(name: pinned, reason: .pinned)
        }
        let names = config.profiles.keys.sorted()
        if let exact = names.first(where: { Set(config.profiles[$0]!.displays.keys) == connected }) {
            return ActiveProfile(name: exact, reason: .exactMatch)
        }
        var best: (name: String, overlap: Int)?
        for name in names {
            let overlap = Set(config.profiles[name]!.displays.keys).intersection(connected).count
            if overlap > 0, overlap > (best?.overlap ?? 0) {
                best = (name, overlap)
            }
        }
        return best.map { ActiveProfile(name: $0.name, reason: .bestOverlap) }
    }

    /// The label to flash for a screen (and the desktop showing on it), or nil if there is none.
    /// A desktop's own label wins; otherwise the screen's label is used.
    public static func label(
        for displayID: String, desktop: Int? = nil, in config: Config, connected: Set<String>
    ) -> String? {
        guard let active = resolve(config, connected: connected) else { return nil }
        return config.profiles[active.name]?.displays[displayID]?.label(forDesktop: desktop)
    }
}
