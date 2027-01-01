use std::collections::HashMap;
use std::fs;
#[cfg(unix)]
use std::os::unix::fs::PermissionsExt;

use crate::ast::*;
use crate::codegen::BuildProfile;
use crate::elf64::{build_elf64, BSS_VADDR};
use crate::x86_64::*;

const ARG_REGS: [u8; 6] = [RDI, RSI, RDX, RCX, R8, R9];

/// Direct pure-Rust x86-64 native machine code compiler -> standalone static ELF64 binary.
/// Zero external C compiler, assembler, linker, or libc required.
pub struct NativeCompiler {
    asm: Asm,
    profile: BuildProfile,
    test_mode: bool,
    consts: HashMap<String, i64>,
    fn_rets: HashMap<String, TypeExpr>,
    enum_variants: HashMap<String, i64>,

    // Per-function state
    locals: HashMap<String, i32>,       // var name -> [rbp + disp]
    local_types: HashMap<String, TypeExpr>,
    stack_used: i32,
    cur_fn_name: String,
    cur_fn_posts: Vec<Expr>,
    cur_fn_epilogue: String,
    loop_stack: Vec<(String, String)>,  // (break_lbl, continue_lbl)
}

impl NativeCompiler {
    pub fn new(profile: BuildProfile, test_mode: bool) -> Self {
        Self {
            asm: Asm::new(),
            profile,
            test_mode,
            consts: HashMap::new(),
            fn_rets: HashMap::new(),
            enum_variants: HashMap::new(),
            locals: HashMap::new(),
            local_types: HashMap::new(),
            stack_used: 0,
            cur_fn_name: String::new(),
            cur_fn_posts: Vec::new(),
            cur_fn_epilogue: String::new(),
            loop_stack: Vec::new(),
        }
    }

    pub fn compile_to_elf(&mut self, program: &Program) -> Result<Vec<u8>, String> {
        // Collect integer constants, function return types, enum tags
        for item in &program.items {
            match item {
                Item::Const(c) => {
                    if let Some(v) = eval_const_i64(&c.value, &self.consts) {
                        self.consts.insert(c.name.clone(), v);
                    }
                }
                Item::Fn(f) => {
                    self.fn_rets.insert(f.name.clone(), f.ret_ty.clone());
                }
                Item::Enum(e) => {
                    for (idx, v) in e.variants.iter().enumerate() {
                        self.enum_variants.insert(v.name.clone(), idx as i64);
                        self.enum_variants.insert(format!("{}.{}", e.name, v.name), idx as i64);
                        self.enum_variants.insert(format!("{}::{}", e.name, v.name), idx as i64);
                    }
                }
                _ => {}
            }
        }

        // _start at offset 0 of .text
        let entry_offset = 0usize;
        self.asm.bind("_start");
        // Initialize .bss bump arena cursor at BSS_VADDR[0..8] = BSS_VADDR + 64
        self.asm.mov_ru64(R10, BSS_VADDR);
        self.asm.mov_ru64(R11, BSS_VADDR + 64);
        self.asm.store_mem64(R10, 0, R11);

        if self.test_mode {
            self.asm.call("__ax_test_main");
        } else if program.items.iter().any(|i| matches!(i, Item::Fn(f) if f.name == "main")) {
            self.asm.call("fn_main");
        } else {
            self.asm.xor_rr(RAX, RAX);
        }
        // sys_exit(rax)
        self.asm.mov_rr(RDI, RAX);
        self.asm.mov_ri64(RAX, 60);
        self.asm.syscall();

        // Emit built-in bare-metal Linux syscall runtime routines
        self.emit_runtime();

        // Emit user functions
        for item in &program.items {
            if let Item::Fn(f) = item {
                if self.test_mode && f.name == "main" {
                    continue;
                }
                self.emit_fn(f);
            }
        }

        // Emit standalone test runner
        if self.test_mode {
            self.emit_test_runner(program);
        }

        let asm = std::mem::replace(&mut self.asm, Asm::new());
        let text_and_rodata = asm.finalize()?;
        Ok(build_elf64(&text_and_rodata, entry_offset))
    }

    pub fn write_executable(elf: &[u8], out_path: &str) -> Result<(), String> {
        fs::write(out_path, elf).map_err(|e| format!("failed to write `{}`: {}", out_path, e))?;
        #[cfg(unix)]
        {
            let mut perms = fs::metadata(out_path)
                .map_err(|e| format!("stat `{}` failed: {}", out_path, e))?
                .permissions();
            perms.set_mode(0o755);
            fs::set_permissions(out_path, perms)
                .map_err(|e| format!("chmod `{}` failed: {}", out_path, e))?;
        }
        Ok(())
    }

