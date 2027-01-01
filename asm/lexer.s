.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v2.0 (Stable 1.0) — Proper x86-64 Assembly Lexer
# Separates code tokens from // line comments, /* */ block comments,
# /// doc comments, and "..." string literals (with backslash escapes).
# Tracks exact 1-based line AND 1-based column for every single token!
#
# Token layout (32 bytes):
#   +0:  kind (0=EOF, 1=IDENT, 2=INT, 3=FLOAT, 4=STR, 5=DOC, 6=PUNCT/OP)
#   +8:  ptr  (pointer into SRC_BUF; for STR points INSIDE quotes)
#   +16: len  (byte length; for STR excludes quotes)
#   +24: line (low 32 bits, 1-based) | col (high 32 bits, 1-based)
# ------------------------------------------------------------------

.equ MAX_TOKENS, 16384
.equ TOK_STRIDE, 32

.section .bss
.align 8
.global TOK_COUNT
TOK_COUNT:      .skip 8
.global TOK_BUF
TOK_BUF:        .skip MAX_TOKENS * TOK_STRIDE

# Lexical hygiene findings (recorded during exact line scan: max 128)
# Each (16 bytes): code(8), line_col_packed(8)
.global LEX_DIAG_COUNT
LEX_DIAG_COUNT: .skip 8
.global LEX_DIAG_BUF
LEX_DIAG_BUF:   .skip 128 * 16

# Audit-logged inline suppressions (max 64 × 80 bytes)
#   +0:  rule_num (1..120)
#   +8:  line (1-based)
#   +16: flags (bit0 = has_reason, bit1 = applied)
#   +24: reason (56 bytes, NUL-terminated)
.equ MAX_SUPP, 64
.equ SUPP_STRIDE, 80
.global SUPP_COUNT
SUPP_COUNT:     .skip 8
.global SUPP_BUF
SUPP_BUF:       .skip MAX_SUPP * SUPP_STRIDE

.section .rodata
s_ax_ignore:    .asciz "axiom-ignore:"
s_reason_kw:    .asciz "reason:"

.text

# push_lex_diag(rdi = 1-based rule_num, rsi = line, rdx = col)
push_lex_diag:
    mov  rax, qword ptr [LEX_DIAG_COUNT]
    cmp  rax, 128
    jge  .pld_done
    mov  r8, rax
    shl  r8, 4
    mov  qword ptr [LEX_DIAG_BUF + r8 + 0], rdi
    shl  rdx, 32
    or   rdx, rsi
    mov  qword ptr [LEX_DIAG_BUF + r8 + 8], rdx
    inc  rax
    mov  qword ptr [LEX_DIAG_COUNT], rax
.pld_done:
    ret

# add_suppression(rdi = rule_num, rsi = line, rdx = reason_ptr, rcx = reason_len)
.global add_suppression
add_suppression:
    push rbx
    push r12
    mov  rax, qword ptr [SUPP_COUNT]
    cmp  rax, MAX_SUPP
    jge  .as_done
    imul r8, rax, SUPP_STRIDE
    lea  rbx, [SUPP_BUF + r8]
    mov  qword ptr [rbx + 0], rdi
    mov  qword ptr [rbx + 8], rsi
    xor  r9, r9
    cmp  rcx, 0
    jle  .as_cp_done
    mov  r9, 1                     # has_reason = 1
    cmp  rcx, 55
    jle  .as_len_ok
    mov  rcx, 55
.as_len_ok:
    xor  r10, r10
.as_cp:
    cmp  r10, rcx
    jge  .as_cp_done
    mov  r12b, byte ptr [rdx + r10]
    cmp  r12b, 10
    je   .as_cp_done
    cmp  r12b, 13
    je   .as_cp_done
    mov  byte ptr [rbx + 24 + r10], r12b
    inc  r10
    jmp  .as_cp
.as_cp_done:
    mov  byte ptr [rbx + 24 + r10], 0
    mov  qword ptr [rbx + 16], r9
    inc  rax
    mov  qword ptr [SUPP_COUNT], rax
.as_done:
    pop  r12
    pop  rbx
    ret

# parse_supp_comment(rdi = ptr, rsi = len, rdx = line)
# Recognizes: // axiom-ignore: AX061 [reason: why]
parse_supp_comment:
    push rbx
    push r12
    push r13
    push r14
    mov  r12, rdi
    mov  r13, rsi
    mov  r14, rdx
    # Find "axiom-ignore:" inside comment
    xor  rcx, rcx
