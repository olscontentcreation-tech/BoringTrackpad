import SwiftUI

/// A live picture of the trackpad: the edge zones as configured, plus the
/// fingers currently on it, sized by pressure and coloured by gesture phase.
struct TrackpadView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var live: LiveModel
    var showsFingers = true

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.primary.opacity(0.04))

                zones(in: size)

                if showsFingers {
                    ForEach(live.fingers) { finger in
                        FingerDot(pressure: finger.pressure, threshold: settings.pressThreshold,
                                  needsPress: settings.requirePress, phase: live.phase)
                            .position(x: finger.x * size.width, y: (1 - finger.y) * size.height)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .animation(.easeOut(duration: 0.2), value: settings.edgeWidth)
            .animation(.easeOut(duration: 0.2), value: settings.swapSides)
            .animation(.easeOut(duration: 0.2), value: settings.bottomQuarterOnly)
        }
        .aspectRatio(1.6, contentMode: .fit)
    }

    @ViewBuilder
    private func zones(in size: CGSize) -> some View {
        let edge = size.width * settings.edgeWidth
        let strip = size.height * settings.edgeWidth
        let sideHeight = settings.bottomQuarterOnly ? size.height * 0.25 : size.height

        Zone(action: settings.leftAction, active: isSliding(settings.leftAction))
            .frame(width: edge, height: sideHeight)
            .offset(y: size.height - sideHeight)

        Zone(action: settings.rightAction, active: isSliding(settings.rightAction))
            .frame(width: edge, height: sideHeight)
            .offset(x: size.width - edge, y: size.height - sideHeight)

        if settings.mediaStrip {
            HStack(spacing: 18) {
                Image(systemName: "backward.fill")
                Image(systemName: "playpause.fill")
                Image(systemName: "forward.fill")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.purple)
            .frame(width: size.width - edge * 2, height: strip)
            .background(Color.purple.opacity(0.14))
            .offset(x: edge, y: size.height - strip)
        }

        ForEach(Corner.allCases) { corner in
            let action = settings.action(for: corner)
            if action.isActive {
                Image(systemName: action.kind.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.pink)
                    .frame(width: size.width * SlideEngine.cornerSize, height: size.height * SlideEngine.cornerSize)
                    .background(Color.pink.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .offset(x: corner.isLeft ? 0 : size.width * (1 - SlideEngine.cornerSize),
                            y: corner.isTop ? 0 : size.height * (1 - SlideEngine.cornerSize))
            }
        }
    }

    private func isSliding(_ action: EdgeAction) -> Bool {
        live.phase == .sliding(action)
    }
}

private struct Zone: View {
    let action: EdgeAction
    let active: Bool

    var body: some View {
        let color: Color = action == .volume ? .blue : .orange
        ZStack {
            LinearGradient(colors: [color.opacity(active ? 0.45 : 0.22), color.opacity(active ? 0.25 : 0.08)],
                           startPoint: .top, endPoint: .bottom)
            Image(systemName: action == .volume ? "speaker.wave.2.fill" : "sun.max.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
        }
        .animation(.easeOut(duration: 0.15), value: active)
    }
}

private struct FingerDot: View {
    let pressure: Double
    let threshold: Double
    let needsPress: Bool
    let phase: EnginePhase

    var body: some View {
        let fill = min(pressure / max(threshold, 0.01), 1)
        let color: Color = {
            switch phase {
            case .sliding: return .green
            case .armed: return .accentColor
            default: return .gray
            }
        }()
        ZStack {
            Circle()
                .fill(color.opacity(0.25))
                .frame(width: 44, height: 44)
            Circle()
                .fill(color)
                .frame(width: 18 + 10 * fill, height: 18 + 10 * fill)
                .shadow(color: color.opacity(0.6), radius: 8)
            if needsPress {
                Circle()
                    .trim(from: 0, to: fill)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 40, height: 40)
            }
        }
        .animation(.easeOut(duration: 0.08), value: fill)
    }
}

/// A horizontal bar showing live pressure against the firm-press threshold.
struct PressureMeter: View {
    let pressure: Double
    let threshold: Double

    var body: some View {
        let scale = max(threshold * 2, 0.5)
        let above = pressure >= threshold
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(LinearGradient(colors: above ? [.green, .mint] : [.gray.opacity(0.6), .gray],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(width * min(pressure / scale, 1), pressure > 0 ? 10 : 0))
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2, height: 18)
                    .offset(x: width * threshold / scale - 1)
            }
        }
        .frame(height: 10)
        .animation(.easeOut(duration: 0.08), value: pressure)
    }
}