    fn emit_runtime(&mut self) {
        // __ax_str_len(rdi = cstr) -> rax = length
        self.asm.bind("__ax_str_len");
        self.asm.xor_rr(RAX, RAX);
        let l_loop = self.asm.fresh_label("sl_loop");
        let l_done = self.asm.fresh_label("sl_done");
        self.asm.mov_rr(R10, RDI);
        self.asm.bind(&l_loop);
        self.asm.push(RAX);
        self.asm.load_u8_to_rax(R10);
        self.asm.test_rr(RAX, RAX);
        self.asm.pop(RAX);
        self.asm.jcc(Cond::E, &l_done);
        self.asm.add_ri32(RAX, 1);
        self.asm.add_ri32(R10, 1);
        self.asm.jmp(&l_loop);
        self.asm.bind(&l_done);
        self.asm.ret();

        // __ax_write_cstr(rdi = fd, rsi = cstr)
        self.asm.bind("__ax_write_cstr");
        self.asm.push(RDI); // save fd
        self.asm.push(RSI); // save cstr
        self.asm.mov_rr(RDI, RSI);
        self.asm.call("__ax_str_len");
        self.asm.mov_rr(RDX, RAX); // len
        self.asm.pop(RSI);         // buf
        self.asm.pop(RDI);         // fd
        self.asm.mov_ri64(RAX, 1); // sys_write
        self.asm.syscall();
        self.asm.ret();

        // __ax_print_str(rdi = cstr)
        let nl = self.asm.intern_cstr("\n");
        self.asm.bind("__ax_print_str");
        self.asm.mov_rr(RSI, RDI);
        self.asm.mov_ri64(RDI, 1);
        self.asm.call("__ax_write_cstr");
        self.asm.mov_ri64(RDI, 1);
        self.asm.mov_r_rodata(RSI, &nl);
        self.asm.mov_ri64(RDX, 1);
        self.asm.mov_ri64(RAX, 1);
        self.asm.syscall();
        self.asm.ret();

        // __ax_print_str_inline(rdi = cstr) — without trailing newline
        self.asm.bind("__ax_print_str_inline");
        self.asm.mov_rr(RSI, RDI);
        self.asm.mov_ri64(RDI, 1);
        self.asm.call("__ax_write_cstr");
        self.asm.ret();

        // __ax_print_bool(rdi = 0|1)
        let s_true = self.asm.intern_cstr("true\n");
        let s_false = self.asm.intern_cstr("false\n");
        self.asm.bind("__ax_print_bool");
        let b_false = self.asm.fresh_label("pb_false");
        let b_done = self.asm.fresh_label("pb_done");
        self.asm.test_rr(RDI, RDI);
        self.asm.jcc(Cond::E, &b_false);
        self.asm.mov_r_rodata(RSI, &s_true);
        self.asm.mov_ri64(RDX, 5);
        self.asm.jmp(&b_done);
        self.asm.bind(&b_false);
        self.asm.mov_r_rodata(RSI, &s_false);
        self.asm.mov_ri64(RDX, 6);
        self.asm.bind(&b_done);
        self.asm.mov_ri64(RDI, 1);
        self.asm.mov_ri64(RAX, 1);
        self.asm.syscall();
        self.asm.ret();

        // __ax_print_i64(rdi = signed int)
        self.asm.bind("__ax_print_i64");
        self.asm.push(RBP);
        self.asm.mov_rr(RBP, RSP);
        self.asm.sub_rsp(48);
        self.asm.mov_rr(RAX, RDI); // value
        // buffer at [rbp-32 .. rbp-1], cursor RSI starts at rbp-1
        self.asm.lea_rbp(RSI, -1);
        // write trailing '\n'
        self.asm.push(RAX);
        self.asm.mov_ri64(RAX, 10);
        self.asm.store_byte_ptr(RSI, RAX);
        self.asm.pop(RAX);
        self.asm.sub_ri32(RSI, 1);

        // sign flag in R8
        self.asm.xor_rr(R8, R8);
        let p_pos = self.asm.fresh_label("pi_pos");
        self.asm.test_rr(RAX, RAX);
        self.asm.jcc(Cond::Ge, &p_pos);
        self.asm.mov_ri64(R8, 1);
        self.asm.neg(RAX);
        self.asm.bind(&p_pos);

        // Handle 0 & digits loop
        self.asm.mov_ri64(RCX, 10);
        let p_loop = self.asm.fresh_label("pi_loop");
        self.asm.bind(&p_loop);
        self.asm.cqo();
        self.asm.idiv(RCX); // rax = q, rdx = rem
        self.asm.add_ri32(RDX, b'0' as i32);
        self.asm.push(RAX);
        self.asm.mov_rr(RAX, RDX);
        self.asm.store_byte_ptr(RSI, RAX);
        self.asm.pop(RAX);
        self.asm.sub_ri32(RSI, 1);
        self.asm.test_rr(RAX, RAX);
        self.asm.jcc(Cond::Ne, &p_loop);

        let p_no_neg = self.asm.fresh_label("pi_noneg");
        self.asm.test_rr(R8, R8);
        self.asm.jcc(Cond::E, &p_no_neg);
        self.asm.mov_ri64(RAX, b'-' as i64);
        self.asm.store_byte_ptr(RSI, RAX);
        self.asm.sub_ri32(RSI, 1);
        self.asm.bind(&p_no_neg);

        self.asm.add_ri32(RSI, 1); // start of string
        self.asm.mov_rr(RDX, RBP);
        self.asm.sub_rr(RDX, RSI); // len = rbp - start
        self.asm.mov_ri64(RDI, 1);
        self.asm.mov_ri64(RAX, 1);
        self.asm.syscall();
        self.asm.mov_rr(RSP, RBP);
        self.asm.pop(RBP);
        self.asm.ret();

        // __ax_clock_ns() -> rax = monotonic ns via Linux sys_clock_gettime (228)
        self.asm.bind("__ax_clock_ns");
        self.asm.push(RBP);
        self.asm.mov_rr(RBP, RSP);
        self.asm.sub_rsp(32);
        self.asm.mov_ri64(RDI, 1); // CLOCK_MONOTONIC
        self.asm.mov_rr(RSI, RSP);
        self.asm.mov_ri64(RAX, 228); // sys_clock_gettime
        self.asm.syscall();
        self.asm.load_mem64(RAX, RSP, 0); // tv_sec
        self.asm.mov_ri64(RCX, 1_000_000_000);
        self.asm.imul_rr(RAX, RCX);
        self.asm.load_mem64(RDX, RSP, 8); // tv_nsec
        self.asm.add_rr(RAX, RDX);
        self.asm.mov_rr(RSP, RBP);
        self.asm.pop(RBP);
        self.asm.ret();

        // __ax_escape_html(rdi = input cstr) -> rax = escaped cstr in BSS bump arena
        self.asm.bind("__ax_escape_html");
        self.asm.push(RBX);
        self.asm.push(R12);
        self.asm.mov_ru64(R10, BSS_VADDR);
        self.asm.load_mem64(R12, R10, 0); // start of output buffer
        self.asm.mov_rr(RBX, R12);       // write cursor
        self.asm.mov_rr(R11, RDI);       // read cursor
        let eh_loop = self.asm.fresh_label("eh_loop");
        let eh_lt = self.asm.fresh_label("eh_lt");
        let eh_gt = self.asm.fresh_label("eh_gt");
        let eh_amp = self.asm.fresh_label("eh_amp");
        let eh_next = self.asm.fresh_label("eh_next");
        let eh_done = self.asm.fresh_label("eh_done");
        self.asm.bind(&eh_loop);
        self.asm.load_u8_to_rax(R11);
        self.asm.test_rr(RAX, RAX);
        self.asm.jcc(Cond::E, &eh_done);
        // Check '<' (60)
        self.asm.mov_ri64(RCX, b'<' as i64);
        self.asm.cmp_rr(RAX, RCX);
        self.asm.jcc(Cond::E, &eh_lt);
        // Check '>' (62)
        self.asm.mov_ri64(RCX, b'>' as i64);
        self.asm.cmp_rr(RAX, RCX);
        self.asm.jcc(Cond::E, &eh_gt);
        // Check '&' (38)
        self.asm.mov_ri64(RCX, b'&' as i64);
        self.asm.cmp_rr(RAX, RCX);
        self.asm.jcc(Cond::E, &eh_amp);
        // Plain char
        self.asm.store_byte_ptr(RBX, RAX);
        self.asm.add_ri32(RBX, 1);
        self.asm.jmp(&eh_next);

        self.asm.bind(&eh_lt);
        for ch in b"&lt;" {
            self.asm.mov_ri64(RAX, *ch as i64);
            self.asm.store_byte_ptr(RBX, RAX);
            self.asm.add_ri32(RBX, 1);
        }
        self.asm.jmp(&eh_next);

        self.asm.bind(&eh_gt);
        for ch in b"&gt;" {
            self.asm.mov_ri64(RAX, *ch as i64);
            self.asm.store_byte_ptr(RBX, RAX);
            self.asm.add_ri32(RBX, 1);
        }
        self.asm.jmp(&eh_next);

        self.asm.bind(&eh_amp);
        for ch in b"&amp;" {
            self.asm.mov_ri64(RAX, *ch as i64);
            self.asm.store_byte_ptr(RBX, RAX);
            self.asm.add_ri32(RBX, 1);
        }

        self.asm.bind(&eh_next);
        self.asm.add_ri32(R11, 1);
        self.asm.jmp(&eh_loop);

        self.asm.bind(&eh_done);
        self.asm.xor_rr(RAX, RAX);
        self.asm.store_byte_ptr(RBX, RAX); // NUL terminate
        self.asm.add_ri32(RBX, 1);
        // Align cursor up to 8 bytes and persist
        self.asm.add_ri32(RBX, 7);
        self.asm.mov_ri64(RCX, !7i64);
        self.asm.and_rr(RBX, RCX);
        self.asm.store_mem64(R10, 0, RBX);
        self.asm.mov_rr(RAX, R12);
        self.asm.pop(R12);
        self.asm.pop(RBX);
        self.asm.ret();

        // __ax_const_eq(rdi, rsi) -> rax = 0|1 (constant-time compare)
        self.asm.bind("__ax_const_eq");
        self.asm.xor_rr(R8, R8); // diff accumulator
        let ce_loop = self.asm.fresh_label("ce_loop");
        let ce_done = self.asm.fresh_label("ce_done");
        self.asm.bind(&ce_loop);
        self.asm.load_u8_to_rax(RDI);
        self.asm.mov_rr(RCX, RAX);
        self.asm.load_u8_to_rax(RSI);
        self.asm.mov_rr(RDX, RAX);
        self.asm.xor_rr(RAX, RCX);
        self.asm.or_rr(R8, RAX);
        // Stop only when BOTH hit NUL
        self.asm.or_rr(RCX, RDX);
        self.asm.test_rr(RCX, RCX);
        self.asm.jcc(Cond::E, &ce_done);
        self.asm.add_ri32(RDI, 1);
        self.asm.add_ri32(RSI, 1);
        self.asm.jmp(&ce_loop);
        self.asm.bind(&ce_done);
        self.asm.test_rr(R8, R8);
        self.asm.setcc_rax(Cond::E);
        self.asm.ret();

        // Panic stubs (write to stderr fd=2, exit with Axiom panic code)
        self.emit_panic_stub("__ax_panic_overflow", "AXIOM PANIC: integer overflow\n", 103);
        self.emit_panic_stub("__ax_panic_divzero", "AXIOM PANIC: division by zero\n", 106);
        self.emit_panic_stub("__ax_panic_assert", "AXIOM ASSERT FAILED\n", 109);
        self.emit_panic_stub("__ax_panic_pre", "AXIOM CONTRACT VIOLATION: precondition failed\n", 110);
        self.emit_panic_stub("__ax_panic_post", "AXIOM CONTRACT VIOLATION: postcondition failed\n", 111);
    }

