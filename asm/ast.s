.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v4.0.0 — Pure x86-64 AST Builder & Pretty-Printer (`axiom ast`)
# Builds a typed node array directly from TOK_BUF (zero heap/libc):
#   Node layout (48 bytes):
#     +0:  kind (1=MOD,2=CONST,3=STRUCT,4=ENUM,5=TRAIT,6=FN,7=LET,
#                8=RETURN,9=IF,10=FOR,11=WHILE,12=MATCH,13=TEST,14=IMPORT)
#     +8:  line (1-based)
#     +16: name_ptr (into SRC_BUF)
#     +24: name_len
#     +32: depth (lexical brace depth)
#     +40: extra (1=pub, 0=priv)
# ------------------------------------------------------------------

.equ MAX_AST, 2048
.equ AST_STRIDE, 48

.section .bss
.align 8
.global AST_COUNT
AST_COUNT:      .skip 8
.global AST_NODES
AST_NODES:      .skip MAX_AST * AST_STRIDE
AST_OUT:        .skip 131072
AST_OUT_LEN:    .skip 8

.section .rodata
ak_mod:         .asciz "mod"
ak_const:       .asciz "const"
ak_struct:      .asciz "struct"
ak_enum:        .asciz "enum"
ak_trait:       .asciz "trait"
ak_fn:          .asciz "fn"
ak_let:         .asciz "let"
ak_mut:         .asciz "mut"
ak_return:      .asciz "return"
ak_if:          .asciz "if"
ak_for:         .asciz "for"
ak_while:       .asciz "while"
ak_match:       .asciz "match"
ak_test:        .asciz "test"
ak_import:      .asciz "import"
ak_use:         .asciz "use"
ak_pub:         .asciz "pub"
ak_lb:          .asciz "{"
ak_rb:          .asciz "}"

an_hdr:         .asciz "Axiom Typed AST ("
an_hdr2:        .asciz " nodes):\n"
an_sp2:         .asciz "  "
an_pub:         .asciz "pub "
an_at:          .asciz " @line "
an_nl:          .asciz "\n"
an_sp:          .asciz " "

an_mod:         .asciz "Module"
an_const:       .asciz "Const"
an_struct:      .asciz "Struct"
an_enum:        .asciz "Enum"
an_trait:       .asciz "Trait"
an_fn:          .asciz "Fn"
an_let:         .asciz "Let"
an_ret:         .asciz "Return"
an_if:          .asciz "If"
an_for:         .asciz "For"
an_while:       .asciz "While"
an_match:       .asciz "Match"
an_test:        .asciz "Test"
an_import:      .asciz "Import"

.align 8
AST_KIND_NAMES:
    .quad 0
    .quad an_mod, an_const, an_struct, an_enum, an_trait, an_fn
    .quad an_let, an_ret, an_if, an_for, an_while, an_match
    .quad an_test, an_import

.text

# ast_push(rdi=kind, rsi=line, rdx=name_ptr, rcx=name_len, r8=depth, r9=is_pub)
ast_push:
    mov  rax, qword ptr [AST_COUNT]
    cmp  rax, MAX_AST
    jge  .ap_d
    imul r10, rax, AST_STRIDE
    lea  r11, [AST_NODES + r10]
    mov  qword ptr [r11 + 0],  rdi
    mov  qword ptr [r11 + 8],  rsi
    mov  qword ptr [r11 + 16], rdx
    mov  qword ptr [r11 + 24], rcx
    mov  qword ptr [r11 + 32], r8
    mov  qword ptr [r11 + 40], r9
    inc  rax
    mov  qword ptr [AST_COUNT], rax
.ap_d:
    ret

# build_ast(rdi = src, rsi = src_len) -> rax = node count
.global build_ast
build_ast:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 16
    mov  qword ptr [AST_COUNT], 0
    call lex_source
    mov  r13, rax                  # tok count
    xor  r12, r12                  # tok idx
    xor  r14, r14                  # brace depth
    xor  r15, r15                  # pending pub

.ba_l:
    cmp  r12, r13
    jge  .ba_done
    mov  rax, r12
    shl  rax, 5
    lea  rbx, [TOK_BUF + rax]
    cmp  qword ptr [rbx + 0], 0
    je   .ba_done

    # Braces
    mov rdi, rbx; lea rsi, [ak_lb]; call tok_eq
    test eax, eax; jz .ba_rb
    inc  r14
    xor  r15, r15
    jmp  .ba_n
.ba_rb:
    mov rdi, rbx; lea rsi, [ak_rb]; call tok_eq
    test eax, eax; jz .ba_pub
    test r14, r14; jz .ba_n
    dec  r14
    xor  r15, r15
    jmp  .ba_n
.ba_pub:
    mov rdi, rbx; lea rsi, [ak_pub]; call tok_eq
    test eax, eax; jz .ba_kw
    mov  r15, 1
    jmp  .ba_n

