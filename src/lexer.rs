use crate::diag::Diagnostic;
use crate::span::Span;
use crate::token::{Token, TokenKind};

pub struct Lexer<'a> {
    src: &'a str,
    bytes: &'a [u8],
    pos: usize,
    line: usize,
    col: usize,
    file: String,
    pub diags: Vec<Diagnostic>,
}

impl<'a> Lexer<'a> {
    pub fn new(src: &'a str, file: impl Into<String>) -> Self {
        Self {
            src,
            bytes: src.as_bytes(),
            pos: 0,
            line: 1,
            col: 1,
            file: file.into(),
            diags: Vec::new(),
        }
    }

    pub fn tokenize(&mut self) -> Vec<Token> {
        let mut tokens = Vec::new();
        while !self.is_eof() {
            self.skip_ws_and_comments(&mut tokens);
            if self.is_eof() {
                break;
            }
            let start = self.pos;
            let line = self.line;
            let col = self.col;
            let ch = self.peek_char();

            let kind = match ch {
                '(' => { self.advance(); TokenKind::LParen }
                ')' => { self.advance(); TokenKind::RParen }
                '{' => { self.advance(); TokenKind::LBrace }
                '}' => { self.advance(); TokenKind::RBrace }
                '[' => { self.advance(); TokenKind::LBracket }
                ']' => { self.advance(); TokenKind::RBracket }
                ',' => { self.advance(); TokenKind::Comma }
                ';' => { self.advance(); TokenKind::Semi }
                '?' => { self.advance(); TokenKind::Question }
                '#' => { self.advance(); TokenKind::Hash }
                '@' => { self.advance(); TokenKind::At }
                '~' => { self.advance(); TokenKind::Tilde }
                '^' => { self.advance(); TokenKind::Caret }
                '+' => { self.advance(); TokenKind::Plus }
                '*' => { self.advance(); TokenKind::Star }
                '/' => { self.advance(); TokenKind::Slash }
                '%' => { self.advance(); TokenKind::Percent }
                ':' => {
                    self.advance();
                    if self.match_char(':') { TokenKind::ColonColon } else { TokenKind::Colon }
                }
                '.' => {
                    self.advance();
                    if self.match_char('.') { TokenKind::DotDot } else { TokenKind::Dot }
                }
                '-' => {
                    self.advance();
                    if self.match_char('>') { TokenKind::Arrow } else { TokenKind::Minus }
                }
                '=' => {
                    self.advance();
                    if self.match_char('=') {
                        TokenKind::EqEq
                    } else if self.match_char('>') {
                        TokenKind::FatArrow
                    } else {
                        TokenKind::Eq
                    }
                }
                '!' => {
                    self.advance();
                    if self.match_char('=') { TokenKind::BangEq } else { TokenKind::Bang }
                }
                '<' => {
                    self.advance();
                    if self.match_char('=') {
                        TokenKind::LtEq
                    } else if self.match_char('<') {
                        TokenKind::Shl
                    } else {
                        TokenKind::Lt
                    }
                }
                '>' => {
                    self.advance();
                    if self.match_char('=') {
                        TokenKind::GtEq
                    } else if self.match_char('>') {
                        TokenKind::Shr
                    } else {
                        TokenKind::Gt
                    }
                }
                '&' => {
                    self.advance();
                    if self.match_char('&') { TokenKind::AndAnd } else { TokenKind::Amp }
                }
                '|' => {
                    self.advance();
                    if self.match_char('|') { TokenKind::OrOr } else { TokenKind::Pipe }
                }
                '"' => self.lex_string(start, line, col),
                '\'' => self.lex_char(start, line, col),
                c if c.is_ascii_digit() => self.lex_number(),
                c if c.is_ascii_alphabetic() || c == '_' => self.lex_ident(),
                c if !c.is_ascii() => {
                    self.advance();
                    let span = Span::new(start, self.pos, line, col);
                    self.diags.push(Diagnostic::from_check(
                        "AX008",
                        self.file.clone(),
                        span,
                        format!("Non-ASCII character `{}` in source code", c),
                    ));
                    continue;
                }
                other => {
                    self.advance();
                    let span = Span::new(start, self.pos, line, col);
                    self.diags.push(Diagnostic::from_check(
                        "AX006",
                        self.file.clone(),
                        span,
                        format!("Unexpected character `{}`", other),
                    ));
                    continue;
                }
            };

            let span = Span::new(start, self.pos, line, col);
            tokens.push(Token { kind, span });
        }
        tokens.push(Token {
            kind: TokenKind::Eof,
            span: Span::point(self.pos, self.line, self.col),
        });
        tokens
    }

