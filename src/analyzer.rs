use std::collections::{HashMap, HashSet};

use crate::ast::*;
use crate::diag::{Diagnostic, FixEdit};
use crate::span::Span;

const VALID_EFFECTS: &[&str] = &[
    "pure",
    "io.read",
    "io.write",
    "net",
    "proc",
    "env",
    "clock",
    "rand",
    "alloc",
    "panic",
    "state",
];

#[derive(Debug, Clone)]
struct FnSig {
    params: Vec<(String, TypeExpr, Ownership)>,
    ret_ty: TypeExpr,
    effects: HashSet<String>,
    is_pub: bool,
    span: Span,
}

#[derive(Debug, Clone)]
struct VarInfo {
    ty: TypeExpr,
    is_mut: bool,
    initialized: bool,
    moved: bool,
    move_count: usize,
    used: bool,
    is_param: bool,
    is_cap: Option<String>,
    is_tainted: bool,
    is_secret: bool,
    imm_borrows: usize,
    mut_borrows: usize,
    arena_depth: usize,
    array_len: Option<i64>,
    is_for_var: bool,
    is_resource: bool,
    resource_closed: bool,
    decl_span: Span,
    depth: usize,
}

pub struct Analyzer<'a> {
    src: &'a str,
    file: String,
    pub diags: Vec<Diagnostic>,

    structs: HashMap<String, StructDecl>,
    enums: HashMap<String, EnumDecl>,
    consts: HashMap<String, TypeExpr>,
    fns: HashMap<String, FnSig>,
    used_imports: HashSet<String>,
    called_fns: HashSet<String>,

    // Current function context
    cur_fn_name: String,
    cur_fn_ret: TypeExpr,
    cur_fn_is_pub: bool,
    cur_fn_is_async: bool,
    cur_fn_is_test: bool,
    cur_fn_declared_effs: HashSet<String>,
    cur_fn_has_explicit_eff: bool,
    cur_fn_used_effs: HashSet<String>,
    cur_fn_caps: HashSet<String>,
    cur_fn_used_caps: HashSet<String>,
    cur_fn_attrs: HashSet<String>,
    cur_fn_budget_steps: Option<i64>,
    cur_fn_budget_alloc: Option<i64>,
    cur_fn_pre_text: String,
    cur_fn_param_names: HashSet<String>,
    cur_fn_has_div_guard: HashSet<String>,
    cur_fn_has_base_return: bool,
    cur_fn_complexity: usize,
    cur_fn_locks: Vec<String>,
    in_contract: bool,
    in_guard: bool,
    in_loop_cond: bool,
    in_spawn: bool,
    loop_depth: usize,
    arena_depth: usize,
    nesting_depth: usize,
}

impl<'a> Analyzer<'a> {
    pub fn new(src: &'a str, file: impl Into<String>) -> Self {
        Self {
            src,
            file: file.into(),
            diags: Vec::new(),
            structs: HashMap::new(),
            enums: HashMap::new(),
            consts: HashMap::new(),
            fns: HashMap::new(),
            used_imports: HashSet::new(),
            called_fns: HashSet::new(),
            cur_fn_name: String::new(),
            cur_fn_ret: TypeExpr::Unit,
            cur_fn_is_pub: false,
            cur_fn_is_async: false,
            cur_fn_is_test: false,
            cur_fn_declared_effs: HashSet::new(),
            cur_fn_has_explicit_eff: false,
            cur_fn_used_effs: HashSet::new(),
            cur_fn_caps: HashSet::new(),
            cur_fn_used_caps: HashSet::new(),
            cur_fn_attrs: HashSet::new(),
            cur_fn_budget_steps: None,
            cur_fn_budget_alloc: None,
            cur_fn_pre_text: String::new(),
            cur_fn_param_names: HashSet::new(),
            cur_fn_has_div_guard: HashSet::new(),
            cur_fn_has_base_return: false,
            cur_fn_complexity: 1,
            cur_fn_locks: Vec::new(),
            in_contract: false,
            in_guard: false,
            in_loop_cond: false,
            in_spawn: false,
            loop_depth: 0,
            arena_depth: 0,
            nesting_depth: 0,
        }
    }

    pub fn analyze(&mut self, program: &Program) {
        self.check_lexical_lines();
        self.check_imports(program);
        self.collect_decls(program);

        for item in &program.items {
            match item {
                Item::Const(c) => {
                    self.check_const_casing(&c.name, c.span);
                    self.check_confusing_ident(&c.name, c.span);
                    let mut scope = HashMap::new();
                    let _ = self.check_expr(&c.value, &mut scope, true);
                }
                Item::Static(s) => {
                    if s.is_mut {
                        self.emit(
                            "AX050",
                            s.span,
                            format!("Global mutable static `{}` violates sandboxing and determinism", s.name),
                        );
                    }
                    let mut scope = HashMap::new();
                    let _ = self.check_expr(&s.value, &mut scope, true);
                }
                Item::Struct(st) => {
                    self.check_type_casing(&st.name, st.span);
                    for f in &st.fields {
                        self.check_snake_casing(&f.name, f.span, "field");
                    }
                }
                Item::Enum(en) => {
                    self.check_type_casing(&en.name, en.span);
                }
                Item::TypeAlias(ta) => {
                    self.check_type_casing(&ta.name, ta.span);
                }
                Item::Fn(f) => {
                    self.check_fn(f);
                }
                Item::ExternFn(ef) => {
                    self.check_snake_casing(&ef.name, ef.span, "extern function");
                }
                Item::Test(t) => {
                    self.check_test(t);
                }
            }
        }

        // AX113: unused imports
        for imp in &program.imports {
            if imp.wildcard {
                continue;
            }
            if let Some(last) = imp.path.last() {
                let first = imp.path.first().map(|s| s.as_str()).unwrap_or("");
                if !self.used_imports.contains(last)
                    && !self.used_imports.contains(first)
                    && !self.called_fns.contains(last)
                {
                    let line_start = self.line_start_offset(imp.span.line);
                    let line_end = self.line_end_offset_with_nl(imp.span.line);
                    self.diags.push(
                        Diagnostic::from_check(
                            "AX113",
                            &self.file,
                            imp.span,
                            format!("Unused import `{}`", imp.path.join(".")),
                        )
                        .with_fix(FixEdit {
                            start: line_start,
                            end: line_end,
                            replacement: String::new(),
                            description: format!("Remove unused import `{}`", imp.path.join(".")),
                        }),
                    );
                }
            }
        }

        // AX115: unused private functions
        let fn_list: Vec<(String, Span, bool)> = self
            .fns
            .iter()
            .map(|(n, s)| (n.clone(), s.span, s.is_pub))
            .collect();
        for (name, sp, is_pub) in fn_list {
            if !is_pub && name != "main" && !name.starts_with('_') && !self.called_fns.contains(&name) {
                self.emit(
                    "AX115",
                    sp,
                    format!("Private function `{}` is never called", name),
                );
            }
        }
    }

    fn emit(&mut self, code: &'static str, span: Span, msg: impl Into<String>) {
        self.diags.push(Diagnostic::from_check(code, &self.file, span, msg));
    }

    fn check_lexical_lines(&mut self) {
        let mut offset = 0usize;
        for (idx, line) in self.src.split('\n').enumerate() {
            let line_no = idx + 1;
            let trimmed_cr = line.strip_suffix('\r').unwrap_or(line);
            let len = trimmed_cr.len();

            // AX001: Trailing whitespace
            let trimmed_end = trimmed_cr.trim_end_matches(|c| c == ' ' || c == '\t');
            if trimmed_end.len() < len {
                let ws_start = offset + trimmed_end.len();
                let ws_end = offset + len;
                let sp = Span::new(ws_start, ws_end, line_no, trimmed_end.len() + 1);
                self.diags.push(
                    Diagnostic::from_check("AX001", &self.file, sp, "Line has trailing whitespace")
                        .with_fix(FixEdit {
                            start: ws_start,
                            end: ws_end,
                            replacement: String::new(),
                            description: "Remove trailing whitespace".to_string(),
                        }),
                );
            }

            // AX002: Tab indentation
            if let Some(tab_pos) = trimmed_cr.find('\t') {
                let prefix = &trimmed_cr[..tab_pos];
                if prefix.bytes().all(|b| b == b' ') {
                    let sp = Span::new(offset + tab_pos, offset + tab_pos + 1, line_no, tab_pos + 1);
                    self.diags.push(
                        Diagnostic::from_check(
                            "AX002",
                            &self.file,
                            sp,
                            "Tab character used for indentation; use 2 spaces",
                        )
                        .with_fix(FixEdit {
                            start: offset + tab_pos,
                            end: offset + tab_pos + 1,
                            replacement: "  ".to_string(),
                            description: "Replace tab with 2 spaces".to_string(),
                        }),
                    );
                }
            }

            // AX003: Line too long (>100 chars)
            let char_count = trimmed_cr.chars().count();
            if char_count > 100 {
                let sp = Span::new(offset + 100.min(len), offset + len, line_no, 101);
                self.emit(
                    "AX003",
                    sp,
                    format!("Line length {} exceeds canonical limit of 100 characters", char_count),
                );
            }

            offset += line.len() + 1;
        }
    }

    fn check_imports(&mut self, program: &Program) {
        for imp in &program.imports {
            if imp.wildcard {
                self.emit(
                    "AX112",
                    imp.span,
                    format!("Wildcard import `{}.*` is forbidden; import explicit symbols", imp.path.join(".")),
                );
            }
        }
    }

    fn collect_decls(&mut self, program: &Program) {
        let mut seen: HashSet<String> = HashSet::new();
        for item in &program.items {
            match item {
                Item::Struct(s) => {
                    if !seen.insert(s.name.clone()) {
                        self.emit("AX111", s.span, format!("Duplicate declaration `{}`", s.name));
                    }
                    self.structs.insert(s.name.clone(), s.clone());
                }
                Item::Enum(e) => {
                    if !seen.insert(e.name.clone()) {
                        self.emit("AX111", e.span, format!("Duplicate declaration `{}`", e.name));
                    }
                    self.enums.insert(e.name.clone(), e.clone());
                }
                Item::Const(c) => {
                    if !seen.insert(c.name.clone()) {
                        self.emit("AX111", c.span, format!("Duplicate declaration `{}`", c.name));
                    }
                    self.consts.insert(c.name.clone(), c.ty.clone());
                }
                Item::TypeAlias(t) => {
                    if !seen.insert(t.name.clone()) {
                        self.emit("AX111", t.span, format!("Duplicate declaration `{}`", t.name));
                    }
                }
                Item::Fn(f) => {
                    if !seen.insert(f.name.clone()) {
                        self.emit("AX111", f.span, format!("Duplicate function `{}`", f.name));
                    }
                    let effects: HashSet<String> = f
                        .effects
                        .as_ref()
                        .map(|v| v.iter().map(|(s, _)| s.clone()).collect())
                        .unwrap_or_default();
                    self.fns.insert(
                        f.name.clone(),
                        FnSig {
                            params: f.params.iter().map(|p| (p.name.clone(), p.ty.clone(), p.ownership)).collect(),
                            ret_ty: f.ret_ty.clone(),
                            effects,
                            is_pub: f.is_pub,
                            span: f.span,
                        },
                    );
                }
                Item::ExternFn(ef) => {
                    if !seen.insert(ef.name.clone()) {
                        self.emit("AX111", ef.span, format!("Duplicate extern function `{}`", ef.name));
                    }
                    let effects: HashSet<String> = ef
                        .effects
                        .as_ref()
                        .map(|v| v.iter().map(|(s, _)| s.clone()).collect())
                        .unwrap_or_default();
                    self.fns.insert(
                        ef.name.clone(),
                        FnSig {
                            params: ef.params.iter().map(|p| (p.name.clone(), p.ty.clone(), p.ownership)).collect(),
                            ret_ty: ef.ret_ty.clone(),
                            effects,
                            is_pub: false,
                            span: ef.span,
                        },
                    );
                }
                Item::Static(_) | Item::Test(_) => {}
            }
        }
    }

