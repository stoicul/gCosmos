import SwiftUI
import gCosmosCore

struct ProjectTabBarView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var addingWt = false
    @State private var wtBranch = ""
    @State private var wtPath = ""
    @State private var creatingWt = false

    @State private var prPopoverOpen = false
    @State private var prSearch = ""

    var body: some View {
        if let root = store.activeProjectRoot {
            let key = ThemeCatalog.normalizeProjectKey(root)
            let repoName = store.workspaceRepos.first { ThemeCatalog.normalizeProjectKey($0.rootPath) == key }?.repoName
                ?? URL(fileURLWithPath: root).lastPathComponent
            let allWts = store.worktreesByProject[key] ?? []
            let linkedWts = allWts.filter { !$0.isMain }
            let mainWt = allWts.first { $0.isMain }
            let prs = store.prsByProject[key] ?? []
            let prLoading = store.prLoadingByProject[key] ?? false
            let currentTab = store.currentProjectTab
            let mainBranch: String = {
                if case .main = currentTab {
                    return store.summary?.headRef ?? mainWt?.branch ?? "main"
                }
                return mainWt?.branch ?? "main"
            }()

            let isMain: Bool = {
                if case .main = currentTab { return true }
                return false
            }()

            let activeWt: WorktreeInfo? = {
                if case .worktree(let p) = currentTab {
                    return linkedWts.first {
                        ThemeCatalog.normalizeProjectKey($0.path) == ThemeCatalog.normalizeProjectKey(p)
                    }
                }
                return nil
            }()

            let activePr: ForgePullRequest? = {
                if case .pr(let num) = currentTab {
                    return prs.first { $0.number == num }
                }
                return nil
            }()

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    // 1. Main Repository Tab
                    Button {
                        store.selectProjectTab(projectRoot: root, tab: .main)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(appearance.accentColor)
                                .frame(width: 7, height: 7)
                            Text(repoName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(1)
                            BadgePill(text: mainBranch, color: appearance.accentColor, maxWidth: 180)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isMain ? appearance.elevatedColor : appearance.panelColor.opacity(0.6))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isMain ? appearance.accentColor : appearance.borderSubtleColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Switch to main repository checkout (\(root))")

                    // 2. Active Worktree or PR Context Chip (only when viewing one)
                    if let wt = activeWt {
                        let wtLabel = wt.branch ?? URL(fileURLWithPath: wt.path).lastPathComponent
                        HStack(spacing: 5) {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "#A855F7"))
                            Text("WT: \(wtLabel)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(1)
                                .frame(maxWidth: 200, alignment: .leading)
                            Button {
                                _ = try? GitProcessRunner.shared.openExternalApp(target: wt.path, mode: store.settings.preferredTerminal.rawValue)
                            } label: {
                                Image(systemName: "terminal")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(appearance.textSecondaryColor)
                            }
                            .buttonStyle(.plain)
                            .help("Open worktree in terminal")

                            Button {
                                store.selectProjectTab(projectRoot: root, tab: .main)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(appearance.textMutedColor)
                            }
                            .buttonStyle(.plain)
                            .help("Return to main repository")
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(appearance.elevatedColor))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#A855F7"), lineWidth: 1))
                    } else if let pr = activePr {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(checkColor(pr.checksState))
                                .frame(width: 6, height: 6)
                            Image(systemName: "arrow.triangle.pull")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "#34D399"))
                            Text("#\(pr.number) \(pr.title)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(1)
                                .frame(maxWidth: 220, alignment: .leading)
                            Button {
                                store.selectProjectTab(projectRoot: root, tab: .main)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(appearance.textMutedColor)
                            }
                            .buttonStyle(.plain)
                            .help("Return to main repository")
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(appearance.elevatedColor))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#34D399"), lineWidth: 1))
                    }

                    // 3. Grouped Pull Requests Dropdown Pill
                    Button {
                        prPopoverOpen.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.pull")
                                .font(.system(size: 10.5))
                                .foregroundColor(Color(hex: "#34D399"))
                            Text("PRs")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(appearance.textPrimaryColor)
                            BadgePill(text: prLoading ? "…" : "\(prs.count)", color: Color(hex: "#34D399"))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundColor(appearance.textMutedColor)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(prPopoverOpen ? appearance.elevatedColor : appearance.panelColor.opacity(0.65))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(activePr != nil || prPopoverOpen ? Color(hex: "#34D399").opacity(0.75) : appearance.borderSubtleColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Browse & switch open Pull Requests")
                    .popover(isPresented: $prPopoverOpen, arrowEdge: .bottom) {
                        prsPopover(root: root, prs: prs, activePr: activePr, prLoading: prLoading)
                    }

                    Spacer(minLength: 4)

                    // 4. Right Actions (New Worktree + Theme)
                    HStack(spacing: 5) {
                        CosmosButton(
                            title: "Worktree",
                            icon: "plus",
                            appearance: appearance,
                            active: addingWt,
                            compact: true
                        ) {
                            if !addingWt {
                                wtPath = "\(root)-wt"
                            }
                            addingWt.toggle()
                        }
                        .help("Create a new linked worktree")

                        CosmosIconButton(
                            icon: "paintpalette",
                            appearance: appearance,
                            color: appearance.hasProjectOverride ? appearance.accentColor : nil,
                            size: 24,
                            bordered: false,
                            helpText: "Customize Project Theme & Colors"
                        ) {
                            store.openSettings(tab: .projects, focusProject: root)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(appearance.chromeColor)

                if addingWt {
                    HStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up")
                            .foregroundColor(Color(hex: "#A855F7"))
                        Text("New Worktree:")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(appearance.textSecondaryColor)
                        CosmosTextField(placeholder: "Branch (e.g. feat/new-ui)", text: $wtBranch, appearance: appearance)
                            .frame(width: 190)
                            .onChange(of: wtBranch) { newVal in
                                let slug = newVal.trimmingCharacters(in: .whitespaces)
                                    .replacingOccurrences(of: "[^a-zA-Z0-9_-]+", with: "-", options: .regularExpression)
                                    .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                                if !slug.isEmpty {
                                    wtPath = "\(root)-\(slug)"
                                }
                            }
                        CosmosTextField(placeholder: "Worktree folder path", text: $wtPath, appearance: appearance, monospaced: true)
                        CosmosButton(
                            title: "Create & Open",
                            appearance: appearance,
                            primary: true,
                            compact: true,
                            disabled: creatingWt || wtBranch.trimmingCharacters(in: .whitespaces).isEmpty
                        ) {
                            let branch = wtBranch.trimmingCharacters(in: .whitespaces)
                            let path = wtPath.trimmingCharacters(in: .whitespaces)
                            guard !branch.isEmpty, !path.isEmpty else { return }
                            creatingWt = true
                            Task {
                                let ok = await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.addWorktree(repoURL: repoURL, worktreePath: path, branch: branch, createNew: true, startPoint: nil)
                                }
                                creatingWt = false
                                if ok {
                                    wtBranch = ""
                                    addingWt = false
                                    await store.refreshProjectWorktrees(root)
                                    store.selectProjectTab(projectRoot: root, tab: .worktree(path: path))
                                }
                            }
                        }
                        CosmosButton(title: "Cancel", appearance: appearance, compact: true) { addingWt = false }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(appearance.elevatedColor)
                }

                Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
            }
        }
    }

    // MARK: - Grouped PRs Popover

    private func prsPopover(root: String, prs: [ForgePullRequest], activePr: ForgePullRequest?, prLoading: Bool) -> some View {
        let q = prSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = prs.filter { pr in
            guard !q.isEmpty else { return true }
            return "#\(pr.number)".contains(q)
                || pr.title.lowercased().contains(q)
                || pr.author.lowercased().contains(q)
                || pr.headRef.lowercased().contains(q)
        }
        let readyPrs = filtered.filter { !$0.isDraft }
        let draftPrs = filtered.filter { $0.isDraft }

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "arrow.triangle.pull")
                    .foregroundColor(Color(hex: "#34D399"))
                Text("Pull Requests (\(prs.count))")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                Button {
                    Task { await store.refreshProjectPrs(root) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(prLoading)
                .help("Refresh Pull Requests")
            }

            CosmosTextField(placeholder: "Filter by #number, title, author...", text: $prSearch, appearance: appearance, icon: "magnifyingglass")

            if filtered.isEmpty {
                Text(prs.isEmpty ? "No open pull requests found." : "No PRs match \"\(prSearch)\".")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .padding(.vertical, 12)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !readyPrs.isEmpty {
                            prGroupSection(title: "READY FOR REVIEW (\(readyPrs.count))", items: readyPrs, root: root, activePr: activePr)
                        }
                        if !draftPrs.isEmpty {
                            prGroupSection(title: "DRAFTS (\(draftPrs.count))", items: draftPrs, root: root, activePr: activePr)
                        }
                    }
                }
                .frame(maxHeight: 360)
            }
        }
        .padding(12)
        .frame(width: 390)
    }

    @ViewBuilder
    private func prGroupSection(title: String, items: [ForgePullRequest], root: String, activePr: ForgePullRequest?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.6)
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)

            ForEach(items) { pr in
                let isSelected = activePr?.number == pr.number
                HStack(alignment: .top, spacing: 7) {
                    Circle()
                        .fill(checkColor(pr.checksState))
                        .frame(width: 7, height: 7)
                        .padding(.top, 4)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text("#\(pr.number)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(Color(hex: "#34D399"))
                            Text(pr.title)
                                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                                .lineLimit(1)
                        }
                        HStack(spacing: 6) {
                            Text(pr.headRef)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            if !pr.author.isEmpty {
                                Text("· @\(pr.author)")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color(hex: "#10B981", alpha: 0.16) : Color.clear))
                .contentShape(Rectangle())
                .onTapGesture {
                    prPopoverOpen = false
                    store.selectProjectTab(projectRoot: root, tab: .pr(number: pr.number))
                }
            }
        }
    }

    private func checkColor(_ checksState: String) -> Color {
        let s = checksState.uppercased()
        if s.contains("FAIL") || s.contains("ERROR") || s.contains("CANCEL") { return Color(hex: "#F43F5E") }
        if s.contains("PEND") || s.contains("PROGRESS") || s.contains("QUEUE") { return Color(hex: "#FBBF24") }
        if s.contains("SUCCESS") || s.contains("PASS") { return Color(hex: "#34D399") }
        return Color(hex: "#64748B")
    }
}
