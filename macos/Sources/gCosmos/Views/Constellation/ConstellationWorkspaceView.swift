import AppKit
import SwiftUI
import gCosmosCore

// MARK: - Constellation Canvas Topology Graph Model

private enum ConstellationNodeKind: Hashable {
    case remote(name: String, refCount: Int)
    case worktree(WorktreeInfo)
    case branch(BranchRef, aheadCount: Int, stackParent: String?)
    case commit(GraphRow)
    case dirtyTree(worktreePath: String, label: String, count: Int, isMain: Bool)
    case pr(ForgePullRequest)
    case stash(StashEntry)
}

private struct ConstellationCanvasNode: Identifiable {
    let id: String
    let kind: ConstellationNodeKind
    let title: String
    let subtitle: String
    let trackIndex: Int
    let position: CGPoint
    let size: CGSize
    let colorHex: String
    let isLive: Bool
    let isHead: Bool
    let badges: [String]
    let searchTokens: String
}

private enum ConstellationEdgeKind {
    case commitChain
    case branchFork
    case worktreeLink
    case stackLink
    case remoteSync
    case dirtyLink
    case prSource
    case prTarget
    case mergeArc
    case stashAnchor
}

private struct ConstellationCanvasEdge: Identifiable {
    let id: String
    let fromId: String
    let toId: String
    let fromPoint: CGPoint
    let toPoint: CGPoint
    let kind: ConstellationEdgeKind
    let colorHex: String
    let label: String?
}

private struct ConstellationGraphData {
    let nodes: [ConstellationCanvasNode]
    let edges: [ConstellationCanvasEdge]
    let trackLabels: [(index: Int, title: String, subtitle: String, colorHex: String, isLive: Bool, y: CGFloat)]
    let bounds: CGSize
    let stats: (trees: Int, branches: Int, prs: Int, commits: Int)
}

