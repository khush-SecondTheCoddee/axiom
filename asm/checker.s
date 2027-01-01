.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v2.0 (Stable 1.0) — Token-Driven Semantic, Ownership,
# Relationship/Call-Graph, Dataflow-Taint, Secret & Effect Analyzer
#
# Runs strictly over TOK_BUF (comments are ALREADY stripped by lexer.s!)
# Reports EXACT 1-based line AND exact 1-based column for every finding.
# ------------------------------------------------------------------

# Effect bitmask constants
.equ EFF_PURE,     1
.equ EFF_IO_READ,  2
.equ EFF_IO_WRITE, 4
.equ EFF_NET,      8
.equ EFF_PROC,     16
.equ EFF_ENV,      32
.equ EFF_CLOCK,    64
.equ EFF_RAND,     128
.equ EFF_ALLOC,    256
.equ EFF_IMPURE_MASK, (EFF_IO_READ|EFF_IO_WRITE|EFF_NET|EFF_PROC|EFF_ENV|EFF_CLOCK|EFF_RAND)

# Capability bitmask constants
.equ CAP_FSR,   1
.equ CAP_FSW,   2
.equ CAP_NET,   4
.equ CAP_PROC,  8
.equ CAP_ENV,   16
.equ CAP_CLK,   32
.equ CAP_RAND,  64

# Symbol flags
.equ SYM_MUT,       1
.equ SYM_TAINTED,   2
.equ SYM_SECRET,    4
.equ SYM_INIT,      8
.equ SYM_MOVED,     16
.equ SYM_IMM_BOR,   32
.equ SYM_MUT_BOR,   64
.equ SYM_IS_CAP,    128
.equ SYM_IS_COPY,   256
.equ SYM_FOR_VAR,   512
.equ SYM_PARAM,     1024
# Per-sink taint bitmasks (stored in sym+32 alongside SYM_TAINTED)
.equ TAINT_SQL,     4096
.equ TAINT_SHELL,   8192
.equ TAINT_XSS,     16384
.equ TAINT_PATH,    32768
.equ TAINT_ALL,     (SYM_TAINTED | TAINT_SQL | TAINT_SHELL | TAINT_XSS | TAINT_PATH)
.equ TAINT_BITS,    (TAINT_SQL | TAINT_SHELL | TAINT_XSS | TAINT_PATH)
# String fragment taint flags (for split-string SQL/shell/XSS/path concat across vars/returns)
.equ SYM_FRAG_SQL,   65536
.equ SYM_FRAG_SHELL, 131072
.equ SYM_FRAG_XSS,   262144
.equ SYM_FRAG_PATH,  524288
.equ SYM_FRAG_ALL,   (SYM_FRAG_SQL | SYM_FRAG_SHELL | SYM_FRAG_XSS | SYM_FRAG_PATH)
# FN_TBL+88 return/secret flags
.equ FN_RET_SQL,         2
.equ FN_RET_SHELL,       4
.equ FN_RET_PATH,        8
.equ FN_RET_XSS,         16
.equ FN_RET_PASSTHROUGH, 32

# FN flags
.equ FN_PUB,        1
.equ FN_HAS_EFF,    2
.equ FN_HAS_DOC,    4
.equ FN_HAS_PRE,    8
.equ FN_HAS_POST,   16
.equ FN_ASYNC,      32
.equ FN_AUDIT_UNS,  64
.equ FN_ZERO_ALLOC, 128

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
DIAG_BUF:       .skip 512 * 32      # up to 512 findings: idx(8), line(8), col(8), pad(8)

.global ACTUAL_EFFS
ACTUAL_EFFS:    .skip 8             # actual observed effect bitmask (whole program)
.global ACTUAL_CAPS
ACTUAL_CAPS:    .skip 8             # actual observed capability bitmask (whole program)

.global FN_COUNT
FN_COUNT:       .skip 8
# FN_TBL (64 entries x 96 bytes):
#   +0:  name (32 bytes, NUL-terminated)
#   +32: decl_line (8)
#   +40: decl_col (8)
#   +48: decl_effs (8)
#   +56: actual_effs (8)
#   +64: decl_caps (8)
#   +72: flags (8)
#   +80: param_taint_mask (8)   (bit k = param k is Tainted<>)
#   +88: ret_flags (8)          (bit 0=secret arg, 2=SQL, 4=SHELL, 8=PATH, 16=XSS, 32=passthrough)
.global FN_TBL
FN_TBL:         .skip 64 * 96

.global EDGE_COUNT
EDGE_COUNT:     .skip 8
# CALL_EDGES (256 x 16 bytes): caller_idx(8), callee_idx(8)
.global CALL_EDGES
CALL_EDGES:     .skip 256 * 16

# Per-function symbol table (128 x 64 bytes):
#   +0:  name (32)
#   +32: flags (8)
#   +40: line (8)
#   +48: col (8)
#   +56: move_count (8)
SYM_COUNT:      .skip 8
SYM_TBL:        .skip 128 * 64

TMP_TOK_STR:    .skip 128
TMP_TOK_STR2:   .skip 128
CUR_FN_IDX:     .skip 8
CUR_FN_BRACE:   .skip 8
LAST_DOC_LINE:  .skip 8
IN_MOD_UNSAFE:   .skip 8
LAST_MOVED_TOK:  .skip 8
# Top-level const secret names (max 64 × 32B)
CONST_SEC_COUNT: .skip 8
CONST_SEC_TBL:   .skip 64 * 32
# Top-level const fragment strings (max 64 × 40B: name[32], frag_bits[8])
CONST_FRAG_COUNT: .skip 8
CONST_FRAG_TBL:   .skip 64 * 40

.section .rodata
kw_fn:          .asciz "fn"
kw_pub:         .asciz "pub"
kw_async:       .asciz "async"
kw_use:         .asciz "use"
kw_static:      .asciz "static"
kw_const:       .asciz "const"
kw_mut:         .asciz "mut"
kw_let:         .asciz "let"
kw_for:         .asciz "for"
kw_while:       .asciz "while"
kw_if:          .asciz "if"
kw_return:      .asciz "return"
kw_eff:         .asciz "eff"
kw_pure:        .asciz "pure"
kw_cap:         .asciz "cap"
kw_pre:         .asciz "pre"
kw_post:        .asciz "post"
kw_assert:      .asciz "assert"
kw_unsafe:      .asciz "unsafe"
kw_audit_uns:   .asciz "audit_unsafe"
kw_true:        .asciz "true"
kw_false:       .asciz "false"
kw_null:        .asciz "null"
kw_nil:         .asciz "nil"
kw_undef:       .asciz "undefined"
kw_unwrap:      .asciz "unwrap"
kw_ref:         .asciz "ref"
kw_mutref:      .asciz "mutref"
kw_tainted:     .asciz "Tainted"
kw_sanitized:   .asciz "Sanitized"
kw_secret:      .asciz "Secret"
kw_str:         .asciz "Str"
kw_vec:         .asciz "Vec"
kw_bytes:       .asciz "Bytes"
kw_hashmap:     .asciz "HashMap"
kw_eval:        .asciz "eval"
kw_exec_code:   .asciz "exec_code"
kw_sleep:       .asciz "sleep"
kw_print:       .asciz "print"
kw_println:     .asciz "println"
kw_io:          .asciz "io"
kw_fs:          .asciz "fs"
kw_net:         .asciz "net"
kw_http:        .asciz "http"
kw_sql:         .asciz "sql"
kw_proc:        .asciz "proc"
kw_env:         .asciz "env"
kw_clock:       .asciz "clock"
kw_rand:        .asciz "rand"
kw_log:         .asciz "log"
kw_crypto:      .asciz "crypto"
kw_read:        .asciz "read"
kw_write:       .asciz "write"
kw_open:        .asciz "open"
kw_get:         .asciz "get"
kw_post_m:      .asciz "post"
kw_fetch:       .asciz "fetch"
kw_exec:        .asciz "exec"
kw_shell:       .asciz "shell"
kw_query:       .asciz "query"
kw_html:        .asciz "html"
kw_raw:         .asciz "raw"
kw_info:        .asciz "info"
kw_warn:        .asciz "warn"
kw_error:       .asciz "error"
kw_now:         .asciz "now"
kw_now_ns:      .asciz "now_ns"
kw_clock_ns:    .asciz "clock_ns"
kw_next:        .asciz "next"
kw_fast:        .asciz "fast"
kw_md5:         .asciz "md5"
kw_sha1:        .asciz "sha1"
kw_crc32:       .asciz "crc32"
kw_rc4:         .asciz "rc4"
kw_des:         .asciz "des"
kw_aes_ecb:     .asciz "aes_ecb"
kw_all:         .asciz "All"
kw_root:        .asciz "Root"
kw_fsr:         .asciz "FsRead"
kw_fsw:         .asciz "FsWrite"
kw_cap_net:     .asciz "Net"
kw_cap_proc:    .asciz "Proc"
kw_cap_env:     .asciz "Env"
kw_cap_clk:     .asciz "Clock"
kw_cap_rand:    .asciz "Rand"
kw_tls_ver:     .asciz "tls_verify"
kw_err_kw:      .asciz "Err"
kw_i64:         .asciz "i64"
kw_i32:         .asciz "i32"
kw_u64:         .asciz "u64"
kw_f64:         .asciz "f64"
kw_bool:        .asciz "bool"
kw_char:        .asciz "char"
kw_unit:        .asciz "Unit"
kw_alloc:       .asciz "alloc"
kw_san_sql:     .asciz "sanitize_sql"
kw_san_cmd:     .asciz "sanitize_cmd"
kw_san_path:    .asciz "sanitize_path"
kw_esc_html:    .asciz "escape_html"
kw_san_url:     .asciz "sanitize_url"
kw_san_log:     .asciz "sanitize_log"
kw_const_eq:    .asciz "const_eq"
kw_ct_eq:       .asciz "const_time_eq"
kw_allow:       .asciz "allow"
p_at:           .asciz "@"

p_dsemi:        .asciz ";;"
p_dotstar:      .asciz ".*"
p_eq:           .asciz "="
p_eqeq:         .asciz "=="
p_ne:           .asciz "!="
p_lbrace:       .asciz "{"
p_rbrace:       .asciz "}"
p_lparen:       .asciz "("
p_rparen:       .asciz ")"
p_lbrack:       .asciz "["
p_rbrack:       .asciz "]"
p_colon:        .asciz ":"
p_semi:         .asciz ";"
p_dot:          .asciz "."
p_comma:        .asciz ","
p_slash:        .asciz "/"
p_pct:          .asciz "%"
p_plus:         .asciz "+"
p_shl:          .asciz "<<"
p_lt:           .asciz "<"
p_gt:           .asciz ">"
p_fatarrow:     .asciz "=>"
p_zero:         .asciz "0"
p_64:           .asciz "64"
p_o777:         .asciz "0o777"
p_o666:         .asciz "0o666"
p_star_s:       .asciz "*"
p_sql_sel:      .asciz "select "
p_sql_ins:      .asciz "insert "
p_sql_del:      .asciz "delete "
p_sql_upd:      .asciz "update "
p_sql_drop:     .asciz "drop "
p_sql_union:    .asciz "union "
p_sql_where:    .asciz "where "
p_sql_from:     .asciz "from "
p_sh_c:         .asciz "sh -c"
p_bash_c:       .asciz "bash -c"
p_sh_bin:       .asciz "/bin/sh"
p_sh_cmd:       .asciz "cmd /c"
p_sh_tar:       .asciz "tar "
p_sh_zip:       .asciz "zip "
p_sh_rm:        .asciz "rm -rf"
p_sh_curl:      .asciz "curl "
p_sh_wget:      .asciz "wget "
p_sh_ssh:       .asciz "ssh "
p_sh_sudo:      .asciz "sudo "
p_xss_script:   .asciz "<script"
p_xss_img:      .asciz "<img"
p_xss_onerror:  .asciz "onerror="
p_xss_div:      .asciz "<div"
p_path_trav:    .asciz "../"
p_path_etc:     .asciz "/etc/"
p_path_var:     .asciz "/var/"
p_path_tmp:     .asciz "/tmp/"
p_redos1:       .asciz "(a+)+"
p_redos2:       .asciz "(.*)*"

# Secret prefix table (exact case-sensitive patterns in ANY string literal)
sp_sk:          .asciz "sk-"
sp_pk:          .asciz "pk_live"
sp_akia:        .asciz "AKIA"
sp_asia:        .asciz "ASIA"
sp_ghp:         .asciz "ghp_"
sp_gho:         .asciz "gho_"
sp_ghpat:       .asciz "github_pat_"
sp_glpat:       .asciz "glpat-"
sp_xoxb:        .asciz "xoxb-"
sp_xoxp:        .asciz "xoxp-"
sp_aiza:        .asciz "AIza"
sp_jwt:         .asciz "eyJ"
sp_pem:         .asciz "-----BEGIN"

# Sensitive variable-name substrings (lowercase!)
sn_apikey:      .asciz "api_key"
sn_apikey2:     .asciz "apikey"
sn_secret:      .asciz "secret"
sn_password:    .asciz "password"
sn_passwd:      .asciz "passwd"
sn_pwd:         .asciz "pwd"
sn_token:       .asciz "token"
sn_salt:        .asciz "salt"
sn_jwt:         .asciz "jwt"
sn_hmac:        .asciz "hmac"
sn_privkey:     .asciz "private_key"
sn_cred:        .asciz "credential"
sn_bearer:      .asciz "bearer"
sn_access:      .asciz "access_key"
sn_auth:        .asciz "auth"
sn_key:         .asciz "key"

.text

# emit_diag_lc(rdi = 1-based rule_num, rsi = line, rdx = col)
emit_diag_lc:
    push rbx
    push r12
    # Check audit-logged suppressions (only suppress when reason is present!)
    mov  rcx, qword ptr [SUPP_COUNT]
    test rcx, rcx
    jz   .edlc_nosupp
    xor  r8, r8
