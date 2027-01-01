use std::collections::HashMap;
use crate::ast::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BuildProfile {
    Safe,
    Fast,
}

pub struct Codegen {
    out: String,
    indent: usize,
    profile: BuildProfile,
    var_types: HashMap<String, TypeExpr>,
    array_lens: HashMap<String, i64>,
    fn_rets: HashMap<String, TypeExpr>,
    enum_variants: HashMap<String, String>,
    structs: HashMap<String, StructDecl>,
    cur_fn_ret: TypeExpr,
    cur_fn_name: String,
    cur_fn_posts: Vec<Expr>,
    test_mode: bool,
}

impl Codegen {
    pub fn new(profile: BuildProfile, test_mode: bool) -> Self {
        Self {
            out: String::new(),
            indent: 0,
            profile,
            var_types: HashMap::new(),
            array_lens: HashMap::new(),
            fn_rets: HashMap::new(),
            enum_variants: HashMap::new(),
            structs: HashMap::new(),
            cur_fn_ret: TypeExpr::Unit,
            cur_fn_name: String::new(),
            cur_fn_posts: Vec::new(),
            test_mode,
        }
    }

    pub fn generate(&mut self, program: &Program) -> String {
        if self.profile == BuildProfile::Safe {
            self.line("#define AXIOM_SAFE 1");
        }
        self.line("#include \"axiom_rt.h\"");
        self.line("");

        // Collect types & signatures
        for item in &program.items {
            match item {
                Item::Struct(s) => { self.structs.insert(s.name.clone(), s.clone()); }
                Item::Enum(e) => {
                    for v in &e.variants {
                        self.enum_variants.insert(v.name.clone(), e.name.clone());
                    }
                }
                Item::Fn(f) => { self.fn_rets.insert(f.name.clone(), f.ret_ty.clone()); }
                _ => {}
            }
        }

        // Emit constants
        for item in &program.items {
            if let Item::Const(c) = item {
                self.line(&format!(
                    "static const {} {} = {};",
                    self.c_type(&c.ty),
                    c.name,
                    self.gen_expr(&c.value)
                ));
            }
        }
        self.line("");

        // Emit structs
        for item in &program.items {
            if let Item::Struct(s) = item {
                self.line(&format!("typedef struct {} {{", s.name));
                self.indent += 1;
                for f in &s.fields {
                    self.line(&format!("{} {};", self.c_type(&f.ty), f.name));
                }
                self.indent -= 1;
                self.line(&format!("}} {};", s.name));
                self.line("");
            }
        }

        // Emit enums as tagged integers
        for item in &program.items {
            if let Item::Enum(e) = item {
                self.line(&format!("typedef enum {{"));
                self.indent += 1;
                for (i, v) in e.variants.iter().enumerate() {
                    let comma = if i + 1 < e.variants.len() { "," } else { "" };
                    self.line(&format!("{}_{} = {}{}", e.name, v.name, i, comma));
                }
                self.indent -= 1;
                self.line(&format!("}} {};", e.name));
                self.line("");
            }
        }

        // Forward declarations
        for item in &program.items {
            if let Item::Fn(f) = item {
                if f.name == "main" {
                    continue;
                }
                self.line(&format!("{};", self.fn_signature(f)));
            }
        }
        self.line("");

        // Function definitions
        for item in &program.items {
            if let Item::Fn(f) = item {
                if f.name == "main" && self.test_mode {
                    continue;
                }
                self.emit_fn(f);
            }
        }

        // Test runner harness
        if self.test_mode {
            let mut tests = Vec::new();
            for (idx, item) in program.items.iter().enumerate() {
                if let Item::Test(t) = item {
                    let tfn = format!("__ax_test_{}", idx);
                    self.var_types.clear();
                    self.array_lens.clear();
                    self.cur_fn_ret = TypeExpr::Unit;
                    self.cur_fn_posts.clear();
                    self.line(&format!("static void {}(void) {{", tfn));
                    self.indent += 1;
                    self.emit_block(&t.body);
                    self.indent -= 1;
                    self.line("}");
                    self.line("");
                    tests.push((tfn, t.name.clone()));
                }
            }
            self.line("int main(void) {");
            self.indent += 1;
            self.line(&format!("int __passed = 0; int __total = {};", tests.len()));
            for (tfn, tname) in &tests {
                self.line(&format!("printf(\"  [TEST] {} ... \"); fflush(stdout);", escape_c_str(tname)));
                self.line(&format!("{}(); printf(\"PASS\\n\"); __passed++;", tfn));
            }
            self.line("printf(\"\\n%d/%d tests passed.\\n\", __passed, __total);");
            self.line("return (__passed == __total) ? 0 : 1;");
            self.indent -= 1;
            self.line("}");
        } else if !program.items.iter().any(|i| matches!(i, Item::Fn(f) if f.name == "main")) {
            self.line("int main(void) { return 0; }");
        }

        self.out.clone()
    }