.psc_find:
    mov  rax, r13
    sub  rax, rcx
    cmp  rax, 16
    jl   .psc_done
    xor  r8, r8
.psc_cmp:
    mov  al, byte ptr [s_ax_ignore + r8]
    test al, al
    jz   .psc_hit
    mov  r9, rcx
    add  r9, r8
    cmp  al, byte ptr [r12 + r9]
    jne  .psc_nxt
    inc  r8
    jmp  .psc_cmp
.psc_nxt:
    inc  rcx
    jmp  .psc_find
.psc_hit:
    add  rcx, r8
.psc_ws:
    cmp  rcx, r13
    jge  .psc_done
    cmp  byte ptr [r12 + rcx], ' '
    jne  .psc_ax
    inc  rcx
    jmp  .psc_ws
.psc_ax:
    mov  rax, r13
    sub  rax, rcx
    cmp  rax, 5
    jl   .psc_done
    cmp  byte ptr [r12 + rcx], 'A'
    jne  .psc_done
    cmp  byte ptr [r12 + rcx + 1], 'X'
    jne  .psc_done
    # Parse 3 digits
    xor  rbx, rbx
    mov  r8, 2
.psc_dg:
    cmp  r8, 5
    jge  .psc_chk_rule
    mov  r9, rcx
    add  r9, r8
    movzx eax, byte ptr [r12 + r9]
    sub  eax, '0'
    cmp  eax, 9
    ja   .psc_done
    imul rbx, rbx, 10
    add  rbx, rax
    inc  r8
    jmp  .psc_dg
.psc_chk_rule:
    cmp  rbx, 1
    jl   .psc_done
    cmp  rbx, 120
    jg   .psc_done
    add  rcx, 5
    # Optional "reason: ..."
    xor  rdx, rdx                  # reason_ptr
    xor  r10, r10                  # reason_len
.psc_rf:
    mov  rax, r13
    sub  rax, rcx
    cmp  rax, 7
    jl   .psc_emit
    xor  r8, r8
.psc_rc:
    mov  al, byte ptr [s_reason_kw + r8]
    test al, al
    jz   .psc_rhit
    mov  r9, rcx
    add  r9, r8
    cmp  al, byte ptr [r12 + r9]
    jne  .psc_rnxt
    inc  r8
    jmp  .psc_rc
.psc_rnxt:
    inc  rcx
    jmp  .psc_rf
.psc_rhit:
    add  rcx, r8
.psc_rws:
    cmp  rcx, r13
    jge  .psc_emit
    cmp  byte ptr [r12 + rcx], ' '
    jne  .psc_rgo
    inc  rcx
    jmp  .psc_rws
.psc_rgo:
    lea  rdx, [r12 + rcx]
    mov  r10, r13
    sub  r10, rcx
.psc_emit:
    mov  rdi, rbx
    mov  rsi, r14
    mov  rcx, r10
    call add_suppression
.psc_done:
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# push_tok(rdi = kind, rsi = ptr, rdx = len, rcx = line, r8 = col)
push_tok:
    mov  rax, qword ptr [TOK_COUNT]
    cmp  rax, MAX_TOKENS - 1
    jge  .pt_full
    shl  rax, 5
    lea  r9, [TOK_BUF + rax]
    mov  qword ptr [r9 + 0], rdi
    mov  qword ptr [r9 + 8], rsi
    mov  qword ptr [r9 + 16], rdx
    shl  r8, 32
    or   r8, rcx
    mov  qword ptr [r9 + 24], r8
    inc  qword ptr [TOK_COUNT]
.pt_full:
    ret

# is_ident_start(dil = byte) -> eax = 1 or 0 (supports UTF-8 bytes >= 0x80)
is_ident_start:
    test dil, 0x80
    jnz  .iis_y
    cmp  dil, '_'
    je   .iis_y
    cmp  dil, 'a'
    jl   .iis_u
    cmp  dil, 'z'
    jle  .iis_y
.iis_u:
    cmp  dil, 'A'
    jl   .iis_n
    cmp  dil, 'Z'
    jle  .iis_y
.iis_n:
    xor  eax, eax
    ret
.iis_y:
    mov  eax, 1
    ret

# is_ident_cont(dil = byte) -> eax = 1 or 0
is_ident_cont:
    cmp  dil, '0'
    jl   is_ident_start
    cmp  dil, '9'
    jle  .iic_y
    jmp  is_ident_start
