.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v3.0.0 — Pure x86-64 Deterministic Formatter (`axiom fmt`)
# - Strips trailing spaces/tabs on every line
# - Converts leading tab indentation into 2 spaces
# - Collapses double semicolons `;;` -> `;` outside strings & comments
# - Preserves string literals, raw strings, and comments verbatim
# - Ensures a single trailing newline at EOF
# ------------------------------------------------------------------

.text

# format_ax_source(rdi = src, rsi = src_len, rdx = dst, rcx = dst_max) -> rax = out_len
.global format_ax_source
format_ax_source:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdi                  # src
    mov  r13, rsi                  # src_len
    mov  r14, rdx                  # dst
    mov  r15, rcx                  # dst_max
    xor  r8, r8                    # src pos
    xor  r9, r9                    # dst pos
    xor  r10, r10                  # state: 0=code, 1=str, 2=line_comment, 3=block_comment, 4=raw_str
    mov  r11, 1                    # at_line_start = 1

.fm_loop:
    cmp  r8, r13
    jge  .fm_eof
    lea  rax, [r9 + 4]
    cmp  rax, r15
    jge  .fm_eof
    movzx eax, byte ptr [r12 + r8]

    # Strip \r
    cmp  al, 13
    je   .fm_skip

    # Handle newline: strip trailing spaces/tabs first!
    cmp  al, 10
    jne  .fm_not_nl
.fm_trim:
    test r9, r9
    jz   .fm_emit_nl
    mov  cl, byte ptr [r14 + r9 - 1]
    cmp  cl, ' '
    je   .fm_trim_d
    cmp  cl, 9
    jne  .fm_emit_nl
.fm_trim_d:
    dec  r9
    jmp  .fm_trim
.fm_emit_nl:
    mov  byte ptr [r14 + r9], 10
    inc  r9
    cmp  r10, 2                    # line comment ends at \n
    jne  .fm_nl_st
    xor  r10, r10
.fm_nl_st:
    mov  r11, 1                    # at_line_start = 1
    inc  r8
    jmp  .fm_loop

.fm_not_nl:
    # Leading tabs -> 2 spaces when in code mode
    cmp  r10, 0
    jne  .fm_no_tab
    cmp  r11, 1
    jne  .fm_no_tab
    cmp  al, 9
    jne  .fm_chk_sp
    mov  byte ptr [r14 + r9], ' '
    mov  byte ptr [r14 + r9 + 1], ' '
    add  r9, 2
    inc  r8
    jmp  .fm_loop
.fm_chk_sp:
    cmp  al, ' '
    je   .fm_emit_keep_start
    mov  r11, 0
.fm_no_tab:
    # String / comment state machine
    cmp  r10, 1
    je   .fm_in_str
    cmp  r10, 4
    je   .fm_in_raw
    cmp  r10, 2
    je   .fm_emit
    cmp  r10, 3
    je   .fm_in_blk

    # Code mode transitions
    cmp  al, '/'
    jne  .fm_chk_rstr
    lea  rcx, [r8 + 1]
    cmp  rcx, r13
    jge  .fm_emit
    mov  bl, byte ptr [r12 + rcx]
    cmp  bl, '/'
    jne  .fm_chk_bstar
    mov  r10, 2
    jmp  .fm_emit
.fm_chk_bstar:
    cmp  bl, '*'
    jne  .fm_emit
    mov  r10, 3
    mov  byte ptr [r14 + r9], '/'
    mov  byte ptr [r14 + r9 + 1], '*'
    add  r9, 2
    add  r8, 2
    jmp  .fm_loop

.fm_chk_rstr:
    cmp  al, 'r'
    jne  .fm_chk_q
    lea  rcx, [r8 + 1]
    cmp  rcx, r13
    jge  .fm_emit
    cmp  byte ptr [r12 + rcx], '"'
    jne  .fm_emit
    mov  r10, 4
    mov  byte ptr [r14 + r9], 'r'
    mov  byte ptr [r14 + r9 + 1], '"'
    add  r9, 2
    add  r8, 2
    jmp  .fm_loop

.fm_chk_q:
    cmp  al, '"'
    jne  .fm_chk_dsemi
    mov  r10, 1
    jmp  .fm_emit

.fm_chk_dsemi:
    # Collapse `;;` -> `;`
    cmp  al, ';'
    jne  .fm_emit
    test r9, r9
    jz   .fm_emit
    cmp  byte ptr [r14 + r9 - 1], ';'
    je   .fm_skip
    jmp  .fm_emit

.fm_in_str:
    cmp  al, '\\'
    jne  .fm_str_q
    mov  byte ptr [r14 + r9], al
    inc  r9
    inc  r8
    cmp  r8, r13
    jge  .fm_eof
    mov  al, byte ptr [r12 + r8]
    mov  byte ptr [r14 + r9], al
    inc  r9
    inc  r8
    jmp  .fm_loop
.fm_str_q:
    cmp  al, '"'
    jne  .fm_emit
    xor  r10, r10
    jmp  .fm_emit

.fm_in_raw:
    cmp  al, '"'
    jne  .fm_emit
    xor  r10, r10
    jmp  .fm_emit

.fm_in_blk:
    cmp  al, '*'
    jne  .fm_emit
    lea  rcx, [r8 + 1]
    cmp  rcx, r13
    jge  .fm_emit
    cmp  byte ptr [r12 + rcx], '/'
    jne  .fm_emit
    xor  r10, r10
    mov  byte ptr [r14 + r9], '*'
    mov  byte ptr [r14 + r9 + 1], '/'
    add  r9, 2
    add  r8, 2
    jmp  .fm_loop

.fm_emit_keep_start:
    mov  byte ptr [r14 + r9], al
    inc  r9
    inc  r8
    jmp  .fm_loop

.fm_emit:
    mov  byte ptr [r14 + r9], al
    inc  r9
.fm_skip:
    inc  r8
    jmp  .fm_loop

.fm_eof:
    # Trim trailing whitespace on last line
.fm_eof_trim:
    test r9, r9
    jz   .fm_done
    mov  cl, byte ptr [r14 + r9 - 1]
    cmp  cl, ' '
    je   .fm_eof_td
    cmp  cl, 9
    jne  .fm_eof_nl
.fm_eof_td:
    dec  r9
    jmp  .fm_eof_trim
.fm_eof_nl:
    cmp  byte ptr [r14 + r9 - 1], 10
    je   .fm_done
    mov  byte ptr [r14 + r9], 10
    inc  r9
.fm_done:
    mov  byte ptr [r14 + r9], 0
    mov  rax, r9
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