    fn check_test(&mut self, t: &TestDecl) {
        self.reset_fn_state();
        self.cur_fn_name = format!("test:{}", t.name);
        self.cur_fn_is_test = true;
        let mut scope = HashMap::new();
        self.check_block(&t.body, &mut scope);
    }

    fn reset_fn_state(&mut self) {
        self.cur_fn_name.clear();
        self.cur_fn_ret = TypeExpr::Unit;
        self.cur_fn_is_pub = false;
        self.cur_fn_is_async = false;
        self.cur_fn_is_test = false;
        self.cur_fn_declared_effs.clear();
        self.cur_fn_has_explicit_eff = false;
        self.cur_fn_used_effs.clear();
        self.cur_fn_caps.clear();
        self.cur_fn_used_caps.clear();
        self.cur_fn_attrs.clear();
        self.cur_fn_budget_steps = None;
        self.cur_fn_budget_alloc = None;
        self.cur_fn_pre_text.clear();
        self.cur_fn_param_names.clear();
        self.cur_fn_has_div_guard.clear();
        self.cur_fn_has_base_return = false;
        self.cur_fn_complexity = 1;
        self.cur_fn_locks.clear();
        self.in_contract = false;
        self.in_guard = false;
        self.in_loop_cond = false;
        self.in_spawn = false;
        self.loop_depth = 0;
        self.arena_depth = 0;
        self.nesting_depth = 0;
    }

    fn check_fn(&mut self, f: &FnDecl) {
        self.reset_fn_state();
        self.cur_fn_name = f.name.clone();
        self.cur_fn_ret = f.ret_ty.clone();
        self.cur_fn_is_pub = f.is_pub;
        self.cur_fn_is_async = f.is_async;
        self.cur_fn_has_explicit_eff = f.effects.is_some();
        self.cur_fn_attrs = f.attrs.iter().cloned().collect();
        self.cur_fn_budget_steps = f.budget_steps.map(|(n, _)| n);
        self.cur_fn_budget_alloc = f.budget_alloc.map(|(n, _)| n);

        // AX007 & AX008: naming
        self.check_snake_casing(&f.name, f.span, "function");
        self.check_confusing_ident(&f.name, f.span);

        // AX119: pub fn doc comment
        if f.is_pub && !f.has_doc && f.name != "main" {
            self.emit("AX119", f.span, format!("Public function `{}` is missing a `///` doc comment", f.name));
        }

        // AX118: function length > 60 lines
        let fn_lines = f.end_line.saturating_sub(f.span.line) + 1;
        if fn_lines > 60 {
            self.emit(
                "AX118",
                f.span,
                format!("Function `{}` spans {} lines (max canonical length: 60)", f.name, fn_lines),
            );
        }

        // AX071: missing eff [...]
        if f.effects.is_none() {
            let ret_end = self.line_end_offset(f.span.line);
            let insert_pos = self.src[f.span.start..ret_end]
                .find('{')
                .map(|rel| f.span.start + rel)
                .unwrap_or(f.body.span.start);
            self.diags.push(
                Diagnostic::from_check(
                    "AX071",
                    &self.file,
                    f.span,
                    format!("Function `{}` is missing an explicit `eff [...]` annotation", f.name),
                )
                .with_fix(FixEdit {
                    start: insert_pos,
                    end: insert_pos,
                    replacement: "eff [pure] ".to_string(),
                    description: "Insert default `eff [pure]` annotation".to_string(),
                }),
            );
        } else if let Some(effs) = &f.effects {
            let mut has_pure = false;
            let mut has_impure = false;
            for (ename, esp) in effs {
                self.cur_fn_declared_effs.insert(ename.clone());
                // AX079: unknown effect
                if !VALID_EFFECTS.contains(&ename.as_str()) {
                    self.emit("AX079", *esp, format!("Unknown effect `{}` in `eff [...]`", ename));
                }
                if ename == "pure" {
                    has_pure = true;
                } else {
                    has_impure = true;
                }
            }
            // AX075: pure combined with impure
            if has_pure && has_impure {
                self.emit(
                    "AX075",
                    f.span,
                    format!("Function `{}` cannot combine `pure` with side effects", f.name),
                );
            }
        }

        // Populate parameters & capabilities
        let mut scope: HashMap<String, VarInfo> = HashMap::new();
        for p in &f.params {
            self.check_snake_casing(&p.name, p.span, "parameter");
            self.check_confusing_ident(&p.name, p.span);
            self.cur_fn_param_names.insert(p.name.clone());
            let is_cap = match &p.ty {
                TypeExpr::Cap(c) => {
                    // AX048: overly broad capability
                    if c == "All" || c == "Root" || c == "Any" || c == "Unrestricted" {
                        self.emit(
                            "AX048",
                            p.span,
                            format!("Overly broad capability `cap {}` violates least privilege", c),
                        );
                    }
                    self.cur_fn_caps.insert(c.clone());
                    Some(c.clone())
                }
                _ => None,
            };
            scope.insert(
                p.name.clone(),
                VarInfo {
                    ty: p.ty.clone(),
                    is_mut: matches!(p.ownership, Ownership::MutRef),
                    initialized: true,
                    moved: false,
                    move_count: 0,
                    used: is_cap.is_some(), // handled separately by AX049
                    is_param: true,
                    is_cap,
                    is_tainted: p.ty.is_tainted(),
                    is_secret: p.ty.is_secret(),
                    imm_borrows: 0,
                    mut_borrows: 0,
                    arena_depth: 0,
                    array_len: match &p.ty {
                        TypeExpr::Array(_, n) => *n,
                        _ => None,
                    },
                    is_for_var: false,
                    is_resource: false,
                    resource_closed: false,
                    decl_span: p.span,
                    depth: 0,
                },
            );
        }

        // AX086: pub fn missing pre/post contract
        if f.is_pub && f.pre.is_empty() && f.post.is_empty() && f.name != "main" {
            self.emit(
                "AX086",
                f.span,
                format!("Public function `{}` has no `pre` or `post` contract annotations", f.name),
            );
        }

        // Validate contracts
        self.in_contract = true;
        for pre_e in &f.pre {
            self.cur_fn_pre_text.push_str(&pre_e.fingerprint());
            self.record_div_guards(pre_e);
            if matches!(pre_e.kind, ExprKind::Bool(false)) {
                self.emit("AX081", pre_e.span, "Constant-false `pre false` makes function impossible to call");
            } else if matches!(pre_e.kind, ExprKind::Bool(true)) {
                self.emit("AX083", pre_e.span, "Tautological `pre true` contract has no effect");
            }
            if self.expr_references_ident(pre_e, "ret") {
                self.emit("AX084", pre_e.span, "`ret` cannot be referenced inside a `pre` precondition");
            }
            self.check_contract_idents(pre_e, &scope, false);
            let _ = self.check_expr(pre_e, &mut scope, false);
        }
        for post_e in &f.post {
            if matches!(post_e.kind, ExprKind::Bool(false)) {
                self.emit("AX082", post_e.span, "Constant-false `post false` guarantees contract failure");
            } else if matches!(post_e.kind, ExprKind::Bool(true)) {
                self.emit("AX083", post_e.span, "Tautological `post true` contract has no effect");
            }
            if f.ret_ty != TypeExpr::Unit && !self.expr_references_ident(post_e, "ret") {
                self.emit("AX090", post_e.span, "Postcondition does not reference return value `ret`");
            }
            let mut post_scope = scope.clone();
            post_scope.insert(
                "ret".to_string(),
                VarInfo {
                    ty: f.ret_ty.clone(),
                    is_mut: false,
                    initialized: true,
                    moved: false,
                    move_count: 0,
                    used: true,
                    is_param: false,
                    is_cap: None,
                    is_tainted: f.ret_ty.is_tainted(),
                    is_secret: f.ret_ty.is_secret(),
                    imm_borrows: 0,
                    mut_borrows: 0,
                    arena_depth: 0,
                    array_len: None,
                    is_for_var: false,
                    is_resource: false,
                    resource_closed: false,
                    decl_span: post_e.span,
                    depth: 0,
                },
            );
            self.check_contract_idents(post_e, &post_scope, true);
            let _ = self.check_expr(post_e, &mut post_scope, false);
        }
        for inv_e in &f.inv {
            let _ = self.check_expr(inv_e, &mut scope, false);
        }
        self.in_contract = false;

        // Check body
        let returns = self.check_block(&f.body, &mut scope);

        // AX015: missing return on non-Unit function
        if f.ret_ty != TypeExpr::Unit && !returns && !f.body.stmts.is_empty() {
            // Allow implicit return if last stmt is an expression matching type?
            let last_is_matching_expr = matches!(f.body.stmts.last(), Some(Stmt::Expr { .. }));
            if !last_is_matching_expr {
                self.emit(
                    "AX015",
                    f.span,
                    format!(
                        "Function `{}` declares return type `{}` but not all paths return a value",
                        f.name,
                        f.ret_ty.display()
                    ),
                );
            }
        }

        // AX049: unused capability params
        let declared_caps: Vec<String> = self.cur_fn_caps.iter().cloned().collect();
        for c in declared_caps {
            if !self.cur_fn_used_caps.contains(&c) {
                if let Some(p) = f.params.iter().find(|p| matches!(&p.ty, TypeExpr::Cap(n) if n == &c)) {
                    self.emit(
                        "AX049",
                        p.span,
                        format!("Capability parameter `{}: cap {}` is never used in `{}`", p.name, c, f.name),
                    );
                }
            }
        }

        // AX074: unused declared effects
        if self.cur_fn_has_explicit_eff {
            let decls: Vec<String> = self.cur_fn_declared_effs.iter().cloned().collect();
            for e in decls {
                if e != "pure" && !self.cur_fn_used_effs.contains(&e) {
                    if let Some((_, esp)) = f.effects.as_ref().and_then(|v| v.iter().find(|(n, _)| n == &e)) {
                        self.emit(
                            "AX074",
                            *esp,
                            format!("Declared effect `{}` is never exercised in `{}`", e, f.name),
                        );
                    }
                }
            }
        }

        // AX080: pub fn performs IO without returning Result
        if f.is_pub && !f.ret_ty.is_result() && f.name != "main" {
            let has_io = self.cur_fn_used_effs.iter().any(|e| {
                matches!(e.as_str(), "io.read" | "io.write" | "net" | "proc")
            });
            if has_io {
                self.emit(
                    "AX080",
                    f.span,
                    format!("Public IO function `{}` should return `Result<T, E>`", f.name),
                );
            }
        }

        // AX088: unbounded recursion check
        if self.cur_fn_has_recursion(&f.body, &f.name)
            && f.budget_steps.is_none()
            && !self.cur_fn_has_base_return
        {
            self.emit(
                "AX088",
                f.span,
                format!("Recursive function `{}` lacks a `budget steps` bound or base-case return", f.name),
            );
        }

        // AX099: cyclomatic complexity > 12
        if self.cur_fn_complexity > 12 {
            self.emit(
                "AX099",
                f.span,
                format!(
                    "Function `{}` has cyclomatic complexity {} (max canonical: 12)",
                    f.name, self.cur_fn_complexity
                ),
            );
        }

        // AX105: resources opened without close
        for (vname, info) in &scope {
            if info.is_resource && !info.resource_closed {
                self.emit(
                    "AX105",
                    info.decl_span,
                    format!("Resource `{}` opened without guaranteed `close`", vname),
                );
            }
            // AX114: unused local variable
            if !info.is_param && !info.used && !vname.starts_with('_') && !info.is_for_var {
                self.emit(
                    "AX114",
                    info.decl_span,
                    format!("Unused variable `{}`; prefix with `_` or remove", vname),
                );
            }
        }
    }

