.intel_syntax noprefix

# ------------------------------------------------------------------
# Pure x86-64 Assembly Static, Security & AI-Ergonomic Checker
# Scans raw .ax source buffer in memory against rules AX001-AX120.
# Records diagnostics into DIAG_BUF (max 256 findings).
# Each diag record (32 bytes): check_idx(8), line(8), col(8), reserved(8)
# ------------------------------------------------------------------

.section .bss
.align 8
.global DIAG_COUNT
DIAG_COUNT:     .skip 8
.global ERR_COUNT
ERR_COUNT:      .skip 8
.global WARN_COUNT
WARN_COUNT:     .skip 8
.global INFO_COUNT
INFO_COUNT:     .skip 8
.global DIAG_BUF
DIAG_BUF:       .skip 256 * 32

.section .rodata
p_tab:          .asciz "\t"
p_dsemi:        .asciz ";;"
p_null:         .asciz "null"
p_nil:          .asciz "nil"
p_undef:        .asciz "undefined"
p_unwrap:       .asciz ".unwrap("
p_unsafe:       .asciz "unsafe {"
p_audit:        .asciz "audit_unsafe"
p_div0:         .asciz "/ 0"
p_mod0:         .asciz "% 0"
p_shl64:        .asciz "<< 64"
p_cap_all:      .asciz "cap All"
p_cap_root:     .asciz "cap Root"
p_static_mut:   .asciz "static mut "
p_fs_read:      .asciz "fs.read("
p_fs_write:     .asciz "fs.write("
p_net_get:      .asciz "net.get("
p_proc_exec:    .asciz "proc.exec("
p_env_get:      .asciz "env.get("
p_clock_now:    .asciz "clock.now("
p_rand_next:    .asciz "rand.next("
p_sql_query:    .asciz "sql.query("
p_http_html:    .asciz "http.html("
p_log_info:     .asciz "log.info("
p_eval:         .asciz "eval("
p_sel_cat:      .asciz "\"SELECT "
p_sh_cat:       .asciz "\"sh -c "
p_redos1:       .asciz "(a+)+"
p_redos2:       .asciz "(.*)*"
p_sk:           .asciz "\"sk-"
p_akia:         .asciz "\"AKIA"
p_ghp:          .asciz "\"ghp_"
p_md5:          .asciz "md5("
p_sha1:         .asciz "sha1("
p_rc4:          .asciz "rc4("
p_des:          .asciz "des("
p_rand_fast:    .asciz "rand.fast("
p_tls_false:    .asciz "tls_verify: false"
p_cors_star:    .asciz "\"*\""
p_perm777:      .asciz "0o777"
p_perm666:      .asciz "0o666"
p_pre_false:    .asciz "pre false"
p_post_false:   .asciz "post false"
p_pre_true:     .asciz "pre true"
p_assert_false: .asciz "assert false"
p_while_true:   .asciz "while true"
p_empty_while:  .asciz "while "
p_empty_blk:    .asciz "{}"
p_err_swallow:  .asciz "Err(_) => {}"
p_wildcard_use: .asciz "use "
p_dot_star:     .asciz ".*"
p_tainted:      .asciz "Tainted<"
p_secret:       .asciz "Secret<"
p_secret_eq:    .asciz "token == "
p_print_tok:    .asciz "print(token)"
p_cap_fsr:      .asciz "cap FsRead"
p_cap_fsw:      .asciz "cap FsWrite"
p_cap_net:      .asciz "cap Net"
p_cap_proc:     .asciz "cap Proc"
p_cap_env:      .asciz "cap Env"
p_cap_clk:      .asciz "cap Clock"
p_cap_rnd:      .asciz "cap Rand"
p_eff_kw:       .asciz "eff ["
p_eff_pure:     .asciz "eff [pure]"
p_pub_fn:       .asciz "pub fn "
p_fn_kw:        .asciz "fn "
p_doc_cmt:      .asciz "///"
p_pre_kw:       .asciz "pre "
p_post_kw:      .asciz "post "
p_float_eq:     .asciz "1.0 == 1.0"
p_sleep:        .asciz "sleep("
p_hashmap:      .asciz "HashMap"
p_vec_push:     .asciz "vec.push("
p_async_fn:     .asciz "async fn "
p_spawn_kw:     .asciz "spawn {"

