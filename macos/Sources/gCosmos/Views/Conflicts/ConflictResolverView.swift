import SwiftUI
import gCosmosCore

struct ConflictResolverView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    enum BlockChoice: String, CaseIterable {
        case ours = "Keep Ours"
        case theirs = "Keep Theirs"
        case bothOT = "Ours → Theirs"
        case bothTO = "Theirs → Ours"
        case custom = "Custom Edit"
    }

    @State private var selectedFile: String?
    @State private var detail: ConflictFileDetail?
    @State private var choices: [String: BlockChoice] = [:]
    @State private var customTexts: [String: String] = [:]

    var body: some View {
        HSplitView {
            // Left Conflict Manifest
            VStack(alignment: .leading, spacing: 10) {
                CosmosCard(appearance: appearance) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            SectionHeaderLabel(title: "Operation State", appearance: appearance)
                            Spacer()
                            BadgePill(
                                text: store.activeOperation == .none ? "Clean" : "\(store.activeOperation.rawValue) in progress",
                                color: store.activeOperation == .none ? Color(hex: "#34D399") : appearance.accentColor
                            )
                        }

                        if store.activeOperation != .none {
                            HStack(spacing: 6) {
                                CosmosButton(
                                    title: "Continue \(store.activeOperation.rawValue)",
                                    icon: "play.fill",
                                    appearance: appearance,
                                    primary: true,
                                    compact: true,
                                    disabled: store.loading || !store.conflictedFiles.isEmpty
                                ) {
                                    Task {
                                        await store.runMutation { repoURL in
                                            try GitProcessRunner.shared.continueActiveOperation(repoURL: repoURL)
                                        }
                                    }
                                }

                                CosmosButton(title: "Abort", icon: "xmark.circle", appearance: appearance, compact: true, disabled: store.loading) {
                                    Task {
                                        await store.runMutation { repoURL in
                                            try GitProcessRunner.shared.abortActiveOperation(repoURL: repoURL)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    SectionHeaderLabel(title: "Conflicted Files (\(store.conflictedFiles.count))", appearance: appearance)
                    if store.conflictedFiles.isEmpty {
                        Text(store.activeOperation == .none
                             ? "No merge or rebase conflicts detected."
                             : "All conflicts resolved! Click Continue above to finish.")
                            .font(.system(size: 11.5))
                            .foregroundColor(appearance.textMutedColor)
                            .padding(.top, 6)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(store.conflictedFiles, id: \.self) { fp in
                                    HStack(spacing: 6) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 11))
                                            .foregroundColor(Color(hex: "#F43F5E"))
                                        Text(fp)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .foregroundColor(appearance.textPrimaryColor)
                                            .lineLimit(1)
                                        Spacer()
                                        BadgePill(text: "U", color: Color(hex: "#F43F5E"))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(selectedFile == fp ? appearance.elevatedColor : Color.clear))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        selectedFile = fp
                                        loadDetail(for: fp)
                                    }
                                }
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(10)
            .frame(minWidth: 260, idealWidth: 310, maxWidth: 380, maxHeight: .infinity)
            .background(appearance.panelColor)

            // Right Block-Lego 3-Way Canvas
            ScrollView {
                if let detail {
                    VStack(alignment: .leading, spacing: 10) {
                        CosmosCard(appearance: appearance) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(detail.path)
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundColor(appearance.textPrimaryColor)
                                    HStack(spacing: 6) {
                                        if let ours = detail.oursBlame {
                                            BadgePill(text: "Ours (\(ours.shortOid)): \(ours.author) · \(ours.summary)", color: appearance.accentColor)
                                        }
                                        if let theirs = detail.theirsBlame {
                                            BadgePill(text: "Theirs (\(theirs.shortOid)): \(theirs.author) · \(theirs.summary)", color: appearance.secondaryAccentColor)
                                        }
                                    }
                                }
                                Spacer()
                                CosmosButton(title: "Save & Mark Resolved", icon: "checkmark", appearance: appearance, primary: true, disabled: store.loading) {
                                    let resolved = buildResolvedPreview(detail: detail)
                                    Task {
                                        await store.runMutation { repoURL in
                                            try GitProcessRunner.shared.saveResolvedConflict(repoURL: repoURL, filePath: detail.path, resolvedContent: resolved)
                                        }
                                    }
                                }
                            }
                        }

                        ForEach(detail.segments) { seg in
                            switch seg {
                            case .clean(_, let text):
                                Text(text)
                                    .font(.system(size: store.settings.monoFontSize, design: .monospaced))
                                    .foregroundColor(appearance.textSecondaryColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(appearance.panelColor.opacity(0.6)))
                                    .textSelection(.enabled)

                            case .conflict(let id, let startLine, let oursLabel, let theirsLabel, let oursLines, let baseLines, let theirsLines, let trivial):
                                let activeChoice = choices[id] ?? .ours
                                CosmosCard(appearance: appearance, borderColor: appearance.accentColor.opacity(0.6)) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text("Conflict Block @ line \(startLine)")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(appearance.textPrimaryColor)
                                            if trivial != nil {
                                                BadgePill(text: "Whitespace-only trivial conflict", color: Color(hex: "#34D399"))
                                            }
                                            Spacer()
                                            HStack(spacing: 4) {
                                                ForEach(BlockChoice.allCases, id: \.self) { mode in
                                                    CosmosButton(title: mode.rawValue, appearance: appearance, primary: activeChoice == mode, compact: true) {
                                                        choices[id] = mode
                                                    }
                                                }
                                            }
                                        }

                                        HStack(alignment: .top, spacing: 8) {
                                            conflictColumn(title: "Ours (\(oursLabel.isEmpty ? "HEAD" : oursLabel))", text: oursLines, tint: appearance.accentColor)
                                            if let baseLines {
                                                conflictColumn(title: "Base (Ancestor)", text: baseLines, tint: Color(hex: "#64748B"))
                                            }
                                            conflictColumn(title: "Theirs (\(theirsLabel.isEmpty ? "Incoming" : theirsLabel))", text: theirsLines, tint: appearance.secondaryAccentColor)
                                        }

                                        if activeChoice == .custom {
                                            TextEditor(text: Binding(
                                                get: { customTexts[id] ?? oursLines },
                                                set: { customTexts[id] = $0 }
                                            ))
                                            .font(.system(size: store.settings.monoFontSize, design: .monospaced))
                                            .foregroundColor(appearance.textPrimaryColor)
                                            .scrollContentBackground(.hidden)
                                            .frame(minHeight: 80)
                                            .padding(4)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(appearance.obsidianColor))
                                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(appearance.borderSubtleColor, lineWidth: 1))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                } else {
                    VStack {
                        Spacer(minLength: 160)
                        Text("Select a conflicted file from the left manifest to resolve conflicts with 3-way Lego blocks and blame context.")
                            .font(.system(size: 13))
                            .foregroundColor(appearance.textMutedColor)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(appearance.obsidianColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            syncSelectedFile()
        }
        .onChange(of: store.conflictedFiles) { _ in
            syncSelectedFile()
        }
    }

    private func conflictColumn(title: String, text: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(tint)
            ScrollView(.horizontal) {
                Text(text)
                    .font(.system(size: store.settings.monoFontSize, design: .monospaced))
                    .foregroundColor(appearance.textPrimaryColor)
                    .textSelection(.enabled)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(tint.opacity(0.3), lineWidth: 1))
    }

    private func syncSelectedFile() {
        if let cur = selectedFile, store.conflictedFiles.contains(cur) {
            loadDetail(for: cur)
        } else if let first = store.conflictedFiles.first {
            selectedFile = first
            loadDetail(for: first)
        } else {
            selectedFile = nil
            detail = nil
        }
    }

    private func loadDetail(for filePath: String) {
        guard let root = store.summary?.rootPath else { return }
        Task {
            do {
                let (d, ev) = try await Task.detached {
                    try GitProcessRunner.shared.readConflictFileDetail(repoURL: URL(fileURLWithPath: root), filePath: filePath)
                }.value
                store.appendCommandEvent(ev)
                detail = d
                var initChoices: [String: BlockChoice] = [:]
                var initCustom: [String: String] = [:]
                for seg in d.segments {
                    if case .conflict(let id, _, _, _, let ours, _, _, let trivial) = seg {
                        initChoices[id] = .ours
                        initCustom[id] = trivial ?? ours
                    }
                }
                choices = initChoices
                customTexts = initCustom
            } catch {
                store.error = error.localizedDescription
            }
        }
    }

    private func buildResolvedPreview(detail: ConflictFileDetail) -> String {
        detail.segments.map { seg in
            switch seg {
            case .clean(_, let text):
                return text
            case .conflict(let id, _, _, _, let ours, _, let theirs, _):
                switch choices[id] ?? .ours {
                case .ours: return ours
                case .theirs: return theirs
                case .bothOT: return "\(ours)\n\(theirs)"
                case .bothTO: return "\(theirs)\n\(ours)"
                case .custom: return customTexts[id] ?? ours
                }
            }
        }.joined(separator: "\n")
    }
}
