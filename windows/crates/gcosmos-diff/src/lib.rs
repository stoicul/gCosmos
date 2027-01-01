pub mod conflicts;

use std::collections::HashSet;

use gcosmos_core::{DiffHunk, DiffLine, DiffLineKind, FileDiff, WordSpan};

fn parse_range_token(token: &str) -> Option<(u32, u32)> {
    let trimmed = token.trim_start_matches(['-', '+']);
    if let Some((start_s, len_s)) = trimmed.split_once(',') {
        Some((start_s.parse().ok()?, len_s.parse().ok()?))
    } else {
        Some((trimmed.parse().ok()?, 1))
    }
}

fn parse_hunk_header(line: &str) -> Option<(u32, u32, u32, u32)> {
    let rest = line.strip_prefix("@@ ")?;
    let end_idx = rest.find(" @@")?;
    let coords = &rest[..end_idx];
    let mut parts = coords.split_whitespace();
    let old_tok = parts.next()?;
    let new_tok = parts.next()?;
    let (old_start, old_lines) = parse_range_token(old_tok)?;
    let (new_start, new_lines) = parse_range_token(new_tok)?;
    Some((old_start, old_lines, new_start, new_lines))
}

/// Computes intra-line character emphasis spans for a 1-to-1 removed/added line pair
/// by finding the common prefix and suffix (splitting strictly on char boundaries).
pub fn compute_word_spans(old_line: &str, new_line: &str) -> (Vec<WordSpan>, Vec<WordSpan>) {
    let old_clean = old_line.trim_end_matches('\r');
    let new_clean = new_line.trim_end_matches('\r');

    let old_chars: Vec<char> = old_clean.chars().collect();
    let new_chars: Vec<char> = new_clean.chars().collect();

    let mut prefix_chars = 0usize;
    while prefix_chars < old_chars.len()
        && prefix_chars < new_chars.len()
        && old_chars[prefix_chars] == new_chars[prefix_chars]
    {
        prefix_chars += 1;
    }

    let mut suffix_chars = 0usize;
    while suffix_chars + prefix_chars < old_chars.len()
        && suffix_chars + prefix_chars < new_chars.len()
        && old_chars[old_chars.len() - 1 - suffix_chars]
            == new_chars[new_chars.len() - 1 - suffix_chars]
    {
        suffix_chars += 1;
    }

    let utf16_len = |chars: &[char]| chars.iter().map(|c| c.len_utf16()).sum::<usize>();
    let make_spans = |chars: &[char]| -> Vec<WordSpan> {
        let len = utf16_len(chars);
        if len == 0 {
            return Vec::new();
        }
        let changed_start = utf16_len(&chars[..prefix_chars]);
        let changed_end = len - utf16_len(&chars[chars.len() - suffix_chars..]);

        if changed_start >= changed_end {
            return vec![WordSpan {
                start: 0,
                end: len,
                emphasized: false,
            }];
        }

        let mut spans = Vec::new();
        if changed_start > 0 {
            spans.push(WordSpan {
                start: 0,
                end: changed_start,
                emphasized: false,
            });
        }
        spans.push(WordSpan {
            start: changed_start,
            end: changed_end,
            emphasized: true,
        });
        if changed_end < len {
            spans.push(WordSpan {
                start: changed_end,
                end: len,
                emphasized: false,
            });
        }
        spans
    };

    (
        make_spans(&old_chars),
        make_spans(&new_chars),
    )
}

fn annotate_intra_line_spans(lines: &mut [DiffLine]) {
    let mut i = 0;
    while i < lines.len() {
        if lines[i].kind != DiffLineKind::Removed {
            i += 1;
            continue;
        }
        let rem_start = i;
        while i < lines.len() && lines[i].kind == DiffLineKind::Removed {
            i += 1;
        }
        let rem_end = i;
        let add_start = i;
        while i < lines.len() && lines[i].kind == DiffLineKind::Added {
            i += 1;
        }
        let add_end = i;

        let pair_count = (rem_end - rem_start).min(add_end - add_start);
        for offset in 0..pair_count {
            let (old_spans, new_spans) = compute_word_spans(
                &lines[rem_start + offset].content,
                &lines[add_start + offset].content,
            );
            lines[rem_start + offset].spans = old_spans;
            lines[add_start + offset].spans = new_spans;
        }
    }
}

