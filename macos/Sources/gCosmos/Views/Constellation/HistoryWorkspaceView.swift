import SwiftUI
import UniformTypeIdentifiers
import gCosmosCore

struct HistoryWorkspaceView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var baseRef = "HEAD"
    @State private var headRef = "HEAD"

    var body: some View {
        HSplitView {
            if !store.zenDiff {
                WorktreesBranchesSidebarView(
                    store: store,
                    appearance: appearance,
                    showStashesAndTags: true
                )
                .frame(minWidth: 165, idealWidth: 205, maxWidth: 260, maxHeight: .infinity)
                .clipped()

                centerHistoryGraphPane
                    .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }

            if store.inspectorVisible || store.zenDiff {
                rightCommitInspector
                    .frame(minWidth: 260, idealWidth: 330, maxWidth: store.zenDiff ? .infinity : 460, maxHeight: .infinity)
                    .clipped()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: store.summary?.rootPath) { _ in
            if let sum = store.summary {
                let head = sum.headRef ?? "HEAD"
                baseRef = head
                headRef = sum.localBranches.first(where: { $0.name != head })?.name ?? head
            }
        }
    }

    private var linkedWorktreeOids: [String: String] {
        guard let root = store.activeProjectRoot else { return [:] }
        let key = ThemeCatalog.normalizeProjectKey(root)
        let wts = (store.worktreesByProject[key] ?? []).filter { !$0.isMain }
        var map: [String: String] = [:]
        for wt in wts where !wt.headOid.isEmpty {
            let label = wt.branch ?? URL(fileURLWithPath: wt.path).lastPathComponent
            map[wt.headOid] = label
        }
        return map
    }

    // MARK: - Center Standard Git History Graph

    private var centerHistoryGraphPane: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let narrow = geo.size.width < 600
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 12))
                        .foregroundColor(appearance.accentColor)
                    if !narrow {
                        Text("Git History")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(appearance.textPrimaryColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    CosmosSegmentedPicker(
                        options: ZoomOrbit.allCases.map { ($0, $0.label) },
                        selection: $store.zoomOrbit,
                        appearance: appearance
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Zoom Orbit: Macro feature capsules, Standard graph rails, or Micro detail cards")

                    CosmosSegmentedPicker(
                        options: GraphScope.allCases.map { ($0, $0.rawValue) },
                        selection: Binding(
                            get: { store.graphScope },
                            set: { store.setGraphScope($0) }
                        ),
                        appearance: appearance
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Commit Graph Scope: Current branch, Local branches, or All refs including remotes")

                    if store.layout != nil, !narrow {
                        BadgePill(
                            text: "\(store.filteredRows.count) commits",
                            color: appearance.secondaryAccentColor
                        )
                    }

                    Spacer(minLength: 4)

                    CosmosTextField(
                        placeholder: "Filter commits...",
                        text: $store.searchQuery,
                        appearance: appearance,
                        icon: "magnifyingglass"
                    )
                    .frame(minWidth: 80, maxWidth: 165)

                    CosmosIconButton(
                        icon: "sidebar.right",
                        appearance: appearance,
                        color: store.inspectorVisible ? appearance.accentColor : nil,
                        size: 24,
                        bordered: false,
                        helpText: store.inspectorVisible ? "Hide Commit Inspector" : "Show Commit Inspector"
                    ) {
                        store.inspectorVisible.toggle()
                    }
                }
                .padding(.horizontal, 10)
                .frame(width: geo.size.width, height: 40, alignment: .leading)
            }
            .frame(height: 40)
            .background(appearance.panelColor)
            .overlay(alignment: .bottom) {
                Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
            }
            .clipped()

            if store.ghostTargetOid != nil, let preview = store.dryRunPreview {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundColor(Color(hex: "#A855F7"))
                        .help("In-memory dry-run merge preview (git merge-tree)")
                    Text("Ghost Preview (\(preview.headRef.prefix(12)) → \(preview.baseRef.prefix(12))):")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(appearance.textPrimaryColor)
                    switch preview.outcome {
                    case .cleanMerge:
                        BadgePill(text: "Clean Merge (\(preview.durationMs)ms) — Drop to Merge", color: Color(hex: "#34D399"))
                    case .conflicts(let paths, _):
                        BadgePill(text: "\(paths.count) Conflicts (\(paths.prefix(2).joined(separator: ", ")))", color: Color(hex: "#F43F5E"))
                    case .unsupported(let reason):
                        BadgePill(text: reason, color: Color(hex: "#FBBF24"))
                    case .error(let msg):
                        BadgePill(text: msg, color: Color(hex: "#F43F5E"))
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(hex: "#A855F7", alpha: 0.14))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color(hex: "#A855F7", alpha: 0.4)).frame(height: 1)
                }
            }

            if let layout = store.layout {
                HStack(spacing: 8) {
                    Text("GRAPH & MESSAGE")
                    Spacer()
                    Text("AUTHOR")
                        .frame(width: 96, alignment: .trailing)
                    Text("AGE")
                        .frame(width: 44, alignment: .trailing)
                    Text("SHA")
                        .frame(width: 58, alignment: .trailing)
                }
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.6)
                .foregroundColor(appearance.textMutedColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(appearance.panelColor.opacity(0.65))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
                }

                HistoryGraphView(
                    layout: layout,
                    filteredRows: store.filteredRows,
                    macroCapsules: store.macroCapsules,
                    zoomOrbit: store.zoomOrbit,
                    expandedCapsuleIds: store.expandedCapsuleIds,
                    isFiltered: !store.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty,
                    selectedOid: store.selectedCommitOid,
                    ghostTargetOid: store.ghostTargetOid,
                    worktreeOids: linkedWorktreeOids,
                    appearance: appearance,
                    onSelect: {
                        store.selectCommit($0)
                        if !store.inspectorVisible {
                            store.inspectorVisible = true
                        }
                    },
                    onToggleCapsule: { store.toggleCapsuleExpanded($0) },
                    onDragStart: { ref, oid in store.startGhostDrag(refLabel: ref, oid: oid) },
                    onGhostHover: { oid, ref in store.hoverGhostTarget(targetOid: oid, targetRef: ref) },
                    onGhostEnd: { store.clearGhostDrag() },
                    onGhostDrop: { oid, ref in store.dropGhost(targetOid: oid, targetRef: ref) }
                )
            } else {
                Spacer()
                Text(store.loading ? "Loading repository history..." : "Open a local repository to inspect Git commit history.")
                    .font(.system(size: 13))
                    .foregroundColor(store.loading ? appearance.accentColor : appearance.textMutedColor)
                Spacer()
            }
        }
        .background(appearance.obsidianColor)
    }

    // MARK: - Right Commit Inspector

    private var rightCommitInspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SectionHeaderLabel(title: "Commit Inspector", appearance: appearance)
                Spacer()
                if let row = store.selectedRow {
                    CosmosButton(title: "Cherry-pick", appearance: appearance, compact: true) {
                        Task {
                            await store.runMutation { repoURL in
                                try GitProcessRunner.shared.cherryPickCommit(repoURL: repoURL, oid: row.commit.oid)
                            }
                        }
                    }

                    CosmosButton(title: "Revert", appearance: appearance, compact: true) {
                        Task {
                            await store.runMutation { repoURL in
                                try GitProcessRunner.shared.revertCommit(repoURL: repoURL, oid: row.commit.oid)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(appearance.panelColor)
            .overlay(alignment: .bottom) {
                Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let row = store.selectedRow {
                        CosmosCard(appearance: appearance) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(row.commit.summary.isEmpty ? "(no message)" : row.commit.summary)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(appearance.textPrimaryColor)
                                    .textSelection(.enabled)
                                Text("\(row.commit.shortOid) · \(row.commit.authorName) <\(row.commit.authorEmail)>")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(appearance.textSecondaryColor)
                                Text(Date(timeIntervalSince1970: TimeInterval(row.commit.timestampEpoch)).formatted())
                                    .font(.system(size: 10.5))
                                    .foregroundColor(appearance.textMutedColor)
                                if let detail = store.commitDetail, detail.commit.oid == row.commit.oid, !detail.body.isEmpty {
                                    Divider().overlay(appearance.borderSubtleColor)
                                    Text(detail.body)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(appearance.textSecondaryColor)
                                        .textSelection(.enabled)
                                }
                            }
                        }

                        if let detail = store.commitDetail, detail.commit.oid == row.commit.oid {
                            CosmosCard(appearance: appearance) {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        SectionHeaderLabel(title: "Changed Files (\(detail.files.count))", appearance: appearance)
                                        Spacer()
                                        Text("Double-click for full file")
                                            .font(.system(size: 9.5))
                                            .foregroundColor(appearance.textMutedColor)
                                    }
                                    ForEach(detail.files) { f in
                                        HStack {
                                            Text(f.path)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(appearance.textPrimaryColor)
                                                .lineLimit(1)
                                            Spacer()
                                            Text("+\(f.additions) -\(f.deletions)")
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundColor(Color(hex: "#34D399"))
                                        }
                                        .padding(.vertical, 3)
                                        .padding(.horizontal, 6)
                                        .background(RoundedRectangle(cornerRadius: 4).fill(store.commitFileDiff?.path == f.path ? appearance.elevatedColor : Color.clear))
                                        .contentShape(Rectangle())
                                        .onTapGesture(count: 2) {
                                            store.openCommitFileFullModal(oid: row.commit.oid, filePath: f.path)
                                        }
                                        .onTapGesture {
                                            store.inspectCommitFile(oid: row.commit.oid, filePath: f.path)
                                        }
                                        .contextMenu {
                                            Button("View Full File with Changes...") {
                                                store.openCommitFileFullModal(oid: row.commit.oid, filePath: f.path)
                                            }
                                            Button("Inspect Diff in Side Panel") {
                                                store.inspectCommitFile(oid: row.commit.oid, filePath: f.path)
                                            }
                                            Divider()
                                            Button("Copy File Path") {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(f.path, forType: .string)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        if let diff = store.commitFileDiff,
                           let detail = store.commitDetail,
                           detail.commit.oid == row.commit.oid,
                           detail.files.contains(where: { $0.path == diff.path }) {
                            DiffViewerView(
                                diff: diff,
                                mode: $store.diffViewMode,
                                zenDiff: $store.zenDiff,
                                monoFontSize: store.settings.monoFontSize,
                                appearance: appearance,
                                canStage: false
                            )
                            .frame(minHeight: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(appearance.borderSubtleColor, lineWidth: 1))
                        }
                    }

                    // In-Memory Dry-Run Simulator
                    CosmosCard(appearance: appearance) {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeaderLabel(title: "Merge Dry-Run Simulator", appearance: appearance)
                            Text("Test whether merging Incoming into Target will conflict — without changing any files.")
                                .font(.system(size: 10.5))
                                .foregroundColor(appearance.textMutedColor)
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("TARGET (BASE)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(appearance.textMutedColor)
                                    CosmosTextField(placeholder: "Base branch", text: $baseRef, appearance: appearance, monospaced: true)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("INCOMING (HEAD)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(appearance.textMutedColor)
                                    CosmosTextField(placeholder: "Incoming branch", text: $headRef, appearance: appearance, monospaced: true)
                                }
                            }
                            HStack {
                                Spacer()
                                CosmosButton(
                                    title: "Simulate Merge",
                                    icon: "sparkles",
                                    appearance: appearance,
                                    primary: true,
                                    compact: true,
                                    disabled: store.summary == nil || store.loading
                                ) {
                                    store.runManualDryRun(baseRef: baseRef, headRef: headRef)
                                }
                            }
                            if let preview = store.dryRunPreview {
                                switch preview.outcome {
                                case .cleanMerge(let treeOid):
                                    Text("Clean merge (\(preview.durationMs)ms) · tree \(treeOid.prefix(10))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(Color(hex: "#34D399"))
                                case .conflicts(let paths, _):
                                    Text("Conflicts in \(paths.count) file(s): \(paths.prefix(5).joined(separator: ", "))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(Color(hex: "#F43F5E"))
                                case .unsupported(let reason):
                                    Text(reason)
                                        .font(.system(size: 11))
                                        .foregroundColor(Color(hex: "#FBBF24"))
                                case .error(let msg):
                                    Text(msg)
                                        .font(.system(size: 11))
                                        .foregroundColor(Color(hex: "#F43F5E"))
                                }
                            }
                        }
                    }
                }
                .padding(10)
            }
            .background(appearance.panelColor)
        }
    }
}

// MARK: - Standard Git History Graph Canvas & Rows

private enum VisibleHistoryItem: Identifiable {
    case row(row: GraphRow, origIdx: Int)
    case capsule(capsule: MacroCapsule)

    var id: String {
        switch self {
        case .row(let r, _): return r.commit.oid
        case .capsule(let c): return c.id
        }
    }
}

struct HistoryGraphView: View {
    let layout: GraphLayout
    let filteredRows: [GraphRow]
    let macroCapsules: [MacroCapsule]
    let zoomOrbit: ZoomOrbit
    let expandedCapsuleIds: Set<String>
    let isFiltered: Bool
    let selectedOid: String?
    let ghostTargetOid: String?
    let worktreeOids: [String: String]
    let appearance: EffectiveAppearance
    let onSelect: (String) -> Void
    let onToggleCapsule: (String) -> Void
    let onDragStart: (String, String) -> Void
    let onGhostHover: (String, String) -> Void
    let onGhostEnd: () -> Void
    let onGhostDrop: (String, String) -> Void

    private let laneWidth: CGFloat = 18
    private let leftPad: CGFloat = 16

    private var rowHeight: CGFloat {
        zoomOrbit == .micro ? 54 : 36
    }

    private func buildVisibleItems() -> (items: [VisibleHistoryItem], origToVis: [Int: Int]) {
        if isFiltered || zoomOrbit != .macro || macroCapsules.isEmpty {
            var map: [Int: Int] = [:]
            let list = filteredRows.enumerated().map { idx, row -> VisibleHistoryItem in
                map[idx] = idx
                return .row(row: row, origIdx: idx)
            }
            return (list, map)
        }

        var capsuleByStart: [Int: MacroCapsule] = [:]
        for c in macroCapsules where !expandedCapsuleIds.contains(c.id) {
            capsuleByStart[c.startRow] = c
        }

        var list: [VisibleHistoryItem] = []
        var map: [Int: Int] = [:]
        var idx = 0
        while idx < filteredRows.count {
            if let cap = capsuleByStart[idx] {
                let visIdx = list.count
                list.append(.capsule(capsule: cap))
                for r in cap.startRow...cap.endRow {
                    map[r] = visIdx
                }
                idx = cap.endRow + 1
            } else {
                let visIdx = list.count
                list.append(.row(row: filteredRows[idx], origIdx: idx))
                map[idx] = visIdx
                idx += 1
            }
        }
        return (list, map)
    }

    var body: some View {
        let computed = buildVisibleItems()
        let items = computed.items
        let origToVis = computed.origToVis
        let railWidth: CGFloat = isFiltered ? 32 : max(50, leftPad * 2 + CGFloat(layout.maxLanes) * laneWidth)
        let totalHeight = max(rowHeight, CGFloat(items.count) * rowHeight)

        ScrollView {
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    func laneX(_ lane: Int) -> CGFloat { leftPad + CGFloat(lane) * laneWidth }
                    func rowY(_ visIdx: Int) -> CGFloat { CGFloat(visIdx) * rowHeight + rowHeight / 2 }

                    if !isFiltered {
                        for (visIdx, item) in items.enumerated() {
                            switch item {
                            case .capsule(let cap):
                                guard cap.startRow < layout.rows.count else { continue }
                                let firstRow = layout.rows[cap.startRow]
                                let lastRow = cap.endRow < layout.rows.count ? layout.rows[cap.endRow] : firstRow
                                let x1 = laneX(firstRow.lane)
                                let y1 = rowY(visIdx)
                                for edge in lastRow.edges {
                                    guard let toVis = origToVis[edge.toRow] else { continue }
                                    let x2 = laneX(edge.toLane)
                                    let y2 = rowY(toVis)
                                    let color = Color(hex: ThemeCatalog.lanePaletteHex[edge.colorIndex % ThemeCatalog.lanePaletteHex.count], alpha: 0.75)
                                    var path = Path()
                                    path.move(to: CGPoint(x: x1, y: y1))
                                    if x1 == x2 {
                                        path.addLine(to: CGPoint(x: x2, y: y2))
                                    } else {
                                        let midY = (y1 + y2) / 2
                                        path.addCurve(to: CGPoint(x: x2, y: y2), control1: CGPoint(x: x1, y: midY), control2: CGPoint(x: x2, y: midY))
                                    }
                                    ctx.stroke(path, with: .color(color), lineWidth: 2)
                                }

                            case .row(let row, _):
                                for edge in row.edges {
                                    guard let toVis = origToVis[edge.toRow] else { continue }
                                    let x1 = laneX(edge.fromLane)
                                    let y1 = rowY(visIdx)
                                    let x2 = laneX(edge.toLane)
                                    let y2 = rowY(toVis)
                                    let color = Color(hex: ThemeCatalog.lanePaletteHex[edge.colorIndex % ThemeCatalog.lanePaletteHex.count], alpha: edge.isMerge ? 0.9 : 0.72)
                                    var path = Path()
                                    path.move(to: CGPoint(x: x1, y: y1))
                                    if x1 == x2 {
                                        path.addLine(to: CGPoint(x: x2, y: y2))
                                    } else {
                                        let midY = (y1 + y2) / 2
                                        path.addCurve(to: CGPoint(x: x2, y: y2), control1: CGPoint(x: x1, y: midY), control2: CGPoint(x: x2, y: midY))
                                    }
                                    let style = edge.isMerge
                                        ? StrokeStyle(lineWidth: 2.2, dash: [4, 2])
                                        : StrokeStyle(lineWidth: 2.0)
                                    ctx.stroke(path, with: .color(color), style: style)
                                }
                            }
                        }
                    }

                    for (visIdx, item) in items.enumerated() {
                        switch item {
                        case .capsule(let cap):
                            let firstRow = cap.startRow < layout.rows.count ? layout.rows[cap.startRow] : nil
                            let cx = laneX(firstRow?.lane ?? 0)
                            let cy = rowY(visIdx)
                            let color = Color(hex: ThemeCatalog.lanePaletteHex[(firstRow?.colorIndex ?? 0) % ThemeCatalog.lanePaletteHex.count])
                            let rect = CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12)
                            let p = Path(roundedRect: rect, cornerRadius: 4)
                            ctx.fill(p, with: .color(appearance.elevatedColor))
                            ctx.stroke(p, with: .color(color), lineWidth: 2)

                        case .row(let row, _):
                            let cx = isFiltered ? 16 : laneX(row.lane)
                            let cy = rowY(visIdx)
                            let color = Color(hex: ThemeCatalog.lanePaletteHex[row.colorIndex % ThemeCatalog.lanePaletteHex.count])
                            let isSelected = row.commit.oid == selectedOid
                            let isGhost = row.commit.oid == ghostTargetOid
                            let isHead = row.commit.refs.contains("HEAD")

                            if isHead {
                                let glow = Path(ellipseIn: CGRect(x: cx - 10, y: cy - 10, width: 20, height: 20))
                                ctx.fill(glow, with: .color(appearance.accentColor.opacity(0.22)))
                            }
                            if isSelected || isGhost {
                                let ring = Path(ellipseIn: CGRect(x: cx - 8.5, y: cy - 8.5, width: 17, height: 17))
                                ctx.stroke(ring, with: .color(isGhost ? Color(hex: "#A855F7") : appearance.accentColor), lineWidth: 2)
                            }
                            let nodeRect = CGRect(x: cx - 4.5, y: cy - 4.5, width: 9, height: 9)
                            let nodePath = Path(ellipseIn: nodeRect)
                            ctx.fill(nodePath, with: .color(row.commit.parents.count > 1 ? appearance.obsidianColor : color))
                            ctx.stroke(nodePath, with: .color(color), lineWidth: 2.2)
                        }
                    }
                }
                .frame(width: railWidth, height: totalHeight)

                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items) { item in
                        switch item {
                        case .capsule(let cap):
                            capsuleRowView(cap: cap, railWidth: railWidth)
                        case .row(let row, _):
                            commitRowView(row: row, railWidth: railWidth)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func capsuleRowView(cap: MacroCapsule, railWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            BadgePill(text: "\(cap.count) linear commits", color: Color(hex: "#A855F7"))
            Text("\(cap.summaryHint) · (\(cap.authors.joined(separator: ", ")))")
                .font(.system(size: 11.5))
                .foregroundColor(appearance.textSecondaryColor)
                .lineLimit(1)
            Spacer()
            Text("Expand ›")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(appearance.accentColor)
        }
        .padding(.leading, railWidth + 4)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
        .background(appearance.panelColor.opacity(0.45))
        .contentShape(Rectangle())
        .onTapGesture { onToggleCapsule(cap.id) }
    }

    @ViewBuilder
    private func commitRowView(row: GraphRow, railWidth: CGFloat) -> some View {
        let isSelected = row.commit.oid == selectedOid
        let isGhost = row.commit.oid == ghostTargetOid
        let isHead = row.commit.refs.contains("HEAD")
        let wtLabel = worktreeOids[row.commit.oid]
        let refLabel = row.commit.refs.first(where: { $0 != "HEAD" && !$0.hasPrefix("tag:") }) ?? row.commit.oid

        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if let wtLabel {
                    HistoryRefPill(text: "WT", kind: .worktree, accent: Color(hex: "#A855F7"), tooltip: "Worktree: \(wtLabel)")
                }

                ForEach(Array(row.commit.refs.prefix(2)), id: \.self) { refName in
                    HistoryRefPill(
                        text: refName,
                        kind: classifyRef(refName),
                        accent: appearance.accentColor,
                        tooltip: refName
                    )
                }

                Text(row.commit.summary.isEmpty ? "(no message)" : row.commit.summary)
                    .font(.system(size: 12, weight: (isSelected || isHead) ? .semibold : .regular))
                    .foregroundColor(appearance.textPrimaryColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 80, maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)

                Text(row.commit.authorName)
                    .font(.system(size: 11))
                    .foregroundColor(appearance.textSecondaryColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: 96, alignment: .trailing)

                Text(relativeAge(epoch: row.commit.timestampEpoch))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(appearance.textMutedColor)
                    .frame(width: 44, alignment: .trailing)

                Text(row.commit.shortOid)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(appearance.textMutedColor)
                    .lineLimit(1)
                    .frame(width: 58, alignment: .trailing)
            }

            if zoomOrbit == .micro {
                HStack(spacing: 10) {
                    Text(row.commit.authorEmail)
                    Text(Date(timeIntervalSince1970: TimeInterval(row.commit.timestampEpoch)).formatted(date: .abbreviated, time: .shortened))
                    Text("\(row.commit.parents.count) parent(s)")
                }
                .font(.system(size: 10.5))
                .foregroundColor(appearance.textMutedColor)
            }
        }
        .padding(.leading, railWidth + 4)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
        .background(
            isGhost
                ? Color(hex: "#A855F7", alpha: 0.16)
                : isSelected
                    ? appearance.elevatedColor.opacity(0.9)
                    : isHead
                        ? appearance.accentColor.opacity(0.06)
                        : Color.clear
        )
        .contentShape(Rectangle())
        .onTapGesture { onSelect(row.commit.oid) }
        .onDrag {
            onDragStart(refLabel, row.commit.oid)
            return NSItemProvider(object: refLabel as NSString)
        }
        .onDrop(of: [UTType.text, UTType.plainText], delegate: HistoryRowDropDelegate(
            targetOid: row.commit.oid,
            targetRef: refLabel,
            onHover: onGhostHover,
            onEnd: onGhostEnd,
            onDropAction: onGhostDrop
        ))
    }

    private func classifyRef(_ refName: String) -> HistoryRefKind {
        if refName == "HEAD" { return .head }
        if refName.hasPrefix("tag:") { return .tag }
        if refName.hasPrefix("origin/") || refName.hasPrefix("upstream/") { return .remote }
        return .local
    }

    private func relativeAge(epoch: Int64) -> String {
        let diff = max(0, Int(Date().timeIntervalSince1970) - Int(epoch))
        if diff < 60 { return "\(diff)s" }
        if diff < 3600 { return "\(diff / 60)m" }
        if diff < 86400 { return "\(diff / 3600)h" }
        if diff < 2592000 { return "\(diff / 86400)d" }
        if diff < 31536000 { return "\(diff / 2592000)mo" }
        return "\(diff / 31536000)y"
    }
}

private enum HistoryRefKind {
    case head
    case worktree
    case local
    case remote
    case tag
}

private struct HistoryRefPill: View {
    let text: String
    let kind: HistoryRefKind
    let accent: Color
    let tooltip: String

    private var pillColor: Color {
        switch kind {
        case .head: return accent
        case .worktree: return Color(hex: "#A855F7")
        case .local: return Color(hex: "#34D399")
        case .remote: return Color(hex: "#64748B")
        case .tag: return Color(hex: "#F59E0B")
        }
    }

    private var iconName: String {
        switch kind {
        case .head: return "star.fill"
        case .worktree: return "square.stack.3d.up"
        case .local: return "arrow.triangle.branch"
        case .remote: return "cloud"
        case .tag: return "tag.fill"
        }
    }

    private var displayText: String {
        if text.hasPrefix("tag: ") {
            return String(text.dropFirst(5))
        }
        return text
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
                .font(.system(size: 8.5, weight: .bold))
            Text(displayText)
                .font(.system(size: 10, weight: kind == .remote ? .medium : .bold, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundColor(kind == .remote ? Color(hex: "#94A3B8") : pillColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule().fill(kind == .remote ? Color.clear : pillColor.opacity(0.16))
        )
        .overlay(
            Capsule().stroke(pillColor.opacity(kind == .remote ? 0.45 : 0.65), lineWidth: 1)
        )
        .frame(maxWidth: 130)
        .fixedSize(horizontal: true, vertical: false)
        .help(tooltip)
    }
}

private struct HistoryRowDropDelegate: DropDelegate {
    let targetOid: String
    let targetRef: String
    let onHover: (String, String) -> Void
    let onEnd: () -> Void
    let onDropAction: (String, String) -> Void

    func dropEntered(info: DropInfo) {
        onHover(targetOid, targetRef)
    }

    func dropExited(info: DropInfo) {}

    func performDrop(info: DropInfo) -> Bool {
        onDropAction(targetOid, targetRef)
        return true
    }
}