.ba_kw:
    cmp  qword ptr [rbx + 0], 1
    jne  .ba_n
    .macro AK kw, kind, has_name
        mov rdi, rbx; lea rsi, [\kw]; call tok_eq
        test eax, eax
        jz .akn_\kind
        mov rdi, \kind
        mov r10, \has_name
        jmp .ba_emit
    .akn_\kind:
    .endm
    AK ak_mod,    1, 1
    AK ak_const,  2, 1
    AK ak_struct, 3, 1
    AK ak_enum,   4, 1
    AK ak_trait,  5, 1
    AK ak_fn,     6, 1
    AK ak_let,    7, 2             # 2 = skip optional `mut`
    AK ak_return, 8, 0
    AK ak_if,     9, 0
    AK ak_for,    10, 1
    AK ak_while,  11, 0
    AK ak_match,  12, 0
    AK ak_test,   13, 1
    AK ak_import, 14, 1
    mov rdi, rbx; lea rsi, [ak_use]; call tok_eq
    test eax, eax; jz .ba_rst_pub
    mov  rdi, 14
    mov  r10, 1
    jmp  .ba_emit
.ba_rst_pub:
    xor  r15, r15
    jmp  .ba_n

.ba_emit:
    mov  rax, qword ptr [rbx + 24]
    mov  esi, eax                  # line
    xor  rdx, rdx                  # name_ptr
    xor  rcx, rcx                  # name_len
    test r10, r10
    jz   .be_go
    lea  rax, [r12 + 1]
    cmp  rax, r13
    jge  .be_go
    shl  rax, 5
    lea  r8, [TOK_BUF + rax]
    cmp  r10, 2
    jne  .be_nm
    push rdi; push rsi; push r8
    mov  rdi, r8; lea rsi, [ak_mut]; call tok_eq
    pop  r8; pop rsi; pop rdi
    test eax, eax
    jz   .be_nm
    lea  rax, [r12 + 2]
    cmp  rax, r13
    jge  .be_go
    shl  rax, 5
    lea  r8, [TOK_BUF + rax]
.be_nm:
    mov  rdx, qword ptr [r8 + 8]
    mov  rcx, qword ptr [r8 + 16]
.be_go:
    mov  r8, r14                   # depth
    mov  r9, r15                   # is_pub
    call ast_push
    xor  r15, r15
.ba_n:
    inc  r12
    jmp  .ba_l
.ba_done:
    mov  rax, qword ptr [AST_COUNT]
    add  rsp, 16
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# print_ast_dump() -> writes formatted AST tree to stdout
.global print_ast_dump
print_ast_dump:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  qword ptr [AST_OUT_LEN], 0
    lea  r14, [AST_OUT]
    lea  r15, [AST_OUT_LEN]
    mov rdi, r14; mov rsi, r15; lea rdx, [an_hdr]; call buf_append_cstr
    mov rdi, r14; mov rsi, r15; mov rdx, qword ptr [AST_COUNT]; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [an_hdr2]; call buf_append_cstr
    xor  rbx, rbx
.pa_l:
    cmp  rbx, qword ptr [AST_COUNT]
    jge  .pa_flush
    imul rax, rbx, AST_STRIDE
    lea  r12, [AST_NODES + rax]
    # Indent by depth
    mov  r13, qword ptr [r12 + 32]
.pa_ind:
    test r13, r13
    jz   .pa_pub
    mov rdi, r14; mov rsi, r15; lea rdx, [an_sp2]; call buf_append_cstr
    dec  r13
    jmp  .pa_ind
.pa_pub:
    cmp  qword ptr [r12 + 40], 1
    jne  .pa_kind
    mov rdi, r14; mov rsi, r15; lea rdx, [an_pub]; call buf_append_cstr
.pa_kind:
    mov  rax, qword ptr [r12 + 0]
    mov  rdx, qword ptr [AST_KIND_NAMES + rax * 8]
    mov rdi, r14; mov rsi, r15; call buf_append_cstr
    mov  rcx, qword ptr [r12 + 24] # name_len
    test rcx, rcx
    jz   .pa_ln
    mov rdi, r14; mov rsi, r15; lea rdx, [an_sp]; call buf_append_cstr
    # Append name_len bytes
    mov  r8, qword ptr [r12 + 16]
    mov  r9, qword ptr [r15]
    xor  r10, r10
.pa_nm:
    cmp  r10, rcx
    jge  .pa_nmd
    cmp  r9, 131000
    jge  .pa_nmd
    mov  al, byte ptr [r8 + r10]
    mov  byte ptr [r14 + r9], al
    inc  r9
    inc  r10
    jmp  .pa_nm
.pa_nmd:
    mov  qword ptr [r15], r9
.pa_ln:
    mov rdi, r14; mov rsi, r15; lea rdx, [an_at]; call buf_append_cstr
    mov rdi, r14; mov rsi, r15; mov rdx, qword ptr [r12 + 8]; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [an_nl]; call buf_append_cstr
    inc  rbx
    jmp  .pa_l
.pa_flush:
    mov  rax, 1
    mov  rdi, 1
    lea  rsi, [AST_OUT]
    mov  rdx, qword ptr [AST_OUT_LEN]
    syscall
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