    fn fn_signature(&self, f: &FnDecl) -> String {
        let ret = if f.name == "main" {
            "int".to_string()
        } else {
            self.c_type(&f.ret_ty)
        };
        let params: Vec<String> = f
            .params
            .iter()
            .map(|p| {
                let ct = self.c_type(&p.ty);
                format!("{} {}", ct, p.name)
            })
            .collect();
        let plist = if params.is_empty() { "void".to_string() } else { params.join(", ") };
        if f.name == "main" {
            format!("int main(void)")
        } else {
            format!("static {} {}({})", ret, f.name, plist)
        }
    }

    fn emit_fn(&mut self, f: &FnDecl) {
        self.var_types.clear();
        self.array_lens.clear();
        self.cur_fn_name = f.name.clone();
        self.cur_fn_ret = f.ret_ty.clone();
        self.cur_fn_posts = f.post.clone();

        for p in &f.params {
            self.var_types.insert(p.name.clone(), p.ty.clone());
            if let TypeExpr::Array(_, Some(n)) = &p.ty {
                self.array_lens.insert(p.name.clone(), *n);
            }
        }

        self.line(&format!("{} {{", self.fn_signature(f)));
        self.indent += 1;

        // Runtime contract enforcement in safe profile
        if self.profile == BuildProfile::Safe {
            for pre in &f.pre {
                let expr_c = self.gen_expr(pre);
                self.line(&format!(
                    "ax_pre({}, \"{}\", {});",
                    expr_c, f.name, pre.span.line
                ));
            }
        }

        self.emit_block(&f.body);
        if f.name == "main" {
            self.line("return 0;");
        }
        self.indent -= 1;
        self.line("}");
        self.line("");
    }

    fn emit_block(&mut self, block: &Block) {
        for s in &block.stmts {
            self.emit_stmt(s);
        }
    }

