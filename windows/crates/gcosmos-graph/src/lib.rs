use std::collections::{HashMap, HashSet};

use gcosmos_core::{CommitNode, GraphEdge, GraphLayout, GraphRow, MacroCapsule};

/// Computes deterministic subway-rail lane coordinates and parent edges
/// for an ordered commit slice (newest-first topological/time order).
pub fn layout_commits(commits: &[CommitNode]) -> GraphLayout {
    if commits.is_empty() {
        return GraphLayout {
            rows: Vec::new(),
            max_lanes: 0,
        };
    }

    let oid_to_row: HashMap<&str, usize> = commits
        .iter()
        .enumerate()
        .map(|(idx, c)| (c.oid.as_str(), idx))
        .collect();

    #[derive(Clone)]
    struct ActiveLane {
        expected_oid: String,
        color_index: usize,
    }

    let mut active_lanes: Vec<Option<ActiveLane>> = Vec::new();
    let mut next_color: usize = 0;
    let mut max_lanes: usize = 1;
    let mut rows = Vec::with_capacity(commits.len());

    let alloc_lane = |lanes: &mut Vec<Option<ActiveLane>>, oid: String, color: usize| -> usize {
        if let Some(empty_idx) = lanes.iter().position(|slot| slot.is_none()) {
            lanes[empty_idx] = Some(ActiveLane {
                expected_oid: oid,
                color_index: color,
            });
            empty_idx
        } else {
            lanes.push(Some(ActiveLane {
                expected_oid: oid,
                color_index: color,
            }));
            lanes.len() - 1
        }
    };

    for commit in commits.iter() {
        // Find all lanes currently expecting this commit.
        let matching_lanes: Vec<usize> = active_lanes
            .iter()
            .enumerate()
            .filter_map(|(lane_idx, slot)| {
                slot.as_ref()
                    .filter(|l| l.expected_oid == commit.oid)
                    .map(|_| lane_idx)
            })
            .collect();

        let (commit_lane, commit_color) = if let Some(&primary_lane) = matching_lanes.first() {
            let color = active_lanes[primary_lane]
                .as_ref()
                .map(|l| l.color_index)
                .unwrap_or(0);
            // Collapse any duplicate lanes converging onto this commit.
            for &dup_lane in matching_lanes.iter().skip(1) {
                active_lanes[dup_lane] = None;
            }
            (primary_lane, color)
        } else {
            let color = next_color;
            next_color = next_color.wrapping_add(1);
            let lane = alloc_lane(&mut active_lanes, commit.oid.clone(), color);
            (lane, color)
        };

        let mut edges = Vec::new();

        if commit.parents.is_empty() {
            active_lanes[commit_lane] = None;
        } else {
            // First parent continues straight down the same lane unless another lane already expects it.
            let first_parent = &commit.parents[0];
            let first_existing = active_lanes.iter().enumerate().find_map(|(idx, slot)| {
                (idx != commit_lane)
                    .then_some(slot.as_ref())
                    .flatten()
                    .filter(|l| &l.expected_oid == first_parent)
                    .map(|l| (idx, l.color_index))
            });

            let (first_to_lane, first_edge_color) = if let Some((target_lane, target_color)) = first_existing {
                active_lanes[commit_lane] = None;
                (target_lane, target_color)
            } else {
                active_lanes[commit_lane] = Some(ActiveLane {
                    expected_oid: first_parent.clone(),
                    color_index: commit_color,
                });
                (commit_lane, commit_color)
            };

            if let Some(&to_row) = oid_to_row.get(first_parent.as_str()) {
                edges.push(GraphEdge {
                    from_lane: commit_lane,
                    to_lane: first_to_lane,
                    to_row,
                    color_index: first_edge_color,
                    is_merge: false,
                });
            }

            // Secondary (merge) parents fork out into existing or new lanes.
            for parent_oid in commit.parents.iter().skip(1) {
                let existing = active_lanes.iter().enumerate().find_map(|(idx, slot)| {
                    slot.as_ref()
                        .filter(|l| &l.expected_oid == parent_oid)
                        .map(|l| (idx, l.color_index))
                });

                let (target_lane, edge_color) = if let Some((idx, color)) = existing {
                    (idx, color)
                } else {
                    let color = next_color;
                    next_color = next_color.wrapping_add(1);
                    let idx = alloc_lane(&mut active_lanes, parent_oid.clone(), color);
                    (idx, color)
                };

                if let Some(&to_row) = oid_to_row.get(parent_oid.as_str()) {
                    edges.push(GraphEdge {
                        from_lane: commit_lane,
                        to_lane: target_lane,
                        to_row,
                        color_index: edge_color,
                        is_merge: true,
                    });
                }
            }
        }

        // Trim trailing empty slots so max_lanes reflects true concurrent width.
        while active_lanes.last().is_some_and(|s| s.is_none()) {
            active_lanes.pop();
        }
        let current_width = active_lanes.len().max(commit_lane + 1);
        if current_width > max_lanes {
            max_lanes = current_width;
        }

        rows.push(GraphRow {
            commit: commit.clone(),
            lane: commit_lane,
            color_index: commit_color,
            edges,
        });
    }

    GraphLayout { rows, max_lanes }
}

