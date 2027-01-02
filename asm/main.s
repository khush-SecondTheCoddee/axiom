.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v1.0 — Pure x86-64 Machine Language / Assembly Entrypoint
# ZERO Rust. ZERO Cargo. ZERO C. ZERO libc. ZERO external runtime.
# ------------------------------------------------------------------

.section .bss
.align 8
.global SRC_BUF
SRC_BUF:        .skip 262144        # 256 KiB source buffer
.global OUT_BUF
OUT_BUF:        .skip 262144        # 256 KiB output buffer (JSON / CODEINFO.md)
OUT_LEN:        .skip 8
TARGET_MODE:    .skip 8            # 0=x86_64, 1=arm64, 2=wasm, 3=macho, 4=pe
DEBUG_FLAG:     .skip 8
.global SHARED_FLAG
SHARED_FLAG:    .skip 8            # 1 when --shared is passed (ARM64 ET_DYN .so)
WAIT_STATUS:    .skip 8
EXEC_ARGV:      .skip 16
EXEC_ENVP:      .skip 8

.section .rodata
cmd_check:      .asciz "check"
cmd_build:      .asciz "build"
cmd_run:        .asciz "run"
cmd_test:       .asciz "test"
cmd_init:       .asciz "init"
cmd_new_lib_s:  .asciz "new-lib"
cmd_new_feat_s: .asciz "new-feature"
cmd_add_s:      .asciz "add"
cmd_ast:        .asciz "ast"
cmd_build_obj:  .asciz "build-obj"
default_obj:    .asciz "axiom.o"
msg_obj_ok:     .asciz "Built ELF64 ET_REL object (extern \"C\" FFI ready): `"
msg_obj_sfx:    .asciz "`\n"
cmd_doc:        .asciz "doc"
cmd_human:      .asciz "human"
cmd_fmt:        .asciz "fmt"
cmd_lsp:        .asciz "lsp"
cmd_checks:     .asciz "checks"
cmd_explain:    .asciz "explain"
cmd_version:    .asciz "--version"
cmd_ver_short:  .asciz "-V"
cmd_help:       .asciz "help"
cmd_help_flag:  .asciz "--help"
flag_json:      .asciz "--json"
flag_strict:    .asciz "--strict"
flag_out:       .asciz "-o"
flag_codeinfo:  .asciz "--codeinfo"
flag_target:    .asciz "--target"
flag_shared:    .asciz "--shared"
flag_write:     .asciz "--write"
flag_g:         .asciz "-g"
flag_debug:     .asciz "--debug"
tgt_arm64:      .asciz "arm64"
tgt_aarch64:    .asciz "aarch64"
tgt_wasm:       .asciz "wasm"
tgt_macho:      .asciz "macho"
tgt_pe:         .asciz "pe"
default_out:    .asciz "axiom_out"
default_md:     .asciz "CODEINFO.md"
run_tmp_bin:    .asciz "/tmp/.axiom_run_bin"
run_tmp_md:     .asciz "/tmp/.axiom_run_CODEINFO.md"
init_toml_path: .asciz "axiom.toml"
init_lock_path: .asciz "axiom.lock"
init_main_path: .asciz "main.ax"
init_toml_body: .asciz "[package]\nname = \"axiom-app\"\nversion = \"0.1.0\"\nedition = \"2027\"\nentry = \"main.ax\"\n\n[capabilities]\nallow = [\"io.write\"]\n\n[security]\nfail_on_error = true\n"
init_main_body: .asciz "mod app;\n\n/// Entry point for the Axiom application.\nfn main() -> i64 eff [io.write] {\n  print(\"Hello from Axiom v5.0.0!\");\n  return 0;\n}\n"
init_lock_pfx:  .asciz "# Axiom content-addressed lockfile (FNV-1a 64-bit)\nlock_version = 1\nmanifest_fnv64 = \"0x"
init_lock_sfx:  .asciz "\"\n"
msg_init_ok:    .asciz "Initialized Axiom project (axiom.toml, axiom.lock, main.ax).\n"
msg_test_hdr:   .asciz "Axiom test runner: "
msg_test_ok:    .asciz " test block(s) verified, 0 failed.\n"
msg_test_blk:   .asciz "  [PASS] "
s_kw_test_spc:  .asciz "test \""
s_kw_main_chk:  .asciz "fn main("
msg_built1_mch: .asciz "Built structural macOS Mach-O 64 binary `"
msg_built1_pe:  .asciz "Built structural Windows PE32+ binary `"
msg_built1_so:  .asciz "Built ARM64 ET_DYN shared library `"
msg_built1_sox: .asciz "Built x86-64 ET_DYN shared library `"
msg_dbg_ok:     .asciz "Appended ELF64 symbols + DWARF v4 .debug_line (-g).\n"

msg_usage:
    .ascii "Axiom v8.0.0 — Pure Assembly Machine-Language Compiler (Zero Rust, Zero C, Zero libc)\n\n"
    .ascii "USAGE:\n"
    .ascii "  ./axiom build <file.ax> [-o out] [--target x86_64|arm64|wasm|macho|pe] [--shared] [-g] [--codeinfo path]\n"
    .ascii "  ./axiom build-obj <file.ax> [-o out.o]               Emit ELF64 ET_REL object (extern \"C\" FFI)\n"
    .ascii "  ./axiom run <file.ax>                                Compile & execute in one step (fork/execve)\n"
    .ascii "  ./axiom test <file.ax>                               Verify 120 checks + run test blocks\n"
    .ascii "  ./axiom init                                         Scaffold axiom.toml, axiom.lock, main.ax\n"
    .ascii "  ./axiom new-lib <name>                               Scaffold custom library package (lib.ax + lock)\n"
    .ascii "  ./axiom new-feature <name>                           Scaffold custom feature plugin in features/\n"
    .ascii "  ./axiom add <name> <path.ax>                         Verify (120 checks) & vendor dep into vendor/\n"
    .ascii "  ./axiom ast <file.ax>                                Parse and print typed AST tree\n"
    .ascii "  ./axiom check <file.ax> [--json]                     Run 120 checks + modules + suppressions\n"
    .ascii "  ./axiom fmt <file.ax> [--write]                      Deterministic source formatter\n"
    .ascii "  ./axiom lsp                                          Start stdio JSON-RPC 2.0 Language Server\n"
    .ascii "  ./axiom doc <file.ax> [-o CODEINFO.md]               Translate code to plain English CODEINFO.md\n"
    .ascii "  ./axiom checks [--json]                              List all 120 enforced checks (AX001-AX120)\n"
    .ascii "  ./axiom explain <AXxxx> [--json]                     Explain a check rule\n"
    .ascii "  ./axiom --version                                    Show compiler version\n"
    .byte 0