    fn check_block(&mut self, block: &Block, scope: &mut HashMap<String, VarInfo>) -> bool {
        let mut terminated = false;
        for (idx, stmt) in block.stmts.iter().enumerate() {
            if terminated {
                let sp = self.stmt_span(stmt);
                self.emit("AX092", sp, "Unreachable statement after `return`, `break`, or `continue`");
                break;
            }
            let stmt_term = self.check_stmt(stmt, scope, idx == block.stmts.len() - 1);
            if stmt_term {
                terminated = true;
            }
        }
        terminated
    }

    fn check_stmt(&mut self, stmt: &Stmt, scope: &mut HashMap<String, VarInfo>, _is_last: bool) -> bool {
        match stmt {
            Stmt::EmptySemi(sp) => {
                self.diags.push(
                    Diagnostic::from_check("AX006", &self.file, *sp, "Redundant empty statement `;`")
                        .with_fix(FixEdit {
                            start: sp.start,
                            end: sp.end,
                            replacement: String::new(),
                            description: "Remove empty semicolon".to_string(),
                        }),
                );
                false
            }
            Stmt::Let { name, is_mut, ty, init, span } => {
                if name != "_" {
                    self.check_snake_casing(name, *span, "variable");
                    self.check_confusing_ident(name, *span);
                }
                // AX116: shadowing
                if name != "_" && scope.contains_key(name) {
                    self.emit("AX116", *span, format!("Variable `{}` shadows an outer binding", name));
                }

                let mut inferred = ty.clone().unwrap_or(TypeExpr::Unknown);
                let mut is_tainted = inferred.is_tainted();
                let mut is_secret = inferred.is_secret();
                let mut array_len = None;
                let mut is_resource = false;
                let mut arena_depth = 0;

                if let Some(init_e) = init {
                    // AX028: arena alloc marker
                    let init_ty = self.check_expr(init_e, scope, false);
                    if self.expr_is_tainted(init_e, scope) {
                        is_tainted = true;
                    }
                    if self.expr_is_secret(init_e, scope) {
                        is_secret = true;
                    }
                    if let ExprKind::Array(xs) = &init_e.kind {
                        array_len = Some(xs.len() as i64);
                    }
                    if self.expr_is_resource_open(init_e) {
                        is_resource = true;
                    }
                    if self.expr_is_alloc(init_e) {
                        arena_depth = self.arena_depth;
                    }
                    // AX021/AX022: handle move if assigning non-copy ident
                    if let ExprKind::Ident(src_name) = &init_e.kind {
                        if let Some(info) = scope.get_mut(src_name) {
                            if !info.ty.is_copy_primitive() && info.ty != TypeExpr::Unknown {
                                if info.moved {
                                    self.emit("AX022", init_e.span, format!("Double move of `{}`", src_name));
                                } else {
                                    info.moved = true;
                                    info.move_count += 1;
                                }
                            }
                        }
                    }
                    // AX013 / AX016: type mismatch between declared & init
                    if let Some(decl_ty) = ty {
                        if init_ty != TypeExpr::Unknown && !self.types_compatible(decl_ty, &init_ty) {
                            if decl_ty.is_numeric_int() && (init_ty.is_numeric_int() || init_ty.is_float())
                                || (decl_ty.is_float() && init_ty.is_numeric_int())
                            {
                                self.emit(
                                    "AX016",
                                    init_e.span,
                                    format!(
                                        "Implicit conversion from `{}` to `{}` is forbidden; use `cast<{}>(...)`",
                                        init_ty.display(),
                                        decl_ty.display(),
                                        decl_ty.display()
                                    ),
                                );
                            } else {
                                self.emit(
                                    "AX013",
                                    init_e.span,
                                    format!(
                                        "Type mismatch: cannot assign `{}` to `{}`",
                                        init_ty.display(),
                                        decl_ty.display()
                                    ),
                                );
                            }
                        }
                        inferred = decl_ty.clone();
                    } else {
                        inferred = init_ty;
                    }

                    // AX024 / AX025: borrow tracking
                    if let ExprKind::Unary { op: UnOp::Ref, expr: inner } = &init_e.kind {
                        if let ExprKind::Ident(bname) = &inner.kind {
                            if let Some(info) = scope.get_mut(bname) {
                                if info.mut_borrows > 0 {
                                    self.emit("AX024", init_e.span, format!("Cannot immutably borrow `{}` while mutably borrowed", bname));
                                }
                                info.imm_borrows += 1;
                            }
                        }
                    } else if let ExprKind::Unary { op: UnOp::MutRef, expr: inner } = &init_e.kind {
                        if let ExprKind::Ident(bname) = &inner.kind {
                            if let Some(info) = scope.get_mut(bname) {
                                if info.imm_borrows > 0 {
                                    self.emit("AX024", init_e.span, format!("Cannot mutably borrow `{}` while immutably borrowed", bname));
                                }
                                if info.mut_borrows > 0 {
                                    self.emit("AX025", init_e.span, format!("Multiple mutable borrows of `{}`", bname));
                                }
                                info.mut_borrows += 1;
                            }
                        }
                    }
                }

                // AX069: weak JWT/HMAC key literal
                let lname = name.to_ascii_lowercase();
                if (lname.contains("jwt") || lname.contains("hmac") || lname.contains("signing_key"))
                    && init.is_some()
                {
                    if let Some(Expr { kind: ExprKind::Str(s), span }) = init {
                        if s.len() < 32 {
                            self.emit(
                                "AX069",
                                *span,
                                format!("Signing key `{}` literal is only {} bytes (minimum: 32)", name, s.len()),
                            );
                        }
                    }
                }

                // AX061: hardcoded secret variable
                if let Some(Expr { kind: ExprKind::Str(s), span }) = init {
                    self.check_secret_literal(name, s, *span);
                }

                // AX068: permissive CORS wildcard
                if lname.contains("cors") || lname.contains("origin") {
                    if let Some(Expr { kind: ExprKind::Str(s), span }) = init {
                        if s.trim() == "*" {
                            self.emit("AX068", *span, "Overly permissive CORS wildcard `\"*\"` detected");
                        }
                    }
                }

                // AX067: disabled TLS verify
                if lname.contains("tls_verify") || lname.contains("verify_tls") || lname.contains("insecure_skip_verify") {
                    if let Some(Expr { kind: ExprKind::Bool(b), span }) = init {
                        if (lname.contains("skip") && *b) || (!lname.contains("skip") && !*b) {
                            self.emit("AX067", *span, "TLS certificate verification is disabled");
                        }
                    }
                }

                if name != "_" {
                    scope.insert(
                        name.clone(),
                        VarInfo {
                            ty: inferred,
                            is_mut: *is_mut,
                            initialized: init.is_some(),
                            moved: false,
                            move_count: 0,
                            used: false,
                            is_param: false,
                            is_cap: None,
                            is_tainted,
                            is_secret,
                            imm_borrows: 0,
                            mut_borrows: 0,
                            arena_depth,
                            array_len,
                            is_for_var: false,
                            is_resource,
                            resource_closed: false,
                            decl_span: *span,
                            depth: self.nesting_depth,
                        },
                    );
                }
                false
            }
            Stmt::Assign { target, value, span } => {
                let val_ty = self.check_expr(value, scope, false);
                let val_tainted = self.expr_is_tainted(value, scope);
                if let ExprKind::Ident(name) = &target.kind {
                    if let Some(info) = scope.get_mut(name) {
                        info.used = true;
                        // AX096: mutating for-loop variable
                        if info.is_for_var {
                            self.emit("AX096", *span, format!("Cannot manually mutate `for` loop variable `{}`", name));
                        } else if !info.is_mut {
                            // AX023: write to immutable binding
                            let decl_sp = info.decl_span;
                            self.diags.push(
                                Diagnostic::from_check(
                                    "AX023",
                                    &self.file,
                                    *span,
                                    format!("Cannot assign to immutable variable `{}`", name),
                                )
                                .with_fix(FixEdit {
                                    start: decl_sp.start + 4.min(decl_sp.end.saturating_sub(decl_sp.start)),
                                    end: decl_sp.start + 4.min(decl_sp.end.saturating_sub(decl_sp.start)),
                                    replacement: "mut ".to_string(),
                                    description: format!("Mark `{}` as `let mut`", name),
                                }),
                            );
                        }
                        if val_ty != TypeExpr::Unknown && info.ty != TypeExpr::Unknown
                            && !self.types_compatible(&info.ty, &val_ty)
                        {
                            self.emit(
                                "AX013",
                                value.span,
                                format!("Cannot assign `{}` to `{}` of type `{}`", val_ty.display(), name, info.ty.display()),
                            );
                        }
                        info.initialized = true;
                        info.moved = false;
                        if val_tainted {
                            info.is_tainted = true;
                        }
                    } else {
                        self.emit("AX011", target.span, format!("Undefined variable `{}`", name));
                    }
                } else {
                    let _ = self.check_expr(target, scope, false);
                }
                false
            }
            Stmt::Return { value, span } => {
                if let Some(v) = value {
                    // AX009: redundant parens around return value
                    if matches!(v.kind, ExprKind::Group(_)) {
                        self.emit("AX009", v.span, "Redundant parentheses around return value");
                    }
                    // AX026: returning reference to local variable
                    if let ExprKind::Unary { op: UnOp::Ref | UnOp::MutRef, expr: inner } = &v.kind {
                        if let ExprKind::Ident(n) = &inner.kind {
                            if scope.get(n).map(|i| !i.is_param).unwrap_or(false) {
                                self.emit("AX026", v.span, format!("Returning reference to local variable `{}` creates a dangling pointer", n));
                            }
                        }
                    }
                    // AX028: arena escape
                    if let ExprKind::Ident(n) = &v.kind {
                        if let Some(info) = scope.get(n) {
                            if info.arena_depth > 0 {
                                self.emit("AX028", v.span, format!("Arena-allocated value `{}` escapes its `arena` block", n));
                            }
                        }
                    }
                    // AX062: returning Secret in error
                    if self.expr_is_secret(v, scope) && self.cur_fn_ret.is_result() {
                        if let ExprKind::Call { callee, .. } = &v.kind {
                            if matches!(&callee.kind, ExprKind::Ident(n) if n == "Err") {
                                self.emit("AX062", v.span, "Potential secret leakage in `Err(...)` return value");
                            }
                        }
                    }
                    let ret_ty = self.check_expr(v, scope, false);
                    if self.cur_fn_ret != TypeExpr::Unknown
                        && ret_ty != TypeExpr::Unknown
                        && !self.types_compatible(&self.cur_fn_ret, &ret_ty)
                    {
                        self.emit(
                            "AX015",
                            *span,
                            format!(
                                "Return type mismatch: expected `{}`, found `{}`",
                                self.cur_fn_ret.display(),
                                ret_ty.display()
                            ),
                        );
                    }
                } else if self.cur_fn_ret != TypeExpr::Unit && self.cur_fn_ret != TypeExpr::Unknown {
                    self.emit(
                        "AX015",
                        *span,
                        format!("Missing return value for function returning `{}`", self.cur_fn_ret.display()),
                    );
                }
                if self.nesting_depth > 0 {
                    self.cur_fn_has_base_return = true;
                }
                true
            }
            Stmt::Break { span } => {
                if self.loop_depth == 0 {
                    self.emit("AX097", *span, "`break` used outside of a loop");
                }
                true
            }
            Stmt::Continue { span } => {
                if self.loop_depth == 0 {
                    self.emit("AX097", *span, "`continue` used outside of a loop");
                }
                true
            }
            Stmt::Assert { cond, .. } => {
                if matches!(cond.kind, ExprKind::Bool(false)) {
                    self.emit("AX089", cond.span, "`assert false` always fails at runtime");
                } else if matches!(cond.kind, ExprKind::Bool(true)) {
                    self.emit("AX083", cond.span, "Tautological `assert true` proves nothing");
                }
                let _ = self.check_expr(cond, scope, false);
                false
            }
            Stmt::If { cond, then_block, else_block, span } => {
                self.cur_fn_complexity += 1;
                let cty = self.check_expr(cond, scope, false);
                if cty != TypeExpr::Unknown && cty != TypeExpr::Named("bool".to_string()) {
                    self.emit("AX017", cond.span, format!("`if` condition must be `bool`, found `{}`", cty.display()));
                }
                self.record_div_guards(cond);

                // AX005: empty then block
                if then_block.stmts.is_empty() {
                    self.emit("AX005", then_block.span, "Empty `if` block body");
                }
                self.enter_nesting(*span);
                let mut then_scope = scope.clone();
                let t_ret = self.check_block(then_block, &mut then_scope);
                self.sync_usage_back(scope, &then_scope);

                let e_ret = if let Some(eb) = else_block {
                    if eb.stmts.is_empty() {
                        self.emit("AX005", eb.span, "Empty `else` block body");
                    }
                    // AX120: duplicate identical branches
                    if !then_block.stmts.is_empty()
                        && then_block.fingerprint() == eb.fingerprint()
                    {
                        self.emit("AX120", *span, "Identical `if` and `else` branch bodies (likely AI copy-paste bug)");
                    }
                    let mut else_scope = scope.clone();
                    let r = self.check_block(eb, &mut else_scope);
                    self.sync_usage_back(scope, &else_scope);
                    r
                } else {
                    false
                };
                self.nesting_depth = self.nesting_depth.saturating_sub(1);
                t_ret && e_ret
            }
            Stmt::While { cond, body, span } => {
                self.cur_fn_complexity += 1;
                let prev_lc = self.in_loop_cond;
                self.in_loop_cond = true;
                let cty = self.check_expr(cond, scope, false);
                self.in_loop_cond = prev_lc;

                if cty != TypeExpr::Unknown && cty != TypeExpr::Named("bool".to_string()) {
                    self.emit("AX017", cond.span, format!("`while` condition must be `bool`, found `{}`", cty.display()));
                }
                // AX108: busy-wait spin loop
                if body.stmts.is_empty() {
                    self.emit("AX108", *span, "Empty `while` body forms a busy-wait spin loop");
                    self.emit("AX005", body.span, "Empty `while` block body");
                }
                // AX095: infinite loop while true without break/return
                if matches!(cond.kind, ExprKind::Bool(true)) && !self.block_has_exit(body) {
                    self.emit("AX095", *span, "`while true` loop has no `break` or `return`");
                }

                self.enter_nesting(*span);
                self.loop_depth += 1;
                let _ = self.check_block(body, scope);
                self.loop_depth -= 1;
                self.nesting_depth = self.nesting_depth.saturating_sub(1);
                false
            }
            Stmt::For { var, start, end, body, span } => {
                self.cur_fn_complexity += 1;
                let _ = self.check_expr(start, scope, false);
                let _ = self.check_expr(end, scope, false);

                // AX087: budget steps vs static loop bound
                if let (Some(budget), ExprKind::Int(s, _), ExprKind::Int(e, _)) =
                    (self.cur_fn_budget_steps, &start.kind, &end.kind)
                {
                    let iters = (e - s).max(0);
                    if iters > budget {
                        self.emit(
                            "AX087",
                            *span,
                            format!("Static loop count {} exceeds `budget steps {}`", iters, budget),
                        );
                    }
                }
                if body.stmts.is_empty() {
                    self.emit("AX005", body.span, "Empty `for` block body");
                }

                self.enter_nesting(*span);
                self.loop_depth += 1;
                let saved = scope.insert(
                    var.clone(),
                    VarInfo {
                        ty: TypeExpr::Named("i64".to_string()),
                        is_mut: false,
                        initialized: true,
                        moved: false,
                        move_count: 0,
                        used: true,
                        is_param: false,
                        is_cap: None,
                        is_tainted: false,
                        is_secret: false,
                        imm_borrows: 0,
                        mut_borrows: 0,
                        arena_depth: 0,
                        array_len: None,
                        is_for_var: true,
                        is_resource: false,
                        resource_closed: false,
                        decl_span: *span,
                        depth: self.nesting_depth,
                    },
                );
                let _ = self.check_block(body, scope);
                if let Some(prev) = saved {
                    scope.insert(var.clone(), prev);
                } else {
                    scope.remove(var);
                }
                self.loop_depth -= 1;
                self.nesting_depth = self.nesting_depth.saturating_sub(1);
                false
            }
            Stmt::ForEach { var, iter, body, span } => {
                self.cur_fn_complexity += 1;
                let iter_ty = self.check_expr(iter, scope, false);
                // AX103: nondeterministic HashMap iteration
                let iter_name = iter_ty.display();
                if iter_name.contains("HashMap") || iter_name.contains("HashSet") {
                    self.emit(
                        "AX103",
                        iter.span,
                        "Iterating over unordered `HashMap`/`HashSet` is nondeterministic; use `OrderedMap`",
                    );
                }
                self.enter_nesting(*span);
                self.loop_depth += 1;
                scope.insert(
                    var.clone(),
                    VarInfo {
                        ty: TypeExpr::Unknown,
                        is_mut: false,
                        initialized: true,
                        moved: false,
                        move_count: 0,
                        used: true,
                        is_param: false,
                        is_cap: None,
                        is_tainted: false,
                        is_secret: false,
                        imm_borrows: 0,
                        mut_borrows: 0,
                        arena_depth: 0,
                        array_len: None,
                        is_for_var: true,
                        is_resource: false,
                        resource_closed: false,
                        decl_span: *span,
                        depth: self.nesting_depth,
                    },
                );
                let _ = self.check_block(body, scope);
                scope.remove(var);
                self.loop_depth -= 1;
                self.nesting_depth = self.nesting_depth.saturating_sub(1);
                false
            }
            Stmt::Arena { body, span } => {
                self.arena_depth += 1;
                let ret = self.check_block(body, scope);
                // Check if any arena-allocated var is retained after arena ends
                for (n, info) in scope.iter() {
                    if info.arena_depth == self.arena_depth && info.depth < self.nesting_depth && info.used {
                        self.emit("AX028", *span, format!("Arena value `{}` may escape `arena` block", n));
                    }
                }
                self.arena_depth -= 1;
                ret
            }
            Stmt::Unsafe { body, span } => {
                // AX027: unsafe without #[audit_unsafe]
                if !self.cur_fn_attrs.contains("audit_unsafe") {
                    self.emit(
                        "AX027",
                        *span,
                        "`unsafe` block requires `#[audit_unsafe]` annotation with justification",
                    );
                }
                self.check_block(body, scope)
            }
            Stmt::Spawn { body, .. } => {
                let prev = self.in_spawn;
                self.in_spawn = true;
                let _ = self.check_block(body, scope);
                self.in_spawn = prev;
                false
            }
            Stmt::Match { expr, arms, span } => {
                self.cur_fn_complexity += arms.len().saturating_sub(1);
                self.check_match(expr, arms, *span, scope);
                false
            }
            Stmt::Expr { expr, span } => {
                let ty = self.check_expr(expr, scope, false);
                // AX091: ignored Result return value
                if ty.is_result() {
                    self.emit(
                        "AX091",
                        *span,
                        "Ignored `Result<T, E>` value; handle with `match` or `?`",
                    );
                }
                false
            }
        }
    }

