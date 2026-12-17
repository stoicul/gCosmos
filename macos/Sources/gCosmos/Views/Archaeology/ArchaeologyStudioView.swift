import SwiftUI
import gCosmosCore

struct ArchaeologyStudioView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    enum SubTab: String, CaseIterable, Identifiable {
        case bisect = "Bisect Detective"
        case timeline = "File Time-Slider & Blame"
        case search = "Pickaxe & .gitignore"
        case bloat = "Repo Bloat Radar"

        var id: String { rawValue }
    }

    @State private var subTab: SubTab = .bisect
    @State private var bisect: BisectState?
    @State private var badRef = "HEAD"
    @State private var goodRef = "HEAD~10"

    @State private var filePath = "README.md"
    @State private var history: [FileHistoryEntry] = []
    @State private var sliderIndex: Double = 0
    @State private var fileSource = ""
    @State private var blameLines: [BlameLine] = []
    @State private var showBlame = false

    @State private var pickaxeQuery = ""
    @State private var isRegex = false
    @State private var pickaxeHits: [PickaxeHit] = []
    @State private var ignorePath = "node_modules/test.js"
    @State private var ignoreMatch: IgnoreRuleMatch?

    @State private var bloatObjects: [BloatObject] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CosmosSegmentedPicker(
                options: SubTab.allCases.map { ($0, $0.rawValue) },
                selection: $subTab,
                appearance: appearance,
                compact: false
            )
            .onChange(of: subTab) { newTab in
                if newTab == .bloat {
                    loadBloat()
                }
            }

            switch subTab {
            case .bisect:
                bisectPanel
            case .timeline:
                timelinePanel
            case .search:
                searchPanel
            case .bloat:
                bloatPanel
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(appearance.obsidianColor)
        .onAppear { refreshBisect() }
        .onChange(of: store.summary?.rootPath) { _ in refreshBisect() }
    }

    private var bisectPanel: some View {
        CosmosCard(appearance: appearance, padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionHeaderLabel(title: "Visual Bisect Detective (Binary Search Bug Hunter)", appearance: appearance)
                    Spacer()
                    BadgePill(
                        text: bisect?.active == true ? "Testing \(bisect?.currentOid ?? "HEAD")" : "Idle",
                        color: bisect?.active == true ? appearance.accentColor : Color(hex: "#64748B")
                    )
                }

                if bisect?.active != true {
                    HStack(spacing: 8) {
                        TextField("Known Bad ref", text: $badRef)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                        TextField("Known Good ref", text: $goodRef)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                        Button("Start Bisect") {
                            let bad = badRef.trimmingCharacters(in: .whitespacesAndNewlines)
                            let good = goodRef.trimmingCharacters(in: .whitespacesAndNewlines)
                            Task {
                                await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.bisectStart(repoURL: repoURL, badRef: bad, goodRef: good)
                                }
                                refreshBisect()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appearance.accentColor)
                        .disabled(store.loading)
                    }
                } else {
                    HStack(spacing: 8) {
                        Button("Mark Good") { runBisectMark("good") }
                            .buttonStyle(.bordered)
                            .tint(Color(hex: "#34D399"))
                        Button("Mark Bad") { runBisectMark("bad") }
                            .buttonStyle(.bordered)
                            .tint(Color(hex: "#F43F5E"))
                        Button("Skip Commit") { runBisectMark("skip") }
                            .buttonStyle(.bordered)
                        Button("Reset / Exit Bisect") {
                            Task {
                                await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.bisectReset(repoURL: repoURL)
                                }
                                refreshBisect()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appearance.accentColor)
                    }
                }

                ScrollView {
                    if let lines = bisect?.logLines, !lines.isEmpty {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(appearance.textSecondaryColor)
                                    .textSelection(.enabled)
                            }
                        }
                    } else {
                        Text("Start a bisect session with a known Bad commit and an older Good commit to pinpoint regressions in O(log N) steps.")
                            .font(.system(size: 12))
                            .foregroundColor(appearance.textMutedColor)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 8).fill(appearance.obsidianColor))
            }
        }
    }

    private var timelinePanel: some View {
        CosmosCard(appearance: appearance, padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("Relative path (e.g. README.md)", text: $filePath)
                        .textFieldStyle(.roundedBorder)
                    Button("Load Timeline") {
                        loadTimeline()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(appearance.accentColor)
                    Button(showBlame ? "Time-Slider" : "Blame Heatmap") {
                        showBlame.toggle()
                    }
                    .buttonStyle(.bordered)
                }

                if !showBlame && !history.isEmpty {
                    let idx = min(max(0, Int(sliderIndex.rounded())), history.count - 1)
                    VStack(alignment: .leading, spacing: 4) {
                        if history.count > 1 {
                            Slider(value: $sliderIndex, in: 0...Double(history.count - 1), step: 1) { _ in
                                scrubHistory(index: Int(sliderIndex.rounded()))
                            }
                            .onChange(of: sliderIndex) { newVal in
                                scrubHistory(index: Int(newVal.rounded()))
                            }
                        }
                        let entry = history[idx]
                        HStack(spacing: 8) {
                            BadgePill(text: entry.shortOid, color: appearance.accentColor)
                            Text(entry.summary)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(appearance.textPrimaryColor)
                            Spacer()
                            Text("\(entry.author) · \(Date(timeIntervalSince1970: TimeInterval(entry.timestampEpoch)).formatted())")
                                .font(.system(size: 11))
                                .foregroundColor(appearance.textMutedColor)
                        }
                    }
                }

                ScrollView([.vertical, .horizontal]) {
                    if showBlame {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(blameLines) { b in
                                HStack(spacing: 8) {
                                    Text("\(b.lineNo)")
                                        .foregroundColor(appearance.textMutedColor)
                                        .frame(width: 38, alignment: .trailing)
                                    Text(b.shortOid)
                                        .foregroundColor(appearance.accentColor)
                                        .frame(width: 66, alignment: .leading)
                                    Text(b.author)
                                        .foregroundColor(appearance.secondaryAccentColor)
                                        .frame(width: 110, alignment: .leading)
                                        .lineLimit(1)
                                    Text(b.content)
                                        .foregroundColor(appearance.textPrimaryColor)
                                        .textSelection(.enabled)
                                }
                                .font(.system(size: store.settings.monoFontSize, design: .monospaced))
                            }
                        }
                    } else {
                        Text(fileSource.isEmpty ? "Enter a file path and click Load Timeline." : fileSource)
                            .font(.system(size: store.settings.monoFontSize, design: .monospaced))
                            .foregroundColor(appearance.textPrimaryColor)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 8).fill(appearance.obsidianColor))
            }
        }
    }

    private var searchPanel: some View {
        HSplitView {
            CosmosCard(appearance: appearance, padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeaderLabel(title: "Pickaxe History Search (-S / -G)", appearance: appearance)
                    HStack(spacing: 6) {
                        TextField("Symbol or string added/removed...", text: $pickaxeQuery)
                            .textFieldStyle(.roundedBorder)
                        Toggle("Regex", isOn: $isRegex)
                            .toggleStyle(.checkbox)
                        Button("Search") {
                            guard let root = store.summary?.rootPath else { return }
                            let q = pickaxeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                            let regex = isRegex
                            Task {
                                if let (hits, ev) = try? await Task.detached(operation: {
                                    try GitProcessRunner.shared.pickaxeSearch(repoURL: URL(fileURLWithPath: root), query: q, isRegex: regex)
                                }).value {
                                    store.appendCommandEvent(ev)
                                    pickaxeHits = hits
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appearance.accentColor)
                        .disabled(pickaxeQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(pickaxeHits) { hit in
                                HStack {
                                    Text(hit.summary)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(appearance.textPrimaryColor)
                                        .lineLimit(1)
                                    Spacer()
                                    BadgePill(text: hit.shortOid, color: appearance.accentColor)
                                }
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                            }
                        }
                    }
                }
            }

            CosmosCard(appearance: appearance, padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeaderLabel(title: ".gitignore Rule Debugger (git check-ignore -v)", appearance: appearance)
                    HStack(spacing: 6) {
                        TextField("Path to test...", text: $ignorePath)
                            .textFieldStyle(.roundedBorder)
                        Button("Check") {
                            guard let root = store.summary?.rootPath else { return }
                            let p = ignorePath.trimmingCharacters(in: .whitespacesAndNewlines)
                            Task {
                                if let (m, ev) = try? await Task.detached(operation: {
                                    try GitProcessRunner.shared.debugGitignore(repoURL: URL(fileURLWithPath: root), filePath: p)
                                }).value {
                                    store.appendCommandEvent(ev)
                                    ignoreMatch = m
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(appearance.accentColor)
                    }
                    if let m = ignoreMatch {
                        CosmosCard(appearance: appearance) {
                            if m.ignored {
                                Text("Ignored by \(m.sourceFile ?? ".gitignore"):\(m.lineNo.map(String.init) ?? "?") → pattern `\(m.pattern ?? "")`")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: "#FBBF24"))
                            } else {
                                Text("Not ignored — eligible for tracking.")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: "#34D399"))
                            }
                        }
                    }
                    Spacer()
                }
            }
        }
    }

    private var bloatPanel: some View {
        let maxBloat = max(1, bloatObjects.first?.sizeBytes ?? 1)
        return CosmosCard(appearance: appearance, padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionHeaderLabel(title: "Repo Bloat Radar (Largest Git Blobs)", appearance: appearance)
                    Spacer()
                    Button("Analyze") { loadBloat() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                ScrollView {
                    if bloatObjects.isEmpty {
                        Text("Click Analyze to inspect largest blobs across all refs.")
                            .font(.system(size: 12))
                            .foregroundColor(appearance.textMutedColor)
                    } else {
                        LazyVStack(spacing: 6) {
                            ForEach(bloatObjects) { obj in
                                let pct = Double(obj.sizeBytes) / Double(maxBloat)
                                HStack(spacing: 10) {
                                    Text(obj.path)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundColor(appearance.textPrimaryColor)
                                        .lineLimit(1)
                                    Spacer()
                                    GeometryReader { geo in
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(appearance.accentColor.opacity(0.65))
                                            .frame(width: max(4, geo.size.width * pct), height: 8)
                                    }
                                    .frame(width: 140, height: 8)
                                    BadgePill(text: formatBytes(obj.sizeBytes), color: appearance.accentColor)
                                }
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                            }
                        }
                    }
                }
            }
        }
    }

    private func refreshBisect() {
        guard let root = store.summary?.rootPath else { return }
        Task {
            if let (st, _) = try? await Task.detached(operation: {
                try GitProcessRunner.shared.getBisectState(repoURL: URL(fileURLWithPath: root))
            }).value {
                bisect = st
            }
        }
    }

    private func runBisectMark(_ verdict: String) {
        Task {
            await store.runMutation { repoURL in
                try GitProcessRunner.shared.bisectMark(repoURL: repoURL, verdict: verdict)
            }
            refreshBisect()
        }
    }

    private func loadTimeline() {
        guard let root = store.summary?.rootPath else { return }
        let path = filePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        let url = URL(fileURLWithPath: root)
        Task {
            let loaded = await Task.detached {
                let hist = (try? GitProcessRunner.shared.fileHistory(repoURL: url, filePath: path, limit: 60).0) ?? []
                let blame = (try? GitProcessRunner.shared.blameFile(repoURL: url, filePath: path).0) ?? []
                let src = hist.first.flatMap { try? GitProcessRunner.shared.readFileAtCommit(repoURL: url, oid: $0.oid, filePath: path).0 } ?? ""
                return (hist, blame, src)
            }.value
            history = loaded.0
            blameLines = loaded.1
            sliderIndex = 0
            fileSource = loaded.2
        }
    }

    private func scrubHistory(index: Int) {
        guard index >= 0 && index < history.count, let root = store.summary?.rootPath else { return }
        let entry = history[index]
        let path = filePath.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            if let (src, _) = try? await Task.detached(operation: {
                try GitProcessRunner.shared.readFileAtCommit(repoURL: URL(fileURLWithPath: root), oid: entry.oid, filePath: path)
            }).value {
                fileSource = src
            }
        }
    }

    private func loadBloat() {
        guard let root = store.summary?.rootPath else { return }
        Task {
            if let (objs, ev) = try? await Task.detached(operation: {
                try GitProcessRunner.shared.analyzeRepoBloat(repoURL: URL(fileURLWithPath: root), limit: 20)
            }).value {
                store.appendCommandEvent(ev)
                bloatObjects = objs
            }
        }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024.0) }
        return String(format: "%.2f MB", Double(bytes) / (1024.0 * 1024.0))
    }
}