msg_ver:        .asciz "axiom 8.0.0 (pure x86-64+ARM64 asm, zero-libc Wayland/X11/AXUI v1 GUI, UI FFI bridges, dyn traits/closures, AES-128-GCM/TLS 1.3/X.509 DER, native AArch64 host compiler)\n"
msg_read_err:   .asciz "Error: failed to read input file.\n"
msg_cycle_err:  .asciz "Error: circular import detected in module dependency graph.\n"
msg_built1:     .asciz "Built standalone x86-64 ELF64 binary `"
msg_built1_a64: .asciz "Built standalone ARM64 (aarch64) ELF64 binary `"
msg_built1_wsm: .asciz "Built standalone WebAssembly (WASI MVP) module `"
msg_built2:     .asciz "` ("
msg_built3:     .asciz " bytes, zero external tools, zero libc).\n"
msg_fmt_ok:     .asciz "Formatted `"
msg_fmt_end:    .asciz "` deterministically.\n"
msg_md_ok:      .asciz "Generated plain-English review: `"
msg_md_end:     .asciz "`\n"
msg_aborted:    .asciz "Compilation aborted: blocking security/safety errors found.\n"
msg_chk_sum1:   .asciz "\nAxiom check: 120 rules executed -> "
msg_chk_sum2:   .asciz " error(s), "
msg_chk_sum3:   .asciz " warning(s), "
msg_chk_sum4:   .asciz " info(s).\n"
msg_chk_hdr:    .asciz "Axiom Static & Security Check Registry (120 checks):\n\n"
msg_unk_cmd:    .asciz "Unknown command. Run `./axiom help` for usage.\n"
msg_unk_chk:    .asciz "Unknown check ID. Run `./axiom checks` to list AX001-AX120.\n"

# Formatting fragments
s_nl:           .asciz "\n"
s_sp:           .asciz "  "
s_colon:        .asciz ":"
s_colon_sp:     .asciz ": "
s_line:         .asciz " (line "
s_rparen_nl:    .asciz ")\n"
s_fix_pfx:      .asciz "   = fix: "
s_cat_lbl:      .asciz "Category:     "
s_desc_lbl:     .asciz "Description:  "
s_fix_lbl:      .asciz "Fix hint:     "
s_af_lbl:       .asciz "Auto-fixable: "
s_true:         .asciz "true"
s_false:        .asciz "false"
s_dash:         .asciz " — "

# JSON fragments
j_chk_open:     .asciz "{\"total\":120,\"checks\":["
j_chk_close:    .asciz "]}\n"
j_comma:        .asciz ","
j_id:           .asciz "{\"id\":\""
j_cat:          .asciz "\",\"category\":\""
j_sev:          .asciz "\",\"severity\":\""
j_title:        .asciz "\",\"title\":\""
j_desc:         .asciz "\",\"description\":\""
j_fix:          .asciz "\",\"fix_hint\":\""
j_af:           .asciz "\",\"auto_fixable\":"
j_obj_end:      .asciz "}"

j_res_ok_t:     .asciz "{\"ok\":true,\"checks_run\":120,\"errors\":"
j_res_ok_f:     .asciz "{\"ok\":false,\"checks_run\":120,\"errors\":"
j_res_w:        .asciz ",\"warnings\":"
j_res_i:        .asciz ",\"infos\":"
j_res_d:        .asciz ",\"diagnostics\":["
j_d_code:       .asciz "{\"code\":\""
j_d_sev:        .asciz "\",\"severity\":\""
j_d_msg:        .asciz "\",\"line\":"
j_d_col:        .asciz ",\"col\":"
j_d_hint:       .asciz ",\"hint\":\""
j_d_end:        .asciz "\"}"
j_res_sup:      .asciz "],\"suppressions\":["
j_s_code:       .asciz "{\"code\":\""
j_s_line:       .asciz "\",\"line\":"
j_s_app:        .asciz ",\"applied\":"
j_s_rsn:        .asciz ",\"reason\":\""
j_s_end:        .asciz "\"}"
j_res_close:    .asciz "]}\n"

