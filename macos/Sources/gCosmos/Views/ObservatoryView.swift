import SwiftUI
import AppKit

struct VisualEffectSidebar: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

@MainActor
final class ObservatoryStore: ObservableObject {
    @Published var repoPath: String = FileManager.default.currentDirectoryPath
    @Published var selectedTab: ObservatoryTab = .constellation
    @Published var commits: [CommitItem] = []
    @Published var workingFiles: [WorkingFileItem] = []
    @Published var worktrees: [WorktreeItem] = []
    @Published var selectedCommit: CommitItem?
    @Published var diffPreview: String = ""
    @Published var dryRunResult: String = ""
    @Published var commandTape: [CommandLogItem] = []

    func refresh() {
        let url = URL(fileURLWithPath: repoPath)
        let runner = GitProcessRunner.shared
        DispatchQueue.global(qos: .userInitiated).async {
            let (loadedCommits, log1) = runner.loadCommits(repoURL: url)
            let (loadedStatus, log2) = runner.loadStatus(repoURL: url)
            let loadedWorktrees = runner.loadWorktrees(repoURL: url)
            DispatchQueue.main.async {
                self.commits = loadedCommits
                self.workingFiles = loadedStatus
                self.worktrees = loadedWorktrees
                self.selectedCommit = loadedCommits.first
                self.commandTape.insert(contentsOf: [log2, log1], at: 0)
            }
        }
    }

    func inspectDiff(for file: WorkingFileItem) {
        let url = URL(fileURLWithPath: repoPath)
        let args = file.staged
            ? ["diff", "--cached", "--", file.path]
            : ["diff", "--", file.path]
        DispatchQueue.global(qos: .userInitiated).async {
            let res = GitProcessRunner.shared.runGit(cwd: url, args: args)
            DispatchQueue.main.async {
                self.diffPreview = res.stdout.isEmpty ? "(No diff or untracked file)" : res.stdout
            }
        }
    }

    func runDryMerge(baseRef: String, headRef: String) {
        let url = URL(fileURLWithPath: repoPath)
        DispatchQueue.global(qos: .userInitiated).async {
            let (summary, log) = GitProcessRunner.shared.dryRunMergeTree(cwd: url, baseRef: baseRef, headRef: headRef)
            DispatchQueue.main.async {
                self.dryRunResult = summary
                self.commandTape.insert(log, at: 0)
            }
        }
    }
}

struct ObservatoryView: View {
    @ObservedObject var store: ObservatoryStore
    @State private var baseRef = "HEAD"
    @State private var headRef = "HEAD"

    var body: some View {
        NavigationSplitView {
            List(ObservatoryTab.allCases, selection: $store.selectedTab) { tab in
                Label(tab.rawValue, systemImage: iconName(for: tab))
                    .tag(tab)
            }
            .background(VisualEffectSidebar())
            .navigationTitle("gCosmos")
        } detail: {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("Repository path", text: $store.repoPath)
                        .textFieldStyle(.roundedBorder)
                    Button("Open & Refresh") {
                        store.refresh()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.984, green: 0.573, blue: 0.235))
                }
                .padding(10)

                Divider()

                switch store.selectedTab {
                case .constellation:
                    HSplitView {
                        List(store.commits, selection: $store.selectedCommit) { commit in
                            HStack {
                                Circle()
                                    .fill(Color(red: 0.984, green: 0.573, blue: 0.235))
                                    .frame(width: 8, height: 8)
                                Text(commit.summary)
                                    .lineLimit(1)
                                Spacer()
                                Text(commit.shortOid)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .tag(commit)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            if let c = store.selectedCommit {
                                Text(c.summary).font(.headline)
                                Text("\(c.oid) · \(c.authorName)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Divider()
                            Text("In-Memory Dry-Run Simulator").font(.subheadline.bold())
                            HStack {
                                TextField("Base", text: $baseRef).textFieldStyle(.roundedBorder)
                                TextField("Head", text: $headRef).textFieldStyle(.roundedBorder)
                                Button("Preview") {
                                    store.runDryMerge(baseRef: baseRef, headRef: headRef)
                                }
                            }
                            if !store.dryRunResult.isEmpty {
                                Text(store.dryRunResult)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(Color(red: 0.204, green: 0.827, blue: 0.600))
                            }
                            Spacer()
                        }
                        .padding()
                        .frame(minWidth: 280)
                    }

                case .staging:
                    HSplitView {
                        List(store.workingFiles) { file in
                            HStack {
                                Text(file.path).font(.caption.monospaced())
                                Spacer()
                                Text(file.staged ? "staged" : file.status)
                                    .font(.caption2)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.inspectDiff(for: file)
                            }
                        }
                        ScrollView {
                            Text(store.diffPreview)
                                .font(.caption.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                    }

                case .worktrees:
                    List(store.worktrees) { wt in
                        VStack(alignment: .leading) {
                            Text(wt.branch).font(.headline)
                            Text(wt.path).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }

                case .doctor:
                    List(store.commandTape) { item in
                        HStack {
                            Text(item.command).font(.caption.monospaced())
                            Spacer()
                            Text("\(item.durationMs)ms (exit \(item.exitCode))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .onAppear {
            store.refresh()
        }
    }

    private func iconName(for tab: ObservatoryTab) -> String {
        switch tab {
        case .constellation: return "point.3.connected.trianglepath.dotted"
        case .staging: return "tray.and.arrow.up"
        case .worktrees: return "square.stack.3d.up"
        case .doctor: return "stethoscope"
        }
    }
}
