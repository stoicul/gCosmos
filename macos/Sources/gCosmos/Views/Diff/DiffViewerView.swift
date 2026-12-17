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
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(diff.hunks) { hunk in
                                hunkView(diff: diff, hunk: hunk)
                            }
                        }
                        .padding(10)
                    }
                    .background(appearance.obsidianColor)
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
    private func hunkView(diff: FileDiff, hunk: DiffHunk) -> some View {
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
            .background(appearance.elevatedColor)

            if mode == .unified {
                ForEach(Array(hunk.lines.enumerated()), id: \.offset) { idx, line in
                    let selectable = canStage && line.kind != .context
                    let checked = selected.contains(idx)
                    unifiedLineRow(line: line, selectable: selectable, checked: checked)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if selectable {
                                toggleLine(hunkIndex: hunk.index, lineIndex: idx)
                            }
                        }
                }
            } else {
                let pairs = buildSplitPairs(hunk: hunk)
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                    HStack(spacing: 0) {
                        splitCell(item: pair.left, isLeft: true, hunkIndex: hunk.index, selected: selected)
                        Rectangle().fill(appearance.borderSubtleColor).frame(width: 1)
                        splitCell(item: pair.right, isLeft: false, hunkIndex: hunk.index, selected: selected)
                    }
                }
            }
        }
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
                .textSelection(.enabled)
            Spacer(minLength: 20)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(lineBackground(kind: line.kind, selected: checked))
    }

    @ViewBuilder
    private func splitCell(item: (line: DiffLine, index: Int)?, isLeft: Bool, hunkIndex: Int, selected: Set<Int>) -> some View {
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
                    .textSelection(.enabled)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .frame(minWidth: 320, maxWidth: .infinity, alignment: .leading)
            .background(lineBackground(kind: item.line.kind, selected: checked))
            .contentShape(Rectangle())
            .onTapGesture {
                if selectable {
                    toggleLine(hunkIndex: hunkIndex, lineIndex: item.index)
                }
            }
        } else {
            Color.clear
                .frame(minWidth: 320, maxWidth: .infinity, minHeight: 18)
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
