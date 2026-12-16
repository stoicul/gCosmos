#!/usr/bin/env swift
import AppKit
import Foundation

let fm = FileManager.default
let iconsetURL = URL(fileURLWithPath: "Assets/AppIcon.iconset")
try? fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int, outputURL: URL) {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    if let ctx = NSGraphicsContext.current?.cgContext {
        let p: (CGFloat, CGFloat) -> CGPoint = { x, y in
            // Convert 0..100 top-down coordinates into Y-up CoreGraphics coordinates
            CGPoint(x: x * 0.01 * s, y: (100.0 - y) * 0.01 * s)
        }

        // 1. Rounded dark-navy background card (#121726) with Solar Coral-Orange border (#EA580C @ 82%)
        let rect = CGRect(x: 0, y: 0, width: s, height: s)
        let bgPath = CGPath(
            roundedRect: rect.insetBy(dx: s * 0.06, dy: s * 0.06),
            cornerWidth: s * 0.22,
            cornerHeight: s * 0.22,
            transform: nil
        )
        ctx.addPath(bgPath)
        ctx.setFillColor(NSColor(srgbRed: 0.071, green: 0.090, blue: 0.149, alpha: 1.0).cgColor)
        ctx.fillPath()

        ctx.addPath(bgPath)
        ctx.setStrokeColor(NSColor(srgbRed: 0.918, green: 0.345, blue: 0.047, alpha: 0.82).cgColor)
        ctx.setLineWidth(max(1.5, s * 0.02))
        ctx.strokePath()

        // 2. Horizontal Solar Amber orbital ring (0 deg, strictly behind planet core)
        let center = CGPoint(x: s / 2, y: s / 2)
        ctx.setStrokeColor(NSColor(srgbRed: 0.984, green: 0.749, blue: 0.141, alpha: 1.0).cgColor)
        ctx.setLineWidth(max(2.0, s * 0.045))
        ctx.strokeEllipse(in: CGRect(x: center.x - s * 0.38, y: center.y - s * 0.14, width: s * 0.76, height: s * 0.28))

        // 3. Planet core with radial halo (#5C2410 -> #141A29) and Solar Coral-Orange ring (#EA580C)
        let coreR = s * 0.22
        let coreRect = CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2)
        ctx.saveGState()
        ctx.addEllipse(in: coreRect)
        ctx.clip()
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let gradColors = [
            NSColor(srgbRed: 0.361, green: 0.141, blue: 0.063, alpha: 1.0).cgColor,
            NSColor(srgbRed: 0.078, green: 0.102, blue: 0.161, alpha: 1.0).cgColor,
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 1.0]) {
            let gradCenter = p(50.0, 45.0)
            ctx.drawRadialGradient(
                gradient,
                startCenter: gradCenter,
                startRadius: 0,
                endCenter: gradCenter,
                endRadius: coreR * 1.15,
                options: [.drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()

        ctx.setStrokeColor(NSColor(srgbRed: 0.918, green: 0.345, blue: 0.047, alpha: 1.0).cgColor)
        ctx.setLineWidth(max(2.0, s * 0.05))
        ctx.strokeEllipse(in: coreRect)

        // 4. Custom vector Observatory 'g' glyph (#F0F9FF) with even-odd bowl counter
        let gPath = CGMutablePath()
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
            y: (100.0 - 51.5) * 0.01 * s,
            width: 10.2 * 0.01 * s,
            height: 10.0 * 0.01 * s
        ))

        ctx.addPath(gPath)
        ctx.setFillColor(NSColor(srgbRed: 0.941, green: 0.976, blue: 1.0, alpha: 1.0).cgColor)
        ctx.fillPath(using: .evenOdd)

        // 5. Glowing Solar Amber orbital node + soft halo
        let nodeCenter = p(59.6, 40.8)
        let haloR = max(2.2, s * 0.044)
        ctx.setFillColor(NSColor(srgbRed: 0.984, green: 0.749, blue: 0.141, alpha: 0.22).cgColor)
        ctx.fillEllipse(in: CGRect(x: nodeCenter.x - haloR, y: nodeCenter.y - haloR, width: haloR * 2, height: haloR * 2))

        let nodeR = max(1.4, s * 0.025)
        ctx.setFillColor(NSColor(srgbRed: 0.984, green: 0.749, blue: 0.141, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: CGRect(x: nodeCenter.x - nodeR, y: nodeCenter.y - nodeR, width: nodeR * 2, height: nodeR * 2))
    }
    NSGraphicsContext.restoreGraphicsState()
    if let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: outputURL)
    }
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (px, filename) in specs {
    renderIcon(size: px, outputURL: iconsetURL.appendingPathComponent(filename))
}

renderIcon(size: 512, outputURL: URL(fileURLWithPath: "Assets/app_icon.png"))

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", "Assets/AppIcon.icns"]
try? proc.run()
proc.waitUntilExit()
