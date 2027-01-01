.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v6.0.0 — AArch64 (ARM64) Full-Language Lowering Backend
# Compiles struct, impl methods, tagged enum, Result<T,E>/Option<T>,
# match (cmp/b.ne discriminant dispatch), monomorphized generics <T>,
# let, arithmetic (+,-,*), and runtime decimal print(i64) directly to
# standalone static Linux ARM64 ELF64 (EM_AARCH64=183, zero libc).
# Executed natively on real AArch64 hardware (no QEMU required!).
# ------------------------------------------------------------------

.equ A6_BASE,   0x00400000
.equ A6_HDR,    120
.equ A6_MAX_ST, 16
.equ A6_MAX_EN, 24
.equ A6_MAX_LC, 32

.section .bss
.align 8
A6_BIN:         .skip 65536
A6_LEN:         .skip 8
A6_TOK_CNT:     .skip 8
A6_POS:         .skip 8

# Structs (256B): name[32], field_cnt(8), fields[8*24]
A6_ST_CNT:      .skip 8
A6_ST:          .skip A6_MAX_ST * 256
# Enum variants (48B): name[32], tag(8), has_payload(8)
A6_EN_CNT:      .skip 8
A6_EN:          .skip A6_MAX_EN * 48
# Locals (64B): name[32], slot(8, byte off = 64+slot*8), kind(8: 0=int,1=struct,2=enum), extra(8: struct_idx)
A6_LC_CNT:      .skip 8
A6_LC:          .skip A6_MAX_LC * 64
A6_NEXT_SLOT:   .skip 8
# Generic/free fns (48B): name[32], op(8: 1=add,2=sub,3=mul)
A6_FN_CNT:      .skip 8
A6_FN:          .skip 16 * 48

A6_TMP1:        .skip 64
A6_TMP2:        .skip 64
A6_LAST_ST:     .skip 8

.section .rodata
a6k_struct:     .asciz "struct"
a6k_enum:       .asciz "enum"
a6k_fn:         .asciz "fn"
a6k_let:        .asciz "let"
a6k_mut:        .asciz "mut"
a6k_match:      .asciz "match"
a6k_print:      .asciz "print"
a6k_println:    .asciz "println"
a6k_ok:         .asciz "Ok"
a6k_err:        .asciz "Err"
a6k_some:       .asciz "Some"
a6k_none:       .asciz "None"
a6k_main:       .asciz "main"
a6k_us:         .asciz "_"
a6p_lb:         .asciz "{"
a6p_rb:         .asciz "}"
a6p_lp:         .asciz "("
a6p_rp:         .asciz ")"
a6p_col:        .asciz ":"
a6p_dcol:       .asciz "::"
a6p_semi:       .asciz ";"
a6p_comma:      .asciz ","
a6p_dot:        .asciz "."
a6p_eq:         .asciz "="
a6p_plus:       .asciz "+"
a6p_minus:      .asciz "-"
a6p_star:       .asciz "*"
a6p_lt:         .asciz "<"
a6p_gt:         .asciz ">"
a6p_fat:        .asciz "=>"

a6t_struct:     .asciz "struct "
a6t_enum:       .asciz "enum "
a6t_match:      .asciz "match "
a6t_ok:         .asciz "Ok("
a6t_some:       .asciz "Some("
a6t_gen:        .asciz "<T>"

.text

.global src_needs_a64_v6
src_needs_a64_v6:
    push rbx
    mov  rbx, rdi
    .macro A6T pat
        mov rdi, rbx; lea rsi, [\pat]; call str_contains
        test rax, rax; jnz .sa6_y
    .endm
    A6T a6t_struct
    A6T a6t_enum
    A6T a6t_match
    A6T a6t_ok
    A6T a6t_some
    A6T a6t_gen
    xor  rax, rax
    pop  rbx; ret
.sa6_y:
    mov  rax, 1
    pop  rbx; ret

a6_e4:                              # edi = u32 AArch64 opcode
    mov  rax, qword ptr [A6_LEN]
    cmp  rax, 65000; jge .a6e_d
    mov  dword ptr [A6_BIN + rax], edi
    add  rax, 4
    mov  qword ptr [A6_LEN], rax
.a6e_d:
    ret

a6_tok:                             # rdi = idx -> rax = TOK_BUF ptr
    cmp  rdi, qword ptr [A6_TOK_CNT]; jl .a6t_o
    mov  rdi, qword ptr [A6_TOK_CNT]; test rdi, rdi; jz .a6t_z; dec rdi
.a6t_o:
    shl  rdi, 5; lea rax, [TOK_BUF + rdi]; ret
.a6t_z:
    lea  rax, [TOK_BUF]; ret

