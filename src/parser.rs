use crate::ast::*;
use crate::diag::{Diagnostic, FixEdit};
use crate::span::Span;
use crate::token::{Token, TokenKind};

pub struct Parser {
    tokens: Vec<Token>,
    pos: usize,
    file: String,
    pub diags: Vec<Diagnostic>,
}

impl Parser {
    pub fn new(tokens: Vec<Token>, file: impl Into<String>) -> Self {
        Self { tokens, pos: 0, file: file.into(), diags: Vec::new() }
    }

    pub fn parse_program(&mut self) -> Program {
        let mut mod_name = None;
        let mut imports = Vec::new();
        let mut items = Vec::new();

        while !self.is_eof() {
            // Skip stray doc comments before mod/use
            let mut doc_text = String::new();
            let mut has_doc = false;
            let mut attrs = Vec::new();

            loop {
                match self.peek_kind() {
                    TokenKind::DocComment(s) => {
                        has_doc = true;
                        if !doc_text.is_empty() {
                            doc_text.push('\n');
                        }
                        doc_text.push_str(&s.clone());
                        self.advance();
                    }
                    TokenKind::Hash => {
                        attrs.push(self.parse_attr());
                    }
                    _ => break,
                }
            }

            if self.is_eof() {
                break;
            }

            match self.peek_kind() {
                TokenKind::Mod => {
                    self.advance();
                    let name = self.expect_ident("module name");
                    self.expect_semi();
                    mod_name = Some(name);
                }
                TokenKind::Use => {
                    imports.push(self.parse_import());
                }
                TokenKind::Semi => {
                    let sp = self.advance().span;
                    self.diags.push(
                        Diagnostic::from_check("AX006", &self.file, sp, "Redundant top-level `;`")
                            .with_fix(FixEdit {
                                start: sp.start,
                                end: sp.end,
                                replacement: String::new(),
                                description: "Remove redundant semicolon".to_string(),
                            }),
                    );
                }
                TokenKind::Test => {
                    items.push(Item::Test(self.parse_test()));
                }
                TokenKind::Static => {
                    items.push(Item::Static(self.parse_static()));
                }
                TokenKind::Extern => {
                    items.push(Item::ExternFn(self.parse_extern_fn()));
                }
                TokenKind::Pub => {
                    self.advance();
                    match self.peek_kind() {
                        TokenKind::Async => {
                            self.advance();
                            items.push(Item::Fn(self.parse_fn(true, true, has_doc, doc_text, attrs)));
                        }
                        TokenKind::Fn => {
                            items.push(Item::Fn(self.parse_fn(true, false, has_doc, doc_text, attrs)));
                        }
                        TokenKind::Struct => items.push(Item::Struct(self.parse_struct(true))),
                        TokenKind::Enum => items.push(Item::Enum(self.parse_enum(true))),
                        TokenKind::Const => items.push(Item::Const(self.parse_const(true))),
                        TokenKind::Type => items.push(Item::TypeAlias(self.parse_type_alias(true))),
                        _ => {
                            let sp = self.peek().span;
                            self.diags.push(Diagnostic::from_check(
                                "AX006",
                                &self.file,
                                sp,
                                "Expected declaration after `pub`",
                            ));
                            self.advance();
                        }
                    }
                }
                TokenKind::Async => {
                    self.advance();
                    items.push(Item::Fn(self.parse_fn(false, true, has_doc, doc_text, attrs)));
                }
                TokenKind::Fn => {
                    items.push(Item::Fn(self.parse_fn(false, false, has_doc, doc_text, attrs)));
                }
                TokenKind::Struct => items.push(Item::Struct(self.parse_struct(false))),
                TokenKind::Enum => items.push(Item::Enum(self.parse_enum(false))),
                TokenKind::Const => items.push(Item::Const(self.parse_const(false))),
                TokenKind::Type => items.push(Item::TypeAlias(self.parse_type_alias(false))),
                _ => {
                    let sp = self.peek().span;
                    self.diags.push(Diagnostic::from_check(
                        "AX006",
                        &self.file,
                        sp,
                        format!("Unexpected token at top level: `{:?}`", self.peek_kind()),
                    ));
                    self.advance();
                }
            }
        }

        Program { mod_name, imports, items }
    }

