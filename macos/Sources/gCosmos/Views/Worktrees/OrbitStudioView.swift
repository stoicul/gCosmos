import SwiftUI
import gCosmosCore

struct OrbitStudioView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var worktrees: [WorktreeInfo] = []
    @State private var stacks: [StackBranchNode] = []
    @State private var submodules: [SubmoduleInfo] = []
    @State private var lfs: LfsStatusInfo?

    @State private var newWtBranch = ""
    @State private var newWtPath = ""
    @State private var restackRoot = "main"

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                // Worktree Orbit
                CosmosCard(appearance: appearance, padding: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            SectionHeaderLabel(title: "Worktree Orbit (\(worktrees.count))", appearance: appearance)
                            Spacer()
                            Button("Prune") {
                                Task {
                                    await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.pruneWorktrees(repoURL: repoURL)
                                    }
                                    await refreshAll()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Remove stale entries for deleted worktrees (git worktree prune)")

                            Button {
                                Task { await refreshAll() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Refresh worktrees, stacks, submodules, and LFS status")
                        }

                        HStack(spacing: 6) {
                            TextField("New branch (e.g. review/pr-12)", text: $newWtBranch)
                                .textFieldStyle(.roundedBorder)
                            TextField("Worktree folder path", text: $newWtPath)
                                .textFieldStyle(.roundedBorder)
                            Button("Spawn") {
                                let b = newWtBranch.trimmingCharacters(in: .whitespacesAndNewlines)
                                let p = newWtPath.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !b.isEmpty, !p.isEmpty else { return }
                                Task {
                                    let ok = await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.addWorktree(repoURL: repoURL, worktreePath: p, branch: b, createNew: true, startPoint: nil)
                                    }
                                    if ok {
                                        newWtBranch = ""
                                        await refreshAll()
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(appearance.accentColor)
                            .disabled(store.loading || newWtBranch.trimmingCharacters(in: .whitespaces).isEmpty)
                        }

                        VStack(spacing: 6) {
                            ForEach(worktrees) { wt in
                                HStack(spacing: 6) {
                                    BadgePill(text: wt.branch ?? "detached", color: wt.isMain ? appearance.accentColor : Color(hex: "#A855F7"))
                                    if wt.isMain {
                                        BadgePill(text: "Main")
                                    }
                                    Text(wt.path)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(appearance.textPrimaryColor)
                                        .lineLimit(1)
                                    Spacer()
                                    Button("Focus") {
                                        store.activeView = .history
                                        if let projRoot = store.activeProjectRoot,
                                           ThemeCatalog.normalizeProjectKey(wt.path) != ThemeCatalog.normalizeProjectKey(projRoot) {
                                            store.selectProjectTab(projectRoot: projRoot, tab: .worktree(path: wt.path))
                                        } else {
                                            Task { await store.loadRepo(wt.path) }
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button {
                                        if let msg = try? GitProcessRunner.shared.openExternalApp(target: wt.path, mode: store.settings.preferredTerminal.rawValue) {
                                            store.showToast(.info, msg)
                                        }
                                    } label: {
                                        Image(systemName: "terminal")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundColor(Color(hex: "#38BDF8"))
                                    .help("Open in Terminal")

                                    Button {
                                        if let msg = try? GitProcessRunner.shared.openExternalApp(target: wt.path, mode: "finder") {
                                            store.showToast(.info, msg)
                                        }
                                    } label: {
                                        Image(systemName: "folder")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundColor(appearance.textSecondaryColor)
                                    .help("Open in Finder")

                                    if !wt.isMain {
                                        Button {
                                            Task {
                                                await store.runMutation { repoURL in
                                                    try GitProcessRunner.shared.removeWorktree(repoURL: repoURL, worktreePath: wt.path, force: false)
                                                }
                                                await refreshAll()
                                            }
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundColor(Color(hex: "#F43F5E"))
                                        .help("Remove worktree")
                                    }
                                }
                                .padding(7)
                                .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                            }
                        }
                    }
                }

                // Local Stacked Branches
                CosmosCard(appearance: appearance, padding: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            SectionHeaderLabel(title: "Local Stacked Branches (\(stacks.count))", appearance: appearance)
                            Spacer()
                            TextField("Root", text: $restackRoot)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 96)
                            Button("Restack Cascade") {
                                let rootBranch = restackRoot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "main" : restackRoot
                                Task {
                                    await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.restackCascade(repoURL: repoURL, rootBranch: rootBranch)
                                    }
                                    await refreshAll()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(hex: "#A855F7"))
                            .controlSize(.small)
                            .disabled(store.loading)
                        }

                        VStack(spacing: 6) {
                            ForEach(stacks) { node in
                                HStack {
                                    BadgePill(text: node.name, color: node.isHead ? appearance.accentColor : Color(hex: "#94A3B8"))
                                    if let p = node.parentBranch {
                                        Text("↳ base: \(p) (\(node.aheadOfParent) ahead)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(appearance.textSecondaryColor)
                                    }
                                    Spacer()
                                    Menu {
                                        Button("No parent") { setStackParent(branch: node.name, parent: nil) }
                                        ForEach(stacks.filter { $0.name != node.name }) { other in
                                            Button("Parent: \(other.name)") { setStackParent(branch: node.name, parent: other.name) }
                                        }
                                    } label: {
                                        Text(node.parentBranch ?? "Set parent")
                                            .font(.system(size: 11))
                                    }
                                    .frame(width: 120)
                                }
                                .padding(7)
                                .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                            }
                        }
                    }
                }

                // Submodules
                CosmosCard(appearance: appearance, padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            SectionHeaderLabel(title: "Submodules (\(submodules.count))", appearance: appearance)
                            Spacer()
                            Button("Update --init --recursive") {
                                Task {
                                    await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.updateSubmodules(repoURL: repoURL, initSubmodules: true, recursive: true)
                                    }
                                    await refreshAll()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Initialize and recursively update submodules")
                            .disabled(store.loading)
                        }
                        if submodules.isEmpty {
                            Text("No submodules configured in this repository.")
                                .font(.system(size: 11.5))
                                .foregroundColor(appearance.textMutedColor)
                        } else {
                            ForEach(submodules) { sub in
                                HStack {
                                    Text(sub.path)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundColor(appearance.textPrimaryColor)
                                    Spacer()
                                    BadgePill(text: sub.status)
                                }
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                            }
                        }
                    }
                }

                // Git LFS
                CosmosCard(appearance: appearance, padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            SectionHeaderLabel(title: "Git LFS", appearance: appearance)
                            Spacer()
                            if lfs?.installed == true {
                                Button("LFS Pull") {
                                    Task {
                                        await store.runMutation { repoURL in
                                            try GitProcessRunner.shared.lfsPull(repoURL: repoURL)
                                        }
                                        await refreshAll()
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(store.loading)
                            }
                        }
                        if let lfs, lfs.installed {
                            Text(lfs.version ?? "git-lfs installed")
                                .font(.system(size: 11.5))
                                .foregroundColor(appearance.textSecondaryColor)
                            Text("Tracked files: \(lfs.trackedFilesCount)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                            if !lfs.trackedPatterns.isEmpty {
                                Text(lfs.trackedPatterns.joined(separator: ", "))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(appearance.textMutedColor)
                            }
                        } else {
                            Text("Git LFS not detected on PATH.")
                                .font(.system(size: 11.5))
                                .foregroundColor(appearance.textMutedColor)
                        }
                    }
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appearance.obsidianColor)
        .onAppear {
            if let root = store.summary?.rootPath {
                newWtPath = "\(root)-wt"
            }
            Task { await refreshAll() }
        }
        .onChange(of: store.summary?.rootPath) { newRoot in
            if let newRoot {
                newWtPath = "\(newRoot)-wt"
                Task { await refreshAll() }
            }
        }
    }

    private func refreshAll() async {
        guard let root = store.summary?.rootPath else { return }
        let url = URL(fileURLWithPath: root)
        let runner = GitProcessRunner.shared
        let loaded = await Task.detached {
            let wts = (try? runner.listWorktrees(repoURL: url).0) ?? []
            let st = (try? runner.detectBranchStacks(repoURL: url).0) ?? []
            let subs = (try? runner.listSubmodules(repoURL: url).0) ?? []
            let lfsInfo = try? runner.inspectLfs(repoURL: url).0
            return (wts, st, subs, lfsInfo)
        }.value
        worktrees = loaded.0
        stacks = loaded.1
        submodules = loaded.2
        lfs = loaded.3
        if let projRoot = store.activeProjectRoot {
            store.worktreesByProject[ThemeCatalog.normalizeProjectKey(projRoot)] = loaded.0
        }
    }

    private func setStackParent(branch: String, parent: String?) {
        guard let root = store.summary?.rootPath else { return }
        Task {
            _ = try? await Task.detached {
                try GitProcessRunner.shared.setStackParent(repoURL: URL(fileURLWithPath: root), branch: branch, parentBranch: parent)
            }.value
            await refreshAll()
        }
    }
}
