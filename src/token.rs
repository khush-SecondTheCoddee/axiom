use crate::span::Span;

#[derive(Debug, Clone, PartialEq)]
pub enum TokenKind {
    // Literals
    Int(i64, String),
    Float(f64, String),
    Str(String),
    Char(char),
    Bool(bool),

    // Identifiers & Doc comments
    Ident(String),
    DocComment(String),

    // Keywords
    Mod,
    Use,
    Pub,
    Fn,
    Let,
    Mut,
    Const,
    Struct,
    Enum,
    Type,
    Return,
    If,
    Else,
    While,
    For,
    In,
    Break,
    Continue,
    Match,
    Eff,
    Cap,
    Pre,
    Post,
    Inv,
    Budget,
    Steps,
    Alloc,
    Own,
    Ref,
    MutRef,
    Arena,
    Spawn,
    Async,
    Unsafe,
    Assert,
    Test,
    Extern,
    Cast,
    As,
    Static,

    // Punctuation
    LParen,
    RParen,
    LBrace,
    RBrace,
    LBracket,
    RBracket,
    Comma,
    Colon,
    ColonColon,
    Semi,
    Dot,
    DotDot,
    Arrow,    // ->
    FatArrow, // =>
    Question, // ?
    Hash,     // #
    At,       // @
    Underscore,

    // Operators
    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Eq,
    EqEq,
    BangEq,
    Lt,
    LtEq,
    Gt,
    GtEq,
    AndAnd,
    OrOr,
    Bang,
    Amp,
    Pipe,
    Caret,
    Tilde,
    Shl,
    Shr,

    Eof,
}

#[derive(Debug, Clone)]
pub struct Token {
    pub kind: TokenKind,
    pub span: Span,
}
