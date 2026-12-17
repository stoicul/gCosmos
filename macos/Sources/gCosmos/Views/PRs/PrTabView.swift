import SwiftUI
import gCosmosCore

struct PrTabView: View {
    @ObservedObject var store: ObservatoryStore
    let projectRoot: String
    let appearance: EffectiveAppearance

    @State private var selectedFile: String?
    @State private var actionBusy = false
    @State private var prDryRun: DryRunPreview?

    var body: some View {
        let pr = store.activePrDetail?.pr ?? store.activePrSummary
        let files = store.activePrDetail?.files ?? []
        let checks = store.activePrDetail?.checks ?? []

        if let pr {
            VStack(spacing: 0) {
                // Header card
                CosmosCard(appearance: appearance, padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.triangle.pull")
                                .foregroundColor(Color(hex: "#34D399"))
                            Text("#\(pr.number) \(pr.title)")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(2)
                            BadgePill(text: pr.isDraft ? "DRAFT" : pr.state, color: pr.isDraft ? Color(hex: "#A855F7") : Color(hex: "#34D399"))
                            if !pr.reviewDecision.isEmpty {
                                BadgePill(text: pr.reviewDecision, color: appearance.accentColor)
                            }
                            Spacer()

                            CosmosButton(title: "Checkout Branch", icon: "arrow.triangle.branch", appearance: appearance, primary: true, compact: true, disabled: actionBusy) {
                                actionBusy = true
                                Task {
                                    let ok = await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.checkoutPr(repoURL: repoURL, prNumber: pr.number, headRef: pr.headRef)
                                    }
                                    actionBusy = false
                                    if ok {
                                        store.selectProjectTab(projectRoot: projectRoot, tab: .main)
                                    }
                                }
                            }

                            CosmosButton(title: "Open in Worktree Tab", icon: "square.stack.3d.up", appearance: appearance, compact: true, disabled: actionBusy) {
                                actionBusy = true
                                let targetWt = "\(projectRoot)-pr-\(pr.number)"
                                Task {
                                    let ok = await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.openPrWorktree(repoURL: repoURL, prNumber: pr.number, headRef: pr.headRef, worktreePath: targetWt)
                                    }
                                    actionBusy = false
                                    if ok {
                                        await store.refreshProjectWorktrees(projectRoot)
                                        store.selectProjectTab(projectRoot: projectRoot, tab: .worktree(path: targetWt))
                                    }
                                }
                            }

                            if !pr.baseRef.isEmpty && !pr.headRef.isEmpty {
                                CosmosButton(title: "Dry-Run Merge", icon: "arrow.triangle.merge", appearance: appearance, compact: true, disabled: actionBusy) {
                                    actionBusy = true
                                    Task {
                                        if let (preview, ev) = try? await Task.detached(operation: {
                                            try GitProcessRunner.shared.dryRunMergeTree(repoURL: URL(fileURLWithPath: projectRoot), baseRef: pr.baseRef, headRef: pr.headRef)
                                        }).value {
                                            store.appendCommandEvent(ev)
                                            prDryRun = preview
                                        }
                                        actionBusy = false
                                    }
                                }
                            }

                            if !pr.url.isEmpty {
                                CosmosButton(title: "Browser", icon: "safari", appearance: appearance, compact: true) {
                                    _ = try? GitProcessRunner.shared.openExternalApp(target: pr.url, mode: "url")
                                }
                            }

                            CosmosIconButton(icon: "arrow.clockwise", appearance: appearance, disabled: store.prDetailLoading, helpText: "Reload PR details") {
                                Task { await store.loadPrWorkspace(projectRoot: projectRoot, prNumber: pr.number) }
                            }
                        }

                        HStack(spacing: 12) {
                            Text("Author: @\(pr.author.isEmpty ? "unknown" : pr.author)")
                                .font(.system(size: 11.5))
                                .foregroundColor(appearance.textSecondaryColor)
                            Text("\(pr.headRef) → \(pr.baseRef.isEmpty ? "main" : pr.baseRef)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(appearance.textPrimaryColor)
                            Text("+\(pr.additions) -\(pr.deletions) (\(max(Int(pr.changedFiles), files.count)) files)")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(Color(hex: "#34D399"))
                            if let dry = prDryRun {
                                switch dry.outcome {
                                case .cleanMerge:
                                    BadgePill(text: "Clean Merge (\(dry.durationMs)ms)", color: Color(hex: "#34D399"))
                                case .conflicts(let paths, _):
                                    BadgePill(text: "\(paths.count) Conflicts", color: Color(hex: "#F43F5E"))
                                case .unsupported(let r):
                                    BadgePill(text: r, color: Color(hex: "#FBBF24"))
                                case .error(let msg):
                                    BadgePill(text: msg, color: Color(hex: "#F43F5E"))
                                }
                            }
                            Spacer()
                        }
                    }
                }
                .padding(10)
                .background(appearance.panelColor)