    fn emit_panic_stub(&mut self, label: &str, msg: &str, code: i64) {
        let ro = self.asm.intern_cstr(msg);
        self.asm.bind(label);
        self.asm.mov_ri64(RDI, 2); // stderr
        self.asm.mov_r_rodata(RSI, &ro);
        self.asm.call("__ax_write_cstr");
        self.asm.mov_ri64(RDI, code);
        self.asm.mov_ri64(RAX, 60);
        self.asm.syscall();
    }

    fn emit_fn(&mut self, f: &FnDecl) {
        self.locals.clear();
        self.local_types.clear();
        self.loop_stack.clear();
        self.stack_used = 0;
        self.cur_fn_name = f.name.clone();
        self.cur_fn_posts = f.post.clone();
        self.cur_fn_epilogue = self.asm.fresh_label(&format!("epi_{}", f.name));

        // Pre-allocate stack frame slots (params + locals)
        let mut slot_names: Vec<(String, TypeExpr)> = Vec::new();
        for p in &f.params {
            slot_names.push((p.name.clone(), p.ty.clone()));
        }
        collect_locals(&f.body, &mut slot_names);
        // Reserve `ret` slot for postcondition checks
        slot_names.push(("ret".to_string(), f.ret_ty.clone()));
        // Extra scratch slots for `arena` save/restore
        for (name, ty) in slot_names {
            if !self.locals.contains_key(&name) {
                self.stack_used += 8;
                self.locals.insert(name.clone(), -self.stack_used);
                self.local_types.insert(name, ty);
            }
        }
        // Align stack size to 16 bytes for SysV AMD64 ABI
        let frame_size = ((self.stack_used + 15) / 16) * 16 + 16;

        self.asm.bind(&format!("fn_{}", f.name));
        self.asm.push(RBP);
        self.asm.mov_rr(RBP, RSP);
        self.asm.sub_rsp(frame_size);

        // Spill incoming register parameters to stack slots
        for (i, p) in f.params.iter().enumerate() {
            if i < ARG_REGS.len() {
                let disp = self.locals[&p.name];
                self.asm.store_rbp(disp, ARG_REGS[i]);
            }
        }

        // Runtime precondition enforcement in Safe profile
        if self.profile == BuildProfile::Safe {
            for pre in &f.pre {
                self.emit_expr(pre);
                let ok_lbl = self.asm.fresh_label("pre_ok");
                self.asm.test_rr(RAX, RAX);
                self.asm.jcc(Cond::Ne, &ok_lbl);
                self.asm.call("__ax_panic_pre");
                self.asm.bind(&ok_lbl);
            }
        }

        self.emit_block(&f.body);
        if f.name == "main" {
            self.asm.xor_rr(RAX, RAX);
        }

        self.asm.bind(&self.cur_fn_epilogue.clone());
        self.asm.mov_rr(RSP, RBP);
        self.asm.pop(RBP);
        self.asm.ret();
    }