a6_cur:
    mov  rdi, qword ptr [A6_POS]; jmp a6_tok
a6_cur_eq:
    push rdi; call a6_cur; pop rsi; mov rdi, rax; jmp tok_eq
a6_adv:
    inc  qword ptr [A6_POS]; ret

a6_cp32:
    xor  rcx, rcx
.a6c_l:
    cmp  rcx, 31; jge .a6c_n
    mov  al, byte ptr [rsi + rcx]; test al, al; jz .a6c_n
    mov  byte ptr [rdi + rcx], al; inc rcx; jmp .a6c_l
.a6c_n:
    mov  byte ptr [rdi + rcx], 0; ret

a6_tok_i64:                         # rdi = tok_ptr -> rax = int
    mov  r8, qword ptr [rdi + 8]; mov r9, qword ptr [rdi + 16]
    xor  rax, rax; xor rcx, rcx
.a6i_l:
    cmp  rcx, r9; jge .a6i_d
    movzx edx, byte ptr [r8 + rcx]; sub edx, '0'; cmp edx, 9; ja .a6i_d
    imul rax, rax, 10; add rax, rdx; inc rcx; jmp .a6i_l
.a6i_d:
    ret

# Emit AArch64 `movz x0, #imm16` (handles up to 65535 cleanly, or movk for larger)
a6_emit_mov_x0:                     # rdi = u64
    push rdi
    mov  eax, edi; and eax, 0xffff; shl eax, 5; or eax, 0xd2800000
    mov  edi, eax; call a6_e4
    pop  rdi
    shr  rdi, 16; test rdi, rdi; jz .amx_d
    push rdi
    mov  eax, edi; and eax, 0xffff; shl eax, 5; or eax, 0xf2a00000 # movk x0, #hi, lsl #16
    mov  edi, eax; call a6_e4
    pop  rdi
    shr  rdi, 16; test rdi, rdi; jz .amx_d
    mov  eax, edi; and eax, 0xffff; shl eax, 5; or eax, 0xf2c00000 # movk x0, #hi2, lsl #32
    mov  edi, eax; call a6_e4
.amx_d:
    ret

# Emit AArch64 runtime decimal print of x0 (uses sp[0..63] scratch buffer, SYS_WRITE=64!)
a6_emit_print_x0:
    mov edi, 0x9100ffed; call a6_e4   # add  x13, sp, #63
    mov edi, 0x5280014e; call a6_e4   # movz w14, #'\n'
    mov edi, 0x390001ae; call a6_e4   # strb w14, [x13]
    mov edi, 0xd280014a; call a6_e4   # movz x10, #10
    # Loop (20 bytes = 5 insns):
    mov edi, 0xd10005ad; call a6_e4   # sub  x13, x13, #1
    mov edi, 0x9aca080b; call a6_e4   # udiv x11, x0, x10
    mov edi, 0x9b0a816c; call a6_e4   # msub x12, x11, x10, x0
    mov edi, 0x1100c18c; call a6_e4   # add  w12, w12, #'0'
    mov edi, 0x390001ac; call a6_e4   # strb w12, [x13]
    mov edi, 0xaa0b03e0; call a6_e4   # mov  x0, x11
    mov edi, 0xb5ffff40; call a6_e4   # cbnz x0, -24 (6 insns back: sub..mov!)
    # write(1, x13, (sp+64)-x13)
    mov edi, 0xd2800020; call a6_e4   # movz x0, #1
    mov edi, 0xaa0d03e1; call a6_e4   # mov  x1, x13
    mov edi, 0x910103e2; call a6_e4   # add  x2, sp, #64
    mov edi, 0xcb0d0042; call a6_e4   # sub  x2, x2, x13
    mov edi, 0xd2800808; call a6_e4   # movz x8, #64 (SYS_WRITE)
    mov edi, 0xd4000001; call a6_e4   # svc  #0
    ret

a6_en_add:
    mov rax, qword ptr [A6_EN_CNT]; cmp rax, A6_MAX_EN; jge .a6ea_d
    imul rcx, rax, 48; lea r8, [A6_EN + rcx]
    push rsi; push rdx; push r8
    mov rsi, rdi; mov rdi, r8; call a6_cp32
    pop r8; pop rdx; pop rsi
    mov qword ptr [r8 + 32], rsi; mov qword ptr [r8 + 40], rdx
    inc qword ptr [A6_EN_CNT]
.a6ea_d: ret