    fn skip_ws_and_comments(&mut self, tokens: &mut Vec<Token>) {
        while !self.is_eof() {
            let b = self.bytes[self.pos];
            if b == b' ' || b == b'\t' || b == b'\r' || b == b'\n' {
                self.advance();
            } else if b == b'/' && self.pos + 1 < self.bytes.len() && self.bytes[self.pos + 1] == b'/' {
                let start = self.pos;
                let line = self.line;
                let col = self.col;
                let is_doc = self.pos + 2 < self.bytes.len()
                    && self.bytes[self.pos + 2] == b'/'
                    && !(self.pos + 3 < self.bytes.len() && self.bytes[self.pos + 3] == b'/');
                while !self.is_eof() && self.bytes[self.pos] != b'\n' {
                    self.advance();
                }
                if is_doc {
                    let raw = &self.src[start + 3..self.pos];
                    tokens.push(Token {
                        kind: TokenKind::DocComment(raw.trim().to_string()),
                        span: Span::new(start, self.pos, line, col),
                    });
                }
            } else if b == b'/' && self.pos + 1 < self.bytes.len() && self.bytes[self.pos + 1] == b'*' {
                self.advance();
                self.advance();
                while !self.is_eof() {
                    if self.bytes[self.pos] == b'*'
                        && self.pos + 1 < self.bytes.len()
                        && self.bytes[self.pos + 1] == b'/'
                    {
                        self.advance();
                        self.advance();
                        break;
                    }
                    self.advance();
                }
            } else {
                break;
            }
        }
    }

    fn lex_string(&mut self, start: usize, line: usize, col: usize) -> TokenKind {
        self.advance(); // opening "
        let mut s = String::new();
        while !self.is_eof() {
            let c = self.peek_char();
            if c == '"' {
                self.advance();
                return TokenKind::Str(s);
            }
            if c == '\\' {
                self.advance();
                if self.is_eof() {
                    break;
                }
                match self.peek_char() {
                    'n' => { s.push('\n'); self.advance(); }
                    'r' => { s.push('\r'); self.advance(); }
                    't' => { s.push('\t'); self.advance(); }
                    '\\' => { s.push('\\'); self.advance(); }
                    '"' => { s.push('"'); self.advance(); }
                    '0' => { s.push('\0'); self.advance(); }
                    other => { s.push(other); self.advance(); }
                }
            } else {
                s.push(c);
                self.advance();
            }
        }
        self.diags.push(Diagnostic::from_check(
            "AX006",
            self.file.clone(),
            Span::new(start, self.pos, line, col),
            "Unterminated string literal",
        ));
        TokenKind::Str(s)
    }

    fn lex_char(&mut self, start: usize, line: usize, col: usize) -> TokenKind {
        self.advance(); // opening '
        let ch = if self.peek_char() == '\\' {
            self.advance();
            let c = self.peek_char();
            self.advance();
            match c {
                'n' => '\n',
                'r' => '\r',
                't' => '\t',
                '\\' => '\\',
                '\'' => '\'',
                '0' => '\0',
                o => o,
            }
        } else {
            let c = self.peek_char();
            self.advance();
            c
        };
        if !self.match_char('\'') {
            self.diags.push(Diagnostic::from_check(
                "AX006",
                self.file.clone(),
                Span::new(start, self.pos, line, col),
                "Unterminated char literal",
            ));
        }
        TokenKind::Char(ch)
    }

