import SwiftUI
import gCosmosCore

struct DiffViewerView: View {
    let diff: FileDiff?
    @Binding var mode: DiffViewMode
    @Binding var zenDiff: Bool
    let monoFontSize: Double
    let appearance: EffectiveAppearance
    var canStage: Bool = false
    var onStageHunk: ((Int) -> Void)? = nil
    var onStageLines: ((Int, [Int]) -> Void)? = nil

    @State private var selectedByHunk: [Int: Set<Int>] = [:]

    var body: some View {
        VStack(spacing: 0) {
            if let diff {
                // Toolbar
                HStack(spacing: 8) {
                    Text(diff.path)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(appearance.textPrimaryColor)
                        .lineLimit(1)
                    if diff.staged {
                        BadgePill(text: "Staged", color: Color(hex: "#34D399"))
                    }
                    BadgePill(text: "+\(diff.additions)", color: Color(hex: "#34D399"))
                    BadgePill(text: "-\(diff.deletions)", color: Color(hex: "#F43F5E"))
                    Spacer()

                    CosmosSegmentedPicker(
                        options: [(DiffViewMode.unified, "Unified"), (DiffViewMode.split, "Split")],
                        selection: $mode,
                        appearance: appearance
                    )
                    .help("Switch between Unified and Side-by-Side Split diff views")

                    CosmosButton(
                        title: zenDiff ? "Restore" : "Zen",
                        icon: zenDiff ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        appearance: appearance,
                        active: zenDiff,
                        compact: true
                    ) {
                        zenDiff.toggle()
                    }
                    .help("Toggle Zen Diff Zoom (⌘⇧Z)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(appearance.panelColor)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
                }

                // Body
                if diff.isBinary {
                    Spacer()
                    Text("Binary file changed — preview not available as text.")
                        .font(.system(size: 12))
                        .foregroundColor(appearance.textMutedColor)
                    Spacer()
                } else if diff.hunks.isEmpty {
                    Spacer()
                    Text("No textual diff hunks (file mode change or empty diff).")
                        .font(.system(size: 12))
                        .foregroundColor(appearance.textMutedColor)
                    Spacer()
                } else {
                    GeometryReader { geo in
                        let minContentWidth = max(320.0, geo.size.width - 20.0)
                        let splitColWidth = max(320.0, (minContentWidth - 1.0) / 2.0)
                        ScrollView([.vertical, .horizontal]) {
                            LazyVStack(alignment: .leading, spacing: 10) {
                                ForEach(diff.hunks) { hunk in
                                    hunkView(
                                        diff: diff,
                                        hunk: hunk,
                                        minWidth: minContentWidth,
                                        splitColWidth: splitColWidth
                                    )
                                }
                            }
                            .frame(minWidth: minContentWidth, alignment: .leading)
                            .padding(10)
                        }
                        .background(appearance.obsidianColor)
                    }
                }
            } else {
                Spacer()
                Text("Select a changed file to inspect syntax-highlighted diffs, stage individual hunks, or pick specific lines.")
                    .font(.system(size: 12.5))
                    .foregroundColor(appearance.textMutedColor)
                    .multilineTextAlignment(.center)
                    .padding()
                Spacer()
            }
        }
        .onChange(of: diff?.path) { _ in selectedByHunk = [:] }
        .onChange(of: diff?.staged) { _ in selectedByHunk = [:] }
    }

    @ViewBuilder
    private func hunkView(diff: FileDiff, hunk: DiffHunk, minWidth: CGFloat, splitColWidth: CGFloat) -> some View {
        let selected = selectedByHunk[hunk.index] ?? []
        let actionWord = diff.staged ? "Unstage" : "Stage"

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(hunk.header)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Color(hex: "#38BDF8"))
                Spacer()
                if canStage {
                    if !selected.isEmpty, let onStageLines {
                        CosmosButton(
                            title: "\(actionWord) \(selected.count) Line\(selected.count > 1 ? "s" : "")",
                            appearance: appearance,
                            primary: true,
                            compact: true
                        ) {
                            onStageLines(hunk.index, selected.sorted())
                            selectedByHunk[hunk.index] = []
                        }
                    }
                    if let onStageHunk {
                        CosmosButton(title: "\(actionWord) Hunk", appearance: appearance, compact: true) {
                            onStageHunk(hunk.index)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(appearance.elevatedColor)

            if mode == .unified {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(hunk.lines.enumerated()), id: \.offset) { idx, line in
                        let selectable = canStage && line.kind != .context
                        let checked = selected.contains(idx)
                        unifiedLineRow(line: line, selectable: selectable, checked: checked)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if selectable {
                                    toggleLine(hunkIndex: hunk.index, lineIndex: idx)
                                }
                            }
                    }
                }
            } else {
                let pairs = buildSplitPairs(hunk: hunk)
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                        HStack(spacing: 0) {
                            splitCell(item: pair.left, isLeft: true, hunkIndex: hunk.index, selected: selected, colWidth: splitColWidth)
                            Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
                            splitCell(item: pair.right, isLeft: false, hunkIndex: hunk.index, selected: selected, colWidth: splitColWidth)
                        }
                    }
                }
            }
        }
        .frame(minWidth: minWidth, maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(appearance.borderSubtleColor, lineWidth: 1))
    }

    private func unifiedLineRow(line: DiffLine, selectable: Bool, checked: Bool) -> some View {
        let clean = line.content.hasSuffix("\r") ? String(line.content.dropLast()) : line.content
        let attr = SyntaxHighlighter.attributedLine(
            clean,
            spans: line.spans,
            lineKind: line.kind,
            baseTextColor: appearance.textPrimaryColor,
            isLightTheme: appearance.theme.isLight
        )
        return HStack(spacing: 6) {
            Text(selectable ? (checked ? "☑" : "☐") : " ")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(checked ? appearance.accentColor : appearance.textMutedColor)
                .frame(width: 16)
            Text(line.oldLineNo.map(String.init) ?? "")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(appearance.textMutedColor)
                .frame(width: 34, alignment: .trailing)
            Text(line.newLineNo.map(String.init) ?? "")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(appearance.textMutedColor)
                .frame(width: 34, alignment: .trailing)
            Text(line.kind == .added ? "+" : line.kind == .removed ? "-" : " ")
                .font(.system(size: monoFontSize, weight: .bold, design: .monospaced))
                .foregroundColor(line.kind == .added ? Color(hex: "#34D399") : line.kind == .removed ? Color(hex: "#F43F5E") : appearance.textMutedColor)
                .frame(width: 12)
            Text(attr)
                .font(.system(size: monoFontSize, design: .monospaced))
                .fixedSize(horizontal: true, vertical: false)
                .textSelection(.enabled)
            Spacer(minLength: 20)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(lineBackground(kind: line.kind, selected: checked))
    }

    @ViewBuilder
    private func splitCell(item: (line: DiffLine, index: Int)?, isLeft: Bool, hunkIndex: Int, selected: Set<Int>, colWidth: CGFloat) -> some View {
        if let item {
            let clean = item.line.content.hasSuffix("\r") ? String(item.line.content.dropLast()) : item.line.content
            let checked = selected.contains(item.index)
            let selectable = canStage && item.line.kind != .context
            let attr = SyntaxHighlighter.attributedLine(
                clean,
                spans: item.line.spans,
                lineKind: item.line.kind,
                baseTextColor: appearance.textPrimaryColor,
                isLightTheme: appearance.theme.isLight
            )
            HStack(spacing: 6) {
                Text((isLeft ? item.line.oldLineNo : item.line.newLineNo).map(String.init) ?? "")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(appearance.textMutedColor)
                    .frame(width: 32, alignment: .trailing)
                Text(attr)
                    .font(.system(size: monoFontSize, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: false)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .frame(minWidth: colWidth, maxWidth: .infinity, alignment: .leading)
            .background(lineBackground(kind: item.line.kind, selected: checked))
            .contentShape(Rectangle())
            .onTapGesture {
                if selectable {
                    toggleLine(hunkIndex: hunkIndex, lineIndex: item.index)
                }
            }
        } else {
            Color.clear
                .frame(minWidth: colWidth, maxWidth: .infinity, minHeight: 18)
                .background(appearance.panelColor.opacity(0.3))
        }
    }

    private func lineBackground(kind: DiffLineKind, selected: Bool) -> Color {
        if selected {
            return appearance.accentColor.opacity(0.22)
        }
        switch kind {
        case .added: return Color(hex: "#34D399", alpha: 0.12)
        case .removed: return Color(hex: "#F43F5E", alpha: 0.12)
        case .context: return Color.clear
        }
    }

    private func toggleLine(hunkIndex: Int, lineIndex: Int) {
        var set = selectedByHunk[hunkIndex] ?? []
        if set.contains(lineIndex) {
            set.remove(lineIndex)
        } else {
            set.insert(lineIndex)
        }
        selectedByHunk[hunkIndex] = set
    }

    private struct SplitPair {
        let left: (line: DiffLine, index: Int)?
        let right: (line: DiffLine, index: Int)?
    }

    private func buildSplitPairs(hunk: DiffHunk) -> [SplitPair] {
        var pairs: [SplitPair] = []
        var i = 0
        let lines = hunk.lines
        while i < lines.count {
            let cur = lines[i]
            if cur.kind == .context {
                pairs.append(SplitPair(left: (cur, i), right: (cur, i)))
                i += 1
            } else if cur.kind == .removed {
                var remGroup: [(DiffLine, Int)] = []
                while i < lines.count && lines[i].kind == .removed {
                    remGroup.append((lines[i], i))
                    i += 1
                }
                var addGroup: [(DiffLine, Int)] = []
                while i < lines.count && lines[i].kind == .added {
                    addGroup.append((lines[i], i))
                    i += 1
                }
                let maxLen = max(remGroup.count, addGroup.count)
                for k in 0..<maxLen {
                    pairs.append(SplitPair(
                        left: k < remGroup.count ? remGroup[k] : nil,
                        right: k < addGroup.count ? addGroup[k] : nil
                    ))
                }
            } else {
                pairs.append(SplitPair(left: nil, right: (cur, i)))
                i += 1
            }
        }
        return pairs
    }
}

// MARK: - Full-File Commit Diff Modal

private enum FullFileDisplayItem: Identifiable {
    case unifiedRow(rawIndex: Int, line: DiffLine)
    case splitRow(rawIndex: Int, left: DiffLine?, right: DiffLine?)
    case unchangedFold(id: String, startRawIndex: Int, endRawIndex: Int, startLineNo: Int, endLineNo: Int, lineCount: Int)

    var id: String {
        switch self {
        case .unifiedRow(let idx, _): return "u-\(idx)"
        case .splitRow(let idx, _, _): return "s-\(idx)"
        case .unchangedFold(let id, _, _, _, _, _): return id
        }
    }
}

struct FullFileDiffSheetView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var viewMode: DiffViewMode = .unified
    @State private var searchText: String = ""
    @State private var activeMatchIndex: Int = 0
    @State private var currentChangeIdx: Int = 0
    @State private var didAutoScroll: Bool = false
    @State private var hideUnchanged: Bool = false
    @State private var expandedUnchangedIds: Set<String> = []
    @State private var collapsedBlockStarts: Set<Int> = []
    @FocusState private var searchFieldFocused: Bool

    private struct SplitPair {
        let left: DiffLine?
        let right: DiffLine?
    }

    private func buildSplitPairs(hunk: DiffHunk) -> [SplitPair] {
        var pairs: [SplitPair] = []
        var i = 0
        let lines = hunk.lines
        while i < lines.count {
            let cur = lines[i]
            if cur.kind == .context {
                pairs.append(SplitPair(left: cur, right: cur))
                i += 1
            } else if cur.kind == .removed {
                var remGroup: [DiffLine] = []
                while i < lines.count && lines[i].kind == .removed {
                    remGroup.append(lines[i])
                    i += 1
                }
                var addGroup: [DiffLine] = []
                while i < lines.count && lines[i].kind == .added {
                    addGroup.append(lines[i])
                    i += 1
                }
                let maxLen = max(remGroup.count, addGroup.count)
                for k in 0..<maxLen {
                    pairs.append(SplitPair(
                        left: k < remGroup.count ? remGroup[k] : nil,
                        right: k < addGroup.count ? addGroup[k] : nil
                    ))
                }
            } else {
                pairs.append(SplitPair(left: nil, right: cur))
                i += 1
            }
        }
        return pairs
    }

    /// Computes foldable block end indices (`startRawIndex -> endRawIndex`) using brace matching,
    /// falling back to indentation blocks when the file has few braces (e.g. Python/YAML).
    private func computeFoldRegions(contents: [String]) -> [Int: Int] {
        var braceFolds: [Int: Int] = [:]
        var stack: [Int] = []
        var totalBraces = 0

        for (idx, raw) in contents.enumerated() {
            var inSingle = false
            var inDouble = false
            var inBacktick = false
            var escaped = false
            let chars = Array(raw)
            var i = 0
            while i < chars.count {
                let ch = chars[i]
                if escaped {
                    escaped = false
                    i += 1
                    continue
                }
                if ch == "\\" {
                    escaped = true
                    i += 1
                    continue
                }
                if !inSingle && !inDouble && !inBacktick && ch == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                    break
                }
                if ch == "'" && !inDouble && !inBacktick {
                    inSingle.toggle()
                } else if ch == "\"" && !inSingle && !inBacktick {
                    inDouble.toggle()
                } else if ch == "`" && !inSingle && !inDouble {
                    inBacktick.toggle()
                } else if !inSingle && !inDouble && !inBacktick {
                    if ch == "{" {
                        totalBraces += 1
                        stack.append(idx)
                    } else if ch == "}" {
                        if let start = stack.popLast(), idx - start >= 2 {
                            braceFolds[start] = idx
                        }
                    }
                }
                i += 1
            }
        }

        if totalBraces >= 2 || braceFolds.count >= 1 {
            return braceFolds
        }

        // Indentation-based fallback
        var indentFolds: [Int: Int] = [:]
        func indentOf(_ s: String) -> Int? {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            return s.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        }
        let n = contents.count
        for i in 0..<n {
            guard let baseIndent = indentOf(contents[i]) else { continue }
            var nextNonEmpty: Int?
            var k = i + 1
            while k < n {
                if indentOf(contents[k]) != nil {
                    nextNonEmpty = k
                    break
                }
                k += 1
            }
            guard let nextIdx = nextNonEmpty,
                  let nextIndent = indentOf(contents[nextIdx]),
                  nextIndent > baseIndent else { continue }
            var endIdx = nextIdx
            var m = nextIdx + 1
            while m < n {
                if let ind = indentOf(contents[m]) {
                    if ind <= baseIndent {
                        break
                    }
                    endIdx = m
                }
                m += 1
            }
            if endIdx - i >= 2 {
                indentFolds[i] = endIdx
            }
        }
        return indentFolds
    }

    private func buildDisplayRows(
        totalCount: Int,
        isChangedRow: (Int) -> Bool,
        displayLineNo: (Int) -> Int,
        foldRegions: [Int: Int]
    ) -> (items: [FullFileDisplayItem], unchangedRanges: [(id: String, start: Int, end: Int)], parentFoldStartByRow: [Int: Int]) {
        // Compute which rows are near a change (within 4 lines)
        var nearChange = Array(repeating: false, count: totalCount)
        if hideUnchanged {
            for i in 0..<totalCount where isChangedRow(i) {
                let lo = max(0, i - 4)
                let hi = min(totalCount - 1, i + 4)
                for j in lo...hi {
                    nearChange[j] = true
                }
            }
        }

        // Compute collapsible unchanged spans (>= 8 consecutive non-near-change context lines)
        var unchangedRanges: [(id: String, start: Int, end: Int)] = []
        var unchangedStartAt: [Int: (id: String, start: Int, end: Int)] = [:]
        if hideUnchanged {
            var i = 0
            while i < totalCount {
                if !nearChange[i] && !isChangedRow(i) {
                    var j = i
                    while j + 1 < totalCount && !nearChange[j + 1] && !isChangedRow(j + 1) {
                        j += 1
                    }
                    if j - i + 1 >= 8 {
                        let id = "unchanged-\(i)-\(j)"
                        let entry = (id: id, start: i, end: j)
                        unchangedRanges.append(entry)
                        if !expandedUnchangedIds.contains(id) {
                            unchangedStartAt[i] = entry
                        }
                    }
                    i = j + 1
                } else {
                    i += 1
                }
            }
        }

        // Map each hidden row inside a collapsed block to its outermost collapsed block start
        var parentFoldStartByRow: [Int: Int] = [:]
        for start in collapsedBlockStarts.sorted() {
            if let end = foldRegions[start], end > start {
                for r in (start + 1)...end {
                    if parentFoldStartByRow[r] == nil {
                        parentFoldStartByRow[r] = start
                    }
                }
            }
        }

        var items: [FullFileDisplayItem] = []
        var idx = 0
        while idx < totalCount {
            if let span = unchangedStartAt[idx] {
                items.append(.unchangedFold(
                    id: span.id,
                    startRawIndex: span.start,
                    endRawIndex: span.end,
                    startLineNo: displayLineNo(span.start),
                    endLineNo: displayLineNo(span.end),
                    lineCount: span.end - span.start + 1
                ))
                idx = span.end + 1
                continue
            }

            items.append(makeRowItem(rawIndex: idx))
            if collapsedBlockStarts.contains(idx), let end = foldRegions[idx], end > idx {
                idx = end + 1
            } else {
                idx += 1
            }
        }

        return (items, unchangedRanges, parentFoldStartByRow)
    }

    private func makeRowItem(rawIndex: Int) -> FullFileDisplayItem {
        if viewMode == .unified {
            let line = flatUnifiedLines[rawIndex]
            return .unifiedRow(rawIndex: rawIndex, line: line)
        } else {
            let pair = flatSplitPairs[rawIndex]
            return .splitRow(rawIndex: rawIndex, left: pair.left, right: pair.right)
        }
    }

    private var flatUnifiedLines: [DiffLine] {
        guard let diff = store.fullFileModalDiff else { return [] }
        return diff.hunks.flatMap(\.lines)
    }

    private var flatSplitPairs: [SplitPair] {
        guard let diff = store.fullFileModalDiff else { return [] }
        return diff.hunks.flatMap { buildSplitPairs(hunk: $0) }
    }

    var body: some View {
        let unified = flatUnifiedLines
        let splitPairs = flatSplitPairs
        let totalRawCount = viewMode == .unified ? unified.count : splitPairs.count

        let contentsForFold: [String] = viewMode == .unified
            ? unified.map { $0.content.hasSuffix("\r") ? String($0.content.dropLast()) : $0.content }
            : splitPairs.map {
                let raw = ($0.right ?? $0.left)?.content ?? ""
                return raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            }

        let foldRegions = computeFoldRegions(contents: contentsForFold)

        let isChangedRow: (Int) -> Bool = { i in
            if viewMode == .unified {
                return unified[i].kind != .context
            } else {
                let p = splitPairs[i]
                return p.left?.kind != .context || p.right?.kind != .context
            }
        }

        let displayLineNo: (Int) -> Int = { i in
            if viewMode == .unified {
                return unified[i].newLineNo ?? unified[i].oldLineNo ?? (i + 1)
            } else {
                let p = splitPairs[i]
                return p.right?.newLineNo ?? p.left?.oldLineNo ?? (i + 1)
            }
        }

        let changeAnchors: [Int] = {
            var anchors: [Int] = []
            var inRun = false
            for i in 0..<totalRawCount {
                if !isChangedRow(i) {
                    inRun = false
                } else if !inRun {
                    inRun = true
                    anchors.append(i)
                }
            }
            return anchors
        }()

        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searchMatchRows: [Int] = {
            guard !trimmedSearch.isEmpty else { return [] }
            var rows: [Int] = []
            for i in 0..<totalRawCount {
                if viewMode == .unified {
                    if unified[i].content.localizedCaseInsensitiveContains(trimmedSearch) {
                        rows.append(i)
                    }
                } else {
                    let p = splitPairs[i]
                    let hitLeft = p.left?.content.localizedCaseInsensitiveContains(trimmedSearch) ?? false
                    let hitRight = p.right?.content.localizedCaseInsensitiveContains(trimmedSearch) ?? false
                    if hitLeft || hitRight {
                        rows.append(i)
                    }
                }
            }
            return rows
        }()

        let activeSearchRawIndex: Int? = searchMatchRows.isEmpty
            ? nil
            : searchMatchRows[min(activeMatchIndex, searchMatchRows.count - 1)]

        let built = buildDisplayRows(
            totalCount: totalRawCount,
            isChangedRow: isChangedRow,
            displayLineNo: displayLineNo,
            foldRegions: foldRegions
        )

        let revealAndScroll = { (rawIdx: Int, proxy: ScrollViewProxy) in
            // Auto-expand any collapsed code block or unchanged region containing `rawIdx`
            for (start, end) in foldRegions where rawIdx > start && rawIdx <= end {
                collapsedBlockStarts.remove(start)
            }
            for span in built.unchangedRanges where rawIdx >= span.start && rawIdx <= span.end {
                expandedUnchangedIds.insert(span.id)
            }
            let targetRaw = max(0, rawIdx - 3)
            let scrollId = viewMode == .unified ? "u-\(targetRaw)" : "s-\(targetRaw)"
            let fallbackId = viewMode == .unified ? "u-\(rawIdx)" : "s-\(rawIdx)"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    proxy.scrollTo(scrollId, anchor: .top)
                }
                // Fallback if `targetRaw` was inside a still-folded unchanged banner
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                    proxy.scrollTo(fallbackId, anchor: .center)
                }
            }
        }

        let solidObsidian = appearance.theme.bgObsidian.color(alpha: 1.0)
        let solidPanel = appearance.theme.bgPanel.color(alpha: 1.0)
        let solidElevated = appearance.theme.bgElevated.color(alpha: 1.0)

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundColor(appearance.accentColor)
                Text(store.fullFileModalFilePath ?? store.fullFileModalDiff?.path ?? "File Diff")
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundColor(appearance.textPrimaryColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let oid = store.fullFileModalCommitOid {
                    BadgePill(text: String(oid.prefix(7)), color: appearance.secondaryAccentColor)
                } else if let diff = store.fullFileModalDiff {
                    BadgePill(text: diff.staged ? "Staged" : "Working Tree", color: appearance.secondaryAccentColor)
                }
                if let diff = store.fullFileModalDiff {
                    BadgePill(text: "+\(diff.additions)", color: Color(hex: "#34D399"))
                    BadgePill(text: "-\(diff.deletions)", color: Color(hex: "#F43F5E"))
                }
                BadgePill(text: "\(totalRawCount) lines", color: appearance.accentColor)
                Spacer()
                Button("Close") {
                    store.fullFileModalOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(solidPanel)
            .overlay(alignment: .bottom) {
                Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
            }

            if store.fullFileModalLoading {
                Spacer()
                ProgressView("Loading full file diff...")
                    .controlSize(.regular)
                Spacer()
            } else if let err = store.fullFileModalError {
                Spacer()
                Text(err)
                    .font(.system(size: 12.5))
                    .foregroundColor(Color(hex: "#FDA4AF"))
                    .padding()
                Spacer()
            } else if let diff = store.fullFileModalDiff {
                ScrollViewReader { proxy in
                    VStack(spacing: 0) {
                    fullFileToolbar(
                        solidElevated: solidElevated,
                        searchMatchRows: searchMatchRows,
                        changeAnchors: changeAnchors,
                        foldRegions: foldRegions,
                        totalRawCount: totalRawCount,
                        isChangedRow: isChangedRow,
                        onReveal: { revealAndScroll($0, proxy) }
                    )

                    if diff.isBinary {
                        Spacer()
                        Text("Binary file changed — preview not available as text.")
                            .font(.system(size: 12.5))
                            .foregroundColor(appearance.textMutedColor)
                        Spacer()
                    } else if diff.hunks.isEmpty {
                        Spacer()
                        Text("No textual content available for this file.")
                            .font(.system(size: 12.5))
                            .foregroundColor(appearance.textMutedColor)
                        Spacer()
                    } else {
                        if viewMode == .split {
                            HStack(spacing: 0) {
                                Text("ORIGINAL (BEFORE)")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundColor(appearance.textMutedColor)
                                    .padding(.horizontal, 12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
                                Text("MODIFIED (AFTER)")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundColor(appearance.textMutedColor)
                                    .padding(.horizontal, 12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(height: 24)
                            .background(appearance.panelColor.opacity(0.85))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
                            }
                        }

                        GeometryReader { geo in
                            let minContentWidth = max(320.0, geo.size.width - 14.0)
                            let splitColWidth = max(440.0, (geo.size.width - 15.0) / 2.0)
                            HStack(spacing: 0) {
                                ScrollView([.vertical, .horizontal]) {
                                    LazyVStack(alignment: .leading, spacing: 0) {
                                        ForEach(built.items) { item in
                                            fullFileRowView(
                                                item: item,
                                                minContentWidth: minContentWidth,
                                                splitColWidth: splitColWidth,
                                                totalRawCount: totalRawCount,
                                                foldRegions: foldRegions,
                                                activeSearchRawIndex: activeSearchRawIndex,
                                                isChangedRow: isChangedRow
                                            )
                                        }
                                    }
                                    .frame(minWidth: minContentWidth, alignment: .leading)
                                    .id("content-\(viewMode.rawValue)")
                                    .padding(.vertical, 6)
                                }
                                .background(solidObsidian)

                                // Right-edge code-editor overview ruler (ticks for edits & search hits)
                                overviewRuler(
                                    totalCount: totalRawCount,
                                    isChangedRow: isChangedRow,
                                    rowKind: { i in
                                        if viewMode == .unified { return unified[i].kind }
                                        let p = splitPairs[i]
                                        if p.right?.kind == .added { return .added }
                                        if p.left?.kind == .removed { return .removed }
                                        return .context
                                    },
                                    searchMatchSet: Set(searchMatchRows),
                                    onJump: { rawIdx in
                                        revealAndScroll(rawIdx, proxy)
                                    }
                                )
                                .help("Overview ruler — click or drag to jump to edits or search matches")
                            }
                        }
                        .onAppear {
                            if !didAutoScroll, let firstAnchor = changeAnchors.first {
                                didAutoScroll = true
                                currentChangeIdx = 0
                                revealAndScroll(firstAnchor, proxy)
                            }
                        }
                        .onChange(of: searchText) { _ in
                            activeMatchIndex = 0
                            if let firstMatch = searchMatchRows.first {
                                revealAndScroll(firstMatch, proxy)
                            }
                        }
                    }
                    }
                }
            }
        }
        .frame(minWidth: 980, idealWidth: 1140, minHeight: 650, idealHeight: 780)
        .background(solidObsidian)
        .preferredColorScheme(appearance.theme.isLight ? .light : .dark)
        .onAppear {
            viewMode = store.diffViewMode
        }
        .onChange(of: viewMode) { newMode in
            if store.diffViewMode != newMode {
                store.diffViewMode = newMode
            }
        }
        .onChange(of: store.fullFileModalFilePath) { _ in
            didAutoScroll = false
            currentChangeIdx = 0
            searchText = ""
            activeMatchIndex = 0
            collapsedBlockStarts.removeAll()
            expandedUnchangedIds.removeAll()
        }
        .onChange(of: store.fullFileModalCommitOid) { _ in
            didAutoScroll = false
            currentChangeIdx = 0
            searchText = ""
            activeMatchIndex = 0
            collapsedBlockStarts.removeAll()
            expandedUnchangedIds.removeAll()
        }
    }

    @ViewBuilder
    private func fullFileToolbar(
        solidElevated: Color,
        searchMatchRows: [Int],
        changeAnchors: [Int],
        foldRegions: [Int: Int],
        totalRawCount: Int,
        isChangedRow: @escaping (Int) -> Bool,
        onReveal: @escaping (Int) -> Void
    ) -> some View {
        let reveal = onReveal

        VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(appearance.textMutedColor)
                    TextField("Find in file (⌘F)...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(appearance.textPrimaryColor)
                        .focused($searchFieldFocused)
                        .onSubmit {
                            guard !searchMatchRows.isEmpty else { return }
                            let next = (activeMatchIndex + 1) % searchMatchRows.count
                            activeMatchIndex = next
                            reveal(searchMatchRows[next])
                        }
                    if !searchText.isEmpty {
                        Text(
                            searchMatchRows.isEmpty
                                ? "0"
                                : "\(min(activeMatchIndex + 1, searchMatchRows.count))/\(searchMatchRows.count)"
                        )
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(searchMatchRows.isEmpty ? Color(hex: "#F43F5E") : appearance.accentColor)

                        Button {
                            searchText = ""
                            activeMatchIndex = 0
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(appearance.textMutedColor)
                        }
                        .buttonStyle(.plain)
                        .help("Clear search filter")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(width: 240)
                .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(searchFieldFocused ? appearance.accentColor.opacity(0.75) : appearance.borderSubtleColor, lineWidth: 1)
                )

                if !searchMatchRows.isEmpty {
                    CosmosIconButton(
                        icon: "chevron.up",
                        appearance: appearance,
                        size: 24,
                        helpText: "Previous Match"
                    ) {
                        let next = (activeMatchIndex - 1 + searchMatchRows.count) % searchMatchRows.count
                        activeMatchIndex = next
                        reveal(searchMatchRows[next])
                    }
                    CosmosIconButton(
                        icon: "chevron.down",
                        appearance: appearance,
                        size: 24,
                        helpText: "Next Match"
                    ) {
                        let next = (activeMatchIndex + 1) % searchMatchRows.count
                        activeMatchIndex = next
                        reveal(searchMatchRows[next])
                    }
                }

                Rectangle().fill(appearance.borderSubtleColor).frame(width: 1, height: 18)

                if !changeAnchors.isEmpty {
                    let displayEdit = min(currentChangeIdx + 1, changeAnchors.count)
                    Text("\(displayEdit)/\(changeAnchors.count) edits")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(appearance.textSecondaryColor)

                    CosmosButton(title: "Prev", icon: "arrow.up", appearance: appearance, compact: true) {
                        let next = (currentChangeIdx - 1 + changeAnchors.count) % changeAnchors.count
                        currentChangeIdx = next
                        reveal(changeAnchors[next])
                    }
                    .help("Jump to previous edit")
                    CosmosButton(title: "Next", icon: "arrow.down", appearance: appearance, compact: true) {
                        let next = (currentChangeIdx + 1) % changeAnchors.count
                        currentChangeIdx = next
                        reveal(changeAnchors[next])
                    }
                    .help("Jump to next edit")
                }

                Spacer(minLength: 4)

                CosmosButton(
                    title: hideUnchanged ? "Show Full File" : "Hide Unchanged",
                    icon: hideUnchanged ? "eye" : "rectangle.compress.vertical",
                    appearance: appearance,
                    active: hideUnchanged,
                    compact: true
                ) {
                    hideUnchanged.toggle()
                    expandedUnchangedIds.removeAll()
                }
                .help("Collapse long unchanged sections around edits")

                if !foldRegions.isEmpty {
                    let allCollapsed = !collapsedBlockStarts.isEmpty
                    CosmosButton(
                        title: allCollapsed ? "Expand Blocks" : "Fold Blocks",
                        icon: allCollapsed ? "chevron.down.square" : "chevron.right.square",
                        appearance: appearance,
                        compact: true
                    ) {
                        if allCollapsed {
                            collapsedBlockStarts.removeAll()
                        } else {
                            let safeStarts = foldRegions.compactMap { start, end -> Int? in
                                let hasChange = ((start + 1)...end).contains { $0 < totalRawCount && isChangedRow($0) }
                                return hasChange ? nil : start
                            }
                            collapsedBlockStarts = Set(safeStarts.isEmpty ? Array(foldRegions.keys) : safeStarts)
                        }
                    }
                    .help("Fold unchanged code blocks (or expand all folded blocks)")
                }

                CosmosSegmentedPicker(
                    options: [(DiffViewMode.unified, "Unified"), (DiffViewMode.split, "Split")],
                    selection: $viewMode,
                    appearance: appearance
                )
                .help("Switch between Unified and Side-by-Side Split diff views")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(solidElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(appearance.borderSubtleColor).frame(height: 1)
        }
        .background(
            Button("") { searchFieldFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
        )
    }

    @ViewBuilder
    private func fullFileRowView(
        item: FullFileDisplayItem,
        minContentWidth: CGFloat,
        splitColWidth: CGFloat,
        totalRawCount: Int,
        foldRegions: [Int: Int],
        activeSearchRawIndex: Int?,
        isChangedRow: (Int) -> Bool
    ) -> some View {
        switch item {
        case .unchangedFold(let foldId, _, _, let startLine, let endLine, let count):
            unchangedFoldBar(
                foldId: foldId,
                startLine: startLine,
                endLine: endLine,
                count: count
            )
            .frame(minWidth: minContentWidth, maxWidth: .infinity, alignment: .leading)
            .id(foldId)

        case .unifiedRow(let rawIdx, let line):
            let foldEnd = foldRegions[rawIdx]
            let isFolded = collapsedBlockStarts.contains(rawIdx)
            let foldedHasChanges = isFolded && foldEnd.map { end in
                ((rawIdx + 1)...min(end, totalRawCount - 1)).contains { isChangedRow($0) }
            } ?? false
            fullUnifiedRow(
                rawIdx: rawIdx,
                line: line,
                foldEnd: foldEnd,
                isFolded: isFolded,
                foldedHasChanges: foldedHasChanges,
                isActiveMatch: activeSearchRawIndex == rawIdx
            )
            .frame(minWidth: minContentWidth, maxWidth: .infinity, alignment: .leading)
            .id("u-\(rawIdx)")

        case .splitRow(let rawIdx, let left, let right):
            let foldEnd = foldRegions[rawIdx]
            let isFolded = collapsedBlockStarts.contains(rawIdx)
            let foldedHasChanges = isFolded && foldEnd.map { end in
                ((rawIdx + 1)...min(end, totalRawCount - 1)).contains { isChangedRow($0) }
            } ?? false
            HStack(spacing: 0) {
                fullSplitCell(
                    rawIdx: rawIdx,
                    line: left,
                    isLeft: true,
                    colWidth: splitColWidth,
                    foldEnd: nil,
                    isFolded: false,
                    foldedHasChanges: false,
                    isActiveMatch: activeSearchRawIndex == rawIdx
                )
                Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
                fullSplitCell(
                    rawIdx: rawIdx,
                    line: right,
                    isLeft: false,
                    colWidth: splitColWidth,
                    foldEnd: foldEnd,
                    isFolded: isFolded,
                    foldedHasChanges: foldedHasChanges,
                    isActiveMatch: activeSearchRawIndex == rawIdx
                )
            }
            .frame(minWidth: minContentWidth, alignment: .leading)
            .id("s-\(rawIdx)")
        }
    }

    private func toggleFold(_ startIdx: Int) {
        if collapsedBlockStarts.contains(startIdx) {
            collapsedBlockStarts.remove(startIdx)
        } else {
            collapsedBlockStarts.insert(startIdx)
        }
    }

    private func unchangedFoldBar(foldId: String, startLine: Int, endLine: Int, count: Int) -> some View {
        Button {
            expandedUnchangedIds.insert(foldId)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.and.down.text.horizontal")
                    .font(.system(size: 10.5))
                    .foregroundColor(appearance.accentColor)
                Text("⋯ \(count) unchanged lines (lines \(startLine)–\(endLine))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(appearance.textSecondaryColor)
                Spacer()
                Text("Click to expand")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(appearance.accentColor)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(appearance.elevatedColor.opacity(0.65))
            .overlay(alignment: .top) { Rectangle().fill(appearance.borderSubtleColor).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(appearance.borderSubtleColor).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func fullUnifiedRow(
        rawIdx: Int,
        line: DiffLine,
        foldEnd: Int?,
        isFolded: Bool,
        foldedHasChanges: Bool,
        isActiveMatch: Bool
    ) -> some View {
        let clean = line.content.hasSuffix("\r") ? String(line.content.dropLast()) : line.content
        let attr = SyntaxHighlighter.attributedLine(
            clean,
            spans: line.spans,
            lineKind: line.kind,
            baseTextColor: appearance.textPrimaryColor,
            isLightTheme: appearance.theme.isLight,
            searchQuery: searchText
        )
        let stripeColor: Color = {
            switch line.kind {
            case .added: return Color(hex: "#34D399")
            case .removed: return Color(hex: "#F43F5E")
            case .context: return Color.clear
            }
        }()
        let bg: Color = {
            if isActiveMatch { return Color(hex: "#F59E0B", alpha: 0.16) }
            switch line.kind {
            case .added: return Color(hex: "#34D399", alpha: 0.13)
            case .removed: return Color(hex: "#F43F5E", alpha: 0.13)
            case .context: return Color.clear
            }
        }()
        return HStack(spacing: 6) {
            Rectangle()
                .fill(stripeColor)
                .frame(width: 3)

            // Fold chevron gutter
            Group {
                if foldEnd != nil {
                    Button {
                        toggleFold(rawIdx)
                    } label: {
                        Image(systemName: isFolded ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(isFolded ? appearance.accentColor : appearance.textMutedColor)
                            .frame(width: 14, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isFolded ? "Expand code block" : "Collapse code block")
                } else {
                    Color.clear.frame(width: 14, height: 16)
                }
            }

            Text(line.oldLineNo.map(String.init) ?? "")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(appearance.textMutedColor)
                .frame(width: 40, alignment: .trailing)
            Text(line.newLineNo.map(String.init) ?? "")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(appearance.textMutedColor)
                .frame(width: 40, alignment: .trailing)
            Text(line.kind == .added ? "+" : line.kind == .removed ? "-" : " ")
                .font(.system(size: store.settings.monoFontSize, weight: .bold, design: .monospaced))
                .foregroundColor(line.kind == .added ? Color(hex: "#34D399") : line.kind == .removed ? Color(hex: "#F43F5E") : appearance.textMutedColor)
                .frame(width: 14)

            Text(attr)
                .font(.system(size: store.settings.monoFontSize, design: .monospaced))
                .fixedSize(horizontal: true, vertical: false)
                .textSelection(.enabled)

            if isFolded, let foldEnd {
                Button {
                    toggleFold(rawIdx)
                } label: {
                    HStack(spacing: 4) {
                        Text("⋯ \(foldEnd - rawIdx) lines")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        if foldedHasChanges {
                            Circle()
                                .fill(Color(hex: "#34D399"))
                                .frame(width: 5, height: 5)
                        }
                    }
                    .foregroundColor(appearance.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(RoundedRectangle(cornerRadius: 4).fill(appearance.accentColor.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(appearance.accentColor.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 24)
        }
        .padding(.trailing, 10)
        .padding(.vertical, 1.5)
        .background(bg)
    }

    @ViewBuilder
    private func fullSplitCell(
        rawIdx: Int,
        line: DiffLine?,
        isLeft: Bool,
        colWidth: CGFloat,
        foldEnd: Int?,
        isFolded: Bool,
        foldedHasChanges: Bool,
        isActiveMatch: Bool
    ) -> some View {
        if let line {
            let clean = line.content.hasSuffix("\r") ? String(line.content.dropLast()) : line.content
            let attr = SyntaxHighlighter.attributedLine(
                clean,
                spans: line.spans,
                lineKind: line.kind,
                baseTextColor: appearance.textPrimaryColor,
                isLightTheme: appearance.theme.isLight,
                searchQuery: searchText
            )
            let stripeColor: Color = {
                switch line.kind {
                case .added: return Color(hex: "#34D399")
                case .removed: return Color(hex: "#F43F5E")
                case .context: return Color.clear
                }
            }()
            let bg: Color = {
                if isActiveMatch { return Color(hex: "#F59E0B", alpha: 0.16) }
                switch line.kind {
                case .added: return Color(hex: "#34D399", alpha: 0.13)
                case .removed: return Color(hex: "#F43F5E", alpha: 0.13)
                case .context: return Color.clear
                }
            }()
            HStack(spacing: 5) {
                Rectangle()
                    .fill(stripeColor)
                    .frame(width: 3)

                if !isLeft {
                    if foldEnd != nil {
                        Button {
                            toggleFold(rawIdx)
                        } label: {
                            Image(systemName: isFolded ? "chevron.right" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(isFolded ? appearance.accentColor : appearance.textMutedColor)
                                .frame(width: 14, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(width: 14, height: 16)
                    }
                }

                Text((isLeft ? line.oldLineNo : line.newLineNo).map(String.init) ?? "")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(appearance.textMutedColor)
                    .frame(width: 38, alignment: .trailing)

                Text(attr)
                    .font(.system(size: store.settings.monoFontSize, design: .monospaced))
                    .textSelection(.enabled)

                if !isLeft, isFolded, let foldEnd {
                    Button {
                        toggleFold(rawIdx)
                    } label: {
                        HStack(spacing: 4) {
                            Text("⋯ \(foldEnd - rawIdx) lines")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            if foldedHasChanges {
                                Circle().fill(Color(hex: "#34D399")).frame(width: 5, height: 5)
                                .help("Overview ruler — click or drag to jump to edits or search matches")
                            }
                        }
                        .foregroundColor(appearance.accentColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(appearance.accentColor.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)
            }
            .padding(.trailing, 8)
            .padding(.vertical, 1.5)
            .frame(width: colWidth, alignment: .leading)
            .background(bg)
        } else {
            Color.clear
                .frame(minHeight: 18)
                .frame(width: colWidth)
                .background(appearance.panelColor.opacity(0.32))
        }
    }

    private func overviewRuler(
        totalCount: Int,
        isChangedRow: @escaping (Int) -> Bool,
        rowKind: @escaping (Int) -> DiffLineKind,
        searchMatchSet: Set<Int>,
        onJump: @escaping (Int) -> Void
    ) -> some View {
        GeometryReader { geo in
            let h = max(1, geo.size.height)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(appearance.panelColor.opacity(0.75))

                Canvas { ctx, size in
                    guard totalCount > 0 else { return }
                    let denom = CGFloat(max(1, totalCount))
                    for i in 0..<totalCount {
                        let y = (CGFloat(i) / denom) * size.height
                        let tickH = max(2.0, size.height / denom)
                        if searchMatchSet.contains(i) {
                            ctx.fill(
                                Path(CGRect(x: 1, y: y, width: size.width - 2, height: max(2.5, tickH))),
                                with: .color(Color(hex: "#F59E0B"))
                            )
                        } else if isChangedRow(i) {
                            let c: Color = rowKind(i) == .added ? Color(hex: "#34D399") : Color(hex: "#F43F5E")
                            ctx.fill(
                                Path(CGRect(x: 2, y: y, width: size.width - 4, height: max(2.0, tickH))),
                                with: .color(c)
                            )
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        guard totalCount > 0 else { return }
                        let ratio = min(max(0, value.location.y / h), 1)
                        let idx = min(totalCount - 1, Int(ratio * CGFloat(totalCount)))
                        onJump(idx)
                    }
            )
        }
        .frame(width: 14)
        .overlay(alignment: .leading) {
            Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
        }
    }
}
