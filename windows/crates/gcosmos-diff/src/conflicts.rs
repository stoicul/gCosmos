use gcosmos_core::ConflictSegment;

fn normalize_ws_for_compare(s: &str) -> String {
    s.lines()
        .map(|l| l.split_whitespace().collect::<Vec<_>>().join(" "))
        .collect::<Vec<_>>()
        .join("\n")
        .trim()
        .to_string()
}

/// A lone `=======` is ordinary text (Markdown and RST headings), so only the unmistakable
/// markers count.
pub fn contains_conflict_markers(text: &str) -> bool {
    text.lines().any(|line| {
        ["<<<<<<<", ">>>>>>>", "|||||||"].iter().any(|marker| {
            line.strip_prefix(marker)
                .is_some_and(|rest| rest.trim_end_matches('\r').is_empty() || rest.starts_with(' '))
        })
    })
}

/// Parses standard 2-marker (`<<<<<<<` / `=======` / `>>>>>>>`) and diff3 3-marker
/// (`<<<<<<<` / `|||||||` / `=======` / `>>>>>>>`) conflict files into clean + conflict segments.
pub fn parse_conflict_segments(text: &str) -> Vec<ConflictSegment> {
    enum State {
        Clean,
        Ours {
            start_line: usize,
            ours_label: String,
            ours: Vec<String>,
        },
        Base {
            start_line: usize,
            ours_label: String,
            ours: Vec<String>,
            base: Vec<String>,
        },
        Theirs {
            start_line: usize,
            ours_label: String,
            ours: Vec<String>,
            base: Option<Vec<String>>,
            theirs: Vec<String>,
        },
    }

    let mut segments: Vec<ConflictSegment> = Vec::new();
    let mut clean_buf: Vec<String> = Vec::new();
    let mut state = State::Clean;
    let mut conflict_idx = 0usize;
    let mut open_conflict: Vec<String> = Vec::new();

    let flush_clean = |buf: &mut Vec<String>, segs: &mut Vec<ConflictSegment>| {
        if !buf.is_empty() {
            segs.push(ConflictSegment::Clean {
                text: buf.join("\n"),
            });
            buf.clear();
        }
    };

    for (line_idx, raw_line) in text.split('\n').enumerate() {
        let line = raw_line.trim_end_matches('\r');
        if !matches!(state, State::Clean) || line.starts_with("<<<<<<<") {
            open_conflict.push(line.to_string());
        }
        match &mut state {
            State::Clean => {
                if let Some(label) = line.strip_prefix("<<<<<<<") {
                    flush_clean(&mut clean_buf, &mut segments);
                    state = State::Ours {
                        start_line: line_idx + 1,
                        ours_label: label.trim().to_string(),
                        ours: Vec::new(),
                    };
                } else {
                    clean_buf.push(line.to_string());
                }
            }
            State::Ours {
                start_line,
                ours_label,
                ours,
            } => {
                if line.starts_with("|||||||") {
                    state = State::Base {
                        start_line: *start_line,
                        ours_label: std::mem::take(ours_label),
                        ours: std::mem::take(ours),
                        base: Vec::new(),
                    };
                } else if line == "=======" {
                    state = State::Theirs {
                        start_line: *start_line,
                        ours_label: std::mem::take(ours_label),
                        ours: std::mem::take(ours),
                        base: None,
                        theirs: Vec::new(),
                    };
                } else {
                    ours.push(line.to_string());
                }
            }
            State::Base {
                start_line,
                ours_label,
                ours,
                base,
            } => {
                if line == "=======" {
                    state = State::Theirs {
                        start_line: *start_line,
                        ours_label: std::mem::take(ours_label),
                        ours: std::mem::take(ours),
                        base: Some(std::mem::take(base)),
                        theirs: Vec::new(),
                    };
                } else {
                    base.push(line.to_string());
                }
            }
            State::Theirs {
                start_line,
                ours_label,
                ours,
                base,
                theirs,
            } => {
                if let Some(label) = line.strip_prefix(">>>>>>>") {
                    let ours_text = ours.join("\n");
                    let theirs_text = theirs.join("\n");
                    let base_text = base.as_ref().map(|b| b.join("\n"));

                    let trivial_suggestion =
                        if normalize_ws_for_compare(&ours_text) == normalize_ws_for_compare(&theirs_text) {
                            Some(ours_text.clone())
                        } else {
                            None
                        };

                    conflict_idx += 1;
                    open_conflict.clear();
                    segments.push(ConflictSegment::Conflict {
                        id: format!("conflict-{conflict_idx}"),
                        start_line: *start_line,
                        ours_label: std::mem::take(ours_label),
                        theirs_label: label.trim().to_string(),
                        ours_lines: ours_text,
                        base_lines: base_text,
                        theirs_lines: theirs_text,
                        trivial_suggestion,
                        ours_empty: ours.is_empty(),
                        theirs_empty: theirs.is_empty(),
                    });
                    state = State::Clean;
                } else {
                    theirs.push(line.to_string());
                }
            }
        }
    }

    // An unterminated conflict is kept as plain text so nothing disappears from the file.
    clean_buf.append(&mut open_conflict);
    flush_clean(&mut clean_buf, &mut segments);
    segments
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_standard_two_marker_conflict() {
        let input = "\
fn main() {
<<<<<<< HEAD
    let mode = \"ours\";
=======
    let mode = \"theirs\";
>>>>>>> feat/branch
}";
        let segs = parse_conflict_segments(input);
        assert_eq!(segs.len(), 3);
        assert!(matches!(&segs[0], ConflictSegment::Clean { text } if text == "fn main() {"));
        match &segs[1] {
            ConflictSegment::Conflict {
                ours_label,
                theirs_label,
                ours_lines,
                base_lines,
                theirs_lines,
                trivial_suggestion,
                ..
            } => {
                assert_eq!(ours_label, "HEAD");
                assert_eq!(theirs_label, "feat/branch");
                assert_eq!(ours_lines, "    let mode = \"ours\";");
                assert!(base_lines.is_none());
                assert_eq!(theirs_lines, "    let mode = \"theirs\";");
                assert!(trivial_suggestion.is_none());
            }
            other => panic!("expected conflict, got {other:?}"),
        }
        assert!(matches!(&segs[2], ConflictSegment::Clean { text } if text == "}"));
    }

    #[test]
    fn parses_diff3_and_detects_trivial_whitespace_conflict() {
        let input = "\
<<<<<<< HEAD
let x  =  1;
||||||| base
let x = 0;
=======
let x = 1;
>>>>>>> feat/ws";
        let segs = parse_conflict_segments(input);
        assert_eq!(segs.len(), 1);
        match &segs[0] {
            ConflictSegment::Conflict {
                base_lines,
                trivial_suggestion,
                ..
            } => {
                assert_eq!(base_lines.as_deref(), Some("let x = 0;"));
                assert_eq!(trivial_suggestion.as_deref(), Some("let x  =  1;"));
            }
            other => panic!("expected conflict, got {other:?}"),
        }
        assert!(contains_conflict_markers(input));
        assert!(!contains_conflict_markers("let x = 1;\n"));
    }

    #[test]
    fn keeps_unterminated_conflicts_and_accepts_heading_underlines() {
        let input = "a\n<<<<<<< HEAD\nb\n=======\nc";
        let kept: Vec<String> = parse_conflict_segments(input)
            .into_iter()
            .map(|seg| match seg {
                ConflictSegment::Clean { text } => text,
                other => panic!("expected clean text, got {other:?}"),
            })
            .collect();
        assert_eq!(kept.join("\n"), input);
        assert!(!contains_conflict_markers("Title\n=======\ntext\n"));
    }

    #[test]
    fn marks_sides_that_deleted_the_block() {
        let segs = parse_conflict_segments("<<<<<<< a\n=======\n\n>>>>>>> b");
        assert!(matches!(
            &segs[0],
            ConflictSegment::Conflict { ours_empty: true, theirs_empty: false, .. }
        ));
    }
}
