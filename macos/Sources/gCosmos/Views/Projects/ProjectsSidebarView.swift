import AppKit
import SwiftUI
import gCosmosCore

struct ProjectsSidebarView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var filterText = ""
    @State private var rescanning = false
    @State private var palettePopoverRepo: RepoSummary?

    private func filteredRepos(in folder: WorkspaceFolder) -> [RepoSummary] {
        let list = store.reposByFolderId[folder.id] ?? []
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [RepoSummary]
        if q.isEmpty {
            if store.activeView == .live && !store.showOlderInLive {
                base = list.filter { store.isRepoActiveInLive($0) }
            } else {
                base = list
            }
        } else {
            base = list.filter { repo in
                repo.repoName.lowercased().contains(q)
                    || (repo.headRef ?? "").lowercased().contains(q)
                    || repo.rootPath.lowercased().contains(q)
                    || folder.name.lowercased().contains(q)
            }
        }
        if store.activeView == .live {
            return base.sorted { a, b in
                let aLive = store.isProjectLive(a.rootPath)
                let bLive = store.isProjectLive(b.rootPath)
                if aLive != bLive { return aLive }
                let ad = store.effectiveProjectActivityDate(a) ?? .distantPast
                let bd = store.effectiveProjectActivityDate(b) ?? .distantPast
                if ad != bd { return ad > bd }
                return a.repoName.localizedCaseInsensitiveCompare(b.repoName) == .orderedAscending
            }
        }
        return base
    }

    private func relativeSubpath(repo: RepoSummary, folder: WorkspaceFolder) -> String? {
        let base = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
        guard repo.rootPath.hasPrefix(base) else { return nil }
        let rel = String(repo.rootPath.dropFirst(base.count))
        let comps = rel.split(separator: "/").map(String.init)
        guard comps.count > 1 else { return nil }
        return comps.dropLast().joined(separator: "/")
    }

    var body: some View {
        if store.settings.sidebarCollapsed {
            collapsedRail
        } else {
            expandedSidebar
        }
    }

    private var collapsedRail: some View {
        VStack(spacing: 8) {
            Button {
                store.toggleSidebarCollapsed()
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 13))
                    .foregroundColor(appearance.textSecondaryColor)
            }
            .buttonStyle(.plain)
            .help("Expand Projects Sidebar (⌘B)")
            .padding(.top, 10)

            Divider().overlay(appearance.borderSubtleColor)

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.workspaceRepos) { repo in
                        let key = ThemeCatalog.normalizeProjectKey(repo.rootPath)
                        let isActive = store.activeProjectRoot.map { ThemeCatalog.normalizeProjectKey($0) == key } ?? false
                        let resolved = ThemeCatalog.resolveEffectiveAppearance(settings: store.settings, projectRoot: repo.rootPath)

                        Button {
                            store.selectProject(repo.rootPath)
                        } label: {
                            VStack(spacing: 2) {
                                Circle()
                                    .fill(resolved.accentColor)
                                    .frame(width: 7, height: 7)
                                Text(String(repo.repoName.prefix(2)).uppercased())
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(appearance.textPrimaryColor)
                            }
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(isActive ? appearance.elevatedColor : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(isActive ? resolved.accentColor : appearance.borderSubtleColor, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("\(repo.repoName) (\(repo.headRef ?? "detached"))")
                        .contextMenu {
                            Button("Customize Project Theme...") {
                                store.openSettings(tab: .projects, focusProject: repo.rootPath)
                            }
                        }
                    }
                }
                .padding(.horizontal, 5)
            }
        }
        .frame(width: 48)
        .frame(maxHeight: .infinity)
        .background(appearance.chromeColor)
        .overlay(alignment: .trailing) {
            Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
        }
    }

    private var expandedSidebar: some View {
        let isFiltering = !filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: 0) {
            // Header
            HStack(spacing: 5) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 12))
                    .foregroundColor(appearance.accentColor)
                Text("SPACES (\(store.workspaceRepos.count))")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.8)
                    .lineLimit(1)
                    .foregroundColor(appearance.textMutedColor)
                Spacer()
                Button {
                    addFolderViaPanel()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 11.5))
                        .foregroundColor(appearance.accentColor)
                }
                .buttonStyle(.plain)
                .help("Add Workspace Folder / Space")

                Button {
                    rescanning = true
                    Task {
                        await store.rescanWorkspace()
                        rescanning = false
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundColor(appearance.textSecondaryColor)
                }
                .buttonStyle(.plain)
                .disabled(rescanning)
                .help("Rescan all spaces")

                Button {
                    store.cloneInitOpen = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11))
                        .foregroundColor(appearance.textSecondaryColor)
                }
                .buttonStyle(.plain)
                .help("Clone or Initialize Repository")

                Button {
                    store.toggleSidebarCollapsed()
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12))
                        .foregroundColor(appearance.textSecondaryColor)
                }
                .buttonStyle(.plain)
                .help("Collapse Sidebar (⌘B)")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            // Search & Live Recency Filter Pill
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(appearance.textMutedColor)
                TextField("Filter projects...", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundColor(appearance.textPrimaryColor)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(appearance.borderSubtleColor, lineWidth: 1))
            .padding(.horizontal, 8)
            .padding(.bottom, store.activeView == .live ? 5 : 8)

            if store.activeView == .live {
                let totalCount = store.workspaceRepos.count
                let activeCount = store.workspaceRepos.filter { store.isRepoActiveInLive($0) }.count
                let hiddenCount = max(0, totalCount - activeCount)
                HStack(spacing: 6) {
                    Text(store.showOlderInLive ? "All repos (\(totalCount))" : "Active ≤ 2d (\(activeCount))")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(appearance.textMutedColor)
                    Spacer()
                    Button {
                        store.showOlderInLive.toggle()
                    } label: {
                        Text(store.showOlderInLive ? "Hide >2d" : (hiddenCount > 0 ? "+\(hiddenCount) older" : "Show >2d"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(store.showOlderInLive ? appearance.accentColor : appearance.textSecondaryColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(store.showOlderInLive ? appearance.accentColor.opacity(0.15) : appearance.elevatedColor))
                    }
                    .buttonStyle(.plain)
                    .help("Toggle projects and branches untouched for more than 2 days")
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 7)
            }

            Divider().overlay(appearance.borderSubtleColor)

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(store.settings.workspaceFolders) { folder in
                        let repos = filteredRepos(in: folder)
                        if store.activeView == .live && !store.showOlderInLive && !isFiltering && repos.isEmpty {
                            EmptyView()
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                            // Space / Folder Group Header
                            let isSpaceLive = store.isSpaceFolderLive(folder)
                            HStack(spacing: 5) {
                                Image(systemName: (folder.isCollapsed && !isFiltering) ? "chevron.right" : "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(appearance.textMutedColor)
                                    .frame(width: 10)
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(isSpaceLive ? Color(hex: "#34D399") : appearance.accentColor.opacity(0.85))
                                Text(folder.name)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(isSpaceLive ? Color(hex: "#34D399") : appearance.textSecondaryColor)
                                    .lineLimit(1)
                                Spacer()
                                if isSpaceLive {
                                    Circle()
                                        .fill(Color(hex: "#34D399"))
                                        .frame(width: 6, height: 6)
                                }
                                Text("\(repos.count)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(appearance.textMutedColor)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(isSpaceLive ? Color(hex: "#10B981", alpha: 0.11) : appearance.elevatedColor.opacity(0.45))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(isSpaceLive ? Color(hex: "#34D399").opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.toggleWorkspaceFolderCollapsed(id: folder.id)
                            }
                            .help("\(folder.path) (depth \(folder.maxDepth))")
                            .contextMenu {
                                Button("Rescan Spaces") {
                                    Task { await store.rescanWorkspace() }
                                }
                                Menu("Scan Depth (current: \(folder.maxDepth))") {
                                    ForEach(1...5, id: \.self) { depth in
                                        Button("\(depth) level\(depth > 1 ? "s" : "")") {
                                            store.updateWorkspaceFolder(id: folder.id, maxDepth: depth)
                                        }
                                    }
                                }
                                Button("Open Folder in Finder") {
                                    _ = try? GitProcessRunner.shared.openExternalApp(target: folder.path, mode: "finder")
                                }
                                Button("Manage Spaces in Settings...") {
                                    store.openSettings(tab: .git)
                                }
                                if store.settings.workspaceFolders.count > 1 {
                                    Divider()
                                    Button("Remove Space", role: .destructive) {
                                        store.removeWorkspaceFolder(id: folder.id)
                                    }
                                }
                            }

                            if !folder.isCollapsed || isFiltering {
                                if repos.isEmpty {
                                    Text("No repositories found")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(appearance.textMutedColor)
                                        .padding(.leading, 18)
                                        .padding(.vertical, 3)
                                } else {
                                    ForEach(repos) { repo in
                                        repoRow(repo: repo, folder: folder)
                                    }
                                }
                            }
                        }
                        }
                    }

                    Button {
                        addFolderViaPanel()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 11))
                            Text("Add Space / Folder...")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(appearance.textSecondaryColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 6).strokeBorder(appearance.borderSubtleColor, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                .padding(8)
            }
        }
        .frame(width: 215)
        .frame(maxHeight: .infinity)
        .background(appearance.chromeColor)
        .overlay(alignment: .trailing) {
            Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
        }
    }

    @ViewBuilder
    private func repoRow(repo: RepoSummary, folder: WorkspaceFolder) -> some View {
        let key = ThemeCatalog.normalizeProjectKey(repo.rootPath)
        let isActive = store.activeProjectRoot.map { ThemeCatalog.normalizeProjectKey($0) == key } ?? false
        let resolved = ThemeCatalog.resolveEffectiveAppearance(settings: store.settings, projectRoot: repo.rootPath)
        let prs = store.prsByProject[key] ?? []
        let wts = store.worktreesByProject[key] ?? []
        let dirty = repo.dirtyCount + repo.untrackedCount
        let isLiveRepo = store.isProjectLive(repo.rootPath)
        let sub = relativeSubpath(repo: repo, folder: folder)

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isLiveRepo ? Color(hex: "#34D399") : resolved.accentColor)
                    .frame(width: 7, height: 7)
                Text(repo.repoName)
                    .font(.system(size: 12, weight: (isActive || isLiveRepo) ? .bold : .medium))
                    .foregroundColor(appearance.textPrimaryColor)
                    .lineLimit(1)
                Spacer()
                if isLiveRepo {
                    BadgePill(text: "LIVE", color: Color(hex: "#34D399"))
                } else if let actDate = store.effectiveProjectActivityDate(repo) {
                    Text(store.elapsedString(from: actDate, now: store.liveClockNow))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundColor(appearance.textMutedColor)
                }
                if dirty > 0 {
                    BadgePill(text: "\(dirty)", color: Color(hex: "#FB923C"))
                }
                Button {
                    palettePopoverRepo = repo
                } label: {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 10.5))
                        .foregroundColor(resolved.hasProjectOverride ? resolved.accentColor : appearance.textMutedColor)
                }
                .buttonStyle(.plain)
                .help("Project Theme & Colors")
                .popover(isPresented: Binding(
                    get: { palettePopoverRepo?.rootPath == repo.rootPath },
                    set: { if !$0 { palettePopoverRepo = nil } }
                )) {
                    ProjectThemePopover(store: store, repo: repo, appearance: appearance)
                }
            }

            if let sub {
                Text(sub)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(appearance.textMutedColor)
                    .lineLimit(1)
                    .padding(.leading, 13)
            }

            HStack(spacing: 5) {
                let displayedBranch: String = {
                    if isActive {
                        switch store.currentProjectTab {
                        case .main:
                            return store.summary?.headRef ?? repo.headRef ?? "detached"
                        case .worktree(let wtPath):
                            let wtNorm = ThemeCatalog.normalizeProjectKey(wtPath)
                            return wts.first { ThemeCatalog.normalizeProjectKey($0.path) == wtNorm }?.branch
                                ?? store.summary?.headRef ?? repo.headRef ?? "detached"
                        case .pr:
                            return store.summary?.headRef ?? repo.headRef ?? "detached"
                        }
                    }
                    if store.activeView == .live,
                       let hottest = store.pickMostActiveWorktree(from: wts),
                       !hottest.isMain,
                       let branch = hottest.branch
                    {
                        let mainEpoch = wts.first(where: { $0.isMain })?.lastActivityEpoch ?? 0
                        if store.isWorktreeLive(hottest) || hottest.lastActivityEpoch >= mainEpoch {
                            return branch
                        }
                    }
                    return repo.headRef ?? "detached"
                }()
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 9.5))
                Text(displayedBranch)
                    .font(.system(size: 10.5, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                if wts.count > 1 {
                    Text("\(wts.count - 1) WT")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#A855F7"))
                }
                if !prs.isEmpty {
                    Text("\(prs.count) PR")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#34D399"))
                }
            }
            .foregroundColor(appearance.textSecondaryColor)
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(
                    isLiveRepo
                        ? Color(hex: "#10B981", alpha: isActive ? 0.16 : 0.10)
                        : (isActive ? appearance.elevatedColor : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(
                    isLiveRepo
                        ? Color(hex: "#34D399").opacity(isActive ? 0.85 : 0.6)
                        : (isActive ? resolved.accentColor.opacity(0.65) : appearance.borderSubtleColor.opacity(0.45)),
                    lineWidth: isLiveRepo ? 1.25 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            store.selectProject(repo.rootPath)
        }
        .contextMenu {
            Button("Customize Project Theme...") {
                store.openSettings(tab: .projects, focusProject: repo.rootPath)
            }
            Button("Open in Finder") {
                _ = try? GitProcessRunner.shared.openExternalApp(target: repo.rootPath, mode: "finder")
            }
            Button("Open in Terminal") {
                _ = try? GitProcessRunner.shared.openExternalApp(target: repo.rootPath, mode: store.settings.preferredTerminal.rawValue)
            }
        }
    }

    private func addFolderViaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add Space"
        if panel.runModal() == .OK, let url = panel.url {
            store.addWorkspaceFolder(path: url.path)
        }
    }
}

