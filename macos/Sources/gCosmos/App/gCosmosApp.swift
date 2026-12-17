import AppKit
import SwiftUI
import gCosmosCore

@main
struct gCosmosApp: App {
    @StateObject private var store = ObservatoryStore()

    var body: some Scene {
        WindowGroup("gCosmos — Visual Git Observatory") {
            ObservatoryView(store: store)
                .frame(minWidth: 960, minHeight: 620)
        }
        .defaultSize(width: 1380, height: 860)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    store.openSettings(tab: .appearance)
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandMenu("Observatory") {
                Button("Command Palette") { store.commandPaletteOpen.toggle() }
                    .keyboardShortcut("k", modifiers: .command)

                Button("Toggle Projects Sidebar") { store.toggleSidebarCollapsed() }
                    .keyboardShortcut("b", modifiers: .command)

                Button("Toggle Zen Diff Zoom") { store.zenDiff.toggle() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])

                Button("Visual Time Machine") { store.timeMachineOpen.toggle() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])

                Button("Multi-Repo Exposé") { store.exposeOpen.toggle() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Refresh Repository") {
                    if let root = store.summary?.rootPath {
                        Task { await store.loadRepo(root) }
                    }
                }
                .keyboardShortcut("r", modifiers: .command)

                Divider()

                Button("Live Monitor") { store.activeView = .live }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Git History") { store.activeView = .history }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Constellation") { store.activeView = .constellation }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Staging") { store.activeView = .staging }
                    .keyboardShortcut("4", modifiers: .command)
                Button("Conflicts") { store.activeView = .conflicts }
                    .keyboardShortcut("5", modifiers: .command)
                Button("Rebase") { store.activeView = .rebase }
                    .keyboardShortcut("6", modifiers: .command)
                Button("Orbit") { store.activeView = .orbit }
                    .keyboardShortcut("7", modifiers: .command)
                Button("Explore") { store.activeView = .explore }
                    .keyboardShortcut("8", modifiers: .command)
            }
        }

        MenuBarExtra("gCosmos", systemImage: "point.3.connected.trianglepath.dotted") {
            VStack(alignment: .leading, spacing: 8) {
                Text("gCosmos Observatory")
                    .font(.headline)
                Text("Repo: \(store.summary?.repoName ?? URL(fileURLWithPath: store.repoInput).lastPathComponent)")
                    .font(.caption)
                Text("Branch: \(store.summary?.headRef ?? "detached")")
                    .font(.caption)
                Text("Working tree entries: \(store.workingTree.count)")
                    .font(.caption)
                Divider()
                Button("Open gCosmos Window") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let window = NSApp.windows.first {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
                Button("Refresh Status") {
                    if let root = store.summary?.rootPath {
                        Task { await store.loadRepo(root) }
                    } else {
                        store.bootstrap()
                    }
                }
                if let release = store.updateStatus.availableRelease {
                    Button("Install Update v\(release.version) & Restart") {
                        NSApp.activate(ignoringOtherApps: true)
                        Task { await store.installAvailableUpdate() }
                    }
                } else {
                    Button("Check for Updates...") {
                        Task { await store.checkForUpdates(manual: true) }
                    }
                }
                Button("Visual Time Machine...") {
                    NSApp.activate(ignoringOtherApps: true)
                    store.timeMachineOpen = true
                }
                Divider()
                Button("Quit gCosmos") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding(10)
        }
    }
}
