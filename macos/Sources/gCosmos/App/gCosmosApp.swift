import SwiftUI

@main
struct gCosmosApp: App {
    @StateObject private var store = ObservatoryStore()

    var body: some Scene {
        WindowGroup("gCosmos — Visual Git Observatory") {
            ObservatoryView(store: store)
                .frame(minWidth: 960, minHeight: 600)
        }

        MenuBarExtra("gCosmos", systemImage: "point.3.connected.trianglepath.dotted") {
            VStack(alignment: .leading, spacing: 8) {
                Text("gCosmos Observatory")
                    .font(.headline)
                Text("Repo: \(URL(fileURLWithPath: store.repoPath).lastPathComponent)")
                    .font(.caption)
                Text("Working tree entries: \(store.workingFiles.count)")
                    .font(.caption)
                Divider()
                Button("Refresh Status") {
                    store.refresh()
                }
                Button("Quit gCosmos") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding(10)
        }
    }
}
