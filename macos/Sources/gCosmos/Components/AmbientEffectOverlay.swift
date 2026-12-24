import SwiftUI
import gCosmosCore

/// Renders animated seasonal ambient overlays (Winter snowfall + interactive melting bottom snowdrift).
struct AmbientEffectOverlay: View, Equatable {
    let effect: AmbientEffect
    let intensity: Double
    let activityPulse: Int
    let isPaused: Bool
    let isLowPowerMode: Bool

    @State private var startDate = Date()
    @State private var lastPulseAt: Date?

    struct Snowflake {
        let xUnit: Double
        let yUnit: Double
        let radius: Double
        let speed: Double
        let drift: Double
        let opacity: Double
        let phase: Double
    }

    private static let maxFlakeCount = 96
    private static let precomputedFlakes: [Snowflake] = (0..<maxFlakeCount).map { i in
        let seed1 = Double((i * 73856093) % 10000) / 10000.0
        let seed2 = Double((i * 19349663) % 10000) / 10000.0
        let seed3 = Double((i * 83492791) % 10000) / 10000.0
        return Snowflake(
            xUnit: seed1,
            yUnit: seed2,
            radius: 1.2 + seed3 * 2.4,
            speed: 22.0 + seed2 * 36.0,
            drift: 8.0 + seed1 * 18.0,
            opacity: 0.35 + seed3 * 0.5,
            phase: seed1 * 20.0
        )
    }

    static func == (lhs: AmbientEffectOverlay, rhs: AmbientEffectOverlay) -> Bool {
        lhs.effect == rhs.effect
            && lhs.intensity == rhs.intensity
            && lhs.activityPulse == rhs.activityPulse
            && lhs.isPaused == rhs.isPaused
            && lhs.isLowPowerMode == rhs.isLowPowerMode
    }

    var body: some View {
        Group {
            if effect == .snowfall {
                TimelineView(.animation(minimumInterval: isLowPowerMode ? (1.0 / 12.0) : (1.0 / 24.0), paused: isPaused)) { timeline in
                    let t = max(0.0, timeline.date.timeIntervalSince(startDate))
                    let meltLevel = computeMeltLevel(at: timeline.date)
                    Canvas(rendersAsynchronously: true) { ctx, size in
                        let w = max(1.0, size.width)
                        let h = max(1.0, size.height)
                        let spanH = h + 20.0
                        let clampedIntensity = min(1.0, max(0.1, intensity))
                        let count = min(Self.maxFlakeCount, max(18, Int(90.0 * clampedIntensity)))
                        let flakeColor = Color(
                            red: 0.88,
                            green: 0.96,
                            blue: 1.0
                        )
                        let alphaScale = 0.55 + 0.45 * clampedIntensity
                        var dimPath = Path()
                        var midPath = Path()
                        var brightPath = Path()

                        for idx in 0..<count {
                            let f = Self.precomputedFlakes[idx]
                            let elapsed = t + f.phase * 10.0
                            let rawY = f.yUnit * h + elapsed * f.speed
                            let y = rawY.truncatingRemainder(dividingBy: spanH) - 10.0
                            let xOffset = sin(elapsed * 0.9 + Double(idx)) * f.drift
                            var x = (f.xUnit * w + xOffset).truncatingRemainder(dividingBy: w)
                            if x < 0 { x += w }

                            let rect = CGRect(
                                x: x - f.radius,
                                y: y - f.radius,
                                width: f.radius * 2.0,
                                height: f.radius * 2.0
                            )
                            if f.opacity < 0.50 {
                                dimPath.addEllipse(in: rect)
                            } else if f.opacity < 0.68 {
                                midPath.addEllipse(in: rect)
                            } else {
                                brightPath.addEllipse(in: rect)
                            }
                        }

                        ctx.fill(dimPath, with: .color(flakeColor.opacity(0.42 * alphaScale)))
                        ctx.fill(midPath, with: .color(flakeColor.opacity(0.60 * alphaScale)))
                        ctx.fill(brightPath, with: .color(flakeColor.opacity(0.80 * alphaScale)))

                        // Soft bottom snowdrift that gently melts during repository activity
                        let driftHeight = max(4.0, (18.0 * clampedIntensity) * (1.0 - meltLevel * 0.65))
                        var driftPath = Path()
                        driftPath.move(to: CGPoint(x: 0, y: h))
                        let steps = 16
                        for step in 0...steps {
                            let px = w * Double(step) / Double(steps)
                            let wave = sin(Double(step) * 0.65 + 0.4) * (driftHeight * 0.35)
                            let py = h - driftHeight + wave
                            driftPath.addLine(to: CGPoint(x: px, y: py))
                        }
                        driftPath.addLine(to: CGPoint(x: w, y: h))
                        driftPath.closeSubpath()

                        ctx.fill(
                            driftPath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color(red: 0.86, green: 0.95, blue: 1.0, opacity: 0.22 * clampedIntensity),
                                    Color(red: 0.72, green: 0.89, blue: 0.99, opacity: 0.08 * clampedIntensity),
                                ]),
                                startPoint: CGPoint(x: 0, y: h - driftHeight),
                                endPoint: CGPoint(x: 0, y: h)
                            )
                        )
                    }
                }
                .allowsHitTesting(false)
                .onChange(of: activityPulse) { _ in
                    lastPulseAt = Date()
                }
            }
        }
    }

    private func computeMeltLevel(at now: Date) -> Double {
        guard let pulseAt = lastPulseAt else { return 0.0 }
        let dt = now.timeIntervalSince(pulseAt)
        if dt < 0 { return 0.0 }
        if dt < 0.45 {
            // Ease-out ramp up to 1.0
            let u = dt / 0.45
            return 1.0 - (1.0 - u) * (1.0 - u)
        }
        if dt < 1.8 {
            return 1.0
        }
        let recovery = dt - 1.8
        if recovery < 3.0 {
            // Smoothstep ease-in-out back to 0.0
            let u = recovery / 3.0
            let smooth = u * u * (3.0 - 2.0 * u)
            return max(0.0, 1.0 - smooth)
        }
        return 0.0
    }
}
