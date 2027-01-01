use crate::diag::{Diagnostic, FixEdit};

/// Applies non-overlapping machine-generated FixEdits from diagnostics cleanly.
pub fn apply_fixes(src: &str, diags: &[Diagnostic]) -> (String, usize) {
    let mut edits: Vec<&FixEdit> = diags.iter().filter_map(|d| d.fix.as_ref()).collect();
    // Sort by start offset descending so earlier offsets remain valid
    edits.sort_by(|a, b| b.start.cmp(&a.start).then_with(|| b.end.cmp(&a.end)));

    let mut result = src.to_string();
    let mut last_start = usize::MAX;
    let mut applied = 0usize;

    for e in edits {
        if e.end <= last_start && e.start <= e.end && e.end <= result.len() {
            result.replace_range(e.start..e.end, &e.replacement);
            last_start = e.start;
            applied += 1;
        }
    }

    (result, applied)
}

/// Canonical Axiom formatter: 2-space indent, no trailing whitespace, normalized newlines.
pub fn format_source(src: &str) -> String {
    let mut out = String::with_capacity(src.len());
    let mut indent = 0usize;

    for raw_line in src.lines() {
        let trimmed = raw_line.trim();
        if trimmed.is_empty() {
            out.push('\n');
            continue;
        }
        let leading_close = trimmed.starts_with('}');
        let cur_indent = if leading_close { indent.saturating_sub(1) } else { indent };
        for _ in 0..cur_indent {
            out.push_str("  ");
        }
        out.push_str(trimmed);
        out.push('\n');

        // Adjust brace depth outside string literals
        let mut in_str = false;
        let mut esc = false;
        for c in trimmed.chars() {
            if esc {
                esc = false;
                continue;
            }
            if c == '\\' && in_str {
                esc = true;
                continue;
            }
            if c == '"' {
                in_str = !in_str;
                continue;
            }
            if !in_str {
                if c == '{' { indent += 1; }
                else if c == '}' { indent = indent.saturating_sub(1); }
            }
        }
    }
    out
}