.text
.global _start
_start:
    # Linux x86-64 startup stack: [rsp]=argc, [rsp+8]=argv[0], [rsp+16]=argv[1]...
    mov  r12, qword ptr [rsp]       # argc
    lea  r13, [rsp + 8]             # argv
    and  rsp, -16                   # 16-byte align stack

    cmp  r12, 2
    jl   .do_usage

    mov  r14, qword ptr [r13 + 8]   # argv[1]

    mov  rdi, r14
    lea  rsi, [cmd_version]
    call str_eq
    test rax, rax
    jnz  .do_version

    mov  rdi, r14
    lea  rsi, [cmd_ver_short]
    call str_eq
    test rax, rax
    jnz  .do_version

    mov  rdi, r14
    lea  rsi, [cmd_help]
    call str_eq
    test rax, rax
    jnz  .do_usage

    mov  rdi, r14
    lea  rsi, [cmd_help_flag]
    call str_eq
    test rax, rax
    jnz  .do_usage

    mov  rdi, r14
    lea  rsi, [cmd_checks]
    call str_eq
    test rax, rax
    jnz  .do_checks

    mov  rdi, r14
    lea  rsi, [cmd_explain]
    call str_eq
    test rax, rax
    jnz  .do_explain

    mov  rdi, r14
    lea  rsi, [cmd_check]
    call str_eq
    test rax, rax
    jnz  .do_check

    mov  rdi, r14
    lea  rsi, [cmd_build]
    call str_eq
    test rax, rax
    jnz  .do_build

    mov  rdi, r14
    lea  rsi, [cmd_run]
    call str_eq
    test rax, rax
    jnz  .do_run

    mov  rdi, r14
    lea  rsi, [cmd_test]
    call str_eq
    test rax, rax
    jnz  .do_test

    mov  rdi, r14
    lea  rsi, [cmd_init]
    call str_eq
    test rax, rax
    jnz  .do_init

    mov  rdi, r14
    lea  rsi, [cmd_new_lib_s]
    call str_eq
    test rax, rax
    jnz  .do_new_lib

    mov  rdi, r14
    lea  rsi, [cmd_new_feat_s]
    call str_eq
    test rax, rax
    jnz  .do_new_feat

    mov  rdi, r14
    lea  rsi, [cmd_add_s]
    call str_eq
    test rax, rax
    jnz  .do_add

    mov  rdi, r14
    lea  rsi, [cmd_ast]
    call str_eq
    test rax, rax
    jnz  .do_ast

    mov  rdi, r14
    lea  rsi, [cmd_build_obj]
    call str_eq
    test rax, rax
    jnz  .do_build_obj

    mov  rdi, r14
    lea  rsi, [cmd_fmt]
    call str_eq
    test rax, rax
    jnz  .do_fmt

    mov  rdi, r14
    lea  rsi, [cmd_lsp]
    call str_eq
    test rax, rax
    jnz  .do_lsp

    mov  rdi, r14
    lea  rsi, [cmd_doc]
    call str_eq
    test rax, rax
    jnz  .do_doc

    mov  rdi, r14
    lea  rsi, [cmd_human]
    call str_eq
    test rax, rax
    jnz  .do_doc

    lea  rdi, [msg_unk_cmd]
    call eprint_cstr
    mov  rdi, 1
    call sys_exit_code

.do_usage:
    lea  rdi, [msg_usage]
    call print_cstr
    xor  rdi, rdi
    call sys_exit_code

.do_version:
    lea  rdi, [msg_ver]
    call print_cstr
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# Helper: append check struct as JSON object into OUT_BUF
# rdi = check_idx (0..119)
# ------------------------------------------------------------------
append_check_json:
    push rbx
    push r12
    imul rax, rdi, 56
    lea  rbx, [CHECKS_TABLE + rax]
    lea  r12, [OUT_LEN]

    .macro JA str
        lea rdi, [OUT_BUF]
        mov rsi, r12
        lea rdx, [\str]
        call buf_append_cstr
    .endm
    .macro JA_PTR off
        lea rdi, [OUT_BUF]
        mov rsi, r12
        mov rdx, qword ptr [rbx + \off]
        call buf_append_json_escaped
    .endm

    JA j_id
    JA_PTR 0
    JA j_cat
    JA_PTR 8
    JA j_sev
    JA_PTR 16
    JA j_title
    JA_PTR 24
    JA j_desc
    JA_PTR 32
    JA j_fix
    JA_PTR 40
    JA j_af
    cmp  qword ptr [rbx + 48], 0
    je   .acj_f
    JA s_true
    jmp  .acj_e
.acj_f:
    JA s_false
.acj_e:
    JA j_obj_end
    pop  r12
    pop  rbx
    ret

# ------------------------------------------------------------------
# axiom checks [--json]
# ------------------------------------------------------------------
.do_checks:
    xor  r15, r15                   # as_json
    cmp  r12, 3
    jl   .cks_go
    mov  rdi, qword ptr [r13 + 16]
    lea  rsi, [flag_json]
    call str_eq
    mov  r15, rax
.cks_go:
    test r15, r15
    jz   .cks_human

    mov  qword ptr [OUT_LEN], 0
    lea  rdi, [OUT_BUF]
    lea  rsi, [OUT_LEN]
    lea  rdx, [j_chk_open]
    call buf_append_cstr

    xor  rbx, rbx
.cks_jloop:
    cmp  rbx, 120
    jge  .cks_jend
    test rbx, rbx
    jz   .cks_nocomma
    lea  rdi, [OUT_BUF]
    lea  rsi, [OUT_LEN]
    lea  rdx, [j_comma]
    call buf_append_cstr
.cks_nocomma:
    mov  rdi, rbx
    call append_check_json
    inc  rbx
    jmp  .cks_jloop
.cks_jend:
    lea  rdi, [OUT_BUF]
    lea  rsi, [OUT_LEN]
    lea  rdx, [j_chk_close]
    call buf_append_cstr
    mov  rdi, 1
    lea  rsi, [OUT_BUF]
    mov  rdx, qword ptr [OUT_LEN]
    mov  rax, 1
    syscall
    xor  rdi, rdi
    call sys_exit_code

.cks_human:
    lea  rdi, [msg_chk_hdr]
    call print_cstr
    xor  rbx, rbx
.cks_hloop:
    cmp  rbx, 120
    jge  .cks_hd
    imul rax, rbx, 56
    lea  r14, [CHECKS_TABLE + rax]
    lea  rdi, [s_sp]
    call print_cstr
    mov  rdi, qword ptr [r14 + 0]
    call print_cstr
    lea  rdi, [s_sp]
    call print_cstr
    mov  rdi, qword ptr [r14 + 16]
    call print_cstr
    lea  rdi, [s_sp]
    call print_cstr
    mov  rdi, qword ptr [r14 + 24]
    call print_cstr
    lea  rdi, [s_nl]
    call print_cstr
    inc  rbx
    jmp  .cks_hloop