pub fn parse_unified_diff(path: &str, raw_diff: &str, staged: bool) -> FileDiff {
    let mut is_binary = false;
    let mut old_path: Option<String> = None;
    let mut additions = 0usize;
    let mut deletions = 0usize;
    let mut hunks: Vec<DiffHunk> = Vec::new();

    let mut current_hunk: Option<DiffHunk> = None;
    let mut old_cursor = 0u32;
    let mut new_cursor = 0u32;
    let mut in_hunk = false;

    for raw_line in raw_diff.split('\n') {
        // Strip only trailing '\n' (via split); keep '\r' in content for faithful CRLF patching.
        let line_no_cr = raw_line.trim_end_matches('\r');

        if !in_hunk {
            if line_no_cr.starts_with("Binary files ") || line_no_cr == "GIT binary patch" {
                is_binary = true;
            } else if let Some(rename_from) = line_no_cr.strip_prefix("rename from ") {
                old_path = Some(rename_from.to_string());
            }
        }

        if let Some((old_start, old_lines, new_start, new_lines)) = parse_hunk_header(line_no_cr) {
            if let Some(mut finished) = current_hunk.take() {
                annotate_intra_line_spans(&mut finished.lines);
                hunks.push(finished);
            }
            in_hunk = true;
            old_cursor = old_start;
            new_cursor = new_start;
            current_hunk = Some(DiffHunk {
                index: hunks.len(),
                header: line_no_cr.to_string(),
                old_start,
                old_lines,
                new_start,
                new_lines,
                lines: Vec::new(),
            });
            continue;
        }

        let Some(hunk) = current_hunk.as_mut() else {
            continue;
        };

        if raw_line.starts_with("\\ No newline at end of file") {
            if let Some(last) = hunk.lines.last_mut() {
                last.no_newline = true;
            }
            continue;
        }

        if let Some(rest) = raw_line.strip_prefix('+') {
            additions += 1;
            hunk.lines.push(DiffLine {
                kind: DiffLineKind::Added,
                old_line_no: None,
                new_line_no: Some(new_cursor),
                content: rest.to_string(),
                spans: Vec::new(),
                no_newline: false,
            });
            new_cursor += 1;
        } else if let Some(rest) = raw_line.strip_prefix('-') {
            deletions += 1;
            hunk.lines.push(DiffLine {
                kind: DiffLineKind::Removed,
                old_line_no: Some(old_cursor),
                new_line_no: None,
                content: rest.to_string(),
                spans: Vec::new(),
                no_newline: false,
            });
            old_cursor += 1;
        } else if let Some(rest) = raw_line.strip_prefix(' ') {
            hunk.lines.push(DiffLine {
                kind: DiffLineKind::Context,
                old_line_no: Some(old_cursor),
                new_line_no: Some(new_cursor),
                content: rest.to_string(),
                spans: Vec::new(),
                no_newline: false,
            });
            old_cursor += 1;
            new_cursor += 1;
        }
    }

    if let Some(mut finished) = current_hunk.take() {
        annotate_intra_line_spans(&mut finished.lines);
        hunks.push(finished);
    }

    FileDiff {
        path: path.to_string(),
        old_path,
        is_binary,
        staged,
        additions,
        deletions,
        hunks,
        raw_patch: raw_diff.to_string(),
    }
}

pub fn synthesize_untracked_file_diff(path: &str, bytes: &[u8]) -> FileDiff {
    let is_binary = bytes.iter().take(8192).any(|&b| b == 0);
    if is_binary {
        return FileDiff {
            path: path.to_string(),
            old_path: None,
            is_binary: true,
            staged: false,
            additions: 0,
            deletions: 0,
            hunks: Vec::new(),
            raw_patch: String::new(),
        };
    }

    let text = String::from_utf8_lossy(bytes);
    let mut lines = Vec::new();
    let raw_lines: Vec<&str> = if text.is_empty() {
        Vec::new()
    } else {
        let mut split: Vec<&str> = text.split('\n').collect();
        if text.ends_with('\n') && split.last() == Some(&"") {
            split.pop();
        }
        split
    };

    for (idx, line) in raw_lines.iter().enumerate() {
        lines.push(DiffLine {
            kind: DiffLineKind::Added,
            old_line_no: None,
            new_line_no: Some((idx + 1) as u32),
            content: (*line).to_string(),
            spans: Vec::new(),
            no_newline: false,
        });
    }

    if !text.is_empty() && !text.ends_with('\n') {
        if let Some(last) = lines.last_mut() {
            last.no_newline = true;
        }
    }

    let additions = lines.len();
    let hunks = if additions > 0 {
        vec![DiffHunk {
            index: 0,
            header: format!("@@ -0,0 +1,{additions} @@"),
            old_start: 0,
            old_lines: 0,
            new_start: 1,
            new_lines: additions as u32,
            lines,
        }]
    } else {
        Vec::new()
    };

    FileDiff {
        path: path.to_string(),
        old_path: None,
        is_binary: false,
        staged: false,
        additions,
        deletions: 0,
        hunks,
        raw_patch: String::new(),
    }
}

/// One body line of a patch under construction: prefix, text and "file ends here without newline".
type PatchLine<'a> = (char, &'a str, bool);