.edlc_sl:
    cmp  r8, rcx
    jge  .edlc_nosupp
    imul r9, r8, 80
    lea  r10, [SUPP_BUF + r9]
    cmp  qword ptr [r10 + 0], rdi
    jne  .edlc_sn
    mov  r11, qword ptr [r10 + 8]
    cmp  r11, rsi
    je   .edlc_sline
    inc  r11
    cmp  r11, rsi
    jne  .edlc_sn
.edlc_sline:
    test qword ptr [r10 + 16], 1   # requires non-empty reason!
    jz   .edlc_sn
    or   qword ptr [r10 + 16], 2   # mark applied = 1
    pop  r12
    pop  rbx
    ret
.edlc_sn:
    inc  r8
    jmp  .edlc_sl
.edlc_nosupp:
    mov  r12, qword ptr [DIAG_COUNT]
    cmp  r12, 512
    jge  .edlc_full
    dec  rdi
    mov  rax, r12
    shl  rax, 5
    lea  rbx, [DIAG_BUF + rax]
    mov  qword ptr [rbx + 0], rdi
    mov  qword ptr [rbx + 8], rsi
    mov  qword ptr [rbx + 16], rdx
    mov  qword ptr [rbx + 24], 0
    inc  r12
    mov  qword ptr [DIAG_COUNT], r12
    imul rax, rdi, 56
    mov  rcx, qword ptr [CHECKS_TABLE + rax + 16]
    cmp  byte ptr [rcx], 'e'
    je   .edlc_e
    cmp  byte ptr [rcx], 'w'
    je   .edlc_w
    inc  qword ptr [INFO_COUNT]
    jmp  .edlc_full
.edlc_e:
    inc  qword ptr [ERR_COUNT]
    jmp  .edlc_full
.edlc_w:
    inc  qword ptr [WARN_COUNT]
.edlc_full:
    pop  r12
    pop  rbx
    ret

# emit_diag_tok(rdi = 1-based rule_num, rsi = tok_ptr)
emit_diag_tok:
    mov  rax, qword ptr [rsi + 24]
    mov  edx, eax                  # line
    shr  rax, 32                   # col
    push rdx
    mov  rdx, rax                  # col
    pop  rsi                       # line
    jmp  emit_diag_lc

# tok_at(rdi = idx) -> rax = ptr into TOK_BUF
tok_at:
    shl  rdi, 5
    lea  rax, [TOK_BUF + rdi]
    ret

# copy_tok_str(rdi = tok_ptr, rsi = dst_buf)
.global copy_tok_str
copy_tok_str:
    push rcx
    push r8
    push r9
    mov  r8, qword ptr [rdi + 8]
    mov  r9, qword ptr [rdi + 16]
    cmp  r9, 31
    jle  .cts_ok
    mov  r9, 31
.cts_ok:
    xor  rcx, rcx
.cts_l:
    cmp  rcx, r9
    jge  .cts_d
    mov  al, byte ptr [r8 + rcx]
    mov  byte ptr [rsi + rcx], al
    inc  rcx
    jmp  .cts_l
.cts_d:
    mov  byte ptr [rsi + rcx], 0
    pop  r9
    pop  r8
    pop  rcx
    ret

# name_is_sensitive(rdi = ptr, rsi = len) -> eax = 1 or 0
name_is_sensitive:
    push rbx
    push r12
    mov  rbx, rdi
    mov  r12, rsi
    .macro CK_SENS pat
        mov rdi, rbx
        mov rsi, r12
        lea rdx, [\pat]
        call str_ci_contains_n
        test eax, eax
        jnz .ns_yes
    .endm
    CK_SENS sn_apikey
    CK_SENS sn_apikey2
    CK_SENS sn_secret
    CK_SENS sn_password
    CK_SENS sn_passwd
    CK_SENS sn_pwd
    CK_SENS sn_token
    CK_SENS sn_salt
    CK_SENS sn_jwt
    CK_SENS sn_hmac
    CK_SENS sn_privkey
    CK_SENS sn_cred
    CK_SENS sn_bearer
    CK_SENS sn_access
    CK_SENS sn_auth
    xor  eax, eax
    pop  r12
    pop  rbx
    ret
.ns_yes:
    mov  eax, 1
    pop  r12
    pop  rbx
    ret

# str_is_secret_literal(rdi = ptr, rsi = len) -> eax = 1 or 0
str_is_secret_literal:
    push rbx
    push r12
    mov  rbx, rdi
    mov  r12, rsi
    .macro CK_SP pat
        mov rdi, rbx
        mov rsi, r12
        lea rdx, [\pat]
        call str_contains_n
        test rax, rax
        jnz .sl_yes
    .endm
    CK_SP sp_sk
    CK_SP sp_pk
    CK_SP sp_akia
    CK_SP sp_asia
    CK_SP sp_ghp
    CK_SP sp_gho
    CK_SP sp_ghpat
    CK_SP sp_glpat
    CK_SP sp_xoxb
    CK_SP sp_xoxp
    CK_SP sp_aiza
    CK_SP sp_jwt
    CK_SP sp_pem
    # Heuristic entropy + hex + base64 check (baseline x86-64-v1, zero FPU/libc)
    cmp  r12, 20
    jl   .sl_no
    xor  rcx, rcx
    xor  r8d, r8d                  # class mask
    xor  r9, r9                    # unique bitmap [0..63]
    xor  r10, r10                  # unique bitmap [64..127]
    mov  r11, 3                    # bit0=all_hex, bit1=all_b64
.ent_l:
    cmp  rcx, r12
    jge  .ent_done
    movzx eax, byte ptr [rbx + rcx]
    cmp  al, ' '
    je   .sl_no                    # normal English sentence has spaces
    cmp  al, 9
    je   .sl_no
    cmp  al, 10
    je   .sl_no
    cmp  al, '<'
    je   .sl_no                    # HTML markup is not a credential literal
    cmp  al, '>'
    je   .sl_no
    # Set unique bit for ASCII 0..127
    cmp  eax, 64
    jge  .ub_hi
    push rcx
    mov  ecx, eax
    mov  rdx, 1
    shl  rdx, cl
    or   r9, rdx
    pop  rcx
    jmp  .ub_cls
.ub_hi:
    cmp  eax, 128
    jge  .ub_cls
    push rcx
    lea  ecx, [eax - 64]
    mov  rdx, 1
    shl  rdx, cl
    or   r10, rdx
    pop  rcx
.ub_cls:
    # Check hex / b64 / char classes
    cmp  al, 'A'
    jl   .e_lo
    cmp  al, 'Z'
    jg   .e_lo
    or   r8d, 1
    cmp  al, 'F'
    jle  .e_nxt
    and  r11, ~1                   # not hex
    jmp  .e_nxt
.e_lo:
    cmp  al, 'a'
    jl   .e_dg
    cmp  al, 'z'
    jg   .e_dg
    or   r8d, 2
    cmp  al, 'f'
    jle  .e_nxt
    and  r11, ~1
    jmp  .e_nxt
.e_dg:
    cmp  al, '0'
    jl   .e_sym
    cmp  al, '9'
    jg   .e_sym
    or   r8d, 4
    jmp  .e_nxt
.e_sym:
    or   r8d, 8
    and  r11, ~1                   # not hex
    cmp  al, '+'
    je   .e_nxt
    cmp  al, '/'
    je   .e_nxt
    cmp  al, '='
    je   .e_nxt
    cmp  al, '_'
    je   .e_nxt
    cmp  al, '-'
    je   .e_nxt
    and  r11, ~2                   # not base64
.e_nxt:
    inc  rcx
    jmp  .ent_l
.ent_done:
    # Count unique ASCII chars in (r9, r10) -> edi
    xor  edi, edi
    mov  rax, r9
.cu_1:
    test rax, rax
    jz   .cu_2prep
    mov  edx, eax
    and  edx, 1
    add  edi, edx
    shr  rax, 1
    jmp  .cu_1
.cu_2prep:
    mov  rax, r10
.cu_2:
    test rax, rax
    jz   .cu_done
    mov  edx, eax
    and  edx, 1
    add  edi, edx
    shr  rax, 1
    jmp  .cu_2
.cu_done:
    # Rule A: standalone hex key (len >= 32, all hex, >= 6 distinct chars)
    cmp  r12, 32
    jl   .chk_b64
    test r11, 1
    jz   .chk_b64
    cmp  edi, 6
    jge  .sl_yes
.chk_b64:
    # Rule B: high-entropy base64 token (len >= 24, all b64, >= 10 distinct chars)
    cmp  r12, 24
    jl   .chk_cls
    test r11, 2
    jz   .chk_cls
    cmp  edi, 10
    jge  .sl_yes
.chk_cls:
    # Rule C: len >= 20, >= 3 char classes, >= 8 distinct chars
    xor  eax, eax
    mov  ecx, r8d
.cnt_b:
    test ecx, ecx
    jz   .cnt_bd
    mov  edx, ecx
    and  edx, 1
    add  eax, edx
    shr  ecx, 1
    jmp  .cnt_b
.cnt_bd:
    cmp  eax, 3
    jl   .sl_no
    cmp  edi, 8
    jge  .sl_yes
.sl_no:
    xor  eax, eax
    pop  r12
    pop  rbx
    ret
.sl_yes:
    mov  eax, 1
    pop  r12
    pop  rbx
    ret

# sym_find(rdi = name_cstr) -> rax = sym_ptr or 0
sym_find:
    push rbx
    push r12
    mov  r12, rdi
    xor  rbx, rbx