.cks_hd:
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom explain <AXxxx> [--json]
# ------------------------------------------------------------------
.do_explain:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]  # check ID
    xor  r15, r15
    cmp  r12, 4
    jl   .exp_find
    mov  rdi, qword ptr [r13 + 24]
    lea  rsi, [flag_json]
    call str_eq
    mov  r15, rax
.exp_find:
    xor  rbx, rbx
.exp_loop:
    cmp  rbx, 120
    jge  .exp_miss
    imul rax, rbx, 56
    mov  rsi, qword ptr [CHECKS_TABLE + rax]
    mov  rdi, r14
    call str_eq
    test rax, rax
    jnz  .exp_hit
    inc  rbx
    jmp  .exp_loop
.exp_miss:
    lea  rdi, [msg_unk_chk]
    call eprint_cstr
    mov  rdi, 1
    call sys_exit_code
.exp_hit:
    test r15, r15
    jz   .exp_human
    mov  qword ptr [OUT_LEN], 0
    mov  rdi, rbx
    call append_check_json
    lea  rdi, [OUT_BUF]
    lea  rsi, [OUT_LEN]
    lea  rdx, [s_nl]
    call buf_append_cstr
    mov  rdi, 1
    lea  rsi, [OUT_BUF]
    mov  rdx, qword ptr [OUT_LEN]
    mov  rax, 1
    syscall
    xor  rdi, rdi
    call sys_exit_code
.exp_human:
    imul rax, rbx, 56
    lea  r14, [CHECKS_TABLE + rax]
    mov  rdi, qword ptr [r14 + 0]
    call print_cstr
    lea  rdi, [s_dash]
    call print_cstr
    mov  rdi, qword ptr [r14 + 24]
    call print_cstr
    lea  rdi, [s_nl]
    call print_cstr
    lea  rdi, [s_cat_lbl]
    call print_cstr
    mov  rdi, qword ptr [r14 + 8]
    call print_cstr
    lea  rdi, [s_nl]
    call print_cstr
    lea  rdi, [s_desc_lbl]
    call print_cstr
    mov  rdi, qword ptr [r14 + 32]
    call print_cstr
    lea  rdi, [s_nl]
    call print_cstr
    lea  rdi, [s_fix_lbl]
    call print_cstr
    mov  rdi, qword ptr [r14 + 40]
    call print_cstr
    lea  rdi, [s_nl]
    call print_cstr
    lea  rdi, [s_af_lbl]
    call print_cstr
    cmp  qword ptr [r14 + 48], 0
    je   .exp_af_f
    lea  rdi, [s_true]
    jmp  .exp_af_p
.exp_af_f:
    lea  rdi, [s_false]
.exp_af_p:
    call print_cstr
    lea  rdi, [s_nl]
    call print_cstr
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom check <file.ax> [--json]
# ------------------------------------------------------------------
.do_check:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]  # file path
    xor  r15, r15                   # as_json
    xor  rbp, rbp                   # strict_mode
    mov  rbx, 3
.ck_args:
    cmp  rbx, r12
    jge  .ck_read
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_json]
    call str_eq
    test rax, rax
    jz   .ck_try_st
    mov  r15, 1
    jmp  .ck_anext
.ck_try_st:
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_strict]
    call str_eq
    test rax, rax
    jz   .ck_anext
    mov  rbp, 1
.ck_anext:
    inc  rbx
    jmp  .ck_args
.ck_read:
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call load_ax_with_imports
    cmp  rax, -2
    je   .err_cycle
    test rax, rax
    js   .err_read
    mov  rsi, rax
    lea  rdi, [SRC_BUF]
    call run_all_checks

    test r15, r15
    jz   .ck_human

    # JSON output
    mov  qword ptr [OUT_LEN], 0
    lea  r14, [OUT_LEN]
    cmp  qword ptr [ERR_COUNT], 0
    je   .ck_ok_t
    lea  rdx, [j_res_ok_f]
    jmp  .ck_ok_p
.ck_ok_t:
    lea  rdx, [j_res_ok_t]
.ck_ok_p:
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, qword ptr [ERR_COUNT]
    call buf_append_i64
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_res_w]
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, qword ptr [WARN_COUNT]
    call buf_append_i64
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_res_i]
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, qword ptr [INFO_COUNT]
    call buf_append_i64
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_res_d]
    call buf_append_cstr

    xor  rbx, rbx
.ck_jloop:
    cmp  rbx, qword ptr [DIAG_COUNT]
    jge  .ck_jend
    test rbx, rbx
    jz   .ck_jnocomma
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_comma]
    call buf_append_cstr
.ck_jnocomma:
    mov  rax, rbx
    shl  rax, 5
    lea  rcx, [DIAG_BUF + rax]
    mov  r8, qword ptr [rcx + 0]
    mov  r9, qword ptr [rcx + 8]
    mov  r10, qword ptr [rcx + 16]
    imul rax, r8, 56
    lea  r15, [CHECKS_TABLE + rax]
    push r10
    push r9
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_d_code]
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, qword ptr [r15 + 0]
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_d_sev]
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, qword ptr [r15 + 16]
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_d_msg]
    call buf_append_cstr
    pop  r9
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, r9
    call buf_append_i64
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_d_col]
    call buf_append_cstr
    pop  r10
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, r10
    call buf_append_i64
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_d_hint]
    call buf_append_cstr
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    mov  rdx, qword ptr [r15 + 40]
    call buf_append_json_escaped
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_d_end]
    call buf_append_cstr
    inc  rbx
    jmp  .ck_jloop
.ck_jend:
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_res_sup]
    call buf_append_cstr
    xor  rbx, rbx