# Severity comparison strings
sev_err:        .asciz "error"
sev_warn:       .asciz "warning"

.text

# emit_diag(rdi = 1-based check_num, rsi = line, rdx = col)
emit_diag:
    push rbx
    push r12
    mov  r12, qword ptr [DIAG_COUNT]
    cmp  r12, 256
    jge  .ed_full
    # store entry at DIAG_BUF + r12 * 32
    dec  rdi               # 0-based index
    mov  rax, r12
    shl  rax, 5            # * 32
    lea  rbx, [DIAG_BUF + rax]
    mov  qword ptr [rbx + 0], rdi
    mov  qword ptr [rbx + 8], rsi
    mov  qword ptr [rbx + 16], rdx
    mov  qword ptr [rbx + 24], 0
    inc  r12
    mov  qword ptr [DIAG_COUNT], r12
    # increment error / warning / info counter from CHECKS_TABLE[rdi].severity (+16)
    imul rax, rdi, 56
    lea  rcx, [CHECKS_TABLE + rax]
    mov  rcx, qword ptr [rcx + 16]   # sev_ptr
    cmp  byte ptr [rcx], 'e'
    je   .ed_err
    cmp  byte ptr [rcx], 'w'
    je   .ed_warn
    inc  qword ptr [INFO_COUNT]
    jmp  .ed_full
.ed_err:
    inc  qword ptr [ERR_COUNT]
    jmp  .ed_full
.ed_warn:
    inc  qword ptr [WARN_COUNT]
.ed_full:
    pop  r12
    pop  rbx
    ret

# check_line_pat(rdi=line_ptr, rsi=line_len, rdx=pattern_cstr, rcx=check_num, r8=line_no)
check_line_pat:
    push rbx
    push r12
    push r13
    mov  rbx, rcx          # check_num
    mov  r12, r8           # line_no
    call str_contains_n
    test rax, rax
    jz   .clp_no
    mov  rdi, rbx
    mov  rsi, r12
    mov  rdx, 1
    call emit_diag
.clp_no:
    pop  r13
    pop  r12
    pop  rbx
    ret

# run_all_checks(rdi = src_buf, rsi = src_len)
.global run_all_checks
run_all_checks:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 40

    mov  r12, rdi          # src_buf
    mov  r13, rsi          # src_len
    mov  qword ptr [DIAG_COUNT], 0
    mov  qword ptr [ERR_COUNT], 0
    mov  qword ptr [WARN_COUNT], 0
    mov  qword ptr [INFO_COUNT], 0

    # File-level capability & context presence flags (bitmask in [rsp+0])
    # bit 0: has cap FsRead, 1: FsWrite, 2: Net, 3: Proc, 4: Env, 5: Clock, 6: Rand
    # bit 7: has Tainted<, 8: has Secret<, 9: has audit_unsafe
    xor  rax, rax
    mov  qword ptr [rsp + 0], rax
    mov  qword ptr [rsp + 8], rax   # prev line had /// doc comment

    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_cap_fsr]
    call str_contains_n
    test rax, rax
    jz   .f1
    or   qword ptr [rsp + 0], 1
.f1:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_cap_fsw]
    call str_contains_n
    test rax, rax
    jz   .f2
    or   qword ptr [rsp + 0], 2
.f2:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_cap_net]
    call str_contains_n
    test rax, rax
    jz   .f3
    or   qword ptr [rsp + 0], 4
.f3:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_cap_proc]
    call str_contains_n
    test rax, rax
    jz   .f4
    or   qword ptr [rsp + 0], 8
.f4:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_cap_env]
    call str_contains_n
    test rax, rax
    jz   .f5
    or   qword ptr [rsp + 0], 16
.f5:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_cap_clk]
    call str_contains_n
    test rax, rax
    jz   .f6
    or   qword ptr [rsp + 0], 32
.f6:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_cap_rnd]
    call str_contains_n
    test rax, rax
    jz   .f7
    or   qword ptr [rsp + 0], 64
.f7:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_tainted]
    call str_contains_n
    test rax, rax
    jz   .f8
    or   qword ptr [rsp + 0], 128
.f8:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_secret]
    call str_contains_n
    test rax, rax
    jz   .f9
    or   qword ptr [rsp + 0], 256