.sf_l:
    cmp  rbx, qword ptr [SYM_COUNT]
    jge  .sf_no
    mov  rax, rbx
    shl  rax, 6
    lea  rdi, [SYM_TBL + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .sf_hit
    inc  rbx
    jmp  .sf_l
.sf_hit:
    mov  rax, rbx
    shl  rax, 6
    lea  rax, [SYM_TBL + rax]
    pop  r12
    pop  rbx
    ret
.sf_no:
    xor  rax, rax
    pop  r12
    pop  rbx
    ret

# sym_add(rdi = name_cstr, rsi = flags, rdx = line, rcx = col) -> rax = sym_ptr
sym_add:
    push rbx
    mov  rbx, qword ptr [SYM_COUNT]
    cmp  rbx, 128
    jge  .sa_full
    mov  rax, rbx
    shl  rax, 6
    lea  r8, [SYM_TBL + rax]
    xor  r9, r9
.sa_cp:
    mov  r10b, byte ptr [rdi + r9]
    mov  byte ptr [r8 + r9], r10b
    test r10b, r10b
    jz   .sa_m
    inc  r9
    cmp  r9, 31
    jl   .sa_cp
    mov  byte ptr [r8 + 31], 0
.sa_m:
    mov  qword ptr [r8 + 32], rsi
    mov  qword ptr [r8 + 40], rdx
    mov  qword ptr [r8 + 48], rcx
    mov  qword ptr [r8 + 56], 0
    inc  rbx
    mov  qword ptr [SYM_COUNT], rbx
    mov  rax, r8
    pop  rbx
    ret
.sa_full:
    xor  rax, rax
    pop  rbx
    ret

# fn_find(rdi = name_cstr) -> rax = fn_idx or -1
fn_find:
    push rbx
    push r12
    mov  r12, rdi
    xor  rbx, rbx
.ff_l:
    cmp  rbx, qword ptr [FN_COUNT]
    jge  .ff_no
    imul rax, rbx, 96
    lea  rdi, [FN_TBL + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .ff_hit
    inc  rbx
    jmp  .ff_l
.ff_hit:
    mov  rax, rbx
    pop  r12
    pop  rbx
    ret
.ff_no:
    mov  rax, -1
    pop  r12
    pop  rbx
    ret

# add_call_edge(rdi = caller_idx, rsi = callee_idx)
add_call_edge:
    test rdi, rdi
    js   .ace_d
    test rsi, rsi
    js   .ace_d
    cmp  rdi, rsi
    je   .ace_d
    mov  rax, qword ptr [EDGE_COUNT]
    cmp  rax, 256
    jge  .ace_d
    shl  rax, 4
    mov  qword ptr [CALL_EDGES + rax + 0], rdi
    mov  qword ptr [CALL_EDGES + rax + 8], rsi
    inc  qword ptr [EDGE_COUNT]
.ace_d:
    ret

# record_eff_cap(rdi = eff_bit, rsi = cap_bit, rdx = cap_rule_num, rcx = tok_ptr)
record_eff_cap:
    push rbx
    push r12
    push r13
    push r14
    mov  r12, rdi                  # eff_bit
    mov  r13, rsi                  # cap_bit
    mov  r14, rdx                  # cap_rule_num
    mov  rbx, rcx                  # tok_ptr
    # Update global ACTUAL_EFFS & ACTUAL_CAPS
    or   qword ptr [ACTUAL_EFFS], r12
    or   qword ptr [ACTUAL_CAPS], r13
    # Update current function's actual_effs & check declared capability
    mov  rax, qword ptr [CUR_FN_IDX]
    test rax, rax
    js   .rec_d
    imul r8, rax, 96
    lea  r8, [FN_TBL + r8]
    or   qword ptr [r8 + 56], r12
    test r13, r13
    jz   .rec_d
    test qword ptr [r8 + 64], r13
    jnz  .rec_d
    mov  rdi, r14
    mov  rsi, rbx
    call emit_diag_tok
.rec_d:
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# eff_name_to_bit(rdi = tok_ptr) -> rax = bitmask
eff_name_to_bit:
    push rbx
    mov  rbx, rdi
    .macro EK name, bit
        mov rdi, rbx
        lea rsi, [\name]
        call tok_eq
        test eax, eax
        jnz .eb_\bit
    .endm
    EK kw_pure, 1
    EK kw_net, 8
    EK kw_proc, 16
    EK kw_env, 32
    EK kw_clock, 64
    EK kw_rand, 128
    EK kw_alloc, 256
    xor  rax, rax
    pop  rbx
    ret
.eb_1:   mov rax, EFF_PURE;  pop rbx; ret
.eb_8:   mov rax, EFF_NET;   pop rbx; ret
.eb_16:  mov rax, EFF_PROC;  pop rbx; ret
.eb_32:  mov rax, EFF_ENV;   pop rbx; ret
.eb_64:  mov rax, EFF_CLOCK; pop rbx; ret
.eb_128: mov rax, EFF_RAND;  pop rbx; ret
.eb_256: mov rax, EFF_ALLOC; pop rbx; ret

# const_sec_add(rdi = name_cstr)
const_sec_add:
    mov  rax, qword ptr [CONST_SEC_COUNT]
    cmp  rax, 64
    jge  .csa_d
    shl  rax, 5
    lea  r8, [CONST_SEC_TBL + rax]
    xor  rcx, rcx
.csa_cp:
    cmp  rcx, 31
    jge  .csa_nul
    mov  dl, byte ptr [rdi + rcx]
    test dl, dl
    jz   .csa_nul
    mov  byte ptr [r8 + rcx], dl
    inc  rcx
    jmp  .csa_cp
.csa_nul:
    mov  byte ptr [r8 + rcx], 0
    inc  qword ptr [CONST_SEC_COUNT]
.csa_d:
    ret

# const_sec_find(rdi = name_cstr) -> rax = 1 if secret const else 0
const_sec_find:
    push rbx
    push r12
    mov  r12, rdi
    xor  rbx, rbx
.csf_l:
    cmp  rbx, qword ptr [CONST_SEC_COUNT]
    jge  .csf_no
    mov  rax, rbx
    shl  rax, 5
    lea  rdi, [CONST_SEC_TBL + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .csf_yes
    inc  rbx
    jmp  .csf_l
.csf_yes:
    mov  rax, 1
    pop  r12
    pop  rbx
    ret
.csf_no:
    xor  rax, rax
    pop  r12
    pop  rbx
    ret

# classify_str_frag(rdi = ptr, rsi = len) -> rax = SYM_FRAG_* bitmask
classify_str_frag:
    push rbx
    push r12
    push r13
    mov  r12, rdi
    mov  r13, rsi
    xor  rbx, rbx
    .macro CSF_CHK pat, flag
        mov rdi, r12; mov rsi, r13; lea rdx, [\pat]; call str_ci_contains_n
        test eax, eax; jz .csfk_\@; or rbx, \flag
    .csfk_\@:
    .endm
    CSF_CHK p_sql_sel,     SYM_FRAG_SQL
    CSF_CHK p_sql_ins,     SYM_FRAG_SQL
    CSF_CHK p_sql_del,     SYM_FRAG_SQL
    CSF_CHK p_sql_upd,     SYM_FRAG_SQL
    CSF_CHK p_sql_drop,    SYM_FRAG_SQL
    CSF_CHK p_sql_union,   SYM_FRAG_SQL
    CSF_CHK p_sql_where,   SYM_FRAG_SQL
    CSF_CHK p_sql_from,    SYM_FRAG_SQL
    CSF_CHK p_sh_c,        SYM_FRAG_SHELL
    CSF_CHK p_bash_c,      SYM_FRAG_SHELL
    CSF_CHK p_sh_bin,      SYM_FRAG_SHELL
    CSF_CHK p_sh_cmd,      SYM_FRAG_SHELL
    CSF_CHK p_sh_tar,      SYM_FRAG_SHELL
    CSF_CHK p_sh_zip,      SYM_FRAG_SHELL
    CSF_CHK p_sh_rm,       SYM_FRAG_SHELL
    CSF_CHK p_sh_curl,     SYM_FRAG_SHELL
    CSF_CHK p_sh_wget,     SYM_FRAG_SHELL
    CSF_CHK p_sh_ssh,      SYM_FRAG_SHELL
    CSF_CHK p_sh_sudo,     SYM_FRAG_SHELL
    CSF_CHK p_xss_script,  SYM_FRAG_XSS
    CSF_CHK p_xss_img,     SYM_FRAG_XSS
    CSF_CHK p_xss_onerror, SYM_FRAG_XSS
    CSF_CHK p_xss_div,     SYM_FRAG_XSS
    CSF_CHK p_path_trav,   SYM_FRAG_PATH
    CSF_CHK p_path_etc,    SYM_FRAG_PATH
    CSF_CHK p_path_var,    SYM_FRAG_PATH
    CSF_CHK p_path_tmp,    SYM_FRAG_PATH
    mov  rax, rbx
    pop  r13
    pop  r12
    pop  rbx
    ret

# const_frag_add(rdi = name_cstr, rsi = frag_bits)
const_frag_add:
    mov  rax, qword ptr [CONST_FRAG_COUNT]
    cmp  rax, 64
    jge  .cfa_d
    imul rax, rax, 40
    lea  r8, [CONST_FRAG_TBL + rax]
    xor  rcx, rcx
.cfa_cp:
    cmp  rcx, 31
    jge  .cfa_nul
    mov  dl, byte ptr [rdi + rcx]
    test dl, dl
    jz   .cfa_nul
    mov  byte ptr [r8 + rcx], dl
    inc  rcx
    jmp  .cfa_cp
.cfa_nul:
    mov  byte ptr [r8 + rcx], 0
    mov  qword ptr [r8 + 32], rsi
    inc  qword ptr [CONST_FRAG_COUNT]
.cfa_d:
    ret

# const_frag_find(rdi = name_cstr) -> rax = frag_bits (0 if not found)
const_frag_find:
    push rbx
    push r12
    mov  r12, rdi
    xor  rbx, rbx
.cff_l:
    cmp  rbx, qword ptr [CONST_FRAG_COUNT]
    jge  .cff_no
    imul rax, rbx, 40
    lea  rdi, [CONST_FRAG_TBL + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .cff_hit
    inc  rbx
    jmp  .cff_l
.cff_hit:
    imul rax, rbx, 40
    mov  rax, qword ptr [CONST_FRAG_TBL + rax + 32]
    pop  r12
    pop  rbx
    ret
.cff_no:
    xor  rax, rax
    pop  r12
    pop  rbx
    ret

# emit_frag_taint(rdi = frag_bits, rsi = tok_ptr) -> rax = TAINT_* bits to OR onto LHS
emit_frag_taint:
    push rbx
    push r12
    push r13
    mov  r12, rdi                  # frag_bits
    mov  r13, rsi                  # tok_ptr
    xor  rbx, rbx                  # out TAINT_* bits
    mov  rcx, qword ptr [CUR_FN_IDX]
    test r12, SYM_FRAG_SQL
    jz   .eft_sh
    mov  rdi, 51; mov rsi, r13; call emit_diag_tok
    or   rbx, (SYM_TAINTED | TAINT_SQL)
    mov  rcx, qword ptr [CUR_FN_IDX]; test rcx, rcx; js .eft_sh
    imul rcx, rcx, 96; or qword ptr [FN_TBL + rcx + 88], FN_RET_SQL
.eft_sh:
    test r12, SYM_FRAG_SHELL
    jz   .eft_x
    mov  rdi, 52; mov rsi, r13; call emit_diag_tok
    or   rbx, (SYM_TAINTED | TAINT_SHELL)
    mov  rcx, qword ptr [CUR_FN_IDX]; test rcx, rcx; js .eft_x
    imul rcx, rcx, 96; or qword ptr [FN_TBL + rcx + 88], FN_RET_SHELL
.eft_x:
    test r12, SYM_FRAG_XSS
    jz   .eft_p
    mov  rdi, 54; mov rsi, r13; call emit_diag_tok
    or   rbx, (SYM_TAINTED | TAINT_XSS)
    mov  rcx, qword ptr [CUR_FN_IDX]; test rcx, rcx; js .eft_p
    imul rcx, rcx, 96; or qword ptr [FN_TBL + rcx + 88], FN_RET_XSS
.eft_p:
    test r12, SYM_FRAG_PATH
    jz   .eft_d
    mov  rdi, 53; mov rsi, r13; call emit_diag_tok
    or   rbx, (SYM_TAINTED | TAINT_PATH)
    mov  rcx, qword ptr [CUR_FN_IDX]; test rcx, rcx; js .eft_d
    imul rcx, rcx, 96; or qword ptr [FN_TBL + rcx + 88], FN_RET_PATH
.eft_d:
    mov  rax, rbx
    pop  r13
    pop  r12
    pop  rbx
    ret

# ------------------------------------------------------------------
# Main entry: run_all_checks(rdi = src_buf, rsi = src_len)
# ------------------------------------------------------------------
.global run_all_checks
run_all_checks:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 40

    # Reset all analyzer state
    mov  qword ptr [DIAG_COUNT], 0
    mov  qword ptr [ERR_COUNT], 0
    mov  qword ptr [WARN_COUNT], 0
    mov  qword ptr [INFO_COUNT], 0
    mov  qword ptr [ACTUAL_EFFS], 0
    mov  qword ptr [ACTUAL_CAPS], 0
    mov  qword ptr [FN_COUNT], 0
    mov  qword ptr [EDGE_COUNT], 0
    mov  qword ptr [SYM_COUNT], 0
    mov  qword ptr [CONST_SEC_COUNT], 0
    mov  qword ptr [CONST_FRAG_COUNT], 0
    mov  qword ptr [CUR_FN_IDX], -1
    mov  qword ptr [LAST_DOC_LINE], 0

    # Step 1: PROPER LEXING (separates comments, strings, doc comments, exact line/col!)
    call lex_source
    mov  r13, rax                  # total tokens (incl EOF)

    # Step 1b: Parse @allow(AXxxx, "reason") attribute suppressions into SUPP_BUF
    xor  r12, r12
.allow_l:
    mov  rax, r13
    sub  rax, r12
    cmp  rax, 5
    jl   .allow_done
    mov  rdi, r12
    call tok_at
    mov  rbx, rax                  # '@'
    mov  rdi, rbx
    lea  rsi, [p_at]
    call tok_eq
    test eax, eax
    jz   .allow_n
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [kw_allow]
    call tok_eq
    test eax, eax
    jz   .allow_n
    lea  rdi, [r12 + 2]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_lparen]
    call tok_eq
    test eax, eax
    jz   .allow_n
    lea  rdi, [r12 + 3]
    call tok_at
    mov  r8, rax                   # AXxxx token
    cmp  qword ptr [r8 + 16], 5
    jne  .allow_n
    mov  r9, qword ptr [r8 + 8]
    cmp  byte ptr [r9 + 0], 'A'
    jne  .allow_n
    cmp  byte ptr [r9 + 1], 'X'
    jne  .allow_n
    # Parse 3 digits
    xor  r14, r14
    mov  rcx, 2
.al_dg:
    cmp  rcx, 5
    jge  .al_dg_ok
    movzx eax, byte ptr [r9 + rcx]
    sub  eax, '0'
    cmp  eax, 9
    ja   .allow_n
    imul r14, r14, 10
    add  r14, rax
    inc  rcx
    jmp  .al_dg
.al_dg_ok:
    cmp  r14, 1
    jl   .allow_n
    cmp  r14, 120
    jg   .allow_n
    # Optional , "reason"
    xor  rdx, rdx
    xor  rcx, rcx
    lea  rax, [r12 + 5]
    cmp  rax, r13
    jge  .al_reg
    lea  rdi, [r12 + 4]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_comma]
    call tok_eq
    test eax, eax
    jz   .al_reg
    lea  rdi, [r12 + 5]
    call tok_at
    cmp  qword ptr [rax + 0], 4    # TOK_STR
    jne  .al_reg
    mov  rdx, qword ptr [rax + 8]
    mov  rcx, qword ptr [rax + 16]
.al_reg:
    mov  rax, qword ptr [rbx + 24]
    mov  esi, eax                  # line
    mov  rdi, r14                  # rule_num
    call add_suppression
.allow_n:
    inc  r12
    jmp  .allow_l
.allow_done:
    # Step 1c: Collect secret top-level constants into CONST_SEC_TBL
    xor  r12, r12
.csec_l:
    cmp  r12, r13
    jge  .csec_done
    mov  rdi, r12
    call tok_at
    mov  rbx, rax
    mov  rdi, rbx
    lea  rsi, [kw_const]
    call tok_eq
    test eax, eax
    jz   .csec_n
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rbx, rax                  # const NAME tok (callee-saved!)
    cmp  qword ptr [rbx + 0], 1
    jne  .csec_n
    # Check sensitive name
    xor  r14, r14                  # is_secret = 0
    mov  rdi, qword ptr [rbx + 8]
    mov  rsi, qword ptr [rbx + 16]
    call name_is_sensitive
    test eax, eax
    jz   .csec_find_eq
    mov  r14, 1
.csec_find_eq:
    lea  r15, [r12 + 2]
.csec_eq:
    cmp  r15, r13
    jge  .csec_n
    mov  rdi, r15
    call tok_at
    mov  r9, rax
    mov  rdi, r9
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .csec_n
    mov  rdi, r9
    lea  rsi, [p_eq]
    call tok_eq
    test eax, eax
    jz   .csec_eqn
    lea  rdi, [r15 + 1]
    call tok_at
    mov  r9, rax                   # RHS tok
    cmp  qword ptr [r9 + 0], 4     # TOK_STR
    jne  .csec_n
    # Record SQL/shell/XSS/path fragment consts in CONST_FRAG_TBL
    push r9
    mov  rdi, qword ptr [r9 + 8]
    mov  rsi, qword ptr [r9 + 16]
    call classify_str_frag
    pop  r9
    test rax, rax
    jz   .csec_chk_sec
    push rax
    push r9
    mov  rdi, rbx
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    pop  r9
    pop  rsi
    push r9
    lea  rdi, [TMP_TOK_STR]
    call const_frag_add
    pop  r9
.csec_chk_sec:
    test r14, r14
    jnz  .csec_add
    mov  rdi, qword ptr [r9 + 8]
    mov  rsi, qword ptr [r9 + 16]
    call str_is_secret_literal
    test eax, eax
    jz   .csec_n
.csec_add:
    mov  rdi, rbx
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call const_sec_add
    jmp  .csec_n
.csec_eqn:
    inc  r15
    jmp  .csec_eq
.csec_n:
    inc  r12
    jmp  .csec_l
.csec_done:

    # Emit lexical hygiene findings (AX001, AX002, AX003) recorded by lexer
    xor  rbx, rbx
.emit_lex_l:
    cmp  rbx, qword ptr [LEX_DIAG_COUNT]
    jge  .emit_lex_d
    mov  rax, rbx
    shl  rax, 4
    mov  rdi, qword ptr [LEX_DIAG_BUF + rax + 0]
    mov  rcx, qword ptr [LEX_DIAG_BUF + rax + 8]
    mov  esi, ecx                  # line
    shr  rcx, 32
    mov  rdx, rcx                  # col
    call emit_diag_lc
    inc  rbx
    jmp  .emit_lex_l
.emit_lex_d:

    # Step 2: Check top-level & collect FN_TBL (Pass 1: functions, relationships, signatures)
    xor  r12, r12                  # token index
    mov  qword ptr [rsp + 0], 0    # cur_fn_is_pub
    mov  qword ptr [rsp + 8], 0    # cur_fn_has_doc
    mov  qword ptr [rsp + 16], 0   # cur_fn_is_async
    mov  qword ptr [rsp + 24], 0   # brace_depth
.p1_tok:
    cmp  r12, r13
    jge  .p1_end
    mov  rdi, r12
    call tok_at
    mov  rbx, rax                  # tok
    mov  rax, qword ptr [rbx + 0]  # kind
    cmp  rax, 0                    # EOF
    je   .p1_end
    cmp  rax, 5                    # TOK_DOC
    jne  .p1_chk_pub
    mov  qword ptr [rsp + 8], 1
    inc  r12
    jmp  .p1_tok
.p1_chk_pub:
    cmp  qword ptr [rsp + 24], 0
    jne  .p1_track_br
    mov  rdi, rbx
    lea  rsi, [kw_pub]
    call tok_eq
    test eax, eax
    jz   .p1_chk_async
    mov  qword ptr [rsp + 0], 1
    inc  r12
    jmp  .p1_tok
.p1_chk_async:
    mov  rdi, rbx
    lea  rsi, [kw_async]
    call tok_eq
    test eax, eax
    jz   .p1_chk_fn
    mov  qword ptr [rsp + 16], 1
    inc  r12
    jmp  .p1_tok
.p1_chk_fn:
    mov  rdi, rbx
    lea  rsi, [kw_fn]
    call tok_eq
    test eax, eax
    jz   .p1_track_br
    # Register function in FN_TBL!
    mov  r14, qword ptr [FN_COUNT]
    cmp  r14, 64
    jge  .p1_skip_fn
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r15, rax                  # fn name tok
    # AX111: duplicate function declaration
    mov  rdi, r15
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call fn_find
    test rax, rax
    js   .p1_fn_new
    mov  rdi, 111
    mov  rsi, r15
    call emit_diag_tok
.p1_fn_new:
    imul rax, r14, 96
    lea  rdi, [FN_TBL + rax]
    # Copy name
    xor  rcx, rcx
.fnn_cp:
    mov  r8b, byte ptr [TMP_TOK_STR + rcx]
    mov  byte ptr [rdi + rcx], r8b
    test r8b, r8b
    jz   .fnn_meta
    inc  rcx
    jmp  .fnn_cp
.fnn_meta:
    mov  rax, qword ptr [r15 + 24]
    mov  edx, eax
    shr  rax, 32
    mov  qword ptr [rdi + 32], rdx   # decl_line
    mov  qword ptr [rdi + 40], rax   # decl_col
    mov  qword ptr [rdi + 48], 0     # decl_effs
    mov  qword ptr [rdi + 56], 0     # actual_effs
    mov  qword ptr [rdi + 64], 0     # decl_caps
    xor  rcx, rcx
    cmp  qword ptr [rsp + 0], 1
    jne  .fm_doc
    or   rcx, FN_PUB
.fm_doc:
    cmp  qword ptr [rsp + 8], 1
    jne  .fm_asy
    or   rcx, FN_HAS_DOC
.fm_asy:
    cmp  qword ptr [rsp + 16], 1
    jne  .fm_sv
    or   rcx, FN_ASYNC
.fm_sv:
    mov  qword ptr [rdi + 72], rcx
    mov  qword ptr [rdi + 80], 0     # param_taint
    mov  qword ptr [rdi + 88], 0     # ret_flags
    # AX119: pub fn missing /// doc comment
    test rcx, FN_PUB
    jz   .p1_sig_scan
    test rcx, FN_HAS_DOC
    jnz  .p1_sig_scan
    push rdi
    mov  rdi, 119
    mov  rsi, r15
    call emit_diag_tok
    pop  rdi
.p1_sig_scan:
    # Scan signature tokens until '{' (or ';') to gather cap<X>, eff [...], pre, post, Tainted<>
    push rdi                         # fn_entry ptr
    lea  r15, [r12 + 2]              # after fn name
    xor  r8, r8                      # in_eff_list
    xor  r9, r9                      # param_idx
.sig_l:
    cmp  r15, r13
    jge  .sig_end
    mov  rdi, r15
    call tok_at
    mov  rbx, rax
    mov  rdi, rbx
    lea  rsi, [p_lbrace]
    call tok_eq
    test eax, eax
    jnz  .sig_end
    mov  rdi, rbx
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .sig_end
    # Check eff [ ... ]
    mov  rdi, rbx
    lea  rsi, [kw_eff]
    call tok_eq
    test eax, eax
    jz   .sig_chk_rbr
    mov  r8, 1
    mov  rax, qword ptr [rsp]
    or   qword ptr [rax + 72], FN_HAS_EFF
    inc  r15
    jmp  .sig_l
.sig_chk_rbr:
    test r8, r8
    jz   .sig_chk_cap
    mov  rdi, rbx
    lea  rsi, [p_rbrack]
    call tok_eq
    test eax, eax
    jz   .sig_eff_tok
    xor  r8, r8
    inc  r15
    jmp  .sig_l
.sig_eff_tok:
    # Handle io.read / io.write vs single eff token
    mov  rdi, rbx
    lea  rsi, [kw_io]
    call tok_eq
    test eax, eax
    jz   .sig_eff_single
    lea  rdi, [r15 + 2]
    call tok_at
    mov  rcx, rax
    mov  rdi, rcx
    lea  rsi, [kw_read]
    call tok_eq
    test eax, eax
    jz   .sig_io_w
    mov  rax, qword ptr [rsp]
    or   qword ptr [rax + 48], EFF_IO_READ
    add  r15, 3
    jmp  .sig_l
.sig_io_w:
    mov  rdi, rcx
    lea  rsi, [kw_write]
    call tok_eq
    test eax, eax
    jz   .sig_nxt
    mov  rax, qword ptr [rsp]
    or   qword ptr [rax + 48], EFF_IO_WRITE
    add  r15, 3
    jmp  .sig_l
.sig_eff_single:
    mov  rdi, rbx
    call eff_name_to_bit
    test rax, rax
    jz   .sig_nxt
    mov  rcx, qword ptr [rsp]
    or   qword ptr [rcx + 48], rax
    inc  r15
    jmp  .sig_l
.sig_chk_cap:
    mov  rdi, rbx
    lea  rsi, [kw_cap]
    call tok_eq
    test eax, eax
    jz   .sig_chk_taint
    lea  rdi, [r15 + 1]
    call tok_at
    mov  rcx, rax
    push rcx
    mov  rdi, rcx
    lea  rsi, [kw_all]
    call tok_eq
    test eax, eax
    jnz  .sig_bad_cap
    mov  rdi, qword ptr [rsp]
    lea  rsi, [kw_root]
    call tok_eq
    test eax, eax
    jz   .sig_cap_ok
.sig_bad_cap:
    mov  rdi, 48
    mov  rsi, qword ptr [rsp]
    call emit_diag_tok
.sig_cap_ok:
    mov  rcx, qword ptr [rsp]
    pop  rcx
    mov  rax, qword ptr [rsp]
    .macro SC name, bit
        push rax
        mov rdi, rcx
        lea rsi, [\name]
        call tok_eq
        pop rax
        test eax, eax
        jz .scn_\bit
        or qword ptr [rax + 64], \bit
    .scn_\bit:
    .endm
    SC kw_fsr, CAP_FSR
    SC kw_fsw, CAP_FSW
    SC kw_cap_net, CAP_NET
    SC kw_cap_proc, CAP_PROC
    SC kw_cap_env, CAP_ENV
    SC kw_cap_clk, CAP_CLK
    SC kw_cap_rand, CAP_RAND
    inc  r15
    jmp  .sig_l
.sig_chk_taint:
    mov  rdi, rbx
    lea  rsi, [kw_tainted]
    call tok_eq
    test eax, eax
    jz   .sig_chk_pre
    mov  rax, qword ptr [rsp]
    or   qword ptr [rax + 80], 1
.sig_chk_pre:
    mov  rdi, rbx
    lea  rsi, [kw_pre]
    call tok_eq
    test eax, eax
    jz   .sig_chk_post
    mov  rax, qword ptr [rsp]
    or   qword ptr [rax + 72], FN_HAS_PRE
.sig_chk_post:
    mov  rdi, rbx
    lea  rsi, [kw_post]
    call tok_eq
    test eax, eax
    jz   .sig_nxt
    mov  rax, qword ptr [rsp]
    or   qword ptr [rax + 72], FN_HAS_POST
.sig_nxt:
    inc  r15
    jmp  .sig_l
.sig_end:
    pop  rdi
    inc  qword ptr [FN_COUNT]
    mov  qword ptr [rsp + 0], 0
    mov  qword ptr [rsp + 8], 0
    mov  qword ptr [rsp + 16], 0
.p1_skip_fn:
    inc  r12
    jmp  .p1_tok
.p1_track_br:
    mov  rdi, rbx
    lea  rsi, [p_lbrace]
    call tok_eq
    test eax, eax
    jz   .p1_rb
    inc  qword ptr [rsp + 24]
    jmp  .p1_reset_mod
.p1_rb:
    mov  rdi, rbx
    lea  rsi, [p_rbrace]
    call tok_eq
    test eax, eax
    jz   .p1_reset_mod
    cmp  qword ptr [rsp + 24], 0
    je   .p1_reset_mod
    dec  qword ptr [rsp + 24]
.p1_reset_mod:
    mov  qword ptr [rsp + 0], 0
    mov  qword ptr [rsp + 8], 0
    mov  qword ptr [rsp + 16], 0
    inc  r12
    jmp  .p1_tok
.p1_end:

    # Check if file contains audit_unsafe
    mov  qword ptr [IN_MOD_UNSAFE], 0
    xor  r12, r12
.au_l:
    cmp  r12, r13
    jge  .au_d
    mov  rdi, r12
    call tok_at
    mov  rdi, rax
    lea  rsi, [kw_audit_uns]
    call tok_eq
    test eax, eax
    jnz  .au_yes
    inc  r12
    jmp  .au_l
.au_yes:
    mov  qword ptr [IN_MOD_UNSAFE], 1
.au_d:

    # ------------------------------------------------------------------
    # Step 3: Deep Token-Stream Pass (ownership, borrows, dataflow taint,
    # upgraded secret detection, call-graph edges, effects, caps, rules)
    # ------------------------------------------------------------------
    xor  r12, r12                  # token index
    mov  qword ptr [rsp + 24], 0   # brace_depth
    mov  qword ptr [CUR_FN_IDX], -1

.p2_loop:
    cmp  r12, r13
    jge  .p2_end
    mov  rdi, r12
    call tok_at
    mov  rbx, rax                  # current tok
    mov  r14, qword ptr [rbx + 0]  # kind
    cmp  r14, 0                    # EOF
    je   .p2_end
    cmp  r14, 5                    # skip TOK_DOC in body pass
    je   .p2_next

    # Track entering a function definition (populate SYM_TBL with params!)
    cmp  qword ptr [rsp + 24], 0
    jne  .p2_in_body
    mov  rdi, rbx
    lea  rsi, [kw_fn]
    call tok_eq
    test eax, eax
    jz   .p2_top_rules
    lea  rdi, [r12 + 1]
    call tok_at
    lea  rsi, [TMP_TOK_STR]
    mov  rdi, rax
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call fn_find
    mov  qword ptr [CUR_FN_IDX], rax
    mov  qword ptr [SYM_COUNT], 0
    mov  qword ptr [LAST_MOVED_TOK], -1
    # Parse parameters inside (...) to register Tainted<>, Secret<>, cap, copy
    lea  r15, [r12 + 2]
.pp_l:
    cmp  r15, r13
    jge  .p2_next
    mov  rdi, r15
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [p_rparen]
    call tok_eq
    test eax, eax
    jnz  .p2_next
    mov  rdi, r8
    lea  rsi, [p_colon]
    call tok_eq
    test eax, eax
    jz   .pp_n
    # param name is at r15 - 1
    lea  rdi, [r15 - 1]
    call tok_at
    push rax
    mov  rdi, rax
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    # Check type at r15 + 1
    lea  rdi, [r15 + 1]
    call tok_at
    mov  r9, rax
    mov  r10, SYM_INIT | SYM_PARAM
    mov  rdi, r9
    lea  rsi, [kw_tainted]
    call tok_eq
    test eax, eax
    jz   .pp_sec
    or   r10, TAINT_ALL
    jmp  .pp_add
.pp_sec:
    mov  rdi, r9
    lea  rsi, [kw_secret]
    call tok_eq
    test eax, eax
    jz   .pp_cap
    or   r10, SYM_SECRET
    jmp  .pp_add
.pp_cap:
    mov  rdi, r9
    lea  rsi, [kw_cap]
    call tok_eq
    test eax, eax
    jz   .pp_copy
    or   r10, SYM_IS_CAP | SYM_IS_COPY
    jmp  .pp_add
.pp_copy:
    mov  rdi, r9
    lea  rsi, [kw_i64]
    call tok_eq
    test eax, eax
    jnz  .pp_set_cp
    mov  rdi, r9
    lea  rsi, [kw_i32]
    call tok_eq
    test eax, eax
    jnz  .pp_set_cp
    mov  rdi, r9
    lea  rsi, [kw_u64]
    call tok_eq
    test eax, eax
    jnz  .pp_set_cp
    mov  rdi, r9
    lea  rsi, [kw_f64]
    call tok_eq
    test eax, eax
    jnz  .pp_set_cp
    mov  rdi, r9
    lea  rsi, [kw_bool]
    call tok_eq
    test eax, eax
    jnz  .pp_set_cp
    mov  rdi, r9
    lea  rsi, [kw_char]
    call tok_eq
    test eax, eax
    jz   .pp_add
.pp_set_cp:
    or   r10, SYM_IS_COPY
.pp_add:
    pop  rax
    mov  rcx, qword ptr [rax + 24]
    mov  edx, ecx
    shr  rcx, 32
    lea  rdi, [TMP_TOK_STR]
    mov  rsi, r10
    call sym_add
.pp_n:
    inc  r15
    jmp  .pp_l

.p2_top_rules:
    # AX112: wildcard import `use ... .*`
    mov  rdi, rbx
    lea  rsi, [kw_use]
    call tok_eq
    test eax, eax
    jz   .p2_top_st
    lea  r15, [r12 + 1]
.wc_l:
    cmp  r15, r13
    jge  .p2_next
    mov  rdi, r15
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .p2_next
    mov  rdi, r8
    lea  rsi, [p_dotstar]
    call tok_eq
    test eax, eax
    jz   .wc_n
    mov  rdi, 112
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.wc_n:
    inc  r15
    jmp  .wc_l
.p2_top_st:
    # AX050: static mut
    mov  rdi, rbx
    lea  rsi, [kw_static]
    call tok_eq
    test eax, eax
    jz   .p2_br_chk
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [kw_mut]
    call tok_eq
    test eax, eax
    jz   .p2_br_chk
    mov  rdi, 50
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.p2_in_body:
.p2_br_chk:
    # Track brace depth
    mov  rdi, rbx
    lea  rsi, [p_lbrace]
    call tok_eq
    test eax, eax
    jz   .p2_rb
    inc  qword ptr [rsp + 24]
    jmp  .p2_next
.p2_rb:
    mov  rdi, rbx
    lea  rsi, [p_rbrace]
    call tok_eq
    test eax, eax
    jz   .p2_tok_checks
    cmp  qword ptr [rsp + 24], 0
    je   .p2_next
    dec  qword ptr [rsp + 24]
    cmp  qword ptr [rsp + 24], 0
    jne  .p2_next
    mov  qword ptr [CUR_FN_IDX], -1
    jmp  .p2_next

.p2_tok_checks:
    # 1. Double semicolon ;; (AX006)
    mov  rdi, rbx
    lea  rsi, [p_dsemi]
    call tok_eq
    test eax, eax
    jz   .ck_str_rules
    mov  rdi, 6
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.ck_str_rules:
    # String literal checks: AX061 secret prefix/entropy, AX060 ReDoS, AX058 SQL concat, AX059 shell concat
    cmp  qword ptr [rbx + 0], 4    # TOK_STR
    jne  .ck_ident_rules
    mov  rdi, qword ptr [rbx + 8]
    mov  rsi, qword ptr [rbx + 16]
    call str_is_secret_literal
    test eax, eax
    jz   .ck_str_rx
    mov  rdi, 61
    mov  rsi, rbx
    call emit_diag_tok
.ck_str_rx:
    mov  rdi, qword ptr [rbx + 8]
    mov  rsi, qword ptr [rbx + 16]
    lea  rdx, [p_redos1]
    call str_contains_n
    test rax, rax
    jnz  .em_060
    mov  rdi, qword ptr [rbx + 8]
    mov  rsi, qword ptr [rbx + 16]
    lea  rdx, [p_redos2]
    call str_contains_n
    test rax, rax
    jz   .ck_str_sql
.em_060:
    mov  rdi, 60
    mov  rsi, rbx
    call emit_diag_tok
.ck_str_sql:
    # Check if next OR previous token is '+' (catches `"SELECT " + x` AND `x + " WHERE ..."`)
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_plus]
    call tok_eq
    test eax, eax
    jnz  .ck_sql_pats
    cmp  r12, 0
    je   .p2_next
    lea  rdi, [r12 - 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_plus]
    call tok_eq
    test eax, eax
    jz   .p2_next
.ck_sql_pats:
    .macro CK_SQL_CI pat
        mov rdi, qword ptr [rbx + 8]
        mov rsi, qword ptr [rbx + 16]
        lea rdx, [\pat]
        call str_ci_contains_n
        test eax, eax
        jnz .em_058
    .endm
    CK_SQL_CI p_sql_sel
    CK_SQL_CI p_sql_ins
    CK_SQL_CI p_sql_del
    CK_SQL_CI p_sql_upd
    CK_SQL_CI p_sql_drop
    CK_SQL_CI p_sql_union
    CK_SQL_CI p_sql_where
    CK_SQL_CI p_sql_from
    jmp  .ck_str_sh
.em_058:
    mov  rdi, 58
    mov  rsi, rbx
    call emit_diag_tok
    mov  rdi, 51                   # also emit AX051 SQLi risk for split SQL concat!
    mov  rsi, rbx
    call emit_diag_tok
    mov  rcx, qword ptr [CUR_FN_IDX]
    test rcx, rcx
    js   .p2_next
    imul rcx, rcx, 96
    or   qword ptr [FN_TBL + rcx + 88], 2
    jmp  .p2_next
.ck_str_sh:
    .macro CK_SH_CI pat
        mov rdi, qword ptr [rbx + 8]
        mov rsi, qword ptr [rbx + 16]
        lea rdx, [\pat]
        call str_ci_contains_n
        test eax, eax
        jnz .em_059
    .endm
    CK_SH_CI p_sh_c
    CK_SH_CI p_bash_c
    CK_SH_CI p_sh_bin
    CK_SH_CI p_sh_cmd
    CK_SH_CI p_sh_tar
    CK_SH_CI p_sh_zip
    CK_SH_CI p_sh_rm
    CK_SH_CI p_sh_curl
    CK_SH_CI p_sh_wget
    CK_SH_CI p_sh_ssh
    CK_SH_CI p_sh_sudo
    jmp  .p2_next
.em_059:
    mov  rdi, 59
    mov  rsi, rbx
    call emit_diag_tok
    mov  rdi, 52                   # also emit AX052 CMDi risk for split shell concat!
    mov  rsi, rbx
    call emit_diag_tok
    mov  rcx, qword ptr [CUR_FN_IDX]
    test rcx, rcx
    js   .p2_next
    imul rcx, rcx, 96
    or   qword ptr [FN_TBL + rcx + 88], 4
    jmp  .p2_next

.ck_ident_rules:
    # Numeric checks: AX031 (/ 0, % 0), AX033 (<< 64), AX070 (0o777, 0o666), AX036 (float ==)
    cmp  qword ptr [rbx + 0], 6    # PUNCT
    jne  .ck_num_lit
    mov  rdi, rbx
    lea  rsi, [p_slash]
    call tok_eq
    test eax, eax
    jnz  .ck_div0
    mov  rdi, rbx
    lea  rsi, [p_pct]
    call tok_eq
    test eax, eax
    jz   .ck_shl
.ck_div0:
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_zero]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 31
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_shl:
    mov  rdi, rbx
    lea  rsi, [p_shl]
    call tok_eq
    test eax, eax
    jz   .ck_eq_sec
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_64]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 33
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_eq_sec:
    # AX063: == or != involving Secret variable
    mov  rdi, rbx
    lea  rsi, [p_eqeq]
    call tok_eq
    test eax, eax
    jnz  .do_sec_cmp
    mov  rdi, rbx
    lea  rsi, [p_ne]
    call tok_eq
    test eax, eax
    jz   .ck_assign_imm