.iic_y:
    mov  eax, 1
    ret

# lex_source(rdi = src_buf, rsi = src_len) -> rax = token count
.global lex_source
lex_source:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 24

    mov  r12, rdi              # src_buf
    mov  r13, rsi              # src_len
    mov  qword ptr [TOK_COUNT], 0
    mov  qword ptr [LEX_DIAG_COUNT], 0
    mov  qword ptr [SUPP_COUNT], 0

    # Pass 0: quick lexical line checks (AX001 trailing ws, AX002 tab indent, AX003 >100 chars)
    xor  r14, r14              # offset
    mov  r15, 1                # line
.ll_loop:
    cmp  r14, r13
    jge  .ll_done
    lea  rbx, [r12 + r14]
    xor  rcx, rcx
.ll_nl:
    mov  rax, r14
    add  rax, rcx
    cmp  rax, r13
    jge  .ll_eol
    cmp  byte ptr [rbx + rcx], 10
    je   .ll_eol
    inc  rcx
    jmp  .ll_nl
.ll_eol:
    # rcx = raw line length (strip trailing \r if present)
    mov  rdx, rcx
    test rdx, rdx
    jz   .ll_next
    cmp  byte ptr [rbx + rdx - 1], 13
    jne  .ll_nocr
    dec  rdx
.ll_nocr:
    test rdx, rdx
    jz   .ll_next
    mov  qword ptr [rsp + 0], rcx
    mov  qword ptr [rsp + 8], rdx
    # AX001: trailing space or tab
    mov  al, byte ptr [rbx + rdx - 1]
    cmp  al, ' '
    je   .ll_001
    cmp  al, 9
    jne  .ll_chk_tab
.ll_001:
    mov  rdi, 1
    mov  rsi, r15
    # rdx already points to last col (1-based)
    call push_lex_diag
.ll_chk_tab:
    # AX002: leading tab indentation
    mov  rdx, qword ptr [rsp + 8]
    xor  rcx, rcx
.ll_tab_l:
    cmp  rcx, rdx
    jge  .ll_chk_len
    mov  al, byte ptr [rbx + rcx]
    cmp  al, ' '
    je   .ll_tab_n
    cmp  al, 9
    je   .ll_002
    jmp  .ll_chk_len
.ll_tab_n:
    inc  rcx
    jmp  .ll_tab_l
.ll_002:
    mov  rdi, 2
    mov  rsi, r15
    lea  rdx, [rcx + 1]
    call push_lex_diag
.ll_chk_len:
    # AX003: line > 100 chars
    mov  rdx, qword ptr [rsp + 8]
    cmp  rdx, 100
    jle  .ll_next
    mov  rdi, 3
    mov  rsi, r15
    mov  rdx, 101
    call push_lex_diag
.ll_next:
    mov  rcx, qword ptr [rsp + 0]
    add  r14, rcx
    cmp  r14, r13
    jge  .ll_done
    inc  r14                   # skip '\n'
    inc  r15
    jmp  .ll_loop
.ll_done:

    # Pass 1: real tokenization with exact line & column tracking
    xor  r14, r14              # pos
    mov  r15, 1                # line
    mov  rbx, 1                # col

.tok_loop:
    cmp  r14, r13
    jge  .tok_eof
    movzx eax, byte ptr [r12 + r14]

    # Skip whitespace
    cmp  al, ' '
    je   .adv_col
    cmp  al, 9
    je   .adv_col
    cmp  al, 13
    je   .adv_raw
    cmp  al, 10
    je   .adv_nl

    # Comments: //, ///, /* ... */
    cmp  al, '/'
    jne  .not_comment
    mov  rcx, r14
    inc  rcx
    cmp  rcx, r13
    jge  .not_comment
    mov  dl, byte ptr [r12 + rcx]
    cmp  dl, '/'
    je   .lex_line_comment
    cmp  dl, '*'
    je   .lex_block_comment
    jmp  .not_comment

.adv_col:
    inc  r14
    inc  rbx
    jmp  .tok_loop
.adv_raw:
    inc  r14
    jmp  .tok_loop
.adv_nl:
    inc  r14
    inc  r15
    mov  rbx, 1
    jmp  .tok_loop