    fn emit_test_runner(&mut self, program: &Program) {
        let s_hdr = self.asm.intern_cstr("  [TEST] ");
        let s_pass = self.asm.intern_cstr(" ... PASS\n");
        let s_summary = self.asm.intern_cstr("All native tests passed.\n");

        let mut test_fns = Vec::new();
        for (idx, item) in program.items.iter().enumerate() {
            if let Item::Test(t) = item {
                let tfn = format!("__ax_t_{}", idx);
                let fake_fn = FnDecl {
                    attrs: vec![],
                    has_doc: false,
                    doc_text: String::new(),
                    is_pub: false,
                    is_async: false,
                    name: tfn.clone(),
                    params: vec![],
                    ret_ty: TypeExpr::Unit,
                    effects: None,
                    pre: vec![],
                    post: vec![],
                    inv: vec![],
                    budget_steps: None,
                    budget_alloc: None,
                    body: t.body.clone(),
                    span: t.span,
                    end_line: t.span.line,
                };
                self.emit_fn(&fake_fn);
                test_fns.push((format!("fn_{}", tfn), t.name.clone()));
            }
        }

        self.asm.bind("__ax_test_main");
        self.asm.push(RBP);
        self.asm.mov_rr(RBP, RSP);
        for (lbl, name) in &test_fns {
            let s_name = self.asm.intern_cstr(name);
            self.asm.mov_r_rodata(RDI, &s_hdr);
            self.asm.call("__ax_print_str_inline");
            self.asm.mov_r_rodata(RDI, &s_name);
            self.asm.call("__ax_print_str_inline");
            self.asm.call(lbl);
            self.asm.mov_r_rodata(RDI, &s_pass);
            self.asm.call("__ax_print_str_inline");
        }
        self.asm.mov_r_rodata(RDI, &s_summary);
        self.asm.call("__ax_print_str_inline");
        self.asm.xor_rr(RAX, RAX);
        self.asm.mov_rr(RSP, RBP);
        self.asm.pop(RBP);
        self.asm.ret();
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
                if name != "_" {
                    let inferred = ty
                        .clone()
                        .or_else(|| init.as_ref().map(|e| self.infer_type(e)))
                        .unwrap_or(TypeExpr::Named("i64".to_string()));
                    self.local_types.insert(name.clone(), inferred);
                }
                if let Some(e) = init {
                    self.emit_expr(e);
                    if name != "_" {
                        let disp = self.locals[name];
                        self.asm.store_rbp(disp, RAX);
                    }
                } else if name != "_" {
                    let disp = self.locals[name];
                    self.asm.xor_rr(RAX, RAX);
                    self.asm.store_rbp(disp, RAX);
                }
            }
            Stmt::Assign { target, value, .. } => {
                self.emit_expr(value);
                if let ExprKind::Ident(n) = &target.kind {
                    if let Some(&disp) = self.locals.get(n) {
                        self.asm.store_rbp(disp, RAX);
                    }
                }
            }
            Stmt::Return { value, .. } => {
                if let Some(v) = value {
                    self.emit_expr(v);
                    if self.profile == BuildProfile::Safe
                        && self.cur_fn_name != "main"
                        && !self.cur_fn_posts.is_empty()
                    {
                        let ret_disp = self.locals["ret"];
                        self.asm.store_rbp(ret_disp, RAX);
                        let posts = self.cur_fn_posts.clone();
                        for p in &posts {
                            self.emit_expr(p);
                            let ok_lbl = self.asm.fresh_label("post_ok");
                            self.asm.test_rr(RAX, RAX);
                            self.asm.jcc(Cond::Ne, &ok_lbl);
                            self.asm.call("__ax_panic_post");
                            self.asm.bind(&ok_lbl);
                        }
                        self.asm.load_rbp(RAX, ret_disp);
                    }
                } else {
                    self.asm.xor_rr(RAX, RAX);
                }
                let epi = self.cur_fn_epilogue.clone();
                self.asm.jmp(&epi);
            }
            Stmt::Break { .. } => {
                if let Some((brk, _)) = self.loop_stack.last().cloned() {
                    self.asm.jmp(&brk);
                }
            }
            Stmt::Continue { .. } => {
                if let Some((_, cont)) = self.loop_stack.last().cloned() {
                    self.asm.jmp(&cont);
                }
            }
            Stmt::Assert { cond, .. } => {
                self.emit_expr(cond);
                let ok_lbl = self.asm.fresh_label("as_ok");
                self.asm.test_rr(RAX, RAX);
                self.asm.jcc(Cond::Ne, &ok_lbl);
                self.asm.call("__ax_panic_assert");
                self.asm.bind(&ok_lbl);
            }
            Stmt::If { cond, then_block, else_block, .. } => {
                let l_else = self.asm.fresh_label("else");
                let l_end = self.asm.fresh_label("ifend");
                self.emit_expr(cond);
                self.asm.test_rr(RAX, RAX);
                if else_block.is_some() {
                    self.asm.jcc(Cond::E, &l_else);
                    self.emit_block(then_block);
                    self.asm.jmp(&l_end);
                    self.asm.bind(&l_else);
                    if let Some(eb) = else_block {
                        self.emit_block(eb);
                    }
                    self.asm.bind(&l_end);
                } else {
                    self.asm.jcc(Cond::E, &l_end);
                    self.emit_block(then_block);
                    self.asm.bind(&l_end);
                }
            }
            Stmt::While { cond, body, .. } => {
                let l_head = self.asm.fresh_label("whead");
                let l_end = self.asm.fresh_label("wend");
                self.loop_stack.push((l_end.clone(), l_head.clone()));
                self.asm.bind(&l_head);
                self.emit_expr(cond);
                self.asm.test_rr(RAX, RAX);
                self.asm.jcc(Cond::E, &l_end);
                self.emit_block(body);
                self.asm.jmp(&l_head);
                self.asm.bind(&l_end);
                self.loop_stack.pop();
            }
            Stmt::For { var, start, end, body, .. } => {
                let l_head = self.asm.fresh_label("fhead");
                let l_step = self.asm.fresh_label("fstep");
                let l_end = self.asm.fresh_label("fend");
                let disp = self.locals[var];
                self.emit_expr(start);
                self.asm.store_rbp(disp, RAX);
                self.loop_stack.push((l_end.clone(), l_step.clone()));
                self.asm.bind(&l_head);
                self.emit_expr(end);
                self.asm.mov_rr(RCX, RAX);
                self.asm.load_rbp(RAX, disp);
                self.asm.cmp_rr(RAX, RCX);
                self.asm.jcc(Cond::Ge, &l_end);
                self.emit_block(body);
                self.asm.bind(&l_step);
                self.asm.load_rbp(RAX, disp);
                self.asm.add_ri32(RAX, 1);
                self.asm.store_rbp(disp, RAX);
                self.asm.jmp(&l_head);
                self.asm.bind(&l_end);
                self.loop_stack.pop();
            }
            Stmt::Arena { body, .. } => {
                // Save bump-arena cursor in stack slot, execute block, restore cursor in O(1)!
                self.asm.mov_ru64(R10, BSS_VADDR);
                self.asm.load_mem64(RAX, R10, 0);
                self.asm.push(RAX);
                self.asm.push(RAX); // keep 16-byte stack alignment
                self.emit_block(body);
                self.asm.pop(RAX);
                self.asm.pop(RAX);
                self.asm.mov_ru64(R10, BSS_VADDR);
                self.asm.store_mem64(R10, 0, RAX);
            }
            Stmt::Unsafe { body, .. } | Stmt::Spawn { body, .. } => {
                self.emit_block(body);
            }
            Stmt::Match { expr, arms, .. } => {
                let l_end = self.asm.fresh_label("mend");
                self.emit_expr(expr);
                self.asm.push(RAX);
                self.asm.push(RAX); // 16-byte align
                for arm in arms {
                    let l_next = self.asm.fresh_label("mnext");
                    match &arm.pattern {
                        Pattern::Wildcard => {}
                        Pattern::Bool(b) => {
                            self.asm.load_mem64(RAX, RSP, 0);
                            self.asm.mov_ri64(RCX, if *b { 1 } else { 0 });
                            self.asm.cmp_rr(RAX, RCX);
                            self.asm.jcc(Cond::Ne, &l_next);
                        }
                        Pattern::Int(n) => {
                            self.asm.load_mem64(RAX, RSP, 0);
                            self.asm.mov_ri64(RCX, *n);
                            self.asm.cmp_rr(RAX, RCX);
                            self.asm.jcc(Cond::Ne, &l_next);
                        }
                        Pattern::Variant { name, .. } => {
                            if let Some(&tag) = self.enum_variants.get(name) {
                                self.asm.load_mem64(RAX, RSP, 0);
                                self.asm.mov_ri64(RCX, tag);
                                self.asm.cmp_rr(RAX, RCX);
                                self.asm.jcc(Cond::Ne, &l_next);
                            }
                        }
                        _ => {}
                    }
                    self.emit_block(&arm.body);
                    self.asm.jmp(&l_end);
                    self.asm.bind(&l_next);
                }
                self.asm.bind(&l_end);
                self.asm.pop(RAX);
                self.asm.pop(RAX);
            }
            Stmt::Expr { expr, .. } => {
                self.emit_expr(expr);
            }
            Stmt::ForEach { .. } => {}
        }
    }

    fn emit_expr(&mut self, expr: &Expr) {
        match &expr.kind {
            ExprKind::Int(v, _) => self.asm.mov_ri64(RAX, *v),
            ExprKind::Bool(b) => self.asm.mov_ri64(RAX, if *b { 1 } else { 0 }),
            ExprKind::Char(c) => self.asm.mov_ri64(RAX, *c as i64),
            ExprKind::Str(s) => {
                let ro = self.asm.intern_cstr(s);
                self.asm.mov_r_rodata(RAX, &ro);
            }
            ExprKind::Unit => self.asm.xor_rr(RAX, RAX),
            ExprKind::Ident(name) => {
                if let Some(&disp) = self.locals.get(name) {
                    self.asm.load_rbp(RAX, disp);
                } else if let Some(&cval) = self.consts.get(name) {
                    self.asm.mov_ri64(RAX, cval);
                } else if let Some(&tag) = self.enum_variants.get(name) {
                    self.asm.mov_ri64(RAX, tag);
                } else {
                    self.asm.xor_rr(RAX, RAX);
                }
            }
            ExprKind::Group(e) => self.emit_expr(e),
            ExprKind::Unary { op, expr: inner } => {
                self.emit_expr(inner);
                match op {
                    UnOp::Neg => self.asm.neg(RAX),
                    UnOp::Not => {
                        self.asm.test_rr(RAX, RAX);
                        self.asm.setcc_rax(Cond::E);
                    }
                    UnOp::BitNot => self.asm.not(RAX),
                    UnOp::Ref | UnOp::MutRef | UnOp::Own => {}
                }
            }
            ExprKind::Binary { op, lhs, rhs } => {
                // Short-circuit && and ||
                if matches!(op, BinOp::And) {
                    let l_false = self.asm.fresh_label("and_f");
                    let l_end = self.asm.fresh_label("and_e");
                    self.emit_expr(lhs);
                    self.asm.test_rr(RAX, RAX);
                    self.asm.jcc(Cond::E, &l_false);
                    self.emit_expr(rhs);
                    self.asm.test_rr(RAX, RAX);
                    self.asm.setcc_rax(Cond::Ne);
                    self.asm.jmp(&l_end);
                    self.asm.bind(&l_false);
                    self.asm.xor_rr(RAX, RAX);
                    self.asm.bind(&l_end);
                    return;
                }
                if matches!(op, BinOp::Or) {
                    let l_true = self.asm.fresh_label("or_t");
                    let l_end = self.asm.fresh_label("or_e");
                    self.emit_expr(lhs);
                    self.asm.test_rr(RAX, RAX);
                    self.asm.jcc(Cond::Ne, &l_true);
                    self.emit_expr(rhs);
                    self.asm.test_rr(RAX, RAX);
                    self.asm.setcc_rax(Cond::Ne);
                    self.asm.jmp(&l_end);
                    self.asm.bind(&l_true);
                    self.asm.mov_ri64(RAX, 1);
                    self.asm.bind(&l_end);
                    return;
                }

                self.emit_expr(lhs);
                self.asm.push(RAX);
                self.emit_expr(rhs);
                self.asm.mov_rr(RCX, RAX); // rhs in RCX
                self.asm.pop(RAX);         // lhs in RAX

                let safe = self.profile == BuildProfile::Safe;
                match op {
                    BinOp::Add => {
                        self.asm.add_rr(RAX, RCX);
                        if safe { self.asm.jcc(Cond::O, "__ax_panic_overflow"); }
                    }
                    BinOp::Sub => {
                        self.asm.sub_rr(RAX, RCX);
                        if safe { self.asm.jcc(Cond::O, "__ax_panic_overflow"); }
                    }
                    BinOp::Mul => {
                        self.asm.imul_rr(RAX, RCX);
                        if safe { self.asm.jcc(Cond::O, "__ax_panic_overflow"); }
                    }
                    BinOp::Div => {
                        if safe {
                            let ok = self.asm.fresh_label("dv_ok");
                            self.asm.test_rr(RCX, RCX);
                            self.asm.jcc(Cond::Ne, &ok);
                            self.asm.call("__ax_panic_divzero");
                            self.asm.bind(&ok);
                        }
                        self.asm.cqo();
                        self.asm.idiv(RCX);
                    }
                    BinOp::Rem => {
                        if safe {
                            let ok = self.asm.fresh_label("rm_ok");
                            self.asm.test_rr(RCX, RCX);
                            self.asm.jcc(Cond::Ne, &ok);
                            self.asm.call("__ax_panic_divzero");
                            self.asm.bind(&ok);
                        }
                        self.asm.cqo();
                        self.asm.idiv(RCX);
                        self.asm.mov_rr(RAX, RDX);
                    }
                    BinOp::Eq => { self.asm.cmp_rr(RAX, RCX); self.asm.setcc_rax(Cond::E); }
                    BinOp::Ne => { self.asm.cmp_rr(RAX, RCX); self.asm.setcc_rax(Cond::Ne); }
                    BinOp::Lt => { self.asm.cmp_rr(RAX, RCX); self.asm.setcc_rax(Cond::L); }
                    BinOp::Le => { self.asm.cmp_rr(RAX, RCX); self.asm.setcc_rax(Cond::Le); }
                    BinOp::Gt => { self.asm.cmp_rr(RAX, RCX); self.asm.setcc_rax(Cond::G); }
                    BinOp::Ge => { self.asm.cmp_rr(RAX, RCX); self.asm.setcc_rax(Cond::Ge); }
                    BinOp::BitAnd => self.asm.and_rr(RAX, RCX),
                    BinOp::BitOr => self.asm.or_rr(RAX, RCX),
                    BinOp::BitXor => self.asm.xor_rr(RAX, RCX),
                    BinOp::Shl => self.asm.shl_rax_cl(),
                    BinOp::Shr => self.asm.sar_rax_cl(),
                    BinOp::And | BinOp::Or => unreachable!(),
                }
            }
            ExprKind::Call { callee, args } => {
                let name = expr_path(callee);
                // Evaluate args onto stack right-to-left (keeps nested calls completely safe!)
                for a in args.iter().rev() {
                    self.emit_expr(a);
                    self.asm.push(RAX);
                }
                for i in 0..args.len().min(ARG_REGS.len()) {
                    self.asm.pop(ARG_REGS[i]);
                }

                match name.as_str() {
                    "print" | "println" | "io.print" | "io.println" => {
                        let ty = args.first().map(|a| self.infer_type(a)).unwrap_or(TypeExpr::Named("i64".into()));
                        let inner = unwrap_sec_type(&ty);
                        match inner {
                            TypeExpr::Named(s) if s == "Str" => self.asm.call("__ax_print_str"),
                            TypeExpr::Named(s) if s == "bool" => self.asm.call("__ax_print_bool"),
                            _ => self.asm.call("__ax_print_i64"),
                        }
                    }
                    "str_len" => self.asm.call("__ax_str_len"),
                    "escape_html" => self.asm.call("__ax_escape_html"),
                    "sanitize_sql" | "sanitize_path" | "sanitize_cmd" | "sanitize_url" | "sanitize_log" => {
                        self.asm.mov_rr(RAX, RDI);
                    }
                    "crypto.const_eq" => self.asm.call("__ax_const_eq"),
                    "clock_ns" | "clock.now_ns" => self.asm.call("__ax_clock_ns"),
                    "cap_clock" => self.asm.xor_rr(RAX, RAX),
                    "abs" => {
                        let pos = self.asm.fresh_label("abs_p");
                        self.asm.mov_rr(RAX, RDI);
                        self.asm.test_rr(RAX, RAX);
                        self.asm.jcc(Cond::Ge, &pos);
                        self.asm.neg(RAX);
                        self.asm.bind(&pos);
                    }
                    "min" => {
                        let done = self.asm.fresh_label("min_d");
                        self.asm.mov_rr(RAX, RDI);
                        self.asm.cmp_rr(RDI, RSI);
                        self.asm.jcc(Cond::Le, &done);
                        self.asm.mov_rr(RAX, RSI);
                        self.asm.bind(&done);
                    }
                    "max" => {
                        let done = self.asm.fresh_label("max_d");
                        self.asm.mov_rr(RAX, RDI);
                        self.asm.cmp_rr(RDI, RSI);
                        self.asm.jcc(Cond::Ge, &done);
                        self.asm.mov_rr(RAX, RSI);
                        self.asm.bind(&done);
                    }
                    _ => {
                        let short = name.rsplit('.').next().unwrap_or(&name);
                        self.asm.call(&format!("fn_{}", short));
                    }
                }
            }
            ExprKind::IfExpr { cond, then_expr, else_expr } => {
                let l_else = self.asm.fresh_label("ie_else");
                let l_end = self.asm.fresh_label("ie_end");
                self.emit_expr(cond);
                self.asm.test_rr(RAX, RAX);
                self.asm.jcc(Cond::E, &l_else);
                self.emit_expr(then_expr);
                self.asm.jmp(&l_end);
                self.asm.bind(&l_else);
                self.emit_expr(else_expr);
                self.asm.bind(&l_end);
            }
            ExprKind::Cast { expr: inner, .. } | ExprKind::Try(inner) => self.emit_expr(inner),
            _ => self.asm.xor_rr(RAX, RAX),
        }
    }

    fn infer_type(&self, expr: &Expr) -> TypeExpr {
        match &expr.kind {
            ExprKind::Int(_, _) => TypeExpr::Named("i64".into()),
            ExprKind::Bool(_) => TypeExpr::Named("bool".into()),
            ExprKind::Str(_) => TypeExpr::Named("Str".into()),
            ExprKind::Ident(n) => self.local_types.get(n).cloned().unwrap_or(TypeExpr::Named("i64".into())),
            ExprKind::Group(e) => self.infer_type(e),
            ExprKind::Binary { op, .. } if op.is_cmp() || matches!(op, BinOp::And | BinOp::Or) => {
                TypeExpr::Named("bool".into())
            }
            ExprKind::Call { callee, .. } => {
                let name = expr_path(callee);
                match name.as_str() {
                    "escape_html" | "sanitize_sql" | "sanitize_path" | "sanitize_cmd" | "sanitize_url" | "sanitize_log" => {
                        TypeExpr::Named("Str".into())
                    }
                    "crypto.const_eq" => TypeExpr::Named("bool".into()),
                    _ => self.fn_rets.get(&name).cloned().unwrap_or(TypeExpr::Named("i64".into())),
                }
            }
            _ => TypeExpr::Named("i64".into()),
        }
    }
}

