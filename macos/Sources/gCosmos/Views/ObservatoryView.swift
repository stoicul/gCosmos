import AppKit
import SwiftUI
import gCosmosCore

struct ObservatoryView: View {
    @ObservedObject var store: ObservatoryStore

    var body: some View {
        let appearance = store.effectiveAppearance
        let isTranslucent = store.settings.backdropEffect != .none
            || appearance.surfaceOpacity < 0.99
            || store.settings.translucentChrome

        ZStack {
            if store.settings.backdropEffect != .none {
                VisualEffectBackground(
                    effect: store.settings.backdropEffect,
                    isLight: appearance.theme.isLight
                )
            } else if !isTranslucent {
                appearance.obsidianColor
            }

            // Subtle Cosmos ambient radial glow matching Windows app.css
            RadialGradient(
                colors: [appearance.secondaryAccentColor.opacity(0.08), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 480
            )
            .allowsHitTesting(false)

            RadialGradient(
                colors: [appearance.accentColor.opacity(0.08), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 420
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topbar(appearance: appearance)

                if store.activeOperation != .none && store.activeView != .conflicts {
                    HStack {
                        Text("\(store.activeOperation.rawValue.uppercased()) IN PROGRESS · \(store.conflictedFiles.count) conflicted file(s)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(Color(hex: "#FDE68A"))
                        Spacer()
                        CosmosButton(title: "Open Block-Lego Resolver", appearance: appearance, primary: true, compact: true) {
                            store.activeView = .conflicts
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#F59E0B", alpha: 0.16))
                }

                if let err = store.error {
                    HStack {
                        Text(err)
                            .font(.system(size: 11.5))
                            .foregroundColor(Color(hex: "#FDA4AF"))
                            .lineLimit(2)
                        Spacer()
                        CosmosButton(title: "Dismiss", appearance: appearance, compact: true) {
                            store.error = nil
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#F43F5E", alpha: 0.18))
                }

                HStack(spacing: 0) {
                    if !store.zenDiff {
                        ProjectsSidebarView(store: store, appearance: appearance)
                    }

                    VStack(spacing: 0) {
                        if !store.zenDiff {
                            ProjectTabBarView(store: store, appearance: appearance)
                        }

                        if case .pr = store.currentProjectTab, let root = store.activeProjectRoot {
                            PrTabView(store: store, projectRoot: root, appearance: appearance)
                        } else {
                            activeWorkspaceView(appearance: appearance)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                CommandTapeView(store: store, appearance: appearance)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if appearance.ambientEffect != .none {
                AmbientEffectOverlay(
                    effect: appearance.ambientEffect,
                    intensity: appearance.ambientEffectIntensity,
                    activityPulse: store.activityPulse,
                    isPaused: !store.isWindowVisible,
                    isLowPowerMode: store.isLowPowerMode
                )
                .equatable()
            }

            if let toast = store.toast {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(toast.message)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(appearance.textPrimaryColor)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(appearance.elevatedColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(toastColor(toast.kind), lineWidth: 1.5)
                            )
                            .shadow(radius: 10)
                    }
                    .padding(.trailing, 18)
                    .padding(.bottom, 40)
                }
                .allowsHitTesting(false)
            }

            WindowAppearanceConfigurator(
                isTranslucent: isTranslucent,
                isLight: appearance.theme.isLight,
                obsidianBg: NSColor(
                    srgbRed: appearance.theme.bgObsidian.r,
                    green: appearance.theme.bgObsidian.g,
                    blue: appearance.theme.bgObsidian.b,
                    alpha: 1.0
                )
            )
            .frame(width: 0, height: 0)
        }
        .preferredColorScheme(appearance.theme.isLight ? .light : .dark)
        .onAppear {
            store.bootstrap()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            store.flushSettings()
        }
        .sheet(isPresented: $store.settingsOpen, onDismiss: { store.flushSettings() }) {
            SettingsModalView(store: store, appearance: appearance)
        }
        .sheet(isPresented: $store.timeMachineOpen) {
            TimeMachineSheetView(store: store, appearance: appearance)
        }
        .sheet(isPresented: $store.exposeOpen) {
            MultiRepoExposeSheetView(store: store, appearance: appearance)
        }
        .sheet(isPresented: $store.doctorOpen) {
            GitDoctorSheetView(store: store, appearance: appearance)
        }
        .sheet(isPresented: $store.cloneInitOpen) {
            CloneInitSheetView(store: store, appearance: appearance)
        }
        .sheet(isPresented: $store.commandPaletteOpen) {
            CommandPaletteSheetView(store: store, appearance: appearance)
        }
        .sheet(isPresented: $store.fullFileModalOpen) {
            FullFileDiffSheetView(store: store, appearance: appearance)
        }
    }

    // MARK: - Top Toolbar

    private func topbar(appearance: EffectiveAppearance) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let showRepoInput = w >= 1120
            let compactTabs = w < 1260

            HStack(spacing: 8) {
                // Brand logo only (title & tagline already live in the window title bar)
                BrandLogo(size: 26)
                    .help("Git Cosmos")

                // 6 Mode Tabs
                HStack(spacing: 2) {
                    ForEach(ObservatoryTab.allCases) { tab in
                        let isActive = store.activeView == tab
                        Button {
                            if case .pr = store.currentProjectTab, let root = store.activeProjectRoot {
                                store.selectProjectTab(projectRoot: root, tab: .main)
                            }
                            store.activeView = tab
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: iconName(for: tab))
                                    .font(.system(size: 10.5))
                                Text(tab.rawValue)
                                    .font(.system(size: compactTabs ? 11 : 11.5, weight: isActive ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                if tab == .live && store.hasAnyLiveActivity {
                                    Circle()
                                        .fill(Color(hex: "#34D399"))
                                        .frame(width: 6, height: 6)
                                }
                                if tab == .staging && !store.workingTree.isEmpty {
                                    BadgePill(text: "\(store.workingTree.count)", color: appearance.accentColor)
                                }
                                if tab == .conflicts && !store.conflictedFiles.isEmpty {
                                    BadgePill(text: "\(store.conflictedFiles.count)", color: Color(hex: "#F43F5E"))
                                }
                            }
                            .foregroundColor(isActive ? appearance.accentColor : appearance.textSecondaryColor)
                            .padding(.horizontal, compactTabs ? 6 : 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(isActive ? appearance.accentColor.opacity(0.16) : Color.clear))
                        }
                        .buttonStyle(.plain)
                        .help(tabHelpText(for: tab))
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(appearance.obsidianColor))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(appearance.borderSubtleColor, lineWidth: 1))
                .fixedSize(horizontal: true, vertical: false)

                // Flexible Repo Bar
                HStack(spacing: 4) {
                    if showRepoInput {
                        CosmosTextField(
                            placeholder: "Local repository path...",
                            text: $store.repoInput,
                            appearance: appearance,
                            monospaced: true
                        ) {
                            store.selectProject(store.repoInput)
                        }
                        .frame(minWidth: 80, maxWidth: 210)
                    }

                    CosmosIconButton(icon: "folder", appearance: appearance, primary: true, helpText: "Open Repository Folder") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            store.repoInput = url.path
                            store.selectProject(url.path)
                        }
                    }

                    CosmosIconButton(
                        icon: "arrow.clockwise",
                        appearance: appearance,
                        disabled: store.summary == nil || store.loading,
                        helpText: "Refresh (⌘R)"
                    ) {
                        if let root = store.summary?.rootPath {
                            Task { await store.loadRepo(root) }
                        }
                    }
                }

                Spacer(minLength: 4)

                UpdateBadgePill(store: store, appearance: appearance)

                // Quick Actions (always visible, never clipped)
                HStack(spacing: 4) {
                    CosmosIconButton(
                        icon: "icloud.and.arrow.down",
                        appearance: appearance,
                        disabled: store.summary == nil || store.loading,
                        helpText: "Fetch Remotes"
                    ) {
                        Task { await store.runMutation { try GitProcessRunner.shared.fetchRemote(repoURL: $0, remote: nil) } }
                    }

                    CosmosIconButton(
                        icon: "arrow.down.to.line",
                        appearance: appearance,
                        disabled: store.summary == nil || store.loading,
                        helpText: store.settings.defaultPullRebase ? "Pull (--rebase)" : "Pull"
                    ) {
                        let rb = store.settings.defaultPullRebase
                        Task { await store.runMutation { try GitProcessRunner.shared.pullCurrent(repoURL: $0, rebase: rb) } }
                    }

                    CosmosIconButton(
                        icon: "arrow.up.to.line",
                        appearance: appearance,
                        disabled: store.summary == nil || store.loading,
                        helpText: "Push"
                    ) {
                        Task { await store.runMutation { try GitProcessRunner.shared.pushCurrent(repoURL: $0, forceWithLease: false) } }
                    }

                    Rectangle()
                        .fill(appearance.borderSubtleColor)
                        .frame(width: 1, height: 18)
                        .padding(.horizontal, 2)

                    CosmosIconButton(icon: "square.grid.2x2", appearance: appearance, color: Color(hex: "#38BDF8"), helpText: "Multi-Repo Exposé (⌘⇧O)") {
                        store.exposeOpen = true
                    }

                    CosmosIconButton(icon: "clock.arrow.circlepath", appearance: appearance, color: Color(hex: "#A855F7"), helpText: "Visual Time Machine (⌘⇧T)") {
                        store.timeMachineOpen = true
                    }

                    CosmosIconButton(icon: "plus", appearance: appearance, helpText: "Clone / Init Repository") {
                        store.cloneInitOpen = true
                    }

                    CosmosIconButton(icon: "command", appearance: appearance, helpText: "Command Palette (⌘K)") {
                        store.commandPaletteOpen = true
                    }

                    CosmosIconButton(icon: "checkmark.shield", appearance: appearance, color: Color(hex: "#34D399"), helpText: "Git Doctor") {
                        store.doctorOpen = true
                        store.refreshDoctor()
                    }

                    Rectangle()
                        .fill(appearance.borderSubtleColor)
                        .frame(width: 1, height: 18)
                        .padding(.horizontal, 2)

                    CosmosIconButton(icon: "gearshape", appearance: appearance, color: appearance.accentColor, helpText: "Settings (⌘,)") {
                        store.openSettings(tab: .appearance)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .frame(width: geo.size.width, height: 48, alignment: .leading)
        }
        .frame(height: 48)
        .background(appearance.chromeColor)
        .overlay(alignment: .bottom) {
            Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
        }
        .clipped()
    }

    @ViewBuilder
    private func activeWorkspaceView(appearance: EffectiveAppearance) -> some View {
        switch store.activeView {
        case .live:
            LiveWorkspaceView(store: store, appearance: appearance)
        case .history:
            HistoryWorkspaceView(store: store, appearance: appearance)
        case .constellation:
            ConstellationWorkspaceView(store: store, appearance: appearance)
        case .staging:
            StagingWorkbenchView(store: store, appearance: appearance)
        case .conflicts:
            ConflictResolverView(store: store, appearance: appearance)
        case .rebase:
            RebaseStudioView(store: store, appearance: appearance)
        case .orbit:
            OrbitStudioView(store: store, appearance: appearance)
        case .explore:
            ArchaeologyStudioView(store: store, appearance: appearance)
        }
    }

    private func iconName(for tab: ObservatoryTab) -> String {
        switch tab {
        case .live: return "dot.radiowaves.left.and.right"
        case .history: return "arrow.triangle.branch"
        case .constellation: return "point.3.connected.trianglepath.dotted"
        case .staging: return "tray.and.arrow.up"
        case .conflicts: return "exclamationmark.triangle"
        case .rebase: return "wand.and.stars"
        case .orbit: return "square.stack.3d.up"
        case .explore: return "safari"
        }
    }

    private func tabHelpText(for tab: ObservatoryTab) -> String {
        switch tab {
        case .live: return "Live Activity Monitor across active worktrees and editors (⌘1)"
        case .history: return "Git History commit graph and file inspector (⌘2)"
        case .constellation: return "Constellation topology map of branches, worktrees, and PRs (⌘3)"
        case .staging: return "Staging Workbench & Commit Buckets (⌘4)"
        case .conflicts: return "Block-Lego 3-way Conflict Resolver (⌘5)"
        case .rebase: return "Visual Rebase Studio & Smart Hunk Absorb (⌘6)"
        case .orbit: return "Worktree Orbit, Stacked Branches, Submodules & LFS (⌘7)"
        case .explore: return "Repository Archaeology, Blame & Bisect (⌘8)"
        }
    }

    private func toastColor(_ kind: ToastKind) -> Color {
        switch kind {
        case .success: return Color(hex: "#34D399")
        case .error: return Color(hex: "#F43F5E")
        case .info: return Color(hex: "#38BDF8")
        }
    }
}

private struct UpdateBadgePill: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    var body: some View {
        switch store.updateStatus {
        case .available(let release):
            Button {
                Task { await store.installAvailableUpdate() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text("Update v\(release.version)")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundColor(Color(hex: "#FBBF24"))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color(hex: "#F59E0B").opacity(0.16))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color(hex: "#F59E0B").opacity(0.55), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Click to auto-update to gCosmos v\(release.version) and restart")

        case .downloading(let release, let progress):
            let pct = progress.map { Int(($0 * 100).rounded()) }
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text(pct.map { "Updating v\(release.version) \($0)%" } ?? "Downloading v\(release.version)...")
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundColor(appearance.accentColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(appearance.obsidianColor)
                        if let progress {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(appearance.accentColor.opacity(0.24))
                                .frame(width: max(0, g.size.width * min(1.0, max(0.0, progress))))
                        }
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(appearance.accentColor.opacity(0.55), lineWidth: 1)
            )
            .help("Downloading gCosmos v\(release.version)...")

        case .installing(let release):
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("Installing v\(release.version)...")
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundColor(Color(hex: "#34D399"))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: "#10B981").opacity(0.16)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#10B981").opacity(0.55), lineWidth: 1))

        case .failed(let message, let release):
            if let release {
                Button {
                    Task { await store.installAvailableUpdate() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                        Text("Retry v\(release.version)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundColor(Color(hex: "#F43F5E"))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: "#F43F5E").opacity(0.15)))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#F43F5E").opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Update failed: \(message)\nClick to retry v\(release.version)")
            } else {
                EmptyView()
            }

        case .idle, .checking, .upToDate:
            EmptyView()
        }
    }
}
