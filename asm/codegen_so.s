.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v8.0.0 — Custom User Shared Library Emitter (`--shared`)
# Compiles ANY user `.ax` library file directly into a zero-libc,
# strict W^X, 0x10000-aligned ELF64 ET_DYN `.so` for:
#   - Linux x86-64  (EM_X86_64 = 62, System V AMD64 ABI)
#   - Linux AArch64 (EM_AARCH64 = 183, AAPCS64 ABI)
#
# Exports every user `pub fn` (or non-main `fn` if none marked `pub`)
# in .dynsym, .dynstr (with DT_SONAME), and SysV .hash so C, Python
# (ctypes.CDLL), Android JNI, Node, and Rust can dlopen() & call it!
#
# Supported function constructs (both architectures):
#   - Up to 16 exported functions, up to 6 integer parameters (i64/usize/bool)
#   - Top-level `const NAME: i64 = <val>;`
#   - `let x = <expr>;`, `let mut x = <expr>;`, `x = <expr>;` (up to 8 locals)
#   - `if <cond> { ... } [else { ... }]` (==, !=, <, <=, >, >=)
#   - `return <expr>;`
#   - Expressions: +, -, *, /, %, unary -, (), ints, consts, params, locals
# ------------------------------------------------------------------

.equ CSO_MAX_FN,    16
.equ CSO_MAX_CONST, 32
.equ CSO_MAX_VAR,   16          # 6 params + 8 locals + margin

.section .bss
.align 8
CSO_ARCH:       .skip 8         # 0=x86_64, 1=arm64
CSO_SRC_PTR:    .skip 8
CSO_SRC_LEN:    .skip 8
CSO_OUT_PATH:   .skip 8
CSO_CUR_PTR:    .skip 8
CSO_BODY_END:   .skip 8
CSO_TXT_LEN:    .skip 8
CSO_TXT:        .skip 32768
CSO_IMG:        .skip 81920     # 80 KB output .so image

# Consts: 40B each: name[32], val(8)
CSO_CONST_CNT:  .skip 8
CSO_CONSTS:     .skip CSO_MAX_CONST * 40

# Exported funcs: 80B each:
#   +0: name[32], +32: off(8), +40: size(8), +48: param_cnt(8),
#   +56: params_ptr(8), +64: body_ptr(8), +72: body_end(8)
CSO_FN_CNT:     .skip 8
CSO_FNS:        .skip CSO_MAX_FN * 80

# Per-function vars (params + locals): 40B each: name[32], slot(8) (1-based -> offset slot*8)
CSO_VAR_CNT:    .skip 8
CSO_VARS:       .skip CSO_MAX_VAR * 40
CSO_NEXT_SLOT:  .skip 8

CSO_DYNSTR:     .skip 2048
CSO_DYNSTR_LEN: .skip 8
CSO_TMP_NAME:   .skip 64
CSO_SONAME:     .skip 128

.section .rodata
cso_kw_const:   .asciz "const "
cso_kw_pubfn:   .asciz "pub fn "
cso_kw_fn:      .asciz "fn "
cso_kw_let:     .asciz "let "
cso_kw_mut:     .asciz "mut "
cso_kw_ret:     .asciz "return "
cso_kw_ret_sc:  .asciz "return;"
cso_kw_if:      .asciz "if "
cso_kw_else:    .asciz "else"
cso_kw_main:    .asciz "main"
cso_shstrtab:
    .byte 0                     # 0: ""
    .asciz ".text"              # 1
    .asciz ".dynsym"            # 7
    .asciz ".dynstr"            # 15
    .asciz ".hash"              # 23
    .asciz ".dynamic"           # 29
    .asciz ".bss"               # 38
    .asciz ".shstrtab"          # 43
cso_shstrtab_end:

.text

# ------------------------------------------------------------------
# Low-level emit helpers
# ------------------------------------------------------------------
cso_b1:
    mov  rax, qword ptr [CSO_TXT_LEN]
    mov  byte ptr [CSO_TXT + rax], dil
    inc  rax
    mov  qword ptr [CSO_TXT_LEN], rax
    ret

cso_u32:
    mov  rax, qword ptr [CSO_TXT_LEN]
    mov  dword ptr [CSO_TXT + rax], edi
    add  rax, 4
    mov  qword ptr [CSO_TXT_LEN], rax
    ret

cso_u64:
    mov  rax, qword ptr [CSO_TXT_LEN]
    mov  qword ptr [CSO_TXT + rax], rdi
    add  rax, 8
    mov  qword ptr [CSO_TXT_LEN], rax
    ret

cso_skip_ws:
    mov  rax, rdi
.csw_l:
    mov  cl, byte ptr [rax]
    cmp  cl, ' '; je .csw_n
    cmp  cl, 9;   je .csw_n
    cmp  cl, 13;  je .csw_n
    cmp  cl, 10;  je .csw_n
    cmp  cl, '/'; jne .csw_d
    cmp  byte ptr [rax + 1], '/'; jne .csw_d
.csw_cm:
    inc  rax
    mov  cl, byte ptr [rax]
    test cl, cl; jz .csw_d
    cmp  cl, 10; je .csw_n
    jmp  .csw_cm
.csw_n:
    inc  rax; jmp .csw_l
.csw_d:
    ret

cso_parse_id:
    xor  rcx, rcx
.cpi_l:
    mov  dl, byte ptr [rdi + rcx]
    cmp  dl, '_'; je .cpi_ok
    cmp  dl, 'a'; jl .cpi_u
    cmp  dl, 'z'; jle .cpi_ok
.cpi_u:
    cmp  dl, 'A'; jl .cpi_d
    cmp  dl, 'Z'; jle .cpi_ok
.cpi_d:
    cmp  dl, '0'; jl .cpi_end
    cmp  dl, '9'; jle .cpi_ok
    jmp  .cpi_end
.cpi_ok:
    cmp  rcx, 30; jge .cpi_end
    mov  byte ptr [rsi + rcx], dl
    inc  rcx; jmp .cpi_l
.cpi_end:
    mov  byte ptr [rsi + rcx], 0
    lea  rax, [rdi + rcx]
    ret

cso_parse_int:
    xor  rax, rax
    xor  rcx, rcx
.cint_l:
    mov  dl, byte ptr [rdi + rcx]
    cmp  dl, '0'; jl .cint_e
    cmp  dl, '9'; jg .cint_e
    imul rax, rax, 10
    sub  dl, '0'
    movzx r8, dl
    add  rax, r8
    inc  rcx; jmp .cint_l
.cint_e:
    lea  rdi, [rdi + rcx]
    mov  rdx, rcx
    ret

cso_find_var:
    # rdi = name -> rax = slot (>=1) or 0
    push rbx
    xor  rbx, rbx