.do_sec_cmp:
    cmp  r12, 0
    je   .p2_next
    lea  rdi, [r12 - 1]
    call tok_at
    mov  r8, rax
    cmp  qword ptr [r8 + 0], 1     # ident lhs
    jne  .sec_cmp_rhs
    mov  rdi, r8
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jnz  .sc_l_sym
    lea  rdi, [TMP_TOK_STR]
    call const_sec_find
    test rax, rax
    jz   .sec_cmp_rhs
    mov  rdi, 63
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.sc_l_sym:
    test qword ptr [rax + 32], SYM_SECRET
    jz   .sc_l_param
    mov  rdi, 63
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.sc_l_param:
    test qword ptr [rax + 32], SYM_PARAM
    jz   .sec_cmp_rhs
    mov  rcx, qword ptr [CUR_FN_IDX]
    test rcx, rcx
    js   .sec_cmp_rhs
    imul rcx, rcx, 96
    lea  rdx, [r12 + 1]
    shl  rdx, 16
    mov  r8, qword ptr [FN_TBL + rcx + 88]
    and  r8, 0xffff
    or   r8, rdx
    mov  qword ptr [FN_TBL + rcx + 88], r8
.sec_cmp_rhs:
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r9, rax
    cmp  qword ptr [r9 + 0], 1
    jne  .p2_next
    mov  rdi, r9
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jnz  .sc_r_sym
    lea  rdi, [TMP_TOK_STR]
    call const_sec_find
    test rax, rax
    jz   .p2_next
    jmp  .sc_emit_63
