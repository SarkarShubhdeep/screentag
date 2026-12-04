import AppKit
import ScreentagCore
import SwiftUI

/// The terminal-style card that fades in on a screen.
struct FlashView: View {
    let label: String
    let title: String
    let style: Style

    private var font: Font {
        if NSFont(name: style.font, size: style.size) != nil {
            return .custom(style.font, size: style.size)
        }
        return .system(size: style.size, weight: .medium, design: .monospaced)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 7) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                    Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
                    Spacer()
                }
                .frame(height: 11)
                Text(title)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .padding(.horizontal, 60)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.06))

            HStack(spacing: style.size * 0.35) {
                if style.prompt {
                    Text("❯").foregroundStyle(Color(red: 0.35, green: 0.9, blue: 0.5))
                }
                Text(label).foregroundStyle(.white)
            }
            .font(font)
            .lineLimit(1)
            .padding(.horizontal, style.size * 0.7)
            .padding(.vertical, style.size * 0.5)
            .frame(minWidth: 260)
        }
        .background(Color(white: 0.07).opacity(0.94))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .fixedSize()
    }
}

/// Shows and hides flash cards, one per screen at a time.
@MainActor
final class Flasher {
    private var panels: [String: NSPanel] = [:]
    private var generation: [String: Int] = [:]

    /// Total seconds a flash takes with this style, fade in to fade out.
    static func totalTime(_ style: Style) -> Double {
        style.fade + style.duration + style.fade * 1.6
    }

    func flash(_ label: String, title: String, on target: Screen, style: Style) {
        panels[target.id]?.orderOut(nil)
        let gen = (generation[target.id] ?? 0) + 1
        generation[target.id] = gen

        let panel = makePanel(label, title: title, on: target, style: style)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panels[target.id] = panel

        animate(panel, id: target.id, gen: gen, style: style)
    }

    /// Shows a card that stays until `clearHeld()`, e.g. screen numbers during `screentag setup`.
    func hold(_ label: String, title: String, on target: Screen, style: Style) {
        panels[target.id]?.orderOut(nil)
        generation[target.id] = (generation[target.id] ?? 0) + 1
        let panel = makePanel(label, title: title, on: target, style: style)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panels[target.id] = panel
    }

    func clearHeld() {
        for (id, panel) in panels {
            panel.orderOut(nil)
            generation[id] = (generation[id] ?? 0) + 1
        }
        panels.removeAll()
    }

    private func makePanel(_ label: String, title: String, on target: Screen, style: Style) -> NSPanel {
        let host = NSHostingView(rootView: FlashView(label: label, title: title, style: style))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)

        let panel = NSPanel(
            contentRect: NSRect(origin: origin(for: size, on: target.screen, style: style), size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = host
        return panel
    }

    private func animate(_ panel: NSPanel, id: String, gen: Int, style: Style) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = style.fade
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(style.fade + style.duration))
            guard let self, self.generation[id] == gen else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = style.fade * 1.6
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            } completionHandler: {
                Task { @MainActor in
                    guard self.generation[id] == gen else { return }
                    panel.orderOut(nil)
                    self.panels[id] = nil
                }
            }
        }
    }

    private func origin(for size: NSSize, on screen: NSScreen, style: Style) -> NSPoint {
        let area = screen.visibleFrame
        let x = area.midX - size.width / 2
        switch style.position {
        case .center: return NSPoint(x: x, y: area.midY - size.height / 2)
        case .top: return NSPoint(x: x, y: area.maxY - size.height - area.height * 0.08)
        case .bottom: return NSPoint(x: x, y: area.minY + area.height * 0.08)
        }
    }
}
