import SwiftUI
import gCosmosCore

/// Renders animated seasonal ambient overlays (Winter snowfall + interactive melting bottom snowdrift).
struct AmbientEffectOverlay: View {
    let effect: AmbientEffect
    let intensity: Double
    let activityPulse: Int

    @State private var flakes: [Snowflake] = []
    @State private var meltLevel: Double = 0.0

    struct Snowflake {
        var x: Double
        var y: Double
        var radius: Double
        var speed: Double
        var drift: Double
        var opacity: Double
        var phase: Double
    }

    var body: some View {
        Group {
            if effect == .snowfall {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in
                        let count = max(18, Int(90 * intensity))
                        let activeFlakes = ensureFlakes(count: count, width: size.width, height: size.height)

                        for (idx, f) in activeFlakes.enumerated() {
                            let elapsed = t + f.phase * 10.0
                            let y = ((f.y + elapsed * f.speed).truncatingRemainder(dividingBy: max(1, size.height + 20))) - 10
                            let xOffset = sin(elapsed * 0.9 + Double(idx)) * f.drift
                            let x = ((f.x + xOffset).truncatingRemainder(dividingBy: max(1, size.width)) + size.width).truncatingRemainder(dividingBy: max(1, size.width))

                            let rect = CGRect(x: x - f.radius, y: y - f.radius, width: f.radius * 2, height: f.radius * 2)
                            ctx.fill(
                                Path(ellipseIn: rect),
                                with: .color(Color(red: 0.88, green: 0.96, blue: 1.0, opacity: f.opacity * (0.55 + 0.45 * intensity)))
                            )
                        }

                        // Soft bottom snowdrift that gently melts during repository activity
                        let driftHeight = max(4.0, (18.0 * intensity) * (1.0 - meltLevel * 0.65))
                        var driftPath = Path()
                        driftPath.move(to: CGPoint(x: 0, y: size.height))
                        let steps = 16
                        for step in 0...steps {
                            let px = size.width * Double(step) / Double(steps)
                            let wave = sin(Double(step) * 0.65 + 0.4) * (driftHeight * 0.35)
                            let py = size.height - driftHeight + wave
                            driftPath.addLine(to: CGPoint(x: px, y: py))
                        }
                        driftPath.addLine(to: CGPoint(x: size.width, y: size.height))
                        driftPath.closeSubpath()

                        ctx.fill(
                            driftPath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color(red: 0.86, green: 0.95, blue: 1.0, opacity: 0.22 * intensity),
                                    Color(red: 0.72, green: 0.89, blue: 0.99, opacity: 0.08 * intensity),
                                ]),
                                startPoint: CGPoint(x: 0, y: size.height - driftHeight),
                                endPoint: CGPoint(x: 0, y: size.height)
                            )
                        )
                    }
                }
                .allowsHitTesting(false)
                .onChange(of: activityPulse) { _ in
                    withAnimation(.easeOut(duration: 0.45)) {
                        meltLevel = 1.0
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        withAnimation(.easeInOut(duration: 3.0)) {
                            meltLevel = 0.0
                        }
                    }
                }
            }
        }
    }

    private func ensureFlakes(count: Int, width: Double, height: Double) -> [Snowflake] {
        let w = max(width, 800)
        let h = max(height, 600)
        var result: [Snowflake] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            // Deterministic pseudo-random per index so Canvas draws smoothly at 30fps without mutating state
            let seed1 = Double((i * 73856093) % 10000) / 10000.0
            let seed2 = Double((i * 19349663) % 10000) / 10000.0
            let seed3 = Double((i * 83492791) % 10000) / 10000.0
            result.append(Snowflake(
                x: seed1 * w,
                y: seed2 * h,
                radius: 1.2 + seed3 * 2.4,
                speed: 22.0 + seed2 * 36.0,
                drift: 8.0 + seed1 * 18.0,
                opacity: 0.35 + seed3 * 0.5,
                phase: seed1 * 20.0
            ))
        }
        return result
    }
}