.cfv_l:
    cmp  rbx, qword ptr [CSO_VAR_CNT]; jge .cfv_no
    imul rcx, rbx, 40
    lea  rsi, [CSO_VARS + rcx]
    push rdi
    call str_eq
    pop  rdi
    test rax, rax; jnz .cfv_hit
    inc  rbx; jmp .cfv_l
.cfv_hit:
    imul rcx, rbx, 40
    mov  rax, qword ptr [CSO_VARS + rcx + 32]
    pop  rbx; ret
.cfv_no:
    xor  rax, rax
    pop  rbx; ret

cso_add_var:
    # rdi = name -> rax = slot
    push rbx
    call cso_find_var
    test rax, rax; jnz .cav_ret
    mov  rbx, qword ptr [CSO_VAR_CNT]
    cmp  rbx, CSO_MAX_VAR; jge .cav_err
    imul rcx, rbx, 40
    lea  r8, [CSO_VARS + rcx]
    xor  r9, r9
.cav_cp:
    mov  dl, byte ptr [rdi + r9]
    mov  byte ptr [r8 + r9], dl
    test dl, dl; jz .cav_sv
    inc  r9; jmp .cav_cp
.cav_sv:
    mov  rax, qword ptr [CSO_NEXT_SLOT]
    mov  qword ptr [r8 + 32], rax
    inc  qword ptr [CSO_NEXT_SLOT]
    inc  qword ptr [CSO_VAR_CNT]
    jmp  .cav_ret
.cav_err:
    mov  rax, 1
.cav_ret:
    pop  rbx; ret

cso_find_const:
    # rdi = name -> rax = val, rdx = 1 if found else 0
    push rbx
    xor  rbx, rbx
.cfc_l:
    cmp  rbx, qword ptr [CSO_CONST_CNT]; jge .cfc_no
    imul rcx, rbx, 40
    lea  rsi, [CSO_CONSTS + rcx]
    push rdi
    call str_eq
    pop  rdi
    test rax, rax; jnz .cfc_hit
    inc  rbx; jmp .cfc_l
.cfc_hit:
    imul rcx, rbx, 40
    mov  rax, qword ptr [CSO_CONSTS + rcx + 32]
    mov  rdx, 1
    pop  rbx; ret
.cfc_no:
    xor  rax, rax; xor rdx, rdx
    pop  rbx; ret

cso_elf_hash:
    xor  eax, eax
.chh_l:
    movzx ecx, byte ptr [rdi]
    test ecx, ecx; jz .chh_d
    shl  eax, 4
    add  eax, ecx
    mov  edx, eax
    and  edx, 0xf0000000
    jz   .chh_ng
    mov  r8d, edx; shr r8d, 24; xor eax, r8d
.chh_ng:
    not  edx; and eax, edx
    inc  rdi; jmp .chh_l
.chh_d:
    ret

# Copy basename of rdi into CSO_SONAME
cso_extract_soname:
    mov  rsi, rdi
    mov  r8, rdi
.ces_l:
    mov  al, byte ptr [rsi]
    test al, al; jz .ces_cp
    cmp  al, '/'; jne .ces_n
    lea  r8, [rsi + 1]
.ces_n:
    inc  rsi; jmp .ces_l
.ces_cp:
    xor  rcx, rcx
.ces_c:
    cmp  rcx, 120; jge .ces_z
    mov  al, byte ptr [r8 + rcx]
    mov  byte ptr [CSO_SONAME + rcx], al
    test al, al; jz .ces_d
    inc  rcx; jmp .ces_c
.ces_z:
    mov  byte ptr [CSO_SONAME + rcx], 0
.ces_d:
    ret

# Find matching '}' starting at rdi (positioned right after '{')
cso_find_close_brace:
    mov  rax, rdi
    mov  rcx, 1
.cfb_l:
    mov  dl, byte ptr [rax]
    test dl, dl; jz .cfb_d
    cmp  dl, '{'; jne .cfb_rb
    inc  rcx; jmp .cfb_n
.cfb_rb:
    cmp  dl, '}'; jne .cfb_n
    dec  rcx
    test rcx, rcx; jz .cfb_d
.cfb_n:
    inc  rax; jmp .cfb_l
.cfb_d:
    ret

# ------------------------------------------------------------------
# Arch-neutral IR emission helpers (branch on CSO_ARCH)
# Accumulator: x86-64=rax, ARM64=x0
# Stack push/pop: x86-64=push/pop, ARM64=str [sp,#-16]!/ldr [sp],#16
# ------------------------------------------------------------------
cso_emit_imm:
    # rdi = 64-bit signed immediate
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cei_a64
    push rdi
    mov  dil, 0x48; call cso_b1
    mov  dil, 0xb8; call cso_b1
    pop  rdi; call cso_u64
    ret
.cei_a64:
    push rdi
    # movz x0, #(imm & 0xffff)
    mov  eax, edi; and eax, 0xffff; shl eax, 5; or eax, 0xd2800000
    mov  edi, eax; call cso_u32
    mov  rax, qword ptr [rsp]; shr rax, 16; and eax, 0xffff
    test eax, eax; jz .cei_32
    shl  eax, 5; or eax, 0xf2a00000; mov edi, eax; call cso_u32
.cei_32:
    mov  rax, qword ptr [rsp]; shr rax, 32; and eax, 0xffff
    test eax, eax; jz .cei_48
    shl  eax, 5; or eax, 0xf2c00000; mov edi, eax; call cso_u32
.cei_48:
    mov  rax, qword ptr [rsp]; shr rax, 48; and eax, 0xffff
    test eax, eax; jz .cei_dn
    shl  eax, 5; or eax, 0xf2e00000; mov edi, eax; call cso_u32
.cei_dn:
    pop  rdi
    ret

cso_emit_load_slot:
    # rdi = slot (1-based)
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cls_a64
    # x86-64: mov rax, [rbp - slot*8] => 48 8b 45 (-slot*8)
    push rdi
    mov  dil, 0x48; call cso_b1
    mov  dil, 0x8b; call cso_b1
    mov  dil, 0x45; call cso_b1
    pop  rax
    imul eax, eax, -8
    mov  edi, eax; call cso_b1
    ret
.cls_a64:
    # AArch64: ldr x0, [x29, #(slot*8)] => 0xf94003a0 | (slot << 10)
    mov  eax, edi
    shl  eax, 10
    or   eax, 0xf94003a0
    mov  edi, eax; call cso_u32
    ret

cso_emit_store_slot:
    # rdi = slot (1-based)
    cmp  qword ptr [CSO_ARCH], 0
    jne  .css_a64
    push rdi
    mov  dil, 0x48; call cso_b1
    mov  dil, 0x89; call cso_b1
    mov  dil, 0x45; call cso_b1
    pop  rax
    imul eax, eax, -8
    mov  edi, eax; call cso_b1
    ret