.lex_line_comment:
    # Check if doc comment "///" (and not "////")
    mov  qword ptr [rsp + 0], r15     # start line
    mov  qword ptr [rsp + 8], rbx     # start col
    lea  rcx, [r12 + r14]             # start ptr
    mov  qword ptr [rsp + 16], rcx
    xor  rdx, rdx                     # is_doc = 0
    mov  rax, r14
    add  rax, 2
    cmp  rax, r13
    jge  .lc_skip
    cmp  byte ptr [r12 + rax], '/'
    jne  .lc_skip
    inc  rax
    cmp  rax, r13
    jge  .lc_isdoc
    cmp  byte ptr [r12 + rax], '/'
    je   .lc_skip
.lc_isdoc:
    mov  rdx, 1
.lc_skip:
    push rdx
    mov  rcx, r14
.lc_scan:
    cmp  rcx, r13
    jge  .lc_end
    cmp  byte ptr [r12 + rcx], 10
    je   .lc_end
    inc  rcx
    jmp  .lc_scan
.lc_end:
    pop  rdx
    push rdx
    push rcx
    mov  rdi, qword ptr [rsp + 32]    # start ptr (+16 for 2 pushes)
    mov  rsi, rcx
    sub  rsi, r14                     # comment len
    mov  rdx, qword ptr [rsp + 16]    # start line
    call parse_supp_comment
    pop  rcx
    pop  rdx
    test rdx, rdx
    jz   .lc_adv
    # Emit TOK_DOC (kind=5)
    mov  rdi, 5
    mov  rsi, qword ptr [rsp + 16]
    mov  rax, rcx
    sub  rax, r14
    mov  rdx, rax
    push rcx
    mov  rcx, qword ptr [rsp + 8]     # start line (+8 for push)
    mov  r8,  qword ptr [rsp + 16]    # start col
    call push_tok
    pop  rcx
.lc_adv:
    mov  rax, rcx
    sub  rax, r14
    add  rbx, rax
    mov  r14, rcx
    jmp  .tok_loop

.lex_block_comment:
    add  r14, 2
    add  rbx, 2
.bc_scan:
    cmp  r14, r13
    jge  .tok_eof
    mov  al, byte ptr [r12 + r14]
    cmp  al, 10
    jne  .bc_chk_end
    inc  r14
    inc  r15
    mov  rbx, 1
    jmp  .bc_scan
.bc_chk_end:
    cmp  al, '*'
    jne  .bc_next
    mov  rcx, r14
    inc  rcx
    cmp  rcx, r13
    jge  .tok_eof
    cmp  byte ptr [r12 + rcx], '/'
    jne  .bc_next
    add  r14, 2
    add  rbx, 2
    jmp  .tok_loop
.bc_next:
    inc  r14
    inc  rbx
    jmp  .bc_scan

.not_comment:
    # Raw string literal r"..." (no backslash escaping)
    cmp  al, 'r'
    jne  .not_raw_str
    mov  rcx, r14
    inc  rcx
    cmp  rcx, r13
    jge  .not_raw_str
    cmp  byte ptr [r12 + rcx], '"'
    jne  .not_raw_str
    mov  qword ptr [rsp + 0], r15     # line
    mov  qword ptr [rsp + 8], rbx     # col
    add  r14, 2                       # skip r"
    add  rbx, 2
    lea  rcx, [r12 + r14]
    mov  qword ptr [rsp + 16], rcx
    mov  rcx, r14
.rstr_scan:
    cmp  rcx, r13
    jge  .str_end
    mov  al, byte ptr [r12 + rcx]
    cmp  al, '"'
    je   .str_close
    cmp  al, 10
    jne  .rstr_n
    inc  r15
    mov  rbx, 0
.rstr_n:
    inc  rcx
    inc  rbx
    jmp  .rstr_scan
.not_raw_str:
    # String literal "..." (supports \" and \\ escapes)
    cmp  al, '"'
    jne  .not_str
    mov  qword ptr [rsp + 0], r15     # line
    mov  qword ptr [rsp + 8], rbx     # col
    inc  r14                          # skip opening "
    inc  rbx
    lea  rcx, [r12 + r14]             # inside ptr
    mov  qword ptr [rsp + 16], rcx
    mov  rcx, r14
.str_scan:
    cmp  rcx, r13
    jge  .str_end
    mov  al, byte ptr [r12 + rcx]
    cmp  al, '\\'
    jne  .str_chk_q
    add  rcx, 2
    add  rbx, 2
    jmp  .str_scan
