import AppKit
import ScreentagCore

/// Saves the current windows as layout rules and puts windows back where rules say.
@MainActor
enum LayoutRunner {
    /// Rules for every window open now, ordered by screen (left to right), then left to right on it.
    static func capture() -> [WindowRule] {
        let screens = Displays.current()
        let byID = Dictionary(uniqueKeysWithValues: screens.map { ($0.id, $0) })
        return Windows.all()
            .compactMap { w -> (Int, CGFloat, WindowRule)? in
                guard let id = w.screen, let screen = byID[id] else { return nil }
                let rule = WindowRule(
                    app: w.app, appName: w.appName,
                    match: LayoutPlanner.defaultMatch(app: w.app, title: w.title),
                    screen: id, frame: Windows.relative(w.frame, on: screen.screen),
                    savedTitle: w.title.isEmpty ? nil : w.title)
                return (screen.number, w.frame.minX, rule)
            }
            .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
            .map(\.2)
    }

    struct Outcome {
        enum Kind { case moved, alreadyThere, noWindow, screenMissing, refused }
        let rule: WindowRule
        let kind: Kind
        let windowTitle: String?
    }

    static func restore(_ rules: [WindowRule], dryRun: Bool = false) -> [Outcome] {
        let screens = Dictionary(uniqueKeysWithValues: Displays.current().map { ($0.id, $0) })
        let windows = Windows.all()
        let plan = LayoutPlanner.plan(rules, windows: windows.map(\.open))

        return rules.indices.map { r in
            let rule = rules[r]
            guard let screen = screens[rule.screen] else {
                return Outcome(rule: rule, kind: .screenMissing, windowTitle: nil)
            }
            guard let w = plan[r].map({ windows[$0] }) else {
                return Outcome(rule: rule, kind: .noWindow, windowTitle: nil)
            }
            let target = Windows.absolute(rule.frame, on: screen.screen)
            if close(w.frame, target) {
                return Outcome(rule: rule, kind: .alreadyThere, windowTitle: w.title)
            }
            if dryRun { return Outcome(rule: rule, kind: .moved, windowTitle: w.title) }
            let ok = Windows.move(w, to: target)
            return Outcome(rule: rule, kind: ok ? .moved : .refused, windowTitle: w.title)
        }
    }

    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 6 && abs(a.minY - b.minY) < 6
            && abs(a.width - b.width) < 6 && abs(a.height - b.height) < 6
    }
}