.css_a64:
    mov  eax, edi
    shl  eax, 10
    or   eax, 0xf90003a0
    mov  edi, eax; call cso_u32
    ret

cso_emit_push_acc:
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cpa_a64
    mov  dil, 0x50; jmp cso_b1
.cpa_a64:
    mov  edi, 0xf81f0fe0; jmp cso_u32

cso_emit_pop_lhs:
    # pop lhs into x86:rcx / a64:x1 (acc holds rhs)
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cpl_a64
    mov  dil, 0x59; jmp cso_b1
.cpl_a64:
    mov  edi, 0xf84107e1; jmp cso_u32

cso_emit_neg:
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cng_a64
    mov  dil, 0x48; call cso_b1
    mov  dil, 0xf7; call cso_b1
    mov  dil, 0xd8; jmp cso_b1
.cng_a64:
    mov  edi, 0xcb0003e0; jmp cso_u32

cso_emit_binop:
    # dil = op: '+', '-', '*', '/', '%', '=', '!', '<', 'l'(<=), '>', 'g'(>=)
    push rdi
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cbo_a64
    # x86-64: rcx = lhs, rax = rhs -> result in rax
    pop  rax
    cmp  al, '+'; je .x_add
    cmp  al, '-'; je .x_sub
    cmp  al, '*'; je .x_mul
    cmp  al, '/'; je .x_div
    cmp  al, '%'; je .x_mod
    # Comparisons: cmp rcx, rax; setCC al; movzx rax, al
    push rax
    mov  dil, 0x48; call cso_b1; mov dil, 0x39; call cso_b1; mov dil, 0xc1; call cso_b1
    mov  dil, 0x0f; call cso_b1
    pop  rax
    mov  dl, 0x94
    cmp  al, '='; je .x_set
    mov  dl, 0x95
    cmp  al, '!'; je .x_set
    mov  dl, 0x9c
    cmp  al, '<'; je .x_set
    mov  dl, 0x9e
    cmp  al, 'l'; je .x_set
    mov  dl, 0x9f
    cmp  al, '>'; je .x_set
    mov  dl, 0x9d
.x_set:
    mov  dil, dl; call cso_b1; mov dil, 0xc0; call cso_b1
    mov  dil, 0x48; call cso_b1; mov dil, 0x0f; call cso_b1; mov dil, 0xb6; call cso_b1; mov dil, 0xc0; jmp cso_b1
.x_add:
    mov dil, 0x48; call cso_b1; mov dil, 0x01; call cso_b1; mov dil, 0xc8; jmp cso_b1
.x_sub:
    mov dil, 0x48; call cso_b1; mov dil, 0x29; call cso_b1; mov dil, 0xc1; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0x89; call cso_b1; mov dil, 0xc8; jmp cso_b1
.x_mul:
    mov dil, 0x48; call cso_b1; mov dil, 0x0f; call cso_b1; mov dil, 0xaf; call cso_b1; mov dil, 0xc1; jmp cso_b1
.x_div:
    # xchg rax, rcx; cqo; idiv rcx
    mov dil, 0x48; call cso_b1; mov dil, 0x91; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0x99; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0xf7; call cso_b1; mov dil, 0xf9; jmp cso_b1
.x_mod:
    mov dil, 0x48; call cso_b1; mov dil, 0x91; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0x99; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0xf7; call cso_b1; mov dil, 0xf9; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0x89; call cso_b1; mov dil, 0xd0; jmp cso_b1

.cbo_a64:
    # AArch64: x1 = lhs, x0 = rhs -> result in x0
    pop  rax
    cmp  al, '+'; je .a_add
    cmp  al, '-'; je .a_sub
    cmp  al, '*'; je .a_mul
    cmp  al, '/'; je .a_div
    cmp  al, '%'; je .a_mod
    push rax
    mov  edi, 0xeb00003f; call cso_u32           # cmp x1, x0
    pop  rax
    mov  edi, 0x9a9f17e0; cmp al, '='; je .a_emit
    mov  edi, 0x9a9f07e0; cmp al, '!'; je .a_emit
    mov  edi, 0x9a9fa7e0; cmp al, '<'; je .a_emit
    mov  edi, 0x9a9fc7e0; cmp al, 'l'; je .a_emit
    mov  edi, 0x9a9fd7e0; cmp al, '>'; je .a_emit
    mov  edi, 0x9a9fb7e0                         # ge
.a_emit:
    jmp  cso_u32
.a_add: mov edi, 0x8b000020; jmp cso_u32
.a_sub: mov edi, 0xcb000020; jmp cso_u32
.a_mul: mov edi, 0x9b007c20; jmp cso_u32
.a_div: mov edi, 0x9ac00c20; jmp cso_u32
.a_mod:
    mov  edi, 0x9ac00c22; call cso_u32           # sdiv x2, x1, x0
    mov  edi, 0x9b008440; jmp cso_u32            # msub x0, x2, x0, x1

cso_emit_prologue:
    # rdi = param_cnt (0..6)
    push rdi
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cep_a64
    # x86-64: push rbp; mov rbp, rsp; sub rsp, 128
    mov dil, 0x55; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0x89; call cso_b1; mov dil, 0xe5; call cso_b1
    mov dil, 0x48; call cso_b1; mov dil, 0x81; call cso_b1; mov dil, 0xec; call cso_b1
    mov edi, 128; call cso_u32
    # Save params rdi, rsi, rdx, rcx, r8, r9 into [rbp-8 .. rbp-48]
    pop  rcx
    cmp  rcx, 1; jl .cep_xd
    mov edi, 0xf87d8948; call cso_u32            # mov [rbp-8], rdi
    cmp  rcx, 2; jl .cep_xd
    mov edi, 0xf0758948; call cso_u32            # mov [rbp-16], rsi
    cmp  rcx, 3; jl .cep_xd
    mov edi, 0xe8558948; call cso_u32            # mov [rbp-24], rdx
    cmp  rcx, 4; jl .cep_xd
    mov edi, 0xe04d8948; call cso_u32            # mov [rbp-32], rcx
    cmp  rcx, 5; jl .cep_xd
    mov edi, 0xd845894c; call cso_u32            # mov [rbp-40], r8
    cmp  rcx, 6; jl .cep_xd
    mov edi, 0xd04d894c; call cso_u32            # mov [rbp-48], r9
.cep_xd:
    ret
.cep_a64:
    # AArch64: stp x29, x30, [sp, #-144]!; mov x29, sp
    mov  edi, 0xa9b77bfd; call cso_u32
    mov  edi, 0x910003fd; call cso_u32
    # Save x0..x5 into [x29 + 16 .. 56] (slots 2..7!)
    pop  rcx
    xor  r9, r9
.cep_al:
    cmp  r9, rcx; jge .cep_ad
    cmp  r9, 6; jge .cep_ad
    lea  rax, [r9 + 2]
    shl  eax, 10
    or   eax, 0xf90003a0
    or   eax, r9d
    mov  edi, eax; call cso_u32
    inc  r9; jmp .cep_al