    fn lex_number(&mut self) -> TokenKind {
        let start = self.pos;
        let line = self.line;
        let col = self.col;
        // Handle 0x, 0b, 0o prefixes
        if self.bytes[self.pos] == b'0' && self.pos + 1 < self.bytes.len() {
            let next = self.bytes[self.pos + 1];
            if next == b'x' || next == b'X' {
                self.advance();
                self.advance();
                while !self.is_eof()
                    && (self.bytes[self.pos].is_ascii_hexdigit() || self.bytes[self.pos] == b'_')
                {
                    self.advance();
                }
                let raw = self.src[start..self.pos].to_string();
                let clean = raw[2..].replace('_', "");
                let val = i64::from_str_radix(&clean, 16).unwrap_or_else(|_| {
                    self.diags.push(Diagnostic::from_check(
                        "AX032",
                        self.file.clone(),
                        Span::new(start, self.pos, line, col),
                        format!("Integer literal `{}` overflows i64", raw),
                    ));
                    0
                });
                return TokenKind::Int(val, raw);
            } else if next == b'o' || next == b'O' {
                self.advance();
                self.advance();
                while !self.is_eof()
                    && ((b'0'..=b'7').contains(&self.bytes[self.pos]) || self.bytes[self.pos] == b'_')
                {
                    self.advance();
                }
                let raw = self.src[start..self.pos].to_string();
                let clean = raw[2..].replace('_', "");
                let val = i64::from_str_radix(&clean, 8).unwrap_or(0);
                return TokenKind::Int(val, raw);
            } else if next == b'b' || next == b'B' {
                self.advance();
                self.advance();
                while !self.is_eof()
                    && (self.bytes[self.pos] == b'0' || self.bytes[self.pos] == b'1' || self.bytes[self.pos] == b'_')
                {
                    self.advance();
                }
                let raw = self.src[start..self.pos].to_string();
                let clean = raw[2..].replace('_', "");
                let val = i64::from_str_radix(&clean, 2).unwrap_or(0);
                return TokenKind::Int(val, raw);
            }
        }

        while !self.is_eof() && (self.bytes[self.pos].is_ascii_digit() || self.bytes[self.pos] == b'_') {
            self.advance();
        }
        let is_float = !self.is_eof()
            && self.bytes[self.pos] == b'.'
            && self.pos + 1 < self.bytes.len()
            && self.bytes[self.pos + 1].is_ascii_digit();

        if is_float {
            self.advance(); // '.'
            while !self.is_eof() && (self.bytes[self.pos].is_ascii_digit() || self.bytes[self.pos] == b'_') {
                self.advance();
            }
            if !self.is_eof() && (self.bytes[self.pos] == b'e' || self.bytes[self.pos] == b'E') {
                self.advance();
                if !self.is_eof() && (self.bytes[self.pos] == b'+' || self.bytes[self.pos] == b'-') {
                    self.advance();
                }
                while !self.is_eof() && self.bytes[self.pos].is_ascii_digit() {
                    self.advance();
                }
            }
            let raw = self.src[start..self.pos].to_string();
            let clean = raw.replace('_', "");
            let val = clean.parse::<f64>().unwrap_or(0.0);
            TokenKind::Float(val, raw)
        } else {
            let raw = self.src[start..self.pos].to_string();
            let clean = raw.replace('_', "");
            let val = clean.parse::<i64>().unwrap_or_else(|_| {
                self.diags.push(Diagnostic::from_check(
                    "AX032",
                    self.file.clone(),
                    Span::new(start, self.pos, line, col),
                    format!("Integer literal `{}` overflows i64", raw),
                ));
                0
            });
            TokenKind::Int(val, raw)
        }
    }

    fn lex_ident(&mut self) -> TokenKind {
        let start = self.pos;
        while !self.is_eof()
            && (self.bytes[self.pos].is_ascii_alphanumeric() || self.bytes[self.pos] == b'_')
        {
            self.advance();
        }
        let s = &self.src[start..self.pos];
        match s {
            "_" => TokenKind::Underscore,
            "true" => TokenKind::Bool(true),
            "false" => TokenKind::Bool(false),
            "mod" => TokenKind::Mod,
            "use" => TokenKind::Use,
            "pub" => TokenKind::Pub,
            "fn" => TokenKind::Fn,
            "let" => TokenKind::Let,
            "mut" => TokenKind::Mut,
            "const" => TokenKind::Const,
            "struct" => TokenKind::Struct,
            "enum" => TokenKind::Enum,
            "type" => TokenKind::Type,
            "return" => TokenKind::Return,
            "if" => TokenKind::If,
            "else" => TokenKind::Else,
            "while" => TokenKind::While,
            "for" => TokenKind::For,
            "in" => TokenKind::In,
            "break" => TokenKind::Break,
            "continue" => TokenKind::Continue,
            "match" => TokenKind::Match,
            "eff" => TokenKind::Eff,
            "cap" => TokenKind::Cap,
            "pre" => TokenKind::Pre,
            "post" => TokenKind::Post,
            "inv" => TokenKind::Inv,
            "budget" => TokenKind::Budget,
            "steps" => TokenKind::Steps,
            "alloc" => TokenKind::Alloc,
            "own" => TokenKind::Own,
            "ref" => TokenKind::Ref,
            "mutref" => TokenKind::MutRef,
            "arena" => TokenKind::Arena,
            "spawn" => TokenKind::Spawn,
            "async" => TokenKind::Async,
            "unsafe" => TokenKind::Unsafe,
            "assert" => TokenKind::Assert,
            "test" => TokenKind::Test,
            "extern" => TokenKind::Extern,
            "cast" => TokenKind::Cast,
            "as" => TokenKind::As,
            "static" => TokenKind::Static,
            _ => TokenKind::Ident(s.to_string()),
        }
    }

    fn is_eof(&self) -> bool {
        self.pos >= self.bytes.len()
    }

    fn peek_char(&self) -> char {
        self.src[self.pos..].chars().next().unwrap_or('\0')
    }

    fn match_char(&mut self, expected: char) -> bool {
        if !self.is_eof() && self.peek_char() == expected {
            self.advance();
            true
        } else {
            false
        }
    }

    fn advance(&mut self) {
        if self.is_eof() {
            return;
        }
        let c = self.peek_char();
        self.pos += c.len_utf8();
        if c == '\n' {
            self.line += 1;
            self.col = 1;
        } else {
            self.col += 1;
        }
    }
}