/// A "no newline at end of file" marker is only valid on the last line of its side. When a partial
/// selection moves such a line away from the end, give it the newline it now needs.
fn settle_final_newlines(lines: Vec<PatchLine<'_>>) -> Vec<PatchLine<'_>> {
    let last_old = lines.iter().rposition(|l| l.0 != '+');
    let last_new = lines.iter().rposition(|l| l.0 != '-');
    let mut out = Vec::with_capacity(lines.len());
    for (idx, (prefix, text, no_newline)) in lines.into_iter().enumerate() {
        let ends_old = no_newline && last_old == Some(idx);
        let ends_new = no_newline && last_new == Some(idx);
        match prefix {
            '-' => out.push(('-', text, ends_old)),
            '+' => out.push(('+', text, ends_new)),
            _ if ends_old == ends_new => out.push((' ', text, ends_old)),
            _ => {
                out.push(('-', text, ends_old));
                out.push(('+', text, ends_new));
            }
        }
    }
    out
}

fn render_patch(file_diff: &FileDiff, hunk: &DiffHunk, body: Vec<PatchLine<'_>>) -> String {
    let body = settle_final_newlines(body);
    let old_count = body.iter().filter(|l| l.0 != '+').count();
    let new_count = body.iter().filter(|l| l.0 != '-').count();

    // Whether the file itself appears or disappears is recorded in Git's extended header. An
    // existing but empty file also starts at line 0, so the hunk position alone cannot tell.
    let file_header = file_diff.raw_patch.split("\n@@ ").next().unwrap_or("");
    let mode_line = |key: &str| file_header.lines().find(|l| l.starts_with(key));
    let created = mode_line("new file mode ").filter(|_| old_count == 0);
    let deleted = mode_line("deleted file mode ").filter(|_| new_count == 0);

    let path = &file_diff.path;
    // Git ends names containing spaces with a tab so they cannot be mistaken for a timestamp.
    let name_end = if path.contains(' ') { "\t" } else { "" };

    let mut out = format!("diff --git a/{path} b/{path}\n");
    if let Some(mode) = created.or(deleted) {
        out.push_str(mode.trim_end());
        out.push('\n');
    }
    if created.is_some() {
        out.push_str("--- /dev/null\n");
    } else {
        out.push_str(&format!("--- a/{path}{name_end}\n"));
    }
    if deleted.is_some() {
        out.push_str("+++ /dev/null\n");
    } else {
        out.push_str(&format!("+++ b/{path}{name_end}\n"));
    }
    // Lines are counted from 1 as soon as a side has content.
    let old_start = if old_count > 0 { hunk.old_start.max(1) } else { hunk.old_start };
    let new_start = if new_count > 0 { hunk.new_start.max(1) } else { hunk.new_start };
    out.push_str(&format!(
        "@@ -{old_start},{old_count} +{new_start},{new_count} @@\n"
    ));
    for (prefix, content, no_newline) in body {
        out.push(prefix);
        out.push_str(content);
        out.push('\n');
        if no_newline {
            out.push_str("\\ No newline at end of file\n");
        }
    }
    out
}

pub fn build_hunk_patch(file_diff: &FileDiff, hunk_index: usize) -> Option<String> {
    let hunk = file_diff.hunks.get(hunk_index)?;
    let body = hunk
        .lines
        .iter()
        .map(|line| {
            let prefix = match line.kind {
                DiffLineKind::Context => ' ',
                DiffLineKind::Added => '+',
                DiffLineKind::Removed => '-',
            };
            (prefix, line.content.as_str(), line.no_newline)
        })
        .collect();
    Some(render_patch(file_diff, hunk, body))
}

/// Builds a valid unified patch containing ONLY the selected `+` / `-` line indices within `hunk_index`.
///
/// - `reverse == false`: staging from working tree into index (apply forward).
/// - `reverse == true`: unstaging from index via `git apply --cached --reverse`.
pub fn build_line_selection_patch(
    file_diff: &FileDiff,
    hunk_index: usize,
    selected_indices: &[usize],
    reverse: bool,
) -> Option<String> {
    let hunk = file_diff.hunks.get(hunk_index)?;
    let selected: HashSet<usize> = selected_indices.iter().copied().collect();
    if selected.is_empty() {
        return None;
    }

    let mut body: Vec<PatchLine<'_>> = Vec::new();
    let mut has_change = false;

    for (idx, line) in hunk.lines.iter().enumerate() {
        let is_selected = selected.contains(&idx);
        let prefix = match line.kind {
            DiffLineKind::Context => ' ',
            DiffLineKind::Added if is_selected => '+',
            DiffLineKind::Removed if is_selected => '-',
            // When reversing a staged patch, an unselected '+' already exists in the index.
            DiffLineKind::Added if reverse => ' ',
            // When staging, an unselected '-' still exists in the index.
            DiffLineKind::Removed if !reverse => ' ',
            _ => continue,
        };
        has_change |= prefix != ' ';
        body.push((prefix, &line.content, line.no_newline));
    }

    has_change.then(|| render_patch(file_diff, hunk, body))
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE_DIFF: &str = "\
diff --git a/src/lib.rs b/src/lib.rs
index 1111111..2222222 100644
--- a/src/lib.rs
+++ b/src/lib.rs
@@ -1,4 +1,5 @@
 fn greet() {
-    println!(\"hello\");
+    println!(\"hello cosmos\");
+    println!(\"extra\");
 }
@@ -20,2 +21,2 @@
-let a = 1;
+let a = 2;";

    #[test]
    fn parses_multi_hunk_diff_with_line_numbers_and_counts() {
        let diff = parse_unified_diff("src/lib.rs", SAMPLE_DIFF, false);
        assert!(!diff.is_binary);
        assert_eq!(diff.additions, 3);
        assert_eq!(diff.deletions, 2);
        assert_eq!(diff.hunks.len(), 2);

        assert_eq!(diff.hunks[0].lines.len(), 5);
        assert_eq!(diff.hunks[0].lines[0].old_line_no, Some(1));
        assert_eq!(diff.hunks[0].lines[1].old_line_no, Some(2));
        assert_eq!(diff.hunks[0].lines[2].new_line_no, Some(2));
        assert_eq!(diff.hunks[0].lines[3].new_line_no, Some(3));
    }

    #[test]
    fn computes_intra_line_word_spans_for_modified_pairs() {
        let diff = parse_unified_diff("src/lib.rs", SAMPLE_DIFF, false);
        let removed = &diff.hunks[1].lines[0];
        let added = &diff.hunks[1].lines[1];
        assert!(removed.spans.iter().any(|s| s.emphasized && &removed.content[s.start..s.end] == "1"));
        assert!(added.spans.iter().any(|s| s.emphasized && &added.content[s.start..s.end] == "2"));
    }

    #[test]
    fn synthesizes_untracked_text_and_binary_diffs() {
        let text_diff = synthesize_untracked_file_diff("notes.txt", b"alpha\nbeta\n");
        assert!(!text_diff.is_binary);
        assert_eq!(text_diff.additions, 2);
        assert_eq!(text_diff.hunks[0].header, "@@ -0,0 +1,2 @@");

        let bin_diff = synthesize_untracked_file_diff("logo.png", &[0x89, 0x50, 0x4E, 0x47, 0x00]);
        assert!(bin_diff.is_binary);
        assert!(bin_diff.hunks.is_empty());
    }

    #[test]
    fn builds_single_hunk_patch() {
        let diff = parse_unified_diff("src/lib.rs", SAMPLE_DIFF, false);
        let patch = build_hunk_patch(&diff, 1).unwrap();
        // Counts come from the lines themselves, so the patch is valid even if the header was not.
        assert!(patch.contains("@@ -20,1 +21,1 @@"));
        assert!(patch.contains("-let a = 1;"));
        assert!(patch.contains("+let a = 2;"));
        assert!(!patch.contains("greet"));
    }

    #[test]
    fn builds_partial_line_selection_patches_forward_and_reverse() {
        let raw = "\
--- a/file.txt
+++ b/file.txt
@@ -1,3 +1,5 @@
 keep1
-old_line
+new_line
+extra_a
+extra_b
 keep2";
        let diff = parse_unified_diff("file.txt", raw, false);

        // Forward: select only index 3 (+extra_a); unselected -old_line becomes context ' '.
        let forward = build_line_selection_patch(&diff, 0, &[3], false).unwrap();
        assert!(forward.contains("@@ -1,3 +1,4 @@"));
        assert!(forward.contains(" old_line"));
        assert!(!forward.contains("new_line"));
        assert!(forward.contains("+extra_a"));
        assert!(!forward.contains("extra_b"));

        // Reverse: unstaging only index 3 (+extra_a); unselected +new_line and +extra_b stay as context ' '.
        let reverse = build_line_selection_patch(&diff, 0, &[3], true).unwrap();
        assert!(reverse.contains("@@ -1,4 +1,5 @@"));
        assert!(reverse.contains(" new_line"));
        assert!(reverse.contains("+extra_a"));
        assert!(reverse.contains(" extra_b"));
        assert!(!reverse.contains("old_line"));
    }

    #[test]
    fn word_spans_use_utf16_offsets() {
        let (old, new) = compute_word_spans("\u{1F680}\u{e9} a!", "\u{1F680}\u{e9} b!");
        let emphasized = old.iter().find(|s| s.emphasized).unwrap();
        // The rocket takes two UTF-16 units, the accented letter one, then a space.
        assert_eq!((emphasized.start, emphasized.end), (4, 5));
        assert_eq!(new.last().unwrap().end, 6);
    }
}