.cep_ad:
    ret

cso_emit_epilogue:
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cepi_a64
    mov  dil, 0xc9; call cso_b1                  # leave
    mov  dil, 0xc3; jmp cso_b1                   # ret
.cepi_a64:
    mov  edi, 0x910003bf; call cso_u32           # mov sp, x29
    mov  edi, 0xa8c97bfd; call cso_u32           # ldp x29, x30, [sp], #144
    mov  edi, 0xd65f03c0; jmp cso_u32            # ret

# ------------------------------------------------------------------
# Recursive-descent expression parser (reads/advances CSO_CUR_PTR)
# ------------------------------------------------------------------
cso_expr_primary:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    mov  qword ptr [CSO_CUR_PTR], rax
    mov  cl, byte ptr [rax]
    cmp  cl, '-'; jne .cp_lp
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
    call cso_expr_primary
    jmp  cso_emit_neg
.cp_lp:
    cmp  cl, '('; jne .cp_num
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
    call cso_expr_cmp
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    cmp  byte ptr [rax], ')'; jne .cp_lpd
    inc  rax
.cp_lpd:
    mov  qword ptr [CSO_CUR_PTR], rax
    ret
.cp_num:
    cmp  cl, '0'; jl .cp_id
    cmp  cl, '9'; jg .cp_id
    mov  rdi, rax; call cso_parse_int
    mov  qword ptr [CSO_CUR_PTR], rdi
    mov  rdi, rax; jmp cso_emit_imm
.cp_id:
    mov  rdi, rax; lea rsi, [CSO_TMP_NAME]; call cso_parse_id
    mov  qword ptr [CSO_CUR_PTR], rax
    lea  rdi, [CSO_TMP_NAME]; call cso_find_var
    test rax, rax; jz .cp_const
    mov  rdi, rax; jmp cso_emit_load_slot
.cp_const:
    lea  rdi, [CSO_TMP_NAME]; call cso_find_const
    test rdx, rdx; jz .cp_zero
    mov  rdi, rax; jmp cso_emit_imm
.cp_zero:
    xor  rdi, rdi; jmp cso_emit_imm

cso_expr_mul:
    call cso_expr_primary
.cm_l:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    mov  cl, byte ptr [rax]
    cmp  cl, '*'; je .cm_op
    cmp  cl, '/'; je .cm_op
    cmp  cl, '%'; je .cm_op
    mov  qword ptr [CSO_CUR_PTR], rax; ret
.cm_op:
    push rcx
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
    call cso_emit_push_acc
    call cso_expr_primary
    call cso_emit_pop_lhs
    pop  rdi
    call cso_emit_binop
    jmp  .cm_l

cso_expr_add:
    call cso_expr_mul
.ca_l:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    mov  cl, byte ptr [rax]
    cmp  cl, '+'; je .ca_op
    cmp  cl, '-'; je .ca_op
    mov  qword ptr [CSO_CUR_PTR], rax; ret
.ca_op:
    push rcx
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
    call cso_emit_push_acc
    call cso_expr_mul
    call cso_emit_pop_lhs
    pop  rdi
    call cso_emit_binop
    jmp  .ca_l

cso_expr_cmp:
    call cso_expr_add
.cc_l:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    mov  cl, byte ptr [rax]
    mov  dl, byte ptr [rax + 1]
    cmp  cl, '='; jne .cc_ne
    cmp  dl, '='; jne .cc_ret
    mov  r8, '='; add rax, 2; jmp .cc_op
.cc_ne:
    cmp  cl, '!'; jne .cc_lt
    cmp  dl, '='; jne .cc_ret
    mov  r8, '!'; add rax, 2; jmp .cc_op
.cc_lt:
    cmp  cl, '<'; jne .cc_gt
    cmp  dl, '='; jne .cc_lt1
    mov  r8, 'l'; add rax, 2; jmp .cc_op
.cc_lt1:
    mov  r8, '<'; inc rax; jmp .cc_op
.cc_gt:
    cmp  cl, '>'; jne .cc_ret
    cmp  dl, '='; jne .cc_gt1
    mov  r8, 'g'; add rax, 2; jmp .cc_op
.cc_gt1:
    mov  r8, '>'; inc rax; jmp .cc_op
.cc_op:
    push r8
    mov  qword ptr [CSO_CUR_PTR], rax
    call cso_emit_push_acc
    call cso_expr_add
    call cso_emit_pop_lhs
    pop  rdi
    call cso_emit_binop
    jmp  .cc_l
.cc_ret:
    mov  qword ptr [CSO_CUR_PTR], rax; ret

# ------------------------------------------------------------------
# Compile statements in [CSO_CUR_PTR .. r15]
# ------------------------------------------------------------------
cso_compile_block:
    push rbx; push r12; push r15
    mov  r15, rdi                   # block end ptr
.cb_l:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    mov  qword ptr [CSO_CUR_PTR], rax
    cmp  rax, r15; jge .cb_done
    mov  cl, byte ptr [rax]
    cmp  cl, '}'; je .cb_done
    cmp  cl, ';'; jne .cb_ret
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax; jmp .cb_l

.cb_ret:
    mov  rdi, rax; lea rsi, [cso_kw_ret]; call str_starts_with
    test rax, rax; jz .cb_ret_sc
    add  qword ptr [CSO_CUR_PTR], 7
    call cso_expr_cmp
    call cso_emit_epilogue
    jmp  .cb_skip_semi
.cb_ret_sc:
    mov  rdi, qword ptr [CSO_CUR_PTR]; lea rsi, [cso_kw_ret_sc]; call str_starts_with
    test rax, rax; jz .cb_let
    add  qword ptr [CSO_CUR_PTR], 7
    xor  rdi, rdi; call cso_emit_imm
    call cso_emit_epilogue
    jmp  .cb_l

.cb_let:
    mov  rdi, qword ptr [CSO_CUR_PTR]; lea rsi, [cso_kw_let]; call str_starts_with
    test rax, rax; jz .cb_if
    add  qword ptr [CSO_CUR_PTR], 4
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws; mov qword ptr [CSO_CUR_PTR], rax
    mov  rdi, rax; lea rsi, [cso_kw_mut]; call str_starts_with
    test rax, rax; jz .cb_lnm
    add  qword ptr [CSO_CUR_PTR], 4
.cb_lnm:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    mov  rdi, rax; lea rsi, [CSO_TMP_NAME]; call cso_parse_id
    mov  qword ptr [CSO_CUR_PTR], rax
    lea  rdi, [CSO_TMP_NAME]; call cso_add_var
    push rax