.str_chk_q:
    cmp  al, '"'
    je   .str_close
    cmp  al, 10
    jne  .str_n
    inc  r15
    mov  rbx, 0
.str_n:
    inc  rcx
    inc  rbx
    jmp  .str_scan
.str_close:
    mov  rax, rcx
    sub  rax, r14                     # content len
    push rcx
    mov  rdi, 4                       # TOK_STR
    mov  rsi, qword ptr [rsp + 24]    # content ptr (+8 for push)
    mov  rdx, rax
    mov  rcx, qword ptr [rsp + 8]     # start line
    mov  r8,  qword ptr [rsp + 16]    # start col
    call push_tok
    pop  rcx
    lea  r14, [rcx + 1]               # skip closing "
    inc  rbx
    jmp  .tok_loop
.str_end:
    mov  r14, rcx
    jmp  .tok_eof

.not_str:
    # Number literal (int or float, handles 0x/0o/0b/_)
    cmp  al, '0'
    jl   .not_num
    cmp  al, '9'
    jg   .not_num
    mov  qword ptr [rsp + 0], r15
    mov  qword ptr [rsp + 8], rbx
    lea  rcx, [r12 + r14]
    mov  qword ptr [rsp + 16], rcx
    mov  rcx, r14
    xor  rdx, rdx                     # is_float
.num_scan:
    cmp  rcx, r13
    jge  .num_emit
    mov  al, byte ptr [r12 + rcx]
    cmp  al, '0'
    jl   .num_ext
    cmp  al, '9'
    jle  .num_adv
.num_ext:
    cmp  al, '_'
    je   .num_adv
    cmp  al, 'x'
    je   .num_adv
    cmp  al, 'X'
    je   .num_adv
    cmp  al, 'o'
    je   .num_adv
    cmp  al, 'O'
    je   .num_adv
    cmp  al, 'b'
    je   .num_adv
    cmp  al, 'B'
    je   .num_adv
    cmp  al, 'a'
    jl   .num_hxu
    cmp  al, 'f'
    jle  .num_adv
.num_hxu:
    cmp  al, 'A'
    jl   .num_dot
    cmp  al, 'F'
    jle  .num_adv
.num_dot:
    cmp  al, '.'
    jne  .num_emit
    # Only float if next char is digit (don't eat `..` range!)
    mov  rax, rcx
    inc  rax
    cmp  rax, r13
    jge  .num_emit
    mov  al, byte ptr [r12 + rax]
    cmp  al, '0'
    jl   .num_emit
    cmp  al, '9'
    jg   .num_emit
    mov  rdx, 1                       # float!
.num_adv:
    inc  rcx
    inc  rbx
    jmp  .num_scan
.num_emit:
    mov  rdi, 2                       # TOK_INT
    test rdx, rdx
    jz   .num_kind_ok
    mov  rdi, 3                       # TOK_FLOAT
.num_kind_ok:
    mov  rax, rcx
    sub  rax, r14
    push rcx
    mov  rsi, qword ptr [rsp + 24]
    mov  rdx, rax
    mov  rcx, qword ptr [rsp + 8]
    mov  r8,  qword ptr [rsp + 16]
    call push_tok
    pop  r14
    jmp  .tok_loop

.not_num:
    # Identifier / keyword
    mov  dil, al
    call is_ident_start
    test eax, eax
    jz   .lex_punct
    mov  qword ptr [rsp + 0], r15
    mov  qword ptr [rsp + 8], rbx
    lea  rcx, [r12 + r14]
    mov  qword ptr [rsp + 16], rcx
    mov  rcx, r14
.id_scan:
    cmp  rcx, r13
    jge  .id_emit
    mov  dil, byte ptr [r12 + rcx]
    call is_ident_cont
    test eax, eax
    jz   .id_emit
    inc  rcx
    inc  rbx
    jmp  .id_scan
.id_emit:
    mov  rax, rcx
    sub  rax, r14
    push rcx
    mov  rdi, 1                       # TOK_IDENT
    mov  rsi, qword ptr [rsp + 24]
    mov  rdx, rax
    mov  rcx, qword ptr [rsp + 8]
    mov  r8,  qword ptr [rsp + 16]
    call push_tok
    pop  r14
    jmp  .tok_loop

