import AppKit
import Foundation
import SwiftUI
import gCosmosCore

@MainActor
final class ObservatoryStore: ObservableObject {
    @Published var settings: AppSettings
    @Published var workspacePath: String
    @Published var repoInput: String = ""
    @Published var workspaceRepos: [RepoSummary] = []
    @Published var reposByFolderId: [String: [RepoSummary]] = [:]

    @Published var summary: RepoSummary?
    @Published var layout: GraphLayout?
    @Published var macroCapsules: [MacroCapsule] = []
    @Published var workingTree: [WorkingTreeFile] = []
    @Published var stashes: [StashEntry] = []
    @Published var lanes: [StagingLane] = []
    @Published var snapshots: [SnapshotEntry] = []
    @Published var activeOperation: ActiveOperation = .none
    @Published var conflictedFiles: [String] = []

    @Published var activeProjectRoot: String?
    @Published var worktreesByProject: [String: [WorktreeInfo]] = [:]
    @Published var stackBranchesByProject: [String: [StackBranchNode]] = [:]
    @Published var prsByProject: [String: [ForgePullRequest]] = [:]
    @Published var prLoadingByProject: [String: Bool] = [:]
    @Published var prErrorByProject: [String: String] = [:]
    @Published var activeTabByProject: [String: ProjectTabRef] = [:]
    @Published var closedPrNumbersByProject: [String: [UInt64]] = [:]
    @Published var activePrDetail: PrDetail?
    @Published var activePrFileDiff: FileDiff?
    @Published var prDetailLoading = false

    @Published var activeView: ObservatoryTab = .live
    @Published var graphScope: GraphScope = .local
    @Published var inspectorVisible: Bool = true {
        didSet {
            if !isHydrating && settings.inspectorVisible != inspectorVisible {
                updateSettings { $0.inspectorVisible = inspectorVisible }
            }
        }
    }
    @Published var zoomOrbit: ZoomOrbit = .standard {
        didSet {
            if !isHydrating && settings.zoomOrbit != zoomOrbit {
                updateSettings { $0.zoomOrbit = zoomOrbit }
            }
        }
    }
    @Published var expandedCapsuleIds: Set<String> = []
    @Published var searchQuery: String = ""
    @Published var diffViewMode: DiffViewMode
    @Published var zenDiff: Bool = false

    @Published var selectedCommitOid: String?
    @Published var commitDetail: CommitDetail?
    @Published var commitFileDiff: FileDiff?
    @Published var branchNetSummary: BranchNetSummary?
    @Published var branchFileDiff: FileDiff?
    @Published var liveSummaryMode: LiveSummaryMode = .overall

    @Published var selectedWorkingFile: WorkingTreeFile?
    @Published var activeWorkingDiff: FileDiff?
    @Published var activeImageDiff: ImageDiffData?

    @Published var dryRunPreview: DryRunPreview?
    @Published var ghostTargetOid: String?

    @Published var doctorReport: DoctorReport?
    @Published var doctorOpen = false
    @Published var timeMachineOpen = false
    @Published var exposeOpen = false
    @Published var commandPaletteOpen = false
    @Published var cloneInitOpen = false
    @Published var settingsOpen = false
    @Published var fullFileModalOpen = false
    @Published var fullFileModalLoading = false
    @Published var fullFileModalDiff: FileDiff?
    @Published var fullFileModalCommitOid: String?
    @Published var fullFileModalFilePath: String?
    @Published var fullFileModalError: String?
    @Published var settingsInitialTab: SettingsTab = .appearance
    @Published var settingsFocusProject: String?

    @Published var tapeExpanded = false
    @Published var commandEvents: [GitCommandEvent] = []
    @Published var toast: ToastMessage?
    @Published var loading = false
    @Published var error: String?
    @Published var activityPulse = 0
    @Published var updateStatus: UpdateStatus = .idle
    @Published var liveFollowEnabled = true {
        didSet {
            if !isHydrating && settings.liveFollowEnabled != liveFollowEnabled {
                updateSettings { $0.liveFollowEnabled = liveFollowEnabled }
            }
        }
    }
    @Published var showOlderInLive = false
    @Published var liveCheckoutsExpanded = true
    @Published var liveActivityByProject: [String: Date] = [:]
    @Published var liveActivityByWorktree: [String: Date] = [:]
    @Published var liveActivityByFile: [String: Date] = [:]
    @Published var liveClockNow = Date()
    @Published var liveEvents: [LiveActivityEvent] = []
    @Published var recentActivityTarget: (projectRoot: String, projectName: String, worktreePath: String, label: String, isMain: Bool, observedAt: Date)?

    private let updateService = UpdateService()
    private var updateCheckTimer: Timer?
    private var updateMonitorStarted = false
    private var liveRadarTimer: Timer?
    private var liveRadarInFlight = false
    private var lastPrAutoRefreshAt: Date = .distantPast
    private var lastWorkspaceSweepAt: Date = .distantPast
    private var fileMtimeCache: [String: TimeInterval] = [:]
    private var autoFetchTimer: Timer?
    private var toastDismissWork: DispatchWorkItem?
    private var ghostWork: DispatchWorkItem?
    private var repoLoadGeneration: UInt64 = 0
    private var commitDetailGeneration: UInt64 = 0
    private var commitFileDiffGeneration: UInt64 = 0
    private var dragSource: (refLabel: String, oid: String)?
    private var isHydrating = true

    init() {
        let loaded = SettingsStore.load()
        self.settings = loaded
        self.workspacePath = loaded.workspacePath
        self.diffViewMode = loaded.defaultDiffMode
        self.liveFollowEnabled = loaded.liveFollowEnabled
        self.graphScope = loaded.graphScope
        self.zoomOrbit = loaded.zoomOrbit
        self.inspectorVisible = loaded.inspectorVisible
        self.repoInput = loaded.lastProjectRoot ?? FileManager.default.currentDirectoryPath
        self.isHydrating = false
        scheduleAutoFetchTimer()
    }

    // MARK: - Computed Appearance

    var currentProjectTab: ProjectTabRef {
        guard let root = activeProjectRoot else { return .main }
        return activeTabByProject[ThemeCatalog.normalizeProjectKey(root)] ?? .main
    }

    var activeWorktreePath: String? {
        if case .worktree(let p) = currentProjectTab { return p }
        return nil
    }

    var effectiveAppearance: EffectiveAppearance {
        ThemeCatalog.resolveEffectiveAppearance(
            settings: settings,
            projectRoot: activeProjectRoot,
            activeWorktreePath: activeWorktreePath
        )
    }

    var activePrSummary: ForgePullRequest? {
        guard case .pr(let num) = currentProjectTab, let root = activeProjectRoot else { return nil }
        let key = ThemeCatalog.normalizeProjectKey(root)
        return prsByProject[key]?.first(where: { $0.number == num })
    }

    var selectedRow: GraphRow? {
        guard let oid = selectedCommitOid else { return nil }
        return layout?.rows.first(where: { $0.commit.oid == oid })
    }

