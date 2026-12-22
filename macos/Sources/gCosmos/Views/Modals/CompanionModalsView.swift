import SwiftUI
import gCosmosCore

// MARK: - Visual Time Machine Modal

struct TimeMachineSheetView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var label = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundColor(appearance.accentColor)
                Text("Visual Time Machine")
                    .font(.system(size: 13.5, weight: .bold))
                BadgePill(text: "\(store.snapshots.count) snapshots", color: appearance.secondaryAccentColor)
                Spacer()
                Button("Close") { store.timeMachineOpen = false }
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(14)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("Checkpoint label (e.g. Before refactor)...", text: $label)
                        .textFieldStyle(.roundedBorder)
                    Button("Save Checkpoint") {
                        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
                        let finalLabel = clean.isEmpty ? "Manual safety checkpoint" : clean
                        guard let root = store.summary?.rootPath else { return }
                        Task {
                            _ = try? await Task.detached {
                                try SnapshotStore.captureSnapshot(repoURL: URL(fileURLWithPath: root), actionLabel: finalLabel)
                            }.value
                            label = ""
                            store.showToast(.success, "Saved Time Machine checkpoint")
                            await store.loadRepo(root)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(appearance.accentColor)
                    .disabled(store.loading || store.summary == nil)
                }

                Text("gCosmos automatically captures a Git-native snapshot (HEAD + Index + Working Tree, including untracked files) before destructive or history-changing operations.")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)

                ScrollView {
                    if store.snapshots.isEmpty {
                        Text("No snapshots recorded yet in this repository. Save a manual checkpoint or run any commit, merge, or discard action.")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .padding(.top, 16)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(store.snapshots.enumerated()), id: \.element.id) { idx, snap in
                                CosmosCard(appearance: appearance) {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                BadgePill(
                                                    text: idx == 0 ? "Latest" : "#\(store.snapshots.count - idx)",
                                                    color: idx == 0 ? appearance.accentColor : Color(hex: "#94A3B8")
                                                )
                                                Text(snap.actionLabel)
                                                    .font(.system(size: 12.5, weight: .bold))
                                                    .foregroundColor(appearance.textPrimaryColor)
                                            }
                                            HStack(spacing: 10) {
                                                Text("Branch: \(snap.headRef ?? "detached")")
                                                    .font(.system(size: 11, design: .monospaced))
                                                if let oid = snap.headOid {
                                                    Text(String(oid.prefix(7)))
                                                        .font(.system(size: 11, design: .monospaced))
                                                        .foregroundColor(appearance.accentColor)
                                                }
                                                Text("\(snap.dirtyCount) uncommitted item(s)")
                                                    .font(.system(size: 11))
                                                Text(snap.timestampUtc)
                                                    .font(.system(size: 10.5))
                                                    .foregroundColor(appearance.textMutedColor)
                                            }
                                            .foregroundColor(appearance.textSecondaryColor)
                                        }
                                        Spacer()
                                        Button("Restore State") {
                                            Task {
                                                let ok = await store.runMutation { repoURL in
                                                    try SnapshotStore.restoreSnapshot(repoURL: repoURL, snapshotId: snap.id)
                                                }
                                                if ok { store.timeMachineOpen = false }
                                            }
                                        }
                                        .buttonStyle(.bordered)
                                        .disabled(store.loading)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 680, height: 500)
    }
}

// MARK: - Multi-Repo Exposé Modal

