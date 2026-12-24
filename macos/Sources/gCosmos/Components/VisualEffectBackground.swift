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
            view.state = .followsWindowActiveState
            view.material = .hudWindow
        case .mica:
            view.state = .followsWindowActiveState
            view.material = .sidebar
        case .tabbed:
            view.state = .followsWindowActiveState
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

    final class Coordinator {
        var lastWindowNumber: Int?
        var lastIsTranslucent: Bool?
        var lastIsLight: Bool?
        var lastBg: NSColor?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            updateWindow(for: view, coordinator: context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            updateWindow(for: nsView, coordinator: context.coordinator)
        }
    }

    private func updateWindow(for view: NSView, coordinator: Coordinator) {
        guard let window = view.window else { return }
        if coordinator.lastWindowNumber == window.windowNumber,
           coordinator.lastIsTranslucent == isTranslucent,
           coordinator.lastIsLight == isLight,
           coordinator.lastBg == obsidianBg {
            return
        }
        coordinator.lastWindowNumber = window.windowNumber
        coordinator.lastIsTranslucent = isTranslucent
        coordinator.lastIsLight = isLight
        coordinator.lastBg = obsidianBg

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