.sc_r_sym:
    test qword ptr [rax + 32], SYM_SECRET
    jnz  .sc_emit_63
    test qword ptr [rax + 32], SYM_PARAM
    jz   .p2_next
    mov  rcx, qword ptr [CUR_FN_IDX]
    test rcx, rcx
    js   .p2_next
    imul rcx, rcx, 96
    lea  rdx, [r12 + 1]
    shl  rdx, 16
    mov  r8, qword ptr [FN_TBL + rcx + 88]
    and  r8, 0xffff
    or   r8, rdx
    mov  qword ptr [FN_TBL + rcx + 88], r8
    jmp  .p2_next
.sc_emit_63:
    mov  rdi, 63
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_assign_imm:
    # AX023 (write to immutable) / AX096 (mutate for-loop var) on `ident = expr`
    mov  rdi, rbx
    lea  rsi, [p_eq]
    call tok_eq
    test eax, eax
    jz   .p2_next
    cmp  r12, 0
    je   .p2_next
    lea  rdi, [r12 - 1]
    call tok_at
    mov  r8, rax
    cmp  qword ptr [r8 + 0], 1
    jne  .p2_next
    # Skip `let x = ...` (handled by .do_let)
    cmp  r12, 2
    jl   .ai_go
    lea  rdi, [r12 - 2]
    call tok_at
    mov  r9, rax
    mov  rdi, r9
    lea  rsi, [kw_let]
    call tok_eq
    test eax, eax
    jnz  .p2_next
    mov  rdi, r9
    lea  rsi, [kw_mut]
    call tok_eq
    test eax, eax
    jnz  .p2_next
    # Also skip `: Type =`
    mov  rdi, r9
    lea  rsi, [p_colon]
    call tok_eq
    test eax, eax
    jnz  .p2_next
    cmp  r12, 4
    jl   .ai_go
    lea  rdi, [r12 - 4]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_colon]
    call tok_eq
    test eax, eax
    jnz  .p2_next
.ai_go:
    mov  rdi, r8
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jz   .p2_next
    test qword ptr [rax + 32], SYM_FOR_VAR
    jz   .ai_chk_mut
    mov  rdi, 96
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.ai_chk_mut:
    test qword ptr [rax + 32], SYM_MUT
    jnz  .p2_next
    mov  rdi, 23
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next

.ck_num_lit:
    cmp  qword ptr [rbx + 0], 3    # TOK_FLOAT
    jne  .ck_int_lit
    # AX036: float == or !=
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [p_eqeq]
    call tok_eq
    test eax, eax
    jnz  .em_036
    mov  rdi, r8
    lea  rsi, [p_ne]
    call tok_eq
    test eax, eax
    jz   .p2_next
.em_036:
    mov  rdi, 36
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.ck_int_lit:
    cmp  qword ptr [rbx + 0], 2    # TOK_INT
    jne  .ck_kw_id
    mov  rdi, rbx
    lea  rsi, [p_o777]
    call tok_eq
    test eax, eax
    jnz  .em_070
    mov  rdi, rbx
    lea  rsi, [p_o666]
    call tok_eq
    test eax, eax
    jz   .p2_next
.em_070:
    mov  rdi, 70
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.ck_kw_id:
    cmp  qword ptr [rbx + 0], 1    # TOK_IDENT
    jne  .p2_next

    # --- let [mut] name [: Type] [= rhs]; (Ownership, Borrow, Shadowing, Taint, Secret, Uninit!) ---
    mov  rdi, rbx
    lea  rsi, [kw_let]
    call tok_eq
    test eax, eax
    jnz  .do_let

    # --- for var in ... (mark loop var immutable) ---
    mov  rdi, rbx
    lea  rsi, [kw_for]
    call tok_eq
    test eax, eax
    jz   .ck_kw_rest
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    mov  rax, qword ptr [r8 + 24]
    mov  edx, eax
    shr  rax, 32
    mov  rcx, rax
    lea  rdi, [TMP_TOK_STR]
    mov  rsi, SYM_INIT | SYM_FOR_VAR | SYM_IS_COPY
    call sym_add
    jmp  .p2_next