struct MultiRepoExposeSheetView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var fetching = false
    @State private var results: [String: BatchFetchEntry] = [:]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "square.grid.2x2")
                    .foregroundColor(appearance.accentColor)
                Text("Cosmos Multi-Repo Exposé")
                    .font(.system(size: 13.5, weight: .bold))
                BadgePill(text: "\(store.workspaceRepos.count) repositories", color: appearance.secondaryAccentColor)
                Spacer()
                Button(fetching ? "Fetching..." : "Fetch All Remotes") {
                    fetching = true
                    let paths = store.workspaceRepos.map(\.rootPath)
                    Task {
                        let list = await Task.detached {
                            GitProcessRunner.shared.batchFetchRepos(repoPaths: paths)
                        }.value
                        var map: [String: BatchFetchEntry] = [:]
                        for item in list { map[item.repoPath] = item }
                        results = map
                        fetching = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(appearance.accentColor)
                .disabled(fetching || store.workspaceRepos.isEmpty)

                Button("Close") { store.exposeOpen = false }
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(14)

            Divider()

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                    ForEach(store.workspaceRepos) { repo in
                        let isCurrent = repo.rootPath == store.summary?.rootPath
                        let fetchRes = results[repo.rootPath]
                        CosmosCard(appearance: appearance, borderColor: isCurrent ? appearance.accentColor : nil) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(repo.repoName)
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundColor(appearance.textPrimaryColor)
                                    Spacer()
                                    BadgePill(text: repo.headRef ?? "detached", color: appearance.accentColor)
                                }
                                Text(repo.rootPath)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(appearance.textMutedColor)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    BadgePill(text: "\(repo.dirtyCount + repo.untrackedCount) dirty")
                                    if let fetchRes {
                                        BadgePill(
                                            text: fetchRes.ok ? "Fetched" : "Fetch err",
                                            color: fetchRes.ok ? Color(hex: "#34D399") : Color(hex: "#F43F5E")
                                        )
                                    }
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.selectProject(repo.rootPath)
                            store.exposeOpen = false
                        }
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 780, height: 520)
    }
}

// MARK: - Git Doctor Modal

struct GitDoctorSheetView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "stethoscope")
                    .foregroundColor(Color(hex: "#34D399"))
                Text("Git Doctor")
                    .font(.system(size: 13.5, weight: .bold))
                BadgePill(text: store.doctorReport?.gitVersion ?? "Checking Git...", color: appearance.accentColor)
                Spacer()
                Button("Re-check") { store.refreshDoctor() }
                Button("Close") { store.doctorOpen = false }
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(14)

            Divider()

            ScrollView {
                if let report = store.doctorReport {
                    VStack(alignment: .leading, spacing: 10) {
                        CosmosCard(appearance: appearance) {
                            HStack(spacing: 8) {
                                BadgePill(
                                    text: "merge-tree Dry-Run: \(report.supportsMergeTree ? "Supported" : "Requires Git >= 2.38")",
                                    color: report.supportsMergeTree ? Color(hex: "#34D399") : Color(hex: "#F43F5E")
                                )
                                BadgePill(
                                    text: "--update-refs: \(report.supportsUpdateRefs ? "Supported" : "Requires Git >= 2.38")",
                                    color: report.supportsUpdateRefs ? Color(hex: "#34D399") : Color(hex: "#F43F5E")
                                )
                                ForEach(report.forgeClis) { cli in
                                    BadgePill(
                                        text: "\(cli.name): \(cli.installed ? (cli.authenticated ? "authenticated" : "installed") : "not found")",
                                        color: cli.installed && cli.authenticated ? Color(hex: "#A855F7") : cli.installed ? appearance.accentColor : Color(hex: "#64748B")
                                    )
                                }
                            }
                        }

                        ForEach(report.checks) { check in
                            CosmosCard(appearance: appearance) {
                                HStack(alignment: .top, spacing: 10) {
                                    severityIcon(check.severity)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(check.title)
                                                .font(.system(size: 12.5, weight: .bold))
                                                .foregroundColor(appearance.textPrimaryColor)
                                            Spacer()
                                            Text(check.summary)
                                                .font(.system(size: 11.5))
                                                .foregroundColor(appearance.textSecondaryColor)
                                        }
                                        Text(check.detail)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(appearance.textMutedColor)
                                        if let sug = check.suggestion {
                                            Text("Suggestion: \(sug)")
                                                .font(.system(size: 11.5))
                                                .foregroundColor(Color(hex: "#FBBF24"))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                } else {
                    Text("Running diagnostics...")
                        .padding(24)
                }
            }
        }
        .frame(width: 680, height: 500)
        .onAppear {
            if store.doctorReport == nil {
                store.refreshDoctor()
            }
        }
    }

    @ViewBuilder
    private func severityIcon(_ s: CheckSeverity) -> some View {
        switch s {
        case .ok:
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(Color(hex: "#34D399"))
                .help("Check passed")
        case .warn:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Color(hex: "#FBBF24"))
                .help("Warning")
        case .error:
            Image(systemName: "xmark.circle.fill")
                .foregroundColor(Color(hex: "#F43F5E"))
                .help("Error — action needed")
        case .info:
            Image(systemName: "info.circle.fill")
                .foregroundColor(Color(hex: "#38BDF8"))
                .help("Information")
        }
    }
}