private struct ProjectThemePopover: View {
    @ObservedObject var store: ObservatoryStore
    let repo: RepoSummary
    let appearance: EffectiveAppearance

    var body: some View {
        let key = ThemeCatalog.normalizeProjectKey(repo.rootPath)
        let override = store.settings.projectAppearances[key]

        VStack(alignment: .leading, spacing: 10) {
            Text("\(repo.repoName) Appearance")
                .font(.system(size: 12.5, weight: .bold))

            VStack(alignment: .leading, spacing: 4) {
                Text("Color Theme")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                Picker("Theme", selection: Binding(
                    get: { override?.themeId ?? "" },
                    set: { val in
                        if val.isEmpty {
                            store.clearProjectAppearanceField(projectRoot: repo.rootPath, themeId: true)
                        } else {
                            store.setProjectAppearance(projectRoot: repo.rootPath, update: ProjectAppearanceOverride(themeId: val))
                        }
                    }
                )) {
                    Text("App Default").tag("")
                    ForEach(ThemeCatalog.presets) { preset in
                        Text(preset.label).tag(preset.id)
                    }
                }
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Accent Color")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                HStack(spacing: 6) {
                    Button("Default") {
                        store.clearProjectAppearanceField(projectRoot: repo.rootPath, accentColor: true)
                    }
                    .font(.system(size: 10.5))
                    ForEach(ThemeCatalog.accentSwatches) { sw in
                        Button {
                            store.setProjectAppearance(projectRoot: repo.rootPath, update: ProjectAppearanceOverride(accentColor: sw.color))
                        } label: {
                            Circle()
                                .fill(Color(hex: sw.color))
                                .frame(width: 15, height: 15)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: override?.accentColor?.caseInsensitiveCompare(sw.color) == .orderedSame ? 2 : 0)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(sw.label)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Opacity")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(override?.surfaceOpacity.map { "\(Int($0 * 100))%" } ?? "Global")
                        .font(.system(size: 10.5, design: .monospaced))
                }
                Slider(
                    value: Binding(
                        get: { override?.surfaceOpacity ?? store.settings.surfaceOpacity },
                        set: { store.setProjectAppearance(projectRoot: repo.rootPath, update: ProjectAppearanceOverride(surfaceOpacity: $0)) }
                    ),
                    in: 0.20...1.0
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Ambient Mode")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                HStack(spacing: 6) {
                    Button("Inherit") {
                        store.clearProjectAppearanceField(projectRoot: repo.rootPath, ambient: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    ForEach(ThemeCatalog.ambientModes) { mode in
                        Button(mode.shortLabel) {
                            store.setProjectAppearance(projectRoot: repo.rootPath, update: ProjectAppearanceOverride(ambientEffect: mode.id))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Divider()
            HStack {
                Button("Reset") {
                    store.setProjectAppearance(projectRoot: repo.rootPath, update: nil)
                }
                .controlSize(.small)
                Spacer()
                Button("More in Settings") {
                    store.openSettings(tab: .projects, focusProject: repo.rootPath)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 280)
    }
}