.f9:
    mov  rdi, r12
    mov  rsi, r13
    lea  rdx, [p_audit]
    call str_contains_n
    test rax, rax
    jz   .f10
    or   qword ptr [rsp + 0], 512
.f10:

    # Iterate line by line
    xor  r14, r14          # byte offset
    mov  r15, 1            # line number (1-based)
.line_loop:
    cmp  r14, r13
    jge  .done_lines
    lea  rbx, [r12 + r14]  # line_ptr
    # find newline
    xor  rcx, rcx
.find_nl:
    mov  rax, r14
    add  rax, rcx
    cmp  rax, r13
    jge  .got_nl
    cmp  byte ptr [rbx + rcx], 10
    je   .got_nl
    inc  rcx
    jmp  .find_nl
.got_nl:
    mov  qword ptr [rsp + 16], rcx   # line_len
    mov  qword ptr [rsp + 24], r14   # line_start

    # Skip comment-only lines for code rules
    mov  al, byte ptr [rbx]
    mov  ah, byte ptr [rbx + 1]

    # AX001: Trailing whitespace
    test rcx, rcx
    jz   .skip_ws
    mov  al, byte ptr [rbx + rcx - 1]
    cmp  al, ' '
    je   .emit_001
    cmp  al, 9
    jne  .skip_ws
.emit_001:
    mov  rdi, 1
    mov  rsi, r15
    mov  rdx, rcx
    call emit_diag
.skip_ws:
    mov  rcx, qword ptr [rsp + 16]

    # AX002: Tab indentation
    mov  rdi, rbx
    mov  rsi, rcx
    lea  rdx, [p_tab]
    mov  rcx, 2
    mov  r8, r15
    call check_line_pat
    mov  rcx, qword ptr [rsp + 16]

    # AX003: Line > 100 chars
    cmp  rcx, 100
    jle  .skip_003
    mov  rdi, 3
    mov  rsi, r15
    mov  rdx, 101
    call emit_diag
.skip_003:
    mov  rcx, qword ptr [rsp + 16]

    # Track /// doc comment
    mov  rdi, rbx
    mov  rsi, rcx
    lea  rdx, [p_doc_cmt]
    call str_contains_n
    test rax, rax
    jz   .not_doc
    mov  qword ptr [rsp + 8], 1
    jmp  .next_line