// MARK: - Clone / Init Modal

struct CloneInitSheetView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var tab = 0
    @State private var url = ""
    @State private var destination = ""
    @State private var initPath = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Mode", selection: $tab) {
                    Text("Clone URL").tag(0)
                    Text("Init Repository").tag(1)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 260)
                Spacer()
                Button("Cancel") { store.cloneInitOpen = false }
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(14)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                if tab == 0 {
                    Text("Repository URL (HTTPS or SSH)")
                        .font(.system(size: 11.5, weight: .semibold))
                    TextField("https://github.com/owner/repo.git", text: $url)
                        .textFieldStyle(.roundedBorder)

                    Text("Local Destination Folder")
                        .font(.system(size: 11.5, weight: .semibold))
                    TextField("Destination folder", text: $destination)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Spacer()
                        Button("Clone & Open") {
                            let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
                            let d = destination.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !u.isEmpty, !d.isEmpty else { return }
                            store.loading = true
                            Task {
                                do {
                                    let res = try await Task.detached {
                                        try GitProcessRunner.shared.cloneRepository(url: u, destination: d)
                                    }.value
                                    store.appendCommandEvent(res.commandEvent)
                                    store.showToast(.success, res.summary)
                                    store.cloneInitOpen = false
                                    await store.rescanWorkspace()
                                    store.selectProject(d)
                                } catch {
                                    store.error = error.localizedDescription
                                }
                                store.loading = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appearance.accentColor)
                        .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty || destination.trimmingCharacters(in: .whitespaces).isEmpty || store.loading)
                    }
                } else {
                    Text("New Repository Directory (`git init -b main`)")
                        .font(.system(size: 11.5, weight: .semibold))
                    TextField("Path", text: $initPath)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Spacer()
                        Button("Initialize & Open") {
                            let p = initPath.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !p.isEmpty else { return }
                            store.loading = true
                            Task {
                                do {
                                    let res = try await Task.detached {
                                        try GitProcessRunner.shared.initRepository(path: p)
                                    }.value
                                    store.appendCommandEvent(res.commandEvent)
                                    store.showToast(.success, res.summary)
                                    store.cloneInitOpen = false
                                    await store.rescanWorkspace()
                                    store.selectProject(p)
                                } catch {
                                    store.error = error.localizedDescription
                                }
                                store.loading = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appearance.accentColor)
                        .disabled(initPath.trimmingCharacters(in: .whitespaces).isEmpty || store.loading)
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 500)
        .onAppear {
            destination = "\(store.workspacePath)/my-repo"
            initPath = "\(store.workspacePath)/new-repo"
        }
    }
}

// MARK: - Command Palette Modal