                HSplitView {
                    if !store.zenDiff {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                if !pr.body.isEmpty {
                                    CosmosCard(appearance: appearance) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            SectionHeaderLabel(title: "Description", appearance: appearance)
                                            Text(pr.body)
                                                .font(.system(size: 12))
                                                .foregroundColor(appearance.textSecondaryColor)
                                                .textSelection(.enabled)
                                        }
                                    }
                                }

                                CosmosCard(appearance: appearance) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            SectionHeaderLabel(title: "Checks (\(checks.count))", appearance: appearance)
                                            Spacer()
                                            BadgePill(text: pr.checksState, color: appearance.secondaryAccentColor)
                                        }
                                        if checks.isEmpty {
                                            Text("No CI checks reported for this PR.")
                                                .font(.system(size: 11.5))
                                                .foregroundColor(appearance.textMutedColor)
                                        } else {
                                            ForEach(checks) { chk in
                                                HStack {
                                                    Text(chk.name)
                                                        .font(.system(size: 11.5))
                                                        .foregroundColor(appearance.textPrimaryColor)
                                                        .lineLimit(1)
                                                    Spacer()
                                                    BadgePill(text: chk.conclusion.isEmpty ? (chk.status.isEmpty ? "pending" : chk.status) : chk.conclusion)
                                                }
                                            }
                                        }
                                    }
                                }

                                CosmosCard(appearance: appearance) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        SectionHeaderLabel(title: "Changed Files (\(files.count))", appearance: appearance)
                                        if store.prDetailLoading && files.isEmpty {
                                            Text("Loading PR files...")
                                                .font(.system(size: 11.5))
                                                .foregroundColor(appearance.textMutedColor)
                                        } else if files.isEmpty {
                                            Text("No changed files loaded (ensure `gh` CLI is authenticated).")
                                                .font(.system(size: 11.5))
                                                .foregroundColor(appearance.textMutedColor)
                                        } else {
                                            ForEach(files) { file in
                                                let active = selectedFile == file.path || (selectedFile == nil && files.first?.path == file.path)
                                                HStack {
                                                    Text(file.path)
                                                        .font(.system(size: 11.5, design: .monospaced))
                                                        .foregroundColor(appearance.textPrimaryColor)
                                                        .lineLimit(1)
                                                    Spacer()
                                                    Text("+\(file.additions) -\(file.deletions)")
                                                        .font(.system(size: 10.5, design: .monospaced))
                                                        .foregroundColor(Color(hex: "#34D399"))
                                                }
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 5)
                                                .background(RoundedRectangle(cornerRadius: 5).fill(active ? appearance.elevatedColor : Color.clear))
                                                .contentShape(Rectangle())
                                                .onTapGesture {
                                                    selectedFile = file.path
                                                    Task {
                                                        if let (diff, ev) = try? await Task.detached(operation: {
                                                            try GitProcessRunner.shared.getPrFileDiff(repoURL: URL(fileURLWithPath: projectRoot), prNumber: pr.number, filePath: file.path)
                                                        }).value {
                                                            store.appendCommandEvent(ev)
                                                            store.activePrFileDiff = diff
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 10)
                        }
                        .frame(minWidth: 280, idealWidth: 340, maxWidth: 440, maxHeight: .infinity)
                        .background(appearance.panelColor)
                    }

                    DiffViewerView(
                        diff: store.activePrFileDiff,
                        mode: $store.diffViewMode,
                        zenDiff: $store.zenDiff,
                        monoFontSize: store.settings.monoFontSize,
                        appearance: appearance,
                        canStage: false
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            VStack {
                Spacer()
                Text("Select an open PR tab or click PRs refresh to inspect pull request changes.")
                    .font(.system(size: 13))
                    .foregroundColor(appearance.textMutedColor)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