    fn parse_attr(&mut self) -> String {
        self.advance(); // #
        let _ = self.match_kind(&TokenKind::LBracket);
        let name = self.expect_ident("attribute name");
        // Skip optional attribute payload until ]
        while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBracket) {
            self.advance();
        }
        let _ = self.match_kind(&TokenKind::RBracket);
        name
    }

    fn parse_import(&mut self) -> ImportDecl {
        let start = self.advance().span; // use
        let mut path = Vec::new();
        let mut wildcard = false;
        loop {
            if self.match_kind(&TokenKind::Star) {
                wildcard = true;
                break;
            }
            path.push(self.expect_ident("import path segment"));
            if self.match_kind(&TokenKind::Dot) || self.match_kind(&TokenKind::ColonColon) {
                continue;
            }
            break;
        }
        let end = self.peek().span;
        self.expect_semi();
        ImportDecl { path, wildcard, span: start.merge(end) }
    }

    fn parse_const(&mut self, is_pub: bool) -> ConstDecl {
        let start = self.advance().span; // const
        let name = self.expect_ident("constant name");
        self.expect(&TokenKind::Colon, "`:` in const declaration");
        let ty = self.parse_type();
        self.expect(&TokenKind::Eq, "`=` in const declaration");
        let value = self.parse_expr();
        let end = self.peek().span;
        self.expect_semi();
        ConstDecl { is_pub, name, ty, value, span: start.merge(end) }
    }

    fn parse_static(&mut self) -> StaticDecl {
        let start = self.advance().span; // static
        let is_mut = self.match_kind(&TokenKind::Mut);
        let name = self.expect_ident("static name");
        self.expect(&TokenKind::Colon, "`:` in static declaration");
        let ty = self.parse_type();
        self.expect(&TokenKind::Eq, "`=` in static declaration");
        let value = self.parse_expr();
        let end = self.peek().span;
        self.expect_semi();
        StaticDecl { is_mut, name, ty, value, span: start.merge(end) }
    }

    fn parse_struct(&mut self, is_pub: bool) -> StructDecl {
        let start = self.advance().span; // struct
        let name = self.expect_ident("struct name");
        self.expect(&TokenKind::LBrace, "`{` in struct declaration");
        let mut fields = Vec::new();
        while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBrace) {
            let fstart = self.peek().span;
            let fname = self.expect_ident("field name");
            self.expect(&TokenKind::Colon, "`:` in struct field");
            let ty = self.parse_type();
            let fend = self.peek().span;
            fields.push(FieldDef { name: fname, ty, span: fstart.merge(fend) });
            if !self.match_kind(&TokenKind::Comma) {
                let _ = self.match_kind(&TokenKind::Semi);
            }
        }
        let end = self.expect(&TokenKind::RBrace, "`}` closing struct");
        StructDecl { is_pub, name, fields, span: start.merge(end) }
    }

    fn parse_enum(&mut self, is_pub: bool) -> EnumDecl {
        let start = self.advance().span; // enum
        let name = self.expect_ident("enum name");
        self.expect(&TokenKind::LBrace, "`{` in enum declaration");
        let mut variants = Vec::new();
        while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBrace) {
            let vstart = self.peek().span;
            let vname = self.expect_ident("variant name");
            let payload = if self.match_kind(&TokenKind::LParen) {
                let t = self.parse_type();
                self.expect(&TokenKind::RParen, "`)` after enum payload type");
                Some(t)
            } else {
                None
            };
            let vend = self.peek().span;
            variants.push(VariantDef { name: vname, payload, span: vstart.merge(vend) });
            let _ = self.match_kind(&TokenKind::Comma);
        }
        let end = self.expect(&TokenKind::RBrace, "`}` closing enum");
        EnumDecl { is_pub, name, variants, span: start.merge(end) }
    }

    fn parse_type_alias(&mut self, is_pub: bool) -> TypeAliasDecl {
        let start = self.advance().span; // type
        let name = self.expect_ident("type alias name");
        self.expect(&TokenKind::Eq, "`=` in type alias");
        let target = self.parse_type();
        let end = self.peek().span;
        self.expect_semi();
        TypeAliasDecl { is_pub, name, target, span: start.merge(end) }
    }

    fn parse_extern_fn(&mut self) -> ExternFnDecl {
        let start = self.advance().span; // extern
        self.expect(&TokenKind::Fn, "`fn` after `extern`");
        let name = self.expect_ident("extern function name");
        let params = self.parse_params();
        let ret_ty = if self.match_kind(&TokenKind::Arrow) {
            self.parse_type()
        } else {
            TypeExpr::Unit
        };
        let effects = if self.match_kind(&TokenKind::Eff) {
            Some(self.parse_effects())
        } else {
            None
        };
        let end = self.peek().span;
        self.expect_semi();
        ExternFnDecl { name, params, ret_ty, effects, span: start.merge(end) }
    }

    fn parse_test(&mut self) -> TestDecl {
        let start = self.advance().span; // test
        let name = match self.peek_kind().clone() {
            TokenKind::Str(s) => { self.advance(); s }
            _ => self.expect_ident("test name"),
        };
        let body = self.parse_block();
        let end = body.span;
        TestDecl { name, body, span: start.merge(end) }
    }

    fn parse_fn(
        &mut self,
        is_pub: bool,
        is_async: bool,
        has_doc: bool,
        doc_text: String,
        attrs: Vec<String>,
    ) -> FnDecl {
        let start = self.expect(&TokenKind::Fn, "`fn`");
        let name = self.expect_ident("function name");
        let params = self.parse_params();
        let ret_ty = if self.match_kind(&TokenKind::Arrow) {
            self.parse_type()
        } else {
            TypeExpr::Unit
        };

        let mut effects = None;
        let mut pre = Vec::new();
        let mut post = Vec::new();
        let mut inv = Vec::new();
        let mut budget_steps = None;
        let mut budget_alloc = None;

        loop {
            match self.peek_kind() {
                TokenKind::Eff => {
                    self.advance();
                    effects = Some(self.parse_effects());
                }
                TokenKind::Pre => {
                    self.advance();
                    pre.push(self.parse_expr());
                }
                TokenKind::Post => {
                    self.advance();
                    post.push(self.parse_expr());
                }
                TokenKind::Inv => {
                    self.advance();
                    inv.push(self.parse_expr());
                }
                TokenKind::Budget => {
                    let bsp = self.advance().span;
                    if self.match_kind(&TokenKind::Steps) {
                        let (n, nsp) = self.expect_int();
                        budget_steps = Some((n, bsp.merge(nsp)));
                    } else if self.match_kind(&TokenKind::Alloc) {
                        let (n, nsp) = self.expect_int();
                        budget_alloc = Some((n, bsp.merge(nsp)));
                    } else {
                        self.diags.push(Diagnostic::from_check(
                            "AX006",
                            &self.file,
                            bsp,
                            "Expected `steps` or `alloc` after `budget`",
                        ));
                    }
                }
                _ => break,
            }
        }

        let body = self.parse_block();
        let end_line = body.span.line.max(start.line);
        let full_end_line = self.prev_span().line.max(end_line);
        FnDecl {
            attrs,
            has_doc,
            doc_text,
            is_pub,
            is_async,
            name,
            params,
            ret_ty,
            effects,
            pre,
            post,
            inv,
            budget_steps,
            budget_alloc,
            span: start,
            end_line: full_end_line,
            body,
        }
    }

    fn parse_params(&mut self) -> Vec<Param> {
        self.expect(&TokenKind::LParen, "`(` starting parameter list");
        let mut params = Vec::new();
        while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RParen) {
            let pstart = self.peek().span;
            let name = self.expect_ident("parameter name");
            self.expect(&TokenKind::Colon, "`:` after parameter name");
            let ownership = match self.peek_kind() {
                TokenKind::Own => { self.advance(); Ownership::Own }
                TokenKind::Ref => { self.advance(); Ownership::Ref }
                TokenKind::MutRef => { self.advance(); Ownership::MutRef }
                _ => Ownership::Default,
            };
            let ty = self.parse_type();
            let pend = self.prev_span();
            params.push(Param { name, ownership, ty, span: pstart.merge(pend) });
            if !self.match_kind(&TokenKind::Comma) {
                break;
            }
        }
        self.expect(&TokenKind::RParen, "`)` closing parameter list");
        params
    }

    fn parse_effects(&mut self) -> Vec<(String, Span)> {
        self.expect(&TokenKind::LBracket, "`[` starting effect list");
        let mut effs = Vec::new();
        while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBracket) {
            let sp = self.peek().span;
            let mut eff = match self.peek_kind().clone() {
                TokenKind::Alloc => { self.advance(); "alloc".to_string() }
                _ => self.expect_ident("effect name"),
            };
            while self.match_kind(&TokenKind::Dot) {
                eff.push('.');
                eff.push_str(&self.expect_ident("effect sub-name"));
            }
            effs.push((eff, sp.merge(self.prev_span())));
            if !self.match_kind(&TokenKind::Comma) {
                break;
            }
        }
        self.expect(&TokenKind::RBracket, "`]` closing effect list");
        effs
    }

    fn parse_type(&mut self) -> TypeExpr {
        match self.peek_kind().clone() {
            TokenKind::Cap => {
                self.advance();
                let cap_name = self.expect_ident("capability name");
                TypeExpr::Cap(cap_name)
            }
            TokenKind::Ref => {
                self.advance();
                TypeExpr::Ref(Box::new(self.parse_type()), false)
            }
            TokenKind::MutRef => {
                self.advance();
                TypeExpr::Ref(Box::new(self.parse_type()), true)
            }
            TokenKind::LParen => {
                self.advance();
                if self.match_kind(&TokenKind::RParen) {
                    TypeExpr::Unit
                } else {
                    let t = self.parse_type();
                    self.expect(&TokenKind::RParen, "`)` in type");
                    t
                }
            }
            TokenKind::LBracket => {
                self.advance();
                let elem = self.parse_type();
                let len = if self.match_kind(&TokenKind::Semi) {
                    let (n, _) = self.expect_int();
                    Some(n)
                } else {
                    None
                };
                self.expect(&TokenKind::RBracket, "`]` in array type");
                TypeExpr::Array(Box::new(elem), len)
            }
            TokenKind::Ident(name) => {
                self.advance();
                if name == "Unit" {
                    return TypeExpr::Unit;
                }
                if self.match_kind(&TokenKind::Lt) {
                    let mut args = Vec::new();
                    while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::Gt) {
                        args.push(self.parse_type());
                        if !self.match_kind(&TokenKind::Comma) {
                            break;
                        }
                    }
                    self.expect(&TokenKind::Gt, "`>` closing generic type");
                    TypeExpr::Generic(name, args)
                } else {
                    TypeExpr::Named(name)
                }
            }
            _ => {
                let sp = self.peek().span;
                self.diags.push(Diagnostic::from_check(
                    "AX006",
                    &self.file,
                    sp,
                    format!("Expected type, found `{:?}`", self.peek_kind()),
                ));
                self.advance();
                TypeExpr::Unknown
            }
        }
    }

    fn parse_block(&mut self) -> Block {
        let start = self.expect(&TokenKind::LBrace, "`{` starting block");
        let mut stmts = Vec::new();
        while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBrace) {
            stmts.push(self.parse_stmt());
        }
        let end = self.expect(&TokenKind::RBrace, "`}` closing block");
        Block { stmts, span: start.merge(end) }
    }

    fn parse_stmt(&mut self) -> Stmt {
        match self.peek_kind() {
            TokenKind::Semi => {
                let sp = self.advance().span;
                Stmt::EmptySemi(sp)
            }
            TokenKind::Let => {
                let start = self.advance().span;
                let is_mut = self.match_kind(&TokenKind::Mut);
                let name = match self.peek_kind() {
                    TokenKind::Underscore => { self.advance(); "_".to_string() }
                    _ => self.expect_ident("variable name"),
                };
                let ty = if self.match_kind(&TokenKind::Colon) {
                    Some(self.parse_type())
                } else {
                    None
                };
                let init = if self.match_kind(&TokenKind::Eq) {
                    Some(self.parse_expr())
                } else {
                    None
                };
                let end = self.peek().span;
                self.expect_semi();
                Stmt::Let { name, is_mut, ty, init, span: start.merge(end) }
            }
            TokenKind::Return => {
                let start = self.advance().span;
                let value = if matches!(self.peek_kind(), TokenKind::Semi) {
                    None
                } else {
                    Some(self.parse_expr())
                };
                let end = self.peek().span;
                self.expect_semi();
                Stmt::Return { value, span: start.merge(end) }
            }
            TokenKind::Break => {
                let start = self.advance().span;
                self.expect_semi();
                Stmt::Break { span: start }
            }
            TokenKind::Continue => {
                let start = self.advance().span;
                self.expect_semi();
                Stmt::Continue { span: start }
            }
            TokenKind::Assert => {
                let start = self.advance().span;
                let cond = self.parse_expr();
                let msg = if self.match_kind(&TokenKind::Comma) {
                    if let TokenKind::Str(s) = self.peek_kind().clone() {
                        self.advance();
                        Some(s)
                    } else {
                        None
                    }
                } else {
                    None
                };
                let end = self.peek().span;
                self.expect_semi();
                Stmt::Assert { cond, msg, span: start.merge(end) }
            }
            TokenKind::If => self.parse_if_stmt(),
            TokenKind::While => {
                let start = self.advance().span;
                let cond = self.parse_expr();
                let body = self.parse_block();
                let end = body.span;
                Stmt::While { cond, body, span: start.merge(end) }
            }
            TokenKind::For => {
                let start = self.advance().span;
                let var = self.expect_ident("loop variable");
                self.expect(&TokenKind::In, "`in` in for loop");
                let first = self.parse_expr();
                if self.match_kind(&TokenKind::DotDot) {
                    let second = self.parse_expr();
                    let body = self.parse_block();
                    let end = body.span;
                    Stmt::For { var, start: first, end: second, body, span: start.merge(end) }
                } else {
                    let body = self.parse_block();
                    let end = body.span;
                    Stmt::ForEach { var, iter: first, body, span: start.merge(end) }
                }
            }
            TokenKind::Arena => {
                let start = self.advance().span;
                let body = self.parse_block();
                let end = body.span;
                Stmt::Arena { body, span: start.merge(end) }
            }
            TokenKind::Unsafe => {
                let start = self.advance().span;
                let body = self.parse_block();
                let end = body.span;
                Stmt::Unsafe { body, span: start.merge(end) }
            }
            TokenKind::Spawn => {
                let start = self.advance().span;
                let body = self.parse_block();
                let end = body.span;
                Stmt::Spawn { body, span: start.merge(end) }
            }
            TokenKind::Match => {
                let start = self.advance().span;
                let expr = self.parse_expr();
                let arms = self.parse_match_arms();
                let end = self.prev_span();
                Stmt::Match { expr, arms, span: start.merge(end) }
            }
            _ => {
                let start = self.peek().span;
                let expr = self.parse_expr();
                if self.match_kind(&TokenKind::Eq) {
                    let value = self.parse_expr();
                    let end = self.peek().span;
                    self.expect_semi();
                    Stmt::Assign { target: expr, value, span: start.merge(end) }
                } else {
                    let end = self.peek().span;
                    self.expect_semi();
                    Stmt::Expr { expr, span: start.merge(end) }
                }
            }
        }
    }

    fn parse_if_stmt(&mut self) -> Stmt {
        let start = self.advance().span; // if
        let cond = self.parse_expr();
        let then_block = self.parse_block();
        let else_block = if self.match_kind(&TokenKind::Else) {
            if matches!(self.peek_kind(), TokenKind::If) {
                let nested = self.parse_if_stmt();
                let sp = match &nested {
                    Stmt::If { span, .. } => *span,
                    _ => start,
                };
                Some(Block { stmts: vec![nested], span: sp })
            } else {
                Some(self.parse_block())
            }
        } else {
            None
        };
        let end = else_block.as_ref().map(|b| b.span).unwrap_or(then_block.span);
        Stmt::If { cond, then_block, else_block, span: start.merge(end) }
    }

    fn parse_match_arms(&mut self) -> Vec<MatchArm> {
        self.expect(&TokenKind::LBrace, "`{` starting match arms");
        let mut arms = Vec::new();
        while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBrace) {
            let astart = self.peek().span;
            let pattern = self.parse_pattern();
            let guard = if self.match_kind(&TokenKind::If) {
                Some(self.parse_expr())
            } else {
                None
            };
            self.expect(&TokenKind::FatArrow, "`=>` in match arm");
            let body = if matches!(self.peek_kind(), TokenKind::LBrace) {
                let b = self.parse_block();
                let _ = self.match_kind(&TokenKind::Comma);
                b
            } else {
                let e = self.parse_expr();
                let sp = e.span;
                let _ = self.match_kind(&TokenKind::Comma);
                Block { stmts: vec![Stmt::Expr { expr: e, span: sp }], span: sp }
            };
            let aend = body.span;
            arms.push(MatchArm { pattern, guard, body, span: astart.merge(aend) });
        }
        self.expect(&TokenKind::RBrace, "`}` closing match");
        arms
    }

    fn parse_pattern(&mut self) -> Pattern {
        match self.peek_kind().clone() {
            TokenKind::Underscore => { self.advance(); Pattern::Wildcard }
            TokenKind::Bool(b) => { self.advance(); Pattern::Bool(b) }
            TokenKind::Int(v, _) => { self.advance(); Pattern::Int(v) }
            TokenKind::Minus => {
                self.advance();
                let (v, _) = self.expect_int();
                Pattern::Int(-v)
            }
            TokenKind::Str(s) => { self.advance(); Pattern::Str(s) }
            TokenKind::Ident(name) => {
                self.advance();
                let mut full = name.clone();
                if self.match_kind(&TokenKind::ColonColon) || self.match_kind(&TokenKind::Dot) {
                    let v = self.expect_ident("enum variant");
                    full = format!("{}::{}", full, v);
                }
                if self.match_kind(&TokenKind::LParen) {
                    let binding = if self.match_kind(&TokenKind::Underscore) {
                        Some("_".to_string())
                    } else if matches!(self.peek_kind(), TokenKind::RParen) {
                        None
                    } else {
                        Some(self.expect_ident("pattern binding"))
                    };
                    self.expect(&TokenKind::RParen, "`)` closing variant pattern");
                    Pattern::Variant { name: full, binding }
                } else if matches!(full.as_str(), "None" | "Some" | "Ok" | "Err")
                    || full.contains("::")
                    || full.chars().next().map(|c| c.is_ascii_uppercase()).unwrap_or(false)
                {
                    Pattern::Variant { name: full, binding: None }
                } else {
                    Pattern::Ident(full)
                }
            }
            _ => {
                let sp = self.peek().span;
                self.diags.push(Diagnostic::from_check(
                    "AX006",
                    &self.file,
                    sp,
                    "Expected match pattern",
                ));
                self.advance();
                Pattern::Wildcard
            }
        }
    }

    fn parse_expr(&mut self) -> Expr {
        self.parse_or()
    }

    fn parse_or(&mut self) -> Expr {
        let mut lhs = self.parse_and();
        while self.match_kind(&TokenKind::OrOr) {
            let rhs = self.parse_and();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op: BinOp::Or, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_and(&mut self) -> Expr {
        let mut lhs = self.parse_bitor();
        while self.match_kind(&TokenKind::AndAnd) {
            let rhs = self.parse_bitor();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op: BinOp::And, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_bitor(&mut self) -> Expr {
        let mut lhs = self.parse_bitxor();
        while self.match_kind(&TokenKind::Pipe) {
            let rhs = self.parse_bitxor();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op: BinOp::BitOr, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_bitxor(&mut self) -> Expr {
        let mut lhs = self.parse_bitand();
        while self.match_kind(&TokenKind::Caret) {
            let rhs = self.parse_bitand();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op: BinOp::BitXor, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_bitand(&mut self) -> Expr {
        let mut lhs = self.parse_eq();
        while self.match_kind(&TokenKind::Amp) {
            let rhs = self.parse_eq();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op: BinOp::BitAnd, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_eq(&mut self) -> Expr {
        let mut lhs = self.parse_cmp();
        loop {
            let op = match self.peek_kind() {
                TokenKind::EqEq => BinOp::Eq,
                TokenKind::BangEq => BinOp::Ne,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_cmp();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_cmp(&mut self) -> Expr {
        let mut lhs = self.parse_shift();
        loop {
            let op = match self.peek_kind() {
                TokenKind::Lt => BinOp::Lt,
                TokenKind::LtEq => BinOp::Le,
                TokenKind::Gt => BinOp::Gt,
                TokenKind::GtEq => BinOp::Ge,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_shift();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_shift(&mut self) -> Expr {
        let mut lhs = self.parse_add();
        loop {
            let op = match self.peek_kind() {
                TokenKind::Shl => BinOp::Shl,
                TokenKind::Shr => BinOp::Shr,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_add();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_add(&mut self) -> Expr {
        let mut lhs = self.parse_mul();
        loop {
            let op = match self.peek_kind() {
                TokenKind::Plus => BinOp::Add,
                TokenKind::Minus => BinOp::Sub,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_mul();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_mul(&mut self) -> Expr {
        let mut lhs = self.parse_unary();
        loop {
            let op = match self.peek_kind() {
                TokenKind::Star => BinOp::Mul,
                TokenKind::Slash => BinOp::Div,
                TokenKind::Percent => BinOp::Rem,
                _ => break,
            };
            self.advance();
            let rhs = self.parse_unary();
            let sp = lhs.span.merge(rhs.span);
            lhs = Expr { kind: ExprKind::Binary { op, lhs: Box::new(lhs), rhs: Box::new(rhs) }, span: sp };
        }
        lhs
    }

    fn parse_unary(&mut self) -> Expr {
        let start = self.peek().span;
        let op = match self.peek_kind() {
            TokenKind::Minus => Some(UnOp::Neg),
            TokenKind::Bang => Some(UnOp::Not),
            TokenKind::Tilde => Some(UnOp::BitNot),
            TokenKind::Ref => Some(UnOp::Ref),
            TokenKind::MutRef => Some(UnOp::MutRef),
            TokenKind::Own => Some(UnOp::Own),
            _ => None,
        };
        if let Some(uop) = op {
            self.advance();
            let expr = self.parse_unary();
            let sp = start.merge(expr.span);
            return Expr { kind: ExprKind::Unary { op: uop, expr: Box::new(expr) }, span: sp };
        }
        self.parse_postfix()
    }

    fn parse_postfix(&mut self) -> Expr {
        let mut expr = self.parse_primary();
        loop {
            match self.peek_kind() {
                TokenKind::LParen => {
                    self.advance();
                    let mut args = Vec::new();
                    while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RParen) {
                        args.push(self.parse_expr());
                        if !self.match_kind(&TokenKind::Comma) {
                            break;
                        }
                    }
                    let end = self.expect(&TokenKind::RParen, "`)` closing call arguments");
                    let sp = expr.span.merge(end);
                    expr = Expr { kind: ExprKind::Call { callee: Box::new(expr), args }, span: sp };
                }
                TokenKind::Dot => {
                    self.advance();
                    let field = self.expect_ident("field or method name");
                    let sp = expr.span.merge(self.prev_span());
                    expr = Expr { kind: ExprKind::Field { object: Box::new(expr), field }, span: sp };
                }
                TokenKind::ColonColon => {
                    self.advance();
                    let field = self.expect_ident("associated item name");
                    let sp = expr.span.merge(self.prev_span());
                    expr = Expr { kind: ExprKind::Field { object: Box::new(expr), field }, span: sp };
                }
                TokenKind::LBracket => {
                    self.advance();
                    let index = self.parse_expr();
                    let end = self.expect(&TokenKind::RBracket, "`]` closing index");
                    let sp = expr.span.merge(end);
                    expr = Expr {
                        kind: ExprKind::Index { object: Box::new(expr), index: Box::new(index) },
                        span: sp,
                    };
                }
                TokenKind::Question => {
                    let end = self.advance().span;
                    let sp = expr.span.merge(end);
                    expr = Expr { kind: ExprKind::Try(Box::new(expr)), span: sp };
                }
                _ => break,
            }
        }
        expr
    }

    fn parse_primary(&mut self) -> Expr {
        let tok = self.peek().clone();
        match tok.kind {
            TokenKind::Int(v, raw) => {
                self.advance();
                Expr { kind: ExprKind::Int(v, raw), span: tok.span }
            }
            TokenKind::Float(v, raw) => {
                self.advance();
                Expr { kind: ExprKind::Float(v, raw), span: tok.span }
            }
            TokenKind::Str(s) => {
                self.advance();
                Expr { kind: ExprKind::Str(s), span: tok.span }
            }
            TokenKind::Char(c) => {
                self.advance();
                Expr { kind: ExprKind::Char(c), span: tok.span }
            }
            TokenKind::Bool(b) => {
                self.advance();
                Expr { kind: ExprKind::Bool(b), span: tok.span }
            }
            TokenKind::Cast => {
                self.advance();
                self.expect(&TokenKind::Lt, "`<` after `cast`");
                let target = self.parse_type();
                self.expect(&TokenKind::Gt, "`>` closing cast target type");
                self.expect(&TokenKind::LParen, "`(` after `cast<T>`");
                let inner = self.parse_expr();
                let end = self.expect(&TokenKind::RParen, "`)` closing cast");
                Expr {
                    kind: ExprKind::Cast { target, expr: Box::new(inner) },
                    span: tok.span.merge(end),
                }
            }
            TokenKind::LParen => {
                self.advance();
                if self.match_kind(&TokenKind::RParen) {
                    return Expr { kind: ExprKind::Unit, span: tok.span.merge(self.prev_span()) };
                }
                let inner = self.parse_expr();
                let end = self.expect(&TokenKind::RParen, "`)` closing group");
                Expr { kind: ExprKind::Group(Box::new(inner)), span: tok.span.merge(end) }
            }
            TokenKind::LBracket => {
                self.advance();
                let mut elems = Vec::new();
                while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBracket) {
                    elems.push(self.parse_expr());
                    if !self.match_kind(&TokenKind::Comma) {
                        break;
                    }
                }
                let end = self.expect(&TokenKind::RBracket, "`]` closing array literal");
                Expr { kind: ExprKind::Array(elems), span: tok.span.merge(end) }
            }
            TokenKind::Match => {
                self.advance();
                let target = self.parse_expr();
                let arms = self.parse_match_arms();
                let end = self.prev_span();
                Expr {
                    kind: ExprKind::Match { expr: Box::new(target), arms },
                    span: tok.span.merge(end),
                }
            }
            TokenKind::If => {
                self.advance();
                let cond = self.parse_expr();
                self.expect(&TokenKind::LBrace, "`{` in if-expression");
                let then_e = self.parse_expr();
                self.expect(&TokenKind::RBrace, "`}` in if-expression");
                self.expect(&TokenKind::Else, "`else` in if-expression");
                self.expect(&TokenKind::LBrace, "`{` in else-expression");
                let else_e = self.parse_expr();
                let end = self.expect(&TokenKind::RBrace, "`}` in else-expression");
                Expr {
                    kind: ExprKind::IfExpr {
                        cond: Box::new(cond),
                        then_expr: Box::new(then_e),
                        else_expr: Box::new(else_e),
                    },
                    span: tok.span.merge(end),
                }
            }
            TokenKind::Alloc => {
                self.advance();
                Expr { kind: ExprKind::Ident("alloc".to_string()), span: tok.span }
            }
            TokenKind::Arena => {
                self.advance();
                Expr { kind: ExprKind::Ident("arena".to_string()), span: tok.span }
            }
            TokenKind::Steps => {
                self.advance();
                Expr { kind: ExprKind::Ident("steps".to_string()), span: tok.span }
            }
            TokenKind::Ident(name) => {
                self.advance();
                // Disambiguate StructLit: UppercaseName { field: expr, ... }
                let looks_like_struct = name.chars().next().map(|c| c.is_ascii_uppercase()).unwrap_or(false)
                    && matches!(self.peek_kind(), TokenKind::LBrace)
                    && self.lookahead_is_struct_lit();
                if looks_like_struct {
                    self.advance(); // {
                    let mut fields = Vec::new();
                    while !self.is_eof() && !matches!(self.peek_kind(), TokenKind::RBrace) {
                        let fname = self.expect_ident("struct field name");
                        self.expect(&TokenKind::Colon, "`:` in struct literal");
                        let val = self.parse_expr();
                        fields.push((fname, val));
                        if !self.match_kind(&TokenKind::Comma) {
                            break;
                        }
                    }
                    let end = self.expect(&TokenKind::RBrace, "`}` closing struct literal");
                    Expr {
                        kind: ExprKind::StructLit { name, fields },
                        span: tok.span.merge(end),
                    }
                } else {
                    Expr { kind: ExprKind::Ident(name), span: tok.span }
                }
            }
            _ => {
                self.diags.push(Diagnostic::from_check(
                    "AX006",
                    &self.file,
                    tok.span,
                    format!("Expected expression, found `{:?}`", tok.kind),
                ));
                self.advance();
                Expr { kind: ExprKind::Unit, span: tok.span }
            }
        }
    }

    fn lookahead_is_struct_lit(&self) -> bool {
        // After `{`: empty `}` or `ident :`
        let next1 = self.tokens.get(self.pos + 1).map(|t| &t.kind);
        let next2 = self.tokens.get(self.pos + 2).map(|t| &t.kind);
        matches!(next1, Some(TokenKind::RBrace))
            || (matches!(next1, Some(TokenKind::Ident(_))) && matches!(next2, Some(TokenKind::Colon)))
    }

    fn expect_ident(&mut self, what: &str) -> String {
        match self.peek_kind().clone() {
            TokenKind::Ident(s) => { self.advance(); s }
            _ => {
                let sp = self.peek().span;
                self.diags.push(Diagnostic::from_check(
                    "AX006",
                    &self.file,
                    sp,
                    format!("Expected {}, found `{:?}`", what, self.peek_kind()),
                ));
                self.advance();
                "_err".to_string()
            }
        }
    }

    fn expect_int(&mut self) -> (i64, Span) {
        let tok = self.peek().clone();
        match tok.kind {
            TokenKind::Int(v, _) => { self.advance(); (v, tok.span) }
            TokenKind::Minus => {
                self.advance();
                let t2 = self.peek().clone();
                if let TokenKind::Int(v, _) = t2.kind {
                    self.advance();
                    (-v, tok.span.merge(t2.span))
                } else {
                    (0, tok.span)
                }
            }
            _ => {
                self.diags.push(Diagnostic::from_check(
                    "AX006",
                    &self.file,
                    tok.span,
                    "Expected integer literal",
                ));
                (0, tok.span)
            }
        }
    }

    fn expect_semi(&mut self) {
        if self.match_kind(&TokenKind::Semi) {
            while matches!(self.peek_kind(), TokenKind::Semi) {
                let sp = self.advance().span;
                self.diags.push(
                    Diagnostic::from_check("AX006", &self.file, sp, "Double semicolon `;;`")
                        .with_fix(FixEdit {
                            start: sp.start,
                            end: sp.end,
                            replacement: String::new(),
                            description: "Remove extra semicolon".to_string(),
                        }),
                );
            }
        } else {
            let sp = self.prev_span();
            self.diags.push(
                Diagnostic::from_check("AX006", &self.file, sp, "Missing `;` at end of statement")
                    .with_fix(FixEdit {
                        start: sp.end,
                        end: sp.end,
                        replacement: ";".to_string(),
                        description: "Insert missing semicolon".to_string(),
                    }),
            );
        }
    }

    fn expect(&mut self, expected: &TokenKind, label: &str) -> Span {
        if self.peek_kind() == expected {
            self.advance().span
        } else {
            let sp = self.peek().span;
            self.diags.push(Diagnostic::from_check(
                "AX006",
                &self.file,
                sp,
                format!("Expected {}, found `{:?}`", label, self.peek_kind()),
            ));
            sp
        }
    }

    fn match_kind(&mut self, kind: &TokenKind) -> bool {
        if self.peek_kind() == kind {
            self.advance();
            true
        } else {
            false
        }
    }

    fn peek(&self) -> &Token {
        self.tokens.get(self.pos).unwrap_or_else(|| self.tokens.last().unwrap())
    }

    fn peek_kind(&self) -> &TokenKind {
        &self.peek().kind
    }

    fn prev_span(&self) -> Span {
        if self.pos > 0 {
            self.tokens[self.pos - 1].span
        } else {
            Span::default()
        }
    }

    fn advance(&mut self) -> Token {
        let tok = self.peek().clone();
        if self.pos < self.tokens.len().saturating_sub(1) {
            self.pos += 1;
        }
        tok
    }

    fn is_eof(&self) -> bool {
        matches!(self.peek_kind(), TokenKind::Eof)
    }
}