struct CommandPaletteSheetView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    struct PaletteAction: Identifiable {
        let id: String
        let label: String
        let category: String
        let shortcut: String?
        let run: () -> Void
    }

    @State private var query = ""

    private var actions: [PaletteAction] {
        var list: [PaletteAction] = [
            PaletteAction(id: "v0", label: "View: Live Activity Monitor", category: "View", shortcut: "⌘1") { store.activeView = .live },
            PaletteAction(id: "v1", label: "View: Git History (Standard Graph)", category: "View", shortcut: "⌘2") { store.activeView = .history },
            PaletteAction(id: "v1b", label: "View: Constellation (Visual Canvas)", category: "View", shortcut: "⌘3") { store.activeView = .constellation },
            PaletteAction(id: "v2", label: "View: Staging & Smart Buckets", category: "View", shortcut: "⌘4") { store.activeView = .staging },
            PaletteAction(id: "v3", label: "View: Block-Lego Conflict Resolver", category: "View", shortcut: "⌘5") { store.activeView = .conflicts },
            PaletteAction(id: "v4", label: "View: Visual Rebase & Smart Absorb", category: "View", shortcut: "⌘6") { store.activeView = .rebase },
            PaletteAction(id: "v5", label: "View: Worktree Orbit, Stacks & LFS", category: "View", shortcut: "⌘7") { store.activeView = .orbit },
            PaletteAction(id: "v6", label: "View: Bisect Detective & Archaeology", category: "View", shortcut: "⌘8") { store.activeView = .explore },
            PaletteAction(id: "expose", label: "Open Multi-Repo Exposé", category: "Workspace", shortcut: "⌘⇧O") { store.exposeOpen = true },
            PaletteAction(id: "tm", label: "Open Visual Time Machine", category: "Safety", shortcut: "⌘⇧T") { store.timeMachineOpen = true },
            PaletteAction(id: "zen", label: "Toggle Zen Diff Zoom", category: "View", shortcut: "⌘⇧Z") { store.zenDiff.toggle() },
            PaletteAction(id: "o-macro", label: "Constellation Orbit: Macro (Feature Capsules)", category: "Orbit", shortcut: nil) { store.zoomOrbit = .macro },
            PaletteAction(id: "o-std", label: "Constellation Orbit: Standard Rails", category: "Orbit", shortcut: nil) { store.zoomOrbit = .standard },
            PaletteAction(id: "o-micro", label: "Constellation Orbit: Micro (Metadata Cards)", category: "Orbit", shortcut: nil) { store.zoomOrbit = .micro },
            PaletteAction(id: "settings", label: "Open Settings (Git, Themes, Transparency & Modes)", category: "Settings", shortcut: "⌘,") { store.openSettings(tab: .appearance) },
            PaletteAction(id: "winter", label: store.settings.ambientEffect == .snowfall ? "Winter Mode: Turn Off" : "Winter Mode: Apply Full Theme", category: "Settings", shortcut: nil) {
                store.applyAmbientMode(store.settings.ambientEffect == .snowfall ? .none : .snowfall, applyFullPreset: true)
            },
            PaletteAction(id: "clone", label: "Clone URL or Initialize Repository", category: "Repo", shortcut: nil) { store.cloneInitOpen = true },
            PaletteAction(id: "doctor", label: "Open Git Doctor Diagnostics", category: "Tools", shortcut: nil) {
                store.doctorOpen = true
                store.refreshDoctor()
            },
            PaletteAction(id: "check-updates", label: "Check for Updates", category: "App", shortcut: nil) {
                Task { await store.checkForUpdates(manual: true) }
            },
        ]

        if let release = store.updateStatus.availableRelease {
            list.append(
                PaletteAction(id: "install-update", label: "Install Update v\(release.version) & Restart", category: "App", shortcut: nil) {
                    Task { await store.installAvailableUpdate() }
                }
            )
        }

        if let sum = store.summary {
            list.append(contentsOf: [
                PaletteAction(id: "ckpt", label: "Save Time Machine Checkpoint Now", category: "Safety", shortcut: nil) {
                    Task {
                        _ = try? await Task.detached {
                            try SnapshotStore.captureSnapshot(repoURL: URL(fileURLWithPath: sum.rootPath), actionLabel: "Manual checkpoint")
                        }.value
                        store.showToast(.success, "Saved Time Machine checkpoint")
                        await store.loadRepo(sum.rootPath)
                    }
                },
                PaletteAction(id: "fetch", label: "Fetch All Remotes (Prune)", category: "Sync", shortcut: nil) {
                    Task { await store.runMutation { try GitProcessRunner.shared.fetchRemote(repoURL: $0, remote: nil) } }
                },
                PaletteAction(id: "pull", label: "Pull Current Branch", category: "Sync", shortcut: nil) {
                    let rb = store.settings.defaultPullRebase
                    Task { await store.runMutation { try GitProcessRunner.shared.pullCurrent(repoURL: $0, rebase: rb) } }
                },
                PaletteAction(id: "push", label: "Push Current Branch", category: "Sync", shortcut: nil) {
                    Task { await store.runMutation { try GitProcessRunner.shared.pushCurrent(repoURL: $0, forceWithLease: false) } }
                },
                PaletteAction(id: "stage-safe", label: "Stage All Safe (Skip Quarantine)", category: "Staging", shortcut: nil) {
                    Task { await store.runMutation { try GitProcessRunner.shared.stageAllSafe(repoURL: $0) } }
                },
                PaletteAction(id: "unstage-all", label: "Unstage All Changes", category: "Staging", shortcut: nil) {
                    Task { await store.runMutation { try GitProcessRunner.shared.unstageAll(repoURL: $0) } }
                },
            ])
            for branch in sum.localBranches where !branch.isHead {
                list.append(PaletteAction(id: "co-\(branch.name)", label: "Checkout branch: \(branch.name)", category: "Checkout", shortcut: nil) {
                    Task { await store.runMutation { try GitProcessRunner.shared.checkoutBranch(repoURL: $0, branchName: branch.name) } }
                })
            }
        }
        return list
    }

    private var filtered: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return actions }
        return actions.filter { $0.label.lowercased().contains(q) || $0.category.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(appearance.accentColor)
                TextField("Type a command, view, or branch...", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                Button("Close") { store.commandPaletteOpen = false }
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(12)

            Divider()

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(filtered) { act in
                        Button {
                            store.commandPaletteOpen = false
                            act.run()
                        } label: {
                            HStack {
                                BadgePill(text: act.category, color: appearance.secondaryAccentColor)
                                Text(act.label)
                                    .font(.system(size: 12.5))
                                    .foregroundColor(appearance.textPrimaryColor)
                                Spacer()
                                if let sc = act.shortcut {
                                    Text(sc)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(appearance.textMutedColor)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                .help(store.tapeExpanded ? "Collapse git command log" : "Expand git command log")
                    }
                }
                .padding(8)
            }
        }
        .frame(width: 560, height: 420)
    }
}