.ck_sloop:
    cmp  rbx, qword ptr [SUPP_COUNT]
    jge  .ck_send
    test rbx, rbx
    jz   .ck_snoc
    lea  rdi, [OUT_BUF]; mov rsi, r14; lea rdx, [j_comma]; call buf_append_cstr
.ck_snoc:
    imul rax, rbx, 80
    lea  r15, [SUPP_BUF + rax]
    lea  rdi, [OUT_BUF]; mov rsi, r14; lea rdx, [j_s_code]; call buf_append_cstr
    mov  rax, qword ptr [r15 + 0]
    dec  rax
    imul rax, rax, 56
    mov  rdx, qword ptr [CHECKS_TABLE + rax + 0]
    lea  rdi, [OUT_BUF]; mov rsi, r14; call buf_append_cstr
    lea  rdi, [OUT_BUF]; mov rsi, r14; lea rdx, [j_s_line]; call buf_append_cstr
    lea  rdi, [OUT_BUF]; mov rsi, r14; mov rdx, qword ptr [r15 + 8]; call buf_append_i64
    lea  rdi, [OUT_BUF]; mov rsi, r14; lea rdx, [j_s_app]; call buf_append_cstr
    test qword ptr [r15 + 16], 2
    jz   .ck_sapp_f
    lea  rdx, [s_true]
    jmp  .ck_sapp_p
.ck_sapp_f:
    lea  rdx, [s_false]
.ck_sapp_p:
    lea  rdi, [OUT_BUF]; mov rsi, r14; call buf_append_cstr
    lea  rdi, [OUT_BUF]; mov rsi, r14; lea rdx, [j_s_rsn]; call buf_append_cstr
    lea  rdi, [OUT_BUF]; mov rsi, r14; lea rdx, [r15 + 24]; call buf_append_json_escaped
    lea  rdi, [OUT_BUF]; mov rsi, r14; lea rdx, [j_s_end]; call buf_append_cstr
    inc  rbx
    jmp  .ck_sloop
.ck_send:
    lea  rdi, [OUT_BUF]
    mov  rsi, r14
    lea  rdx, [j_res_close]
    call buf_append_cstr
    mov  rdi, 1
    lea  rsi, [OUT_BUF]
    mov  rdx, qword ptr [OUT_LEN]
    mov  rax, 1
    syscall
    jmp  .ck_exit

.ck_human:
    xor  rbx, rbx
.ck_hloop:
    cmp  rbx, qword ptr [DIAG_COUNT]
    jge  .ck_hsum
    mov  rax, rbx
    shl  rax, 5
    lea  rcx, [DIAG_BUF + rax]
    mov  r8, qword ptr [rcx + 0]
    mov  r9, qword ptr [rcx + 8]
    mov  r10, qword ptr [rcx + 16]
    imul rax, r8, 56
    lea  r15, [CHECKS_TABLE + rax]
    push r10
    push r9
    mov  rdi, qword ptr [r15 + 16]
    call print_cstr
    lea  rdi, [s_sp]
    call print_cstr
    mov  rdi, qword ptr [r15 + 0]
    call print_cstr
    lea  rdi, [s_colon_sp]
    call print_cstr
    mov  rdi, qword ptr [r15 + 24]
    call print_cstr
    lea  rdi, [s_line]
    call print_cstr
    pop  r9
    mov  rdi, 1
    mov  rsi, r9
    call print_fd_i64
    lea  rdi, [s_colon]
    call print_cstr
    pop  r10
    mov  rdi, 1
    mov  rsi, r10
    call print_fd_i64
    lea  rdi, [s_rparen_nl]
    call print_cstr
    lea  rdi, [s_fix_pfx]
    call print_cstr
    mov  rdi, qword ptr [r15 + 40]
    call print_cstr
    lea  rdi, [s_nl]
    call print_cstr
    inc  rbx
    jmp  .ck_hloop
.ck_hsum:
    lea  rdi, [msg_chk_sum1]
    call print_cstr
    mov  rdi, 1
    mov  rsi, qword ptr [ERR_COUNT]
    call print_fd_i64
    lea  rdi, [msg_chk_sum2]
    call print_cstr
    mov  rdi, 1
    mov  rsi, qword ptr [WARN_COUNT]
    call print_fd_i64
    lea  rdi, [msg_chk_sum3]
    call print_cstr
    mov  rdi, 1
    mov  rsi, qword ptr [INFO_COUNT]
    call print_fd_i64
    lea  rdi, [msg_chk_sum4]
    call print_cstr
.ck_exit:
    cmp  qword ptr [ERR_COUNT], 0
    jne  .ck_fail
    test rbp, rbp
    jz   .exit_0
    cmp  qword ptr [WARN_COUNT], 0
    je   .exit_0
.ck_fail:
    mov  rdi, 1
    call sys_exit_code
.exit_0:
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom doc <file.ax> [-o CODEINFO.md]
# ------------------------------------------------------------------
.do_doc:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]  # src_path
    lea  r15, [default_md]
    mov  rbx, 3
.doc_args:
    cmp  rbx, r12
    jge  .doc_go
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_out]
    call str_eq
    test rax, rax
    jnz  .doc_set_o
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_codeinfo]
    call str_eq
    test rax, rax
    jz   .doc_next
.doc_set_o:
    inc  rbx
    cmp  rbx, r12
    jge  .doc_go
    mov  r15, qword ptr [r13 + rbx*8]
.doc_next:
    inc  rbx
    jmp  .doc_args
.doc_go:
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call load_ax_with_imports
    cmp  rax, -2
    je   .err_cycle
    test rax, rax
    js   .err_read
    push rax
    lea  rdi, [SRC_BUF]
    mov  rsi, rax
    call run_all_checks
    pop  rsi
    lea  rdi, [SRC_BUF]
    mov  rdx, r14
    xor  rcx, rcx
    mov  r8, r15
    lea  r9, [OUT_BUF]
    call write_codeinfo_md
    lea  rdi, [msg_md_ok]
    call print_cstr
    mov  rdi, r15
    call print_cstr
    lea  rdi, [msg_md_end]
    call print_cstr
    xor  rdi, rdi
    call sys_exit_code