.cb_leq:
    mov  rax, qword ptr [CSO_CUR_PTR]
    cmp  byte ptr [rax], '='; je .cb_lgo
    cmp  rax, r15; jge .cb_lpop
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax; jmp .cb_leq
.cb_lgo:
    inc  qword ptr [CSO_CUR_PTR]
    call cso_expr_cmp
    pop  rdi; call cso_emit_store_slot
    jmp  .cb_skip_semi
.cb_lpop:
    pop  rax; jmp .cb_l

.cb_if:
    mov  rdi, qword ptr [CSO_CUR_PTR]; lea rsi, [cso_kw_if]; call str_starts_with
    test rax, rax; jz .cb_assign
    add  qword ptr [CSO_CUR_PTR], 3
    call cso_expr_cmp
    # Emit conditional jump over then-block
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cif_a64
    # x86-64: test rax, rax; jz rel32 (placeholder)
    mov dil, 0x48; call cso_b1; mov dil, 0x85; call cso_b1; mov dil, 0xc0; call cso_b1
    mov dil, 0x0f; call cso_b1; mov dil, 0x84; call cso_b1
    mov rbx, qword ptr [CSO_TXT_LEN]    # patch off of rel32
    xor edi, edi; call cso_u32
    jmp .cif_body
.cif_a64:
    # AArch64: cbz x0, rel19 (placeholder)
    mov rbx, qword ptr [CSO_TXT_LEN]
    mov edi, 0xb4000000; call cso_u32
.cif_body:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws
    cmp  byte ptr [rax], '{'; jne .cb_l
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
    mov  rdi, rax; call cso_find_close_brace
    mov  r12, rax                       # end of then-block '}'
    push rbx; push r12
    mov  rdi, r12; call cso_compile_block
    pop  r12; pop rbx
    lea  rax, [r12 + 1]; mov qword ptr [CSO_CUR_PTR], rax

    # Check optional `else { ... }`
    mov  rdi, rax; call cso_skip_ws
    mov  rdi, rax; lea rsi, [cso_kw_else]; call str_starts_with
    test rax, rax; jz .cif_patch_noelse
    # Emit unconditional jump over else-block
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cel_a64
    mov dil, 0xe9; call cso_b1
    mov r12, qword ptr [CSO_TXT_LEN]    # else skip rel32 patch off
    xor edi, edi; call cso_u32
    jmp .cel_p1
.cel_a64:
    mov r12, qword ptr [CSO_TXT_LEN]
    mov edi, 0x14000000; call cso_u32
.cel_p1:
    # Patch if-false jump to here
    mov  rcx, qword ptr [CSO_TXT_LEN]
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cel_p1_a
    mov  rax, rcx; sub rax, rbx; sub rax, 4
    mov  dword ptr [CSO_TXT + rbx], eax
    jmp  .cel_go
.cel_p1_a:
    mov  rax, rcx; sub rax, rbx; sar rax, 2; and eax, 0x7ffff; shl eax, 5
    or   dword ptr [CSO_TXT + rbx], eax
.cel_go:
    mov  rdi, qword ptr [CSO_CUR_PTR]; call cso_skip_ws; add rax, 4
    mov  rdi, rax; call cso_skip_ws
    cmp  byte ptr [rax], '{'; jne .cel_p2
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
    mov  rdi, rax; call cso_find_close_brace
    push r12; push rax
    mov  rdi, rax; call cso_compile_block
    pop  rax; pop r12
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
.cel_p2:
    mov  rcx, qword ptr [CSO_TXT_LEN]
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cel_p2_a
    mov  rax, rcx; sub rax, r12; sub rax, 4
    mov  dword ptr [CSO_TXT + r12], eax
    jmp  .cb_l
.cel_p2_a:
    mov  rax, rcx; sub rax, r12; sar rax, 2; and eax, 0x3ffffff
    or   dword ptr [CSO_TXT + r12], eax
    jmp  .cb_l

.cif_patch_noelse:
    mov  rcx, qword ptr [CSO_TXT_LEN]
    cmp  qword ptr [CSO_ARCH], 0
    jne  .cpn_a
    mov  rax, rcx; sub rax, rbx; sub rax, 4
    mov  dword ptr [CSO_TXT + rbx], eax
    jmp  .cb_l
.cpn_a:
    mov  rax, rcx; sub rax, rbx; sar rax, 2; and eax, 0x7ffff; shl eax, 5
    or   dword ptr [CSO_TXT + rbx], eax
    jmp  .cb_l

.cb_assign:
    # Assignment `var = expr;`
    mov  rdi, qword ptr [CSO_CUR_PTR]; lea rsi, [CSO_TMP_NAME]; call cso_parse_id
    mov  qword ptr [CSO_CUR_PTR], rax
    mov  rdi, rax; call cso_skip_ws
    cmp  byte ptr [rax], '='; jne .cb_skip_semi
    inc  rax; mov qword ptr [CSO_CUR_PTR], rax
    lea  rdi, [CSO_TMP_NAME]; call cso_find_var
    test rax, rax; jz .cb_skip_semi
    push rax
    call cso_expr_cmp
    pop  rdi; call cso_emit_store_slot

.cb_skip_semi:
    mov  rax, qword ptr [CSO_CUR_PTR]
.css_lp:
    cmp  rax, r15; jge .cb_done
    mov  cl, byte ptr [rax]
    inc  rax
    cmp  cl, ';'; je .css_ok
    cmp  cl, 10;  je .css_ok
    jmp  .css_lp
.css_ok:
    mov  qword ptr [CSO_CUR_PTR], rax
    jmp  .cb_l

.cb_done:
    pop  r15; pop r12; pop rbx; ret

# ------------------------------------------------------------------
# Main entrypoint:
#   compile_ax_custom_so(rdi=src_buf, rsi=src_len, rdx=out_path, rcx=arch)
#   arch: 0 = x86-64 (EM_X86_64=62), 1 = ARM64 (EM_AARCH64=183)
# ------------------------------------------------------------------
.global compile_ax_custom_so
compile_ax_custom_so:
    push rbp; mov rbp, rsp
    push rbx; push r12; push r13; push r14; push r15

    mov  qword ptr [CSO_SRC_PTR], rdi
    mov  qword ptr [CSO_SRC_LEN], rsi
    mov  qword ptr [CSO_OUT_PATH], rdx
    mov  qword ptr [CSO_ARCH], rcx
    mov  qword ptr [CSO_TXT_LEN], 0
    mov  qword ptr [CSO_CONST_CNT], 0
    mov  qword ptr [CSO_FN_CNT], 0

    mov  rdi, rdx
    call cso_extract_soname

    # Pass 1: collect top-level `const NAME ... = <int>`
    mov  r12, qword ptr [CSO_SRC_PTR]
    mov  r13, r12; add r13, qword ptr [CSO_SRC_LEN]
    mov  r14, r12
