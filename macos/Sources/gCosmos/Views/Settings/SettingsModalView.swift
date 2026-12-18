import AppKit
import SwiftUI
import gCosmosCore

struct SettingsModalView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var tab: SettingsTab = .appearance
    @State private var selectedProject: String = ""
    @State private var gitScopeGlobal = true
    @State private var gitConfig = GitConfigSettings()
    @State private var gitLoading = false
    @State private var gitSaving = false
    @State private var gitError: String?
    @State private var wsPathDraft = ""

    var body: some View {
        VStack(spacing: 0) {
            // Topbar
            HStack {
                Image(systemName: "gearshape.fill")
                    .foregroundColor(appearance.accentColor)
                Text("gCosmos Settings — Git, Themes, Transparency & Modes")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Button("Done") {
                    store.flushSettings()
                    store.settingsOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(14)

            Divider()

            Picker("Settings Tab", selection: $tab) {
                ForEach(SettingsTab.allCases) { t in
                    if t == .projects {
                        Text("Project Themes (\(store.settings.projectAppearances.count))").tag(t)
                    } else {
                        Text(t.rawValue).tag(t)
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .appearance:
                        appearanceTab
                    case .projects:
                        projectsTab
                    case .git:
                        gitWorkspaceTab
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 780, height: 600)
        .onAppear {
            tab = store.settingsInitialTab
            selectedProject = store.settingsFocusProject ?? store.activeProjectRoot ?? store.workspaceRepos.first?.rootPath ?? ""
            wsPathDraft = store.settings.workspacePath
            if tab == .git { loadGitConfig() }
        }
        .onChange(of: tab) { newTab in
            if newTab == .git { loadGitConfig() }
        }
        .onChange(of: gitScopeGlobal) { _ in
            if tab == .git { loadGitConfig() }
        }
    }

    // MARK: - Appearance & Modes

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Ambient & Seasonal Modes") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("Active Ambient Mode", selection: Binding(
                            get: { store.settings.ambientEffect },
                            set: { store.applyAmbientMode($0, applyFullPreset: false) }
                        )) {
                            ForEach(ThemeCatalog.ambientModes) { mode in
                                Text(mode.label).tag(mode.id)
                            }
                        }
                        .frame(width: 280)

                        Spacer()

                        ForEach(ThemeCatalog.ambientModes.filter { $0.preset != nil }) { mode in
                            let applied = store.settings.ambientEffect == mode.id && store.settings.theme == mode.preset?.themeId
                            Button(applied ? "Reset \(mode.shortLabel) Look" : "Apply Full \(mode.shortLabel) Theme") {
                                store.applyAmbientMode(applied ? .none : mode.id, applyFullPreset: true)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(appearance.accentColor)
                        }
                    }

                    if store.settings.ambientEffect != .none {
                        HStack {
                            Text("Effect Intensity: \(Int(store.settings.ambientEffectIntensity * 100))%")
                                .font(.system(size: 11.5))
                            Slider(
                                value: Binding(
                                    get: { store.settings.ambientEffectIntensity },
                                    set: { val in store.updateSettings { $0.ambientEffectIntensity = val } }
                                ),
                                in: 0.15...1.0
                            )
                        }
                    }
                    Text(ThemeCatalog.ambientSpec(for: store.settings.ambientEffect).description)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .padding(8)
            }

            GroupBox("Global Color Theme (Cosmos, Developer & macOS Classic)") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 8)], spacing: 8) {
                    ForEach(ThemeCatalog.presets) { preset in
                        let isSelected = store.settings.theme == preset.id
                        Button {
                            store.updateSettings { $0.theme = preset.id }
                        } label: {
                            HStack(spacing: 8) {
                                Text("G")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(Color(hex: preset.swatchFg))
                                    .frame(width: 22, height: 22)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: preset.swatchBg)))
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: preset.swatchAccent), lineWidth: 1.5))
                                Text(preset.label)
                                    .font(.system(size: 11.5, weight: isSelected ? .bold : .regular))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? appearance.accentColor.opacity(0.18) : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(isSelected ? appearance.accentColor : Color.secondary.opacity(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }

            GroupBox("Global Accent Color") {
                HStack(spacing: 8) {
                    Button("Theme Default") {
                        store.updateSettings { $0.accentColor = nil }
                    }
                    .buttonStyle(.bordered)
                    ForEach(ThemeCatalog.accentSwatches) { sw in
                        let selected = store.settings.accentColor?.caseInsensitiveCompare(sw.color) == .orderedSame
                        Button {
                            store.updateSettings { $0.accentColor = sw.color }
                        } label: {
                            Circle()
                                .fill(Color(hex: sw.color))
                                .frame(width: 20, height: 20)
                                .overlay(Circle().stroke(Color.white, lineWidth: selected ? 2.5 : 0))
                        }
                        .buttonStyle(.plain)
                        .help(sw.label)
                    }
                    Spacer()
                }
                .padding(8)
            }

            GroupBox("Transparency & macOS Translucent Vibrancy") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Surface Background Opacity: \(Int(store.settings.surfaceOpacity * 100))%")
                            .frame(width: 220, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { store.settings.surfaceOpacity },
                                set: { val in store.updateSettings { $0.surfaceOpacity = val } }
                            ),
                            in: 0.20...1.0
                        )
                    }

                    HStack {
                        Picker("macOS Vibrancy Material", selection: Binding(
                            get: { store.settings.backdropEffect },
                            set: { eff in
                                store.updateSettings { s in
                                    s.backdropEffect = eff
                                    if eff != .none && s.surfaceOpacity >= 0.90 {
                                        s.surfaceOpacity = 0.68
                                    }
                                }
                            }
                        )) {
                            ForEach(BackdropEffect.allCases, id: \.self) { eff in
                                Text(eff.macLabel).tag(eff)
                            }
                        }
                        .frame(width: 340)
                        Spacer()
                    }

                    Toggle("Also make sidebar, tab bar & top toolbar translucent", isOn: Binding(
                        get: { store.settings.translucentChrome },
                        set: { checked in
                            store.updateSettings { s in
                                s.translucentChrome = checked
                                if checked && s.surfaceOpacity >= 0.90 {
                                    s.surfaceOpacity = 0.72
                                }
                            }
                        }
                    ))

                    HStack {
                        Text("Code & Diff Font Size:")
                        Stepper(
                            "\(Int(store.settings.monoFontSize)) pt",
                            value: Binding(
                                get: { store.settings.monoFontSize },
                                set: { val in store.updateSettings { $0.monoFontSize = max(10, min(18, val)) } }
                            ),
                            in: 10...18
                        )
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - Project Themes

    private var projectsTab: some View {
        let key = ThemeCatalog.normalizeProjectKey(selectedProject)
        let override = store.settings.projectAppearances[key]
        let resolved = selectedProject.isEmpty ? nil : ThemeCatalog.resolveEffectiveAppearance(settings: store.settings, projectRoot: selectedProject)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Customize color themes, accent colors, background opacity, and snowfall individually for each project (inherited automatically by linked worktrees).")
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            Picker("Select Project", selection: $selectedProject) {
                ForEach(store.workspaceRepos) { repo in
                    let hasCustom = store.settings.projectAppearances[ThemeCatalog.normalizeProjectKey(repo.rootPath)] != nil
                    Text("\(repo.repoName)\(hasCustom ? " ★ (Custom)" : "") — \(repo.rootPath)").tag(repo.rootPath)
                }
            }

            if !selectedProject.isEmpty, let resolved {
                HStack {
                    Circle().fill(resolved.accentColor).frame(width: 10, height: 10)
                    Text(resolved.theme.label).bold()
                    BadgePill(text: "\(Int(resolved.surfaceOpacity * 100))% opacity", color: resolved.accentColor)
                    if resolved.ambientEffect == .snowfall {
                        BadgePill(text: "Snowfall", color: Color(hex: "#A855F7"))
                    }
                    Spacer()
                    Button("Reset Project to Global") {
                        store.setProjectAppearance(projectRoot: selectedProject, update: nil)
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).stroke(resolved.accentColor, lineWidth: 1))

                GroupBox("Project Color Theme") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 8)], spacing: 8) {
                        Button("App Default") {
                            store.clearProjectAppearanceField(projectRoot: selectedProject, themeId: true)
                        }
                        .buttonStyle(.bordered)
                        ForEach(ThemeCatalog.presets) { preset in
                            let sel = override?.themeId == preset.id
                            Button(preset.label) {
                                store.setProjectAppearance(projectRoot: selectedProject, update: ProjectAppearanceOverride(themeId: preset.id))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(sel ? Color(hex: preset.swatchAccent) : Color.secondary.opacity(0.25))
                        }
                    }
                    .padding(8)
                }

                GroupBox("Project Accent, Opacity & Ambient") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Button("Default") {
                                store.clearProjectAppearanceField(projectRoot: selectedProject, accentColor: true)
                            }
                            .buttonStyle(.bordered)
                            ForEach(ThemeCatalog.accentSwatches) { sw in
                                Button {
                                    store.setProjectAppearance(projectRoot: selectedProject, update: ProjectAppearanceOverride(accentColor: sw.color))
                                } label: {
                                    Circle()
                                        .fill(Color(hex: sw.color))
                                        .frame(width: 18, height: 18)
                                        .overlay(Circle().stroke(Color.white, lineWidth: override?.accentColor?.caseInsensitiveCompare(sw.color) == .orderedSame ? 2 : 0))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack {
                            Text("Project Opacity: \(override?.surfaceOpacity.map { "\(Int($0 * 100))%" } ?? "Global")")
                                .frame(width: 170, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { override?.surfaceOpacity ?? store.settings.surfaceOpacity },
                                    set: { store.setProjectAppearance(projectRoot: selectedProject, update: ProjectAppearanceOverride(surfaceOpacity: $0)) }
                                ),
                                in: 0.20...1.0
                            )
                            if override?.surfaceOpacity != nil {
                                Button("Reset") {
                                    store.clearProjectAppearanceField(projectRoot: selectedProject, opacity: true)
                                }
                            }
                        }

                        HStack {
                            Text("Ambient Mode:")
                            Button("Inherit Global") {
                                store.clearProjectAppearanceField(projectRoot: selectedProject, ambient: true)
                            }
                            .buttonStyle(.bordered)
                            ForEach(ThemeCatalog.ambientModes) { mode in
                                Button(mode.label) {
                                    store.setProjectAppearance(projectRoot: selectedProject, update: ProjectAppearanceOverride(ambientEffect: mode.id))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(override?.ambientEffect == mode.id ? resolved.accentColor : Color.secondary.opacity(0.25))
                            }
                        }
                    }
                    .padding(8)
                }
            }
        }
    }

    // MARK: - Git & Workspace

    private var gitWorkspaceTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Spaces / Workspace Folders (Recursive Discovery)") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Add multiple root folders (e.g. Personal, Work, Clients). gCosmos recursively discovers nested Git repositories up to each space's scan depth.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)

                    ForEach(store.settings.workspaceFolders) { folder in
                        HStack(spacing: 8) {
                            TextField("Name", text: Binding(
                                get: { folder.name },
                                set: { store.updateWorkspaceFolder(id: folder.id, name: $0) }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 130)

                            Text(folder.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Picker("Depth", selection: Binding(
                                get: { folder.maxDepth },
                                set: { store.updateWorkspaceFolder(id: folder.id, maxDepth: $0) }
                            )) {
                                ForEach(1...5, id: \.self) { d in
                                    Text("Depth \(d)").tag(d)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 92)

                            Button {
                                store.removeWorkspaceFolder(id: folder.id)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(Color(hex: "#F43F5E"))
                            }
                            .buttonStyle(.plain)
                            .disabled(store.settings.workspaceFolders.count <= 1)
                            .help("Remove Space")
                        }
                    }

                    HStack(spacing: 8) {
                        Button("Add Space / Folder...") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            panel.allowsMultipleSelection = false
                            panel.prompt = "Add Space"
                            if panel.runModal() == .OK, let url = panel.url {
                                store.addWorkspaceFolder(path: url.path)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appearance.accentColor)

                        Button("Rescan All Spaces") {
                            Task { await store.rescanWorkspace() }
                        }
                        .buttonStyle(.bordered)
                    }

                    Divider()

                    HStack(spacing: 16) {
                        Stepper("Commit Limit: \(store.settings.commitLimit)", value: Binding(
                            get: { store.settings.commitLimit },
                            set: { val in store.updateSettings { $0.commitLimit = max(50, min(5000, val)) } }
                        ), in: 50...5000, step: 50)

                        Picker("Background Auto-Fetch", selection: Binding(
                            get: { store.settings.autoFetchMinutes },
                            set: { val in store.updateSettings { $0.autoFetchMinutes = val } }
                        )) {
                            Text("Off").tag(0)
                            Text("Every 2 min").tag(2)
                            Text("Every 5 min").tag(5)
                            Text("Every 15 min").tag(15)
                        }
                        .frame(width: 220)
                    }

                    HStack(spacing: 16) {
                        Picker("Default Diff Mode", selection: Binding(
                            get: { store.settings.defaultDiffMode },
                            set: { val in
                                store.updateSettings { $0.defaultDiffMode = val }
                                store.diffViewMode = val
                            }
                        )) {
                            Text("Unified").tag(DiffViewMode.unified)
                            Text("Split").tag(DiffViewMode.split)
                        }
                        .frame(width: 200)

                        Picker("Preferred Terminal", selection: Binding(
                            get: { store.settings.preferredTerminal },
                            set: { val in store.updateSettings { $0.preferredTerminal = val } }
                        )) {
                            ForEach(PreferredTerminal.allCases, id: \.self) { t in
                                Text(t.label).tag(t)
                            }
                        }
                        .frame(width: 240)
                    }

                    Toggle("Auto-load Open PRs & Linked Worktrees when selecting a project", isOn: Binding(
                        get: { store.settings.autoLoadPrsAndWorktrees },
                        set: { val in store.updateSettings { $0.autoLoadPrsAndWorktrees = val } }
                    ))
                    Toggle("Use `git pull --rebase` by default", isOn: Binding(
                        get: { store.settings.defaultPullRebase },
                        set: { val in store.updateSettings { $0.defaultPullRebase = val } }
                    ))
                }
                .padding(8)
            }

            GroupBox("Software Updates (GitHub Releases)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Installed version: v\(UpdateService.currentVersion)")
                                .font(.system(size: 12, weight: .semibold))
                            Text(updateStatusSummary)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if let rel = store.updateStatus.availableRelease {
                            Button("Install v\(rel.version) & Restart") {
                                Task { await store.installAvailableUpdate() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(hex: "#F59E0B"))
                            .disabled(store.updateStatus.isBusy)
                        }
                        Button(store.updateStatus == .checking ? "Checking..." : "Check for Updates") {
                            Task { await store.checkForUpdates(manual: true) }
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.updateStatus.isBusy)
                    }
                }
                .padding(8)
            }

            GroupBox("Git Config Editor (.gitconfig)") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Scope", selection: $gitScopeGlobal) {
                        Text("Global (~/.gitconfig)").tag(true)
                        Text("Repository (.git/config)").tag(false)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 340)

                    if let gitError {
                        Text(gitError)
                            .font(.system(size: 11.5))
                            .foregroundColor(Color(hex: "#F43F5E"))
                    }

                    if gitLoading {
                        Text("Loading Git configuration...")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    } else {
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                            GridRow {
                                Text("user.name")
                                TextField("Your Name", text: bindingOpt(\.userName))
                                    .textFieldStyle(.roundedBorder)
                                Text("user.email")
                                TextField("you@example.com", text: bindingOpt(\.userEmail))
                                    .textFieldStyle(.roundedBorder)
                            }
                            GridRow {
                                Text("init.defaultBranch")
                                TextField("main", text: bindingOpt(\.defaultBranch))
                                    .textFieldStyle(.roundedBorder)
                                Text("pull.rebase")
                                TextField("true / false", text: bindingOpt(\.pullRebase))
                                    .textFieldStyle(.roundedBorder)
                            }
                            GridRow {
                                Text("fetch.prune")
                                TextField("true / false", text: bindingOpt(\.fetchPrune))
                                    .textFieldStyle(.roundedBorder)
                                Text("core.autocrlf")
                                TextField("input / false / true", text: bindingOpt(\.coreAutocrlf))
                                    .textFieldStyle(.roundedBorder)
                            }
                            GridRow {
                                Text("commit.gpgsign")
                                TextField("true / false", text: bindingOpt(\.commitGpgsign))
                                    .textFieldStyle(.roundedBorder)
                                Text("push.autoSetupRemote")
                                TextField("true / false", text: bindingOpt(\.pushAutoSetupRemote))
                                    .textFieldStyle(.roundedBorder)
                            }
                        }

                        HStack {
                            Spacer()
                            Button("Save Git Config") {
                                saveGitConfig()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(appearance.accentColor)
                            .disabled(gitSaving)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private var updateStatusSummary: String {
        switch store.updateStatus {
        case .idle:
            return "Checks GitHub Releases (stoicul/gCosmos) automatically."
        case .checking:
            return "Checking GitHub Releases..."
        case .upToDate(let checkedAt):
            let f = DateFormatter()
            f.timeStyle = .short
            return "Up to date (checked \(f.string(from: checkedAt)))"
        case .available(let rel):
            return "Update v\(rel.version) available (\(rel.assetName))."
        case .downloading(let rel, let progress):
            let pct = progress.map { "\(Int(($0 * 100).rounded()))%" } ?? "..."
            return "Downloading v\(rel.version) (\(pct))..."
        case .installing(let rel):
            return "Installing v\(rel.version) and restarting..."
        case .failed(let message, _):
            return "Update error: \(message)"
        }
    }

    private func bindingOpt(_ keyPath: WritableKeyPath<GitConfigSettings, String?>) -> Binding<String> {
        Binding(
            get: { gitConfig[keyPath: keyPath] ?? "" },
            set: { val in gitConfig[keyPath: keyPath] = val.isEmpty ? nil : val }
        )
    }

    private func loadGitConfig() {
        let proj = store.activeProjectRoot
        let global = gitScopeGlobal
        gitLoading = true
        gitError = nil
        Task {
            do {
                let (cfg, _) = try await Task.detached {
                    try GitProcessRunner.shared.readGitConfigSettings(repoPath: proj, global: global)
                }.value
                gitConfig = cfg
            } catch {
                gitError = error.localizedDescription
            }
            gitLoading = false
        }
    }

    private func saveGitConfig() {
        let proj = store.activeProjectRoot
        let global = gitScopeGlobal
        let cfg = gitConfig
        gitSaving = true
        gitError = nil
        Task {
            do {
                let res = try await Task.detached {
                    try GitProcessRunner.shared.writeGitConfigSettings(repoPath: proj, global: global, config: cfg)
                }.value
                store.appendCommandEvent(res.commandEvent)
                store.showToast(.success, res.summary)
            } catch {
                gitError = error.localizedDescription
            }
            gitSaving = false
        }
    }
}