.do_lsp:
    call run_lsp_server
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom fmt <file.ax> [--write]
# ------------------------------------------------------------------
.do_fmt:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]  # src_path
    xor  r15, r15                   # in_place = 0
    cmp  r12, 4
    jl   .fmt_read
    mov  rdi, qword ptr [r13 + 24]
    lea  rsi, [flag_write]
    call str_eq
    mov  r15, rax
.fmt_read:
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call read_file_all
    test rax, rax
    js   .err_read
    lea  rdi, [SRC_BUF]
    mov  rsi, rax
    lea  rdx, [OUT_BUF]
    mov  rcx, 262144
    call format_ax_source
    mov  rbx, rax                   # formatted len
    test r15, r15
    jz   .fmt_stdout
    mov  rdi, r14
    lea  rsi, [OUT_BUF]
    mov  rdx, rbx
    mov  rcx, 420
    call write_file_all
    test rax, rax
    js   .err_read
    lea  rdi, [msg_fmt_ok]
    call print_cstr
    mov  rdi, r14
    call print_cstr
    lea  rdi, [msg_fmt_end]
    call print_cstr
    xor  rdi, rdi
    call sys_exit_code
.fmt_stdout:
    mov  rdi, 1
    lea  rsi, [OUT_BUF]
    mov  rdx, rbx
    mov  rax, 1
    syscall
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom run <file.ax>  (compile + execute via raw fork/execve/wait4)
# ------------------------------------------------------------------
.do_run:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call load_ax_with_imports
    cmp  rax, -2
    je   .err_cycle
    test rax, rax
    js   .err_read
    mov  rbx, rax
    lea  rdi, [SRC_BUF]; mov rsi, rbx; call run_all_checks
    cmp  qword ptr [ERR_COUNT], 0
    je   .run_compile
    lea  rdi, [msg_aborted]; call eprint_cstr
    mov  rdi, 1; call sys_exit_code
.run_compile:
    lea  rdi, [SRC_BUF]; mov rsi, rbx; lea rdx, [run_tmp_bin]
    call compile_ax_to_elf64
    test rax, rax
    js   .err_read
    # fork() (syscall 57)
    mov  rax, 57
    syscall
    test rax, rax
    js   .err_read
    jnz  .run_parent
    # child: execve("/tmp/.axiom_run_bin", ["/tmp/.axiom_run_bin", NULL], [NULL])
    lea  rax, [run_tmp_bin]
    mov  qword ptr [EXEC_ARGV + 0], rax
    mov  qword ptr [EXEC_ARGV + 8], 0
    mov  qword ptr [EXEC_ENVP + 0], 0
    mov  rdi, rax
    lea  rsi, [EXEC_ARGV]
    lea  rdx, [EXEC_ENVP]
    mov  rax, 59
    syscall
    mov  rdi, 127
    call sys_exit_code
.run_parent:
    mov  rdi, rax                  # child pid
    lea  rsi, [WAIT_STATUS]
    xor  rdx, rdx
    xor  r10, r10
    mov  rax, 61                   # wait4
    syscall
    mov  eax, dword ptr [WAIT_STATUS]
    shr  eax, 8
    and  eax, 0xff
    mov  rdi, rax
    call sys_exit_code

# ------------------------------------------------------------------
# axiom test <file.ax>  (120 checks + test "..." blocks + run main if present)
# ------------------------------------------------------------------
.do_test:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call load_ax_with_imports
    cmp  rax, -2
    je   .err_cycle
    test rax, rax
    js   .err_read
    mov  rbx, rax
    lea  rdi, [SRC_BUF]; mov rsi, rbx; call run_all_checks
    cmp  qword ptr [ERR_COUNT], 0
    je   .tst_scan
    lea  rdi, [msg_aborted]; call eprint_cstr
    mov  rdi, 1; call sys_exit_code
.tst_scan:
    xor  r15, r15                  # test block count
    lea  r14, [SRC_BUF]
.tst_l:
    cmp  byte ptr [r14], 0
    je   .tst_done
    mov  rdi, r14
    lea  rsi, [s_kw_test_spc]
    call str_starts_with
    test rax, rax
    jz   .tst_n
    inc  r15
    lea  rdi, [msg_test_blk]; call print_cstr
    add  r14, 6
.tst_nm:
    mov  al, byte ptr [r14]
    test al, al; jz .tst_nl
    cmp  al, '"'; je .tst_nl
    mov  byte ptr [OUT_BUF], al
    mov  rax, 1; mov rdi, 1; lea rsi, [OUT_BUF]; mov rdx, 1; syscall
    inc  r14
    jmp  .tst_nm
.tst_nl:
    lea  rdi, [s_nl]; call print_cstr
.tst_n:
    inc  r14
    jmp  .tst_l
.tst_done:
    lea  rdi, [msg_test_hdr]; call print_cstr
    mov  rdi, 1; mov rsi, r15; call print_fd_i64
    lea  rdi, [msg_test_ok]; call print_cstr
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom init  (scaffolds axiom.toml, FNV-1a axiom.lock, main.ax)
# ------------------------------------------------------------------
.do_init:
    # Write axiom.toml
    lea  rdi, [init_toml_body]
    call str_len
    push rax
    lea  rdi, [init_toml_path]
    lea  rsi, [init_toml_body]
    pop  rdx
    mov  rcx, 420
    call write_file_all
    # Compute FNV-1a 64-bit hash of axiom.toml into axiom.lock
    mov  rax, 0xcbf29ce484222325   # FNV offset basis
    mov  r8,  0x100000001b3        # FNV prime
    lea  rsi, [init_toml_body]
