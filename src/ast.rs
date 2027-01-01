use crate::span::Span;

#[derive(Debug, Clone)]
pub struct Program {
    pub mod_name: Option<String>,
    pub imports: Vec<ImportDecl>,
    pub items: Vec<Item>,
}

#[derive(Debug, Clone)]
pub struct ImportDecl {
    pub path: Vec<String>,
    pub wildcard: bool,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub enum Item {
    Const(ConstDecl),
    Static(StaticDecl),
    Struct(StructDecl),
    Enum(EnumDecl),
    TypeAlias(TypeAliasDecl),
    Fn(FnDecl),
    ExternFn(ExternFnDecl),
    Test(TestDecl),
}

#[derive(Debug, Clone)]
pub struct ConstDecl {
    pub is_pub: bool,
    pub name: String,
    pub ty: TypeExpr,
    pub value: Expr,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct StaticDecl {
    pub is_mut: bool,
    pub name: String,
    pub ty: TypeExpr,
    pub value: Expr,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct StructDecl {
    pub is_pub: bool,
    pub name: String,
    pub fields: Vec<FieldDef>,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct FieldDef {
    pub name: String,
    pub ty: TypeExpr,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct EnumDecl {
    pub is_pub: bool,
    pub name: String,
    pub variants: Vec<VariantDef>,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct VariantDef {
    pub name: String,
    pub payload: Option<TypeExpr>,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct TypeAliasDecl {
    pub is_pub: bool,
    pub name: String,
    pub target: TypeExpr,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct ExternFnDecl {
    pub name: String,
    pub params: Vec<Param>,
    pub ret_ty: TypeExpr,
    pub effects: Option<Vec<(String, Span)>>,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct TestDecl {
    pub name: String,
    pub body: Block,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub struct FnDecl {
    pub attrs: Vec<String>,
    pub has_doc: bool,
    pub doc_text: String,
    pub is_pub: bool,
    pub is_async: bool,
    pub name: String,
    pub params: Vec<Param>,
    pub ret_ty: TypeExpr,
    pub effects: Option<Vec<(String, Span)>>,
    pub pre: Vec<Expr>,
    pub post: Vec<Expr>,
    pub inv: Vec<Expr>,
    pub budget_steps: Option<(i64, Span)>,
    pub budget_alloc: Option<(i64, Span)>,
    pub body: Block,
    pub span: Span,
    pub end_line: usize,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Ownership {
    Default,
    Own,
    Ref,
    MutRef,
}

#[derive(Debug, Clone)]
pub struct Param {
    pub name: String,
    pub ownership: Ownership,
    pub ty: TypeExpr,
    pub span: Span,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TypeExpr {
    Named(String),
    Cap(String),
    Generic(String, Vec<TypeExpr>),
    Array(Box<TypeExpr>, Option<i64>),
    Ref(Box<TypeExpr>, bool), // bool = is_mut
    Unit,
    Unknown,
}

impl TypeExpr {
    pub fn display(&self) -> String {
        match self {
            TypeExpr::Named(s) => s.clone(),
            TypeExpr::Cap(c) => format!("cap {}", c),
            TypeExpr::Generic(name, args) => {
                let inner: Vec<String> = args.iter().map(|a| a.display()).collect();
                format!("{}<{}>", name, inner.join(", "))
            }
            TypeExpr::Array(elem, Some(n)) => format!("[{}; {}]", elem.display(), n),
            TypeExpr::Array(elem, None) => format!("Array<{}>", elem.display()),
            TypeExpr::Ref(inner, false) => format!("ref {}", inner.display()),
            TypeExpr::Ref(inner, true) => format!("mutref {}", inner.display()),
            TypeExpr::Unit => "Unit".to_string(),
            TypeExpr::Unknown => "?".to_string(),
        }
    }

    pub fn is_numeric_int(&self) -> bool {
        matches!(
            self,
            TypeExpr::Named(s)
                if matches!(s.as_str(), "i8" | "i16" | "i32" | "i64" | "u8" | "u16" | "u32" | "u64" | "int")
        )
    }

    pub fn is_signed_int(&self) -> bool {
        matches!(
            self,
            TypeExpr::Named(s) if matches!(s.as_str(), "i8" | "i16" | "i32" | "i64" | "int")
        )
    }

    pub fn is_unsigned_int(&self) -> bool {
        matches!(
            self,
            TypeExpr::Named(s) if matches!(s.as_str(), "u8" | "u16" | "u32" | "u64")
        )
    }

    pub fn is_float(&self) -> bool {
        matches!(self, TypeExpr::Named(s) if matches!(s.as_str(), "f32" | "f64"))
    }

    pub fn is_result(&self) -> bool {
        matches!(self, TypeExpr::Generic(n, _) if n == "Result")
    }

    pub fn is_option(&self) -> bool {
        matches!(self, TypeExpr::Generic(n, _) if n == "Option")
    }

    pub fn is_tainted(&self) -> bool {
        matches!(self, TypeExpr::Generic(n, _) if n == "Tainted")
    }

    pub fn is_secret(&self) -> bool {
        matches!(self, TypeExpr::Generic(n, _) if n == "Secret")
    }

    pub fn is_cap(&self) -> bool {
        matches!(self, TypeExpr::Cap(_))
    }

    pub fn is_copy_primitive(&self) -> bool {
        self.is_numeric_int()
            || self.is_float()
            || matches!(self, TypeExpr::Named(s) if matches!(s.as_str(), "bool" | "char" | "Unit"))
            || self.is_cap()
    }
}

#[derive(Debug, Clone)]
pub struct Block {
    pub stmts: Vec<Stmt>,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub enum Stmt {
    Let {
        name: String,
        is_mut: bool,
        ty: Option<TypeExpr>,
        init: Option<Expr>,
        span: Span,
    },
    Assign {
        target: Expr,
        value: Expr,
        span: Span,
    },
    Return {
        value: Option<Expr>,
        span: Span,
    },
    Break {
        span: Span,
    },
    Continue {
        span: Span,
    },
    Assert {
        cond: Expr,
        msg: Option<String>,
        span: Span,
    },
    If {
        cond: Expr,
        then_block: Block,
        else_block: Option<Block>,
        span: Span,
    },
    While {
        cond: Expr,
        body: Block,
        span: Span,
    },
    For {
        var: String,
        start: Expr,
        end: Expr,
        body: Block,
        span: Span,
    },
    ForEach {
        var: String,
        iter: Expr,
        body: Block,
        span: Span,
    },
    Arena {
        body: Block,
        span: Span,
    },
    Unsafe {
        body: Block,
        span: Span,
    },
    Spawn {
        body: Block,
        span: Span,
    },
    Match {
        expr: Expr,
        arms: Vec<MatchArm>,
        span: Span,
    },
    Expr {
        expr: Expr,
        span: Span,
    },
    EmptySemi(Span),
}

#[derive(Debug, Clone)]
pub struct MatchArm {
    pub pattern: Pattern,
    pub guard: Option<Expr>,
    pub body: Block,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub enum Pattern {
    Wildcard,
    Bool(bool),
    Int(i64),
    Str(String),
    Ident(String),
    Variant {
        name: String,
        binding: Option<String>,
    },
}

impl Pattern {
    pub fn key(&self) -> String {
        match self {
            Pattern::Wildcard => "_".to_string(),
            Pattern::Bool(b) => format!("bool:{}", b),
            Pattern::Int(i) => format!("int:{}", i),
            Pattern::Str(s) => format!("str:{}", s),
            Pattern::Ident(s) => format!("id:{}", s),
            Pattern::Variant { name, .. } => format!("var:{}", name),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BinOp {
    Add,
    Sub,
    Mul,
    Div,
    Rem,
    Eq,
    Ne,
    Lt,
    Le,
    Gt,
    Ge,
    And,
    Or,
    BitAnd,
    BitOr,
    BitXor,
    Shl,
    Shr,
}

impl BinOp {
    pub fn as_str(self) -> &'static str {
        match self {
            BinOp::Add => "+",
            BinOp::Sub => "-",
            BinOp::Mul => "*",
            BinOp::Div => "/",
            BinOp::Rem => "%",
            BinOp::Eq => "==",
            BinOp::Ne => "!=",
            BinOp::Lt => "<",
            BinOp::Le => "<=",
            BinOp::Gt => ">",
            BinOp::Ge => ">=",
            BinOp::And => "&&",
            BinOp::Or => "||",
            BinOp::BitAnd => "&",
            BinOp::BitOr => "|",
            BinOp::BitXor => "^",
            BinOp::Shl => "<<",
            BinOp::Shr => ">>",
        }
    }

    pub fn is_bitwise(self) -> bool {
        matches!(self, BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr)
    }

    pub fn is_cmp(self) -> bool {
        matches!(self, BinOp::Eq | BinOp::Ne | BinOp::Lt | BinOp::Le | BinOp::Gt | BinOp::Ge)
    }

    pub fn is_arith(self) -> bool {
        matches!(self, BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UnOp {
    Neg,
    Not,
    BitNot,
    Ref,
    MutRef,
    Own,
}

#[derive(Debug, Clone)]
pub struct Expr {
    pub kind: ExprKind,
    pub span: Span,
}

#[derive(Debug, Clone)]
pub enum ExprKind {
    Int(i64, String),
    Float(f64, String),
    Str(String),
    Char(char),
    Bool(bool),
    Unit,
    Ident(String),
    Array(Vec<Expr>),
    Group(Box<Expr>),
    Unary {
        op: UnOp,
        expr: Box<Expr>,
    },
    Binary {
        op: BinOp,
        lhs: Box<Expr>,
        rhs: Box<Expr>,
    },
    Call {
        callee: Box<Expr>,
        args: Vec<Expr>,
    },
    Field {
        object: Box<Expr>,
        field: String,
    },
    Index {
        object: Box<Expr>,
        index: Box<Expr>,
    },
    StructLit {
        name: String,
        fields: Vec<(String, Expr)>,
    },
    Cast {
        target: TypeExpr,
        expr: Box<Expr>,
    },
    Try(Box<Expr>),
    Match {
        expr: Box<Expr>,
        arms: Vec<MatchArm>,
    },
    IfExpr {
        cond: Box<Expr>,
        then_expr: Box<Expr>,
        else_expr: Box<Expr>,
    },
}

impl Expr {
    pub fn fingerprint(&self) -> String {
        match &self.kind {
            ExprKind::Int(v, _) => format!("I({})", v),
            ExprKind::Float(v, _) => format!("F({:.6})", v),
            ExprKind::Str(s) => format!("S({})", s),
            ExprKind::Char(c) => format!("C({})", c),
            ExprKind::Bool(b) => format!("B({})", b),
            ExprKind::Unit => "()".to_string(),
            ExprKind::Ident(n) => format!("Id({})", n),
            ExprKind::Array(xs) => {
                let ps: Vec<String> = xs.iter().map(|e| e.fingerprint()).collect();
                format!("[{}]", ps.join(","))
            }
            ExprKind::Group(e) => e.fingerprint(),
            ExprKind::Unary { op, expr } => format!("({:?} {})", op, expr.fingerprint()),
            ExprKind::Binary { op, lhs, rhs } => {
                format!("({} {} {})", lhs.fingerprint(), op.as_str(), rhs.fingerprint())
            }
            ExprKind::Call { callee, args } => {
                let ps: Vec<String> = args.iter().map(|e| e.fingerprint()).collect();
                format!("{}({})", callee.fingerprint(), ps.join(","))
            }
            ExprKind::Field { object, field } => format!("{}.{}", object.fingerprint(), field),
            ExprKind::Index { object, index } => {
                format!("{}[{}]", object.fingerprint(), index.fingerprint())
            }
            ExprKind::StructLit { name, fields } => {
                let ps: Vec<String> = fields
                    .iter()
                    .map(|(k, v)| format!("{}:{}", k, v.fingerprint()))
                    .collect();
                format!("{}{{{}}}", name, ps.join(","))
            }
            ExprKind::Cast { target, expr } => {
                format!("cast<{}>({})", target.display(), expr.fingerprint())
            }
            ExprKind::Try(e) => format!("{}?", e.fingerprint()),
            ExprKind::Match { expr, arms } => format!("match({}:{})", expr.fingerprint(), arms.len()),
            ExprKind::IfExpr { cond, then_expr, else_expr } => {
                format!("if({}?{}:{})", cond.fingerprint(), then_expr.fingerprint(), else_expr.fingerprint())
            }
        }
    }
}

impl Block {
    pub fn fingerprint(&self) -> String {
        let mut out = String::new();
        for s in &self.stmts {
            match s {
                Stmt::Return { value: Some(e), .. } => out.push_str(&format!("ret {};", e.fingerprint())),
                Stmt::Return { value: None, .. } => out.push_str("ret;"),
                Stmt::Expr { expr, .. } => out.push_str(&format!("{};", expr.fingerprint())),
                Stmt::Let { name, init: Some(e), .. } => out.push_str(&format!("let {}={};", name, e.fingerprint())),
                Stmt::Assign { target, value, .. } => {
                    out.push_str(&format!("{}={};", target.fingerprint(), value.fingerprint()))
                }
                Stmt::Break { .. } => out.push_str("brk;"),
                Stmt::Continue { .. } => out.push_str("cnt;"),
                Stmt::Assert { cond, .. } => out.push_str(&format!("assert {};", cond.fingerprint())),
                _ => out.push_str("stmt;"),
            }
        }
        out
    }
}
