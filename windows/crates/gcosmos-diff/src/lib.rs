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

    let old_chars: Vec<(usize, char)> = old_clean.char_indices().collect();
    let new_chars: Vec<(usize, char)> = new_clean.char_indices().collect();

    let mut prefix_chars = 0usize;
    while prefix_chars < old_chars.len()
        && prefix_chars < new_chars.len()
        && old_chars[prefix_chars].1 == new_chars[prefix_chars].1
    {
        prefix_chars += 1;
    }

    let mut suffix_chars = 0usize;
    while suffix_chars + prefix_chars < old_chars.len()
        && suffix_chars + prefix_chars < new_chars.len()
        && old_chars[old_chars.len() - 1 - suffix_chars].1
            == new_chars[new_chars.len() - 1 - suffix_chars].1
    {
        suffix_chars += 1;
    }

    let make_spans = |text: &str, chars: &[(usize, char)]| -> Vec<WordSpan> {
        let len = text.len();
        if len == 0 {
            return Vec::new();
        }
        let pref_byte = if prefix_chars < chars.len() {
            chars[prefix_chars].0
        } else {
            len
        };
        let suff_start_char = chars.len().saturating_sub(suffix_chars);
        let suff_byte = if suff_start_char < chars.len() {
            chars[suff_start_char].0
        } else {
            len
        };

        if pref_byte >= suff_byte {
            return vec![WordSpan {
                start: 0,
                end: len,
                emphasized: false,
            }];
        }

        let mut spans = Vec::new();
        if pref_byte > 0 {
            spans.push(WordSpan {
                start: 0,
                end: pref_byte,
                emphasized: false,
            });
        }
        spans.push(WordSpan {
            start: pref_byte,
            end: suff_byte,
            emphasized: true,
        });
        if suff_byte < len {
            spans.push(WordSpan {
                start: suff_byte,
                end: len,
                emphasized: false,
            });
        }
        spans
    };

    (
        make_spans(old_clean, &old_chars),
        make_spans(new_clean, &new_chars),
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
            });
            old_cursor += 1;
        } else if let Some(rest) = raw_line.strip_prefix(' ') {
            hunk.lines.push(DiffLine {
                kind: DiffLineKind::Context,
                old_line_no: Some(old_cursor),
                new_line_no: Some(new_cursor),
                content: rest.to_string(),
                spans: Vec::new(),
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
        });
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

fn patch_file_headers(file_diff: &FileDiff, hunk: &DiffHunk) -> (String, String) {
    let old_hdr = if hunk.old_start == 0 && hunk.old_lines == 0 {
        "--- /dev/null".to_string()
    } else {
        format!("--- a/{}", file_diff.old_path.as_deref().unwrap_or(&file_diff.path))
    };
    let new_hdr = if hunk.new_start == 0 && hunk.new_lines == 0 {
        "+++ /dev/null".to_string()
    } else {
        format!("+++ b/{}", file_diff.path)
    };
    (old_hdr, new_hdr)
}

pub fn build_hunk_patch(file_diff: &FileDiff, hunk_index: usize) -> Option<String> {
    let hunk = file_diff.hunks.get(hunk_index)?;
    let (old_hdr, new_hdr) = patch_file_headers(file_diff, hunk);
    let mut out = String::new();
    out.push_str(&old_hdr);
    out.push('\n');
    out.push_str(&new_hdr);
    out.push('\n');
    out.push_str(&format!(
        "@@ -{},{} +{},{} @@\n",
        hunk.old_start, hunk.old_lines, hunk.new_start, hunk.new_lines
    ));

    for line in &hunk.lines {
        let prefix = match line.kind {
            DiffLineKind::Context => ' ',
            DiffLineKind::Added => '+',
            DiffLineKind::Removed => '-',
        };
        out.push(prefix);
        out.push_str(&line.content);
        out.push('\n');
    }

    Some(out)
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

    let mut body_lines: Vec<(char, &str)> = Vec::new();
    let mut old_count = 0u32;
    let mut new_count = 0u32;
    let mut has_change = false;

    for (idx, line) in hunk.lines.iter().enumerate() {
        let is_selected = selected.contains(&idx);
        match line.kind {
            DiffLineKind::Context => {
                body_lines.push((' ', &line.content));
                old_count += 1;
                new_count += 1;
            }
            DiffLineKind::Added => {
                if is_selected {
                    body_lines.push(('+', &line.content));
                    new_count += 1;
                    has_change = true;
                } else if reverse {
                    // When reversing a staged patch, an unselected '+' already exists in index: keep as context.
                    body_lines.push((' ', &line.content));
                    old_count += 1;
                    new_count += 1;
                }
            }
            DiffLineKind::Removed => {
                if is_selected {
                    body_lines.push(('-', &line.content));
                    old_count += 1;
                    has_change = true;
                } else if !reverse {
                    // Unselected '-' still exists in index/base: keep as context.
                    body_lines.push((' ', &line.content));
                    old_count += 1;
                    new_count += 1;
                }
            }
        }
    }

    if !has_change {
        return None;
    }

    let (old_hdr, new_hdr) = patch_file_headers(file_diff, hunk);
    let mut out = String::new();
    out.push_str(&old_hdr);
    out.push('\n');
    out.push_str(&new_hdr);
    out.push('\n');
    out.push_str(&format!(
        "@@ -{},{} +{},{} @@\n",
        hunk.old_start, old_count, hunk.new_start, new_count
    ));
    for (prefix, content) in body_lines {
        out.push(prefix);
        out.push_str(content);
        out.push('\n');
    }

    Some(out)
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
        assert!(patch.contains("@@ -20,2 +21,2 @@"));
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
}
