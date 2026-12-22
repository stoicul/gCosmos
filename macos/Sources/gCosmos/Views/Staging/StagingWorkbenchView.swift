import SwiftUI
import UniformTypeIdentifiers
import gCosmosCore

struct StagingWorkbenchView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var summary = ""
    @State private var bodyText = ""
    @State private var amend = false
    @State private var laneDrafts: [String: String] = [:]
    @State private var dragOverLaneId: String?

    private let conventionalPrefixes = ["feat:", "fix:", "refactor:", "docs:", "chore:"]
    private let bucketColors = ["#FB923C", "#A855F7", "#38BDF8", "#34D399"]

    var body: some View {
        let unstaged = store.workingTree.filter { !$0.staged }
        let staged = store.workingTree.filter { $0.staged }
        let quarantineCount = store.lanes.filter { $0.kind == .quarantine }.reduce(0) { $0 + $1.files.count }

        HSplitView {
            if !store.zenDiff {
                leftStagingColumn(unstaged: unstaged, staged: staged, quarantineCount: quarantineCount)
                    .frame(minWidth: 260, idealWidth: 320, maxWidth: 420, maxHeight: .infinity)
                    .clipped()
            }

            VStack(spacing: 0) {
                if !store.zenDiff {
                    smartLanesStrip
                }
                if let img = store.activeImageDiff {
                    ImageDiffViewerView(image: img, appearance: appearance)
                } else {
                    DiffViewerView(
                        diff: store.activeWorkingDiff,
                        mode: $store.diffViewMode,
                        zenDiff: $store.zenDiff,
                        monoFontSize: store.settings.monoFontSize,
                        appearance: appearance,
                        canStage: store.selectedWorkingFile?.status != .untracked,
                        onStageHunk: { hunkIdx in
                            guard let file = store.selectedWorkingFile else { return }
                            Task {
                                await store.runMutation { repoURL in
                                    let (diff, _) = try GitProcessRunner.shared.diffWorkingFile(repoURL: repoURL, filePath: file.path, staged: file.staged, isUntracked: false)
                                    guard let patch = DiffEngine.buildHunkPatch(fileDiff: diff, hunkIndex: hunkIdx) else {
                                        throw GitCliError.commandFailed(command: "stage-hunk", exitCode: 1, stderr: "Hunk \(hunkIdx) not found")
                                    }
                                    return try GitProcessRunner.shared.applyPatchToIndex(repoURL: repoURL, patch: patch, reverse: file.staged)
                                }
                            }
                        },
                        onStageLines: { hunkIdx, indices in
                            guard let file = store.selectedWorkingFile else { return }
                            Task {
                                await store.runMutation { repoURL in
                                    let (diff, _) = try GitProcessRunner.shared.diffWorkingFile(repoURL: repoURL, filePath: file.path, staged: file.staged, isUntracked: false)
                                    guard let patch = DiffEngine.buildLineSelectionPatch(fileDiff: diff, hunkIndex: hunkIdx, selectedIndices: indices, reverse: file.staged) else {
                                        throw GitCliError.commandFailed(command: "stage-lines", exitCode: 1, stderr: "No valid diff lines selected")
                                    }
                                    return try GitProcessRunner.shared.applyPatchToIndex(repoURL: repoURL, patch: patch, reverse: file.staged)
                                }
                            }
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func leftStagingColumn(unstaged: [WorkingTreeFile], staged: [WorkingTreeFile], quarantineCount: Int) -> some View {
        VStack(spacing: 10) {
            // Unstaged
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionHeaderLabel(title: "Unstaged Changes (\(unstaged.count))", appearance: appearance)
                    Spacer()
                    if !unstaged.isEmpty {
                        CosmosButton(
                            title: "Stage All\(quarantineCount > 0 ? " (Safe)" : "")",
                            icon: "plus",
                            appearance: appearance,
                            compact: true,
                            disabled: store.loading
                        ) {
                            Task {
                                await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.stageAllSafe(repoURL: repoURL)
                                }
                            }
                        }
                    }
                }

                ScrollView {
                    if unstaged.isEmpty {
                        Text("No unstaged files")
                            .font(.system(size: 11.5))
                            .foregroundColor(appearance.textMutedColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    } else {
                        LazyVStack(spacing: 3) {
                            ForEach(unstaged) { file in
                                let active = store.selectedWorkingFile?.path == file.path && store.selectedWorkingFile?.staged == false
                                let assigned = store.lanes.first(where: { $0.files.contains(file.path) })
                                HStack(spacing: 6) {
                                    Text(file.path)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(appearance.textPrimaryColor)
                                        .lineLimit(1)
                                    Spacer()
                                    if let assigned {
                                        BadgePill(
                                            text: assigned.kind == .quarantine ? "Shielded" : assigned.name,
                                            color: Color(hex: assigned.color)
                                        )
                                    }
                                    Menu {
                                        Button("No Lane") { assignLane(nil, filePath: file.path) }
                                        ForEach(store.lanes) { lane in
                                            Button(lane.name) { assignLane(lane.id, filePath: file.path) }
                                        }
                                    } label: {
                                        Image(systemName: "tray")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(appearance.textSecondaryColor)
                                    }
                                    .menuStyle(.borderlessButton)
                                    .frame(width: 22)
                                    .help("Assign file to Commit Bucket or Quarantine")

                                    Button {
                                        Task {
                                            await store.runMutation { repoURL in
                                                try GitProcessRunner.shared.stageFiles(repoURL: repoURL, paths: [file.path])
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.system(size: 11))
                                            .foregroundColor(Color(hex: "#34D399"))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Stage file")

                                    Button {
                                        Task {
                                            await store.runMutation { repoURL in
                                                try GitProcessRunner.shared.discardFile(repoURL: repoURL, filePath: file.path, isUntracked: file.status == .untracked)
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "arrow.uturn.backward")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(Color(hex: "#F43F5E"))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Discard changes (auto-snapshotted in Time Machine)")
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(active ? appearance.elevatedColor : Color.clear))
                                .contentShape(Rectangle())
                                .onTapGesture { store.selectWorkingFile(file) }
                                .onDrag {
                                    NSItemProvider(object: file.path as NSString)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            Divider().overlay(appearance.borderSubtleColor)

            // Staged
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionHeaderLabel(title: "Staged Changes (\(staged.count))", appearance: appearance)
                    Spacer()
                    if !staged.isEmpty {
                        CosmosButton(
                            title: "Unstage All",
                            icon: "minus",
                            appearance: appearance,
                            compact: true,
                            disabled: store.loading
                        ) {
                            Task {
                                await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.unstageAll(repoURL: repoURL)
                                }
                            }
                        }
                    }
                }

                ScrollView {
                    if staged.isEmpty {
                        Text("Stage files, hunks, or commit via Buckets")
                            .font(.system(size: 11.5))
                            .foregroundColor(appearance.textMutedColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    } else {
                        LazyVStack(spacing: 3) {
                            ForEach(staged) { file in
                                let active = store.selectedWorkingFile?.path == file.path && store.selectedWorkingFile?.staged == true
                                HStack(spacing: 6) {
                                    Text(file.path)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(appearance.textPrimaryColor)
                                        .lineLimit(1)
                                    Spacer()
                                    BadgePill(text: file.status.rawValue, color: Color(hex: "#34D399"))
                                    Button {
                                        Task {
                                            await store.runMutation { repoURL in
                                                try GitProcessRunner.shared.unstageFiles(repoURL: repoURL, paths: [file.path])
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "minus")
                                            .font(.system(size: 11))
                                            .foregroundColor(Color(hex: "#FBBF24"))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Unstage file")
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(active ? appearance.elevatedColor : Color.clear))
                                .contentShape(Rectangle())
                                .onTapGesture { store.selectWorkingFile(file) }
                            }
                        }
                    }
                }
                .frame(maxHeight: 180)
            }

            Spacer(minLength: 4)

            // Commit Composer
            CosmosCard(appearance: appearance) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionHeaderLabel(title: "Standard Index Commit", appearance: appearance)
                        Spacer()
                        Text("\(summary.count)/72")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(summary.count > 72 ? Color(hex: "#F43F5E") : summary.count > 50 ? Color(hex: "#FBBF24") : appearance.textMutedColor)
                    }

                    HStack(spacing: 4) {
                        ForEach(conventionalPrefixes, id: \.self) { prefix in
                            CosmosButton(title: prefix, appearance: appearance, compact: true) {
                                if !summary.hasPrefix(prefix) {
                                    let stripped = summary.replacingOccurrences(of: "^[a-z]+:\\s*", with: "", options: .regularExpression)
                                    summary = "\(prefix) \(stripped)"
                                }
                            }
                        }
                    }

                    CosmosTextField(placeholder: "Commit summary...", text: $summary, appearance: appearance)

                    TextEditor(text: $bodyText)
                        .font(.system(size: 11.5))
                        .foregroundColor(appearance.textPrimaryColor)
                        .scrollContentBackground(.hidden)
                        .frame(height: 54)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(appearance.borderSubtleColor, lineWidth: 1))

                    HStack {
                        Toggle("Amend last", isOn: $amend)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5))
                            .foregroundColor(appearance.textSecondaryColor)
                        Spacer()
                        CosmosButton(
                            title: amend ? "Amend" : "Commit (\(staged.count))",
                            icon: amend ? "checkmark" : "paperplane.fill",
                            appearance: appearance,
                            primary: true,
                            disabled: summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (staged.isEmpty && !amend) || store.loading
                        ) {
                            submitCommit()
                        }
                        .keyboardShortcut(.return, modifiers: .command)
                    }
                }
            }
        }
        .padding(10)
        .background(appearance.panelColor)
    }

    private var smartLanesStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionHeaderLabel(title: "Smart Staging Lanes & Quarantine (100% Standard Git)", appearance: appearance)
                Spacer()
                CosmosButton(title: "New Bucket", icon: "plus", appearance: appearance, compact: true) {
                    let count = store.lanes.filter { $0.kind == .bucket }.count + 1
                    let letter = String(UnicodeScalar(64 + min(count, 26)) ?? "B")
                    let color = bucketColors[(count - 1) % bucketColors.count]
                    let lane = StagingLane(id: "lane-\(Int(Date().timeIntervalSince1970 * 1000))", name: "Bucket \(letter)", kind: .bucket, color: color)
                    guard let root = store.summary?.rootPath else { return }
                    Task {
                        if let updated = try? await Task.detached(operation: {
                            try SnapshotStore.upsertLane(repoURL: URL(fileURLWithPath: root), lane: lane)
                        }).value {
                            store.lanes = updated
                        }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.lanes) { lane in
                        let isQuarantine = lane.kind == .quarantine
                        let draft = Binding<String>(
                            get: { laneDrafts[lane.id] ?? lane.draftSummary },
                            set: { laneDrafts[lane.id] = $0 }
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                if isQuarantine {
                                    Image(systemName: "shield.lefthalf.filled")
                                        .foregroundColor(Color(hex: lane.color))
                                        .help("Quarantine lane — files here are excluded from Stage All Safe")
                                } else {
                                    Circle()
                                        .fill(Color(hex: lane.color))
                                        .frame(width: 8, height: 8)
                                }
                                Text(lane.name)
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(appearance.textPrimaryColor)
                                BadgePill(text: "\(lane.files.count)", color: Color(hex: lane.color))
                                Spacer()
                                if !isQuarantine {
                                    Button {
                                        guard let root = store.summary?.rootPath else { return }
                                        Task {
                                            if let updated = try? await Task.detached(operation: {
                                                try SnapshotStore.deleteLane(repoURL: URL(fileURLWithPath: root), laneId: lane.id)
                                            }).value {
                                                store.lanes = updated
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10))
                                            .foregroundColor(Color(hex: "#F43F5E"))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Delete staging bucket")
                                }
                            }

                            if lane.files.isEmpty {
                                Text(isQuarantine ? "Drag local-only files here to shield from Stage All" : "Drag unstaged files here for isolated atomic commits")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(appearance.textMutedColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(lane.files, id: \.self) { fp in
                                            HStack {
                                                Text(fp)
                                                    .font(.system(size: 10.5, design: .monospaced))
                                                    .foregroundColor(appearance.textPrimaryColor)
                                                    .lineLimit(1)
                                                Spacer()
                                                Button {
                                                    assignLane(nil, filePath: fp)
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 9))
                                                        .foregroundColor(appearance.textMutedColor)
                                                }
                                                .buttonStyle(.plain)
                                                .help("Remove file from lane")
                                            }
                                        }
                                    }
                                }
                                .frame(maxHeight: 56)
                            }

                            if !isQuarantine {
                                HStack(spacing: 4) {
                                    CosmosTextField(placeholder: "Bucket commit message...", text: draft, appearance: appearance)
                                    CosmosButton(
                                        title: "Commit",
                                        appearance: appearance,
                                        primary: true,
                                        compact: true,
                                        tintColor: Color(hex: lane.color),
                                        disabled: lane.files.isEmpty || draft.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty || store.loading
                                    ) {
                                        let msg = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                        guard !msg.isEmpty else { return }
                                        Task {
                                            let ok = await store.runMutation { repoURL in
                                                try SnapshotStore.commitLane(repoURL: repoURL, laneId: lane.id, summary: msg, body: nil)
                                            }
                                            if ok { laneDrafts[lane.id] = "" }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .frame(width: 245, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(appearance.panelColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(dragOverLaneId == lane.id ? Color(hex: lane.color) : appearance.borderSubtleColor, lineWidth: dragOverLaneId == lane.id ? 2 : 1)
                        )
                        .onDrop(of: [UTType.text, UTType.plainText], isTargeted: Binding(
                            get: { dragOverLaneId == lane.id },
                            set: { dragOverLaneId = $0 ? lane.id : nil }
                        )) { providers in
                            guard let provider = providers.first else { return false }
                            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                                let path: String?
                                if let data = item as? Data {
                                    path = String(data: data, encoding: .utf8)
                                } else if let str = item as? String {
                                    path = str
                                } else {
                                    path = nil
                                }
                                if let path {
                                    Task { @MainActor in
                                        assignLane(lane.id, filePath: path)
                                    }
                                }
                            }
                            return true
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(appearance.chromeColor)
        .overlay(alignment: .bottom) {
            Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
        }
    }

    private func assignLane(_ laneId: String?, filePath: String) {
        guard let root = store.summary?.rootPath else { return }
        Task {
            if let updated = try? await Task.detached(operation: {
                try SnapshotStore.assignFileToLane(repoURL: URL(fileURLWithPath: root), laneId: laneId, filePath: filePath)
            }).value {
                store.lanes = updated
            }
        }
    }

    private func submitCommit() {
        let s = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isAmend = amend
        guard !s.isEmpty else { return }
        Task {
            let ok = await store.runMutation { repoURL in
                try GitProcessRunner.shared.createCommit(repoURL: repoURL, summary: s, body: b.isEmpty ? nil : b, amend: isAmend)
            }
            if ok {
                summary = ""
                bodyText = ""
                amend = false
            }
        }
    }
}