.ck_kw_rest:
    # --- return expr; (AX026 dangling ref, split-string return taint, pass-through wrappers) ---
    mov  rdi, rbx
    lea  rsi, [kw_return]
    call tok_eq
    test eax, eax
    jz   .ck_ax018
    cmp  qword ptr [CUR_FN_IDX], 0
    jl   .p2_next
    # Check `return ref x;` or `return mutref x;` -> AX026 dangling local reference
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [kw_ref]
    call tok_eq
    test eax, eax
    jnz  .ret_dangling
    mov  rdi, r8
    lea  rsi, [kw_mutref]
    call tok_eq
    test eax, eax
    jz   .ret_scan_init
.ret_dangling:
    mov  rdi, 26
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.ret_scan_init:
    push r12
    push r14
    push r15
    sub  rsp, 32                   # [rsp+0]=has_plus, [rsp+8]=has_ident, [rsp+16]=frag_bits, [rsp+24]=taint_bits
    mov  qword ptr [rsp + 0], 0
    mov  qword ptr [rsp + 8], 0
    mov  qword ptr [rsp + 16], 0
    mov  qword ptr [rsp + 24], 0
    lea  r14, [r12 + 1]
    xor  r15, r15                  # tok count in return expr
.rs_l:
    cmp  r14, r13
    jge  .rs_done
    mov  rdi, r14
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .rs_done
    mov  rdi, r8
    lea  rsi, [p_rbrace]
    call tok_eq
    test eax, eax
    jnz  .rs_done
    inc  r15
    mov  rdi, r8
    lea  rsi, [p_plus]
    call tok_eq
    test eax, eax
    jz   .rs_chk_str
    mov  qword ptr [rsp + 0], 1
    jmp  .rs_n
.rs_chk_str:
    cmp  qword ptr [r8 + 0], 4     # TOK_STR
    jne  .rs_chk_id
    mov  rdi, qword ptr [r8 + 8]
    mov  rsi, qword ptr [r8 + 16]
    call classify_str_frag
    or   qword ptr [rsp + 16], rax
    jmp  .rs_n
.rs_chk_id:
    cmp  qword ptr [r8 + 0], 1     # TOK_IDENT
    jne  .rs_n
    mov  qword ptr [rsp + 8], 1
    mov  rdi, r8
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jz   .rs_chk_cf
    mov  rdx, qword ptr [rax + 32]
    mov  rcx, rdx
    and  rcx, SYM_FRAG_ALL
    or   qword ptr [rsp + 16], rcx
    and  rdx, TAINT_ALL
    or   qword ptr [rsp + 24], rdx
    jmp  .rs_n
.rs_chk_cf:
    lea  rdi, [TMP_TOK_STR2]
    call const_frag_find
    or   qword ptr [rsp + 16], rax
    # Check if returning a call to a function with FN_RET_* flags
    lea  rdi, [TMP_TOK_STR2]
    call fn_find
    test rax, rax
    js   .rs_n
    imul rcx, rax, 96
    mov  rdx, qword ptr [FN_TBL + rcx + 88]
    test rdx, FN_RET_SQL;   jz .rsc1; or qword ptr [rsp + 24], (SYM_TAINTED | TAINT_SQL)
.rsc1:
    test rdx, FN_RET_SHELL; jz .rsc2; or qword ptr [rsp + 24], (SYM_TAINTED | TAINT_SHELL)
.rsc2:
    test rdx, FN_RET_PATH;  jz .rsc3; or qword ptr [rsp + 24], (SYM_TAINTED | TAINT_PATH)
.rsc3:
    test rdx, FN_RET_XSS;   jz .rs_n; or qword ptr [rsp + 24], (SYM_TAINTED | TAINT_XSS)
.rs_n:
    inc  r14
    jmp  .rs_l
.rs_done:
    mov  rcx, qword ptr [CUR_FN_IDX]
    imul rcx, rcx, 96
    # Propagate any TAINT_* bits returned into FN_TBL[cur]+88
    mov  rdx, qword ptr [rsp + 24]
    test rdx, TAINT_SQL;   jz .rpr1; or qword ptr [FN_TBL + rcx + 88], FN_RET_SQL
.rpr1:
    test rdx, TAINT_SHELL; jz .rpr2; or qword ptr [FN_TBL + rcx + 88], FN_RET_SHELL
.rpr2:
    test rdx, TAINT_PATH;  jz .rpr3; or qword ptr [FN_TBL + rcx + 88], FN_RET_PATH
.rpr3:
    test rdx, TAINT_XSS;   jz .rpr4; or qword ptr [FN_TBL + rcx + 88], FN_RET_XSS
.rpr4:
    # Single-ident return `return raw;` marks helper as pass-through!
    cmp  r15, 1
    jne  .rs_chk_concat
    cmp  qword ptr [rsp + 8], 1
    jne  .rs_exit
    or   qword ptr [FN_TBL + rcx + 88], FN_RET_PASSTHROUGH
    jmp  .rs_exit
.rs_chk_concat:
    cmp  qword ptr [rsp + 0], 1    # has_plus
    jne  .rs_exit
    cmp  qword ptr [rsp + 8], 1    # has_ident
    jne  .rs_exit
    mov  rdi, qword ptr [rsp + 16] # frag_bits
    test rdi, rdi
    jz   .rs_exit
    mov  rsi, rbx
    call emit_frag_taint
.rs_exit:
    add  rsp, 32
    pop  r15
    pop  r14
    pop  r12
    jmp  .p2_next

.ck_ax018:
    # AX018: null / nil / undefined
    mov  rdi, rbx
    lea  rsi, [kw_null]
    call tok_eq
    test eax, eax
    jnz  .em_018
    mov  rdi, rbx
    lea  rsi, [kw_nil]
    call tok_eq
    test eax, eax
    jnz  .em_018
    mov  rdi, rbx
    lea  rsi, [kw_undef]
    call tok_eq
    test eax, eax
    jz   .ck_unwrap
.em_018:
    mov  rdi, 18
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.ck_unwrap:
    mov  rdi, rbx
    lea  rsi, [kw_unwrap]
    call tok_eq
    test eax, eax
    jz   .ck_unsafe
    mov  rdi, 19
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.ck_unsafe:
    mov  rdi, rbx
    lea  rsi, [kw_unsafe]
    call tok_eq
    test eax, eax
    jz   .ck_tls
    cmp  qword ptr [IN_MOD_UNSAFE], 1
    je   .p2_next
    mov  rdi, 27
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.ck_tls:
    mov  rdi, rbx
    lea  rsi, [kw_tls_ver]
    call tok_eq
    test eax, eax
    jz   .ck_pre_post
    lea  rdi, [r12 + 2]
    call tok_at
    mov  rdi, rax
    lea  rsi, [kw_false]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 67
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.ck_pre_post:
    mov  rdi, rbx
    lea  rsi, [kw_pre]
    call tok_eq
    test eax, eax
    jz   .ck_post_kw
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [kw_false]
    call tok_eq
    test eax, eax
    jz   .pp_t
    mov  rdi, 81
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.pp_t:
    mov  rdi, r8
    lea  rsi, [kw_true]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 83
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.ck_post_kw:
    mov  rdi, rbx
    lea  rsi, [kw_post]
    call tok_eq
    test eax, eax
    jz   .ck_assert_kw
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [kw_false]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 82
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.ck_assert_kw:
    mov  rdi, rbx
    lea  rsi, [kw_assert]
    call tok_eq
    test eax, eax
    jz   .ck_while_kw
    lea  rdi, [r12 + 1]
    call tok_at
    mov  r8, rax
    mov  rdi, r8
    lea  rsi, [kw_false]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 89
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next
.ck_while_kw:
    mov  rdi, rbx
    lea  rsi, [kw_while]
    call tok_eq
    test eax, eax
    jz   .ck_hm
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [kw_true]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 95
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_hm:
    mov  rdi, rbx
    lea  rsi, [kw_hashmap]
    call tok_eq
    test eax, eax
    jz   .ck_err_sw
    mov  rdi, 103
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_err_sw:
    # AX100: Err(_) => {}
    mov  rdi, rbx
    lea  rsi, [kw_err_kw]
    call tok_eq
    test eax, eax
    jz   .ck_calls
    lea  rdi, [r12 + 4]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_fatarrow]
    call tok_eq
    test eax, eax
    jz   .ck_calls
    lea  rdi, [r12 + 5]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_lbrace]
    call tok_eq
    test eax, eax
    jz   .ck_calls
    lea  rdi, [r12 + 6]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_rbrace]
    call tok_eq
    test eax, eax
    jz   .ck_calls
    mov  rdi, 100
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

# --- Function & Sink Calls, Capabilities, Effects, Taint, Secrets, Call Graph ---
.ck_calls:
    # AX057: eval / exec_code
    mov  rdi, rbx
    lea  rsi, [kw_eval]
    call tok_eq
    test eax, eax
    jnz  .em_057
    mov  rdi, rbx
    lea  rsi, [kw_exec_code]
    call tok_eq
    test eax, eax
    jz   .ck_sleep
.em_057:
    mov  rdi, 57
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_sleep:
    mov  rdi, rbx
    lea  rsi, [kw_sleep]
    call tok_eq
    test eax, eax
    jz   .ck_weak_crypto
    lea  rdi, [r12 + 2]
    call tok_at
    cmp  qword ptr [rax + 0], 2    # TOK_INT
    jne  .p2_next
    mov  rdi, 109
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_weak_crypto:
    mov  rdi, rbx
    lea  rsi, [kw_md5]
    call tok_eq
    test eax, eax
    jnz  .em_064
    mov  rdi, rbx
    lea  rsi, [kw_sha1]
    call tok_eq
    test eax, eax
    jnz  .em_064
    mov  rdi, rbx
    lea  rsi, [kw_crc32]
    call tok_eq
    test eax, eax
    jz   .ck_cipher
.em_064:
    mov  rdi, 64
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.ck_cipher:
    mov  rdi, rbx
    lea  rsi, [kw_rc4]
    call tok_eq
    test eax, eax
    jnz  .em_065
    mov  rdi, rbx
    lea  rsi, [kw_des]
    call tok_eq
    test eax, eax
    jnz  .em_065
    mov  rdi, rbx
    lea  rsi, [kw_aes_ecb]
    call tok_eq
    test eax, eax
    jz   .ck_print_call
.em_065:
    mov  rdi, 65
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

.ck_print_call:
    # print(...) / println(...)
    mov  rdi, rbx
    lea  rsi, [kw_print]
    call tok_eq
    test eax, eax
    jnz  .do_print_eff
    mov  rdi, rbx
    lea  rsi, [kw_println]
    call tok_eq
    test eax, eax
    jz   .ck_ns_call
.do_print_eff:
    mov  rdi, EFF_IO_WRITE
    xor  rsi, rsi
    xor  rdx, rdx
    mov  rcx, rbx
    call record_eff_cap
    # Check AX062: printing a Secret variable!
    lea  rdi, [r12 + 2]
    call tok_at
    mov  r8, rax
    cmp  qword ptr [r8 + 0], 1
    jne  .p2_next
    mov  rdi, r8
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jz   .p2_next
    test qword ptr [rax + 32], SYM_SECRET
    jz   .p2_next
    mov  rdi, 62
    mov  rsi, r8
    call emit_diag_tok
    jmp  .p2_next

.ck_ns_call:
    # Namespaced call: mod . method ( arg ... )
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_dot]
    call tok_eq
    test eax, eax
    jz   .ck_user_call
    lea  rdi, [r12 + 2]
    call tok_at
    mov  r15, rax                  # method tok
    lea  rdi, [r12 + 4]
    call tok_at
    mov  r9, rax                   # first arg tok (if '(' is at +3)
    # Check fs.read / fs.open / fs.write
    mov  rdi, rbx
    lea  rsi, [kw_fs]
    call tok_eq
    test eax, eax
    jz   .ns_net
    mov  rdi, r15
    lea  rsi, [kw_read]
    call tok_eq
    test eax, eax
    jnz  .ns_fsr
    mov  rdi, r15
    lea  rsi, [kw_open]
    call tok_eq
    test eax, eax
    jz   .ns_fsw
.ns_fsr:
    mov  rdi, EFF_IO_READ
    mov  rsi, CAP_FSR
    mov  rdx, 41
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r9
    mov  rsi, 53                   # AX053 path traversal
    call check_arg_taint
    jmp  .p2_next
.ns_fsw:
    mov  rdi, r15
    lea  rsi, [kw_write]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, EFF_IO_WRITE
    mov  rsi, CAP_FSW
    mov  rdx, 42
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r9
    mov  rsi, 53
    call check_arg_taint
    jmp  .p2_next
.ns_net:
    mov  rdi, rbx
    lea  rsi, [kw_net]
    call tok_eq
    test eax, eax
    jnz  .ns_is_net
    mov  rdi, rbx
    lea  rsi, [kw_http]
    call tok_eq
    test eax, eax
    jz   .ns_proc
    mov  rdi, r15
    lea  rsi, [kw_html]
    call tok_eq
    test eax, eax
    jz   .ns_is_net
    mov  rdi, EFF_IO_WRITE
    xor  rsi, rsi
    xor  rdx, rdx
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r9
    mov  rsi, 54                   # AX054 XSS
    call check_arg_taint
    jmp  .p2_next
.ns_is_net:
    mov  rdi, EFF_NET
    mov  rsi, CAP_NET
    mov  rdx, 43
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r9
    mov  rsi, 55                   # AX055 SSRF
    call check_arg_taint
    jmp  .p2_next
