import SwiftUI
import gCosmosCore

struct RebaseStudioView: View {
    @ObservedObject var store: ObservatoryStore
    let appearance: EffectiveAppearance

    @State private var ontoRef = "HEAD~5"
    @State private var items: [RebasePlanItem] = []
    @State private var absorbBase = "main"
    @State private var suggestions: [AbsorbSuggestion] = []

    var body: some View {
        let resultingCount = items.filter { $0.action == .pick || $0.action == .reword }.count

        HSplitView {
            // Visual Rebase Storyboard
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionHeaderLabel(title: "Visual Rebase Storyboard", appearance: appearance)
                    Spacer()
                    BadgePill(text: "\(items.count) → \(resultingCount) commits", color: appearance.secondaryAccentColor)
                }

                CosmosCard(appearance: appearance) {
                    HStack(spacing: 8) {
                        Text("Onto Base:")
                            .font(.system(size: 11.5))
                            .foregroundColor(appearance.textMutedColor)
                        CosmosTextField(placeholder: "HEAD~5 or main", text: $ontoRef, appearance: appearance, monospaced: true)
                        CosmosButton(title: "Load Stack", icon: "arrow.clockwise", appearance: appearance, compact: true, disabled: store.loading) {
                            loadPlan()
                        }
                        CosmosButton(title: "Run Rebase", icon: "play.fill", appearance: appearance, primary: true, compact: true, disabled: store.loading || items.isEmpty) {
                            let target = ontoRef.trimmingCharacters(in: .whitespacesAndNewlines)
                            let plan = items
                            Task {
                                await store.runMutation { repoURL in
                                    try GitProcessRunner.shared.executeVisualRebase(repoURL: repoURL, ontoRef: target, items: plan)
                                }
                            }
                        }
                    }
                }

                ScrollView {
                    if items.isEmpty {
                        Text("No commits in range \(ontoRef)..HEAD. Adjust Onto Base above.")
                            .font(.system(size: 12))
                            .foregroundColor(appearance.textMutedColor)
                            .padding(.top, 12)
                    } else {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(items.enumerated()), id: \.element.oid) { idx, item in
                                CosmosCard(appearance: appearance) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 8) {
                                            BadgePill(text: item.shortOid, color: appearance.accentColor)
                                            Text(item.summary)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(appearance.textPrimaryColor)
                                                .strikethrough(item.action == .drop)
                                                .lineLimit(1)
                                            Spacer()
                                            Button { moveItem(from: idx, to: idx - 1) } label: {
                                                Image(systemName: "arrow.up")
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(idx == 0)
                                            .help("Move commit up in rebase order")

                                            Button { moveItem(from: idx, to: idx + 1) } label: {
                                                Image(systemName: "arrow.down")
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(idx == items.count - 1)
                                            .help("Move commit down in rebase order")

                                            Picker("Action", selection: Binding(
                                                get: { items[idx].action },
                                                set: { newAction in
                                                    items[idx].action = newAction
                                                    if newAction == .reword && items[idx].newMessage == nil {
                                                        items[idx].newMessage = items[idx].summary
                                                    }
                                                }
                                            )) {
                                                ForEach(RebaseAction.allCases, id: \.self) { a in
                                                    Text(a.label).tag(a)
                                                }
                                            }
                                            .labelsHidden()
                                            .frame(width: 96)
                                        }

                                        if item.action == .reword || item.action == .squash {
                                            TextField("New commit message...", text: Binding(
                                                get: { items[idx].newMessage ?? items[idx].summary },
                                                set: { items[idx].newMessage = $0 }
                                            ))
                                            .textFieldStyle(.roundedBorder)
                                        }
                                    }
                                }
                                .opacity(item.action == .drop ? 0.55 : 1.0)
                            }
                        }
                    }
                }
            }
            .padding(10)
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            .background(appearance.panelColor)

            // Visual Smart Hunk Absorb
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionHeaderLabel(title: "Visual Smart Hunk Absorb", appearance: appearance)
                    Spacer()
                    Image(systemName: "sparkles")
                        .foregroundColor(Color(hex: "#A855F7"))
                        .help("Smart Hunk Absorb — trace unstaged edits back to ancestor commits")
                }

                CosmosCard(appearance: appearance) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Traces unstaged modified hunks via `git blame` back to ancestor commits in your stack and creates targeted `fixup!` commits in 1 click.")
                            .font(.system(size: 11.5))
                            .foregroundColor(appearance.textSecondaryColor)

                        HStack(spacing: 6) {
                            CosmosTextField(placeholder: "Base branch (e.g. main)", text: $absorbBase, appearance: appearance, monospaced: true)
                            CosmosButton(title: "Analyze Hunks", icon: "wand.and.stars", appearance: appearance, compact: true, disabled: store.loading) {
                                analyzeAbsorb()
                            }
                            CosmosButton(
                                title: "Apply (\(suggestions.count))",
                                appearance: appearance,
                                primary: true,
                                compact: true,
                                tintColor: Color(hex: "#A855F7"),
                                disabled: store.loading || suggestions.isEmpty
                            ) {
                                let sugs = suggestions
                                Task {
                                    let ok = await store.runMutation { repoURL in
                                        try GitProcessRunner.shared.applyAbsorbFixups(repoURL: repoURL, suggestions: sugs)
                                    }
                                    if ok { suggestions = [] }
                                }
                            }
                        }
                    }
                }

                ScrollView {
                    if suggestions.isEmpty {
                        Text("Click Analyze Hunks to trace dirty edits to their originating branch commits.")
                            .font(.system(size: 12))
                            .foregroundColor(appearance.textMutedColor)
                            .padding(.top, 12)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(suggestions) { s in
                                CosmosCard(appearance: appearance, borderColor: Color(hex: "#A855F7")) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(s.filePath)
                                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                                .foregroundColor(appearance.accentColor)
                                            Spacer()
                                            BadgePill(text: s.hunkHeader, color: appearance.textSecondaryColor)
                                        }
                                        Text("━━▶ Fixup target: [\(s.targetShortOid)] \(s.targetSummary)")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(Color(hex: "#D8B4FE"))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(10)
            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
            .background(appearance.obsidianColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { loadPlan() }
        .onChange(of: store.summary?.rootPath) { _ in loadPlan() }
    }

    private func moveItem(from: Int, to: Int) {
        guard to >= 0 && to < items.count && from != to else { return }
        let moved = items.remove(at: from)
        items.insert(moved, at: to)
    }

    private func loadPlan() {
        guard let root = store.summary?.rootPath else { return }
        let onto = ontoRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "HEAD~5" : ontoRef.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let (plan, ev) = try await Task.detached {
                    try GitProcessRunner.shared.listRebasePlan(repoURL: URL(fileURLWithPath: root), ontoRef: onto)
                }.value
                store.appendCommandEvent(ev)
                items = plan
            } catch {
                items = []
            }
        }
    }

    private func analyzeAbsorb() {
        guard let root = store.summary?.rootPath else { return }
        let base = absorbBase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "main" : absorbBase.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let (sugs, ev) = try await Task.detached {
                    try GitProcessRunner.shared.analyzeSmartAbsorb(repoURL: URL(fileURLWithPath: root), baseRef: base)
                }.value
                store.appendCommandEvent(ev)
                suggestions = sugs
            } catch {
                store.error = error.localizedDescription
            }
        }
    }
}