.p1_l:
    cmp  r14, r13; jge .p1_done
    mov  rdi, r14; lea rsi, [cso_kw_const]; call str_starts_with
    test rax, rax; jz .p1_nl
    add  r14, 6
    mov  rdi, r14; lea rsi, [CSO_TMP_NAME]; call cso_parse_id
    mov  r14, rax
.p1_eq:
    cmp  r14, r13; jge .p1_done
    mov  al, byte ptr [r14]
    cmp  al, 10; je .p1_nl
    cmp  al, '='; je .p1_val
    inc  r14; jmp .p1_eq
.p1_val:
    inc  r14; mov rdi, r14; call cso_skip_ws
    mov  rdi, rax; call cso_parse_int
    test rdx, rdx; jz .p1_nl
    mov  rcx, qword ptr [CSO_CONST_CNT]
    cmp  rcx, CSO_MAX_CONST; jge .p1_nl
    imul r8, rcx, 40; lea r8, [CSO_CONSTS + r8]
    xor  r9, r9
.p1_cp:
    mov  dl, byte ptr [CSO_TMP_NAME + r9]
    mov  byte ptr [r8 + r9], dl
    test dl, dl; jz .p1_sv
    inc  r9; jmp .p1_cp
.p1_sv:
    mov  qword ptr [r8 + 32], rax
    inc  qword ptr [CSO_CONST_CNT]
.p1_nl:
    cmp  r14, r13; jge .p1_done
    mov  al, byte ptr [r14]; inc r14
    cmp  al, 10; jne .p1_nl
    jmp  .p1_l
.p1_done:

    # Pass 2: collect exported functions (`pub fn`, fallback to all non-main `fn`)
    xor  r15, r15                   # 0 = scan pub fn, 1 = fallback fn
.p2_pass:
    mov  r14, qword ptr [CSO_SRC_PTR]
.p2_l:
    cmp  r14, r13; jge .p2_end
    mov  rdi, r14; call cso_skip_ws; mov r14, rax
    cmp  r14, r13; jge .p2_end
    test r15, r15; jnz .p2_any
    mov  rdi, r14; lea rsi, [cso_kw_pubfn]; call str_starts_with
    test rax, rax; jz .p2_nl
    add  r14, 7; jmp .p2_got
.p2_any:
    mov  rdi, r14; lea rsi, [cso_kw_fn]; call str_starts_with
    test rax, rax; jz .p2_nl
    add  r14, 3
.p2_got:
    mov  rdi, r14; lea rsi, [CSO_TMP_NAME]; call cso_parse_id
    mov  r14, rax
    # Skip main in fallback mode
    test r15, r15; jz .p2_add
    lea  rdi, [CSO_TMP_NAME]; lea rsi, [cso_kw_main]; call str_eq
    test rax, rax; jnz .p2_nl
.p2_add:
    mov  rcx, qword ptr [CSO_FN_CNT]
    cmp  rcx, CSO_MAX_FN; jge .p2_end
    imul rbx, rcx, 80; lea rbx, [CSO_FNS + rbx]
    xor  r9, r9
.p2_ncp:
    mov  dl, byte ptr [CSO_TMP_NAME + r9]
    mov  byte ptr [rbx + r9], dl
    test dl, dl; jz .p2_pr
    inc  r9; jmp .p2_ncp
.p2_pr:
    # Find '('
    cmp  r14, r13; jge .p2_nl
    cmp  byte ptr [r14], '('; je .p2_par
    inc  r14; jmp .p2_pr
.p2_par:
    inc  r14; mov qword ptr [rbx + 56], r14
    # Find '{'
.p2_ob:
    cmp  r14, r13; jge .p2_nl
    cmp  byte ptr [r14], '{'; je .p2_body
    inc  r14; jmp .p2_ob
.p2_body:
    inc  r14; mov qword ptr [rbx + 64], r14
    mov  rdi, r14; call cso_find_close_brace
    mov  qword ptr [rbx + 72], rax
    inc  qword ptr [CSO_FN_CNT]
    lea  r14, [rax + 1]
    jmp  .p2_l
.p2_nl:
    cmp  r14, r13; jge .p2_end
    mov  al, byte ptr [r14]; inc r14
    cmp  al, 10; jne .p2_nl
    jmp  .p2_l
.p2_end:
    cmp  qword ptr [CSO_FN_CNT], 0
    jne  .p3_compile
    test r15, r15; jnz .cso_err
    mov  r15, 1; jmp .p2_pass

    # Pass 3: compile each function to native machine code
.p3_compile:
    xor  r12, r12
.p3_l:
    cmp  r12, qword ptr [CSO_FN_CNT]; jge .p4_emit_elf
    imul rbx, r12, 80; lea rbx, [CSO_FNS + rbx]
    # Align ARM64 functions to 4 bytes (already 4B aligned)
    mov  rax, qword ptr [CSO_TXT_LEN]
    mov  qword ptr [rbx + 32], rax  # fn_off

    # Reset per-fn var table; x86-64 slots start at 1, ARM64 slots start at 2 (x29+16)
    mov  qword ptr [CSO_VAR_CNT], 0
    mov  qword ptr [CSO_NEXT_SLOT], 1
    cmp  qword ptr [CSO_ARCH], 0; je .p3_pars
    mov  qword ptr [CSO_NEXT_SLOT], 2
.p3_pars:
    # Parse param names up to ')'
    mov  r14, qword ptr [rbx + 56]
    xor  r15, r15                   # param_cnt
.p3_pl:
    mov  rdi, r14; call cso_skip_ws; mov r14, rax
    cmp  byte ptr [r14], ')'; je .p3_pd
    cmp  byte ptr [r14], 0;   je .p3_pd
    mov  rdi, r14; lea rsi, [CSO_TMP_NAME]; call cso_parse_id
    mov  r14, rax
    cmp  byte ptr [CSO_TMP_NAME], 0; je .p3_pskp
    lea  rdi, [CSO_TMP_NAME]; call cso_add_var
    inc  r15
.p3_pskp:
    mov  al, byte ptr [r14]
    cmp  al, ','; je .p3_pnxt
    cmp  al, ')'; je .p3_pd
    test al, al;  jz .p3_pd
    inc  r14; jmp .p3_pskp
.p3_pnxt:
    inc  r14; jmp .p3_pl
.p3_pd:
    mov  qword ptr [rbx + 48], r15
    mov  rdi, r15; call cso_emit_prologue

    mov  rax, qword ptr [rbx + 64]; mov qword ptr [CSO_CUR_PTR], rax
    mov  rdi, qword ptr [rbx + 72]; call cso_compile_block

    # Fallback return 0 epilogue in case function falls through
    xor  rdi, rdi; call cso_emit_imm
    call cso_emit_epilogue

    mov  rax, qword ptr [CSO_TXT_LEN]
    sub  rax, qword ptr [rbx + 32]
    mov  qword ptr [rbx + 40], rax  # fn_size
    inc  r12; jmp .p3_l

    # Pass 4: build strict W^X 0x10000-aligned ET_DYN ELF64 .so