struct ConstellationWorkspaceView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var zoom: CGFloat = 1.0
    @State private var gestureZoom: CGFloat = 1.0
    @State private var pan: CGSize = .zero
    @State private var dragBasePan: CGSize?
    @State private var selectedNodeId: String?
    @State private var hoveredNodeId: String?
    @State private var isolateFocus = false
    @State private var inspectorOpen = false
    @State private var canvasSearch: String = ""

    @State private var showWorktrees = true
    @State private var showBranches = true
    @State private var showPrs = true
    @State private var showCommits = true
    @State private var showRemotesAndTags = true

    @State private var viewportSize: CGSize = CGSize(width: 900, height: 600)

    private var activeProjectKey: String {
        ThemeCatalog.normalizeProjectKey(store.activeProjectRoot ?? store.summary?.rootPath ?? "")
    }

    private var currentWorktrees: [WorktreeInfo] {
        store.worktreesByProject[activeProjectKey] ?? []
    }

    private var currentPrs: [ForgePullRequest] {
        store.prsByProject[activeProjectKey] ?? []
    }

    private var currentStacks: [StackBranchNode] {
        store.stackBranchesByProject[activeProjectKey] ?? []
    }

    private var effectiveZoom: CGFloat {
        max(0.35, min(2.2, zoom * gestureZoom))
    }

    private var graphData: ConstellationGraphData {
        buildTopology()
    }

    private var selectedNode: ConstellationCanvasNode? {
        guard let id = selectedNodeId else { return nil }
        return graphData.nodes.first { $0.id == id }
    }

    var body: some View {
        let data = graphData
        let inspectorNode = selectedNode

        HSplitView {
            VStack(spacing: 0) {
                canvasToolbar(data: data)

                ZStack(alignment: .bottomLeading) {
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { viewportSize = geo.size }
                            .onChange(of: geo.size) { newSize in viewportSize = newSize }

                        interactiveCanvas(data: data, viewport: geo.size)
                    }
                    .clipped()

                    legendHUD(data: data)
                        .padding(12)
                }
                .background(appearance.obsidianColor)
            }
            .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

            if inspectorOpen || inspectorNode != nil {
                nodeInspectorPane(node: inspectorNode, data: data)
                    .frame(minWidth: 270, idealWidth: 330, maxWidth: 430, maxHeight: .infinity)
                    .clipped()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if let root = store.activeProjectRoot ?? store.summary?.rootPath {
                Task {
                    await store.refreshProjectStacks(root)
                    if currentWorktrees.isEmpty {
                        await store.refreshProjectWorktrees(root)
                    }
                }
            }
        }
        .onChange(of: store.activeProjectRoot) { newRoot in
            selectedNodeId = nil
            if let root = newRoot {
                Task { await store.refreshProjectStacks(root) }
            }
        }
    }

    // MARK: - Top Canvas HUD Toolbar

    private func canvasToolbar(data: ConstellationGraphData) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(appearance.accentColor)
            Text("Constellation Canvas")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(appearance.textPrimaryColor)
                .fixedSize()

            Divider().frame(height: 16)

            // Layer toggles
            HStack(spacing: 4) {
                layerChip("Trees", count: data.stats.trees, active: showWorktrees, color: Color(hex: "#A855F7")) {
                    showWorktrees.toggle()
                }
                layerChip("Branches", count: data.stats.branches, active: showBranches, color: Color(hex: "#38BDF8")) {
                    showBranches.toggle()
                }
                layerChip("PRs", count: data.stats.prs, active: showPrs, color: Color(hex: "#34D399")) {
                    showPrs.toggle()
                }
                layerChip("Commits", count: data.stats.commits, active: showCommits, color: appearance.accentColor) {
                    showCommits.toggle()
                }
                layerChip("Origin", count: store.summary?.remotes.count ?? 0, active: showRemotesAndTags, color: Color(hex: "#F59E0B")) {
                    showRemotesAndTags.toggle()
                }
            }

            Spacer(minLength: 4)

            CosmosTextField(
                placeholder: "Filter canvas...",
                text: $canvasSearch,
                appearance: appearance,
                icon: "magnifyingglass"
            )
            .frame(minWidth: 110, maxWidth: 170)

            // Zoom controls
            HStack(spacing: 2) {
                CosmosIconButton(icon: "minus", appearance: appearance, size: 22, bordered: false, helpText: "Zoom Out") {
                    withAnimation(.easeOut(duration: 0.15)) { zoom = max(0.35, zoom - 0.15) }
                }
                Text("\(Int((effectiveZoom * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(appearance.textSecondaryColor)
                    .frame(width: 40)
                CosmosIconButton(icon: "plus", appearance: appearance, size: 22, bordered: false, helpText: "Zoom In") {
                    withAnimation(.easeOut(duration: 0.15)) { zoom = min(2.2, zoom + 0.15) }
                }
                CosmosButton(title: "Fit", appearance: appearance, compact: true) {
                    fitCanvas(bounds: data.bounds)
                }
                .help("Fit entire constellation graph in view")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor.opacity(0.65)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(appearance.borderSubtleColor, lineWidth: 1))

            CosmosIconButton(
                icon: "arrow.clockwise",
                appearance: appearance,
                size: 24,
                bordered: false,
                helpText: "Refresh Constellation Topology & Origin PRs"
            ) {
                if let root = store.activeProjectRoot ?? store.summary?.rootPath {
                    Task {
                        await store.loadRepo(root, silent: true)
                        await store.refreshProjectWorktrees(root)
                        await store.refreshProjectStacks(root)
                        await store.refreshProjectPrs(root)
                    }
                }
            }

            if selectedNodeId != nil {
                CosmosButton(
                    title: "Isolate",
                    icon: "scope",
                    appearance: appearance,
                    active: isolateFocus,
                    compact: true
                ) {
                    isolateFocus.toggle()
                }
                .help("Show only nodes connected to the selected item")
            }

            CosmosIconButton(
                icon: "sidebar.right",
                appearance: appearance,
                color: (inspectorOpen || selectedNodeId != nil) ? appearance.accentColor : nil,
                size: 24,
                bordered: false,
                helpText: (inspectorOpen || selectedNodeId != nil) ? "Hide Inspector" : "Show Inspector"
            ) {
                if inspectorOpen || selectedNodeId != nil {
                    inspectorOpen = false
                    selectedNodeId = nil
                } else {
                    inspectorOpen = true
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(appearance.panelColor)
        .overlay(alignment: .bottom) {
            Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
        }
    }

    private func layerChip(_ label: String, count: Int, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(active ? color : appearance.textMutedColor.opacity(0.5))
                    .frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(active ? color : appearance.textMutedColor)
            }
            .foregroundColor(active ? appearance.textPrimaryColor : appearance.textMutedColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(active ? color.opacity(0.14) : appearance.obsidianColor.opacity(0.45)))
            .overlay(Capsule().stroke(active ? color.opacity(0.5) : appearance.borderSubtleColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Interactive 2D Pan/Zoom Canvas

    private func interactiveCanvas(data: ConstellationGraphData, viewport: CGSize) -> some View {
        let z = effectiveZoom
        let query = canvasSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let activeFocusId = selectedNodeId
        let shouldDimOthers = isolateFocus && activeFocusId != nil
        let connectedIds: Set<String> = {
            guard let focus = activeFocusId else { return [] }
            var ids: Set<String> = [focus]
            for e in data.edges {
                if e.fromId == focus { ids.insert(e.toId) }
                if e.toId == focus { ids.insert(e.fromId) }
            }
            return ids
        }()

        return ZStack(alignment: .topLeading) {
            // 1. Background Grid, Track Swimlanes, Cosmic Stars & Bezier Connections
            Canvas { ctx, size in
                // Subtle cosmic coordinate grid
                let step = max(24, 48 * z)
                let offsetX = pan.width.truncatingRemainder(dividingBy: step)
                let offsetY = pan.height.truncatingRemainder(dividingBy: step)
                var gridPath = Path()
                var gx = offsetX
                while gx < size.width {
                    gridPath.move(to: CGPoint(x: gx, y: 0))
                    gridPath.addLine(to: CGPoint(x: gx, y: size.height))
                    gx += step
                }
                var gy = offsetY
                while gy < size.height {
                    gridPath.move(to: CGPoint(x: 0, y: gy))
                    gridPath.addLine(to: CGPoint(x: size.width, y: gy))
                    gy += step
                }
                ctx.stroke(gridPath, with: .color(appearance.borderSubtleColor.opacity(0.18)), lineWidth: 0.75)

                // Transform to world space
                var worldCtx = ctx
                worldCtx.translateBy(x: pan.width, y: pan.height)
                worldCtx.scaleBy(x: z, y: z)

                // Parallel tree track bands
                for track in data.trackLabels {
                    let bandRect = CGRect(x: 20, y: track.y - 44, width: max(data.bounds.width - 40, 900), height: 88)
                    let bandPath = Path(roundedRect: bandRect, cornerRadius: 14)
                    let bandAlpha = track.isLive ? 0.08 : 0.035
                    worldCtx.fill(bandPath, with: .color(Color(hex: track.colorHex).opacity(bandAlpha)))
                    worldCtx.stroke(
                        bandPath,
                        with: .color(Color(hex: track.colorHex).opacity(track.isLive ? 0.32 : 0.12)),
                        style: StrokeStyle(lineWidth: 1, dash: track.isLive ? [] : [5, 4])
                    )
                }

                // Draw edges
                for edge in data.edges {
                    let isConnected = activeFocusId != nil && connectedIds.contains(edge.fromId) && connectedIds.contains(edge.toId)
                    let alpha: Double = shouldDimOthers ? (isConnected ? 0.96 : 0.14) : (isConnected ? 0.98 : 0.74)
                    let color = Color(hex: edge.colorHex).opacity(alpha)

                    let p1 = edge.fromPoint
                    let p2 = edge.toPoint
                    var path = Path()
                    path.move(to: p1)
                    let dx = abs(p2.x - p1.x)
                    let dy = abs(p2.y - p1.y)
                    if dy < 2 && edge.kind == .commitChain {
                        path.addLine(to: p2)
                    } else if edge.kind == .prTarget {
                        let sweepX = max(p1.x, p2.x) + min(150, max(70, dy * 0.35))
                        path.addCurve(
                            to: p2,
                            control1: CGPoint(x: sweepX, y: p1.y),
                            control2: CGPoint(x: sweepX, y: p2.y)
                        )
                    } else {
                        let ctrl = max(46, dx * 0.45)
                        path.addCurve(
                            to: p2,
                            control1: CGPoint(x: p1.x + ctrl, y: p1.y),
                            control2: CGPoint(x: p2.x - ctrl, y: p2.y)
                        )
                    }

                    let style: StrokeStyle = {
                        switch edge.kind {
                        case .remoteSync, .mergeArc:
                            return StrokeStyle(lineWidth: isConnected ? 2.0 : 1.5, dash: [5, 4])
                        case .prTarget:
                            return StrokeStyle(lineWidth: isConnected ? 2.3 : 1.7, dash: [6, 3])
                        case .stackLink:
                            return StrokeStyle(lineWidth: 2.2, dash: [3, 3])
                        case .prSource, .worktreeLink, .branchFork:
                            return StrokeStyle(lineWidth: isConnected ? 2.6 : 2.0)
                        case .commitChain, .dirtyLink, .stashAnchor:
                            return StrokeStyle(lineWidth: 2.0)
                        }
                    }()

                    if (activeFocusId == nil || isConnected) && (edge.kind == .prSource || edge.kind == .worktreeLink || edge.kind == .stackLink) {
                        worldCtx.stroke(path, with: .color(Color(hex: edge.colorHex).opacity(isConnected ? 0.28 : 0.18)), lineWidth: 6)
                    }
                    worldCtx.stroke(path, with: .color(color), style: style)

                    // Endpoint dot / arrow marker on target
                    let dot = Path(ellipseIn: CGRect(x: p2.x - 3, y: p2.y - 3, width: 6, height: 6))
                    worldCtx.fill(dot, with: .color(color))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { val in
                        if dragBasePan == nil {
                            dragBasePan = pan
                        }
                        if let base = dragBasePan {
                            pan = CGSize(width: base.width + val.translation.width, height: base.height + val.translation.height)
                        }
                    }
                    .onEnded { _ in
                        dragBasePan = nil
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { val in
                        gestureZoom = val
                    }
                    .onEnded { val in
                        zoom = max(0.35, min(2.2, zoom * val))
                        gestureZoom = 1.0
                    }
            )
            .onTapGesture(count: 2) {
                fitCanvas(bounds: data.bounds)
            }
            .onTapGesture {
                selectedNodeId = nil
                isolateFocus = false
                inspectorOpen = false
            }

            // 2. Interactive World-Space Overlay Nodes & Track Labels
            ZStack(alignment: .topLeading) {
                // Parallel Track Lane Labels
                ForEach(data.trackLabels, id: \.index) { track in
                    HStack(spacing: 5) {
                        if track.isLive {
                            Circle()
                                .fill(Color(hex: "#34D399"))
                                .frame(width: 6, height: 6)
                        }
                        Text(track.title)
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.5)
                            .foregroundColor(Color(hex: track.colorHex))
                        if !track.subtitle.isEmpty {
                            Text(track.subtitle)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(appearance.textMutedColor)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(appearance.panelColor.opacity(0.85)))
                    .position(x: 118, y: track.y - 36)
                }

                // Interactive Nodes
                ForEach(data.nodes) { node in
                    let matchesSearch = query.isEmpty || node.searchTokens.contains(query)
                    let isSelected = selectedNodeId == node.id
                    let isHovered = hoveredNodeId == node.id
                    let isConnected = !shouldDimOthers || connectedIds.contains(node.id)
                    let nodeOpacity: Double = !matchesSearch ? 0.22 : (isConnected ? 1.0 : 0.28)

                    nodeView(node: node, isSelected: isSelected || isHovered)
                        .opacity(nodeOpacity)
                        .position(node.position)
                        .onHover { hovering in
                            hoveredNodeId = hovering ? node.id : (hoveredNodeId == node.id ? nil : hoveredNodeId)
                        }
                        .onTapGesture {
                            selectedNodeId = node.id
                            inspectorOpen = true
                            if case .commit(let row) = node.kind {
                                store.selectCommit(row.commit.oid)
                            }
                        }
                }
            }
            .frame(width: data.bounds.width, height: data.bounds.height, alignment: .topLeading)
            .scaleEffect(z, anchor: .topLeading)
            .offset(x: pan.width, y: pan.height)

            if store.summary == nil {
                VStack(spacing: 8) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 32))
                        .foregroundColor(appearance.accentColor.opacity(0.75))
                    Text("Open a repository to render its Constellation Canvas")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(appearance.textPrimaryColor)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func nodeView(node: ConstellationCanvasNode, isSelected: Bool) -> some View {
        let accent = Color(hex: node.colorHex)

        switch node.kind {
        case .commit(let row):
            VStack(spacing: 3) {
                ZStack {
                    if node.isHead || node.isLive {
                        Circle()
                            .fill(accent.opacity(0.24))
                            .frame(width: 30, height: 30)
                    }
                    Circle()
                        .fill(row.commit.parents.count > 1 ? appearance.obsidianColor : accent)
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? Color.white : accent, lineWidth: isSelected ? 2.5 : 2)
                        )
                }
                Text(row.commit.shortOid)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(appearance.textSecondaryColor)
                if !node.badges.isEmpty {
                    Text(node.badges[0])
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(Color(hex: "#FBBF24"))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color(hex: "#F59E0B", alpha: 0.16)))
                }
            }
            .frame(width: node.size.width, height: node.size.height)
            .help("\(row.commit.shortOid): \(row.commit.summary)\nby \(row.commit.authorName)")

        default:
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: iconForNode(node.kind))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(accent)
                    Text(node.title)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(appearance.textPrimaryColor)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if node.isLive {
                        Circle()
                            .fill(Color(hex: "#34D399"))
                            .frame(width: 7, height: 7)
                    }
                }

                if !node.subtitle.isEmpty {
                    Text(node.subtitle)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(appearance.textSecondaryColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if !node.badges.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(node.badges.prefix(3), id: \.self) { b in
                            Text(b)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(accent.opacity(0.16)))
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(width: node.size.width, height: node.size.height, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(appearance.elevatedColor.opacity(0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(
                        isSelected ? Color.white : (node.isLive ? Color(hex: "#34D399") : accent.opacity(0.7)),
                        lineWidth: isSelected ? 2 : 1.25
                    )
            )
            .shadow(color: accent.opacity(isSelected || node.isLive ? 0.32 : 0.14), radius: isSelected ? 10 : 5)
        }
    }

    private func iconForNode(_ kind: ConstellationNodeKind) -> String {
        switch kind {
        case .remote: return "cloud.fill"
        case .worktree(let wt): return wt.isMain ? "house.fill" : "square.stack.3d.up.fill"
        case .branch: return "arrow.triangle.branch"
        case .commit: return "circle.fill"
        case .dirtyTree: return "pencil.and.outline"
        case .pr: return "arrow.triangle.pull"
        case .stash: return "archivebox.fill"
        }
    }

    // MARK: - Bottom-Left Legend HUD

    private func legendHUD(data: ConstellationGraphData) -> some View {
        HStack(spacing: 10) {
            legendDot("Origin", color: Color(hex: "#F59E0B"))
            legendDot("Parallel Trees", color: Color(hex: "#A855F7"))
            legendDot("Branches", color: Color(hex: "#38BDF8"))
            legendDot("Origin PRs", color: Color(hex: "#34D399"))
            legendDot("Stacked / Live", color: Color(hex: "#FB923C"))
            Divider().frame(height: 12)
            Text("Drag to pan · Pinch/Buttons to zoom · Double-click to fit")
                .font(.system(size: 10))
                .foregroundColor(appearance.textMutedColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(appearance.panelColor.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(appearance.borderSubtleColor, lineWidth: 1))
    }

    private func legendDot(_ text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(appearance.textSecondaryColor)
        }
    }

    // MARK: - Right Dynamic Node Inspector

    private func nodeInspectorPane(node: ConstellationCanvasNode?, data: ConstellationGraphData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SectionHeaderLabel(title: "Constellation Inspector", appearance: appearance)
                Spacer()
                if selectedNodeId != nil {
                    CosmosButton(title: "Isolate", icon: "scope", appearance: appearance, active: isolateFocus, compact: true) {
                        isolateFocus.toggle()
                    }
                }
                CosmosButton(title: "Close", icon: "xmark", appearance: appearance, compact: true) {
                    selectedNodeId = nil
                    isolateFocus = false
                    inspectorOpen = false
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
                    if let node {
                        nodeDetailCard(node: node, data: data)
                    } else {
                        CosmosCard(appearance: appearance) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Repository Topology Overview")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(appearance.textPrimaryColor)
                                Text("Click any node on the Constellation canvas — a parallel worktree, branch, commit star, remote hub, or Origin PR — to inspect connections and run actions.")
                                    .font(.system(size: 11))
                                    .foregroundColor(appearance.textSecondaryColor)
                                Divider().overlay(appearance.borderSubtleColor)
                                HStack(spacing: 6) {
                                    BadgePill(text: "\(data.stats.trees) Trees", color: Color(hex: "#A855F7"))
                                    BadgePill(text: "\(data.stats.branches) Branches", color: Color(hex: "#38BDF8"))
                                    BadgePill(text: "\(data.stats.prs) PRs", color: Color(hex: "#34D399"))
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

    @ViewBuilder
    private func nodeDetailCard(node: ConstellationCanvasNode, data: ConstellationGraphData) -> some View {
        let connectedEdges = data.edges.filter { $0.fromId == node.id || $0.toId == node.id }

        CosmosCard(appearance: appearance) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: iconForNode(node.kind))
                        .foregroundColor(Color(hex: node.colorHex))
                    Text(node.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(appearance.textPrimaryColor)
                        .textSelection(.enabled)
                    Spacer()
                }
                if !node.subtitle.isEmpty {
                    Text(node.subtitle)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(appearance.textSecondaryColor)
                        .textSelection(.enabled)
                }

                if !node.badges.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(node.badges, id: \.self) { b in
                            BadgePill(text: b, color: Color(hex: node.colorHex))
                        }
                    }
                }

                Divider().overlay(appearance.borderSubtleColor)

                switch node.kind {
                case .worktree(let wt):
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Path: \(wt.path)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(appearance.textMutedColor)
                            .textSelection(.enabled)
                        Text("HEAD: \(String(wt.headOid.prefix(10))) · Dirty files: \(wt.dirtyCount)")
                            .font(.system(size: 11))
                            .foregroundColor(appearance.textSecondaryColor)
                        HStack(spacing: 6) {
                            CosmosButton(title: "Focus in Live", appearance: appearance, primary: true, compact: true) {
                                if let root = store.activeProjectRoot {
                                    store.selectProjectTab(projectRoot: root, tab: wt.isMain ? .main : .worktree(path: wt.path))
                                    store.activeView = .live
                                }
                            }
                            CosmosButton(title: "Git History", appearance: appearance, compact: true) {
                                if let root = store.activeProjectRoot {
                                    store.selectProjectTab(projectRoot: root, tab: wt.isMain ? .main : .worktree(path: wt.path))
                                    store.activeView = .history
                                }
                            }
                            CosmosButton(title: "Terminal", icon: "terminal", appearance: appearance, compact: true) {
                                _ = try? GitProcessRunner.shared.openExternalApp(target: wt.path, mode: store.settings.preferredTerminal.rawValue)
                            }
                        }
                    }

                case .branch(let br, let aheadCount, let stackParent):
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Target: \(String(br.targetOid.prefix(10))) · +\(aheadCount) commit(s)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(appearance.textSecondaryColor)
                        if let stackParent {
                            Text("Stacked on: \(stackParent)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(hex: "#A855F7"))
                        }
                        HStack(spacing: 6) {
                            if !br.isRemote && !br.isHead {
                                CosmosButton(title: "Checkout", appearance: appearance, primary: true, compact: true) {
                                    Task {
                                        await store.runMutation { repoURL in
                                            try GitProcessRunner.shared.checkoutBranch(repoURL: repoURL, branchName: br.name)
                                        }
                                    }
                                }
                            }
                            if !br.isRemote, let root = store.activeProjectRoot {
                                CosmosButton(title: "Spawn Worktree", icon: "plus", appearance: appearance, compact: true) {
                                    let slug = br.name.replacingOccurrences(of: "[^a-zA-Z0-9_-]+", with: "-", options: .regularExpression)
                                    let wtPath = "\(root)-\(slug)"
                                    Task {
                                        let ok = await store.runMutation { repoURL in
                                            try GitProcessRunner.shared.addWorktree(repoURL: repoURL, worktreePath: wtPath, branch: br.name, createNew: false, startPoint: nil)
                                        }
                                        if ok {
                                            await store.refreshProjectWorktrees(root)
                                        }
                                    }
                                }
                            }
                        }
                    }

                case .pr(let pr):
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(pr.headRef) → \(pr.baseRef.isEmpty ? "main" : pr.baseRef)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(hex: "#34D399"))
                        Text("Author: @\(pr.author.isEmpty ? "unknown" : pr.author) · Checks: \(pr.checksState.isEmpty ? "none" : pr.checksState)")
                            .font(.system(size: 11))
                            .foregroundColor(appearance.textSecondaryColor)
                        if pr.additions > 0 || pr.deletions > 0 {
                            Text("+\(pr.additions) -\(pr.deletions) across \(pr.changedFiles) file(s)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(appearance.textMutedColor)
                        }
                        HStack(spacing: 6) {
                            CosmosButton(title: "Open PR", appearance: appearance, primary: true, compact: true) {
                                if let root = store.activeProjectRoot {
                                    store.selectProjectTab(projectRoot: root, tab: .pr(number: pr.number))
                                }
                            }
                            CosmosButton(title: "PR Worktree", icon: "square.stack.3d.up", appearance: appearance, compact: true) {
                                if let root = store.activeProjectRoot {
                                    let slug = pr.headRef.replacingOccurrences(of: "[^a-zA-Z0-9_-]+", with: "-", options: .regularExpression)
                                    let wtPath = "\(root)-pr-\(pr.number)-\(slug)"
                                    Task {
                                        let ok = await store.runMutation { repoURL in
                                            try GitProcessRunner.shared.openPrWorktree(repoURL: repoURL, prNumber: pr.number, headRef: pr.headRef, worktreePath: wtPath)
                                        }
                                        if ok {
                                            await store.refreshProjectWorktrees(root)
                                        }
                                    }
                                }
                            }
                            if let url = URL(string: pr.url), !pr.url.isEmpty {
                                CosmosButton(title: "GitHub", icon: "safari", appearance: appearance, compact: true) {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }

                case .commit(let row):
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.commit.summary.isEmpty ? "(no message)" : row.commit.summary)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(appearance.textPrimaryColor)
                        Text("\(row.commit.authorName) <\(row.commit.authorEmail)>")
                            .font(.system(size: 10.5))
                            .foregroundColor(appearance.textSecondaryColor)
                        HStack(spacing: 6) {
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
                            CosmosButton(title: "Open in History", appearance: appearance, compact: true) {
                                store.selectCommit(row.commit.oid)
                                store.activeView = .history
                            }
                        }
                    }

                case .dirtyTree(let wtPath, _, _, let isMain):
                    HStack(spacing: 6) {
                        CosmosButton(title: "Open Live", appearance: appearance, primary: true, compact: true) {
                            if let root = store.activeProjectRoot {
                                store.selectProjectTab(projectRoot: root, tab: isMain ? .main : .worktree(path: wtPath))
                                store.activeView = .live
                            }
                        }
                        CosmosButton(title: "Staging", appearance: appearance, compact: true) {
                            if let root = store.activeProjectRoot {
                                store.selectProjectTab(projectRoot: root, tab: isMain ? .main : .worktree(path: wtPath))
                                store.activeView = .staging
                            }
                        }
                    }

                case .stash(let st):
                    HStack(spacing: 6) {
                        CosmosButton(title: "Apply & Pop", appearance: appearance, primary: true, compact: true) {
                            Task {
                                await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.applyStash(repoURL: repoURL, stashRef: st.reference, pop: true)
                                }
                            }
                        }
                        CosmosButton(title: "Drop", appearance: appearance, compact: true) {
                            Task {
                                await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.dropStash(repoURL: repoURL, stashRef: st.reference)
                                }
                            }
                        }
                    }

                case .remote:
                    CosmosButton(title: "Fetch Remotes", icon: "icloud.and.arrow.down", appearance: appearance, primary: true, compact: true) {
                        Task {
                            await store.runMutation { repoURL in
                                try GitProcessRunner.shared.fetchRemote(repoURL: repoURL, remote: nil)
                            }
                        }
                    }
                }
            }
        }

        if !connectedEdges.isEmpty {
            CosmosCard(appearance: appearance) {
                VStack(alignment: .leading, spacing: 5) {
                    SectionHeaderLabel(title: "Connections (\(connectedEdges.count))", appearance: appearance)
                    ForEach(connectedEdges.prefix(12)) { edge in
                        let otherId = edge.fromId == node.id ? edge.toId : edge.fromId
                        let otherNode = data.nodes.first { $0.id == otherId }
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: edge.colorHex)).frame(width: 6, height: 6)
                            Text(edge.fromId == node.id ? "→" : "←")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(appearance.textMutedColor)
                            Text(otherNode?.title ?? otherId)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(1)
                            Spacer()
                            if let lbl = edge.label {
                                Text(lbl)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(appearance.textMutedColor)
                            }
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if otherNode != nil { selectedNodeId = otherId }
                        }
                    }
                }
            }
        }

        if case .commit(let row) = node.kind, let detail = store.commitDetail, detail.commit.oid == row.commit.oid {
            CosmosCard(appearance: appearance) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionHeaderLabel(title: "Changed Files (\(detail.files.count))", appearance: appearance)
                    ForEach(detail.files.prefix(15)) { f in
                        HStack {
                            Text(f.path)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(appearance.textPrimaryColor)
                                .lineLimit(1)
                            Spacer()
                            Text("+\(f.additions) -\(f.deletions)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(Color(hex: "#34D399"))
                        }
                    }
                }
            }
        }
    }

    private func fitCanvas(bounds: CGSize) {
        let vw = max(300, viewportSize.width)
        let vh = max(250, viewportSize.height)
        let sx = (vw - 40) / max(1, bounds.width)
        let sy = (vh - 40) / max(1, bounds.height)
        let nextZoom = max(0.38, min(1.15, min(sx, sy)))
        withAnimation(.easeOut(duration: 0.2)) {
            zoom = nextZoom
            pan = CGSize(width: 20, height: 20)
        }
    }

    // MARK: - Dynamic Topology Builder (Parallel Trees + Branches + Commits + Origin PRs)

    private func buildTopology() -> ConstellationGraphData {
        guard let sum = store.summary else {
            return ConstellationGraphData(nodes: [], edges: [], trackLabels: [], bounds: CGSize(width: 900, height: 500), stats: (0, 0, 0, 0))
        }

        let rows = store.layout?.rows ?? []
        let rowByOid = Dictionary(uniqueKeysWithValues: rows.map { ($0.commit.oid, $0) })
        let tagsByOid = Dictionary(grouping: sum.tags, by: \.targetOid)
        let stackByName = Dictionary(uniqueKeysWithValues: currentStacks.map { ($0.name, $0) })

        let worktrees = currentWorktrees.isEmpty
            ? [WorktreeInfo(path: sum.rootPath, headOid: sum.headOid ?? "", branch: sum.headRef, isMain: true, isDetached: sum.isDetached, isPrunable: false, dirtyCount: sum.dirtyCount)]
            : currentWorktrees
        let mainWt = worktrees.first { $0.isMain } ?? worktrees[0]
        let linkedWts = worktrees.filter { !$0.isMain }
        let wtBranches = Set(worktrees.compactMap(\.branch))
        let prs = currentPrs

        // Identify trunk branch name (main / master / mainWt.branch / headRef)
        let trunkName = sum.localBranches.first(where: { $0.name == "main" || $0.name == "master" })?.name
            ?? mainWt.branch
            ?? sum.headRef
            ?? "main"
        let trunkOid = sum.localBranches.first(where: { $0.name == trunkName })?.targetOid ?? mainWt.headOid

        // Walk trunk ancestors
        var trunkChain: [GraphRow] = []
        var trunkOidSet = Set<String>()
        var cursorOid: String? = trunkOid
        while let oid = cursorOid, let r = rowByOid[oid], trunkChain.count < 10 {
            trunkChain.append(r)
            trunkOidSet.insert(oid)
            cursorOid = r.commit.parents.first
        }
        if trunkChain.isEmpty {
            trunkChain = Array(rows.prefix(8))
            trunkOidSet = Set(trunkChain.map { $0.commit.oid })
        }
        // Oldest -> Newest left-to-right
        let orderedTrunk = Array(trunkChain.reversed())

        var nodes: [ConstellationCanvasNode] = []
        var edges: [ConstellationCanvasEdge] = []
        var trackLabels: [(index: Int, title: String, subtitle: String, colorHex: String, isLive: Bool, y: CGFloat)] = []

        let rowSpacing: CGFloat = 116
        let topY: CGFloat = 95
        let remoteX: CGFloat = 125
        let commitStartX: CGFloat = 310
        let commitStepX: CGFloat = 92
        let tipBaseX: CGFloat = commitStartX + CGFloat(max(4, orderedTrunk.count)) * commitStepX + 90
        let dirtyOffsetX: CGFloat = 165
        let prColumnX: CGFloat = tipBaseX + 340

        var nodePosMap: [String: CGPoint] = [:]
        var branchAnchorIdByName: [String: String] = [:]
        var commitAnchorIdByOid: [String: String] = [:]

        // 1. Remote Origin Hub(s)
        let remoteNames = sum.remotes.isEmpty ? ["origin"] : sum.remotes
        if showRemotesAndTags {
            for (rIdx, rName) in remoteNames.prefix(3).enumerated() {
                let ry = topY + CGFloat(rIdx) * 95
                let rId = "remote:\(rName)"
                let rCount = sum.remoteBranches.filter { $0.name.hasPrefix("\(rName)/") }.count
                let pos = CGPoint(x: remoteX, y: ry)
                nodePosMap[rId] = pos
                nodes.append(ConstellationCanvasNode(
                    id: rId,
                    kind: .remote(name: rName, refCount: rCount),
                    title: rName,
                    subtitle: "\(rCount) tracking refs",
                    trackIndex: rIdx,
                    position: pos,
                    size: CGSize(width: 148, height: 54),
                    colorHex: "#F59E0B",
                    isLive: false,
                    isHead: false,
                    badges: ["REMOTE"],
                    searchTokens: "remote \(rName)".lowercased()
                ))
            }
        }

        // 2. Track 0: Main Repo Tree
        let mainY = topY
        let mainLive = store.isWorktreeLive(mainWt)
        let mainLabel = mainWt.branch ?? sum.headRef ?? "main"
        trackLabels.append((0, "MAIN TREE", mainLabel, "#FB923C", mainLive, mainY))

        var prevCommitNodeId: String?
        if showCommits {
            for (cIdx, row) in orderedTrunk.enumerated() {
                let cx = commitStartX + CGFloat(cIdx) * commitStepX
                let pos = CGPoint(x: cx, y: mainY)
                let cId = "commit:\(row.commit.oid)"
                nodePosMap[cId] = pos
                commitAnchorIdByOid[row.commit.oid] = cId
                let tags = (tagsByOid[row.commit.oid] ?? []).map(\.name)
                nodes.append(ConstellationCanvasNode(
                    id: cId,
                    kind: .commit(row),
                    title: row.commit.shortOid,
                    subtitle: row.commit.summary,
                    trackIndex: 0,
                    position: pos,
                    size: CGSize(width: 68, height: 50),
                    colorHex: "#FB923C",
                    isLive: false,
                    isHead: row.commit.refs.contains("HEAD"),
                    badges: showRemotesAndTags ? tags : [],
                    searchTokens: "\(row.commit.shortOid) \(row.commit.summary) \(row.commit.authorName) \(tags.joined(separator: " "))".lowercased()
                ))
                if let prev = prevCommitNodeId, let prevPos = nodePosMap[prev] {
                    edges.append(ConstellationCanvasEdge(
                        id: "chain-\(prev)-\(cId)",
                        fromId: prev,
                        toId: cId,
                        fromPoint: prevPos,
                        toPoint: pos,
                        kind: .commitChain,
                        colorHex: "#FB923C",
                        label: nil
                    ))
                }
                prevCommitNodeId = cId
            }
        }

        // Main tree tip node
        let mainWtId = "wt:\(mainWt.path)"
        let mainTipPos = CGPoint(x: tipBaseX, y: mainY)
        nodePosMap[mainWtId] = mainTipPos
        branchAnchorIdByName[mainLabel] = mainWtId
        if showWorktrees {
            var badges = ["MAIN"]
            if mainWt.dirtyCount > 0 { badges.append("\(mainWt.dirtyCount)M") }
            if mainLive { badges.append("LIVE") }
            nodes.append(ConstellationCanvasNode(
                id: mainWtId,
                kind: .worktree(mainWt),
                title: mainLabel,
                subtitle: URL(fileURLWithPath: mainWt.path).lastPathComponent,
                trackIndex: 0,
                position: mainTipPos,
                size: CGSize(width: 176, height: 64),
                colorHex: "#FB923C",
                isLive: mainLive,
                isHead: mainWt.branch == sum.headRef,
                badges: badges,
                searchTokens: "main tree \(mainLabel) \(mainWt.path)".lowercased()
            ))

            if let prev = prevCommitNodeId, let prevPos = nodePosMap[prev] {
                edges.append(ConstellationCanvasEdge(
                    id: "tip-\(prev)-\(mainWtId)",
                    fromId: prev,
                    toId: mainWtId,
                    fromPoint: prevPos,
                    toPoint: CGPoint(x: mainTipPos.x - 88, y: mainTipPos.y),
                    kind: .worktreeLink,
                    colorHex: "#FB923C",
                    label: nil
                ))
            }

            if showRemotesAndTags, let firstRemote = remoteNames.first,
               let rPos = nodePosMap["remote:\(firstRemote)"],
               let firstTarget = prevCommitNodeId ?? Optional(mainWtId),
               let tPos = nodePosMap[firstTarget] {
                edges.append(ConstellationCanvasEdge(
                    id: "rem-main-\(firstRemote)",
                    fromId: "remote:\(firstRemote)",
                    toId: firstTarget,
                    fromPoint: CGPoint(x: rPos.x + 74, y: rPos.y),
                    toPoint: CGPoint(x: tPos.x - (firstTarget == mainWtId ? 88 : 10), y: tPos.y),
                    kind: .remoteSync,
                    colorHex: "#F59E0B",
                    label: "tracks"
                ))
            }

            if mainWt.dirtyCount > 0 {
                let dId = "dirty:\(mainWt.path)"
                let dPos = CGPoint(x: mainTipPos.x + dirtyOffsetX, y: mainY)
                nodePosMap[dId] = dPos
                nodes.append(ConstellationCanvasNode(
                    id: dId,
                    kind: .dirtyTree(worktreePath: mainWt.path, label: mainLabel, count: mainWt.dirtyCount, isMain: true),
                    title: "Working Tree",
                    subtitle: "\(mainWt.dirtyCount) modified file(s)",
                    trackIndex: 0,
                    position: dPos,
                    size: CGSize(width: 136, height: 52),
                    colorHex: "#FBBF24",
                    isLive: mainLive,
                    isHead: false,
                    badges: ["UNCOMMITTED"],
                    searchTokens: "dirty modified working tree \(mainLabel)".lowercased()
                ))
                edges.append(ConstellationCanvasEdge(
                    id: "edge-dirty-\(mainWtId)",
                    fromId: mainWtId,
                    toId: dId,
                    fromPoint: CGPoint(x: mainTipPos.x + 88, y: mainTipPos.y),
                    toPoint: CGPoint(x: dPos.x - 68, y: dPos.y),
                    kind: .dirtyLink,
                    colorHex: "#FBBF24",
                    label: nil
                ))
            }
        }

        // Helper to trace unique commits & fork anchor on trunk
        func traceUniqueBranch(tipOid: String) -> (unique: [GraphRow], forkOid: String?) {
            var unique: [GraphRow] = []
            var cur: String? = tipOid
            var forkOid: String?
            while let oid = cur, let r = rowByOid[oid], unique.count < 6 {
                if trunkOidSet.contains(oid) {
                    forkOid = oid
                    break
                }
                unique.append(r)
                cur = r.commit.parents.first
            }
            if forkOid == nil, let last = unique.last, let p = last.commit.parents.first, trunkOidSet.contains(p) {
                forkOid = p
            }
            return (Array(unique.reversed()), forkOid)
        }

        var nextTrackIdx = 1

        // 3. Parallel Linked Worktree Trees
        if showWorktrees {
            for (wIdx, wt) in linkedWts.enumerated() {
                let trackIdx = nextTrackIdx
                nextTrackIdx += 1
                let ty = topY + CGFloat(trackIdx) * rowSpacing
                let colorHex = ThemeCatalog.lanePaletteHex[(wIdx + 1) % ThemeCatalog.lanePaletteHex.count]
                let wtLabel = wt.branch ?? URL(fileURLWithPath: wt.path).lastPathComponent
                let isLive = store.isWorktreeLive(wt)

                trackLabels.append((trackIdx, "PARALLEL TREE", wtLabel, colorHex, isLive, ty))

                let traced = traceUniqueBranch(tipOid: wt.headOid)
                let forkAnchorId = traced.forkOid.flatMap { commitAnchorIdByOid[$0] }
                    ?? orderedTrunk.first.flatMap { commitAnchorIdByOid[$0.commit.oid] }
                    ?? mainWtId

                var prevId: String? = forkAnchorId
                var prevPos: CGPoint? = nodePosMap[forkAnchorId]

                if showCommits {
                    let baseX = (prevPos?.x ?? commitStartX) + commitStepX * 0.75
                    for (cIdx, row) in traced.unique.enumerated() {
                        let cx = min(tipBaseX - 135, baseX + CGFloat(cIdx) * commitStepX)
                        let cPos = CGPoint(x: cx, y: ty)
                        let cId = "commit:\(row.commit.oid)"
                        if nodePosMap[cId] == nil {
                            nodePosMap[cId] = cPos
                            commitAnchorIdByOid[row.commit.oid] = cId
                            let tags = (tagsByOid[row.commit.oid] ?? []).map(\.name)
                            nodes.append(ConstellationCanvasNode(
                                id: cId,
                                kind: .commit(row),
                                title: row.commit.shortOid,
                                subtitle: row.commit.summary,
                                trackIndex: trackIdx,
                                position: cPos,
                                size: CGSize(width: 68, height: 50),
                                colorHex: colorHex,
                                isLive: false,
                                isHead: row.commit.refs.contains("HEAD"),
                                badges: showRemotesAndTags ? tags : [],
                                searchTokens: "\(row.commit.shortOid) \(row.commit.summary) \(row.commit.authorName)".lowercased()
                            ))
                        }
                        if let pId = prevId, let pPoint = prevPos {
                            edges.append(ConstellationCanvasEdge(
                                id: "wt-chain-\(trackIdx)-\(pId)-\(cId)",
                                fromId: pId,
                                toId: cId,
                                fromPoint: pPoint,
                                toPoint: nodePosMap[cId] ?? cPos,
                                kind: pId == forkAnchorId ? .branchFork : .commitChain,
                                colorHex: colorHex,
                                label: nil
                            ))
                        }
                        prevId = cId
                        prevPos = nodePosMap[cId] ?? cPos
                    }
                }

                let wtNodeId = "wt:\(wt.path)"
                let wtPos = CGPoint(x: tipBaseX, y: ty)
                nodePosMap[wtNodeId] = wtPos
                if let b = wt.branch { branchAnchorIdByName[b] = wtNodeId }

                var badges = ["WT"]
                if wt.dirtyCount > 0 { badges.append("\(wt.dirtyCount)M") }
                if isLive { badges.append("LIVE") }
                if wt.isDetached { badges.append("DETACHED") }

                nodes.append(ConstellationCanvasNode(
                    id: wtNodeId,
                    kind: .worktree(wt),
                    title: wtLabel,
                    subtitle: URL(fileURLWithPath: wt.path).lastPathComponent,
                    trackIndex: trackIdx,
                    position: wtPos,
                    size: CGSize(width: 176, height: 64),
                    colorHex: colorHex,
                    isLive: isLive,
                    isHead: wt.branch == sum.headRef,
                    badges: badges,
                    searchTokens: "worktree tree \(wtLabel) \(wt.path)".lowercased()
                ))

                if let pId = prevId, let pPoint = prevPos {
                    edges.append(ConstellationCanvasEdge(
                        id: "wt-tip-\(wtNodeId)",
                        fromId: pId,
                        toId: wtNodeId,
                        fromPoint: pPoint,
                        toPoint: CGPoint(x: wtPos.x - 88, y: wtPos.y),
                        kind: .worktreeLink,
                        colorHex: colorHex,
                        label: nil
                    ))
                }

                if wt.dirtyCount > 0 {
                    let dId = "dirty:\(wt.path)"
                    let dPos = CGPoint(x: wtPos.x + dirtyOffsetX, y: ty)
                    nodePosMap[dId] = dPos
                    nodes.append(ConstellationCanvasNode(
                        id: dId,
                        kind: .dirtyTree(worktreePath: wt.path, label: wtLabel, count: wt.dirtyCount, isMain: false),
                        title: "Working Changes",
                        subtitle: "\(wt.dirtyCount) file(s) active",
                        trackIndex: trackIdx,
                        position: dPos,
                        size: CGSize(width: 136, height: 52),
                        colorHex: "#FBBF24",
                        isLive: isLive,
                        isHead: false,
                        badges: ["DIRTY"],
                        searchTokens: "dirty working changes \(wtLabel)".lowercased()
                    ))
                    edges.append(ConstellationCanvasEdge(
                        id: "edge-dirty-\(wtNodeId)",
                        fromId: wtNodeId,
                        toId: dId,
                        fromPoint: CGPoint(x: wtPos.x + 88, y: wtPos.y),
                        toPoint: CGPoint(x: dPos.x - 68, y: dPos.y),
                        kind: .dirtyLink,
                        colorHex: "#FBBF24",
                        label: nil
                    ))
                }
            }
        }

        // 4. Local Branches (not already shown as worktrees)
        let prHeadSet = Set(prs.map(\.headRef))
        let localBranchCandidates = sum.localBranches
            .filter { !wtBranches.contains($0.name) && $0.name != trunkName }
            .sorted { a, b in
                let aHasPr = prHeadSet.contains(a.name)
                let bHasPr = prHeadSet.contains(b.name)
                if aHasPr != bHasPr { return aHasPr }
                if a.isHead != b.isHead { return a.isHead }
                return a.lastCommitEpoch > b.lastCommitEpoch
            }
            .prefix(12)

        var renderedBranchCount = wtBranches.count
        if showBranches {
            for (bIdx, br) in localBranchCandidates.enumerated() {
                renderedBranchCount += 1
                let trackIdx = nextTrackIdx
                nextTrackIdx += 1
                let ty = topY + CGFloat(trackIdx) * rowSpacing
                let colorHex = ThemeCatalog.lanePaletteHex[(bIdx + 2) % ThemeCatalog.lanePaletteHex.count]
                let stackNode = stackByName[br.name]
                let traced = traceUniqueBranch(tipOid: br.targetOid)

                trackLabels.append((trackIdx, "BRANCH", br.name, colorHex, false, ty))

                let forkAnchorId = traced.forkOid.flatMap { commitAnchorIdByOid[$0] }
                    ?? orderedTrunk.first.flatMap { commitAnchorIdByOid[$0.commit.oid] }
                    ?? mainWtId

                var prevId: String? = forkAnchorId
                var prevPos: CGPoint? = nodePosMap[forkAnchorId]

                if showCommits {
                    let baseX = (prevPos?.x ?? commitStartX) + commitStepX * 0.75
                    for (cIdx, row) in traced.unique.enumerated() {
                        let cx = min(tipBaseX - 135, baseX + CGFloat(cIdx) * commitStepX)
                        let cPos = CGPoint(x: cx, y: ty)
                        let cId = "commit:\(row.commit.oid)"
                        if nodePosMap[cId] == nil {
                            nodePosMap[cId] = cPos
                            commitAnchorIdByOid[row.commit.oid] = cId
                            nodes.append(ConstellationCanvasNode(
                                id: cId,
                                kind: .commit(row),
                                title: row.commit.shortOid,
                                subtitle: row.commit.summary,
                                trackIndex: trackIdx,
                                position: cPos,
                                size: CGSize(width: 68, height: 50),
                                colorHex: colorHex,
                                isLive: false,
                                isHead: row.commit.refs.contains("HEAD"),
                                badges: [],
                                searchTokens: "\(row.commit.shortOid) \(row.commit.summary) \(row.commit.authorName)".lowercased()
                            ))
                        }
                        if let pId = prevId, let pPoint = prevPos {
                            edges.append(ConstellationCanvasEdge(
                                id: "br-chain-\(trackIdx)-\(pId)-\(cId)",
                                fromId: pId,
                                toId: cId,
                                fromPoint: pPoint,
                                toPoint: nodePosMap[cId] ?? cPos,
                                kind: pId == forkAnchorId ? .branchFork : .commitChain,
                                colorHex: colorHex,
                                label: nil
                            ))
                        }
                        prevId = cId
                        prevPos = nodePosMap[cId] ?? cPos
                    }
                }

                let brId = "branch:\(br.name)"
                let brPos = CGPoint(x: tipBaseX, y: ty)
                nodePosMap[brId] = brPos
                branchAnchorIdByName[br.name] = brId

                var badges: [String] = []
                if br.isHead { badges.append("HEAD") }
                if traced.unique.count > 0 { badges.append("+\(traced.unique.count)") }
                if let sp = stackNode?.parentBranch { badges.append("↑ \(sp)") }

                nodes.append(ConstellationCanvasNode(
                    id: brId,
                    kind: .branch(br, aheadCount: traced.unique.count, stackParent: stackNode?.parentBranch),
                    title: br.name,
                    subtitle: String(br.targetOid.prefix(7)),
                    trackIndex: trackIdx,
                    position: brPos,
                    size: CGSize(width: 176, height: 58),
                    colorHex: colorHex,
                    isLive: false,
                    isHead: br.isHead,
                    badges: badges,
                    searchTokens: "branch \(br.name) \(stackNode?.parentBranch ?? "")".lowercased()
                ))

                if let pId = prevId, let pPoint = prevPos {
                    edges.append(ConstellationCanvasEdge(
                        id: "br-tip-\(brId)",
                        fromId: pId,
                        toId: brId,
                        fromPoint: pPoint,
                        toPoint: CGPoint(x: brPos.x - 88, y: brPos.y),
                        kind: .branchFork,
                        colorHex: colorHex,
                        label: nil
                    ))
                }
            }
        }

        // Stacked branch parent->child links
        for st in currentStacks {
            guard let parent = st.parentBranch,
                  let pId = branchAnchorIdByName[parent],
                  let cId = branchAnchorIdByName[st.name],
                  let pPos = nodePosMap[pId],
                  let cPos = nodePosMap[cId] else { continue }
            edges.append(ConstellationCanvasEdge(
                id: "stack-\(pId)-\(cId)",
                fromId: pId,
                toId: cId,
                fromPoint: CGPoint(x: pPos.x, y: pPos.y + 28),
                toPoint: CGPoint(x: cPos.x, y: cPos.y - 28),
                kind: .stackLink,
                colorHex: "#A855F7",
                label: "stacked +\(st.aheadOfParent)"
            ))
        }

        // Stashes anchored to main tip or HEAD commit
        if showRemotesAndTags {
            for (sIdx, st) in sum.tags.prefix(0).enumerated() { _ = (sIdx, st) }
            for (sIdx, st) in store.stashes.prefix(4).enumerated() {
                let anchorId = commitAnchorIdByOid[st.oid] ?? mainWtId
                if let aPos = nodePosMap[anchorId] {
                    let sId = "stash:\(st.reference)"
                    let sPos = CGPoint(x: aPos.x + CGFloat(sIdx) * 145, y: max(36, aPos.y - 54))
                    nodePosMap[sId] = sPos
                    nodes.append(ConstellationCanvasNode(
                        id: sId,
                        kind: .stash(st),
                        title: st.reference,
                        subtitle: st.message,
                        trackIndex: 0,
                        position: sPos,
                        size: CGSize(width: 140, height: 46),
                        colorHex: "#F59E0B",
                        isLive: false,
                        isHead: false,
                        badges: ["STASH"],
                        searchTokens: "stash \(st.reference) \(st.message)".lowercased()
                    ))
                    edges.append(ConstellationCanvasEdge(
                        id: "stash-edge-\(sId)",
                        fromId: anchorId,
                        toId: sId,
                        fromPoint: aPos,
                        toPoint: sPos,
                        kind: .stashAnchor,
                        colorHex: "#F59E0B",
                        label: nil
                    ))
                }
            }
        }

        // 5. Origin PRs (wired from headRef -> PR -> baseRef)
        if showPrs {
            var extraPrTrackOffset = 0
            for (pIdx, pr) in prs.prefix(14).enumerated() {
                let prId = "pr:\(pr.number)"
                var sourceId = branchAnchorIdByName[pr.headRef]

                // Create remote branch anchor if PR source branch isn't local/worktree
                if sourceId == nil {
                    let trackIdx = nextTrackIdx + extraPrTrackOffset
                    extraPrTrackOffset += 1
                    let ty = topY + CGFloat(trackIdx) * rowSpacing
                    let rBranchId = "remote-br:\(pr.headRef)"
                    let rBrPos = CGPoint(x: tipBaseX, y: ty)
                    let syntheticBranch = BranchRef(name: "origin/\(pr.headRef)", fullName: "refs/remotes/origin/\(pr.headRef)", targetOid: "", isHead: false, isRemote: true)
                    nodePosMap[rBranchId] = rBrPos
                    branchAnchorIdByName[pr.headRef] = rBranchId
                    sourceId = rBranchId
                    trackLabels.append((trackIdx, "ORIGIN BRANCH", "origin/\(pr.headRef)", "#64748B", false, ty))
                    nodes.append(ConstellationCanvasNode(
                        id: rBranchId,
                        kind: .branch(syntheticBranch, aheadCount: 0, stackParent: nil),
                        title: "origin/\(pr.headRef)",
                        subtitle: "Remote PR Head",
                        trackIndex: trackIdx,
                        position: rBrPos,
                        size: CGSize(width: 176, height: 54),
                        colorHex: "#64748B",
                        isLive: false,
                        isHead: false,
                        badges: ["ORIGIN"],
                        searchTokens: "origin \(pr.headRef) remote".lowercased()
                    ))
                    if showRemotesAndTags, let firstRemote = remoteNames.first, let rPos = nodePosMap["remote:\(firstRemote)"] {
                        edges.append(ConstellationCanvasEdge(
                            id: "rem-pr-br-\(pr.number)",
                            fromId: "remote:\(firstRemote)",
                            toId: rBranchId,
                            fromPoint: CGPoint(x: rPos.x + 74, y: rPos.y),
                            toPoint: CGPoint(x: rBrPos.x - 88, y: rBrPos.y),
                            kind: .remoteSync,
                            colorHex: "#64748B",
                            label: nil
                        ))
                    }
                }

                let sourcePos = sourceId.flatMap { nodePosMap[$0] } ?? CGPoint(x: tipBaseX, y: topY + CGFloat(pIdx) * 86)
                let prPos = CGPoint(x: prColumnX, y: sourcePos.y)
                nodePosMap[prId] = prPos

                let checksUpper = pr.checksState.uppercased()
                let prColorHex: String = {
                    if pr.isDraft { return "#94A3B8" }
                    if checksUpper.contains("FAIL") || checksUpper.contains("ERROR") { return "#F43F5E" }
                    if checksUpper.contains("PEND") || checksUpper.contains("PROGRESS") { return "#FBBF24" }
                    return "#34D399"
                }()

                var prBadges = [pr.isDraft ? "DRAFT" : "OPEN PR"]
                if !pr.checksState.isEmpty { prBadges.append(pr.checksState) }
                if pr.additions > 0 || pr.deletions > 0 { prBadges.append("+\(pr.additions) -\(pr.deletions)") }

                nodes.append(ConstellationCanvasNode(
                    id: prId,
                    kind: .pr(pr),
                    title: "#\(pr.number) \(pr.title)",
                    subtitle: "@\(pr.author.isEmpty ? "origin" : pr.author) · \(pr.headRef) → \(pr.baseRef.isEmpty ? trunkName : pr.baseRef)",
                    trackIndex: pIdx,
                    position: prPos,
                    size: CGSize(width: 224, height: 68),
                    colorHex: prColorHex,
                    isLive: false,
                    isHead: false,
                    badges: prBadges,
                    searchTokens: "pr #\(pr.number) \(pr.title) \(pr.headRef) \(pr.baseRef) \(pr.author)".lowercased()
                ))

                if let srcId = sourceId {
                    edges.append(ConstellationCanvasEdge(
                        id: "pr-src-\(pr.number)",
                        fromId: srcId,
                        toId: prId,
                        fromPoint: CGPoint(x: sourcePos.x + 88, y: sourcePos.y),
                        toPoint: CGPoint(x: prPos.x - 112, y: prPos.y),
                        kind: .prSource,
                        colorHex: prColorHex,
                        label: "PR #\(pr.number)"
                    ))
                }

                let targetName = pr.baseRef.isEmpty ? trunkName : pr.baseRef
                if let targetId = branchAnchorIdByName[targetName] ?? Optional(mainWtId),
                   let targetPos = nodePosMap[targetId] {
                    edges.append(ConstellationCanvasEdge(
                        id: "pr-dst-\(pr.number)",
                        fromId: prId,
                        toId: targetId,
                        fromPoint: CGPoint(x: prPos.x + 112, y: prPos.y),
                        toPoint: CGPoint(x: targetPos.x + 88, y: targetPos.y + 10),
                        kind: .prTarget,
                        colorHex: prColorHex,
                        label: "→ \(targetName)"
                    ))
                }
            }
        }

        let maxX = (nodes.map { $0.position.x + $0.size.width / 2 }.max() ?? 900) + 140
        let maxY = (nodes.map { $0.position.y + $0.size.height / 2 }.max() ?? 500) + 90
        let commitCount = nodes.filter { if case .commit = $0.kind { return true }; return false }.count

        return ConstellationGraphData(
            nodes: nodes,
            edges: edges,
            trackLabels: trackLabels,
            bounds: CGSize(width: max(920, maxX), height: max(500, maxY)),
            stats: (
                trees: worktrees.count,
                branches: renderedBranchCount,
                prs: prs.count,
                commits: commitCount
            )
        )
    }
}