.not_doc:
    mov  rcx, qword ptr [rsp + 16]

    # Macro for clean per-line checks
    .macro LC pat, num
        mov rdi, rbx
        mov rsi, qword ptr [rsp + 16]
        lea rdx, [\pat]
        mov rcx, \num
        mov r8, r15
        call check_line_pat
    .endm

    LC p_dsemi, 6
    LC p_null, 18
    LC p_nil, 18
    LC p_undef, 18
    LC p_unwrap, 19
    LC p_div0, 31
    LC p_mod0, 31
    LC p_shl64, 33
    LC p_float_eq, 36
    LC p_cap_all, 48
    LC p_cap_root, 48
    LC p_static_mut, 50
    LC p_eval, 57
    LC p_sel_cat, 58
    LC p_sh_cat, 59
    LC p_redos1, 60
    LC p_redos2, 60
    LC p_sk, 61
    LC p_akia, 61
    LC p_ghp, 61
    LC p_md5, 64
    LC p_sha1, 64
    LC p_rc4, 65
    LC p_des, 65
    LC p_rand_fast, 66
    LC p_tls_false, 67
    LC p_perm777, 70
    LC p_perm666, 70
    LC p_pre_false, 81
    LC p_post_false, 82
    LC p_pre_true, 83
    LC p_assert_false, 89
    LC p_while_true, 95
    LC p_err_swallow, 100
    LC p_hashmap, 103
    LC p_sleep, 109

    # AX027: unsafe without audit_unsafe
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_unsafe]
    call str_contains_n
    test rax, rax
    jz   .no_027
    test qword ptr [rsp + 0], 512
    jnz  .no_027
    mov  rdi, 27
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_027:

    # AX112: wildcard import use ... .*
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_wildcard_use]
    call str_contains_n
    test rax, rax
    jz   .no_112
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_dot_star]
    call str_contains_n
    test rax, rax
    jz   .no_112
    mov  rdi, 112
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_112:

    # AX041-AX047: capability checks
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_fs_read]
    call str_contains_n
    test rax, rax
    jz   .no_041
    test qword ptr [rsp + 0], 1
    jnz  .ck_053
    mov  rdi, 41
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.ck_053:
    test qword ptr [rsp + 0], 128
    jz   .no_041
    mov  rdi, 53
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_041:

    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_fs_write]
    call str_contains_n
    test rax, rax
    jz   .no_042
    test qword ptr [rsp + 0], 2
    jnz  .no_042
    mov  rdi, 42
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_042:

    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_net_get]
    call str_contains_n
    test rax, rax
    jz   .no_043
    test qword ptr [rsp + 0], 4
    jnz  .ck_055
    mov  rdi, 43
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.ck_055:
    test qword ptr [rsp + 0], 128
    jz   .no_043
    mov  rdi, 55
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_043:

    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_proc_exec]
    call str_contains_n
    test rax, rax
    jz   .no_044
    test qword ptr [rsp + 0], 8
    jnz  .ck_052
    mov  rdi, 44
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.ck_052:
    test qword ptr [rsp + 0], 128
    jz   .no_044
    mov  rdi, 52
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_044:

    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_env_get]
    call str_contains_n
    test rax, rax
    jz   .no_045
    test qword ptr [rsp + 0], 16
    jnz  .no_045
    mov  rdi, 45
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_045:

    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_clock_now]
    call str_contains_n
    test rax, rax
    jz   .no_046
    test qword ptr [rsp + 0], 32
    jnz  .no_046
    mov  rdi, 46
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_046:

    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_rand_next]
    call str_contains_n
    test rax, rax
    jz   .no_047
    test qword ptr [rsp + 0], 64
    jnz  .no_047
    mov  rdi, 47
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_047:

    # AX051 SQLi, AX054 XSS, AX056 Log injection
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_sql_query]
    call str_contains_n
    test rax, rax
    jz   .no_051
    test qword ptr [rsp + 0], 128
    jz   .no_051
    mov  rdi, 51
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_051:
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_http_html]
    call str_contains_n
    test rax, rax
    jz   .no_054
    test qword ptr [rsp + 0], 128
    jz   .no_054
    mov  rdi, 54
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_054:
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_log_info]
    call str_contains_n
    test rax, rax
    jz   .no_056
    test qword ptr [rsp + 0], 128
    jz   .no_056
    mov  rdi, 56
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_056:

    # AX062 Secret leak & AX063 non-const-time secret compare
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_print_tok]
    call str_contains_n
    test rax, rax
    jz   .no_062
    test qword ptr [rsp + 0], 256
    jz   .no_062
    mov  rdi, 62
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_062:
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_secret_eq]
    call str_contains_n
    test rax, rax
    jz   .no_063
    test qword ptr [rsp + 0], 256
    jz   .no_063
    mov  rdi, 63
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_063:

    # AX071 missing eff [...] & AX119 pub fn missing /// doc
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_pub_fn]
    call str_contains_n
    test rax, rax
    jz   .no_pubfn
    cmp  qword ptr [rsp + 8], 1
    je   .has_doc_pub
    mov  rdi, 119
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.has_doc_pub:
    # check if this line or next line has eff [
    mov  rdi, rbx
    mov  rsi, qword ptr [rsp + 16]
    lea  rdx, [p_eff_kw]
    call str_contains_n
    test rax, rax
    jnz  .no_pubfn
    # look ahead up to 120 bytes for "eff ["
    mov  rax, r13
    sub  rax, r14
    cmp  rax, 160
    jle  .la_ok
    mov  rax, 160
.la_ok:
    mov  rdi, rbx
    mov  rsi, rax
    lea  rdx, [p_eff_kw]
    call str_contains_n
    test rax, rax
    jnz  .no_pubfn
    mov  rdi, 71
    mov  rsi, r15
    mov  rdx, 1
    call emit_diag
.no_pubfn:
    # Clear doc flag on non-doc lines
    mov  rcx, qword ptr [rsp + 16]
    test rcx, rcx
    jz   .next_line
    mov  qword ptr [rsp + 8], 0

.next_line:
    mov  rcx, qword ptr [rsp + 16]
    add  r14, rcx
    cmp  r14, r13
    jge  .done_lines
    inc  r14               # skip '\n'
    inc  r15
    jmp  .line_loop

.done_lines:
    add  rsp, 40
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