.p4_emit_elf:
    lea  rdi, [CSO_IMG]; mov rsi, 0x10800; call mem_zero

    # Copy .text at 0x1000
    mov  r13, qword ptr [CSO_TXT_LEN]
    xor  rcx, rcx
.p4_ct:
    cmp  rcx, r13; jge .p4_ds
    mov  al, byte ptr [CSO_TXT + rcx]
    mov  byte ptr [CSO_IMG + 0x1000 + rcx], al
    inc  rcx; jmp .p4_ct

.p4_ds:
    # Build .dynstr at 0x0400: "\0<soname>\0<fn0>\0<fn1>\0..." (up to 2KB, zero overlap with .dynsym!)
    mov  byte ptr [CSO_IMG + 0x0400], 0
    mov  r14, 1                     # dynstr cursor
    lea  rsi, [CSO_SONAME]
.p4_son:
    mov  al, byte ptr [rsi]
    mov  byte ptr [CSO_IMG + 0x0400 + r14], al
    inc  r14; inc rsi
    test al, al; jnz .p4_son

    # Populate .dynsym at 0x0200 (1 + FN_CNT entries x 24B, max 17*24 = 408B < 0x200!)
    xor  r12, r12
.p4_sym:
    cmp  r12, qword ptr [CSO_FN_CNT]; jge .p4_hash
    imul rbx, r12, 80; lea rbx, [CSO_FNS + rbx]
    lea  r8, [r12 + 1]
    imul r8, r8, 24
    # st_name = r14
    mov  dword ptr [CSO_IMG + 0x0200 + r8 + 0], r14d
    mov  byte  ptr [CSO_IMG + 0x0200 + r8 + 4], 0x12    # STB_GLOBAL | STT_FUNC
    mov  word  ptr [CSO_IMG + 0x0200 + r8 + 6], 1       # shndx = .text
    mov  rax, qword ptr [rbx + 32]; add rax, 0x1000
    mov  qword ptr [CSO_IMG + 0x0200 + r8 + 8], rax     # st_value
    mov  rax, qword ptr [rbx + 40]
    mov  qword ptr [CSO_IMG + 0x0200 + r8 + 16], rax    # st_size
    # Append fn name to .dynstr
    mov  rsi, rbx
.p4_fnc:
    mov  al, byte ptr [rsi]
    mov  byte ptr [CSO_IMG + 0x0400 + r14], al
    inc  r14; inc rsi
    test al, al; jnz .p4_fnc
    inc  r12; jmp .p4_sym

.p4_hash:
    # SysV .hash at 0x0C00: nbucket=7, nchain=1+FN_CNT
    mov  r15, qword ptr [CSO_FN_CNT]; inc r15           # nchain
    mov  dword ptr [CSO_IMG + 0x0C00 + 0], 7            # nbucket
    mov  dword ptr [CSO_IMG + 0x0C00 + 4], r15d         # nchain
    mov  rbx, 1
.p4_hl:
    cmp  rbx, r15; jge .p4_dyn
    imul rax, rbx, 24
    mov  ecx, dword ptr [CSO_IMG + 0x0200 + rax]
    lea  rdi, [CSO_IMG + 0x0400 + rcx]
    call cso_elf_hash
    xor  edx, edx; mov ecx, 7; div ecx                  # edx = bucket (0..6)
    mov  r8d, dword ptr [CSO_IMG + 0x0C00 + 8 + rdx*4]
    mov  dword ptr [CSO_IMG + 0x0C00 + 8 + rdx*4], ebx
    mov  dword ptr [CSO_IMG + 0x0C00 + 36 + rbx*4], r8d # 8 + 7*4 = 36
    inc  rbx; jmp .p4_hl

.p4_dyn:
    # .dynamic at 0x10000 (RW PT_LOAD[1])
    mov  qword ptr [CSO_IMG + 0x10000 + 0],  4;  mov qword ptr [CSO_IMG + 0x10000 + 8],  0x0C00 # DT_HASH
    mov  qword ptr [CSO_IMG + 0x10000 + 16], 5;  mov qword ptr [CSO_IMG + 0x10000 + 24], 0x0400 # DT_STRTAB
    mov  qword ptr [CSO_IMG + 0x10000 + 32], 6;  mov qword ptr [CSO_IMG + 0x10000 + 40], 0x0200 # DT_SYMTAB
    mov  qword ptr [CSO_IMG + 0x10000 + 48], 10; mov qword ptr [CSO_IMG + 0x10000 + 56], r14    # DT_STRSZ
    mov  qword ptr [CSO_IMG + 0x10000 + 64], 11; mov qword ptr [CSO_IMG + 0x10000 + 72], 24     # DT_SYMENT
    mov  qword ptr [CSO_IMG + 0x10000 + 80], 14; mov qword ptr [CSO_IMG + 0x10000 + 88], 1      # DT_SONAME

    # .shstrtab at 0x10400
    lea  rsi, [cso_shstrtab]; lea r8, [cso_shstrtab_end]; sub r8, rsi
    xor  rcx, rcx
.p4_shs:
    cmp  rcx, r8; jge .p4_hdr
    mov  al, byte ptr [rsi + rcx]
    mov  byte ptr [CSO_IMG + 0x10400 + rcx], al
    inc  rcx; jmp .p4_shs

.p4_hdr:
    mov  dword ptr [CSO_IMG + 0],  0x464c457f
    mov  byte  ptr [CSO_IMG + 4],  2
    mov  byte  ptr [CSO_IMG + 5],  1
    mov  byte  ptr [CSO_IMG + 6],  1
    mov  word  ptr [CSO_IMG + 16], 3                    # ET_DYN
    mov  ax, 62                                         # EM_X86_64
    cmp  qword ptr [CSO_ARCH], 0; je .p4_mach
    mov  ax, 183                                        # EM_AARCH64