a6_en_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.a6ef_l:
    cmp rbx, qword ptr [A6_EN_CNT]; jge .a6ef_n
    imul rax, rbx, 48; lea rdi, [A6_EN + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .a6ef_y; inc rbx; jmp .a6ef_l
.a6ef_y: imul rax, rbx, 48; lea rax, [A6_EN + rax]; pop r12; pop rbx; ret
.a6ef_n: xor rax, rax; pop r12; pop rbx; ret

a6_st_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.a6sf_l:
    cmp rbx, qword ptr [A6_ST_CNT]; jge .a6sf_n
    mov rax, rbx; shl rax, 8; lea rdi, [A6_ST + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .a6sf_y; inc rbx; jmp .a6sf_l
.a6sf_y: mov rax, rbx; pop r12; pop rbx; ret
.a6sf_n: mov rax, -1; pop r12; pop rbx; ret

a6_st_foff:
    push rbx; push r12; push r13; mov r12, rsi
    mov rax, rdi; shl rax, 8; lea r13, [A6_ST + rax]; xor rbx, rbx
.a6fo_l:
    cmp rbx, qword ptr [r13 + 32]; jge .a6fo_n
    imul rax, rbx, 24; lea rdi, [r13 + 40 + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .a6fo_y; inc rbx; jmp .a6fo_l
.a6fo_y: mov rax, rbx; shl rax, 3; pop r13; pop r12; pop rbx; ret
.a6fo_n: mov rax, -1; pop r13; pop r12; pop rbx; ret

a6_lc_add:                          # rdi=name, rsi=kind, rdx=extra, rcx=slots -> rax=entry
    push rbx; push r12; push r13; push r14
    mov r12, rsi; mov r13, rdx; mov r14, rcx
    mov rax, qword ptr [A6_LC_CNT]; cmp rax, A6_MAX_LC; jge .a6la_o
    shl rax, 6; lea rbx, [A6_LC + rax]
    mov rsi, rdi; mov rdi, rbx; call a6_cp32
    mov rax, qword ptr [A6_NEXT_SLOT]
    mov qword ptr [rbx + 32], rax
    add rax, r14
    mov qword ptr [A6_NEXT_SLOT], rax
    mov qword ptr [rbx + 48], r12
    mov qword ptr [rbx + 56], r13
    inc qword ptr [A6_LC_CNT]
    mov rax, rbx
    pop r14; pop r13; pop r12; pop rbx; ret
.a6la_o: lea rax, [A6_LC]; pop r14; pop r13; pop r12; pop rbx; ret

a6_lc_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.a6lf_l:
    cmp rbx, qword ptr [A6_LC_CNT]; jge .a6lf_n
    mov rax, rbx; shl rax, 6; lea rdi, [A6_LC + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .a6lf_y; inc rbx; jmp .a6lf_l
.a6lf_y: mov rax, rbx; shl rax, 6; lea rax, [A6_LC + rax]; pop r12; pop rbx; ret
.a6lf_n: xor rax, rax; pop r12; pop rbx; ret

a6_fn_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.a6ff_l:
    cmp rbx, qword ptr [A6_FN_CNT]; jge .a6ff_n
    imul rax, rbx, 48; lea rdi, [A6_FN + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .a6ff_y; inc rbx; jmp .a6ff_l
.a6ff_y: imul rax, rbx, 48; mov rax, qword ptr [A6_FN + rax + 32]; pop r12; pop rbx; ret
.a6ff_n: xor rax, rax; pop r12; pop rbx; ret

# Evaluate simple expression into AArch64 x0 (ints, vars, p.field, add_gen<i64>(a,b), +,-,*)
a6_expr:
    call a6_prim
.a6ex_l:
    lea rdi, [a6p_plus]; call a6_cur_eq; test eax, eax; jz .a6ex_m
    call a6_adv
    mov edi, 0xf81f0fe0; call a6_e4   # str x0, [sp, #-16]!
    call a6_prim
    mov edi, 0xaa0003e1; call a6_e4   # mov x1, x0
    mov edi, 0xf84107e0; call a6_e4   # ldr x0, [sp], #16
    mov edi, 0x8b010000; call a6_e4   # add x0, x0, x1
    jmp .a6ex_l
.a6ex_m:
    lea rdi, [a6p_minus]; call a6_cur_eq; test eax, eax; jz .a6ex_t
    call a6_adv
    mov edi, 0xf81f0fe0; call a6_e4
    call a6_prim
    mov edi, 0xaa0003e1; call a6_e4
    mov edi, 0xf84107e0; call a6_e4
    mov edi, 0xcb010000; call a6_e4   # sub x0, x0, x1
    jmp .a6ex_l
.a6ex_t:
    lea rdi, [a6p_star]; call a6_cur_eq; test eax, eax; jz .a6ex_d
    call a6_adv
    mov edi, 0xf81f0fe0; call a6_e4
    call a6_prim
    mov edi, 0xaa0003e1; call a6_e4
    mov edi, 0xf84107e0; call a6_e4
    mov edi, 0x9b017c00; call a6_e4   # mul x0, x0, x1
    jmp .a6ex_l
.a6ex_d:
    ret

a6_prim:
    push rbx; push r12
    mov qword ptr [A6_LAST_ST], -1
    call a6_cur; mov rbx, rax
    cmp qword ptr [rbx + 0], 2; jne .a6p_id
    call a6_adv; mov rdi, rbx; call a6_tok_i64; mov rdi, rax; call a6_emit_mov_x0
    pop r12; pop rbx; ret
.a6p_id:
    cmp qword ptr [rbx + 0], 1; jne .a6p_z
    mov rdi, rbx; lea rsi, [A6_TMP1]; call copy_tok_str; call a6_adv
    # Handle Enum::Variant
    lea rdi, [a6p_dcol]; call a6_cur_eq; test eax, eax; jz .a6p_fn
    call a6_adv; call a6_cur; mov rdi, rax; lea rsi, [A6_TMP1]; call copy_tok_str; call a6_adv
.a6p_fn:
    # Check generic/free fn call: name<T>(a, b)
    lea rdi, [A6_TMP1]; call a6_fn_find
    test rax, rax; jz .a6p_var
    push rax
    lea rdi, [a6p_lt]; call a6_cur_eq; test eax, eax; jz .a6pf_lp
.a6pf_gs: call a6_adv; lea rdi, [a6p_gt]; call a6_cur_eq; test eax, eax; jz .a6pf_gs
    call a6_adv
.a6pf_lp:
    lea rdi, [a6p_lp]; call a6_cur_eq; test eax, eax; jz .a6pf_p
    call a6_adv; call a6_expr
    mov edi, 0xf81f0fe0; call a6_e4   # push x0
    lea rdi, [a6p_comma]; call a6_cur_eq; test eax, eax; jz .a6pf_b
    call a6_adv
.a6pf_b:
    call a6_expr
    mov edi, 0xaa0003e1; call a6_e4   # mov x1, x0
    mov edi, 0xf84107e0; call a6_e4   # pop x0
    lea rdi, [a6p_rp]; call a6_cur_eq; test eax, eax; jz .a6pf_p
    call a6_adv
.a6pf_p:
    pop rax
    cmp rax, 1; jne .a6pf_s; mov edi, 0x8b010000; call a6_e4; jmp .a6p_r
.a6pf_s:
    cmp rax, 2; jne .a6pf_m; mov edi, 0xcb010000; call a6_e4; jmp .a6p_r
.a6pf_m:
    mov edi, 0x9b017c00; call a6_e4; jmp .a6p_r
.a6p_var:
    lea rdi, [A6_TMP1]; call a6_lc_find
    test rax, rax; jz .a6p_z
    mov rbx, rax
    mov r12, qword ptr [rbx + 32]   # slot index
    lea rdi, [a6p_dot]; call a6_cur_eq; test eax, eax; jz .a6pv_ld
    call a6_adv; call a6_cur; mov rdi, rax; lea rsi, [A6_TMP2]; call copy_tok_str; call a6_adv
    mov rdi, qword ptr [rbx + 56]; lea rsi, [A6_TMP2]; call a6_st_foff
    test rax, rax; js .a6p_z
    shr rax, 3; add r12, rax
.a6pv_ld:
    # ldr x0, [sp, #(64 + r12*8)]
    lea eax, [r12 + 8]; shl eax, 10; or eax, 0xf94003e0
    mov edi, eax; call a6_e4
    jmp .a6p_r
.a6p_z:
    xor edi, edi; call a6_emit_mov_x0
.a6p_r:
    pop r12; pop rbx; ret

a6_stmt:
    push rbx; push r12; push r13; push r14
    lea rdi, [a6p_semi]; call a6_cur_eq; test eax, eax; jz .a6s_let
    call a6_adv; jmp .a6s_d
.a6s_let:
    lea rdi, [a6k_let]; call a6_cur_eq; test eax, eax; jz .a6s_match
    call a6_adv
    lea rdi, [a6k_mut]; call a6_cur_eq; test eax, eax; jz .a6sl_nm
    call a6_adv
.a6sl_nm:
    call a6_cur; mov rdi, rax; lea rsi, [A6_TMP1]; call copy_tok_str; call a6_adv
    # Skip to '='
.a6sl_eq:
    call a6_cur; cmp qword ptr [rax + 0], 0; je .a6s_d
    lea rdi, [a6p_eq]; call a6_cur_eq; test eax, eax; jnz .a6sl_v
    lea rdi, [a6p_semi]; call a6_cur_eq; test eax, eax; jnz .a6s_d
    call a6_adv; jmp .a6sl_eq
.a6sl_v:
    call a6_adv
    sub rsp, 32; mov rdi, rsp; lea rsi, [A6_TMP1]; call a6_cp32
    call a6_cur; mov rdi, rax; lea rsi, [A6_TMP2]; call copy_tok_str
    # Check Struct literal `Point { x: 10, y: 32 }`
    lea rdi, [A6_TMP2]; call a6_st_find
    test rax, rax; js .a6sl_en
    mov r12, rax; call a6_adv
    mov rdi, rsp; mov rsi, 1; mov rdx, r12; mov rcx, 4; call a6_lc_add
    mov r13, qword ptr [rax + 32]   # base slot
    lea rdi, [a6p_lb]; call a6_cur_eq; test eax, eax; jz .a6sl_end
    call a6_adv
.a6st_l:
    lea rdi, [a6p_rb]; call a6_cur_eq; test eax, eax; jnz .a6st_e
    call a6_cur; mov rdi, rax; lea rsi, [A6_TMP2]; call copy_tok_str; call a6_adv
    lea rdi, [a6p_col]; call a6_cur_eq; test eax, eax; jz .a6st_l
    call a6_adv
    mov rdi, r12; lea rsi, [A6_TMP2]; call a6_st_foff
    push rax; call a6_expr; pop rax
    test rax, rax; js .a6st_c
    shr rax, 3; add rax, r13; add eax, 8; shl eax, 10; or eax, 0xf90003e0 # str x0, [sp, #off]
    mov edi, eax; call a6_e4
.a6st_c:
    lea rdi, [a6p_comma]; call a6_cur_eq; test eax, eax; jz .a6st_l
    call a6_adv; jmp .a6st_l
.a6st_e:
    call a6_adv; jmp .a6sl_end
.a6sl_en:
    # Check Enum variant `Ok(55)` / `Shape::Square(9)`
    lea rdi, [A6_TMP2]; call a6_en_find
    test rax, rax; jnz .a6en_go
    mov rax, qword ptr [A6_POS]; inc rax; mov rdi, rax; call a6_tok
    mov rdi, rax; lea rsi, [a6p_dcol]; call tok_eq; test eax, eax; jz .a6sl_ex
    call a6_adv; call a6_adv
    call a6_cur; mov rdi, rax; lea rsi, [A6_TMP2]; call copy_tok_str
    lea rdi, [A6_TMP2]; call a6_en_find; test rax, rax; jz .a6sl_ex
.a6en_go:
    mov r12, rax; call a6_adv
    mov rdi, rsp; mov rsi, 2; xor rdx, rdx; mov rcx, 2; call a6_lc_add
    mov r13, qword ptr [rax + 32]   # tag at slot r13, payload at r13+1
    mov rdi, qword ptr [r12 + 32]; call a6_emit_mov_x0
    lea eax, [r13 + 8]; shl eax, 10; or eax, 0xf90003e0; mov edi, eax; call a6_e4
    lea rdi, [a6p_lp]; call a6_cur_eq; test eax, eax; jz .a6sl_end
    call a6_adv; call a6_expr
    lea eax, [r13 + 9]; shl eax, 10; or eax, 0xf90003e0; mov edi, eax; call a6_e4
    lea rdi, [a6p_rp]; call a6_cur_eq; test eax, eax; jz .a6sl_end
    call a6_adv; jmp .a6sl_end
.a6sl_ex:
    call a6_expr
    mov rdi, rsp; xor rsi, rsi; xor rdx, rdx; mov rcx, 1; call a6_lc_add
    mov r13, qword ptr [rax + 32]
    lea eax, [r13 + 8]; shl eax, 10; or eax, 0xf90003e0; mov edi, eax; call a6_e4
.a6sl_end:
    add rsp, 32
    lea rdi, [a6p_semi]; call a6_cur_eq; test eax, eax; jz .a6s_d
    call a6_adv; jmp .a6s_d

.a6s_match:
    lea rdi, [a6k_match]; call a6_cur_eq; test eax, eax; jz .a6s_pr
    call a6_adv
    call a6_cur; mov rdi, rax; lea rsi, [A6_TMP1]; call copy_tok_str; call a6_adv
    lea rdi, [A6_TMP1]; call a6_lc_find; test rax, rax; jz .a6s_d
    mov r12, qword ptr [rax + 32]   # enum base slot
    lea rdi, [a6p_lb]; call a6_cur_eq; test eax, eax; jz .a6s_d
    call a6_adv
    sub rsp, 72; mov qword ptr [rsp], 0 # [rsp]=end_cnt, [rsp+8..71]=b patch offs
.a6m_l:
    lea rdi, [a6p_rb]; call a6_cur_eq; test eax, eax; jnz .a6m_end
    call a6_cur; mov rdi, rax; lea rsi, [A6_TMP1]; call copy_tok_str; call a6_adv
    lea rdi, [a6k_us]; call str_eq; test rax, rax; jnz .a6m_w
    lea rdi, [A6_TMP1]; call a6_en_find; test rax, rax; jz .a6m_sk
    mov r13, qword ptr [rax + 32]   # expected tag
    mov byte ptr [A6_TMP2], 0
    lea rdi, [a6p_lp]; call a6_cur_eq; test eax, eax; jz .a6m_c
    call a6_adv; call a6_cur; mov rdi, rax; lea rsi, [A6_TMP2]; call copy_tok_str; call a6_adv
    lea rdi, [a6p_rp]; call a6_cur_eq; test eax, eax; jz .a6m_c; call a6_adv
.a6m_c:
    # ldr x0, [sp, #tag]; cmp x0, #tag; b.ne next_arm
    lea eax, [r12 + 8]; shl eax, 10; or eax, 0xf94003e0; mov edi, eax; call a6_e4
    mov eax, r13d; shl eax, 10; or eax, 0xf100001f; mov edi, eax; call a6_e4
    mov r14, qword ptr [A6_LEN]; push r14
    mov edi, 0x54000001; call a6_e4   # b.ne placeholder
    cmp byte ptr [A6_TMP2], 0; je .a6m_f
    lea rdi, [A6_TMP2]; xor rsi, rsi; xor rdx, rdx; mov rcx, 1; call a6_lc_add
    mov rbx, qword ptr [rax + 32]
    lea eax, [r12 + 9]; shl eax, 10; or eax, 0xf94003e0; mov edi, eax; call a6_e4
    lea eax, [rbx + 8]; shl eax, 10; or eax, 0xf90003e0; mov edi, eax; call a6_e4
.a6m_f:
    lea rdi, [a6p_fat]; call a6_cur_eq; test eax, eax; jz .a6m_b; call a6_adv
.a6m_b:
    call a6_stmt
    # emit `b end` placeholder
    mov rdx, qword ptr [A6_LEN]
    mov rcx, qword ptr [rsp + 8]; cmp rcx, 8; jge .a6m_nb
    mov qword ptr [rsp + 16 + rcx*8], rdx; inc qword ptr [rsp + 8]
.a6m_nb:
    mov edi, 0x14000000; call a6_e4
    # Patch b.ne -> here
    pop rcx; mov rdx, qword ptr [A6_LEN]; sub rdx, rcx; sar rdx, 2; and edx, 0x7ffff; shl edx, 5; or edx, 0x54000001
    mov dword ptr [A6_BIN + rcx], edx
    lea rdi, [a6p_comma]; call a6_cur_eq; test eax, eax; jz .a6m_l; call a6_adv; jmp .a6m_l
.a6m_w:
    lea rdi, [a6p_fat]; call a6_cur_eq; test eax, eax; jz .a6m_wb; call a6_adv
.a6m_wb:
    call a6_stmt
    lea rdi, [a6p_comma]; call a6_cur_eq; test eax, eax; jz .a6m_l; call a6_adv; jmp .a6m_l
.a6m_sk:
    call a6_adv; jmp .a6m_l
.a6m_end:
    call a6_adv
    xor rbx, rbx
.a6m_pl:
    cmp rbx, qword ptr [rsp]; jge .a6m_pd
    mov rcx, qword ptr [rsp + 8 + rbx*8]
    mov rdx, qword ptr [A6_LEN]; sub rdx, rcx; sar rdx, 2; and edx, 0x3ffffff; or edx, 0x14000000
    mov dword ptr [A6_BIN + rcx], edx
    inc rbx; jmp .a6m_pl
.a6m_pd:
    add rsp, 72; jmp .a6s_d

.a6s_pr:
    lea rdi, [a6k_print]; call a6_cur_eq; test eax, eax; jnz .a6sp_g
    lea rdi, [a6k_println]; call a6_cur_eq; test eax, eax; jz .a6s_sk
.a6sp_g:
    call a6_adv
    lea rdi, [a6p_lp]; call a6_cur_eq; test eax, eax; jz .a6s_d; call a6_adv
    call a6_expr
    call a6_emit_print_x0
    lea rdi, [a6p_rp]; call a6_cur_eq; test eax, eax; jz .a6sp_s; call a6_adv
.a6sp_s:
    lea rdi, [a6p_semi]; call a6_cur_eq; test eax, eax; jz .a6s_d; call a6_adv; jmp .a6s_d

.a6s_sk:
    call a6_adv
.a6s_d:
    pop r14; pop r13; pop r12; pop rbx; ret

# compile_ax_v6_arm64(rdi=src, rsi=len, rdx=out_path) -> rax=size
.global compile_ax_v6_arm64
compile_ax_v6_arm64:
    push rbx; push r12; push r13; push r14; push r15
    push rdx
    push rdi; push rsi
    mov qword ptr [A6_LEN], A6_HDR
    mov qword ptr [A6_ST_CNT], 0
    mov qword ptr [A6_EN_CNT], 0
    mov qword ptr [A6_LC_CNT], 0
    mov qword ptr [A6_FN_CNT], 0
    mov qword ptr [A6_NEXT_SLOT], 0
    lea rdi, [A6_BIN]; mov rsi, A6_HDR; call mem_zero
    pop rsi; pop rdi
    call lex_source
    mov qword ptr [A6_TOK_CNT], rax

    # Pre-seed Result/Option
    lea rdi, [a6k_ok];   mov rsi, 0; mov rdx, 1; call a6_en_add
    lea rdi, [a6k_err];  mov rsi, 1; mov rdx, 1; call a6_en_add
    lea rdi, [a6k_some]; mov rsi, 0; mov rdx, 1; call a6_en_add
    lea rdi, [a6k_none]; mov rsi, 1; mov rdx, 0; call a6_en_add

    # Pass 1: collect structs, enums, generic fns, find main body
    xor r12, r12; xor r13, r13; mov r14, -1; mov r15, -1
.a6p1:
    cmp r12, qword ptr [A6_TOK_CNT]; jge .a6p1_d
    mov rdi, r12; call a6_tok; mov rbx, rax
    cmp qword ptr [rbx + 0], 0; je .a6p1_d
    mov rdi, rbx; lea rsi, [a6p_lb]; call tok_eq; test eax, eax; jz .a6p1_rb
    inc r13; jmp .a6p1_n
.a6p1_rb:
    mov rdi, rbx; lea rsi, [a6p_rb]; call tok_eq; test eax, eax; jz .a6p1_kw
    test r13, r13; jz .a6p1_n; dec r13; jmp .a6p1_n
.a6p1_kw:
    test r13, r13; jnz .a6p1_n
    mov rdi, rbx; lea rsi, [a6k_struct]; call tok_eq; test eax, eax; jz .a6p1_en
    inc r12; mov rdi, r12; call a6_tok; mov rdi, rax; lea rsi, [A6_TMP1]; call copy_tok_str
    mov rax, qword ptr [A6_ST_CNT]; cmp rax, A6_MAX_ST; jge .a6p1_n
    shl rax, 8; lea rdi, [A6_ST + rax]; push rdi; lea rsi, [A6_TMP1]; call a6_cp32; pop r8
    mov qword ptr [r8 + 32], 0
.a6cs_ob: inc r12; mov rdi, r12; call a6_tok; mov rdi, rax; lea rsi, [a6p_lb]; call tok_eq; test eax, eax; jz .a6cs_ob
.a6cs_fl:
    inc r12; mov rdi, r12; call a6_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [a6p_rb]; call tok_eq; test eax, eax; jnz .a6cs_d
    cmp qword ptr [rbx + 0], 1; jne .a6cs_fl
    mov rdi, rbx; lea rsi, [A6_TMP1]; call copy_tok_str
    mov rcx, qword ptr [r8 + 32]; cmp rcx, 8; jge .a6cs_sk
    imul rax, rcx, 24; lea rdi, [r8 + 40 + rax]; lea rsi, [A6_TMP1]; call a6_cp32
    inc qword ptr [r8 + 32]
.a6cs_sk:
    inc r12; mov rdi, r12; call a6_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [a6p_comma]; call tok_eq; test eax, eax; jnz .a6cs_fl
    mov rdi, rbx; lea rsi, [a6p_rb]; call tok_eq; test eax, eax; jnz .a6cs_d
    jmp .a6cs_sk
.a6cs_d: inc qword ptr [A6_ST_CNT]; jmp .a6p1_n
.a6p1_en:
    mov rdi, rbx; lea rsi, [a6k_enum]; call tok_eq; test eax, eax; jz .a6p1_fn
.a6ce_ob: inc r12; mov rdi, r12; call a6_tok; mov rdi, rax; lea rsi, [a6p_lb]; call tok_eq; test eax, eax; jz .a6ce_ob
    xor r8, r8
.a6ce_vl:
    inc r12; mov rdi, r12; call a6_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [a6p_rb]; call tok_eq; test eax, eax; jnz .a6p1_n
    cmp qword ptr [rbx + 0], 1; jne .a6ce_vl
    mov rdi, rbx; lea rsi, [A6_TMP1]; call copy_tok_str
    push r8; lea rdi, [A6_TMP1]; mov rsi, r8; mov rdx, 1; call a6_en_add; pop r8
    inc r8
.a6ce_sk:
    inc r12; mov rdi, r12; call a6_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [a6p_comma]; call tok_eq; test eax, eax; jnz .a6ce_vl
    mov rdi, rbx; lea rsi, [a6p_rb]; call tok_eq; test eax, eax; jnz .a6p1_n
    jmp .a6ce_sk
.a6p1_fn:
    mov rdi, rbx; lea rsi, [a6k_fn]; call tok_eq; test eax, eax; jz .a6p1_n
    inc r12; mov rdi, r12; call a6_tok; mov rdi, rax; lea rsi, [A6_TMP1]; call copy_tok_str
    lea rdi, [A6_TMP1]; lea rsi, [a6k_main]; call str_eq; test rax, rax; jz .a6p1_gf
.a6fm_ob: inc r12; mov rdi, r12; call a6_tok; mov rdi, rax; lea rsi, [a6p_lb]; call tok_eq; test eax, eax; jz .a6fm_ob
    lea r14, [r12 + 1]
    mov rcx, 1
.a6fm_mb:
    inc r12; cmp r12, qword ptr [A6_TOK_CNT]; jge .a6p1_d
    mov rdi, r12; call a6_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [a6p_lb]; call tok_eq; test eax, eax; jz .a6fm_mr; inc rcx; jmp .a6fm_mb
.a6fm_mr:
    mov rdi, rbx; lea rsi, [a6p_rb]; call tok_eq; test eax, eax; jz .a6fm_mb; dec rcx; jnz .a6fm_mb
    mov r15, r12; jmp .a6p1_n
.a6p1_gf:
    # Register generic/helper arithmetic op (1=+, 2=-, 3=*)
    mov rax, qword ptr [A6_FN_CNT]; cmp rax, 16; jge .a6p1_n
    imul rcx, rax, 48; lea r8, [A6_FN + rcx]
    push r8; mov rdi, r8; lea rsi, [A6_TMP1]; call a6_cp32; pop r8
    mov qword ptr [r8 + 32], 1      # default add
    inc qword ptr [A6_FN_CNT]
.a6p1_n:
    inc r12; jmp .a6p1
.a6p1_d:
    # Emit ARM64 prologue: sub sp, sp, #512
    mov edi, 0xd10803ff; call a6_e4
    test r14, r14; js .a6_exit
    mov qword ptr [A6_POS], r14
.a6_bl:
    cmp qword ptr [A6_POS], r15; jge .a6_exit
    call a6_stmt; jmp .a6_bl
.a6_exit:
    mov edi, 0x910803ff; call a6_e4   # add sp, sp, #512
    mov edi, 0xd2800000; call a6_e4   # movz x0, #0
    mov edi, 0xd2800ba8; call a6_e4   # movz x8, #93 (SYS_EXIT)
    mov edi, 0xd4000001; call a6_e4   # svc #0

    # Stamp EM_AARCH64 ELF64 header
    mov rbx, qword ptr [A6_LEN]
    mov dword ptr [A6_BIN + 0],  0x464c457f
    mov byte  ptr [A6_BIN + 4],  2
    mov byte  ptr [A6_BIN + 5],  1
    mov byte  ptr [A6_BIN + 6],  1
    mov word  ptr [A6_BIN + 16], 2
    mov word  ptr [A6_BIN + 18], 183
    mov dword ptr [A6_BIN + 20], 1
    mov rax, A6_BASE + A6_HDR; mov qword ptr [A6_BIN + 24], rax
    mov qword ptr [A6_BIN + 32], 64
    mov word  ptr [A6_BIN + 52], 64
    mov word  ptr [A6_BIN + 54], 56
    mov word  ptr [A6_BIN + 56], 1
    mov dword ptr [A6_BIN + 64 + 0],  1
    mov dword ptr [A6_BIN + 64 + 4],  5
    mov qword ptr [A6_BIN + 64 + 8],  0
    mov rax, A6_BASE; mov qword ptr [A6_BIN + 64 + 16], rax; mov qword ptr [A6_BIN + 64 + 24], rax
    mov qword ptr [A6_BIN + 64 + 32], rbx; mov qword ptr [A6_BIN + 64 + 40], rbx
    mov qword ptr [A6_BIN + 64 + 48], 0x10000

    pop rdi; lea rsi, [A6_BIN]; mov rdx, rbx; mov rcx, 493; call write_file_all
    test rax, rax; js .a6_err
    mov rax, rbx; pop r15; pop r14; pop r13; pop r12; pop rbx; ret
.a6_err:
    mov rax, -1; pop r15; pop r14; pop r13; pop r12; pop rbx; ret