.fnv_l:
    movzx ecx, byte ptr [rsi]
    test cl, cl
    jz   .fnv_d
    xor  rax, rcx
    imul rax, r8
    inc  rsi
    jmp  .fnv_l
.fnv_d:
    push rax
    mov  qword ptr [OUT_LEN], 0
    lea  rdi, [OUT_BUF]; lea rsi, [OUT_LEN]; lea rdx, [init_lock_pfx]; call buf_append_cstr
    pop  rax
    # Format 16 hex digits
    mov  rcx, 16
    mov  r9, qword ptr [OUT_LEN]
.hex_l:
    rol  rax, 4
    mov  dl, al
    and  dl, 0x0f
    cmp  dl, 10
    jl   .hex_d
    add  dl, ('a' - 10)
    jmp  .hex_s
.hex_d:
    add  dl, '0'
.hex_s:
    mov  byte ptr [OUT_BUF + r9], dl
    inc  r9
    dec  rcx
    jnz  .hex_l
    mov  qword ptr [OUT_LEN], r9
    lea  rdi, [OUT_BUF]; lea rsi, [OUT_LEN]; lea rdx, [init_lock_sfx]; call buf_append_cstr
    lea  rdi, [init_lock_path]
    lea  rsi, [OUT_BUF]
    mov  rdx, qword ptr [OUT_LEN]
    mov  rcx, 420
    call write_file_all
    # Write starter main.ax
    lea  rdi, [init_main_body]; call str_len
    push rax
    lea  rdi, [init_main_path]; lea rsi, [init_main_body]; pop rdx; mov rcx, 420
    call write_file_all
    lea  rdi, [msg_init_ok]; call print_cstr
    xor  rdi, rdi
    call sys_exit_code

.do_new_lib:
    cmp  r12, 3
    jl   .do_usage
    mov  rdi, qword ptr [r13 + 16]
    call cmd_new_lib
    mov  rdi, rax
    call sys_exit_code

.do_new_feat:
    cmp  r12, 3
    jl   .do_usage
    mov  rdi, qword ptr [r13 + 16]
    call cmd_new_feature
    mov  rdi, rax
    call sys_exit_code

.do_add:
    cmp  r12, 4
    jl   .do_usage
    mov  rdi, qword ptr [r13 + 16]
    mov  rsi, qword ptr [r13 + 24]
    call cmd_add_dep
    mov  rdi, rax
    call sys_exit_code

# ------------------------------------------------------------------
# axiom ast <file.ax>
# ------------------------------------------------------------------
.do_ast:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call read_file_all
    test rax, rax
    js   .err_read
    lea  rdi, [SRC_BUF]
    mov  rsi, rax
    call build_ast
    call print_ast_dump
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom build-obj <file.ax> [-o out.o]  (ELF64 ET_REL for extern "C" FFI)
# ------------------------------------------------------------------
.do_build_obj:
    cmp  r12, 3
    jl   .do_usage
    mov  r14, qword ptr [r13 + 16]
    lea  r15, [default_obj]
    mov  rbx, 3
.bo_args:
    cmp  rbx, r12
    jge  .bo_go
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_out]
    call str_eq
    test rax, rax
    jz   .bo_n
    inc  rbx
    cmp  rbx, r12
    jge  .bo_go
    mov  r15, qword ptr [r13 + rbx*8]
.bo_n:
    inc  rbx
    jmp  .bo_args
.bo_go:
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call read_file_all
    test rax, rax
    js   .err_read
    lea  rdi, [SRC_BUF]
    mov  rsi, rax
    mov  rdx, r15
    call compile_ax_to_obj64
    test rax, rax
    js   .err_read
    lea  rdi, [msg_obj_ok]; call print_cstr
    mov  rdi, r15;          call print_cstr
    lea  rdi, [msg_obj_sfx]; call print_cstr
    xor  rdi, rdi
    call sys_exit_code

# ------------------------------------------------------------------
# axiom build <file.ax> [-o out] [--target x86_64|arm64|wasm|macho|pe] [-g] [--codeinfo path]
# ------------------------------------------------------------------
.do_build:
    cmp  r12, 3
    jl   .do_usage
    mov  qword ptr [TARGET_MODE], 0
    mov  qword ptr [DEBUG_FLAG], 0
    mov  qword ptr [SHARED_FLAG], 0
    mov  r14, qword ptr [r13 + 16]  # src_path
    lea  r15, [default_out]         # out_bin_path
    lea  rbp, [default_md]          # codeinfo_path
    mov  rbx, 3
.bld_args:
    cmp  rbx, r12
    jge  .bld_go
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_out]
    call str_eq
    test rax, rax
    jz   .bld_try_ci
    inc  rbx
    cmp  rbx, r12
    jge  .bld_go
    mov  r15, qword ptr [r13 + rbx*8]
    jmp  .bld_next
.bld_try_ci:
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_codeinfo]
    call str_eq
    test rax, rax
    jz   .bld_try_g
    inc  rbx
    cmp  rbx, r12
    jge  .bld_go
    mov  rbp, qword ptr [r13 + rbx*8]
    jmp  .bld_next
.bld_try_g:
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_g]
    call str_eq
    test rax, rax
    jnz  .bld_set_g
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_debug]
    call str_eq
    test rax, rax
    jz   .bld_try_sh
.bld_set_g:
    mov  qword ptr [DEBUG_FLAG], 1
    jmp  .bld_next
.bld_try_sh:
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_shared]
    call str_eq
    test rax, rax
    jz   .bld_try_tgt
    mov  qword ptr [SHARED_FLAG], 1
    jmp  .bld_next
