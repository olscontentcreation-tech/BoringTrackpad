import AppKit
import SwiftUI

final class HUDModel: ObservableObject {
    @Published var symbol = "speaker.wave.2.fill"
    /// Nil shows `caption` instead of a level bar.
    @Published var level: Double?
    @Published var caption = ""
}

private struct HUDView: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: model.symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 26)
            if let level = model.level {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.15))
                        Capsule().fill(Color.primary).frame(width: proxy.size.width * level)
                    }
                }
                .frame(height: 6)
                .animation(.easeOut(duration: 0.08), value: level)
                Text("\(Int((level * 100).rounded()))")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .frame(width: 30, alignment: .trailing)
            } else {
                Text(model.caption).font(.system(size: 14, weight: .medium))
                Spacer()
            }
        }
        .padding(.horizontal, 18)
        .frame(width: 300, height: 52)
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

/// A floating, click-through level indicator near the bottom of the screen.
final class HUDController {
    private let model = HUDModel()
    private var hideWork: DispatchWorkItem?

    private lazy var panel: NSPanel = {
        let size = NSSize(width: 300, height: 52)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        // A layer corner radius doesn't clip behind-window blur; a mask image does,
        // and the window shadow then follows the pill shape too.
        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = Self.pillMask(height: size.height)

        let host = NSHostingView(rootView: HUDView(model: model))
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)

        let container = NSView(frame: blur.bounds)
        container.addSubview(blur)
        panel.contentView = container
        return panel
    }()

    func show(_ action: EdgeAction, level: Double, muted: Bool = false) {
        model.level = muted ? 0 : level
        model.symbol = action == .volume ? Self.volumeSymbol(level, muted: muted) : Self.brightnessSymbol(level)
        present()
    }

    func show(symbol: String, caption: String, hold: TimeInterval = 1.2) {
        model.level = nil
        model.symbol = symbol
        model.caption = caption
        present(hold: hold)
    }

    private func present(hold: TimeInterval = 1.2) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2, y: visible.minY + 90))
        }
        hideWork?.cancel()
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                self?.panel.animator().alphaValue = 0
            }, completionHandler: {
                if self?.panel.alphaValue == 0 { self?.panel.orderOut(nil) }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + hold, execute: work)
    }

    /// A stretchable capsule: the caps stay round, the middle stretches.
    private static func pillMask(height: CGFloat) -> NSImage {
        let radius = height / 2
        let image = NSImage(size: NSSize(width: height + 1, height: height), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    private static func volumeSymbol(_ level: Double, muted: Bool) -> String {
        if muted || level == 0 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private static func brightnessSymbol(_ level: Double) -> String {
        level < 0.5 ? "sun.min.fill" : "sun.max.fill"
    }
}