    var filteredRows: [GraphRow] {
        let rows = layout?.rows ?? []
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return rows }
        return rows.filter { row in
            row.commit.summary.lowercased().contains(q)
                || row.commit.authorName.lowercased().contains(q)
                || row.commit.shortOid.lowercased().contains(q)
                || row.commit.refs.contains(where: { $0.lowercased().contains(q) })
        }
    }

    // MARK: - Settings & Themes

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        workspacePath = settings.workspacePath
        do {
            try SettingsStore.save(settings)
        } catch {
            self.error = "Failed to save settings: \(error.localizedDescription)"
        }
        scheduleAutoFetchTimer()
    }

    func flushSettings() {
        try? SettingsStore.save(settings)
    }

    func toggleSidebarCollapsed() {
        updateSettings { $0.sidebarCollapsed.toggle() }
    }

    func setProjectAppearance(projectRoot: String, update: ProjectAppearanceOverride?) {
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        updateSettings { s in
            guard let update else {
                s.projectAppearances.removeValue(forKey: key)
                return
            }
            var cur = s.projectAppearances[key] ?? ProjectAppearanceOverride()
            if let v = update.themeId { cur.themeId = v.isEmpty ? nil : v }
            if let v = update.accentColor { cur.accentColor = v.isEmpty ? nil : v }
            if let v = update.surfaceOpacity { cur.surfaceOpacity = v < 0 ? nil : v }
            if let v = update.ambientEffect { cur.ambientEffect = v }
            if let v = update.ambientEffectIntensity { cur.ambientEffectIntensity = v }

            if cur.themeId == nil && cur.accentColor == nil && cur.surfaceOpacity == nil && cur.ambientEffect == nil {
                s.projectAppearances.removeValue(forKey: key)
            } else {
                s.projectAppearances[key] = cur
            }
        }
    }

    func clearProjectAppearanceField(
        projectRoot: String,
        themeId: Bool = false,
        accentColor: Bool = false,
        opacity: Bool = false,
        ambient: Bool = false
    ) {
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        updateSettings { s in
            guard var cur = s.projectAppearances[key] else { return }
            if themeId { cur.themeId = nil }
            if accentColor { cur.accentColor = nil }
            if opacity { cur.surfaceOpacity = nil }
            if ambient { cur.ambientEffect = nil }
            if cur.themeId == nil && cur.accentColor == nil && cur.surfaceOpacity == nil && cur.ambientEffect == nil {
                s.projectAppearances.removeValue(forKey: key)
            } else {
                s.projectAppearances[key] = cur
            }
        }
    }

    func applyAmbientMode(_ mode: AmbientEffect, applyFullPreset: Bool) {
        let spec = ThemeCatalog.ambientSpec(for: mode)
        updateSettings { s in
            s.ambientEffect = mode
            if applyFullPreset {
                if mode == .none {
                    s.theme = "gcosmos-obsidian"
                    s.accentColor = nil
                    s.backdropEffect = .none
                    s.surfaceOpacity = 1.0
                    s.translucentChrome = false
                } else if let p = spec.preset {
                    s.theme = p.themeId
                    s.accentColor = p.accentColor
                    s.backdropEffect = p.backdropEffect
                    s.surfaceOpacity = p.surfaceOpacity
                    s.translucentChrome = p.translucentChrome
                    s.ambientEffectIntensity = p.intensity
                }
            }
        }
    }

    func addWorkspaceFolder(path: String, name: String? = nil, maxDepth: Int = 3) {
        let norm = ThemeCatalog.normalizeProjectKey(path)
        if settings.workspaceFolders.contains(where: { ThemeCatalog.normalizeProjectKey($0.path) == norm }) {
            showToast(.info, "Folder is already in your Spaces")
            return
        }
        let folder = WorkspaceFolder(name: name, path: path, maxDepth: maxDepth)
        updateSettings { s in
            s.workspaceFolders.append(folder)
            if s.workspaceFolders.count == 1 {
                s.workspacePath = folder.path
            }
        }
        Task { await rescanWorkspace() }
    }

    func removeWorkspaceFolder(id: String) {
        updateSettings { s in
            s.workspaceFolders.removeAll { $0.id == id }
            if let first = s.workspaceFolders.first {
                s.workspacePath = first.path
            }
        }
        reposByFolderId.removeValue(forKey: id)
        rebuildFlattenedWorkspaceRepos()
    }

    func toggleWorkspaceFolderCollapsed(id: String) {
        updateSettings { s in
            if let idx = s.workspaceFolders.firstIndex(where: { $0.id == id }) {
                s.workspaceFolders[idx].isCollapsed.toggle()
            }
        }
    }

    func updateWorkspaceFolder(id: String, name: String? = nil, maxDepth: Int? = nil) {
        var shouldRescan = false
        updateSettings { s in
            if let idx = s.workspaceFolders.firstIndex(where: { $0.id == id }) {
                if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    s.workspaceFolders[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if let maxDepth {
                    let clamped = max(1, min(6, maxDepth))
                    if s.workspaceFolders[idx].maxDepth != clamped {
                        s.workspaceFolders[idx].maxDepth = clamped
                        shouldRescan = true
                    }
                }
            }
        }
        if shouldRescan {
            Task { await rescanWorkspace() }
        }
    }

    private func rebuildFlattenedWorkspaceRepos() {
        var seen = Set<String>()
        var all: [RepoSummary] = []
        for folder in settings.workspaceFolders {
            for repo in reposByFolderId[folder.id] ?? [] {
                let key = ThemeCatalog.normalizeProjectKey(repo.rootPath)
                if seen.insert(key).inserted {
                    all.append(repo)
                }
            }
        }
        workspaceRepos = all
    }

    func openSettings(tab: SettingsTab = .appearance, focusProject: String? = nil) {
        settingsInitialTab = tab
        settingsFocusProject = focusProject
        settingsOpen = true
    }

    private func scheduleAutoFetchTimer() {
        autoFetchTimer?.invalidate()
        autoFetchTimer = nil
        let mins = settings.autoFetchMinutes
        guard mins > 0 else { return }
        autoFetchTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(mins * 60), repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let paths = self.workspaceRepos.map(\.rootPath)
                guard !paths.isEmpty else { return }
                _ = await Task.detached {
                    GitProcessRunner.shared.batchFetchRepos(repoPaths: paths)
                }.value
            }
        }
    }

    // MARK: - Toasts, Errors & Command Tape

    func appendCommandEvent(_ ev: GitCommandEvent) {
        commandEvents.insert(ev, at: 0)
        if commandEvents.count > 120 {
            commandEvents.removeLast(commandEvents.count - 120)
        }
    }

    func showToast(_ kind: ToastKind, _ message: String) {
        toast = ToastMessage(kind: kind, message: message)
        toastDismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.toast = nil
        }
        toastDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    // MARK: - Workspace & Repo Loading

    func bootstrap() {
        startUpdateMonitorIfNeeded()
        startLiveRadarIfNeeded()
        Task {
            await rescanWorkspace(commitLimitOverride: settings.commitLimit)
        }
    }

    // MARK: - Live Activity Radar & Auto-Focus

    private func startLiveRadarIfNeeded() {
        guard liveRadarTimer == nil else { return }
        liveRadarTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.pollLiveActivity()
            }
        }
    }

    nonisolated static let liveRecencyWindowSeconds: TimeInterval = 48 * 3600
    nonisolated static let liveBadgeWindowSeconds: TimeInterval = 180
    nonisolated static let inactiveCutoffDays: Int = 20
    nonisolated static let inactiveCutoffSeconds: TimeInterval = TimeInterval(inactiveCutoffDays * 86_400)

    func isRecentEpoch(_ epoch: Int64, now: Date = Date()) -> Bool {
        guard epoch > 0 else { return false }
        return now.timeIntervalSince1970 - TimeInterval(epoch) <= Self.liveRecencyWindowSeconds
    }

    func elapsedString(from date: Date, now: Date = Date(), includeAgo: Bool = false) -> String {
        let diff = max(0, Int(now.timeIntervalSince(date)))
        let core: String
        if diff < 60 { core = "\(diff)s" }
        else if diff < 3600 { core = "\(diff / 60)m" }
        else if diff < 86400 { core = "\(diff / 3600)h" }
        else { core = "\(diff / 86400)d" }
        return includeAgo ? "\(core) ago" : core
    }

    func isRepoInactive20d(_ repo: RepoSummary, now: Date = Date()) -> Bool {
        if let d = effectiveProjectActivityDate(repo) {
            return now.timeIntervalSince(d) > Self.inactiveCutoffSeconds
        }
        return (repo.dirtyCount + repo.untrackedCount) == 0
    }

    func isRepoActiveInLive(_ repo: RepoSummary, now: Date = Date()) -> Bool {
        if showOlderInLive { return true }
        if isProjectLive(repo.rootPath, windowSeconds: Self.liveRecencyWindowSeconds) { return true }
        if isRecentEpoch(repo.lastActivityEpoch, now: now) { return true }
        let key = ThemeCatalog.normalizeProjectKey(repo.rootPath)
        if let wts = worktreesByProject[key],
           wts.contains(where: { isWorktreeLive($0, windowSeconds: Self.liveRecencyWindowSeconds) || isRecentEpoch($0.lastActivityEpoch, now: now) }) {
            return true
        }
        return false
    }

    func isWorktreeActiveInLive(_ wt: WorktreeInfo, root: String, now: Date = Date()) -> Bool {
        if showOlderInLive { return true }
        if isWorktreeLive(wt) { return true }
        if let d = effectiveActivityDate(for: wt), now.timeIntervalSince(d) <= Self.liveRecencyWindowSeconds {
            return true
        }
        switch currentProjectTab {
        case .main:
            return wt.isMain
        case .worktree(let p):
            return ThemeCatalog.normalizeProjectKey(p) == ThemeCatalog.normalizeProjectKey(wt.path)
        case .pr:
            return false
        }
    }

    func effectiveActivityDate(for wt: WorktreeInfo) -> Date? {
        let wtKey = ThemeCatalog.normalizeProjectKey(wt.path)
        let observed = liveActivityByWorktree[wtKey]
        let disk = wt.lastActivityEpoch > 0 ? Date(timeIntervalSince1970: TimeInterval(wt.lastActivityEpoch)) : nil
        switch (observed, disk) {
        case let (a?, b?): return max(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        case (nil, nil): return nil
        }
    }

    func effectiveProjectActivityDate(_ repo: RepoSummary) -> Date? {
        let key = ThemeCatalog.normalizeProjectKey(repo.rootPath)
        var best: Date? = liveActivityByProject[key]
        if repo.lastActivityEpoch > 0 {
            let disk = Date(timeIntervalSince1970: TimeInterval(repo.lastActivityEpoch))
            best = best.map { max($0, disk) } ?? disk
        }
        if let wts = worktreesByProject[key] {
            for wt in wts {
                if let d = effectiveActivityDate(for: wt) {
                    best = best.map { max($0, d) } ?? d
                }
            }
        }
        return best
    }

    func isWorktreeLive(_ wt: WorktreeInfo, windowSeconds: TimeInterval = ObservatoryStore.liveBadgeWindowSeconds) -> Bool {
        guard let d = effectiveActivityDate(for: wt) else { return false }
        return liveClockNow.timeIntervalSince(d) <= windowSeconds
    }

    func isProjectLive(_ projectRoot: String, windowSeconds: TimeInterval = ObservatoryStore.liveBadgeWindowSeconds) -> Bool {
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        let now = liveClockNow
        if let d = liveActivityByProject[key], now.timeIntervalSince(d) <= windowSeconds {
            return true
        }
        if let wts = worktreesByProject[key], wts.contains(where: { isWorktreeLive($0, windowSeconds: windowSeconds) }) {
            return true
        }
        return false
    }

    func isSpaceFolderLive(_ folder: WorkspaceFolder, windowSeconds: TimeInterval = ObservatoryStore.liveBadgeWindowSeconds) -> Bool {
        let repos = reposByFolderId[folder.id] ?? []
        return repos.contains { isProjectLive($0.rootPath, windowSeconds: windowSeconds) }
    }

    func fileActivityDate(checkoutRoot: String?, filePath: String) -> Date? {
        guard let checkoutRoot else { return nil }
        let wtKey = ThemeCatalog.normalizeProjectKey(checkoutRoot)
        let fileKey = "\(wtKey)::\(filePath)"
        let observed = liveActivityByFile[fileKey]
        let diskUrl = URL(fileURLWithPath: checkoutRoot).appendingPathComponent(filePath)
        let disk = (try? FileManager.default.attributesOfItem(atPath: diskUrl.path)[.modificationDate] as? Date)
        switch (observed, disk) {
        case let (a?, b?): return max(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        case (nil, nil): return nil
        }
    }

    func isFileLive(checkoutRoot: String?, filePath: String, windowSeconds: TimeInterval = ObservatoryStore.liveBadgeWindowSeconds) -> Bool {
        guard let d = fileActivityDate(checkoutRoot: checkoutRoot, filePath: filePath) else { return false }
        return liveClockNow.timeIntervalSince(d) <= windowSeconds
    }

    var hasAnyLiveActivity: Bool {
        workspaceRepos.contains { isProjectLive($0.rootPath) }
            || (activeProjectRoot.map { isProjectLive($0) } ?? false)
    }

    func pickMostActiveWorktree(from worktrees: [WorktreeInfo]) -> WorktreeInfo? {
        worktrees.max { a, b in
            let aLive = isWorktreeLive(a)
            let bLive = isWorktreeLive(b)
            if aLive != bLive { return !aLive && bLive }
            let ad = effectiveActivityDate(for: a) ?? .distantPast
            let bd = effectiveActivityDate(for: b) ?? .distantPast
            if ad != bd { return ad < bd }
            if a.dirtyCount != b.dirtyCount { return a.dirtyCount < b.dirtyCount }
            return a.isMain && !b.isMain
        }
    }

    func recordLiveEvent(
        kind: LiveEventKind,
        projectRoot: String,
        projectName: String,
        worktreeLabel: String,
        worktreePath: String,
        isMain: Bool,
        summary: String
    ) {
        let ev = LiveActivityEvent(
            kind: kind,
            projectRoot: projectRoot,
            projectName: projectName,
            worktreeLabel: worktreeLabel,
            worktreePath: worktreePath,
            isMain: isMain,
            summary: summary
        )
        liveEvents.insert(ev, at: 0)
        if liveEvents.count > 60 {
            liveEvents.removeLast(liveEvents.count - 60)
        }
    }

    func setGraphScope(_ scope: GraphScope) {
        guard graphScope != scope else { return }
        graphScope = scope
        if settings.graphScope != scope {
            updateSettings { $0.graphScope = scope }
        }
        if let root = summary?.rootPath {
            Task { await loadRepo(root, silent: true) }
        }
    }

    private func pollLiveActivity() async {
        guard !loading, !liveRadarInFlight else { return }
        liveRadarInFlight = true
        defer { liveRadarInFlight = false }

        let now = Date()
        liveClockNow = now
        if let rt = recentActivityTarget, now.timeIntervalSince(rt.observedAt) > Self.liveBadgeWindowSeconds {
            recentActivityTarget = nil
        }

        // Periodic background Space sweep so dormant repos that start receiving edits/commits appear live.
        if now.timeIntervalSince(lastWorkspaceSweepAt) >= 12 {
            lastWorkspaceSweepAt = now
            let folders = settings.workspaceFolders
            let map = await Task.detached {
                GitProcessRunner.shared.scanWorkspaceFolders(folders)
            }.value
            reposByFolderId = map
            rebuildFlattenedWorkspaceRepos()
        }

        // Collect unique project roots to probe in real time: active project + recently active repos across Spaces.
        var monitorRoots: [String] = []
        var seenRootKeys = Set<String>()
        func addMonitoredRoot(_ path: String) {
            let k = ThemeCatalog.normalizeProjectKey(path)
            if seenRootKeys.insert(k).inserted {
                monitorRoots.append(path)
            }
        }
        if let active = activeProjectRoot {
            addMonitoredRoot(active)
        }
        for repo in workspaceRepos where isRepoActiveInLive(repo, now: now) || isProjectLive(repo.rootPath) {
            if monitorRoots.count >= 10 { break }
            addMonitoredRoot(repo.rootPath)
        }

        guard !monitorRoots.isEmpty else { return }

        // Probe worktrees across monitored projects concurrently.
        let probedResults: [(String, [WorktreeInfo])] = await withTaskGroup(of: (String, [WorktreeInfo])?.self) { group in
            for rPath in monitorRoots {
                group.addTask {
                    guard let wts = try? GitProcessRunner.shared.probeWorktreesActivity(repoURL: URL(fileURLWithPath: rPath)) else {
                        return nil
                    }
                    return (rPath, wts)
                }
            }
            var collected: [(String, [WorktreeInfo])] = []
            for await item in group {
                if let item { collected.append(item) }
            }
            return collected
        }

        var crossProjectCandidate: (projectRoot: String, projectName: String, wt: WorktreeInfo, isNewWt: Bool, focusFile: String?)?
        var activeHeadOrBranchChanged = false
        let activeProjKey = activeProjectRoot.map { ThemeCatalog.normalizeProjectKey($0) }

        for (projRoot, latest) in probedResults {
            let projKey = ThemeCatalog.normalizeProjectKey(projRoot)
            let projName = URL(fileURLWithPath: projRoot).lastPathComponent
            let prevList = worktreesByProject[projKey] ?? []

            if prevList.isEmpty {
                worktreesByProject[projKey] = latest
                continue
            }

            let prevByKey = Dictionary(uniqueKeysWithValues: prevList.map { (ThemeCatalog.normalizeProjectKey($0.path), $0) })
            var newlyCreated: [WorktreeInfo] = []
            var changed: [WorktreeInfo] = []
            var latestFileByWtKey: [String: String] = [:]

            for wt in latest {
                let wtKey = ThemeCatalog.normalizeProjectKey(wt.path)
                let wtLabel = wt.branch ?? URL(fileURLWithPath: wt.path).lastPathComponent
                if let prev = prevByKey[wtKey] {
                    let didChangeBranch = prev.branch != wt.branch
                    let didChangeHead = prev.headOid != wt.headOid
                    let didChangeDirty = prev.dirtyCount != wt.dirtyCount
                    let didChangeMtime = wt.lastActivityEpoch > prev.lastActivityEpoch && prev.lastActivityEpoch > 0

                    if didChangeBranch || didChangeHead || didChangeDirty || didChangeMtime {
                        liveActivityByWorktree[wtKey] = now
                        liveActivityByProject[projKey] = now
                        changed.append(wt)

                        var changedFileNames: [String] = []
                        if wt.dirtyCount > 0, (didChangeDirty || didChangeMtime) {
                            let wtURL = URL(fileURLWithPath: wt.path)
                            let (stFiles, _) = await Task.detached(operation: {
                                GitProcessRunner.shared.readWorkingTreeStatus(repoURL: wtURL)
                            }).value
                            let fm = FileManager.default
                            var bestMod: TimeInterval = 0
                            var bestPath: String?
                            for f in stFiles.prefix(40) {
                                let fileKey = "\(wtKey)::\(f.path)"
                                let fullPath = wtURL.appendingPathComponent(f.path).path
                                let modEp = (try? fm.attributesOfItem(atPath: fullPath)[.modificationDate] as? Date)?
                                    .timeIntervalSince1970 ?? 0
                                let prevEp = fileMtimeCache[fileKey]
                                if prevEp == nil || (modEp > (prevEp ?? 0)) || (now.timeIntervalSince1970 - modEp <= 15) {
                                    liveActivityByFile[fileKey] = now
                                    changedFileNames.append(URL(fileURLWithPath: f.path).lastPathComponent)
                                    if modEp >= bestMod {
                                        bestMod = modEp
                                        bestPath = f.path
                                    }
                                }
                                if modEp > 0 {
                                    fileMtimeCache[fileKey] = modEp
                                }
                            }
                            if let bestPath = bestPath ?? stFiles.first?.path {
                                latestFileByWtKey[wtKey] = bestPath
                            }
                        }

                        if didChangeBranch {
                            if projKey == activeProjKey { activeHeadOrBranchChanged = true }
                            recordLiveEvent(
                                kind: .branchSwitched,
                                projectRoot: projRoot,
                                projectName: projName,
                                worktreeLabel: wtLabel,
                                worktreePath: wt.path,
                                isMain: wt.isMain,
                                summary: "Switched branch to \(wt.branch ?? "detached")"
                            )
                        } else if didChangeHead {
                            if projKey == activeProjKey { activeHeadOrBranchChanged = true }
                            recordLiveEvent(
                                kind: .commitLanded,
                                projectRoot: projRoot,
                                projectName: projName,
                                worktreeLabel: wtLabel,
                                worktreePath: wt.path,
                                isMain: wt.isMain,
                                summary: "New commit \(String(wt.headOid.prefix(7))) on \(wtLabel)"
                            )
                        } else {
                            let fileHint = changedFileNames.prefix(2).joined(separator: ", ")
                            let delta = wt.dirtyCount - prev.dirtyCount
                            let desc: String
                            if wt.dirtyCount == 0 {
                                desc = "Working tree cleaned"
                            } else if !fileHint.isEmpty {
                                desc = "\(fileHint) (\(wt.dirtyCount) changed)"
                            } else if delta > 0 {
                                desc = "+\(delta) modified (\(wt.dirtyCount) total)"
                            } else {
                                desc = "\(wt.dirtyCount) uncommitted file(s)"
                            }
                            recordLiveEvent(
                                kind: .filesChanged,
                                projectRoot: projRoot,
                                projectName: projName,
                                worktreeLabel: wtLabel,
                                worktreePath: wt.path,
                                isMain: wt.isMain,
                                summary: desc
                            )
                        }
                    }
                } else {
                    liveActivityByWorktree[wtKey] = now
                    liveActivityByProject[projKey] = now
                    newlyCreated.append(wt)
                    if projKey == activeProjKey { activeHeadOrBranchChanged = true }
                    recordLiveEvent(
                        kind: .worktreeCreated,
                        projectRoot: projRoot,
                        projectName: projName,
                        worktreeLabel: wtLabel,
                        worktreePath: wt.path,
                        isMain: wt.isMain,
                        summary: "Created worktree \"\(wtLabel)\""
                    )
                }
            }

            worktreesByProject[projKey] = latest

            if let primary = newlyCreated.first ?? changed.max(by: { $0.lastActivityEpoch < $1.lastActivityEpoch }) {
                let isNew = !newlyCreated.isEmpty
                let pKey = ThemeCatalog.normalizeProjectKey(primary.path)
                let fPath = latestFileByWtKey[pKey]
                if crossProjectCandidate == nil
                    || (isNew && !crossProjectCandidate!.isNewWt)
                    || (!isNew && primary.lastActivityEpoch > crossProjectCandidate!.wt.lastActivityEpoch)
                {
                    crossProjectCandidate = (projRoot, projName, primary, isNew, fPath)
                }
            }
        }

        let activeCheckoutKey: String? = {
            guard let activeRoot = activeProjectRoot else { return nil }
            switch currentProjectTab {
            case .main: return ThemeCatalog.normalizeProjectKey(activeRoot)
            case .worktree(let p): return ThemeCatalog.normalizeProjectKey(p)
            case .pr: return nil
            }
        }()

        if let target = crossProjectCandidate {
            let targetProjKey = ThemeCatalog.normalizeProjectKey(target.projectRoot)
            let targetWtKey = ThemeCatalog.normalizeProjectKey(target.wt.path)
            let label = target.wt.branch ?? URL(fileURLWithPath: target.wt.path).lastPathComponent
            let pillLabel = targetProjKey == activeProjKey ? label : "\(target.projectName) · \(label)"

            if target.isNewWt {
                showToast(.info, "Live: New worktree \"\(pillLabel)\" detected")
            }

            if activeView == .live && liveFollowEnabled {
                recentActivityTarget = nil
                if activeCheckoutKey == targetWtKey && activeProjKey == targetProjKey {
                    await loadRepo(target.wt.path, silent: true, focusFilePath: target.focusFile)
                } else {
                    selectProjectTab(
                        projectRoot: target.projectRoot,
                        tab: target.wt.isMain ? .main : .worktree(path: target.wt.path),
                        focusFilePath: target.focusFile
                    )
                }
            } else {
                recentActivityTarget = (
                    projectRoot: target.projectRoot,
                    projectName: target.projectName,
                    worktreePath: target.wt.path,
                    label: pillLabel,
                    isMain: target.wt.isMain,
                    observedAt: now
                )
                // If edits happened inside the currently open checkout while Live Follow is OFF,
                // update the file list silently so modified rows highlight without moving focus.
                if activeCheckoutKey == targetWtKey && activeProjKey == targetProjKey {
                    await loadRepo(target.wt.path, silent: true, preserveSelection: true)
                }
            }
        }

        if activeHeadOrBranchChanged, let root = activeProjectRoot,
           settings.autoLoadPrsAndWorktrees && now.timeIntervalSince(lastPrAutoRefreshAt) >= 35
        {
            lastPrAutoRefreshAt = now
            await refreshProjectPrs(root)
        }
    }

    // MARK: - Software Updates

    private func startUpdateMonitorIfNeeded() {
        guard !updateMonitorStarted else { return }
        updateMonitorStarted = true

        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await self?.checkForUpdates(manual: false)
        }

        updateCheckTimer?.invalidate()
        updateCheckTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.checkForUpdates(manual: false)
            }
        }
    }

    func checkForUpdates(manual: Bool = false) async {
        if case .downloading = updateStatus { return }
        if case .installing = updateStatus { return }
        let priorRelease = updateStatus.availableRelease

        if manual {
            updateStatus = .checking
        }

        do {
            if let release = try await updateService.checkForUpdate(force: manual) {
                updateStatus = .available(release)
                if manual {
                    showToast(.info, "Update v\(release.version) available")
                }
            } else {
                updateStatus = .upToDate(checkedAt: Date())
                if manual {
                    showToast(.success, "gCosmos is up to date (v\(UpdateService.currentVersion))")
                }
            }
        } catch {
            if manual || priorRelease == nil {
                updateStatus = .failed(message: error.localizedDescription, release: priorRelease)
                if manual {
                    showToast(.error, "Update check failed: \(error.localizedDescription)")
                }
            }
        }
    }

    func installAvailableUpdate() async {
        guard let release = updateStatus.availableRelease else { return }
        if case .downloading = updateStatus { return }
        if case .installing = updateStatus { return }

        updateStatus = .downloading(release, progress: 0)
        do {
            let (workDir, newAppURL) = try await updateService.downloadUpdate(release) { [weak self] progress in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .downloading(let active, _) = self.updateStatus, active == release {
                        self.updateStatus = .downloading(release, progress: progress)
                    }
                }
            }

            updateStatus = .installing(release)
            try await updateService.launchInstallerAndExit(
                workDir: workDir,
                newAppURL: newAppURL,
                onBeforeTerminate: { [weak self] in
                    try? SettingsStore.save(self?.settings ?? SettingsStore.load())
                },
                terminateApp: {
                    NSApp.terminate(nil)
                }
            )
        } catch {
            updateStatus = .failed(message: error.localizedDescription, release: release)
            showToast(.error, "Auto-update failed: \(error.localizedDescription)")
        }
    }

    func rescanWorkspace(customPath: String? = nil, commitLimitOverride: Int? = nil) async {
        if let customPath {
            let norm = ThemeCatalog.normalizeProjectKey(customPath)
            if !settings.workspaceFolders.contains(where: { ThemeCatalog.normalizeProjectKey($0.path) == norm }) {
                updateSettings { s in
                    s.workspacePath = customPath
                    s.workspaceFolders.append(WorkspaceFolder(path: customPath, maxDepth: 3))
                }
            }
        }

        let folders = settings.workspaceFolders
        let map = await Task.detached {
            GitProcessRunner.shared.scanWorkspaceFolders(folders)
        }.value

        reposByFolderId = map
        rebuildFlattenedWorkspaceRepos()
        let repos = workspaceRepos

        let preferred =
            activeProjectRoot.flatMap { root in
                repos.first { ThemeCatalog.normalizeProjectKey($0.rootPath) == ThemeCatalog.normalizeProjectKey(root) }
            }
            ?? settings.lastProjectRoot.flatMap { root in
                repos.first { ThemeCatalog.normalizeProjectKey($0.rootPath) == ThemeCatalog.normalizeProjectKey(root) }
            }
            ?? repos.first { ThemeCatalog.normalizeProjectKey($0.rootPath) == ThemeCatalog.normalizeProjectKey(repoInput) }
            ?? repos.first { isRepoActiveInLive($0) }
            ?? repos.first

        if settings.autoLoadPrsAndWorktrees {
            let liveRepos = repos.filter { isRepoActiveInLive($0) }
            Task { [weak self] in
                guard let self else { return }
                for r in liveRepos.prefix(12) {
                    if let pref = preferred,
                       ThemeCatalog.normalizeProjectKey(r.rootPath) == ThemeCatalog.normalizeProjectKey(pref.rootPath) {
                        continue
                    }
                    await self.refreshProjectWorktrees(r.rootPath)
                }
            }
        }

        if let preferred {
            activeProjectRoot = preferred.rootPath
            if settings.lastProjectRoot != preferred.rootPath {
                updateSettings { $0.lastProjectRoot = preferred.rootPath }
            }
            await loadRepo(preferred.rootPath, commitLimitOverride: commitLimitOverride)
            if settings.autoLoadPrsAndWorktrees {
                let isDefaultTab = activeTabByProject[ThemeCatalog.normalizeProjectKey(preferred.rootPath)] == nil
                async let w: Void = refreshProjectWorktrees(preferred.rootPath, autoFocusIfDefault: isDefaultTab)
                async let p: Void = refreshProjectPrs(preferred.rootPath)
                async let s: Void = refreshProjectStacks(preferred.rootPath)
                _ = await (w, p, s)
            }
        } else if !repoInput.isEmpty {
            activeProjectRoot = repoInput
            await loadRepo(repoInput, commitLimitOverride: commitLimitOverride)
        }
    }

    func loadRepo(
        _ targetPath: String,
        commitLimitOverride: Int? = nil,
        silent: Bool = false,
        focusFilePath: String? = nil,
        preserveSelection: Bool = false
    ) async {
        if !silent {
            loading = true
            error = nil
        }
        activityPulse += 1
        repoLoadGeneration &+= 1
        let repoGen = repoLoadGeneration
        let previousRoot = summary?.rootPath
        let previousSelectedOid = selectedCommitOid
        let limit = commitLimitOverride ?? settings.commitLimit
        let scope = graphScope
        let previousPaths = Set(workingTree.map(\.path))
        do {
            let payload = try await Task.detached {
                try GitProcessRunner.shared.openRepoObservatory(repoURL: URL(fileURLWithPath: targetPath), commitLimit: limit, scope: scope)
            }.value

            guard repoLoadGeneration == repoGen else { return }

            let isDifferentRoot = ThemeCatalog.normalizeProjectKey(previousRoot ?? "")
                != ThemeCatalog.normalizeProjectKey(payload.summary.rootPath)

            summary = payload.summary
            layout = payload.layout
            macroCapsules = payload.macroCapsules
            workingTree = payload.workingTree
            stashes = payload.stashes
            lanes = payload.lanes
            snapshots = payload.snapshots
            activeOperation = payload.activeOperation
            conflictedFiles = payload.conflictedFiles
            for ev in payload.commandEvents {
                appendCommandEvent(ev)
            }

            if isDifferentRoot {
                liveSummaryMode = .overall
                commitDetail = nil
                commitFileDiff = nil
            }
            repoInput = payload.summary.rootPath

            let nextSelectedOid: String?
            if !isDifferentRoot,
               let existingOid = previousSelectedOid,
               payload.layout.rows.contains(where: { $0.commit.oid == existingOid }) {
                nextSelectedOid = existingOid
            } else if let headOid = payload.summary.headOid,
                      payload.layout.rows.contains(where: { $0.commit.oid == headOid }) {
                nextSelectedOid = headOid
            } else {
                nextSelectedOid = payload.layout.rows.first?.commit.oid
            }
            selectedCommitOid = nextSelectedOid

            if isDifferentRoot || nextSelectedOid != previousSelectedOid {
                commitDetail = nil
                commitFileDiff = nil
            }

            if let oid = nextSelectedOid {
                async let cdTask: Void = loadCommitDetail(oid: oid, repoPath: payload.summary.rootPath)
                async let bnTask: Void = loadBranchNetSummary(repoPath: payload.summary.rootPath)
                _ = await (cdTask, bnTask)
            } else {
                commitDetail = nil
                commitFileDiff = nil
                await loadBranchNetSummary(repoPath: payload.summary.rootPath)
            }

            let focusedFile = focusFilePath.flatMap { fp in
                payload.workingTree.first { $0.path == fp }
            }
            let newlyAddedOrModified = (silent && !preserveSelection)
                ? payload.workingTree.first { !previousPaths.contains($0.path) }
                : nil
            let currentPreserved = selectedWorkingFile.flatMap { cur in
                payload.workingTree.first { $0.path == cur.path && $0.staged == cur.staged }
            }
            let matchingFile = preserveSelection
                ? (currentPreserved ?? payload.workingTree.first)
                : (focusedFile ?? newlyAddedOrModified ?? currentPreserved ?? payload.workingTree.first)
            selectedWorkingFile = matchingFile
            await loadWorkingDiff(repoPath: payload.summary.rootPath, file: matchingFile)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    func selectProject(_ projectRoot: String) {
        activeProjectRoot = projectRoot
        if settings.lastProjectRoot != projectRoot {
            updateSettings { $0.lastProjectRoot = projectRoot }
        }
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        let savedTab = activeTabByProject[key]
        let isInitialSelection = savedTab == nil
        Task {
            switch savedTab ?? .main {
            case .main:
                await loadRepo(projectRoot)
            case .worktree(let wtPath):
                await loadRepo(wtPath)
            case .pr(let num):
                await loadRepo(projectRoot)
                await loadPrWorkspace(projectRoot: projectRoot, prNumber: num)
            }
            if settings.autoLoadPrsAndWorktrees {
                async let w: Void = refreshProjectWorktrees(projectRoot, autoFocusIfDefault: isInitialSelection)
                async let p: Void = refreshProjectPrs(projectRoot)
                async let s: Void = refreshProjectStacks(projectRoot)
                _ = await (w, p, s)
            }
        }
    }

    func selectProjectTab(projectRoot: String, tab: ProjectTabRef, focusFilePath: String? = nil) {
        activeProjectRoot = projectRoot
        if settings.lastProjectRoot != projectRoot {
            updateSettings { $0.lastProjectRoot = projectRoot }
        }
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        activeTabByProject[key] = tab
        if let target = recentActivityTarget {
            let targetMatches: Bool = {
                switch tab {
                case .main: return target.isMain && ThemeCatalog.normalizeProjectKey(target.projectRoot) == key
                case .worktree(let p): return ThemeCatalog.normalizeProjectKey(p) == ThemeCatalog.normalizeProjectKey(target.worktreePath)
                case .pr: return false
                }
            }()
            if targetMatches { recentActivityTarget = nil }
        }
        Task {
            switch tab {
            case .main:
                await loadRepo(projectRoot, focusFilePath: focusFilePath)
            case .worktree(let wtPath):
                await loadRepo(wtPath, focusFilePath: focusFilePath)
            case .pr(let num):
                await loadPrWorkspace(projectRoot: projectRoot, prNumber: num)
            }
        }
    }

    func closePrTab(projectRoot: String, prNumber: UInt64) {
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        var list = closedPrNumbersByProject[key] ?? []
        if !list.contains(prNumber) {
            list.append(prNumber)
        }
        closedPrNumbersByProject[key] = list
        if case .pr(let cur) = activeTabByProject[key], cur == prNumber {
            selectProjectTab(projectRoot: projectRoot, tab: .main)
        }
    }

    func reopenAllPrTabs(projectRoot: String) {
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        closedPrNumbersByProject[key] = []
    }

    func refreshProjectWorktrees(_ projectRoot: String, autoFocusIfDefault: Bool = false) async {
        let url = URL(fileURLWithPath: projectRoot)
        if let wts = try? await Task.detached(operation: {
            try GitProcessRunner.shared.probeWorktreesActivity(repoURL: url)
        }).value {
            let key = ThemeCatalog.normalizeProjectKey(projectRoot)
            worktreesByProject[key] = wts

            if autoFocusIfDefault, liveFollowEnabled,
               activeTabByProject[key] == nil,
               ThemeCatalog.normalizeProjectKey(activeProjectRoot ?? "") == key,
               let hottest = pickMostActiveWorktree(from: wts),
               !hottest.isMain,
               isRecentEpoch(hottest.lastActivityEpoch) || isWorktreeLive(hottest)
            {
                activeTabByProject[key] = .worktree(path: hottest.path)
                await loadRepo(hottest.path, silent: true)
            }
        }
    }

    func refreshProjectPrs(_ projectRoot: String) async {
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        prLoadingByProject[key] = true
        prErrorByProject[key] = nil
        do {
            let (prs, _) = try await Task.detached {
                try GitProcessRunner.shared.fetchForgePrs(repoURL: URL(fileURLWithPath: projectRoot))
            }.value
            prsByProject[key] = prs
        } catch {
            prErrorByProject[key] = error.localizedDescription
        }
        prLoadingByProject[key] = false
    }

    func refreshProjectStacks(_ projectRoot: String) async {
        let key = ThemeCatalog.normalizeProjectKey(projectRoot)
        if let nodes = try? await Task.detached(operation: {
            try GitProcessRunner.shared.detectBranchStacks(repoURL: URL(fileURLWithPath: projectRoot)).0
        }).value {
            stackBranchesByProject[key] = nodes
        }
    }

    func loadPrWorkspace(projectRoot: String, prNumber: UInt64) async {
        prDetailLoading = true
        activePrDetail = nil
        activePrFileDiff = nil
        do {
            let (detail, ev) = try await Task.detached {
                try GitProcessRunner.shared.getPrDetail(repoURL: URL(fileURLWithPath: projectRoot), prNumber: prNumber)
            }.value
            appendCommandEvent(ev)
            activePrDetail = detail
            if let first = detail.files.first {
                let (diff, diffEv) = try await Task.detached {
                    try GitProcessRunner.shared.getPrFileDiff(repoURL: URL(fileURLWithPath: projectRoot), prNumber: prNumber, filePath: first.path)
                }.value
                appendCommandEvent(diffEv)
                activePrFileDiff = diff
            }
        } catch {
            self.error = error.localizedDescription
        }
        prDetailLoading = false
    }

    // MARK: - Commit & Working File Inspection

    func selectCommit(_ oid: String) {
        if selectedCommitOid != oid {
            commitDetail = nil
            commitFileDiff = nil
        }
        selectedCommitOid = oid
        guard let root = summary?.rootPath else { return }
        Task {
            await loadCommitDetail(oid: oid, repoPath: root)
        }
    }

    func loadCommitDetail(oid: String, repoPath: String) async {
        commitDetailGeneration &+= 1
        let gen = commitDetailGeneration
        commitFileDiffGeneration &+= 1
        let fileGen = commitFileDiffGeneration

        do {
            let prevFilePath = (commitDetail?.commit.oid == oid) ? commitFileDiff?.path : nil
            let (detail, ev) = try await Task.detached {
                try GitProcessRunner.shared.readCommitDetail(repoURL: URL(fileURLWithPath: repoPath), oid: oid)
            }.value

            guard commitDetailGeneration == gen,
                  selectedCommitOid == oid,
                  ThemeCatalog.normalizeProjectKey(summary?.rootPath ?? "") == ThemeCatalog.normalizeProjectKey(repoPath) else {
                return
            }

            commitDetail = detail
            commitFileDiff = nil
            appendCommandEvent(ev)
            if let targetFile = (prevFilePath.flatMap { p in detail.files.first { $0.path == p } } ?? detail.files.first) {
                let (diff, diffEv) = try await Task.detached {
                    try GitProcessRunner.shared.diffCommitFile(repoURL: URL(fileURLWithPath: repoPath), oid: oid, filePath: targetFile.path)
                }.value

                guard commitDetailGeneration == gen,
                      commitFileDiffGeneration == fileGen,
                      selectedCommitOid == oid,
                      ThemeCatalog.normalizeProjectKey(summary?.rootPath ?? "") == ThemeCatalog.normalizeProjectKey(repoPath) else {
                    return
                }

                commitFileDiff = diff
                appendCommandEvent(diffEv)
            }
        } catch {
            // ignore transient selection errors
        }
    }

    func inspectCommitFile(oid: String, filePath: String) {
        guard let root = summary?.rootPath else { return }
        commitFileDiffGeneration &+= 1
        let fileGen = commitFileDiffGeneration
        let repoPath = root
        Task {
            do {
                let (diff, ev) = try await Task.detached {
                    try GitProcessRunner.shared.diffCommitFile(repoURL: URL(fileURLWithPath: repoPath), oid: oid, filePath: filePath)
                }.value
                guard commitFileDiffGeneration == fileGen,
                      selectedCommitOid == oid,
                      ThemeCatalog.normalizeProjectKey(summary?.rootPath ?? "") == ThemeCatalog.normalizeProjectKey(repoPath) else {
                    return
                }
                commitFileDiff = diff
                appendCommandEvent(ev)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func openCommitFileFullModal(oid: String, filePath: String) {
        guard let root = summary?.rootPath else { return }
        fullFileModalCommitOid = oid
        fullFileModalFilePath = filePath
        fullFileModalDiff = nil
        fullFileModalError = nil
        fullFileModalLoading = true
        fullFileModalOpen = true

        Task {
            do {
                let (diff, ev) = try await Task.detached {
                    try GitProcessRunner.shared.diffCommitFile(
                        repoURL: URL(fileURLWithPath: root),
                        oid: oid,
                        filePath: filePath,
                        fullContext: true
                    )
                }.value
                guard fullFileModalCommitOid == oid, fullFileModalFilePath == filePath else { return }
                fullFileModalDiff = diff
                fullFileModalLoading = false
                appendCommandEvent(ev)
            } catch {
                guard fullFileModalCommitOid == oid, fullFileModalFilePath == filePath else { return }
                fullFileModalError = error.localizedDescription
                fullFileModalLoading = false
            }
        }
    }

    func loadBranchNetSummary(repoPath: String) async {
        let prevPath = branchFileDiff?.path
        do {
            let net = try await Task.detached {
                try GitProcessRunner.shared.readBranchNetSummary(repoURL: URL(fileURLWithPath: repoPath))
            }.value
            branchNetSummary = net
            if let net,
               let target = (prevPath.flatMap { p in net.files.first { $0.path == p } } ?? net.files.first) {
                let (diff, ev) = try await Task.detached {
                    try GitProcessRunner.shared.diffRangeFile(
                        repoURL: URL(fileURLWithPath: repoPath),
                        baseOid: net.baseOid,
                        headOid: net.headOid,
                        filePath: target.path
                    )
                }.value
                branchFileDiff = diff
                appendCommandEvent(ev)
            } else {
                branchFileDiff = nil
            }
        } catch {
            branchNetSummary = nil
            branchFileDiff = nil
        }
    }

    func inspectBranchFile(_ filePath: String) {
        guard let root = summary?.rootPath, let net = branchNetSummary else { return }
        Task {
            do {
                let (diff, ev) = try await Task.detached {
                    try GitProcessRunner.shared.diffRangeFile(
                        repoURL: URL(fileURLWithPath: root),
                        baseOid: net.baseOid,
                        headOid: net.headOid,
                        filePath: filePath
                    )
                }.value
                branchFileDiff = diff
                appendCommandEvent(ev)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func selectWorkingFile(_ file: WorkingTreeFile?) {
        selectedWorkingFile = file
        guard let root = summary?.rootPath else { return }
        Task {
            await loadWorkingDiff(repoPath: root, file: file)
        }
    }

    func loadWorkingDiff(repoPath: String, file: WorkingTreeFile?) async {
        guard let file else {
            activeWorkingDiff = nil
            activeImageDiff = nil
            return
        }
        do {
            if GitProcessRunner.isImagePath(file.path) {
                let img = await Task.detached {
                    GitProcessRunner.shared.readImageDiffData(repoURL: URL(fileURLWithPath: repoPath), filePath: file.path, staged: file.staged)
                }.value
                activeImageDiff = img
                activeWorkingDiff = nil
            } else {
                activeImageDiff = nil
                let (diff, ev) = try await Task.detached {
                    try GitProcessRunner.shared.diffWorkingFile(
                        repoURL: URL(fileURLWithPath: repoPath),
                        filePath: file.path,
                        staged: file.staged,
                        isUntracked: file.status == .untracked
                    )
                }.value
                activeWorkingDiff = diff
                appendCommandEvent(ev)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Mutations & Safety Wrapper

    @discardableResult
    func runMutation(refreshWorkspace: Bool = false, _ work: @escaping @Sendable (URL) throws -> MutationResult) async -> Bool {
        guard let root = summary?.rootPath else { return false }
        let rootURL = URL(fileURLWithPath: root)
        loading = true
        error = nil
        do {
            let res = try await Task.detached {
                try work(rootURL)
            }.value
            appendCommandEvent(res.commandEvent)
            showToast(.success, res.summary)
            await loadRepo(root)
            if refreshWorkspace {
                let folders = settings.workspaceFolders
                let map = await Task.detached {
                    GitProcessRunner.shared.scanWorkspaceFolders(folders)
                }.value
                reposByFolderId = map
                rebuildFlattenedWorkspaceRepos()
            }
            loading = false
            return true
        } catch {
            let msg = error.localizedDescription
            self.error = msg
            showToast(.error, msg)
            await loadRepo(root)
            loading = false
            return false
        }
    }

    // MARK: - Ghost Dry-Run Drag & Drop

    func startGhostDrag(refLabel: String, oid: String) {
        dragSource = (refLabel, oid)
    }

    func hoverGhostTarget(targetOid: String, targetRef: String) {
        guard let root = summary?.rootPath, let src = dragSource else { return }
        guard src.oid != targetOid, ghostTargetOid != targetOid else { return }
        ghostTargetOid = targetOid
        ghostWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let (preview, ev) = try? await Task.detached(operation: {
                    try GitProcessRunner.shared.dryRunMergeTree(repoURL: URL(fileURLWithPath: root), baseRef: targetRef, headRef: src.refLabel)
                }).value {
                    self.dryRunPreview = preview
                    self.appendCommandEvent(ev)
                }
            }
        }
        ghostWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    func clearGhostDrag() {
        ghostWork?.cancel()
        ghostWork = nil
        dragSource = nil
        ghostTargetOid = nil
    }

    func dropGhost(targetOid: String, targetRef: String) {
        let src = dragSource
        clearGhostDrag()
        guard let sum = summary, let src, src.oid != targetOid else { return }
        Task {
            await runMutation { repoURL in
                let runner = GitProcessRunner.shared
                if sum.headRef != targetRef && sum.localBranches.contains(where: { $0.name == targetRef }) {
                    _ = try runner.checkoutBranch(repoURL: repoURL, branchName: targetRef)
                }
                return try runner.mergeBranch(repoURL: repoURL, sourceRef: src.refLabel)
            }
        }
    }

    func runManualDryRun(baseRef: String, headRef: String) {
        guard let root = summary?.rootPath else { return }
        loading = true
        Task {
            do {
                let (preview, ev) = try await Task.detached {
                    try GitProcessRunner.shared.dryRunMergeTree(repoURL: URL(fileURLWithPath: root), baseRef: baseRef, headRef: headRef)
                }.value
                dryRunPreview = preview
                appendCommandEvent(ev)
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }

    func refreshDoctor() {
        let path = summary?.rootPath
        Task {
            let report = await Task.detached {
                DoctorEngine.runDoctor(repoPath: path)
            }.value
            doctorReport = report
        }
    }

    func toggleCapsuleExpanded(_ id: String) {
        if expandedCapsuleIds.contains(id) {
            expandedCapsuleIds.remove(id)
        } else {
            expandedCapsuleIds.insert(id)
        }
    }
}
