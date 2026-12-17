import AppKit
import SwiftUI
import gCosmosCore

struct VisualEffectBackground: NSViewRepresentable {
    let effect: BackdropEffect
    let isLight: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.autoresizingMask = [.width, .height]
        apply(view: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        apply(view: nsView)
    }

    private func apply(view: NSVisualEffectView) {
        switch effect {
        case .none:
            view.state = .inactive
            view.material = .windowBackground
        case .acrylic:
            view.state = .active
            view.material = .hudWindow
        case .mica:
            view.state = .active
            view.material = .sidebar
        case .tabbed:
            view.state = .active
            view.material = .underWindowBackground
        }
        view.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
    }
}

/// Configures the hosting NSWindow appearance and translucency cleanly.
struct WindowAppearanceConfigurator: NSViewRepresentable {
    let isTranslucent: Bool
    let isLight: Bool
    let obsidianBg: NSColor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            updateWindow(for: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            updateWindow(for: nsView)
        }
    }

    private func updateWindow(for view: NSView) {
        guard let window = view.window else { return }
        window.isOpaque = !isTranslucent
        window.backgroundColor = isTranslucent ? .clear : obsidianBg
        window.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)

        if let contentView = window.contentView {
            contentView.wantsLayer = true
            contentView.layer?.backgroundColor = isTranslucent ? NSColor.clear.cgColor : obsidianBg.cgColor
        }
        window.invalidateShadow()
    }
}