    fn emit_stmt(&mut self, stmt: &Stmt) {
        match stmt {
            Stmt::EmptySemi(_) => {}
            Stmt::Let { name, ty, init, .. } => {
                let inferred = ty
                    .clone()
                    .or_else(|| init.as_ref().map(|e| self.infer_expr_type(e)))
                    .unwrap_or(TypeExpr::Named("i64".to_string()));
                self.var_types.insert(name.clone(), inferred.clone());

                if let Some(Expr { kind: ExprKind::Array(elems), .. }) = init {
                    self.array_lens.insert(name.clone(), elems.len() as i64);
                    let elem_ty = match &inferred {
                        TypeExpr::Array(e, _) => self.c_type(e),
                        _ => "int64_t".to_string(),
                    };
                    let vals: Vec<String> = elems.iter().map(|e| self.gen_expr(e)).collect();
                    let cname = if name == "_" { "_ax_discard".to_string() } else { name.clone() };
                    self.line(&format!("{} {}[{}] = {{{}}};", elem_ty, cname, elems.len().max(1), vals.join(", ")));
                    return;
                }

                let cname = if name == "_" { "_ax_discard".to_string() } else { name.clone() };
                if let Some(e) = init {
                    let rhs = if inferred.is_cap() { "(AxCap){0}".to_string() } else { self.gen_expr(e) };
                    if name == "_" {
                        self.line(&format!("(void)({});", rhs));
                    } else {
                        self.line(&format!("{} {} = {};", self.c_type(&inferred), cname, rhs));
                    }
                } else {
                    let zero = if inferred.is_cap() { "(AxCap){0}" } else { "0" };
                    self.line(&format!("{} {} = {};", self.c_type(&inferred), cname, zero));
                }
            }
            Stmt::Assign { target, value, .. } => {
                let t = self.gen_expr(target);
                let v = self.gen_expr(value);
                self.line(&format!("{} = {};", t, v));
            }
            Stmt::Return { value, span } => {
                if let Some(v) = value {
                    if self.cur_fn_name == "main" {
                        self.line(&format!("return (int)({});", self.gen_expr(v)));
                    } else if self.profile == BuildProfile::Safe && !self.cur_fn_posts.is_empty() {
                        let cty = self.c_type(&self.cur_fn_ret);
                        self.line(&format!("{} ret = {};", cty, self.gen_expr(v)));
                        let posts = self.cur_fn_posts.clone();
                        for p in &posts {
                            let pc = self.gen_expr(p);
                            self.line(&format!("ax_post({}, \"{}\", {});", pc, self.cur_fn_name, span.line));
                        }
                        self.line("return ret;");
                    } else {
                        self.line(&format!("return {};", self.gen_expr(v)));
                    }
                } else {
                    if self.cur_fn_name == "main" {
                        self.line("return 0;");
                    } else {
                        self.line("return;");
                    }
                }
            }
            Stmt::Break { .. } => self.line("break;"),
            Stmt::Continue { .. } => self.line("continue;"),
            Stmt::Assert { cond, msg, span } => {
                let c = self.gen_expr(cond);
                let m = msg.as_deref().unwrap_or("assertion failed");
                self.line(&format!("ax_assert({}, \"{}\", {});", c, escape_c_str(m), span.line));
            }
            Stmt::If { cond, then_block, else_block, .. } => {
                self.line(&format!("if ({}) {{", self.gen_expr(cond)));
                self.indent += 1;
                self.emit_block(then_block);
                self.indent -= 1;
                if let Some(eb) = else_block {
                    self.line("} else {");
                    self.indent += 1;
                    self.emit_block(eb);
                    self.indent -= 1;
                }
                self.line("}");
            }
            Stmt::While { cond, body, .. } => {
                self.line(&format!("while ({}) {{", self.gen_expr(cond)));
                self.indent += 1;
                self.emit_block(body);
                self.indent -= 1;
                self.line("}");
            }
            Stmt::For { var, start, end, body, .. } => {
                self.var_types.insert(var.clone(), TypeExpr::Named("i64".to_string()));
                let s = self.gen_expr(start);
                let e = self.gen_expr(end);
                self.line(&format!("for (int64_t {} = {}; {} < {}; {}++) {{", var, s, var, e, var));
                self.indent += 1;
                self.emit_block(body);
                self.indent -= 1;
                self.line("}");
            }
            Stmt::ForEach { var, iter, body, .. } => {
                let it = self.gen_expr(iter);
                let len = if let ExprKind::Ident(n) = &iter.kind {
                    self.array_lens.get(n).copied().unwrap_or(0)
                } else {
                    0
                };
                self.line(&format!("for (int64_t __i = 0; __i < {}; __i++) {{", len));
                self.indent += 1;
                self.line(&format!("int64_t {} = {}[__i];", var, it));
                self.emit_block(body);
                self.indent -= 1;
                self.line("}");
            }
            Stmt::Arena { body, .. } => {
                self.line("{");
                self.indent += 1;
                self.line("AxArena __arena = ax_arena_new(1024 * 1024);");
                self.emit_block(body);
                self.line("ax_arena_free(&__arena);");
                self.indent -= 1;
                self.line("}");
            }
            Stmt::Unsafe { body, .. } | Stmt::Spawn { body, .. } => {
                self.line("{");
                self.indent += 1;
                self.emit_block(body);
                self.indent -= 1;
                self.line("}");
            }
            Stmt::Match { expr, arms, .. } => {
                let scrut = self.gen_expr(expr);
                self.line("{");
                self.indent += 1;
                self.line(&format!("int64_t __match = (int64_t)({});", scrut));
                for (i, arm) in arms.iter().enumerate() {
                    let kw = if i == 0 { "if" } else { "else if" };
                    match &arm.pattern {
                        Pattern::Wildcard => {
                            if i == 0 { self.line("{"); } else { self.line("else {"); }
                        }
                        Pattern::Bool(b) => {
                            self.line(&format!("{} (__match == {}) {{", kw, if *b { 1 } else { 0 }));
                        }
                        Pattern::Int(n) => {
                            self.line(&format!("{} (__match == {}) {{", kw, n));
                        }
                        Pattern::Variant { name, .. } => {
                            let short = name.rsplit("::").next().unwrap_or(name);
                            if let Some(en) = self.enum_variants.get(short) {
                                self.line(&format!("{} (__match == {}_{}) {{", kw, en, short));
                            } else {
                                self.line(&format!("{} (1) {{", kw));
                            }
                        }
                        _ => {
                            self.line(&format!("{} (1) {{", kw));
                        }
                    }
                    self.indent += 1;
                    self.emit_block(&arm.body);
                    self.indent -= 1;
                    self.line("}");
                }
                self.indent -= 1;
                self.line("}");
            }
            Stmt::Expr { expr, .. } => {
                let e = self.gen_expr(expr);
                self.line(&format!("{};", e));
            }
        }
    }