    fn check_match(&mut self, expr: &Expr, arms: &[MatchArm], span: Span, scope: &mut HashMap<String, VarInfo>) {
        let ty = self.check_expr(expr, scope, false);

        // AX098: empty or single trivial wildcard match
        if arms.is_empty()
            || (arms.len() == 1 && matches!(arms[0].pattern, Pattern::Wildcard))
        {
            self.emit("AX098", span, "Empty or single-wildcard `match` expression");
        }

        let mut seen_patterns: HashSet<String> = HashSet::new();
        let mut has_wildcard = false;
        let mut has_true = false;
        let mut has_false = false;
        let mut has_some = false;
        let mut has_none = false;
        let mut has_ok = false;
        let mut has_err = false;
        let mut covered_variants: HashSet<String> = HashSet::new();
        let mut arm_prints: Vec<String> = Vec::new();

        for arm in arms {
            // AX094: duplicate match arm
            let key = arm.pattern.key();
            if arm.guard.is_none() && !seen_patterns.insert(key.clone()) {
                self.emit("AX094", arm.span, format!("Duplicate `match` arm pattern `{}`", key));
            }
            match &arm.pattern {
                Pattern::Wildcard => has_wildcard = true,
                Pattern::Bool(true) => has_true = true,
                Pattern::Bool(false) => has_false = true,
                Pattern::Variant { name, .. } => {
                    let short = name.rsplit("::").next().unwrap_or(name);
                    match short {
                        "Some" => has_some = true,
                        "None" => has_none = true,
                        "Ok" => has_ok = true,
                        "Err" => {
                            has_err = true;
                            // AX100: swallowed error
                            if arm.body.stmts.is_empty() {
                                self.emit("AX100", arm.span, "Empty `Err(...)` match arm silently swallows error");
                            }
                        }
                        other => { covered_variants.insert(other.to_string()); }
                    }
                }
                Pattern::Ident(n) => {
                    if n == "None" { has_none = true; }
                }
                _ => {}
            }

            if let Some(g) = &arm.guard {
                let prev = self.in_guard;
                self.in_guard = true;
                let _ = self.check_expr(g, scope, false);
                self.in_guard = prev;
            }

            let mut arm_scope = scope.clone();
            if let Pattern::Variant { binding: Some(b), .. } = &arm.pattern {
                if b != "_" {
                    arm_scope.insert(
                        b.clone(),
                        VarInfo {
                            ty: TypeExpr::Unknown,
                            is_mut: false,
                            initialized: true,
                            moved: false,
                            move_count: 0,
                            used: false,
                            is_param: false,
                            is_cap: None,
                            is_tainted: false,
                            is_secret: false,
                            imm_borrows: 0,
                            mut_borrows: 0,
                            arena_depth: 0,
                            array_len: None,
                            is_for_var: false,
                            is_resource: false,
                            resource_closed: false,
                            decl_span: arm.span,
                            depth: self.nesting_depth + 1,
                        },
                    );
                }
            }
            let _ = self.check_block(&arm.body, &mut arm_scope);
            self.sync_usage_back(scope, &arm_scope);

            let fp = arm.body.fingerprint();
            if !fp.is_empty() && arm_prints.contains(&fp) && arms.len() >= 2 {
                self.emit("AX120", arm.span, "Duplicate identical `match` arm body");
            }
            arm_prints.push(fp);
        }

        // AX093: non-exhaustive match
        if !has_wildcard {
            if ty == TypeExpr::Named("bool".to_string()) && !(has_true && has_false) {
                self.emit("AX093", span, "Non-exhaustive `match` on `bool` (missing `true` or `false` arm)");
            } else if ty.is_option() && !(has_some && has_none) {
                self.emit("AX093", span, "Non-exhaustive `match` on `Option` (missing `Some` or `None` arm)");
            } else if ty.is_result() && !(has_ok && has_err) {
                self.emit("AX093", span, "Non-exhaustive `match` on `Result` (missing `Ok` or `Err` arm)");
            } else if let TypeExpr::Named(ename) = &ty {
                if let Some(edef) = self.enums.get(ename).cloned() {
                    let missing: Vec<String> = edef
                        .variants
                        .iter()
                        .filter(|v| !covered_variants.contains(&v.name))
                        .map(|v| v.name.clone())
                        .collect();
                    if !missing.is_empty() {
                        self.emit(
                            "AX093",
                            span,
                            format!("Non-exhaustive `match` on enum `{}`; missing: {}", ename, missing.join(", ")),
                        );
                    }
                }
            }
        }
    }