.ns_proc:
    mov  rdi, rbx
    lea  rsi, [kw_proc]
    call tok_eq
    test eax, eax
    jz   .ns_sql
    mov  rdi, EFF_PROC
    mov  rsi, CAP_PROC
    mov  rdx, 44
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r9
    mov  rsi, 52                   # AX052 CMDi
    call check_arg_taint
    jmp  .p2_next
.ns_sql:
    mov  rdi, rbx
    lea  rsi, [kw_sql]
    call tok_eq
    test eax, eax
    jz   .ns_env
    mov  rdi, EFF_IO_READ
    xor  rsi, rsi
    xor  rdx, rdx
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r9
    mov  rsi, 51                   # AX051 SQLi
    call check_arg_taint
    jmp  .p2_next
.ns_env:
    mov  rdi, rbx
    lea  rsi, [kw_env]
    call tok_eq
    test eax, eax
    jz   .ns_clk
    mov  rdi, EFF_ENV
    mov  rsi, CAP_ENV
    mov  rdx, 45
    mov  rcx, rbx
    call record_eff_cap
    jmp  .p2_next
.ns_clk:
    mov  rdi, rbx
    lea  rsi, [kw_clock]
    call tok_eq
    test eax, eax
    jz   .ns_rand
    mov  rdi, EFF_CLOCK
    mov  rsi, CAP_CLK
    mov  rdx, 46
    mov  rcx, rbx
    call record_eff_cap
    jmp  .p2_next
.ns_rand:
    mov  rdi, rbx
    lea  rsi, [kw_rand]
    call tok_eq
    test eax, eax
    jz   .ns_log
    mov  rdi, EFF_RAND
    mov  rsi, CAP_RAND
    mov  rdx, 47
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r15
    lea  rsi, [kw_fast]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, 66
    mov  rsi, r15
    call emit_diag_tok
    jmp  .p2_next
.ns_log:
    mov  rdi, rbx
    lea  rsi, [kw_log]
    call tok_eq
    test eax, eax
    jz   .p2_next
    mov  rdi, EFF_IO_WRITE
    xor  rsi, rsi
    xor  rdx, rdx
    mov  rcx, rbx
    call record_eff_cap
    mov  rdi, r9
    mov  rsi, 56                   # AX056 log injection
    call check_arg_taint
    # Also AX062 secret leak via log
    cmp  qword ptr [r9 + 0], 1
    jne  .p2_next
    mov  rdi, r9
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jz   .p2_next
    test qword ptr [rax + 32], SYM_SECRET
    jz   .p2_next
    mov  rdi, 62
    mov  rsi, r9
    call emit_diag_tok
    jmp  .p2_next

.ck_user_call:
    # Standalone clock_ns()
    mov  rdi, rbx
    lea  rsi, [kw_clock_ns]
    call tok_eq
    test eax, eax
    jz   .ck_cg_edge
    mov  rdi, EFF_CLOCK
    mov  rsi, CAP_CLK
    mov  rdx, 46
    mov  rcx, rbx
    call record_eff_cap
    jmp  .p2_next
.ck_cg_edge:
    # Record call-graph edge if `ident (` matches a known user function!
    lea  rdi, [r12 + 1]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_lparen]
    call tok_eq
    test eax, eax
    jz   .ck_sym_use
    mov  rdi, rbx
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call fn_find
    test rax, rax
    js   .p2_next
    mov  rdi, qword ptr [CUR_FN_IDX]
    mov  rsi, rax
    push rax
    call add_call_edge
    pop  r15                       # callee fn_idx
    # Check cross-fn borrows (AX029 aliased mutref args, AX021 moved arg) + secret arg propagation
    lea  r10, [r12 + 2]
    xor  r14, r14                  # first mutref sym ptr (0 if none yet)
.cs_arg_l:
    cmp  r10, r13
    jge  .p2_next
    mov  rdi, r10
    call tok_at
    mov  r11, rax
    mov  rdi, r11
    lea  rsi, [p_rparen]
    call tok_eq
    test eax, eax
    jnz  .p2_next
    mov  rdi, r11
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .p2_next
    cmp  qword ptr [r11 + 0], 1
    jne  .cs_arg_n
    # Check `mutref x` for AX029 aliased mutable arguments
    mov  rdi, r11
    lea  rsi, [kw_mutref]
    call tok_eq
    test eax, eax
    jz   .cs_chk_id
    lea  rdi, [r10 + 1]
    call tok_at
    mov  r11, rax
    cmp  qword ptr [r11 + 0], 1
    jne  .cs_arg_n
    mov  rdi, r11; lea rsi, [TMP_TOK_STR2]; call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]; call sym_find
    test rax, rax
    jz   .cs_arg_n
    test r14, r14
    jz   .cs_save_mr
    cmp  r14, rax
    jne  .cs_arg_n
    push r10; push r14; push r15
    mov  rdi, 29; mov rsi, r11; call emit_diag_tok
    pop  r15; pop r14; pop r10
    jmp  .cs_arg_n
.cs_save_mr:
    mov  r14, rax
    jmp  .cs_arg_n
.cs_chk_id:
    mov  rdi, r11
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jnz  .cs_arg_sym
    lea  rdi, [TMP_TOK_STR2]
    call const_sec_find
    test rax, rax
    jz   .cs_arg_n
    imul rcx, r15, 96
    or   qword ptr [FN_TBL + rcx + 88], 1
    jmp  .cs_arg_n
.cs_arg_sym:
    # Check AX021 if moved value passed across function boundary
    test qword ptr [rax + 32], SYM_MOVED
    jz   .cs_arg_sec
    push rax; push r10; push r14; push r15
    mov  rdi, 21; mov rsi, r11; call emit_diag_tok
    pop  r15; pop r14; pop r10; pop rax
.cs_arg_sec:
    test qword ptr [rax + 32], SYM_SECRET
    jz   .cs_arg_n
    imul rcx, r15, 96
    or   qword ptr [FN_TBL + rcx + 88], 1
.cs_arg_n:
    inc  r10
    jmp  .cs_arg_l
    jmp  .p2_next

.ck_sym_use:
    # Check AX030 (uninitialized read) & AX021 (use after move)
    cmp  qword ptr [CUR_FN_IDX], 0
    jl   .p2_next
    mov  rdi, rbx
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jz   .p2_next
    mov  r8, rax
    test qword ptr [r8 + 32], SYM_INIT
    jnz  .su_moved
    mov  rdi, 30
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next
.su_moved:
    test qword ptr [r8 + 32], SYM_MOVED
    jz   .p2_next
    cmp  r12, qword ptr [LAST_MOVED_TOK]
    je   .p2_next
    mov  rdi, 21
    mov  rsi, rbx
    call emit_diag_tok
    jmp  .p2_next

# --- Handle `let [mut] name [: Type] [= expr]` ---
.do_let:
    lea  r15, [r12 + 1]
    xor  r8, r8                    # sym flags
    mov  rdi, r15
    call tok_at
    mov  r9, rax
    mov  rdi, r9
    lea  rsi, [kw_mut]
    call tok_eq
    test eax, eax
    jz   .dl_name
    or   r8, SYM_MUT
    inc  r15
    mov  rdi, r15
    call tok_at
    mov  r9, rax
.dl_name:
    push r8
    push r9                        # name tok
    mov  rdi, r9
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    # AX116: shadowing check
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jz   .dl_no_sh
    mov  rdi, 116
    mov  rsi, qword ptr [rsp]
    call emit_diag_tok
.dl_no_sh:
    # Sensitive variable-name heuristic (secret/password/token/api_key/salt/jwt/hmac/...)
    mov  r9, qword ptr [rsp]
    mov  rdi, qword ptr [r9 + 8]
    mov  rsi, qword ptr [r9 + 16]
    call name_is_sensitive
    test eax, eax
    jz   .dl_scan_decl
    or   qword ptr [rsp + 8], SYM_SECRET
.dl_scan_decl:
    # Advance past optional `: Type` and find `=` or `;`
    inc  r15
    xor  r10, r10                  # saw_eq
.dl_scan:
    cmp  r15, r13
    jge  .dl_commit
    mov  rdi, r15
    call tok_at
    mov  r9, rax
    mov  rdi, r9
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .dl_commit
    mov  rdi, r9
    lea  rsi, [p_eq]
    call tok_eq
    test eax, eax
    jnz  .dl_got_eq
    # Check type annotations before '='
    mov  rdi, r9
    lea  rsi, [kw_tainted]
    call tok_eq
    test eax, eax
    jz   .dl_t_sec
    or   qword ptr [rsp + 8], TAINT_ALL
    jmp  .dl_sn
.dl_t_sec:
    mov  rdi, r9
    lea  rsi, [kw_secret]
    call tok_eq
    test eax, eax
    jz   .dl_t_cp
    or   qword ptr [rsp + 8], SYM_SECRET
    jmp  .dl_sn
.dl_t_cp:
    mov  rdi, r9
    lea  rsi, [kw_i64]
    call tok_eq
    test eax, eax
    jnz  .dl_set_cp
    mov  rdi, r9
    lea  rsi, [kw_bool]
    call tok_eq
    test eax, eax
    jnz  .dl_set_cp
    mov  rdi, r9
    lea  rsi, [kw_f64]
    call tok_eq
    test eax, eax
    jz   .dl_sn
.dl_set_cp:
    or   qword ptr [rsp + 8], SYM_IS_COPY
.dl_sn:
    inc  r15
    jmp  .dl_scan

.dl_got_eq:
    or   qword ptr [rsp + 8], SYM_INIT
    lea  rdi, [r15 + 1]
    call tok_at
    mov  r9, rax                   # rhs first tok
    # If sensitive var name initialized to string literal -> AX061!
    cmp  qword ptr [r9 + 0], 4     # TOK_STR
    jne  .dl_rhs_id
    # Tag SQL/shell/XSS/path fragment strings on let variable!
    push r9
    mov  rdi, qword ptr [r9 + 8]
    mov  rsi, qword ptr [r9 + 16]
    call classify_str_frag
    pop  r9
    or   qword ptr [rsp + 8], rax
    test qword ptr [rsp + 8], SYM_SECRET
    jz   .dl_scan_concat
    cmp  qword ptr [r9 + 16], 4    # len >= 4
    jl   .dl_scan_concat
    mov  rdi, 61
    mov  rsi, r9
    call emit_diag_tok
    jmp  .dl_scan_concat

.dl_rhs_id:
    # Check borrows: `ref x` / `mutref x`
    mov  rdi, r9
    lea  rsi, [kw_ref]
    call tok_eq
    test eax, eax
    jnz  .dl_imm_bor
    mov  rdi, r9
    lea  rsi, [kw_mutref]
    call tok_eq
    test eax, eax
    jnz  .dl_mut_bor
    # Check verified sanitizers (clear ONLY their specific taint bit!)
    mov  rdi, r9
    lea  rsi, [kw_san_sql]
    call tok_eq
    test eax, eax
    jnz  .dl_san_sql
    mov  rdi, r9
    lea  rsi, [kw_san_cmd]
    call tok_eq
    test eax, eax
    jnz  .dl_san_cmd
    mov  rdi, r9
    lea  rsi, [kw_san_path]
    call tok_eq
    test eax, eax
    jnz  .dl_san_path
    mov  rdi, r9
    lea  rsi, [kw_esc_html]
    call tok_eq
    test eax, eax
    jnz  .dl_san_xss
    mov  rdi, r9
    lea  rsi, [kw_san_url]
    call tok_eq
    test eax, eax
    jnz  .dl_clear_taint
    mov  rdi, r9
    lea  rsi, [kw_san_log]
    call tok_eq
    test eax, eax
    jnz  .dl_clear_taint
    # Check alias propagation: `let b = a;` (propagates TAINT_BITS, SECRET, and MOVE for non-copy!)
    cmp  qword ptr [r9 + 0], 1
    jne  .dl_scan_concat
    mov  rdi, r9
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jnz  .dl_rhs_sym_hit
    # Not a local var: check if it's a call `helper(arg)` or `env.get(...)` / `net.get(...)`
    mov  rdi, r9
    lea  rsi, [kw_env]
    call tok_eq
    test eax, eax
    jnz  .dl_mark_src_taint
    mov  rdi, r9
    lea  rsi, [kw_net]
    call tok_eq
    test eax, eax
    jnz  .dl_mark_src_taint
    # Check `ident(arg0, ...)` — propagate callee FN_RET_* flags + arg taint/secret!
    lea  rdi, [r15 + 2]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_lparen]
    call tok_eq
    test eax, eax
    jz   .dl_scan_concat
    # Propagate callee's FN_RET_SQL/SHELL/PATH/XSS flags (already in TMP_TOK_STR2)
    lea  rdi, [TMP_TOK_STR2]
    call fn_find
    test rax, rax
    js   .dl_arg_scan
    imul rcx, rax, 96
    mov  rdx, qword ptr [FN_TBL + rcx + 88]
    test rdx, FN_RET_SQL;   jz .df1; or qword ptr [rsp + 8], (SYM_TAINTED | TAINT_SQL)
.df1:
    test rdx, FN_RET_SHELL; jz .df2; or qword ptr [rsp + 8], (SYM_TAINTED | TAINT_SHELL)
.df2:
    test rdx, FN_RET_PATH;  jz .df3; or qword ptr [rsp + 8], (SYM_TAINTED | TAINT_PATH)
.df3:
    test rdx, FN_RET_XSS;   jz .dl_arg_scan; or qword ptr [rsp + 8], (SYM_TAINTED | TAINT_XSS)
.dl_arg_scan:
    lea  r10, [r15 + 3]            # first arg token index