// MARK: - Command Transparency Tape

struct CommandTapeView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
            HStack(spacing: 8) {
                Button {
                    store.tapeExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: store.tapeExpanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10))
                        Text("Command Transparency Tape (\(store.commandEvents.count))")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(appearance.textSecondaryColor)
                }
                .buttonStyle(.plain)
                .help(store.tapeExpanded ? "Collapse git command log" : "Expand git command log")

                if let latest = store.commandEvents.first {
                    Text("\(latest.program) \(latest.argsRedacted.joined(separator: " "))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(appearance.textMutedColor)
                        .lineLimit(1)
                    Spacer()
                    BadgePill(
                        text: "\(latest.durationMs)ms · exit \(latest.exitCode)",
                        color: latest.exitCode == 0 ? Color(hex: "#34D399") : Color(hex: "#F43F5E")
                    )
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(appearance.chromeColor)

            if store.tapeExpanded {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(store.commandEvents.prefix(40)) { ev in
                            HStack(spacing: 8) {
                                Text("\(ev.program) \(ev.argsRedacted.joined(separator: " "))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(appearance.textPrimaryColor)
                                    .lineLimit(1)
                                Spacer()
                                if !ev.outputPreview.isEmpty {
                                    Text(ev.outputPreview)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(appearance.textMutedColor)
                                        .lineLimit(1)
                                }
                                BadgePill(
                                    text: "\(ev.durationMs)ms (\(ev.exitCode))",
                                    color: ev.exitCode == 0 ? Color(hex: "#34D399") : Color(hex: "#F43F5E")
                                )
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .frame(height: 140)
                .background(appearance.obsidianColor)
            }
        }
    }
}

private extension GitCommandEvent {
    var outputPreview: String {
        stdoutPreview.isEmpty ? stderrPreview : stdoutPreview
    }
}