    fn check_expr(&mut self, expr: &Expr, scope: &mut HashMap<String, VarInfo>, is_const_ctx: bool) -> TypeExpr {
        match &expr.kind {
            ExprKind::Int(v, raw) => {
                // AX070: world-writable file perm literal
                if matches!(raw.as_str(), "0o777" | "0o666" | "777" | "666") && self.cur_fn_name.contains("chmod")
                    || matches!(raw.as_str(), "0o777" | "0o666")
                {
                    self.emit("AX070", expr.span, format!("World-writable permission literal `{}`", raw));
                }
                // AX117: magic numeric literal (>10 outside const/test)
                if !is_const_ctx && !self.cur_fn_is_test && v.abs() > 10 && !matches!(*v, 100 | 1000) {
                    self.emit("AX117", expr.span, format!("Magic numeric literal `{}`; consider naming a `const`", raw));
                }
                TypeExpr::Named("i64".to_string())
            }
            ExprKind::Float(_, _) => TypeExpr::Named("f64".to_string()),
            ExprKind::Str(s) => {
                // AX060: ReDoS regex literal
                if s.contains("(+)+") || s.contains("(a+)+") || s.contains("(.*)*") || s.contains("(.+)+")
                    || s.contains("(\\w+)+") || s.contains("([a-z]+)+")
                {
                    self.emit("AX060", expr.span, "Potential ReDoS catastrophic backtracking regex pattern");
                }
                TypeExpr::Named("Str".to_string())
            }
            ExprKind::Char(_) => TypeExpr::Named("char".to_string()),
            ExprKind::Bool(_) => TypeExpr::Named("bool".to_string()),
            ExprKind::Unit => TypeExpr::Unit,
            ExprKind::Ident(name) => {
                // AX018: forbidden null/nil/undefined
                if matches!(name.as_str(), "null" | "nil" | "undefined") {
                    self.emit(
                        "AX018",
                        expr.span,
                        format!("`{}` is forbidden in Axiom; use `Option<T>` (`Some`/`None`)", name),
                    );
                    return TypeExpr::Unknown;
                }
                if name == "None" {
                    return TypeExpr::Generic("Option".to_string(), vec![TypeExpr::Unknown]);
                }
                if let Some(info) = scope.get_mut(name) {
                    info.used = true;
                    // AX101: mutable capture inside spawn
                    if self.in_spawn && info.is_mut && !info.ty.is_copy_primitive() {
                        self.emit("AX101", expr.span, format!("Mutable binding `{}` captured inside `spawn` risks data race", name));
                    }
                    // AX030: uninitialized variable read
                    if !info.initialized {
                        self.emit("AX030", expr.span, format!("Variable `{}` read before initialization", name));
                    }
                    // AX021: use after move
                    if info.moved {
                        self.emit("AX021", expr.span, format!("Use of moved value `{}`", name));
                    }
                    if let Some(cap) = &info.is_cap {
                        self.cur_fn_used_caps.insert(cap.clone());
                    }
                    info.ty.clone()
                } else if let Some(cty) = self.consts.get(name) {
                    cty.clone()
                } else if self.fns.contains_key(name) || self.structs.contains_key(name) || self.enums.contains_key(name) {
                    TypeExpr::Named(name.clone())
                } else if matches!(name.as_str(), "io" | "fs" | "net" | "http" | "sql" | "proc" | "env" | "log" | "crypto" | "rand" | "clock" | "math" | "html" | "str" | "vec" | "mutex") {
                    self.used_imports.insert(name.clone());
                    TypeExpr::Named(name.clone())
                } else {
                    self.used_imports.insert(name.clone());
                    if !self.in_contract {
                        self.emit("AX011", expr.span, format!("Undefined identifier `{}`", name));
                    }
                    TypeExpr::Unknown
                }
            }
            ExprKind::Array(elems) => {
                let mut elem_ty = TypeExpr::Unknown;
                for e in elems {
                    let t = self.check_expr(e, scope, is_const_ctx);
                    if elem_ty == TypeExpr::Unknown {
                        elem_ty = t;
                    }
                }
                TypeExpr::Array(Box::new(elem_ty), Some(elems.len() as i64))
            }
            ExprKind::Group(inner) => {
                // AX009: redundant parens around literal or ident
                if matches!(inner.kind, ExprKind::Int(..) | ExprKind::Float(..) | ExprKind::Bool(_) | ExprKind::Ident(_)) {
                    self.emit("AX009", expr.span, "Redundant parentheses around single literal or identifier");
                }
                self.check_expr(inner, scope, is_const_ctx)
            }
            ExprKind::Unary { op, expr: inner } => {
                let t = self.check_expr(inner, scope, is_const_ctx);
                match op {
                    UnOp::Not => {
                        if t != TypeExpr::Unknown && t != TypeExpr::Named("bool".to_string()) {
                            self.emit("AX017", inner.span, "Unary `!` requires a `bool` operand");
                        }
                        TypeExpr::Named("bool".to_string())
                    }
                    UnOp::Neg => t,
                    UnOp::BitNot => {
                        if t.is_signed_int() {
                            self.emit("AX040", expr.span, "Bitwise `~` on signed integer; use unsigned type");
                        }
                        t
                    }
                    UnOp::Ref => TypeExpr::Ref(Box::new(t), false),
                    UnOp::MutRef => TypeExpr::Ref(Box::new(t), true),
                    UnOp::Own => t,
                }
            }
            ExprKind::Binary { op, lhs, rhs } => {
                // AX004: ambiguous mixed precedence without explicit parens
                self.check_ambiguous_precedence(*op, lhs, rhs, expr.span);

                let lty = self.check_expr(lhs, scope, is_const_ctx);
                let rty = self.check_expr(rhs, scope, is_const_ctx);

                // AX031: div/mod by zero
                if matches!(op, BinOp::Div | BinOp::Rem) {
                    if let ExprKind::Int(0, _) = rhs.kind {
                        self.emit("AX031", rhs.span, "Division or modulo by literal zero");
                    } else if let ExprKind::Float(f, _) = rhs.kind {
                        if f == 0.0 {
                            self.emit("AX031", rhs.span, "Floating-point division by zero");
                        }
                    } else if let ExprKind::Ident(dname) = &rhs.kind {
                        // AX085: division by parameter without pre guard
                        if self.cur_fn_param_names.contains(dname) && !self.cur_fn_has_div_guard.contains(dname) {
                            self.emit(
                                "AX085",
                                expr.span,
                                format!("Division by parameter `{}` without `pre {} != 0` or zero check", dname, dname),
                            );
                        }
                    }
                    // AX037: int division truncation info
                    if lty.is_numeric_int() && rty.is_numeric_int() && matches!(op, BinOp::Div) {
                        self.emit("AX037", expr.span, "Integer division truncates fractional remainder");
                    }
                    // AX038: float div without finite check
                    if (lty.is_float() || rty.is_float()) && !matches!(rhs.kind, ExprKind::Float(f, _) if f != 0.0) {
                        self.emit("AX038", expr.span, "Floating-point division lacks finite/non-zero guard");
                    }
                }

                // AX032: constant integer overflow
                if let (ExprKind::Int(a, _), ExprKind::Int(b, _)) = (&lhs.kind, &rhs.kind) {
                    let overflow = match op {
                        BinOp::Add => a.checked_add(*b).is_none(),
                        BinOp::Sub => a.checked_sub(*b).is_none(),
                        BinOp::Mul => a.checked_mul(*b).is_none(),
                        _ => false,
                    };
                    if overflow {
                        self.emit("AX032", expr.span, format!("Constant arithmetic `{} {} {}` overflows i64", a, op.as_str(), b));
                    }
                }

                // AX033: invalid bit shift
                if matches!(op, BinOp::Shl | BinOp::Shr) {
                    if let ExprKind::Int(s, _) = rhs.kind {
                        if !(0..64).contains(&s) {
                            self.emit("AX033", rhs.span, format!("Shift amount `{}` is outside valid range `0..64`", s));
                        }
                    }
                }

                // AX040: bitwise on signed int
                if op.is_bitwise() && (lty.is_signed_int() || rty.is_signed_int()) {
                    // Only flag explicit non-literal signed or literal negative
                    let lit_pair = matches!((&lhs.kind, &rhs.kind), (ExprKind::Int(a, _), ExprKind::Int(b, _)) if *a >= 0 && *b >= 0);
                    if !lit_pair {
                        self.emit("AX040", expr.span, format!("Bitwise `{}` on signed integer type", op.as_str()));
                    }
                }

                // AX036: floating point equality
                if matches!(op, BinOp::Eq | BinOp::Ne) && (lty.is_float() || rty.is_float()) {
                    self.emit("AX036", expr.span, "Direct equality comparison on floats; use `approx_eq(a, b, eps)`");
                }

                // AX063: non-constant-time secret compare
                if matches!(op, BinOp::Eq | BinOp::Ne)
                    && (self.expr_is_secret(lhs, scope) || self.expr_is_secret(rhs, scope))
                {
                    self.emit("AX063", expr.span, "Comparing `Secret<T>` with `==`/`!=` exposes timing side channel; use `crypto.const_eq`");
                }

                // AX058 / AX059: SQL or shell string concatenation
                if matches!(op, BinOp::Add) {
                    if let ExprKind::Str(s) = &lhs.kind {
                        let up = s.to_ascii_uppercase();
                        if up.contains("SELECT ") || up.contains("INSERT ") || up.contains("DELETE ")
                            || up.contains("UPDATE ") || up.contains("DROP ")
                        {
                            self.emit("AX058", expr.span, "SQL query built via string concatenation; use parameterized queries");
                        }
                        if s.starts_with("sh -c ") || s.starts_with("bash -c ") || s.starts_with("cmd /c ") {
                            self.emit("AX059", expr.span, "Shell command built via string concatenation; pass argv array");
                        }
                    }
                }

                // AX020: incompatible binary operand types
                if lty != TypeExpr::Unknown && rty != TypeExpr::Unknown {
                    if (lty.is_numeric_int() && rty.is_float()) || (lty.is_float() && rty.is_numeric_int()) {
                        self.emit(
                            "AX020",
                            expr.span,
                            format!("Cannot apply `{}` to `{}` and `{}`; cast explicitly", op.as_str(), lty.display(), rty.display()),
                        );
                    } else if matches!(op, BinOp::And | BinOp::Or)
                        && (lty != TypeExpr::Named("bool".to_string()) || rty != TypeExpr::Named("bool".to_string()))
                    {
                        self.emit("AX017", expr.span, format!("Logical `{}` requires `bool` operands", op.as_str()));
                    } else if op.is_arith()
                        && (lty == TypeExpr::Named("bool".to_string()) || rty == TypeExpr::Named("bool".to_string()))
                    {
                        self.emit("AX020", expr.span, "Cannot perform arithmetic on `bool`");
                    }
                }

                if op.is_cmp() || matches!(op, BinOp::And | BinOp::Or) {
                    TypeExpr::Named("bool".to_string())
                } else {
                    if lty != TypeExpr::Unknown { lty } else { rty }
                }
            }
            ExprKind::Call { callee, args } => self.check_call(callee, args, expr.span, scope),
            ExprKind::Field { object, field } => {
                // AX019: property access check
                let obj_ty = self.check_expr(object, scope, is_const_ctx);
                if let TypeExpr::Named(sname) = &obj_ty {
                    if let Some(st) = self.structs.get(sname) {
                        if let Some(fd) = st.fields.iter().find(|f| &f.name == field) {
                            return fd.ty.clone();
                        }
                    }
                }
                TypeExpr::Unknown
            }
            ExprKind::Index { object, index } => {
                let _ = self.check_expr(object, scope, is_const_ctx);
                let _ = self.check_expr(index, scope, is_const_ctx);
                // AX034: constant array index out of bounds
                if let ExprKind::Int(i, _) = index.kind {
                    if i < 0 {
                        self.emit("AX034", index.span, format!("Negative array index `{}` is out of bounds", i));
                    } else if let ExprKind::Ident(arr_name) = &object.kind {
                        if let Some(info) = scope.get(arr_name) {
                            if let Some(len) = info.array_len {
                                if i >= len {
                                    self.emit(
                                        "AX034",
                                        index.span,
                                        format!("Array index `{}` out of bounds for `{}` of length {}", i, arr_name, len),
                                    );
                                }
                            }
                        }
                    }
                }
                TypeExpr::Unknown
            }
            ExprKind::StructLit { name, fields } => {
                let mut ret_ty = TypeExpr::Named(name.clone());
                for (fname, fval) in fields {
                    let _ = self.check_expr(fval, scope, is_const_ctx);
                    // AX067: tls_verify: false inside struct literal
                    if (fname == "tls_verify" || fname == "verify_tls")
                        && matches!(fval.kind, ExprKind::Bool(false))
                    {
                        self.emit("AX067", fval.span, "TLS certificate verification disabled (`tls_verify: false`)");
                    }
                    if fname == "insecure_skip_verify" && matches!(fval.kind, ExprKind::Bool(true)) {
                        self.emit("AX067", fval.span, "TLS certificate verification disabled (`insecure_skip_verify: true`)");
                    }
                    if fname == "cors" || fname == "allow_origin" {
                        if let ExprKind::Str(s) = &fval.kind {
                            if s.trim() == "*" {
                                self.emit("AX068", fval.span, "Overly permissive CORS wildcard `\"*\"`");
                            }
                        }
                    }
                }
                if !self.structs.contains_key(name) {
                    ret_ty = TypeExpr::Named(name.clone());
                }
                ret_ty
            }
            ExprKind::Cast { target, expr: inner } => {
                let from_ty = self.check_expr(inner, scope, is_const_ctx);
                // AX035: signed-to-unsigned cast warning
                if from_ty.is_signed_int() && target.is_unsigned_int() {
                    self.emit(
                        "AX035",
                        expr.span,
                        format!("Cast from signed `{}` to unsigned `{}` may wrap negative values", from_ty.display(), target.display()),
                    );
                }
                target.clone()
            }
            ExprKind::Try(inner) => {
                let t = self.check_expr(inner, scope, is_const_ctx);
                if let TypeExpr::Generic(n, args) = t {
                    if (n == "Result" || n == "Option") && !args.is_empty() {
                        return args[0].clone();
                    }
                }
                TypeExpr::Unknown
            }
            ExprKind::Match { expr: target, arms } => {
                self.check_match(target, arms, expr.span, scope);
                TypeExpr::Unknown
            }
            ExprKind::IfExpr { cond, then_expr, else_expr } => {
                let cty = self.check_expr(cond, scope, is_const_ctx);
                if cty != TypeExpr::Unknown && cty != TypeExpr::Named("bool".to_string()) {
                    self.emit("AX017", cond.span, "`if` condition must be `bool`");
                }
                let t1 = self.check_expr(then_expr, scope, is_const_ctx);
                let _ = self.check_expr(else_expr, scope, is_const_ctx);
                if then_expr.fingerprint() == else_expr.fingerprint() {
                    self.emit("AX120", expr.span, "Identical `if` and `else` expression branches");
                }
                t1
            }
        }
    }