/// Groups consecutive linear, unreferenced commits (>= 3 rows) on the same lane
/// into collapsible Macro Orbit Feature Capsules while preserving forks, merges, and refs.
pub fn compute_macro_capsules(layout: &GraphLayout) -> Vec<MacroCapsule> {
    if layout.rows.len() < 3 {
        return Vec::new();
    }

    let mut incoming_counts: Vec<usize> = vec![0; layout.rows.len()];
    for row in &layout.rows {
        for edge in &row.edges {
            if let Some(cnt) = incoming_counts.get_mut(edge.to_row) {
                *cnt += 1;
            }
        }
    }

    let mut capsules = Vec::new();
    let mut i = 0;

    while i < layout.rows.len() {
        let start_row = &layout.rows[i];
        let is_collapsible = |idx: usize| -> bool {
            let r = &layout.rows[idx];
            r.commit.parents.len() == 1
                && r.commit.refs.is_empty()
                && incoming_counts[idx] <= 1
        };

        if !is_collapsible(i) {
            i += 1;
            continue;
        }

        let target_lane = start_row.lane;
        let mut end = i;
        while end + 1 < layout.rows.len()
            && layout.rows[end + 1].lane == target_lane
            && is_collapsible(end + 1)
        {
            end += 1;
        }

        let count = end - i + 1;
        if count >= 3 {
            let mut seen_authors = HashSet::new();
            let mut authors = Vec::new();
            for idx in i..=end {
                let author = &layout.rows[idx].commit.author_name;
                if seen_authors.insert(author.clone()) {
                    authors.push(author.clone());
                }
            }
            let head_oid = layout.rows[i].commit.oid.clone();
            let tail_oid = layout.rows[end].commit.oid.clone();
            let summary_hint = layout.rows[i].commit.summary.clone();

            capsules.push(MacroCapsule {
                id: format!("capsule-{i}-{end}"),
                count,
                head_oid,
                tail_oid,
                start_row: i,
                end_row: end,
                authors,
                summary_hint,
            });
        }

        i = end + 1;
    }

    capsules
}

#[cfg(test)]
mod tests {
    use super::*;

    fn commit(oid: &str, parents: &[&str]) -> CommitNode {
        CommitNode {
            oid: oid.to_string(),
            short_oid: oid.chars().take(7).collect(),
            parents: parents.iter().map(|s| (*s).to_string()).collect(),
            author_name: "Tester".to_string(),
            author_email: "test@example.com".to_string(),
            timestamp_epoch: 1_700_000_000,
            summary: format!("Commit {oid}"),
            refs: Vec::new(),
        }
    }

    #[test]
    fn empty_commits_returns_empty_layout() {
        let layout = layout_commits(&[]);
        assert!(layout.rows.is_empty());
        assert_eq!(layout.max_lanes, 0);
    }

    #[test]
    fn linear_history_stays_on_lane_zero() {
        let commits = vec![
            commit("c3", &["c2"]),
            commit("c2", &["c1"]),
            commit("c1", &[]),
        ];
        let layout = layout_commits(&commits);
        assert_eq!(layout.max_lanes, 1);
        assert_eq!(layout.rows.len(), 3);
        assert!(layout.rows.iter().all(|r| r.lane == 0));
        assert_eq!(layout.rows[0].edges[0].to_row, 1);
        assert_eq!(layout.rows[1].edges[0].to_row, 2);
        assert!(layout.rows[2].edges.is_empty());
    }

    #[test]
    fn merge_commit_creates_two_lanes_and_merge_edge() {
        // c4 (merge c2 + c3) -> c3 (feature, parent c1) -> c2 (main, parent c1) -> c1 (root)
        let commits = vec![
            commit("c4", &["c2", "c3"]),
            commit("c3", &["c1"]),
            commit("c2", &["c1"]),
            commit("c1", &[]),
        ];
        let layout = layout_commits(&commits);
        assert_eq!(layout.max_lanes, 2);
        assert_eq!(layout.rows[0].lane, 0);
        assert_eq!(layout.rows[0].edges.len(), 2);
        assert!(!layout.rows[0].edges[0].is_merge);
        assert!(layout.rows[0].edges[1].is_merge);
        assert_eq!(layout.rows[0].edges[1].to_lane, 1);
        assert_eq!(layout.rows[1].lane, 1);
        assert_eq!(layout.rows[2].lane, 0);
    }

    #[test]
    fn macro_capsules_collapse_linear_runs_and_preserve_refs_and_merges() {
        let mut head = commit("c6", &["c5"]);
        head.refs = vec!["HEAD".to_string(), "main".to_string()];

        let commits = vec![
            head,
            commit("c5", &["c4"]),
            commit("c4", &["c3"]),
            commit("c3", &["c2"]),
            commit("c2", &["c1"]),
            commit("c1", &[]),
        ];
        let layout = layout_commits(&commits);
        let capsules = compute_macro_capsules(&layout);
        assert_eq!(capsules.len(), 1);
        assert_eq!(capsules[0].start_row, 1);
        assert_eq!(capsules[0].end_row, 4);
        assert_eq!(capsules[0].count, 4);
    }
}