    fn gen_expr(&self, expr: &Expr) -> String {
        match &expr.kind {
            ExprKind::Int(v, _) => format!("{}LL", v),
            ExprKind::Float(v, _) => format!("{:.12}", v),
            ExprKind::Str(s) => format!("\"{}\"", escape_c_str(s)),
            ExprKind::Char(c) => format!("'{}'", c),
            ExprKind::Bool(b) => if *b { "true".to_string() } else { "false".to_string() },
            ExprKind::Unit => "0".to_string(),
            ExprKind::Ident(n) => {
                if let Some(en) = self.enum_variants.get(n) {
                    format!("{}_{}", en, n)
                } else {
                    n.clone()
                }
            }
            ExprKind::Group(e) => format!("({})", self.gen_expr(e)),
            ExprKind::Unary { op, expr: e } => match op {
                UnOp::Neg => format!("(-{})", self.gen_expr(e)),
                UnOp::Not => format!("(!{})", self.gen_expr(e)),
                UnOp::BitNot => format!("(~{})", self.gen_expr(e)),
                UnOp::Ref | UnOp::MutRef | UnOp::Own => self.gen_expr(e),
            },
            ExprKind::Binary { op, lhs, rhs } => {
                let l = self.gen_expr(lhs);
                let r = self.gen_expr(rhs);
                let is_float = matches!(self.infer_expr_type(lhs), TypeExpr::Named(s) if s == "f64" || s == "f32")
                    || matches!(self.infer_expr_type(rhs), TypeExpr::Named(s) if s == "f64" || s == "f32");
                if !is_float {
                    match op {
                        BinOp::Add => return format!("ax_add_i64({}, {})", l, r),
                        BinOp::Sub => return format!("ax_sub_i64({}, {})", l, r),
                        BinOp::Mul => return format!("ax_mul_i64({}, {})", l, r),
                        BinOp::Div => return format!("ax_div_i64({}, {})", l, r),
                        BinOp::Rem => return format!("ax_rem_i64({}, {})", l, r),
                        _ => {}
                    }
                }
                format!("({} {} {})", l, op.as_str(), r)
            }
            ExprKind::Call { callee, args } => {
                let name = self.expr_to_path(callee);
                let cargs: Vec<String> = args.iter().map(|a| self.gen_expr(a)).collect();
                match name.as_str() {
                    "print" | "println" | "io.print" | "io.println" => {
                        if let Some(a0) = args.first() {
                            let ty = match self.infer_expr_type(a0) {
                                TypeExpr::Generic(n, gargs) if (n == "Sanitized" || n == "Tainted" || n == "Secret") && !gargs.is_empty() => gargs[0].clone(),
                                other => other,
                            };
                            match ty {
                                TypeExpr::Named(s) if s == "Str" => format!("ax_print_str({})", cargs[0]),
                                TypeExpr::Named(s) if s == "f64" || s == "f32" => format!("ax_print_f64({})", cargs[0]),
                                TypeExpr::Named(s) if s == "bool" => format!("ax_print_bool({})", cargs[0]),
                                _ => format!("ax_print_i64({})", cargs[0]),
                            }
                        } else {
                            "ax_print_str(\"\")".to_string()
                        }
                    }
                    "crypto.const_eq" => format!("ax_const_eq({}, {})", cargs.first().unwrap_or(&"\"\"".into()), cargs.get(1).unwrap_or(&"\"\"".into())),
                    "approx_eq" => format!("ax_approx_eq({}, {}, {})", cargs[0], cargs[1], cargs.get(2).unwrap_or(&"1e-9".into())),
                    "abs" => format!("ax_abs_i64({})", cargs[0]),
                    "min" => format!("ax_min_i64({}, {})", cargs[0], cargs[1]),
                    "max" => format!("ax_max_i64({}, {})", cargs[0], cargs[1]),
                    "sqrt" => format!("sqrt((double)({}))", cargs[0]),
                    "is_finite" => format!("isfinite((double)({}))", cargs[0]),
                    "str_len" => format!("ax_str_len({})", cargs[0]),
                    "sanitize_sql" => format!("ax_sanitize_sql({})", cargs[0]),
                    "escape_html" => format!("ax_escape_html({})", cargs[0]),
                    "sanitize_path" => format!("ax_sanitize_path({})", cargs[0]),
                    "sanitize_cmd" => format!("ax_sanitize_cmd({})", cargs[0]),
                    "sanitize_url" => format!("ax_sanitize_url({})", cargs[0]),
                    "sanitize_log" => format!("ax_sanitize_log({})", cargs[0]),
                    "clock.now_ns" | "clock_ns" => "ax_clock_ns()".to_string(),
                    "cap_clock" => "(AxCap){0}".to_string(),
                    "Ok" => format!("(AxResult){{true, (int64_t)({}), NULL}}", cargs.first().unwrap_or(&"0".into())),
                    "Err" => format!("(AxResult){{false, 0, {}}}", cargs.first().unwrap_or(&"\"error\"".into())),
                    "Some" => format!("(AxOption){{true, (int64_t)({})}}", cargs.first().unwrap_or(&"0".into())),
                    _ => format!("{}({})", name.replace('.', "_"), cargs.join(", ")),
                }
            }
            ExprKind::Field { object, field } => {
                let obj_name = self.expr_to_path(object);
                if self.structs.contains_key(&obj_name) || obj_name.chars().next().map(|c| c.is_ascii_uppercase()).unwrap_or(false) {
                    format!("{}_{}", obj_name, field)
                } else {
                    format!("{}.{}", self.gen_expr(object), field)
                }
            }
            ExprKind::Index { object, index } => {
                let obj = self.gen_expr(object);
                let idx = self.gen_expr(index);
                if let ExprKind::Ident(n) = &object.kind {
                    if let Some(len) = self.array_lens.get(n) {
                        return format!("{}[ax_bounds_check({}, {}LL)]", obj, idx, len);
                    }
                }
                format!("{}[{}]", obj, idx)
            }
            ExprKind::StructLit { name, fields } => {
                let inits: Vec<String> = fields
                    .iter()
                    .map(|(k, v)| format!(".{} = {}", k, self.gen_expr(v)))
                    .collect();
                format!("({}){{{}}}", name, inits.join(", "))
            }
            ExprKind::Cast { target, expr: inner } => {
                format!("(({})({}))", self.c_type(target), self.gen_expr(inner))
            }
            ExprKind::IfExpr { cond, then_expr, else_expr } => {
                format!("(({}) ? ({}) : ({}))", self.gen_expr(cond), self.gen_expr(then_expr), self.gen_expr(else_expr))
            }
            ExprKind::Array(elems) => {
                let ps: Vec<String> = elems.iter().map(|e| self.gen_expr(e)).collect();
                format!("{{{}}}", ps.join(", "))
            }
            ExprKind::Try(e) => self.gen_expr(e),
            ExprKind::Match { .. } => "0".to_string(),
        }
    }