.dl_arg_l:
    cmp  r10, r13
    jge  .dl_commit
    mov  rdi, r10
    call tok_at
    mov  r11, rax
    mov  rdi, r11
    lea  rsi, [p_rparen]
    call tok_eq
    test eax, eax
    jnz  .dl_commit
    mov  rdi, r11
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .dl_commit
    cmp  qword ptr [r11 + 0], 1    # TOK_IDENT
    jne  .dl_arg_n
    mov  rdi, r11
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jz   .dl_arg_cf
    mov  rdx, qword ptr [rax + 32]
    and  rdx, (TAINT_ALL | SYM_SECRET | SYM_FRAG_ALL)
    or   qword ptr [rsp + 8], rdx
    jmp  .dl_arg_n
.dl_arg_cf:
    lea  rdi, [TMP_TOK_STR2]
    call const_sec_find
    test rax, rax
    jz   .dl_arg_n
    or   qword ptr [rsp + 8], SYM_SECRET
.dl_arg_n:
    inc  r10
    jmp  .dl_arg_l
.dl_mark_src_taint:
    or   qword ptr [rsp + 8], TAINT_ALL
    jmp  .dl_commit
.dl_rhs_sym_hit:
    mov  r10, rax                  # rhs sym
    mov  r11, qword ptr [r10 + 32]
    mov  rdx, r11
    and  rdx, (TAINT_ALL | SYM_SECRET | SYM_FRAG_ALL)
    or   qword ptr [rsp + 8], rdx
    # Check if next tok after rhs ident is `;` (pure move of non-copy value!)
    lea  rdi, [r15 + 2]
    call tok_at
    mov  rdi, rax
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jz   .dl_scan_concat
    test r11, SYM_IS_COPY
    jnz  .dl_commit
    test r11, SYM_MOVED
    jz   .dl_mark_moved
    # Already moved -> AX022 double move!
    lea  rax, [r15 + 1]
    mov  qword ptr [LAST_MOVED_TOK], rax
    mov  rdi, 22
    mov  rsi, r9
    call emit_diag_tok
    jmp  .dl_commit
.dl_mark_moved:
    or   qword ptr [r10 + 32], SYM_MOVED
    inc  qword ptr [r10 + 56]
    lea  rax, [r15 + 1]
    mov  qword ptr [LAST_MOVED_TOK], rax
    jmp  .dl_commit

# Scan RHS expression (e.g. `head + tail + clean` or `"SELECT " + user_input`) up to `;`!
.dl_scan_concat:
    sub  rsp, 24                   # [rsp+0]=has_plus, [rsp+8]=has_ident, [rsp+16]=frag_bits
    mov  qword ptr [rsp + 0], 0
    mov  qword ptr [rsp + 8], 0
    mov  qword ptr [rsp + 16], 0
    lea  r10, [r15 + 1]
.dl_cc_l:
    cmp  r10, r13
    jge  .dl_cc_done
    mov  rdi, r10
    call tok_at
    mov  r11, rax
    mov  rdi, r11
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .dl_cc_done
    mov  rdi, r11
    lea  rsi, [p_plus]
    call tok_eq
    test eax, eax
    jz   .dl_cc_str
    mov  qword ptr [rsp + 0], 1
    jmp  .dl_cc_n
.dl_cc_str:
    cmp  qword ptr [r11 + 0], 4    # TOK_STR
    jne  .dl_cc_id
    mov  rdi, qword ptr [r11 + 8]
    mov  rsi, qword ptr [r11 + 16]
    call classify_str_frag
    or   qword ptr [rsp + 16], rax
    jmp  .dl_cc_n
.dl_cc_id:
    cmp  qword ptr [r11 + 0], 1
    jne  .dl_cc_n
    mov  qword ptr [rsp + 8], 1
    mov  rdi, r11
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jz   .dl_cc_cf
    mov  rdx, qword ptr [rax + 32]
    mov  rcx, rdx
    and  rcx, SYM_FRAG_ALL
    or   qword ptr [rsp + 16], rcx
    and  rdx, (TAINT_ALL | SYM_SECRET)
    or   qword ptr [rsp + 32], rdx   # +24 for sub rsp, 24 -> outer [rsp+8]
    jmp  .dl_cc_n
.dl_cc_cf:
    lea  rdi, [TMP_TOK_STR2]
    call const_frag_find
    or   qword ptr [rsp + 16], rax
    lea  rdi, [TMP_TOK_STR2]
    call const_sec_find
    test rax, rax
    jz   .dl_cc_n
    or   qword ptr [rsp + 32], SYM_SECRET
.dl_cc_n:
    inc  r10
    jmp  .dl_cc_l
.dl_cc_done:
    cmp  qword ptr [rsp + 0], 1    # has_plus
    jne  .dl_cc_exit
    cmp  qword ptr [rsp + 8], 1    # has_ident
    jne  .dl_cc_exit
    mov  rdi, qword ptr [rsp + 16] # frag_bits
    test rdi, rdi
    jz   .dl_cc_exit
    mov  rsi, qword ptr [rsp + 24] # saved name tok ptr (outer [rsp+0])
    call emit_frag_taint
    or   qword ptr [rsp + 32], rax
.dl_cc_exit:
    add  rsp, 24
    jmp  .dl_commit

# Verified per-sink sanitizer clearing:
# Gather input taint bits from arg(s) first, then clear ONLY the verified bit!
.dl_san_sql:
    mov  r11, ~TAINT_SQL
    jmp  .dl_san_apply
.dl_san_cmd:
    mov  r11, ~TAINT_SHELL
    jmp  .dl_san_apply
.dl_san_path:
    mov  r11, ~TAINT_PATH
    jmp  .dl_san_apply
.dl_san_xss:
    mov  r11, ~TAINT_XSS
    jmp  .dl_san_apply
.dl_san_apply:
    push r11
    lea  r10, [r15 + 3]
.dsa_l:
    cmp  r10, r13
    jge  .dsa_done
    mov  rdi, r10
    call tok_at
    mov  rbx, rax
    mov  rdi, rbx
    lea  rsi, [p_rparen]
    call tok_eq
    test eax, eax
    jnz  .dsa_done
    mov  rdi, rbx
    lea  rsi, [p_semi]
    call tok_eq
    test eax, eax
    jnz  .dsa_done
    cmp  qword ptr [rbx + 0], 1
    jne  .dsa_n
    mov  rdi, rbx
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jz   .dsa_n
    mov  rdx, qword ptr [rax + 32]
    and  rdx, (TAINT_ALL | SYM_SECRET)
    or   qword ptr [rsp + 16], rdx # +8 for push r11
.dsa_n:
    inc  r10
    jmp  .dsa_l
.dsa_done:
    pop  r11
    and  qword ptr [rsp + 8], r11
    # Clear SYM_TAINTED if no specific taint bits remain
    test qword ptr [rsp + 8], TAINT_BITS
    jnz  .dl_commit
    and  qword ptr [rsp + 8], ~SYM_TAINTED
    jmp  .dl_commit

.dl_clear_taint:
    and  qword ptr [rsp + 8], ~TAINT_ALL
    jmp  .dl_commit

.dl_imm_bor:
    lea  rdi, [r15 + 2]
    call tok_at
    mov  r10, rax
    mov  rdi, r10
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jz   .dl_commit
    test qword ptr [rax + 32], SYM_MUT_BOR
    jz   .dl_set_imm
    push rax
    mov  rdi, 24
    mov  rsi, r9
    call emit_diag_tok
    pop  rax
.dl_set_imm:
    or   qword ptr [rax + 32], SYM_IMM_BOR
    jmp  .dl_commit

.dl_mut_bor:
    lea  rdi, [r15 + 2]
    call tok_at
    mov  r10, rax
    mov  rdi, r10
    lea  rsi, [TMP_TOK_STR2]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR2]
    call sym_find
    test rax, rax
    jz   .dl_commit
    test qword ptr [rax + 32], SYM_IMM_BOR
    jz   .dl_mb2
    push rax
    mov  rdi, 24
    mov  rsi, r9
    call emit_diag_tok
    pop  rax
.dl_mb2:
    test qword ptr [rax + 32], SYM_MUT_BOR
    jz   .dl_set_mut
    push rax
    mov  rdi, 25
    mov  rsi, r9
    call emit_diag_tok
    pop  rax
.dl_set_mut:
    or   qword ptr [rax + 32], SYM_MUT_BOR

.dl_commit:
    pop  r9                        # name tok
    pop  r8                        # flags
    mov  rax, qword ptr [r9 + 24]
    mov  edx, eax
    shr  rax, 32
    mov  rcx, rax
    lea  rdi, [TMP_TOK_STR]
    mov  rsi, r8
    call sym_add
    jmp  .p2_next

.p2_next:
    inc  r12
    jmp  .p2_loop
.p2_end:

    # ------------------------------------------------------------------
    # Step 4: Fixed-point Call-Graph Effect Propagation (8 rounds!)
    # ------------------------------------------------------------------
    mov  r15, 8
.prop_round:
    xor  rbx, rbx
.prop_edge:
    cmp  rbx, qword ptr [EDGE_COUNT]
    jge  .prop_next
    mov  rax, rbx
    shl  rax, 4
    mov  rdi, qword ptr [CALL_EDGES + rax + 0]   # caller
    mov  rsi, qword ptr [CALL_EDGES + rax + 8]   # callee
    imul rcx, rdi, 96
    imul rdx, rsi, 96
    mov  r8, qword ptr [FN_TBL + rdx + 56]       # callee actual_effs
    or   qword ptr [FN_TBL + rcx + 56], r8       # propagate to caller!
    inc  rbx
    jmp  .prop_edge
.prop_next:
    dec  r15
    jnz  .prop_round

    # ------------------------------------------------------------------
    # Step 5: Enforce Declared vs. Actual Effect Boundaries (AX071-AX075)
    # ------------------------------------------------------------------
    xor  rbx, rbx
.ef_loop:
    cmp  rbx, qword ptr [FN_COUNT]
    jge  .ef_done
    imul rax, rbx, 96
    lea  r12, [FN_TBL + rax]
    mov  r8, qword ptr [r12 + 48]   # decl_effs
    mov  r9, qword ptr [r12 + 56]   # actual_effs
    mov  r10, qword ptr [r12 + 72]  # flags
    mov  r14, qword ptr [r12 + 32]  # line
    mov  r15, qword ptr [r12 + 40]  # col

    # AX071: missing eff [...] annotation on ANY function!
    test r10, FN_HAS_EFF
    jnz  .ef_chk_conflict
    mov  rdi, 71
    mov  rsi, r14
    mov  rdx, r15
    call emit_diag_lc
    # Even if missing eff [...], report undeclared actual IO effects as AX073!
    test r9, EFF_IMPURE_MASK
    jz   .ef_next
    mov  rdi, 73
    mov  rsi, r14
    mov  rdx, r15
    call emit_diag_lc
    jmp  .ef_next

.ef_chk_conflict:
    # AX075: pure combined with impure in eff [...]
    test r8, EFF_PURE
    jz   .ef_chk_undecl
    test r8, EFF_IMPURE_MASK
    jz   .ef_chk_pure_call
    mov  rdi, 75
    mov  rsi, r14
    mov  rdx, r15
    call emit_diag_lc
.ef_chk_pure_call:
    # AX072: eff [pure] function performs side effects (direct OR transitive via call graph!)
    test r9, EFF_IMPURE_MASK
    jz   .ef_next
    mov  rdi, 72
    mov  rsi, r14
    mov  rdx, r15
    call emit_diag_lc
    jmp  .ef_next

.ef_chk_undecl:
    # AX073: actual_effs contains an effect omitted from decl_effs!
    mov  rax, r9
    and  rax, EFF_IMPURE_MASK
    not  r8
    test rax, r8
    jz   .ef_next
    mov  rdi, 73
    mov  rsi, r14
    mov  rdx, r15
    call emit_diag_lc

.ef_next:
    inc  rbx
    jmp  .ef_loop
.ef_done:
    # Step 6: Cross-function timing-unsafe equality detection (AX063)
    xor  rbx, rbx
.xsec_l:
    cmp  rbx, qword ptr [FN_COUNT]
    jge  .xsec_done
    imul rax, rbx, 96
    mov  rcx, qword ptr [FN_TBL + rax + 88]
    test rcx, 1                    # received a secret from caller?
    jz   .xsec_n
    shr  rcx, 16
    test rcx, rcx                  # compared a param with == / != ?
    jz   .xsec_n
    dec  rcx
    mov  rdi, rcx
    call tok_at
    mov  rsi, rax
    mov  rdi, 63
    call emit_diag_tok
.xsec_n:
    inc  rbx
    jmp  .xsec_l
.xsec_done:

    add  rsp, 40
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# check_arg_taint(rdi = arg_tok_ptr, rsi = rule_num)
check_arg_taint:
    push rbx
    push r12
    mov  rbx, rdi
    mov  r12, rsi
    cmp  qword ptr [rbx + 0], 1    # TOK_IDENT
    jne  .cat_done
    mov  rdi, rbx
    lea  rsi, [TMP_TOK_STR]
    call copy_tok_str
    lea  rdi, [TMP_TOK_STR]
    call sym_find
    test rax, rax
    jz   .cat_done
    mov  rcx, qword ptr [rax + 32]
    # Per-sink taint bitmask check
    mov  rdx, TAINT_ALL
    cmp  r12, 51
    jne  .cat_52
    mov  rdx, TAINT_SQL
    jmp  .cat_tst
.cat_52:
    cmp  r12, 52
    jne  .cat_53
    mov  rdx, TAINT_SHELL
    jmp  .cat_tst
.cat_53:
    cmp  r12, 53
    jne  .cat_54
    mov  rdx, TAINT_PATH
    jmp  .cat_tst
.cat_54:
    cmp  r12, 54
    jne  .cat_tst
    mov  rdx, TAINT_XSS
.cat_tst:
    test rcx, rdx
    jz   .cat_done
    mov  rdi, r12
    mov  rsi, rbx
    call emit_diag_tok
.cat_done:
    pop  r12
    pop  rbx
    ret