fn unwrap_sec_type(ty: &TypeExpr) -> TypeExpr {
    match ty {
        TypeExpr::Generic(n, args)
            if matches!(n.as_str(), "Sanitized" | "Tainted" | "Secret") && !args.is_empty() =>
        {
            args[0].clone()
        }
        other => other.clone(),
    }
}

fn expr_path(expr: &Expr) -> String {
    match &expr.kind {
        ExprKind::Ident(s) => s.clone(),
        ExprKind::Field { object, field } => format!("{}.{}", expr_path(object), field),
        _ => String::new(),
    }
}

fn eval_const_i64(expr: &Expr, consts: &HashMap<String, i64>) -> Option<i64> {
    match &expr.kind {
        ExprKind::Int(v, _) => Some(*v),
        ExprKind::Bool(b) => Some(if *b { 1 } else { 0 }),
        ExprKind::Ident(n) => consts.get(n).copied(),
        ExprKind::Unary { op: UnOp::Neg, expr: e } => Some(-eval_const_i64(e, consts)?),
        ExprKind::Binary { op, lhs, rhs } => {
            let a = eval_const_i64(lhs, consts)?;
            let b = eval_const_i64(rhs, consts)?;
            match op {
                BinOp::Add => a.checked_add(b),
                BinOp::Sub => a.checked_sub(b),
                BinOp::Mul => a.checked_mul(b),
                BinOp::Div if b != 0 => Some(a / b),
                BinOp::Rem if b != 0 => Some(a % b),
                _ => None,
            }
        }
        ExprKind::Group(e) => eval_const_i64(e, consts),
        _ => None,
    }
}

fn collect_locals(block: &Block, out: &mut Vec<(String, TypeExpr)>) {
    for s in &block.stmts {
        match s {
            Stmt::Let { name, ty, .. } if name != "_" => {
                out.push((name.clone(), ty.clone().unwrap_or(TypeExpr::Named("i64".into()))));
            }
            Stmt::For { var, body, .. } => {
                out.push((var.clone(), TypeExpr::Named("i64".into())));
                collect_locals(body, out);
            }
            Stmt::If { then_block, else_block, .. } => {
                collect_locals(then_block, out);
                if let Some(eb) = else_block {
                    collect_locals(eb, out);
                }
            }
            Stmt::While { body, .. } | Stmt::Arena { body, .. } | Stmt::Unsafe { body, .. } | Stmt::Spawn { body, .. } => {
                collect_locals(body, out);
            }
            Stmt::Match { arms, .. } => {
                for a in arms {
                    collect_locals(&a.body, out);
                }
            }
            _ => {}
        }
    }
}
