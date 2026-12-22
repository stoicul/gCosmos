import SwiftUI
import gCosmosCore

struct LiveWorkspaceView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    private static let emeraldColor = Color(hex: "#34D399")
    private static let emeraldTint = Color(hex: "#10B981", alpha: 0.14)
    private static let emeraldStroke = Color(hex: "#10B981", alpha: 0.5)
    private static let roseColor = Color(hex: "#F43F5E")
    private static let skyColor = Color(hex: "#38BDF8")
    private static let amberColor = Color(hex: "#FBBF24")
    private static let violetColor = Color(hex: "#A855F7")
    private static let orangeColor = Color(hex: "#FB923C")

    private func splitRelativePath(_ path: String) -> (fileName: String, dirPath: String) {
        if let idx = path.lastIndex(of: "/") {
            let fileName = String(path[path.index(after: idx)...])
            let dirPath = String(path[..<idx])
            return (fileName.isEmpty ? path : fileName, dirPath)
        }
        return (path, "")
    }

    private func lastPathComponentFast(_ path: String) -> String {
        if let idx = path.lastIndex(of: "/") {
            let tail = String(path[path.index(after: idx)...])
            return tail.isEmpty ? path : tail
        }
        return path
    }

    var body: some View {
        VStack(spacing: 0) {
            if !store.zenDiff {
                activeCheckoutsStrip
            }

            HSplitView {
                if !store.zenDiff {
                    liveChangesAndTimelinePane
                        .frame(minWidth: 270, idealWidth: 350, maxWidth: 470, maxHeight: .infinity)
                        .clipped()
                }

                liveCodeDiffPane
                    .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activeWorktreeInfo: WorktreeInfo? {
        guard let root = store.activeProjectRoot else { return nil }
        let key = ThemeCatalog.normalizeProjectKey(root)
        let wts = store.worktreesByProject[key] ?? []
        switch store.currentProjectTab {
        case .main:
            return wts.first { $0.isMain }
        case .worktree(let p):
            return wts.first { ThemeCatalog.normalizeProjectKey($0.path) == ThemeCatalog.normalizeProjectKey(p) }
        case .pr:
            return nil
        }
    }

    private var matchingPrForHead: ForgePullRequest? {
        guard let root = store.activeProjectRoot, let head = store.summary?.headRef else { return nil }
        let prs = store.prsByProject[ThemeCatalog.normalizeProjectKey(root)] ?? []
        return prs.first { $0.headRef == head }
    }

    // MARK: - Compact Collapsible Active Checkouts Strip (Replaces Tall Side Rail)

    private var activeCheckoutsStrip: some View {
        let projectRoot = store.activeProjectRoot
        let projectKey = projectRoot.map { ThemeCatalog.normalizeProjectKey($0) }
        let allWorktrees = projectKey.flatMap { store.worktreesByProject[$0] } ?? []
        let now = Date()

        let visibleWorktrees = allWorktrees
            .filter { wt in
                guard let root = projectRoot else { return false }
                _ = root
                return store.isWorktreeActiveInLive(wt, root: projectRoot ?? "", now: now)
            }
            .sorted { a, b in
                let aLive = store.isWorktreeLive(a)
                let bLive = store.isWorktreeLive(b)
                if aLive != bLive { return aLive }
                let ad = store.effectiveActivityDate(for: a) ?? .distantPast
                let bd = store.effectiveActivityDate(for: b) ?? .distantPast
                if ad != bd { return ad > bd }
                if a.dirtyCount != b.dirtyCount { return a.dirtyCount > b.dirtyCount }
                return a.isMain && !b.isMain
            }

        let worktreeBranches = Set(allWorktrees.compactMap(\.branch))
        let allLocalBranches = store.summary?.localBranches ?? []
        let visibleBranches = allLocalBranches
            .filter { b in
                if worktreeBranches.contains(b.name) { return false }
                if store.showOlderInLive { return true }
                return b.isHead || store.isRecentEpoch(b.lastCommitEpoch, now: now)
            }
            .sorted { a, b in
                if a.isHead != b.isHead { return a.isHead }
                if a.lastCommitEpoch != b.lastCommitEpoch { return a.lastCommitEpoch > b.lastCommitEpoch }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }

        let hiddenWtsCount = max(0, allWorktrees.count - visibleWorktrees.count)
        let hiddenBranchCount = max(0, allLocalBranches.count - worktreeBranches.count - visibleBranches.count)
        let hiddenTotal = hiddenWtsCount + hiddenBranchCount

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    store.liveCheckoutsExpanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.liveCheckoutsExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(appearance.textMutedColor)
                        Text("ACTIVE CHECKOUTS")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.7)
                            .foregroundColor(appearance.textMutedColor)
                    }
                }
                .buttonStyle(.plain)
                .help(store.liveCheckoutsExpanded ? "Collapse active checkouts & branches strip" : "Expand active checkouts & branches strip")

                BadgePill(
                    text: "\(visibleWorktrees.count) WT",
                    color: Color(hex: "#A855F7")
                )
                .help("Active worktrees visible in this project")
                if !visibleBranches.isEmpty {
                    BadgePill(
                        text: "\(visibleBranches.count) BR",
                        color: appearance.secondaryAccentColor
                    )
                    .help("Recently active local branches")
                }

                if !store.liveCheckoutsExpanded {
                    let curLabel = store.summary?.headRef ?? "Detached"
                    BadgePill(text: curLabel, color: appearance.accentColor, maxWidth: 160)
                }

                Spacer()

                if let target = store.recentActivityTarget {
                    Button {
                        store.selectProjectTab(
                            projectRoot: target.projectRoot,
                            tab: target.isMain ? .main : .worktree(path: target.worktreePath)
                        )
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(hex: "#34D399"))
                                .frame(width: 6, height: 6)
                            Text("Active: \(target.label)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(Color(hex: "#34D399"))
                                .lineLimit(1)
                                .frame(maxWidth: 190, alignment: .leading)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(Color(hex: "#34D399"))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(hex: "#10B981", alpha: 0.14)))
                        .overlay(Capsule().stroke(Color(hex: "#10B981", alpha: 0.5), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Jump to actively changing project & worktree")
                }

                Button {
                    store.liveFollowEnabled.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(store.liveFollowEnabled ? Color(hex: "#34D399") : appearance.textMutedColor)
                            .frame(width: 6, height: 6)
                        Text("Live Follow")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(store.liveFollowEnabled ? Color(hex: "#34D399") : appearance.textSecondaryColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(store.liveFollowEnabled ? Color(hex: "#10B981", alpha: 0.14) : appearance.elevatedColor)
                    )
                    .overlay(
                        Capsule()
                            .stroke(store.liveFollowEnabled ? Color(hex: "#10B981", alpha: 0.5) : appearance.borderSubtleColor, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help(store.liveFollowEnabled
                    ? "Live Follow ON: Automatically focuses & refreshes worktrees when modified in an editor or terminal"
                    : "Live Follow OFF: Click to automatically follow active worktree changes")

                Button {
                    store.showOlderInLive.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.showOlderInLive ? "clock.fill" : "clock")
                            .font(.system(size: 9.5))
                        Text(
                            store.showOlderInLive
                                ? "Showing all ages"
                                : (hiddenTotal > 0 ? "Show older >2d (\(hiddenTotal))" : "Only ≤2d")
                        )
                        .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(store.showOlderInLive ? appearance.accentColor : appearance.textSecondaryColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(store.showOlderInLive ? appearance.accentColor.opacity(0.16) : appearance.elevatedColor))
                    .overlay(Capsule().stroke(store.showOlderInLive ? appearance.accentColor.opacity(0.5) : appearance.borderSubtleColor, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Include worktrees, branches, and projects untouched for more than 2 days")
            }

            if store.liveCheckoutsExpanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if let root = projectRoot {
                            ForEach(visibleWorktrees) { wt in
                                liveCheckoutWorktreePill(root: root, wt: wt)
                            }
                        }

                        if !visibleWorktrees.isEmpty && !visibleBranches.isEmpty {
                            Rectangle()
                                .fill(appearance.borderSubtleColor)
                                .frame(width: 1, height: 18)
                                .padding(.horizontal, 2)
                        }

                        ForEach(visibleBranches.prefix(16)) { branch in
                            liveActiveBranchPill(projectRoot: projectRoot, branch: branch)
                        }

                        if visibleWorktrees.isEmpty && visibleBranches.isEmpty {
                            Text("No worktrees or branches modified in the last 2 days.")
                                .font(.system(size: 11))
                                .foregroundColor(appearance.textMutedColor)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(appearance.chromeColor)
        .overlay(alignment: .bottom) {
            Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
        }
    }

    @ViewBuilder
    private func liveCheckoutWorktreePill(root: String, wt: WorktreeInfo) -> some View {
        let isSelected: Bool = {
            if wt.isMain {
                if case .main = store.currentProjectTab { return true }
                return false
            }
            if case .worktree(let p) = store.currentProjectTab {
                return ThemeCatalog.normalizeProjectKey(p) == ThemeCatalog.normalizeProjectKey(wt.path)
            }
            return false
        }()
        let label = wt.branch ?? lastPathComponentFast(wt.path)
        let isLive = store.isWorktreeLive(wt)
        let ageDate = store.effectiveActivityDate(for: wt)

        HStack(spacing: 5) {
            if isLive {
                Circle()
                    .fill(Color(hex: "#34D399"))
                    .frame(width: 6, height: 6)
            } else {
                Image(systemName: wt.isMain ? "house.fill" : "square.stack.3d.up")
                    .font(.system(size: 9.5))
                    .foregroundColor(wt.isMain ? appearance.accentColor : Color(hex: "#A855F7"))
            }

            Text(label)
                .font(.system(size: 11, weight: (isSelected || isLive) ? .bold : .medium))
                .foregroundColor(appearance.textPrimaryColor)
                .lineLimit(1)
                .frame(maxWidth: 160, alignment: .leading)

            if wt.dirtyCount > 0 {
                Text("\(wt.dirtyCount)M")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(hex: "#FB923C"))
            }

            if let ageDate {
                LiveElapsedText(
                    date: ageDate,
                    ticker: store.clockTicker,
                    color: appearance.textMutedColor
                )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? appearance.elevatedColor : appearance.panelColor.opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(
                    isSelected
                        ? (isLive ? Color(hex: "#34D399") : Color(hex: "#A855F7"))
                        : (isLive ? Color(hex: "#34D399").opacity(0.45) : appearance.borderSubtleColor),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .help("\(wt.path)\nClick to focus worktree")
        .onTapGesture {
            store.selectProjectTab(projectRoot: root, tab: wt.isMain ? .main : .worktree(path: wt.path))
        }
        .contextMenu {
            Button("Open in Terminal") {
                _ = try? GitProcessRunner.shared.openExternalApp(target: wt.path, mode: store.settings.preferredTerminal.rawValue)
            }
            Button("Open in Finder") {
                _ = try? GitProcessRunner.shared.openExternalApp(target: wt.path, mode: "finder")
            }
            if !wt.isMain {
                Divider()
                Button("Remove Worktree", role: .destructive) {
                    Task {
                        await store.runMutation { repoURL in
                            try GitProcessRunner.shared.removeWorktree(repoURL: repoURL, worktreePath: wt.path, force: false)
                        }
                        await store.refreshProjectWorktrees(root)
                        if isSelected {
                            store.selectProjectTab(projectRoot: root, tab: .main)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func liveActiveBranchPill(projectRoot: String?, branch: BranchRef) -> some View {
        let ageDate = branch.lastCommitEpoch > 0
            ? Date(timeIntervalSince1970: TimeInterval(branch.lastCommitEpoch))
            : nil
        let isRecent = store.isRecentEpoch(branch.lastCommitEpoch)
        let isBranchLive = branch.isHead && (activeWorktreeInfo.map { store.isWorktreeLive($0) } ?? false)

        HStack(spacing: 4) {
            if isBranchLive {
                Circle()
                    .fill(Color(hex: "#34D399"))
                    .frame(width: 6, height: 6)
            } else {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 9.5))
                    .foregroundColor(branch.isHead ? appearance.accentColor : appearance.textSecondaryColor)
            }
            Text(branch.name)
                .font(.system(size: 11, weight: (branch.isHead || isBranchLive) ? .bold : .regular))
                .foregroundColor((branch.isHead || isBranchLive) ? appearance.textPrimaryColor : appearance.textSecondaryColor)
                .lineLimit(1)
                .frame(maxWidth: 140, alignment: .leading)
            if let ageDate {
                LiveElapsedText(
                    date: ageDate,
                    ticker: store.clockTicker,
                    color: isRecent ? Self.emeraldColor : appearance.textMutedColor
                )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isBranchLive ? Color(hex: "#10B981", alpha: 0.14) : (branch.isHead ? appearance.elevatedColor : appearance.panelColor.opacity(0.45)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(
                    isBranchLive
                        ? Color(hex: "#34D399").opacity(0.75)
                        : (branch.isHead ? appearance.accentColor.opacity(0.55) : appearance.borderSubtleColor.opacity(0.75)),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .help(branch.isHead ? "Current branch (\(branch.name))" : "Click to checkout \(branch.name) · Right-click to open in new worktree")
        .onTapGesture {
            guard !branch.isHead else { return }
            Task {
                await store.runMutation { repoURL in
                    try GitProcessRunner.shared.checkoutBranch(repoURL: repoURL, branchName: branch.name)
                }
            }
        }
        .contextMenu {
            if !branch.isHead, let root = projectRoot {
                Button("Open in New Worktree") {
                    let slug = branch.name
                        .replacingOccurrences(of: "[^a-zA-Z0-9_-]+", with: "-", options: .regularExpression)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                    let wtPath = "\(root)-\(slug.isEmpty ? "wt" : slug)"
                    Task {
                        let ok = await store.runMutation { repoURL in
                            try GitProcessRunner.shared.addWorktree(repoURL: repoURL, worktreePath: wtPath, branch: branch.name, createNew: false, startPoint: nil)
                        }
                        if ok {
                            await store.refreshProjectWorktrees(root)
                            store.selectProjectTab(projectRoot: root, tab: .worktree(path: wtPath))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Center Pane: Status + Live Changed Files + Activity Timeline

    private var liveChangesAndTimelinePane: some View {
        let isLive = activeWorktreeInfo.map { store.isWorktreeLive($0) } ?? false
        let activeDate = activeWorktreeInfo.flatMap { store.effectiveActivityDate(for: $0) }
        let checkoutPath = store.summary?.rootPath ?? store.activeProjectRoot
        let now = Date()
        let visibleEvents = store.showOlderInLive
            ? store.liveEvents
            : store.liveEvents.filter { now.timeIntervalSince($0.timestamp) <= ObservatoryStore.liveRecencyWindowSeconds }

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isLive ? Self.emeraldColor : appearance.accentColor)
                        .frame(width: 8, height: 8)
                    Text(store.summary?.headRef ?? "Detached HEAD")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(appearance.textPrimaryColor)
                        .lineLimit(1)
                    Spacer()
                    if isLive {
                        BadgePill(text: "LIVE", color: Self.emeraldColor)
                    } else if let activeDate {
                        LiveElapsedText(
                            date: activeDate,
                            ticker: store.clockTicker,
                            includeAgo: true,
                            font: .system(size: 10.5, weight: .semibold, design: .monospaced),
                            color: appearance.textSecondaryColor
                        )
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(appearance.textSecondaryColor.opacity(0.14)))
                        .overlay(Capsule().stroke(appearance.textSecondaryColor.opacity(0.35), lineWidth: 1))
                    } else {
                        BadgePill(text: "IDLE", color: appearance.textSecondaryColor)
                    }
                }

                if let checkoutPath {
                    Text(checkoutPath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(appearance.textMutedColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack(spacing: 6) {
                    if let checkoutPath {
                        CosmosButton(title: "Terminal", icon: "terminal", appearance: appearance, compact: true) {
                            _ = try? GitProcessRunner.shared.openExternalApp(
                                target: checkoutPath,
                                mode: store.settings.preferredTerminal.rawValue
                            )
                        }
                        .help("Open this checkout in external terminal")
                    }

                    CosmosButton(title: "Staging (\(store.workingTree.count))", icon: "tray.and.arrow.up", appearance: appearance, compact: true) {
                        store.activeView = .staging
                    }
                    .help("Open Staging Workbench (⌘4)")

                    if let pr = matchingPrForHead, let root = store.activeProjectRoot {
                        CosmosButton(title: "PR #\(pr.number)", icon: "arrow.triangle.pull", appearance: appearance, compact: true) {
                            store.selectProjectTab(projectRoot: root, tab: .pr(number: pr.number))
                        }
                        .help("Open PR #\(pr.number) workspace")
                    }
                    Spacer()
                }
            }
            .padding(10)
            .background(appearance.panelColor)
            .overlay(alignment: .bottom) {
                Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            SectionHeaderLabel(title: "Live Changed Files (\(store.workingTree.count))", appearance: appearance)
                            Spacer()
                            if let diff = store.activeWorkingDiff {
                                BadgePill(text: "+\(diff.additions) -\(diff.deletions)", color: Color(hex: "#34D399"))
                            }
                        }

                        if store.workingTree.isEmpty {
                            let allRows = store.layout?.rows ?? []
                            let recCommits = allRows.filter {
                                store.showOlderInLive || store.isRecentEpoch($0.commit.timestampEpoch)
                            }.prefix(5)
                            let shownCommits: [GraphRow] = recCommits.isEmpty
                                ? Array(allRows.prefix(1))
                                : Array(recCommits)
                            let net = store.branchNetSummary

                            if net == nil && shownCommits.isEmpty {
                                CosmosCard(appearance: appearance) {
                                    Text("Working tree is clean — watching for live file changes...")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(appearance.textMutedColor)
                                }
                            } else {
                                // Segmented Switch: Overall Branch Final Diff (Default) vs By Commit
                                if let net {
                                    HStack(spacing: 4) {
                                        Button {
                                            store.liveSummaryMode = .overall
                                        } label: {
                                            HStack(spacing: 4) {
                                                Text("Overall (\(net.files.count))")
                                                    .font(.system(size: 10.5, weight: .semibold))
                                            }
                                            .foregroundColor(store.liveSummaryMode == .overall ? appearance.accentColor : appearance.textSecondaryColor)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(store.liveSummaryMode == .overall ? appearance.accentColor.opacity(0.16) : appearance.panelColor))
                                            .overlay(Capsule().stroke(store.liveSummaryMode == .overall ? appearance.accentColor.opacity(0.55) : appearance.borderSubtleColor, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            store.liveSummaryMode = .perCommit
                                        } label: {
                                            Text("By Commit")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundColor(store.liveSummaryMode == .perCommit ? appearance.accentColor : appearance.textSecondaryColor)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(store.liveSummaryMode == .perCommit ? appearance.accentColor.opacity(0.16) : appearance.panelColor))
                                                .overlay(Capsule().stroke(store.liveSummaryMode == .perCommit ? appearance.accentColor.opacity(0.55) : appearance.borderSubtleColor, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)

                                        Spacer()
                                        Text("+\(net.totalAdditions) -\(net.totalDeletions)")
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundColor(Color(hex: "#34D399"))
                                    }

                                    if store.liveSummaryMode == .overall {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(spacing: 6) {
                                                SectionHeaderLabel(
                                                    title: "Final Diff vs \(net.baseRef) (\(net.commitCount) commit\(net.commitCount == 1 ? "" : "s"))",
                                                    appearance: appearance
                                                )
                                                Spacer()
                                            }
                                            LazyVStack(alignment: .leading, spacing: 5) {
                                                ForEach(net.files) { f in
                                                    liveCommitFileRow(oid: nil, file: f, isOverall: true)
                                                }
                                            }
                                        }
                                    }
                                }

                                if store.liveSummaryMode == .perCommit || net == nil {
                                    if let detail = store.commitDetail, detail.commit.oid == store.selectedCommitOid {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack {
                                                SectionHeaderLabel(
                                                    title: "Commit Files (\(detail.files.count)) · \(detail.commit.shortOid)",
                                                    appearance: appearance
                                                )
                                                Spacer()
                                                if let diff = store.commitFileDiff {
                                                    BadgePill(text: "+\(diff.additions) -\(diff.deletions)", color: Color(hex: "#34D399"))
                                                }
                                            }
                                            LazyVStack(alignment: .leading, spacing: 5) {
                                                ForEach(detail.files) { f in
                                                    liveCommitFileRow(oid: detail.commit.oid, file: f, isOverall: false)
                                                }
                                            }
                                        }
                                    }
                                }

                                if !shownCommits.isEmpty {
                                    CosmosCard(appearance: appearance) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text("RECENT COMMITS")
                                                    .font(.system(size: 9.5, weight: .bold))
                                                    .tracking(0.6)
                                                    .foregroundColor(appearance.textMutedColor)
                                                Spacer()
                                                Text("Click to inspect single commit")
                                                    .font(.system(size: 9.5))
                                                    .foregroundColor(appearance.textMutedColor)
                                            }
                                            ForEach(shownCommits) { row in
                                                let isCommitSelected = store.liveSummaryMode == .perCommit && store.selectedCommitOid == row.commit.oid
                                                HStack(spacing: 6) {
                                                    Text(row.commit.shortOid)
                                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                        .foregroundColor(isCommitSelected ? appearance.accentColor : appearance.secondaryAccentColor)
                                                    Text(row.commit.summary)
                                                        .font(.system(size: 11, weight: isCommitSelected ? .semibold : .regular))
                                                        .foregroundColor(isCommitSelected ? appearance.textPrimaryColor : appearance.textSecondaryColor)
                                                        .lineLimit(1)
                                                    Spacer()
                                                    LiveElapsedText(
                                                        date: Date(timeIntervalSince1970: TimeInterval(row.commit.timestampEpoch)),
                                                        ticker: store.clockTicker,
                                                        color: appearance.textMutedColor
                                                    )
                                                }
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 4)
                                                .background(RoundedRectangle(cornerRadius: 5).fill(isCommitSelected ? appearance.elevatedColor : Color.clear))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 5)
                                                        .stroke(isCommitSelected ? appearance.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
                                                )
                                                .contentShape(Rectangle())
                                                .onTapGesture {
                                                    store.liveSummaryMode = .perCommit
                                                    store.selectCommit(row.commit.oid)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(store.workingTree) { file in
                                    liveFileRow(file: file)
                                }
                            }
                        }
                    }

                    Divider().overlay(appearance.borderSubtleColor)

                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeaderLabel(title: "Live Activity (\(visibleEvents.count))", appearance: appearance)

                        if visibleEvents.isEmpty {
                            Text("Activity across local worktrees, editors, and terminals (new worktrees, edits, commits, branch switches) will stream here live.")
                                .font(.system(size: 11))
                                .foregroundColor(appearance.textMutedColor)
                                .padding(.vertical, 4)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(visibleEvents) { ev in
                                    liveEventRow(ev: ev)
                                }
                            }
                        }
                    }
                }
                .padding(10)
            }
            .background(appearance.obsidianColor)
        }
    }

    @ViewBuilder
    private func liveFileRow(file: WorkingTreeFile) -> some View {
        let isSelected = store.selectedWorkingFile?.path == file.path && store.selectedWorkingFile?.staged == file.staged
        let checkoutRoot = store.summary?.rootPath ?? store.activeProjectRoot
        let isFileLive = store.isFileLive(checkoutRoot: checkoutRoot, filePath: file.path)
        let (fileName, dirPath) = splitRelativePath(file.path)

        HStack(spacing: 7) {
            BadgePill(text: statusCode(file.status), color: statusColor(file.status))
            VStack(alignment: .leading, spacing: 1) {
                Text(fileName)
                    .font(.system(size: 11.5, weight: (isSelected || isFileLive) ? .bold : .medium, design: .monospaced))
                    .foregroundColor(appearance.textPrimaryColor)
                    .lineLimit(1)
                if !dirPath.isEmpty && dirPath != "." {
                    Text(dirPath)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(appearance.textMutedColor)
                        .lineLimit(1)
                }
            }
            Spacer()
            if isFileLive {
                BadgePill(text: "LIVE", color: Self.emeraldColor)
            } else if let fileDate = store.fileActivityDate(checkoutRoot: checkoutRoot, filePath: file.path) {
                LiveElapsedText(
                    date: fileDate,
                    ticker: store.clockTicker,
                    includeAgo: true,
                    color: appearance.textMutedColor
                )
            }
            if file.staged {
                BadgePill(text: "Staged", color: Self.emeraldColor)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    isFileLive
                        ? Color(hex: "#10B981", alpha: isSelected ? 0.18 : 0.10)
                        : (isSelected ? appearance.elevatedColor : appearance.panelColor.opacity(0.6))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isFileLive
                        ? Color(hex: "#34D399").opacity(isSelected ? 0.9 : 0.6)
                        : (isSelected ? appearance.accentColor.opacity(0.65) : appearance.borderSubtleColor.opacity(0.5)),
                    lineWidth: isFileLive ? 1.25 : 1
                )
        )
        .contentShape(Rectangle())
        .help("\(file.path)\nClick to inspect diff · Double-click to open full file")
        .onTapGesture(count: 2) {
            store.selectedWorkingFile = file
            store.openWorkingFileFullModal(file: file)
        }
        .onTapGesture {
            store.selectedWorkingFile = file
            if let root = store.summary?.rootPath {
                Task { await store.loadWorkingDiff(repoPath: root, file: file) }
            }
        }
        .contextMenu {
            Button("View Full File with Changes...") {
                store.selectedWorkingFile = file
                store.openWorkingFileFullModal(file: file)
            }
            Button("Inspect Diff") {
                store.selectedWorkingFile = file
                if let root = store.summary?.rootPath {
                    Task { await store.loadWorkingDiff(repoPath: root, file: file) }
                }
            }
            Divider()
            Button("Copy File Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.path, forType: .string)
            }
        }
    }

    @ViewBuilder
    private func liveCommitFileRow(oid: String?, file: CommitChangedFile, isOverall: Bool) -> some View {
        let isSelected = isOverall
            ? store.branchFileDiff?.path == file.path
            : store.commitFileDiff?.path == file.path
        let (fileName, dirPath) = splitRelativePath(file.path)
        let badgeChar = String(file.status.prefix(1)).uppercased()
        let badgeColor: Color = {
            switch badgeChar {
            case "A": return Self.emeraldColor
            case "D": return Self.roseColor
            case "R": return Self.skyColor
            default: return Self.amberColor
            }
        }()

        HStack(spacing: 7) {
            BadgePill(text: badgeChar.isEmpty ? "M" : badgeChar, color: badgeColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(fileName)
                    .font(.system(size: 11.5, weight: isSelected ? .bold : .medium, design: .monospaced))
                    .foregroundColor(appearance.textPrimaryColor)
                    .lineLimit(1)
                if !dirPath.isEmpty && dirPath != "." {
                    Text(dirPath)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(appearance.textMutedColor)
                        .lineLimit(1)
                }
            }
            Spacer()
            HStack(spacing: 4) {
                if file.additions > 0 {
                    Text("+\(file.additions)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(Color(hex: "#34D399"))
                }
                if file.deletions > 0 {
                    Text("-\(file.deletions)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(Color(hex: "#F43F5E"))
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? appearance.elevatedColor : appearance.panelColor.opacity(0.6)))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? appearance.accentColor.opacity(0.65) : appearance.borderSubtleColor.opacity(0.5), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .help("\(file.path)\nClick to inspect diff · Double-click to open full file")
        .onTapGesture(count: 2) {
            if isOverall {
                store.openBranchFileFullModal(filePath: file.path)
            } else if let oid {
                store.openCommitFileFullModal(oid: oid, filePath: file.path)
            }
        }
        .onTapGesture {
            if isOverall {
                store.inspectBranchFile(file.path)
            } else if let oid {
                store.inspectCommitFile(oid: oid, filePath: file.path)
            }
        }
        .contextMenu {
            if isOverall {
                Button("View Full File with Changes...") {
                    store.openBranchFileFullModal(filePath: file.path)
                }
                Button("Inspect Diff") {
                    store.inspectBranchFile(file.path)
                }
                Divider()
            } else if let oid {
                Button("View Full File with Changes...") {
                    store.openCommitFileFullModal(oid: oid, filePath: file.path)
                }
                Button("Inspect Diff") {
                    store.inspectCommitFile(oid: oid, filePath: file.path)
                }
                Divider()
            }
            Button("Copy File Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.path, forType: .string)
            }
        }
    }

    @ViewBuilder
    private func liveEventRow(ev: LiveActivityEvent) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: eventIcon(ev.kind))
                .font(.system(size: 11))
                .foregroundColor(eventColor(ev.kind))
                .padding(.top, 2)
                .help(eventHelpText(ev.kind))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if !ev.projectName.isEmpty {
                        Text(ev.projectName)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(appearance.accentColor)
                            .lineLimit(1)
                    }
                    Text(ev.worktreeLabel)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(appearance.textPrimaryColor)
                        .lineLimit(1)
                    Spacer()
                    Text(ev.timestamp.formatted(date: .omitted, time: .standard))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(appearance.textMutedColor)
                }
                Text(ev.summary)
                    .font(.system(size: 11))
                    .foregroundColor(appearance.textSecondaryColor)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(appearance.panelColor.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(appearance.borderSubtleColor.opacity(0.45), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture {
            let targetProj = ev.projectRoot.isEmpty ? store.activeProjectRoot : ev.projectRoot
            if let root = targetProj {
                store.selectProjectTab(projectRoot: root, tab: ev.isMain ? .main : .worktree(path: ev.worktreePath))
            }
        }
    }

    // MARK: - Right Pane: Live Code Diff

    private var liveCodeDiffPane: some View {
        VStack(spacing: 0) {
            if let img = store.activeImageDiff {
                ImageDiffViewerView(image: img, appearance: appearance)
            } else if let diff = store.activeWorkingDiff {
                VStack(spacing: 0) {
                    if !diff.staged, let file = store.selectedWorkingFile {
                        HStack {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#34D399"))
                                .help("Uncommitted working-tree diff streaming live")
                            Text("Streaming Live Diff")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(hex: "#34D399"))
                            Spacer()
                            CosmosButton(title: "Stage File", icon: "plus", appearance: appearance, primary: true, compact: true) {
                                Task {
                                    await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.stageFiles(repoURL: repoURL, paths: [file.path])
                                    }
                                }
                            }
                            .help("Stage this file (git add)")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(hex: "#10B981", alpha: 0.1))
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
                        }
                    }

                    DiffViewerView(
                        diff: diff,
                        mode: $store.diffViewMode,
                        zenDiff: $store.zenDiff,
                        monoFontSize: store.settings.monoFontSize,
                        appearance: appearance,
                        canStage: false
                    )
                }
            } else if store.liveSummaryMode == .overall, let bDiff = store.branchFileDiff {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.system(size: 11))
                            .foregroundColor(appearance.accentColor)
                        if let net = store.branchNetSummary {
                            BadgePill(text: "vs \(net.baseRef)", color: appearance.accentColor)
                            Text("Overall Branch Diff (\(net.commitCount) commit\(net.commitCount == 1 ? "" : "s"))")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(1)
                        } else {
                            Text("Overall Branch Diff")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                        }
                        Spacer()
                        Text("+\(bDiff.additions) -\(bDiff.deletions)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(hex: "#34D399"))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(appearance.accentColor.opacity(0.1))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
                    }

                    DiffViewerView(
                        diff: bDiff,
                        mode: $store.diffViewMode,
                        zenDiff: $store.zenDiff,
                        monoFontSize: store.settings.monoFontSize,
                        appearance: appearance,
                        canStage: false
                    )
                }
            } else if let cDiff = store.commitFileDiff,
                      let detail = store.commitDetail,
                      detail.commit.oid == store.selectedCommitOid,
                      detail.files.contains(where: { $0.path == cDiff.path }) {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(appearance.accentColor)
                        if let detail = store.commitDetail {
                            BadgePill(text: detail.commit.shortOid, color: appearance.accentColor)
                            Text(detail.commit.summary)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(1)
                        } else {
                            Text("Committed Diff")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                        }
                        Spacer()
                        Text("+\(cDiff.additions) -\(cDiff.deletions)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(hex: "#34D399"))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(appearance.accentColor.opacity(0.1))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
                    }

                    DiffViewerView(
                        diff: cDiff,
                        mode: $store.diffViewMode,
                        zenDiff: $store.zenDiff,
                        monoFontSize: store.settings.monoFontSize,
                        appearance: appearance,
                        canStage: false
                    )
                }
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 28))
                        .foregroundColor(Color(hex: "#34D399").opacity(0.75))
                    Text("Live Code View Ready")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(appearance.textPrimaryColor)
                    Text("Select a modified file on the left, or start editing in any worktree or terminal — live diffs stream here automatically.")
                        .font(.system(size: 12))
                        .foregroundColor(appearance.textMutedColor)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                }
                .padding(24)
                Spacer()
            }
        }
        .background(appearance.obsidianColor)
    }

    private func statusCode(_ s: FileStatusKind) -> String {
        switch s {
        case .modified: return "M"
        case .added: return "A"
        case .deleted: return "D"
        case .renamed: return "R"
        case .untracked: return "?"
        case .conflicted: return "!"
        }
    }

    private func statusColor(_ s: FileStatusKind) -> Color {
        switch s {
        case .modified: return Self.amberColor
        case .added: return Self.emeraldColor
        case .deleted: return Self.roseColor
        case .renamed: return Self.skyColor
        case .untracked: return Self.violetColor
        case .conflicted: return Self.roseColor
        }
    }

    private func eventIcon(_ kind: LiveEventKind) -> String {
        switch kind {
        case .worktreeCreated: return "square.stack.3d.up.fill"
        case .filesChanged: return "pencil.and.outline"
        case .commitLanded: return "checkmark.circle.fill"
        case .branchSwitched: return "arrow.triangle.branch"
        case .prUpdated: return "arrow.triangle.pull"
        }
    }

    private func eventHelpText(_ kind: LiveEventKind) -> String {
        switch kind {
        case .worktreeCreated: return "New worktree detected"
        case .filesChanged: return "Working-tree file modification"
        case .commitLanded: return "New commit landed"
        case .branchSwitched: return "Branch switched"
        case .prUpdated: return "Pull request updated"
        }
    }

    private func eventColor(_ kind: LiveEventKind) -> Color {
        switch kind {
        case .worktreeCreated: return Self.violetColor
        case .filesChanged: return Self.amberColor
        case .commitLanded: return Self.emeraldColor
        case .branchSwitched: return Self.skyColor
        case .prUpdated: return Color(hex: "#10B981")
        }
    }
}