    fn check_call(&mut self, callee: &Expr, args: &[Expr], span: Span, scope: &mut HashMap<String, VarInfo>) -> TypeExpr {
        // Resolve callee path string e.g. "sql.query" or "foo"
        let full_name = self.expr_to_path(callee);
        let short_name = full_name.rsplit('.').next().unwrap_or(&full_name);

        // AX029: aliased mutable arguments
        let mut mut_arg_names: HashSet<String> = HashSet::new();
        for a in args {
            if let ExprKind::Unary { op: UnOp::MutRef, expr: inner } = &a.kind {
                if let ExprKind::Ident(n) = &inner.kind {
                    if !mut_arg_names.insert(n.clone()) {
                        self.emit("AX029", a.span, format!("Mutable binding `{}` aliased across multiple call arguments", n));
                    }
                }
            }
        }

        // AX019: .unwrap() forbidden
        if short_name == "unwrap" {
            self.emit("AX019", span, "Unchecked `.unwrap()` can panic; use `match` or `?`");
        }

        // AX057: dynamic eval forbidden
        if matches!(short_name, "eval" | "exec_code" | "compile_str") {
            self.emit("AX057", span, format!("Dynamic code execution `{}` is forbidden for security", full_name));
        }

        // AX064: weak hashes
        if matches!(short_name, "md5" | "sha1" | "crc32") || matches!(full_name.as_str(), "crypto.md5" | "crypto.sha1") {
            self.emit("AX064", span, format!("Weak hash algorithm `{}` is broken; use `sha256` or `argon2id`", full_name));
        }

        // AX065: weak ciphers
        if matches!(short_name, "des" | "rc4" | "aes_ecb" | "ecb_encrypt") {
            self.emit("AX065", span, format!("Weak cipher/mode `{}` is insecure; use `aes_gcm` or `chacha20_poly1305`", full_name));
        }

        // AX066: insecure RNG in crypto context
        if (full_name == "rand.fast" || short_name == "math_rand")
            && (self.cur_fn_name.contains("token") || self.cur_fn_name.contains("key") || self.cur_fn_name.contains("secret") || self.cur_fn_name.contains("auth"))
        {
            self.emit("AX066", span, "Non-cryptographic PRNG used in security/token context; use `crypto.rand_bytes`");
        }

        // AX039: negative allocation size
        if matches!(full_name.as_str(), "vec.with_cap" | "array.alloc" | "alloc.bytes") {
            if let Some(Expr { kind: ExprKind::Unary { op: UnOp::Neg, .. } | ExprKind::Int(-1000000..=-1, _), span: asp }) = args.first() {
                self.emit("AX039", *asp, "Negative allocation size is invalid");
            }
            if self.cur_fn_budget_alloc == Some(0) {
                self.emit("AX104", span, "Heap allocation inside `budget alloc 0` function");
            }
        }
        if (short_name == "push" || full_name == "vec.push") && self.loop_depth > 0 && self.cur_fn_budget_alloc.is_none() {
            self.emit("AX107", span, "Unbounded `push` inside loop without `budget alloc` annotation");
        }
        if matches!(short_name, "alloc" | "new_vec") && self.cur_fn_budget_alloc == Some(0) {
            self.emit("AX104", span, "Allocation forbidden in `budget alloc 0` function");
        }

        // AX109: hardcoded sleep timeout
        if short_name == "sleep" {
            if let Some(Expr { kind: ExprKind::Int(_, raw), span: asp }) = args.first() {
                self.emit("AX109", *asp, format!("Hardcoded sleep timeout `{}`; extract to a named `const`", raw));
            }
        }

        // AX110: network call missing timeout
        if matches!(full_name.as_str(), "net.get" | "net.post" | "http.fetch" | "http.get") && args.len() < 2 {
            self.emit("AX110", span, format!("Network call `{}` omits explicit timeout parameter", full_name));
        }

        // AX106: nested lock ordering
        if short_name == "lock" {
            if let ExprKind::Field { object, .. } = &callee.kind {
                let lock_name = self.expr_to_path(object);
                if let Some(prev) = self.cur_fn_locks.last() {
                    if lock_name < *prev {
                        self.emit(
                            "AX106",
                            span,
                            format!("Lock `{}` acquired after `{}` violates canonical order (deadlock risk)", lock_name, prev),
                        );
                    }
                }
                self.cur_fn_locks.push(lock_name);
            }
        }

        // Resource close tracking (AX105)
        if short_name == "close" {
            if let Some(a0) = args.first() {
                if let ExprKind::Ident(n) = &a0.kind {
                    if let Some(info) = scope.get_mut(n) {
                        info.resource_closed = true;
                    }
                }
            }
            if let ExprKind::Field { object, .. } = &callee.kind {
                if let ExprKind::Ident(n) = &object.kind {
                    if let Some(info) = scope.get_mut(n) {
                        info.resource_closed = true;
                    }
                }
            }
        }

        // AX041-AX047: capability checks + effect recording
        let mut req_eff: Option<&'static str> = None;
        let mut req_cap: Option<&'static str> = None;
        let mut ax_cap_code: Option<&'static str> = None;
        let mut is_blocking_io = false;

        match full_name.as_str() {
            "fs.read" | "fs.open" | "fs.exists" => { req_eff = Some("io.read"); req_cap = Some("FsRead"); ax_cap_code = Some("AX041"); is_blocking_io = true; }
            "fs.write" | "fs.delete" | "fs.remove" => { req_eff = Some("io.write"); req_cap = Some("FsWrite"); ax_cap_code = Some("AX042"); is_blocking_io = true; }
            "net.get" | "net.post" | "http.fetch" | "http.get" | "http.connect" => { req_eff = Some("net"); req_cap = Some("Net"); ax_cap_code = Some("AX043"); is_blocking_io = true; }
            "proc.exec" | "proc.shell" | "proc.spawn" => { req_eff = Some("proc"); req_cap = Some("Proc"); ax_cap_code = Some("AX044"); is_blocking_io = true; }
            "env.get" | "env.var" => { req_eff = Some("env"); req_cap = Some("Env"); ax_cap_code = Some("AX045"); }
            "clock.now" | "clock.now_ns" | "clock_ns" | "time.now" => { req_eff = Some("clock"); req_cap = Some("Clock"); ax_cap_code = Some("AX046"); }
            "rand.next" | "crypto.rand_bytes" | "rand.fast" => { req_eff = Some("rand"); req_cap = Some("Rand"); ax_cap_code = Some("AX047"); }
            "io.print" | "io.println" | "print" | "println" | "log.info" | "log.warn" | "log.error" | "http.html" | "html.raw" => {
                req_eff = Some("io.write");
            }
            "sql.query" | "sql.exec" => { req_eff = Some("io.read"); is_blocking_io = true; }
            _ => {}
        }

        if let (Some(cap), Some(code)) = (req_cap, ax_cap_code) {
            if !self.cur_fn_caps.contains(cap) {
                self.emit(code, span, format!("Calling `{}` requires `cap {}` capability token", full_name, cap));
            } else {
                self.cur_fn_used_caps.insert(cap.to_string());
            }
        }

        if let Some(eff) = req_eff {
            self.record_effect(eff, span, &full_name);
        }

        // AX102: blocking IO in async or pure
        if is_blocking_io && (self.cur_fn_is_async || self.cur_fn_declared_effs.contains("pure")) {
            self.emit("AX102", span, format!("Blocking IO `{}` inside `{}` context", full_name, if self.cur_fn_is_async { "async" } else { "pure" }));
        }

        // Check all argument expressions
        let mut arg_tys = Vec::new();
        for a in args {
            let ty = self.check_expr(a, scope, false);
            // AX051-AX056: taint sink checks
            let tainted = self.expr_is_tainted(a, scope);
            if tainted {
                match full_name.as_str() {
                    "sql.query" | "sql.exec" => self.emit("AX051", a.span, "SQL injection: `Tainted<Str>` passed directly to SQL sink"),
                    "proc.exec" | "proc.shell" => self.emit("AX052", a.span, "Command injection: `Tainted<Str>` passed directly to process sink"),
                    "fs.read" | "fs.write" | "fs.open" => self.emit("AX053", a.span, "Path traversal: `Tainted<Str>` passed directly to filesystem sink"),
                    "http.html" | "html.raw" => self.emit("AX054", a.span, "XSS: `Tainted<Str>` passed directly to raw HTML sink"),
                    "net.get" | "net.post" | "http.fetch" | "http.get" => self.emit("AX055", a.span, "SSRF: `Tainted<Str>` passed directly as URL"),
                    "log.info" | "log.warn" | "log.error" => self.emit("AX056", a.span, "Log injection: `Tainted<Str>` passed directly to log sink"),
                    _ => {}
                }
            }
            // AX062: secret leakage
            if self.expr_is_secret(a, scope) {
                if matches!(full_name.as_str(), "print" | "println" | "io.print" | "io.println" | "log.info" | "log.warn" | "log.error") {
                    self.emit("AX062", a.span, "Secret leakage: `Secret<T>` cannot be printed or logged");
                }
            }
            arg_tys.push(ty);
        }

        // Builtin return types
        match full_name.as_str() {
            "Some" => return TypeExpr::Generic("Option".to_string(), arg_tys.into_iter().take(1).collect()),
            "Ok" => return TypeExpr::Generic("Result".to_string(), vec![arg_tys.first().cloned().unwrap_or(TypeExpr::Unknown), TypeExpr::Named("Str".to_string())]),
            "Err" => return TypeExpr::Generic("Result".to_string(), vec![TypeExpr::Unknown, arg_tys.first().cloned().unwrap_or(TypeExpr::Named("Str".to_string()))]),
            "print" | "println" | "io.print" | "io.println" | "log.info" | "log.warn" | "log.error" => {
                self.used_imports.insert("io".to_string());
                return TypeExpr::Unit;
            }
            "sanitize_sql" | "sanitize_cmd" | "sanitize_path" | "escape_html" | "sanitize_url" | "sanitize_log" => {
                return TypeExpr::Generic("Sanitized".to_string(), vec![TypeExpr::Named("Str".to_string())]);
            }
            "crypto.const_eq" => return TypeExpr::Named("bool".to_string()),
            "crypto.sha256" => return TypeExpr::Named("Str".to_string()),
            "approx_eq" => return TypeExpr::Named("bool".to_string()),
            "cap_clock" => {
                if self.cur_fn_name != "main" {
                    self.emit("AX046", span, "Root capability `cap_clock()` may only be acquired inside `main()`");
                }
                return TypeExpr::Cap("Clock".to_string());
            }
            "str_len" | "arr_len" | "abs" | "min" | "max" | "pow_i64" | "clock_ns" | "clock.now_ns" => return TypeExpr::Named("i64".to_string()),
            "sqrt" => return TypeExpr::Named("f64".to_string()),
            "is_finite" => return TypeExpr::Named("bool".to_string()),
            "fs.read" | "http.fetch" | "net.get" | "net.post" | "sql.query" | "env.get" => {
                return TypeExpr::Generic("Result".to_string(), vec![TypeExpr::Named("Str".to_string()), TypeExpr::Named("Err".to_string())]);
            }
            _ => {}
        }

        // User-defined function check
        if let Some(sig) = self.fns.get(short_name).cloned() {
            self.called_fns.insert(short_name.to_string());
            // Check arity & param types (AX014)
            if args.len() != sig.params.len() {
                self.emit(
                    "AX014",
                    span,
                    format!("Function `{}` expects {} argument(s), got {}", short_name, sig.params.len(), args.len()),
                );
            } else {
                for (i, ((pname, pty, _), aty)) in sig.params.iter().zip(arg_tys.iter()).enumerate() {
                    if *pty != TypeExpr::Unknown && *aty != TypeExpr::Unknown && !self.types_compatible(pty, aty) {
                        self.emit(
                            "AX014",
                            args[i].span,
                            format!(
                                "Argument `{}` of `{}` expects `{}`, got `{}`",
                                pname,
                                short_name,
                                pty.display(),
                                aty.display()
                            ),
                        );
                    }
                }
            }
            // Propagate effects
            for eff in &sig.effects {
                if eff != "pure" {
                    self.record_effect(eff, span, short_name);
                }
            }
            return sig.ret_ty;
        }

        // AX012: undefined simple function call (skip namespaced/method calls like obj.method())
        if !full_name.contains('.') && matches!(&callee.kind, ExprKind::Ident(_)) {
            if !self.enums.values().any(|e| e.variants.iter().any(|v| v.name == short_name)) {
                self.emit("AX012", callee.span, format!("Undefined function `{}`", short_name));
            }
        }
        TypeExpr::Unknown
    }