.p4_mach:
    mov  word  ptr [CSO_IMG + 18], ax
    mov  dword ptr [CSO_IMG + 20], 1
    mov  qword ptr [CSO_IMG + 24], 0x1000
    mov  qword ptr [CSO_IMG + 32], 64
    mov  qword ptr [CSO_IMG + 40], 0x10500
    mov  word  ptr [CSO_IMG + 52], 64
    mov  word  ptr [CSO_IMG + 54], 56
    mov  word  ptr [CSO_IMG + 56], 4
    mov  word  ptr [CSO_IMG + 58], 64
    mov  word  ptr [CSO_IMG + 60], 8
    mov  word  ptr [CSO_IMG + 62], 7

    # Phdr[0]: PT_LOAD (R E, 0x10000 align)
    lea  rax, [r13 + 0x1000]
    mov  dword ptr [CSO_IMG + 64 + 0],  1
    mov  dword ptr [CSO_IMG + 64 + 4],  5
    mov  qword ptr [CSO_IMG + 64 + 32], rax
    mov  qword ptr [CSO_IMG + 64 + 40], rax
    mov  qword ptr [CSO_IMG + 64 + 48], 0x10000
    # Phdr[1]: PT_LOAD (RW, 0x10000 align)
    mov  dword ptr [CSO_IMG + 120 + 0],  1
    mov  dword ptr [CSO_IMG + 120 + 4],  6
    mov  qword ptr [CSO_IMG + 120 + 8],  0x10000
    mov  qword ptr [CSO_IMG + 120 + 16], 0x10000
    mov  qword ptr [CSO_IMG + 120 + 24], 0x10000
    mov  qword ptr [CSO_IMG + 120 + 32], 0x100
    mov  qword ptr [CSO_IMG + 120 + 40], 0x10000
    mov  qword ptr [CSO_IMG + 120 + 48], 0x10000
    # Phdr[2]: PT_DYNAMIC (RW)
    mov  dword ptr [CSO_IMG + 176 + 0],  2
    mov  dword ptr [CSO_IMG + 176 + 4],  6
    mov  qword ptr [CSO_IMG + 176 + 8],  0x10000
    mov  qword ptr [CSO_IMG + 176 + 16], 0x10000
    mov  qword ptr [CSO_IMG + 176 + 24], 0x10000
    mov  qword ptr [CSO_IMG + 176 + 32], 128
    mov  qword ptr [CSO_IMG + 176 + 40], 128
    mov  qword ptr [CSO_IMG + 176 + 48], 8
    # Phdr[3]: PT_GNU_STACK (RW)
    mov  dword ptr [CSO_IMG + 232 + 0],  0x6474e551
    mov  dword ptr [CSO_IMG + 232 + 4],  6
    mov  qword ptr [CSO_IMG + 232 + 48], 16

    # Section Headers at 0x10500
    # [1] .text
    mov  dword ptr [CSO_IMG + 0x10540 + 0],  1; mov dword ptr [CSO_IMG + 0x10540 + 4],  1
    mov  qword ptr [CSO_IMG + 0x10540 + 8],  6; mov qword ptr [CSO_IMG + 0x10540 + 16], 0x1000
    mov  qword ptr [CSO_IMG + 0x10540 + 24], 0x1000; mov qword ptr [CSO_IMG + 0x10540 + 32], r13
    mov  qword ptr [CSO_IMG + 0x10540 + 48], 16
    # [2] .dynsym
    mov  rax, r15; imul rax, rax, 24
    mov  dword ptr [CSO_IMG + 0x10580 + 0],  7; mov dword ptr [CSO_IMG + 0x10580 + 4],  11
    mov  qword ptr [CSO_IMG + 0x10580 + 8],  2; mov qword ptr [CSO_IMG + 0x10580 + 16], 0x200
    mov  qword ptr [CSO_IMG + 0x10580 + 24], 0x200; mov qword ptr [CSO_IMG + 0x10580 + 32], rax
    mov  dword ptr [CSO_IMG + 0x10580 + 40], 3; mov dword ptr [CSO_IMG + 0x10580 + 44], 1
    mov  qword ptr [CSO_IMG + 0x10580 + 48], 8; mov qword ptr [CSO_IMG + 0x10580 + 56], 24
    # [3] .dynstr
    mov  dword ptr [CSO_IMG + 0x105c0 + 0],  15; mov dword ptr [CSO_IMG + 0x105c0 + 4],  3
    mov  qword ptr [CSO_IMG + 0x105c0 + 8],  2;  mov qword ptr [CSO_IMG + 0x105c0 + 16], 0x0400
    mov  qword ptr [CSO_IMG + 0x105c0 + 24], 0x0400; mov qword ptr [CSO_IMG + 0x105c0 + 32], r14
    mov  qword ptr [CSO_IMG + 0x105c0 + 48], 1
    # [4] .hash
    lea  rax, [r15 * 4 + 36]
    mov  dword ptr [CSO_IMG + 0x10600 + 0],  23; mov dword ptr [CSO_IMG + 0x10600 + 4],  5
    mov  qword ptr [CSO_IMG + 0x10600 + 8],  2;  mov qword ptr [CSO_IMG + 0x10600 + 16], 0x0C00
    mov  qword ptr [CSO_IMG + 0x10600 + 24], 0x0C00; mov qword ptr [CSO_IMG + 0x10600 + 32], rax
    mov  dword ptr [CSO_IMG + 0x10600 + 40], 2; mov qword ptr [CSO_IMG + 0x10600 + 48], 8
    mov  qword ptr [CSO_IMG + 0x10600 + 56], 4
    # [5] .dynamic
    mov  dword ptr [CSO_IMG + 0x10640 + 0],  29; mov dword ptr [CSO_IMG + 0x10640 + 4],  6
    mov  qword ptr [CSO_IMG + 0x10640 + 8],  3;  mov qword ptr [CSO_IMG + 0x10640 + 16], 0x10000
    mov  qword ptr [CSO_IMG + 0x10640 + 24], 0x10000; mov qword ptr [CSO_IMG + 0x10640 + 32], 128
    mov  dword ptr [CSO_IMG + 0x10640 + 40], 3; mov qword ptr [CSO_IMG + 0x10640 + 48], 8
    mov  qword ptr [CSO_IMG + 0x10640 + 56], 16
    # [6] .bss
    mov  dword ptr [CSO_IMG + 0x10680 + 0],  38; mov dword ptr [CSO_IMG + 0x10680 + 4],  8
    mov  qword ptr [CSO_IMG + 0x10680 + 8],  3;  mov qword ptr [CSO_IMG + 0x10680 + 16], 0x10100
    mov  qword ptr [CSO_IMG + 0x10680 + 24], 0x10100; mov qword ptr [CSO_IMG + 0x10680 + 32], 0x1000
    mov  qword ptr [CSO_IMG + 0x10680 + 48], 16
    # [7] .shstrtab
    mov  dword ptr [CSO_IMG + 0x106c0 + 0],  43; mov dword ptr [CSO_IMG + 0x106c0 + 4],  3
    mov  qword ptr [CSO_IMG + 0x106c0 + 24], 0x10400; mov qword ptr [CSO_IMG + 0x106c0 + 32], r8
    mov  qword ptr [CSO_IMG + 0x106c0 + 48], 1

    mov  rdi, qword ptr [CSO_OUT_PATH]
    lea  rsi, [CSO_IMG]
    mov  rdx, 0x10700
    mov  rcx, 493
    call write_file_all
    test rax, rax; js .cso_err
    mov  rax, 0x10700
    jmp  .cso_ret
.cso_err:
    mov  rax, -1
.cso_ret:
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave; ret
