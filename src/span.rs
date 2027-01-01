/// Source span with byte offsets and 1-based line/column positions.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Span {
    pub start: usize,
    pub end: usize,
    pub line: usize,
    pub col: usize,
}

impl Span {
    pub fn new(start: usize, end: usize, line: usize, col: usize) -> Self {
        Self { start, end, line, col }
    }

    pub fn merge(self, other: Span) -> Span {
        let (start, line, col) = if self.start <= other.start {
            (self.start, self.line, self.col)
        } else {
            (other.start, other.line, other.col)
        };
        let end = self.end.max(other.end);
        Span { start, end, line, col }
    }

    pub fn point(pos: usize, line: usize, col: usize) -> Self {
        Self { start: pos, end: pos, line, col }
    }
}