    fn infer_expr_type(&self, expr: &Expr) -> TypeExpr {
        match &expr.kind {
            ExprKind::Int(_, _) => TypeExpr::Named("i64".to_string()),
            ExprKind::Float(_, _) => TypeExpr::Named("f64".to_string()),
            ExprKind::Str(_) => TypeExpr::Named("Str".to_string()),
            ExprKind::Char(_) => TypeExpr::Named("char".to_string()),
            ExprKind::Bool(_) => TypeExpr::Named("bool".to_string()),
            ExprKind::Ident(n) => self.var_types.get(n).cloned().unwrap_or(TypeExpr::Named("i64".to_string())),
            ExprKind::Group(e) => self.infer_expr_type(e),
            ExprKind::Binary { op, lhs, rhs } => {
                if op.is_cmp() || matches!(op, BinOp::And | BinOp::Or) {
                    TypeExpr::Named("bool".to_string())
                } else {
                    let lt = self.infer_expr_type(lhs);
                    if lt.is_float() { lt } else { self.infer_expr_type(rhs) }
                }
            }
            ExprKind::Call { callee, .. } => {
                let name = self.expr_to_path(callee);
                match name.as_str() {
                    "sqrt" => TypeExpr::Named("f64".to_string()),
                    "approx_eq" | "is_finite" | "crypto.const_eq" => TypeExpr::Named("bool".to_string()),
                    "sanitize_sql" | "escape_html" | "sanitize_path" | "sanitize_cmd" | "sanitize_url" | "sanitize_log" => {
                        TypeExpr::Named("Str".to_string())
                    }
                    "Ok" | "Err" => TypeExpr::Generic("Result".to_string(), vec![]),
                    "Some" => TypeExpr::Generic("Option".to_string(), vec![]),
                    _ => self.fn_rets.get(&name).cloned().unwrap_or(TypeExpr::Named("i64".to_string())),
                }
            }
            ExprKind::Cast { target, .. } => target.clone(),
            ExprKind::Array(xs) => {
                let et = xs.first().map(|e| self.infer_expr_type(e)).unwrap_or(TypeExpr::Named("i64".to_string()));
                TypeExpr::Array(Box::new(et), Some(xs.len() as i64))
            }
            ExprKind::StructLit { name, .. } => TypeExpr::Named(name.clone()),
            _ => TypeExpr::Named("i64".to_string()),
        }
    }