    fn record_effect(&mut self, eff: &str, span: Span, callee: &str) {
        self.cur_fn_used_effs.insert(eff.to_string());
        if self.in_contract {
            self.emit("AX076", span, format!("Side-effecting call `{}` (`{}`) is forbidden inside contracts", callee, eff));
            return;
        }
        if self.in_guard {
            self.emit("AX077", span, format!("Side-effecting call `{}` (`{}`) is forbidden inside match guards", callee, eff));
            return;
        }
        if self.in_loop_cond {
            self.emit("AX078", span, format!("Impure call `{}` (`{}`) is forbidden inside loop condition", callee, eff));
            return;
        }
        if self.cur_fn_has_explicit_eff {
            if self.cur_fn_declared_effs.contains("pure") {
                self.emit("AX072", span, format!("Pure function `{}` cannot call impure `{}` (effect `{}`)", self.cur_fn_name, callee, eff));
            } else if !self.cur_fn_declared_effs.contains(eff) {
                self.emit("AX073", span, format!("Undeclared effect `{}` required by `{}` in `{}`", eff, callee, self.cur_fn_name));
            }
        }
    }

    fn check_ambiguous_precedence(&mut self, op: BinOp, lhs: &Expr, rhs: &Expr, span: Span) {
        let check_child = |child: &Expr| -> Option<BinOp> {
            match &child.kind {
                ExprKind::Binary { op: cop, .. } => Some(*cop),
                _ => None, // Group(...) means user wrote explicit parens!
            }
        };
        for child_op in [check_child(lhs), check_child(rhs)].into_iter().flatten() {
            let mixed_bit_cmp = (op.is_bitwise() && child_op.is_cmp()) || (op.is_cmp() && child_op.is_bitwise());
            let mixed_bit_arith = (op.is_bitwise() && child_op.is_arith()) || (op.is_arith() && child_op.is_bitwise());
            let mixed_shift = matches!(op, BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor) && matches!(child_op, BinOp::Shl | BinOp::Shr);
            let mixed_bit_ops = op.is_bitwise() && child_op.is_bitwise() && op != child_op;
            if mixed_bit_cmp || mixed_bit_arith || mixed_shift || mixed_bit_ops {
                self.emit(
                    "AX004",
                    span,
                    format!("Ambiguous precedence mixing `{}` and `{}` without parentheses", op.as_str(), child_op.as_str()),
                );
                return;
            }
        }
    }