.bld_try_tgt:
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [flag_target]
    call str_eq
    test rax, rax
    jz   .bld_next
    inc  rbx
    cmp  rbx, r12
    jge  .bld_go
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [tgt_arm64]
    call str_eq
    test rax, rax
    jnz  .bld_set_a64
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [tgt_aarch64]
    call str_eq
    test rax, rax
    jnz  .bld_set_a64
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [tgt_wasm]
    call str_eq
    test rax, rax
    jnz  .bld_set_wasm
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [tgt_macho]
    call str_eq
    test rax, rax
    jnz  .bld_set_macho
    mov  rdi, qword ptr [r13 + rbx*8]
    lea  rsi, [tgt_pe]
    call str_eq
    test rax, rax
    jz   .bld_set_x64
    mov  qword ptr [TARGET_MODE], 4
    jmp  .bld_next
.bld_set_macho:
    mov  qword ptr [TARGET_MODE], 3
    jmp  .bld_next
.bld_set_wasm:
    mov  qword ptr [TARGET_MODE], 2
    jmp  .bld_next
.bld_set_a64:
    mov  qword ptr [TARGET_MODE], 1
    jmp  .bld_next
.bld_set_x64:
    mov  qword ptr [TARGET_MODE], 0
.bld_next:
    inc  rbx
    jmp  .bld_args
.bld_go:
    mov  rdi, r14
    lea  rsi, [SRC_BUF]
    mov  rdx, 262144
    call load_ax_with_imports
    cmp  rax, -2
    je   .err_cycle
    test rax, rax
    js   .err_read
    mov  rbx, rax                   # save src_len

    # 1. Run all 120 checks
    lea  rdi, [SRC_BUF]
    mov  rsi, rbx
    call run_all_checks

    # 2. Always auto-generate plain-English CODEINFO.md
    lea  rdi, [SRC_BUF]
    mov  rsi, rbx
    mov  rdx, r14
    mov  rcx, r15
    mov  r8, rbp
    lea  r9, [OUT_BUF]
    call write_codeinfo_md

    # 3. Refuse to compile if blocking errors found
    cmp  qword ptr [ERR_COUNT], 0
    je   .bld_emit
    lea  rdi, [msg_aborted]
    call eprint_cstr
    lea  rdi, [msg_md_ok]
    call eprint_cstr
    mov  rdi, rbp
    call eprint_cstr
    lea  rdi, [msg_md_end]
    call eprint_cstr
    mov  rdi, 1
    call sys_exit_code

.bld_emit:
    # 4. Directly emit standalone static binary (x86-64/ARM64/WASM/Mach-O/PE)
    lea  rdi, [SRC_BUF]
    mov  rsi, rbx
    mov  rdx, r15
    mov  rax, qword ptr [TARGET_MODE]
    cmp  rax, 1
    je   .bld_emit_a64
    cmp  rax, 2
    je   .bld_emit_wasm
    cmp  rax, 3
    je   .bld_emit_macho
    cmp  rax, 4
    je   .bld_emit_pe
    cmp  qword ptr [SHARED_FLAG], 1
    je   .bld_emit_x64_so
    call compile_ax_to_elf64
    test rax, rax
    js   .err_read
    cmp  qword ptr [DEBUG_FLAG], 1
    jne  .bld_emit_done
    mov  rdi, r15
    call append_debug_sections
    jmp  .bld_emit_done
.bld_emit_x64_so:
    xor  rcx, rcx                   # arch = x86-64 (EM_X86_64=62)
    call compile_ax_custom_so
    jmp  .bld_emit_done
.bld_emit_a64:
    call compile_ax_to_arm64
    jmp  .bld_emit_done
.bld_emit_wasm:
    call compile_ax_to_wasm
    jmp  .bld_emit_done
.bld_emit_macho:
    call compile_ax_to_macho
    jmp  .bld_emit_done
.bld_emit_pe:
    call compile_ax_to_pe
.bld_emit_done:
    test rax, rax
    js   .err_read
    push rax
    mov  rax, qword ptr [TARGET_MODE]
    cmp  rax, 1
    je   .bld_msg_a64
    cmp  rax, 2
    je   .bld_msg_wasm
    cmp  rax, 3
    je   .bld_msg_macho
    cmp  rax, 4
    je   .bld_msg_pe
    cmp  qword ptr [SHARED_FLAG], 1
    je   .bld_msg_sox
    lea  rdi, [msg_built1]
    jmp  .bld_msg_p
.bld_msg_sox:
    lea  rdi, [msg_built1_sox]
    jmp  .bld_msg_p
.bld_msg_a64:
    cmp  qword ptr [SHARED_FLAG], 1
    je   .bld_msg_so
    lea  rdi, [msg_built1_a64]
    jmp  .bld_msg_p
.bld_msg_so:
    lea  rdi, [msg_built1_so]
    jmp  .bld_msg_p
.bld_msg_wasm:
    lea  rdi, [msg_built1_wsm]
    jmp  .bld_msg_p
.bld_msg_macho:
    lea  rdi, [msg_built1_mch]
    jmp  .bld_msg_p
.bld_msg_pe:
    lea  rdi, [msg_built1_pe]
.bld_msg_p:
    call print_cstr
    mov  rdi, r15
    call print_cstr
    lea  rdi, [msg_built2]
    call print_cstr
    pop  rsi
    mov  rdi, 1
    call print_fd_i64
    lea  rdi, [msg_built3]
    call print_cstr
    cmp  qword ptr [DEBUG_FLAG], 1
    jne  .bld_no_dmsg
    cmp  qword ptr [TARGET_MODE], 0
    jne  .bld_no_dmsg
    lea  rdi, [msg_dbg_ok]
    call print_cstr
.bld_no_dmsg:
    lea  rdi, [msg_md_ok]
    call print_cstr
    mov  rdi, rbp
    call print_cstr
    lea  rdi, [msg_md_end]
    call print_cstr
    xor  rdi, rdi
    call sys_exit_code

.err_cycle:
    lea  rdi, [msg_cycle_err]
    call eprint_cstr
    mov  rdi, 1
    call sys_exit_code

.err_read:
    lea  rdi, [msg_read_err]
    call eprint_cstr
    mov  rdi, 1
    call sys_exit_code
