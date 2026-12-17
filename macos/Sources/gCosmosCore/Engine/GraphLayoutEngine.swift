import Foundation

public enum GraphLayoutEngine {
    private struct ActiveLane {
        var expectedOid: String
        var colorIndex: Int
    }

    /// Computes deterministic subway-rail lane coordinates and parent edges
    /// for an ordered commit slice (newest-first topological/time order).
    public static func layoutCommits(_ commits: [CommitNode]) -> GraphLayout {
        guard !commits.isEmpty else {
            return GraphLayout(rows: [], maxLanes: 0)
        }

        var oidToRow: [String: Int] = [:]
        oidToRow.reserveCapacity(commits.count)
        for (idx, commit) in commits.enumerated() {
            oidToRow[commit.oid] = idx
        }

        var activeLanes: [ActiveLane?] = []
        var nextColor = 0
        var maxLanes = 1
        var rows: [GraphRow] = []
        rows.reserveCapacity(commits.count)

        func allocLane(oid: String, color: Int) -> Int {
            if let emptyIdx = activeLanes.firstIndex(where: { $0 == nil }) {
                activeLanes[emptyIdx] = ActiveLane(expectedOid: oid, colorIndex: color)
                return emptyIdx
            } else {
                activeLanes.append(ActiveLane(expectedOid: oid, colorIndex: color))
                return activeLanes.count - 1
            }
        }

        for commit in commits {
            var matchingLanes: [Int] = []
            for (idx, slot) in activeLanes.enumerated() {
                if let lane = slot, lane.expectedOid == commit.oid {
                    matchingLanes.append(idx)
                }
            }

            let commitLane: Int
            let commitColor: Int
            if let primaryLane = matchingLanes.first {
                commitColor = activeLanes[primaryLane]?.colorIndex ?? 0
                for dupLane in matchingLanes.dropFirst() {
                    activeLanes[dupLane] = nil
                }
                commitLane = primaryLane
            } else {
                let color = nextColor
                nextColor &+= 1
                let lane = allocLane(oid: commit.oid, color: color)
                commitLane = lane
                commitColor = color
            }

            var edges: [GraphEdge] = []

            if commit.parents.isEmpty {
                activeLanes[commitLane] = nil
            } else {
                let firstParent = commit.parents[0]
                var firstExisting: (Int, Int)?
                for (idx, slot) in activeLanes.enumerated() where idx != commitLane {
                    if let lane = slot, lane.expectedOid == firstParent {
                        firstExisting = (idx, lane.colorIndex)
                        break
                    }
                }

                let firstToLane: Int
                let firstEdgeColor: Int
                if let (targetLane, targetColor) = firstExisting {
                    activeLanes[commitLane] = nil
                    firstToLane = targetLane
                    firstEdgeColor = targetColor
                } else {
                    activeLanes[commitLane] = ActiveLane(expectedOid: firstParent, colorIndex: commitColor)
                    firstToLane = commitLane
                    firstEdgeColor = commitColor
                }

                if let toRow = oidToRow[firstParent] {
                    edges.append(GraphEdge(
                        fromLane: commitLane,
                        toLane: firstToLane,
                        toRow: toRow,
                        colorIndex: firstEdgeColor,
                        isMerge: false
                    ))
                }

                for parentOid in commit.parents.dropFirst() {
                    var existing: (Int, Int)?
                    for (idx, slot) in activeLanes.enumerated() {
                        if let lane = slot, lane.expectedOid == parentOid {
                            existing = (idx, lane.colorIndex)
                            break
                        }
                    }

                    let targetLane: Int
                    let edgeColor: Int
                    if let (idx, color) = existing {
                        targetLane = idx
                        edgeColor = color
                    } else {
                        let color = nextColor
                        nextColor &+= 1
                        let idx = allocLane(oid: parentOid, color: color)
                        targetLane = idx
                        edgeColor = color
                    }

                    if let toRow = oidToRow[parentOid] {
                        edges.append(GraphEdge(
                            fromLane: commitLane,
                            toLane: targetLane,
                            toRow: toRow,
                            colorIndex: edgeColor,
                            isMerge: true
                        ))
                    }
                }
            }

            while activeLanes.last == nil && !activeLanes.isEmpty {
                activeLanes.removeLast()
            }
            let currentWidth = max(activeLanes.count, commitLane + 1)
            if currentWidth > maxLanes {
                maxLanes = currentWidth
            }

            rows.append(GraphRow(
                commit: commit,
                lane: commitLane,
                colorIndex: commitColor,
                edges: edges
            ))
        }

        return GraphLayout(rows: rows, maxLanes: maxLanes)
    }

    /// Groups consecutive linear, unreferenced commits (>= 3 rows) on the same lane
    /// into collapsible Macro Orbit Feature Capsules while preserving forks, merges, and refs.
    public static func computeMacroCapsules(_ layout: GraphLayout) -> [MacroCapsule] {
        guard layout.rows.count >= 3 else { return [] }

        var incomingCounts = Array(repeating: 0, count: layout.rows.count)
        for row in layout.rows {
            for edge in row.edges where edge.toRow < incomingCounts.count {
                incomingCounts[edge.toRow] += 1
            }
        }

        func isCollapsible(_ idx: Int) -> Bool {
            let r = layout.rows[idx]
            return r.commit.parents.count == 1 && r.commit.refs.isEmpty && incomingCounts[idx] <= 1
        }

        var capsules: [MacroCapsule] = []
        var i = 0
        while i < layout.rows.count {
            guard isCollapsible(i) else {
                i += 1
                continue
            }

            let targetLane = layout.rows[i].lane
            var end = i
            while end + 1 < layout.rows.count
                && layout.rows[end + 1].lane == targetLane
                && isCollapsible(end + 1)
            {
                end += 1
            }

            let count = end - i + 1
            if count >= 3 {
                var seenAuthors = Set<String>()
                var authors: [String] = []
                for idx in i...end {
                    let author = layout.rows[idx].commit.authorName
                    if seenAuthors.insert(author).inserted {
                        authors.append(author)
                    }
                }
                capsules.append(MacroCapsule(
                    id: "capsule-\(i)-\(end)",
                    count: count,
                    headOid: layout.rows[i].commit.oid,
                    tailOid: layout.rows[end].commit.oid,
                    startRow: i,
                    endRow: end,
                    authors: authors,
                    summaryHint: layout.rows[i].commit.summary
                ))
            }

            i = end + 1
        }

        return capsules
    }
}
