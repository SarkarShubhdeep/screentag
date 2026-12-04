import AppKit
import ApplicationServices
import ScreentagCore

/// A window of another app, reached through the Accessibility API.
struct LiveWindow {
    let element: AXUIElement
    let app: String
    let appName: String
    let pid: pid_t
    let title: String
    /// Frame in Accessibility coordinates: origin at the top-left of the main screen, y going down.
    var frame: CGRect
    /// Screen ID of the screen holding the window's centre.
    var screen: String?

    var open: OpenWindow { OpenWindow(app: app, title: title, screen: screen) }
}

/// Reads and moves other apps' windows. Needs Accessibility permission.
@MainActor
enum Windows {
    /// Whether this process may control other apps' windows. With `prompt`, macOS shows its
    /// permission dialog (once) and adds the app to the Accessibility list.
    static func trusted(prompt: Bool) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Standard, visible windows on the desktops showing now. (macOS only reports windows on the
    /// current desktop of each screen; full-screen and minimised windows are skipped.)
    static func all() -> [LiveWindow] {
        let screens = Displays.current()
        let me = getpid()
        var result: [LiveWindow] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != me && !app.isHidden {
            guard let bundle = app.bundleIdentifier else { continue }
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, 0.5)
            guard let windows: [AXUIElement] = attribute(appElement, kAXWindowsAttribute) else { continue }
            for w in windows {
                guard attribute(w, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String),
                      attribute(w, kAXMinimizedAttribute) != true,
                      attribute(w, "AXFullScreen") != true,
                      let frame = frame(of: w), frame.width > 50, frame.height > 50
                else { continue }
                let title: String = attribute(w, kAXTitleAttribute) ?? ""
                result.append(LiveWindow(
                    element: w, app: bundle, appName: app.localizedName ?? bundle, pid: app.processIdentifier,
                    title: title, frame: frame, screen: screenID(for: frame, in: screens)))
            }
        }
        return result
    }

    /// Moves and resizes a window. Returns false if the app refused.
    @discardableResult
    static func move(_ window: LiveWindow, to target: CGRect) -> Bool {
        var origin = target.origin
        var size = target.size
        guard let position = AXValueCreate(.cgPoint, &origin), let sizeValue = AXValueCreate(.cgSize, &size)
        else { return false }
        // Position first so the window lands on the new screen, then size (which the new screen
        // may now allow), then position again because some apps shift the window while resizing.
        let a = AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, position)
        let b = AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, sizeValue)
        let c = AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, position)
        return a == .success && b == .success && c == .success
    }

    // MARK: Coordinates

    /// A screen's frame in Accessibility coordinates (top-left origin, y down).
    static func axFrame(of screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let f = screen.frame
        return CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
    }

    static func relative(_ frame: CGRect, on screen: NSScreen) -> RelFrame {
        let s = axFrame(of: screen)
        func round(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
        return RelFrame(
            x: round((frame.minX - s.minX) / s.width), y: round((frame.minY - s.minY) / s.height),
            w: round(frame.width / s.width), h: round(frame.height / s.height))
    }

    static func absolute(_ rel: RelFrame, on screen: NSScreen) -> CGRect {
        let s = axFrame(of: screen)
        return CGRect(
            x: (s.minX + rel.x * s.width).rounded(), y: (s.minY + rel.y * s.height).rounded(),
            width: (rel.w * s.width).rounded(), height: (rel.h * s.height).rounded())
    }

    private static func screenID(for frame: CGRect, in screens: [Screen]) -> String? {
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        if let s = screens.first(where: { axFrame(of: $0.screen).contains(centre) }) { return s.id }
        // Centre is off every screen: use the screen it overlaps most.
        return screens.max { a, b in
            axFrame(of: a.screen).intersection(frame).area < axFrame(of: b.screen).intersection(frame).area
        }?.id
    }

    // MARK: AX helpers

    private static func frame(of w: AXUIElement) -> CGRect? {
        guard let p: AXValue = attribute(w, kAXPositionAttribute),
              let s: AXValue = attribute(w, kAXSizeAttribute)
        else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p, .cgPoint, &point), AXValueGetValue(s, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