.lex_punct:
    # 1- or 2-char operators/punctuation
    mov  qword ptr [rsp + 0], r15
    mov  qword ptr [rsp + 8], rbx
    lea  rsi, [r12 + r14]
    mov  al, byte ptr [rsi]
    mov  rdx, 1
    mov  rcx, r14
    inc  rcx
    cmp  rcx, r13
    jge  .emit_punct
    mov  ax, word ptr [r12 + r14]
    # Check 2-char pairs
    cmp  ax, 0x3d3d                   # ==
    je   .p2
    cmp  ax, 0x3d21                   # !=
    je   .p2
    cmp  ax, 0x3d3c                   # <=
    je   .p2
    cmp  ax, 0x3d3e                   # >=
    je   .p2
    cmp  ax, 0x3c3c                   # <<
    je   .p2
    cmp  ax, 0x3e3e                   # >>
    je   .p2
    cmp  ax, 0x3e2d                   # ->
    je   .p2
    cmp  ax, 0x3e3d                   # =>
    je   .p2
    cmp  ax, 0x2626                   # &&
    je   .p2
    cmp  ax, 0x7c7c                   # ||
    je   .p2
    cmp  ax, 0x2e2e                   # ..
    je   .p2
    cmp  ax, 0x2a2e                   # .*
    je   .p2
    cmp  ax, 0x3a3a                   # ::
    je   .p2
    cmp  ax, 0x3b3b                   # ;;
    je   .p2
    jmp  .emit_punct
.p2:
    mov  rdx, 2
.emit_punct:
    push rdx
    mov  rdi, 6                       # TOK_PUNCT
    mov  rcx, qword ptr [rsp + 8]
    mov  r8,  qword ptr [rsp + 16]
    call push_tok
    pop  rdx
    add  r14, rdx
    add  rbx, rdx
    jmp  .tok_loop

.tok_eof:
    mov  rdi, 0                       # TOK_EOF
    lea  rsi, [r12 + r13]
    xor  rdx, rdx
    mov  rcx, r15
    mov  r8, rbx
    call push_tok

    mov  rax, qword ptr [TOK_COUNT]
    add  rsp, 24
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# ------------------------------------------------------------------
# Token comparison helpers (operate on TOK_BUF entry pointer in rdi)
# ------------------------------------------------------------------

# tok_eq(rdi = tok_ptr, rsi = cstr) -> eax = 1 if exact match else 0
.global tok_eq
tok_eq:
    push rcx
    push r8
    push r9
    mov  r8, qword ptr [rdi + 8]      # ptr
    mov  r9, qword ptr [rdi + 16]     # len
    xor  rcx, rcx
.teq_l:
    cmp  rcx, r9
    jge  .teq_end
    mov  al, byte ptr [rsi + rcx]
    test al, al
    jz   .teq_no
    cmp  al, byte ptr [r8 + rcx]
    jne  .teq_no
    inc  rcx
    jmp  .teq_l
.teq_end:
    cmp  byte ptr [rsi + rcx], 0
    jne  .teq_no
    mov  eax, 1
    pop  r9
    pop  r8
    pop  rcx
    ret
.teq_no:
    xor  eax, eax
    pop  r9
    pop  r8
    pop  rcx
    ret

# str_ci_contains_n(rdi = hay, rsi = hay_len, rdx = lower_needle) -> eax = 1 or 0
.global str_ci_contains_n
str_ci_contains_n:
    push rbx
    push r12
    push r13
    mov  rbx, rdi
    mov  r12, rsi
    mov  r13, rdx
    xor  r8, r8
.sci_out:
    cmp  r8, r12
    jge  .sci_no
    xor  rcx, rcx
.sci_in:
    mov  al, byte ptr [r13 + rcx]
    test al, al
    je   .sci_yes
    mov  r9, r8
    add  r9, rcx
    cmp  r9, r12
    jge  .sci_no
    mov  dl, byte ptr [rbx + r9]
    # ASCII lowercase dl
    cmp  dl, 'A'
    jl   .sci_cmp
    cmp  dl, 'Z'
    jg   .sci_cmp
    add  dl, 32
.sci_cmp:
    cmp  dl, al
    jne  .sci_nxt
    inc  rcx
    jmp  .sci_in
.sci_nxt:
    inc  r8
    jmp  .sci_out
.sci_yes:
    mov  eax, 1
    pop  r13
    pop  r12
    pop  rbx
    ret
.sci_no:
    xor  eax, eax
    pop  r13
    pop  r12
    pop  rbx
    ret
