use crate::checks::{lookup_check, Severity};
use crate::json::{json_opt_str, json_str};
use crate::span::Span;

#[derive(Debug, Clone)]
pub struct FixEdit {
    pub start: usize,
    pub end: usize,
    pub replacement: String,
    pub description: String,
}

impl FixEdit {
    pub fn to_json(&self) -> String {
        format!(
            "{{\"start\":{},\"end\":{},\"replacement\":{},\"description\":{}}}",
            self.start,
            self.end,
            json_str(&self.replacement),
            json_str(&self.description)
        )
    }
}

#[derive(Debug, Clone)]
pub struct Diagnostic {
    pub code: &'static str,
    pub severity: Severity,
    pub message: String,
    pub span: Span,
    pub file: String,
    pub hint: Option<String>,
    pub fix: Option<FixEdit>,
}

impl Diagnostic {
    pub fn from_check(
        code: &'static str,
        file: impl Into<String>,
        span: Span,
        message: impl Into<String>,
    ) -> Self {
        let def = lookup_check(code);
        let severity = def.map(|d| d.severity).unwrap_or(Severity::Error);
        let hint = def.map(|d| d.fix_hint.to_string());
        Self {
            code,
            severity,
            message: message.into(),
            span,
            file: file.into(),
            hint,
            fix: None,
        }
    }

    pub fn with_hint(mut self, hint: impl Into<String>) -> Self {
        self.hint = Some(hint.into());
        self
    }

    pub fn with_fix(mut self, fix: FixEdit) -> Self {
        self.fix = Some(fix);
        self
    }

    pub fn to_json(&self) -> String {
        let fix_json = match &self.fix {
            Some(f) => f.to_json(),
            None => "null".to_string(),
        };
        format!(
            "{{\"code\":{},\"severity\":{},\"message\":{},\"file\":{},\"line\":{},\"col\":{},\"start\":{},\"end\":{},\"hint\":{},\"fix\":{}}}",
            json_str(self.code),
            json_str(self.severity.as_str()),
            json_str(&self.message),
            json_str(&self.file),
            self.span.line,
            self.span.col,
            self.span.start,
            self.span.end,
            json_opt_str(self.hint.as_deref()),
            fix_json
        )
    }

    pub fn format_human(&self, source: &str) -> String {
        let sev = match self.severity {
            Severity::Error => "error",
            Severity::Warning => "warning",
            Severity::Info => "info",
        };
        let mut out = format!(
            "{}[{}]: {}\n  --> {}:{}:{}\n",
            sev, self.code, self.message, self.file, self.span.line, self.span.col
        );
        if self.span.line > 0 {
            if let Some(line_text) = source.lines().nth(self.span.line - 1) {
                let gutter = format!("{}", self.span.line);
                let pad = " ".repeat(gutter.len());
                out.push_str(&format!("   {} |\n", pad));
                out.push_str(&format!("   {} | {}\n", gutter, line_text));
                let caret_pad = " ".repeat(self.span.col.saturating_sub(1));
                let len = self.span.end.saturating_sub(self.span.start).max(1).min(40);
                out.push_str(&format!("   {} | {}{}\n", pad, caret_pad, "^".repeat(len)));
            }
        }
        if let Some(h) = &self.hint {
            out.push_str(&format!("   = fix: {}\n", h));
        }
        out
    }
}