    fn c_type(&self, ty: &TypeExpr) -> String {
        match ty {
            TypeExpr::Named(s) => match s.as_str() {
                "i8" => "int8_t".to_string(),
                "i16" => "int16_t".to_string(),
                "i32" => "int32_t".to_string(),
                "i64" | "int" => "int64_t".to_string(),
                "u8" => "uint8_t".to_string(),
                "u16" => "uint16_t".to_string(),
                "u32" => "uint32_t".to_string(),
                "u64" => "uint64_t".to_string(),
                "f32" => "float".to_string(),
                "f64" => "double".to_string(),
                "bool" => "bool".to_string(),
                "char" => "char".to_string(),
                "Str" => "const char*".to_string(),
                "Unit" => "void".to_string(),
                other => other.to_string(),
            },
            TypeExpr::Cap(_) => "AxCap".to_string(),
            TypeExpr::Generic(n, args) => match n.as_str() {
                "Result" => "AxResult".to_string(),
                "Option" => "AxOption".to_string(),
                "Tainted" | "Sanitized" | "Secret" => {
                    args.first().map(|a| self.c_type(a)).unwrap_or_else(|| "const char*".to_string())
                }
                _ => "int64_t".to_string(),
            },
            TypeExpr::Array(elem, _) => format!("{}*", self.c_type(elem)),
            TypeExpr::Ref(inner, _) => self.c_type(inner),
            TypeExpr::Unit => "void".to_string(),
            TypeExpr::Unknown => "int64_t".to_string(),
        }
    }

    fn expr_to_path(&self, expr: &Expr) -> String {
        match &expr.kind {
            ExprKind::Ident(s) => s.clone(),
            ExprKind::Field { object, field } => format!("{}.{}", self.expr_to_path(object), field),
            _ => String::new(),
        }
    }

    fn line(&mut self, s: &str) {
        if s.is_empty() {
            self.out.push('\n');
        } else {
            for _ in 0..self.indent {
                self.out.push_str("  ");
            }
            self.out.push_str(s);
            self.out.push('\n');
        }
    }
}

fn escape_c_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            other => out.push(other),
        }
    }
    out
}
