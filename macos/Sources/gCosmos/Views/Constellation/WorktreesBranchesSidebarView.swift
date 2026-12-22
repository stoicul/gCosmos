import SwiftUI
import gCosmosCore

struct WorktreesBranchesSidebarView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance
    var showStashesAndTags: Bool = true

    @State private var branchFilter = ""
    @State private var worktreesExpanded = true
    @State private var newBranchOpen = false
    @State private var newBranchName = ""
    @State private var newStashOpen = false
    @State private var newStashMsg = ""
    @State private var newTagOpen = false
    @State private var newTagName = ""

    var body: some View {
        let projectRoot = store.activeProjectRoot
        let projectKey = projectRoot.map { ThemeCatalog.normalizeProjectKey($0) }
        let allWorktrees = projectKey.flatMap { store.worktreesByProject[$0] } ?? []
        let linkedWorktrees = allWorktrees.filter { !$0.isMain }
        let worktreeByBranch: [String: WorktreeInfo] = Dictionary(
            linkedWorktrees.compactMap { wt in
                guard let b = wt.branch, !b.isEmpty else { return nil }
                return (b, wt)
            },
            uniquingKeysWith: { first, _ in first }
        )
        let allBranches = store.summary?.localBranches ?? []
        let qFilter = branchFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if (allBranches.count + linkedWorktrees.count) > 6 {
                    CosmosTextField(
                        placeholder: "Filter branches & worktrees...",
                        text: $branchFilter,
                        appearance: appearance,
                        icon: "magnifyingglass"
                    )
                }

                if let root = projectRoot, allWorktrees.count > 1 {
                    worktreesSection(root: root, allWorktrees: allWorktrees, qFilter: qFilter)
                    Divider().overlay(appearance.borderSubtleColor)
                }

                branchesSection(
                    projectRoot: projectRoot,
                    allBranches: allBranches,
                    worktreeByBranch: worktreeByBranch,
                    qFilter: qFilter
                )

                if showStashesAndTags {
                    Divider().overlay(appearance.borderSubtleColor)
                    stashesSection()
                    Divider().overlay(appearance.borderSubtleColor)
                    tagsSection()
                }
            }
            .padding(10)
        }
        .background(appearance.panelColor)
        .overlay(alignment: .trailing) {
            Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
        }
    }

    @ViewBuilder
    private func worktreesSection(root: String, allWorktrees: [WorktreeInfo], qFilter: String) -> some View {
        let filteredWts = allWorktrees
            .filter { wt in
                guard !qFilter.isEmpty else { return true }
                let label = (wt.branch ?? URL(fileURLWithPath: wt.path).lastPathComponent).lowercased()
                return label.contains(qFilter) || wt.path.lowercased().contains(qFilter)
            }
            .sorted { a, b in
                let aLive = store.isWorktreeLive(a)
                let bLive = store.isWorktreeLive(b)
                if aLive != bLive { return aLive }
                if aLive && bLive {
                    let ad = store.effectiveActivityDate(for: a) ?? .distantPast
                    let bd = store.effectiveActivityDate(for: b) ?? .distantPast
                    if ad != bd { return ad > bd }
                }
                if a.isMain != b.isMain { return a.isMain }
                return (a.branch ?? a.path).localizedCaseInsensitiveCompare(b.branch ?? b.path) == .orderedAscending
            }

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: (worktreesExpanded || !qFilter.isEmpty) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(appearance.textMutedColor)
                SectionHeaderLabel(title: "Worktrees (\(allWorktrees.count))", appearance: appearance)
                Spacer()
                let liveCount = allWorktrees.filter { store.isWorktreeLive($0) }.count
                if liveCount > 0 {
                    BadgePill(text: "\(liveCount) LIVE", color: Color(hex: "#34D399"))
                } else if let hottest = store.pickMostActiveWorktree(from: allWorktrees),
                          let actDate = store.effectiveActivityDate(for: hottest) {
                    LiveElapsedText(
                        date: actDate,
                        ticker: store.clockTicker,
                        includeAgo: true,
                        color: appearance.textMutedColor
                    )
                }
            }
            .contentShape(Rectangle())
            .help(worktreesExpanded ? "Collapse worktrees list" : "Expand worktrees list")
            .onTapGesture { worktreesExpanded.toggle() }

            if worktreesExpanded || !qFilter.isEmpty {
                ForEach(filteredWts) { wt in
                    worktreeRow(root: root, wt: wt)
                }
            }
        }
    }

    @ViewBuilder
    private func worktreeRow(root: String, wt: WorktreeInfo) -> some View {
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
        let wtLabel = wt.branch ?? URL(fileURLWithPath: wt.path).lastPathComponent
        let isLive = store.isWorktreeLive(wt)

        HStack(spacing: 6) {
            if isLive {
                Circle()
                    .fill(Color(hex: "#34D399"))
                    .frame(width: 7, height: 7)
            } else {
                Image(systemName: wt.isMain ? "house.fill" : "square.stack.3d.up")
                    .font(.system(size: 10))
                    .foregroundColor(wt.isMain ? appearance.accentColor : Color(hex: "#A855F7"))
            }
            Text(wtLabel)
                .font(.system(size: 11.5, weight: (isSelected || isLive) ? .bold : .regular))
                .foregroundColor((isSelected || isLive) ? appearance.textPrimaryColor : appearance.textSecondaryColor)
                .lineLimit(1)
            Spacer(minLength: 4)
            if wt.dirtyCount > 0 {
                BadgePill(text: "\(wt.dirtyCount)M", color: Color(hex: "#FB923C"))
            }
            if isLive {
                BadgePill(text: "LIVE", color: Color(hex: "#34D399"))
            } else {
                if let wtDate = store.effectiveActivityDate(for: wt) {
                    LiveElapsedText(
                        date: wtDate,
                        ticker: store.clockTicker,
                        color: appearance.textMutedColor
                    )
                }
                if wt.isMain {
                    BadgePill(text: "MAIN", color: appearance.accentColor)
                } else if wt.branch == nil {
                    BadgePill(text: "DETACHED", color: Color(hex: "#FBBF24"))
                } else {
                    BadgePill(text: "WT", color: Color(hex: "#A855F7"))
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isLive ? Color(hex: "#10B981", alpha: isSelected ? 0.16 : 0.10) : (isSelected ? appearance.elevatedColor : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isLive
                        ? Color(hex: "#34D399").opacity(isSelected ? 0.9 : 0.55)
                        : (isSelected
                            ? (wt.isMain ? appearance.accentColor.opacity(0.55) : Color(hex: "#A855F7").opacity(0.55))
                            : Color.clear),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .help("\(wt.path)\nClick to switch checkout · Right-click for Terminal / Remove")
        .onTapGesture {
            if wt.isMain {
                store.selectProjectTab(projectRoot: root, tab: .main)
            } else {
                store.selectProjectTab(projectRoot: root, tab: .worktree(path: wt.path))
            }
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
    private func branchesSection(
        projectRoot: String?,
        allBranches: [BranchRef],
        worktreeByBranch: [String: WorktreeInfo],
        qFilter: String
    ) -> some View {
        let sortedBranches = allBranches
            .filter { qFilter.isEmpty || $0.name.lowercased().contains(qFilter) }
            .sorted { a, b in
                if a.isHead != b.isHead { return a.isHead }
                let aWt = worktreeByBranch[a.name] != nil
                let bWt = worktreeByBranch[b.name] != nil
                if aWt != bWt { return aWt }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionHeaderLabel(title: "Local Branches (\(allBranches.count))", appearance: appearance)
                Spacer()
                Button {
                    newBranchOpen.toggle()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11))
                        .foregroundColor(appearance.textSecondaryColor)
                }
                .buttonStyle(.plain)
                .help("New Branch")
            }

            if newBranchOpen {
                HStack(spacing: 4) {
                    CosmosTextField(placeholder: "feat/new-branch", text: $newBranchName, appearance: appearance)
                    CosmosButton(title: "Create", appearance: appearance, primary: true, compact: true) {
                        let name = newBranchName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        Task {
                            let ok = await store.runMutation { repoURL in
                                try GitProcessRunner.shared.createBranch(repoURL: repoURL, name: name, startPoint: nil, checkout: true)
                            }
                            if ok {
                                newBranchName = ""
                                newBranchOpen = false
                            }
                        }
                    }
                }
            }

            ForEach(sortedBranches) { branch in
                branchRow(projectRoot: projectRoot, branch: branch, linkedWt: worktreeByBranch[branch.name])
            }
        }
    }

    @ViewBuilder
    private func branchRow(projectRoot: String?, branch: BranchRef, linkedWt: WorktreeInfo?) -> some View {
        let isLive = linkedWt.map { store.isWorktreeLive($0) } ?? false
        HStack(spacing: 6) {
            if isLive {
                Circle()
                    .fill(Color(hex: "#34D399"))
                    .frame(width: 6, height: 6)
            } else {
                Image(systemName: linkedWt != nil ? "square.stack.3d.up" : "arrow.triangle.branch")
                    .font(.system(size: 10.5))
                    .foregroundColor(
                        branch.isHead
                            ? appearance.accentColor
                            : linkedWt != nil ? Color(hex: "#A855F7") : appearance.textSecondaryColor
                    )
            }
            Text(branch.name)
                .font(.system(size: 11.5, weight: (branch.isHead || isLive) ? .bold : .regular))
                .foregroundColor((branch.isHead || isLive) ? appearance.textPrimaryColor : appearance.textSecondaryColor)
                .lineLimit(1)
            Spacer(minLength: 4)
            if isLive {
                BadgePill(text: "LIVE", color: Color(hex: "#34D399"))
            } else if let wt = linkedWt, let wtDate = store.effectiveActivityDate(for: wt) {
                LiveElapsedText(
                    date: wtDate,
                    ticker: store.clockTicker,
                    color: appearance.textMutedColor
                )
            } else if branch.lastCommitEpoch > 0 {
                LiveElapsedText(
                    date: Date(timeIntervalSince1970: TimeInterval(branch.lastCommitEpoch)),
                    ticker: store.clockTicker,
                    color: appearance.textMutedColor
                )
            }
            if branch.isHead {
                BadgePill(text: "HEAD", color: appearance.accentColor)
            } else if linkedWt != nil {
                BadgePill(text: "WT", color: Color(hex: "#A855F7"))
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isLive ? Color(hex: "#10B981", alpha: 0.11) : (branch.isHead ? appearance.elevatedColor : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isLive
                        ? Color(hex: "#34D399").opacity(0.6)
                        : (branch.isHead ? appearance.accentColor.opacity(0.45) : Color.clear),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .help(branchTooltip(branch: branch, linkedWt: linkedWt))
        .onTapGesture {
            handleBranchTap(projectRoot: projectRoot, branch: branch, linkedWt: linkedWt)
        }
        .contextMenu {
            branchContextMenu(projectRoot: projectRoot, branch: branch, linkedWt: linkedWt)
        }
    }

    private func branchTooltip(branch: BranchRef, linkedWt: WorktreeInfo?) -> String {
        if branch.isHead {
            return "Current branch (\(branch.name))"
        }
        if let linkedWt {
            return "Checked out in worktree \(linkedWt.path) · Click to switch to worktree"
        }
        return "Click to checkout \(branch.name) · Right-click for New Worktree / Merge / Delete"
    }

    private func handleBranchTap(projectRoot: String?, branch: BranchRef, linkedWt: WorktreeInfo?) {
        if branch.isHead { return }
        if let wt = linkedWt, let root = projectRoot {
            store.selectProjectTab(projectRoot: root, tab: .worktree(path: wt.path))
        } else {
            Task {
                await store.runMutation { repoURL in
                    try GitProcessRunner.shared.checkoutBranch(repoURL: repoURL, branchName: branch.name)
                }
            }
        }
    }

    @ViewBuilder
    private func branchContextMenu(projectRoot: String?, branch: BranchRef, linkedWt: WorktreeInfo?) -> some View {
        if let wt = linkedWt, let root = projectRoot {
            Button("Switch to Worktree") {
                store.selectProjectTab(projectRoot: root, tab: .worktree(path: wt.path))
            }
            Button("Open Worktree in Terminal") {
                _ = try? GitProcessRunner.shared.openExternalApp(target: wt.path, mode: store.settings.preferredTerminal.rawValue)
            }
            Button("Merge \(branch.name) into HEAD") {
                Task {
                    await store.runMutation { repoURL in
                        try GitProcessRunner.shared.mergeBranch(repoURL: repoURL, sourceRef: branch.name)
                    }
                }
            }
        } else if !branch.isHead {
            Button("Checkout \(branch.name)") {
                Task {
                    await store.runMutation { repoURL in
                        try GitProcessRunner.shared.checkoutBranch(repoURL: repoURL, branchName: branch.name)
                    }
                }
            }
            if let root = projectRoot {
                Button("Open in New Worktree") {
                    openBranchInNewWorktree(root: root, branchName: branch.name)
                }
            }
            Button("Merge \(branch.name) into HEAD") {
                Task {
                    await store.runMutation { repoURL in
                        try GitProcessRunner.shared.mergeBranch(repoURL: repoURL, sourceRef: branch.name)
                    }
                }
            }
            Divider()
            Button("Delete \(branch.name)", role: .destructive) {
                Task {
                    await store.runMutation { repoURL in
                        try GitProcessRunner.shared.deleteBranch(repoURL: repoURL, name: branch.name, force: false)
                    }
                }
            }
        }
    }

    private func openBranchInNewWorktree(root: String, branchName: String) {
        let slug = branchName
            .replacingOccurrences(of: "[^a-zA-Z0-9_-]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let wtPath = "\(root)-\(slug.isEmpty ? "wt" : slug)"
        Task {
            let ok = await store.runMutation { repoURL in
                try GitProcessRunner.shared.addWorktree(repoURL: repoURL, worktreePath: wtPath, branch: branchName, createNew: false, startPoint: nil)
            }
            if ok {
                await store.refreshProjectWorktrees(root)
                store.selectProjectTab(projectRoot: root, tab: .worktree(path: wtPath))
            }
        }
    }

    @ViewBuilder
    private func stashesSection() -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionHeaderLabel(title: "Stashes (\(store.stashes.count))", appearance: appearance)
                Spacer()
                Button {
                    newStashOpen.toggle()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11))
                        .foregroundColor(appearance.textSecondaryColor)
                }
                .buttonStyle(.plain)
                .help("Create Stash")
            }

            if newStashOpen {
                HStack(spacing: 4) {
                    CosmosTextField(placeholder: "Stash message", text: $newStashMsg, appearance: appearance)
                    CosmosButton(title: "Stash", appearance: appearance, primary: true, compact: true) {
                        let msg = newStashMsg.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task {
                            let ok = await store.runMutation { repoURL in
                                try GitProcessRunner.shared.createStash(repoURL: repoURL, message: msg.isEmpty ? nil : msg, includeUntracked: true)
                            }
                            if ok {
                                newStashMsg = ""
                                newStashOpen = false
                            }
                        }
                    }
                }
            }

            ForEach(store.stashes) { stash in
                HStack(spacing: 6) {
                    Image(systemName: "archivebox")
                        .font(.system(size: 10.5))
                        .foregroundColor(appearance.secondaryAccentColor)
                    Text(stash.message)
                        .font(.system(size: 11.5))
                        .foregroundColor(appearance.textPrimaryColor)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        Task {
                            await store.runMutation { repoURL in
                                try GitProcessRunner.shared.applyStash(repoURL: repoURL, stashRef: stash.reference, pop: true)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 10))
                            .foregroundColor(appearance.textSecondaryColor)
                    }
                    .buttonStyle(.plain)
                    .help("Pop \(stash.reference)")

                    Button {
                        Task {
                            await store.runMutation { repoURL in
                                try GitProcessRunner.shared.dropStash(repoURL: repoURL, stashRef: stash.reference)
                            }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: "#F43F5E"))
                    }
                    .buttonStyle(.plain)
                    .help("Drop \(stash.reference)")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder
    private func tagsSection() -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionHeaderLabel(title: "Tags (\(store.summary?.tags.count ?? 0))", appearance: appearance)
                Spacer()
                Button {
                    newTagOpen.toggle()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11))
                        .foregroundColor(appearance.textSecondaryColor)
                }
                .buttonStyle(.plain)
                .help("Tag selected commit")
            }

            if newTagOpen {
                HStack(spacing: 4) {
                    CosmosTextField(placeholder: "v0.3.0", text: $newTagName, appearance: appearance)
                    CosmosButton(title: "Tag", appearance: appearance, primary: true, compact: true) {
                        let name = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        let target = store.selectedCommitOid
                        Task {
                            let ok = await store.runMutation { repoURL in
                                try GitProcessRunner.shared.createTag(repoURL: repoURL, name: name, targetOid: target, message: nil)
                            }
                            if ok {
                                newTagName = ""
                                newTagOpen = false
                            }
                        }
                    }
                }
            }

            ForEach((store.summary?.tags ?? []).prefix(16)) { tag in
                HStack(spacing: 6) {
                    Image(systemName: "tag")
                        .font(.system(size: 10))
                        .foregroundColor(appearance.secondaryAccentColor)
                    Text(tag.name)
                        .font(.system(size: 11.5))
                        .foregroundColor(appearance.textPrimaryColor)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        Task {
                            await store.runMutation { repoURL in
                                try GitProcessRunner.shared.deleteTag(repoURL: repoURL, name: tag.name)
                            }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: "#F43F5E"))
                    }
                    .buttonStyle(.plain)
                    .help("Delete tag \(tag.name)")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
    }
}
