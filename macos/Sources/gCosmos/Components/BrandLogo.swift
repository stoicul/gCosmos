import SwiftUI

/// Observatory 'g' icon aligned with LocalCosmos and tCosmos:
/// Horizontal 0-deg Solar Amber orbital ring strictly behind the planet core and Solar Coral-Orange core ring.
struct BrandLogo: View {
    var size: CGFloat = 28

    var body: some View {
        Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height)
            let p: (CGFloat, CGFloat) -> CGPoint = { x, y in
                CGPoint(x: x * 0.01 * s, y: y * 0.01 * s)
            }

            // 1. Rounded dark-navy card (#121726) with Solar Coral-Orange border (#EA580C @ 82%)
            let bgRect = CGRect(x: s * 0.04, y: s * 0.04, width: s * 0.92, height: s * 0.92)
            let bgPath = Path(roundedRect: bgRect, cornerRadius: s * 0.22)
            ctx.fill(bgPath, with: .color(Color(red: 0.071, green: 0.090, blue: 0.149)))
            ctx.stroke(bgPath, with: .color(Color(red: 0.918, green: 0.345, blue: 0.047, opacity: 0.82)), lineWidth: max(1.2, s * 0.025))

            // 2. Horizontal Solar Amber orbital ring (0 deg, strictly behind core)
            let center = CGPoint(x: s / 2, y: s / 2)
            let orbitRect = CGRect(x: center.x - s * 0.38, y: center.y - s * 0.14, width: s * 0.76, height: s * 0.28)
            ctx.stroke(Path(ellipseIn: orbitRect), with: .color(Color(red: 0.984, green: 0.749, blue: 0.141)), lineWidth: max(1.5, s * 0.045))

            // 3. Planet core with radial halo (#5C2410 -> #141A29) and Solar Coral-Orange ring (#EA580C)
            let coreR = s * 0.22
            let coreRect = CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2)
            let corePath = Path(ellipseIn: coreRect)
            ctx.fill(
                corePath,
                with: .radialGradient(
                    Gradient(colors: [
                        Color(red: 0.361, green: 0.141, blue: 0.063),
                        Color(red: 0.078, green: 0.102, blue: 0.161),
                    ]),
                    center: p(50, 45),
                    startRadius: 0,
                    endRadius: coreR * 1.15
                )
            )
            ctx.stroke(corePath, with: .color(Color(red: 0.918, green: 0.345, blue: 0.047)), lineWidth: max(1.5, s * 0.05))

            // 4. Custom vector Observatory 'g' glyph (#F0F9FF) with even-odd bowl counter
            var gPath = Path()
            gPath.move(to: p(55.5, 38.2))
            gPath.addLine(to: p(55.5, 54.4))
            gPath.addCurve(to: p(46.2, 63.4), control1: p(55.5, 59.8), control2: p(51.8, 63.4))
            gPath.addCurve(to: p(39.3, 61.3), control1: p(43.3, 63.4), control2: p(41.0, 62.6))
            gPath.addLine(to: p(40.9, 58.2))
            gPath.addCurve(to: p(46.2, 59.8), control1: p(42.3, 59.2), control2: p(44.1, 59.8))
            gPath.addCurve(to: p(51.7, 54.2), control1: p(49.7, 59.8), control2: p(51.7, 57.7))
            gPath.addLine(to: p(51.7, 53.6))
            gPath.addCurve(to: p(46.2, 55.3), control1: p(50.3, 54.7), control2: p(48.4, 55.3))
            gPath.addCurve(to: p(37.5, 46.5), control1: p(41.2, 55.3), control2: p(37.5, 51.5))
            gPath.addCurve(to: p(46.2, 37.7), control1: p(37.5, 41.5), control2: p(41.2, 37.7))
            gPath.addCurve(to: p(51.7, 39.4), control1: p(48.4, 37.7), control2: p(50.3, 38.3))
            gPath.addLine(to: p(51.7, 38.2))
            gPath.closeSubpath()

            gPath.addEllipse(in: CGRect(
                x: 41.3 * 0.01 * s,
                y: 41.5 * 0.01 * s,
                width: 10.2 * 0.01 * s,
                height: 10.0 * 0.01 * s
            ))
            ctx.fill(gPath, with: .color(Color(red: 0.941, green: 0.976, blue: 1.0)), style: FillStyle(eoFill: true))

            // 5. Glowing Solar Amber orbital node + soft halo
            let nodeCenter = p(59.6, 40.8)
            let haloR = max(1.8, s * 0.044)
            ctx.fill(
                Path(ellipseIn: CGRect(x: nodeCenter.x - haloR, y: nodeCenter.y - haloR, width: haloR * 2, height: haloR * 2)),
                with: .color(Color(red: 0.984, green: 0.749, blue: 0.141, opacity: 0.25))
            )
            let nodeR = max(1.1, s * 0.025)
            ctx.fill(
                Path(ellipseIn: CGRect(x: nodeCenter.x - nodeR, y: nodeCenter.y - nodeR, width: nodeR * 2, height: nodeR * 2)),
                with: .color(Color(red: 0.984, green: 0.749, blue: 0.141))
            )
        }
        .frame(width: size, height: size)
    }
}