    fn check_secret_literal(&mut self, var_name: &str, value: &str, span: Span) {
        let vlow = var_name.to_ascii_lowercase();
        let suspicious_name = vlow.contains("api_key")
            || vlow.contains("secret")
            || vlow.contains("password")
            || vlow.contains("private_key")
            || vlow.contains("auth_token");
        let suspicious_val = value.starts_with("sk-")
            || value.starts_with("AKIA")
            || value.starts_with("ghp_")
            || value.starts_with("-----BEGIN PRIVATE KEY-----");
        if suspicious_val || (suspicious_name && value.len() >= 8) {
            self.emit(
                "AX061",
                span,
                format!("Possible hardcoded secret in `{}`; load from environment with `cap Env`", var_name),
            );
        }
    }

    fn check_contract_idents(&mut self, expr: &Expr, scope: &HashMap<String, VarInfo>, allow_ret: bool) {
        match &expr.kind {
            ExprKind::Ident(n) => {
                if n == "ret" && allow_ret {
                    return;
                }
                if !scope.contains_key(n) && !self.consts.contains_key(n) && !self.fns.contains_key(n) {
                    self.emit("AX084", expr.span, format!("Contract references undefined identifier `{}`", n));
                }
            }
            ExprKind::Binary { lhs, rhs, .. } => {
                self.check_contract_idents(lhs, scope, allow_ret);
                self.check_contract_idents(rhs, scope, allow_ret);
            }
            ExprKind::Unary { expr: e, .. } | ExprKind::Group(e) => {
                self.check_contract_idents(e, scope, allow_ret);
            }
            ExprKind::Call { args, .. } => {
                for a in args {
                    self.check_contract_idents(a, scope, allow_ret);
                }
            }
            _ => {}
        }
    }

    fn record_div_guards(&mut self, expr: &Expr) {
        match &expr.kind {
            ExprKind::Binary { op: BinOp::Ne | BinOp::Gt, lhs, rhs } => {
                if let (ExprKind::Ident(n), ExprKind::Int(0, _)) = (&lhs.kind, &rhs.kind) {
                    self.cur_fn_has_div_guard.insert(n.clone());
                }
            }
            ExprKind::Binary { op: BinOp::And, lhs, rhs } => {
                self.record_div_guards(lhs);
                self.record_div_guards(rhs);
            }
            ExprKind::Group(e) => self.record_div_guards(e),
            _ => {}
        }
    }

    fn expr_is_tainted(&self, expr: &Expr, scope: &HashMap<String, VarInfo>) -> bool {
        match &expr.kind {
            ExprKind::Ident(n) => scope.get(n).map(|i| i.is_tainted).unwrap_or(false),
            ExprKind::Binary { lhs, rhs, .. } => {
                self.expr_is_tainted(lhs, scope) || self.expr_is_tainted(rhs, scope)
            }
            ExprKind::Group(e) => self.expr_is_tainted(e, scope),
            _ => false,
        }
    }

    fn expr_is_secret(&self, expr: &Expr, scope: &HashMap<String, VarInfo>) -> bool {
        match &expr.kind {
            ExprKind::Ident(n) => scope.get(n).map(|i| i.is_secret).unwrap_or(false),
            ExprKind::Group(e) => self.expr_is_secret(e, scope),
            _ => false,
        }
    }

    fn expr_is_resource_open(&self, expr: &Expr) -> bool {
        if let ExprKind::Call { callee, .. } = &expr.kind {
            let p = self.expr_to_path(callee);
            return matches!(p.as_str(), "fs.open" | "net.connect" | "file_open" | "socket.open");
        }
        false
    }

    fn expr_is_alloc(&self, expr: &Expr) -> bool {
        if let ExprKind::Call { callee, .. } = &expr.kind {
            let p = self.expr_to_path(callee);
            return matches!(p.as_str(), "arena.alloc" | "arena_alloc" | "alloc.bytes" | "vec.with_cap");
        }
        false
    }

    fn expr_to_path(&self, expr: &Expr) -> String {
        match &expr.kind {
            ExprKind::Ident(s) => s.clone(),
            ExprKind::Field { object, field } => format!("{}.{}", self.expr_to_path(object), field),
            _ => String::new(),
        }
    }

    fn types_compatible(&self, expected: &TypeExpr, actual: &TypeExpr) -> bool {
        if expected == actual || *expected == TypeExpr::Unknown || *actual == TypeExpr::Unknown {
            return true;
        }
        match (expected, actual) {
            (TypeExpr::Generic(en, eargs), TypeExpr::Generic(an, aargs)) if en == an => {
                if eargs.len() != aargs.len() {
                    return false;
                }
                eargs.iter().zip(aargs.iter()).all(|(e, a)| self.types_compatible(e, a))
            }
            (TypeExpr::Array(e, _), TypeExpr::Array(a, _)) => self.types_compatible(e, a),
            (TypeExpr::Ref(e, em), TypeExpr::Ref(a, am)) => em == am && self.types_compatible(e, a),
            _ => false,
        }
    }

    fn check_snake_casing(&mut self, name: &str, span: Span, kind: &str) {
        if name.starts_with('_') {
            return;
        }
        let has_upper = name.chars().any(|c| c.is_ascii_uppercase());
        if has_upper {
            self.emit("AX007", span, format!("{} `{}` should use snake_case", kind, name));
        }
    }

    fn check_type_casing(&mut self, name: &str, span: Span) {
        if let Some(first) = name.chars().next() {
            if !first.is_ascii_uppercase() || name.contains('_') {
                self.emit("AX007", span, format!("Type `{}` should use PascalCase", name));
            }
        }
    }

    fn check_const_casing(&mut self, name: &str, span: Span) {
        if name.chars().any(|c| c.is_ascii_lowercase()) {
            self.emit("AX007", span, format!("Constant `{}` should use SCREAMING_SNAKE_CASE", name));
        }
    }

    fn check_confusing_ident(&mut self, name: &str, span: Span) {
        if matches!(name, "l" | "I" | "O") || name.chars().any(|c| !c.is_ascii()) {
            self.emit("AX008", span, format!("Ambiguous or confusing identifier `{}`", name));
        }
    }

    fn enter_nesting(&mut self, span: Span) {
        self.nesting_depth += 1;
        if self.nesting_depth > 5 {
            self.emit("AX010", span, format!("Nesting depth {} exceeds canonical maximum of 5", self.nesting_depth));
        }
    }

    fn sync_usage_back(&self, outer: &mut HashMap<String, VarInfo>, inner: &HashMap<String, VarInfo>) {
        for (k, v) in inner {
            if let Some(o) = outer.get_mut(k) {
                if v.used { o.used = true; }
                if v.resource_closed { o.resource_closed = true; }
            }
        }
    }

    fn block_has_exit(&self, block: &Block) -> bool {
        for s in &block.stmts {
            match s {
                Stmt::Break { .. } | Stmt::Return { .. } => return true,
                Stmt::If { then_block, else_block, .. } => {
                    if self.block_has_exit(then_block)
                        || else_block.as_ref().map(|b| self.block_has_exit(b)).unwrap_or(false)
                    {
                        return true;
                    }
                }
                Stmt::Match { arms, .. } => {
                    if arms.iter().any(|a| self.block_has_exit(&a.body)) {
                        return true;
                    }
                }
                _ => {}
            }
        }
        false
    }

    fn cur_fn_has_recursion(&self, block: &Block, fname: &str) -> bool {
        for s in &block.stmts {
            match s {
                Stmt::Expr { expr, .. } | Stmt::Return { value: Some(expr), .. } | Stmt::Let { init: Some(expr), .. } => {
                    if self.expr_calls_fn(expr, fname) { return true; }
                }
                Stmt::If { cond, then_block, else_block, .. } => {
                    if self.expr_calls_fn(cond, fname)
                        || self.cur_fn_has_recursion(then_block, fname)
                        || else_block.as_ref().map(|b| self.cur_fn_has_recursion(b, fname)).unwrap_or(false)
                    {
                        return true;
                    }
                }
                Stmt::While { body, .. } | Stmt::For { body, .. } | Stmt::ForEach { body, .. } => {
                    if self.cur_fn_has_recursion(body, fname) { return true; }
                }
                _ => {}
            }
        }
        false
    }

    fn expr_calls_fn(&self, expr: &Expr, fname: &str) -> bool {
        match &expr.kind {
            ExprKind::Call { callee, args } => {
                if self.expr_to_path(callee) == fname {
                    return true;
                }
                args.iter().any(|a| self.expr_calls_fn(a, fname))
            }
            ExprKind::Binary { lhs, rhs, .. } => self.expr_calls_fn(lhs, fname) || self.expr_calls_fn(rhs, fname),
            ExprKind::Unary { expr: e, .. } | ExprKind::Group(e) => self.expr_calls_fn(e, fname),
            _ => false,
        }
    }

    fn expr_references_ident(&self, expr: &Expr, target: &str) -> bool {
        match &expr.kind {
            ExprKind::Ident(n) => n == target,
            ExprKind::Binary { lhs, rhs, .. } => {
                self.expr_references_ident(lhs, target) || self.expr_references_ident(rhs, target)
            }
            ExprKind::Unary { expr: e, .. } | ExprKind::Group(e) => self.expr_references_ident(e, target),
            ExprKind::Call { args, .. } => args.iter().any(|a| self.expr_references_ident(a, target)),
            _ => false,
        }
    }

    fn stmt_span(&self, stmt: &Stmt) -> Span {
        match stmt {
            Stmt::Let { span, .. }
            | Stmt::Assign { span, .. }
            | Stmt::Return { span, .. }
            | Stmt::Break { span }
            | Stmt::Continue { span }
            | Stmt::Assert { span, .. }
            | Stmt::If { span, .. }
            | Stmt::While { span, .. }
            | Stmt::For { span, .. }
            | Stmt::ForEach { span, .. }
            | Stmt::Arena { span, .. }
            | Stmt::Unsafe { span, .. }
            | Stmt::Spawn { span, .. }
            | Stmt::Match { span, .. }
            | Stmt::Expr { span, .. }
            | Stmt::EmptySemi(span) => *span,
        }
    }

    fn line_start_offset(&self, line_no: usize) -> usize {
        if line_no <= 1 {
            return 0;
        }
        let mut cur = 1usize;
        for (i, b) in self.src.bytes().enumerate() {
            if b == b'\n' {
                cur += 1;
                if cur == line_no {
                    return i + 1;
                }
            }
        }
        self.src.len()
    }

    fn line_end_offset(&self, line_no: usize) -> usize {
        let start = self.line_start_offset(line_no);
        self.src[start..]
            .find('\n')
            .map(|r| start + r)
            .unwrap_or(self.src.len())
    }

    fn line_end_offset_with_nl(&self, line_no: usize) -> usize {
        let end = self.line_end_offset(line_no);
        if end < self.src.len() && self.src.as_bytes()[end] == b'\n' {
            end + 1
        } else {
            end
        }
    }
}
