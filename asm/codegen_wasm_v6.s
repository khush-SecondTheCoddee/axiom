.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v6.0.0 — WebAssembly (WASI MVP) Full-Language Lowering Backend
# Lowers struct (linear memory i32.store/i32.load), tagged enum,
# Result<T,E>/Option<T>, match (i32.eq + if/else/end), and generic <T>
# arithmetic (i32.add/sub/mul) into valid WASI MVP .wasm bytecode!
# Linear memory layout (1 page = 64 KiB):
#   0..8:    WASI iovec { buf, len }
#   8..12:   WASI nwritten
#   16..127: decimal print scratch buffer
#   256+:    struct / tagged-enum linear memory arena (4 bytes per field/tag)
# ------------------------------------------------------------------

.section .bss
.align 8
WV_OUT:         .skip 65536
WV_OUT_LEN:     .skip 8
WV_BODY:        .skip 32768
WV_BODY_LEN:    .skip 8
WV_TOK_CNT:     .skip 8
WV_POS:         .skip 8

WV_ST_CNT:      .skip 8
WV_ST:          .skip 16 * 256
WV_EN_CNT:      .skip 8
WV_EN:          .skip 24 * 48
WV_LC_CNT:      .skip 8
WV_LC:          .skip 32 * 64
WV_NEXT_ADDR:   .skip 8
WV_TMP1:        .skip 64
WV_TMP2:        .skip 64

.section .rodata
wvk_struct:     .asciz "struct"
wvk_enum:       .asciz "enum"
wvk_let:        .asciz "let"
wvk_mut:        .asciz "mut"
wvk_match:      .asciz "match"
wvk_print:      .asciz "print"
wvk_println:    .asciz "println"
wvk_ok:         .asciz "Ok"
wvk_err:        .asciz "Err"
wvk_some:       .asciz "Some"
wvk_none:       .asciz "None"
wvk_main:       .asciz "main"
wvk_fn:         .asciz "fn"
wvk_us:         .asciz "_"
wvp_lb:         .asciz "{"
wvp_rb:         .asciz "}"
wvp_lp:         .asciz "("
wvp_rp:         .asciz ")"
wvp_col:        .asciz ":"
wvp_dcol:       .asciz "::"
wvp_semi:       .asciz ";"
wvp_comma:      .asciz ","
wvp_dot:        .asciz "."
wvp_eq:         .asciz "="
wvp_plus:       .asciz "+"
wvp_minus:      .asciz "-"
wvp_star:       .asciz "*"
wvp_lt:         .asciz "<"
wvp_gt:         .asciz ">"
wvp_fat:        .asciz "=>"

wvt_struct:     .asciz "struct "
wvt_enum:       .asciz "enum "
wvt_match:      .asciz "match "
wvt_ok:         .asciz "Ok("
wvt_some:       .asciz "Some("
wvt_gen:        .asciz "<T>"

wv_magic:       .byte 0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00
# Type section: type 0 = fd_write (i32,i32,i32,i32)->i32, type 1 = _start ()->()
wv_sec_type:
    .byte 0x01, 0x0c, 0x02
    .byte 0x60, 0x04, 0x7f, 0x7f, 0x7f, 0x7f, 0x01, 0x7f
    .byte 0x60, 0x00, 0x00
wv_sec_import:
    .byte 0x02, 0x24, 0x01
    .byte 0x16
    .ascii "wasi_snapshot_preview1"
    .byte 0x08
    .ascii "fd_write"
    .byte 0x00, 0x00
wv_sec_func:
    .byte 0x03, 0x02, 0x01, 0x01
wv_sec_mem:
    .byte 0x05, 0x03, 0x01, 0x00, 0x01
wv_sec_export:
    .byte 0x07, 0x13, 0x02
    .byte 0x06
    .ascii "memory"
    .byte 0x02, 0x00
    .byte 0x06
    .ascii "_start"
    .byte 0x00, 0x01

.text

.global src_needs_wasm_v6
src_needs_wasm_v6:
    push rbx; mov rbx, rdi
    .macro WVT pat
        mov rdi, rbx; lea rsi, [\pat]; call str_contains
        test rax, rax; jnz .swv_y
    .endm
    WVT wvt_struct
    WVT wvt_enum
    WVT wvt_match
    WVT wvt_ok
    WVT wvt_some
    WVT wvt_gen
    xor rax, rax; pop rbx; ret
.swv_y:
    mov rax, 1; pop rbx; ret

wv_b:                               # dl = byte into WV_BODY
    mov rax, qword ptr [WV_BODY_LEN]
    cmp rax, 32000; jge .wvb_d
    mov byte ptr [WV_BODY + rax], dl; inc rax; mov qword ptr [WV_BODY_LEN], rax
.wvb_d: ret

wv_u:                               # rdx = uleb128 into WV_BODY
    mov rax, qword ptr [WV_BODY_LEN]
.wvu_l:
    mov rcx, rdx; and rcx, 0x7f; shr rdx, 7; test rdx, rdx; jz .wvu_e
    or rcx, 0x80; mov byte ptr [WV_BODY + rax], cl; inc rax; jmp .wvu_l
.wvu_e:
    mov byte ptr [WV_BODY + rax], cl; inc rax; mov qword ptr [WV_BODY_LEN], rax; ret

wv_sleb:                            # rdx = signed i32 sleb128 into WV_BODY
    mov rax, qword ptr [WV_BODY_LEN]
.wvs_l:
    mov rcx, rdx; and rcx, 0x7f; sar rdx, 7
    test rdx, rdx; jnz .wvs_m1; test cl, 0x40; jz .wvs_e
.wvs_m1:
    cmp rdx, -1; jne .wvs_m; test cl, 0x40; jnz .wvs_e
.wvs_m:
    or rcx, 0x80; mov byte ptr [WV_BODY + rax], cl; inc rax; jmp .wvs_l
.wvs_e:
    mov byte ptr [WV_BODY + rax], cl; inc rax; mov qword ptr [WV_BODY_LEN], rax; ret

wv_i32_const:                       # rdx = value
    push rdx; mov dl, 0x41; call wv_b; pop rdx; jmp wv_sleb

wv_out_b:
    mov rax, qword ptr [WV_OUT_LEN]; mov byte ptr [WV_OUT + rax], dl; inc rax; mov qword ptr [WV_OUT_LEN], rax; ret
wv_out_u:
    mov rax, qword ptr [WV_OUT_LEN]
.wou_l:
    mov rcx, rdx; and rcx, 0x7f; shr rdx, 7; test rdx, rdx; jz .wou_e
    or rcx, 0x80; mov byte ptr [WV_OUT + rax], cl; inc rax; jmp .wou_l
.wou_e:
    mov byte ptr [WV_OUT + rax], cl; inc rax; mov qword ptr [WV_OUT_LEN], rax; ret
wv_out_bs:                          # rdx = src, rcx = len
    mov rax, qword ptr [WV_OUT_LEN]; xor r8, r8
.wob_l:
    cmp r8, rcx; jge .wob_d; mov r9b, byte ptr [rdx + r8]; mov byte ptr [WV_OUT + rax], r9b; inc rax; inc r8; jmp .wob_l
.wob_d:
    mov qword ptr [WV_OUT_LEN], rax; ret

# Emit WASI decimal print of i32 on top of stack (uses local 0 = val, local 1 = pos)
wv_emit_print_i32:
    # local.set 0
    mov dl, 0x21; call wv_b; mov dl, 0x00; call wv_b
    # pos = 63; mem[63] = '\n'
    mov rdx, 63; call wv_i32_const; mov dl, 0x21; call wv_b; mov dl, 0x01; call wv_b
    mov rdx, 63; call wv_i32_const; mov rdx, 10; call wv_i32_const
    mov dl, 0x3a; call wv_b; mov dl, 0x00; call wv_b; mov dl, 0x00; call wv_b # i32.store8
    # block; loop
    mov dl, 0x02; call wv_b; mov dl, 0x40; call wv_b
    mov dl, 0x03; call wv_b; mov dl, 0x40; call wv_b
    # pos = pos - 1
    mov dl, 0x20; call wv_b; mov dl, 0x01; call wv_b
    mov rdx, 1; call wv_i32_const; mov dl, 0x6b; call wv_b
    mov dl, 0x22; call wv_b; mov dl, 0x01; call wv_b # local.tee 1
    # mem[pos] = (val % 10) + '0'
    mov dl, 0x20; call wv_b; mov dl, 0x00; call wv_b
    mov rdx, 10; call wv_i32_const; mov dl, 0x70; call wv_b # i32.rem_u
    mov rdx, 48; call wv_i32_const; mov dl, 0x6a; call wv_b # i32.add
    mov dl, 0x3a; call wv_b; mov dl, 0x00; call wv_b; mov dl, 0x00; call wv_b # i32.store8
    # val = val / 10; br_if 0 (loop)
    mov dl, 0x20; call wv_b; mov dl, 0x00; call wv_b
    mov rdx, 10; call wv_i32_const; mov dl, 0x6e; call wv_b # i32.div_u
    mov dl, 0x22; call wv_b; mov dl, 0x00; call wv_b # local.tee 0
    mov dl, 0x0d; call wv_b; mov dl, 0x00; call wv_b # br_if 0
    mov dl, 0x0b; call wv_b; mov dl, 0x0b; call wv_b # end loop, end block
    # iovec: [0] = pos, [4] = 64 - pos
    mov rdx, 0; call wv_i32_const; mov dl, 0x20; call wv_b; mov dl, 0x01; call wv_b
    mov dl, 0x36; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
    mov rdx, 4; call wv_i32_const; mov rdx, 64; call wv_i32_const
    mov dl, 0x20; call wv_b; mov dl, 0x01; call wv_b; mov dl, 0x6b; call wv_b
    mov dl, 0x36; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
    # fd_write(1, 0, 1, 8); drop
    mov rdx, 1; call wv_i32_const; mov rdx, 0; call wv_i32_const
    mov rdx, 1; call wv_i32_const; mov rdx, 8; call wv_i32_const
    mov dl, 0x10; call wv_b; mov dl, 0x00; call wv_b; mov dl, 0x1a; call wv_b
    ret

wv_tok:
    cmp rdi, qword ptr [WV_TOK_CNT]; jl .wvt_o
    mov rdi, qword ptr [WV_TOK_CNT]; test rdi, rdi; jz .wvt_z; dec rdi
.wvt_o: shl rdi, 5; lea rax, [TOK_BUF + rdi]; ret
.wvt_z: lea rax, [TOK_BUF]; ret
wv_cur: mov rdi, qword ptr [WV_POS]; jmp wv_tok
wv_ceq: push rdi; call wv_cur; pop rsi; mov rdi, rax; jmp tok_eq
wv_adv: inc qword ptr [WV_POS]; ret
wv_cp32:
    xor rcx, rcx
.wvc_l:
    cmp rcx, 31; jge .wvc_n; mov al, byte ptr [rsi + rcx]; test al, al; jz .wvc_n
    mov byte ptr [rdi + rcx], al; inc rcx; jmp .wvc_l
.wvc_n: mov byte ptr [rdi + rcx], 0; ret
wv_ti64:
    mov r8, qword ptr [rdi + 8]; mov r9, qword ptr [rdi + 16]; xor rax, rax; xor rcx, rcx
.wvi_l:
    cmp rcx, r9; jge .wvi_d; movzx edx, byte ptr [r8 + rcx]; sub edx, '0'; cmp edx, 9; ja .wvi_d
    imul rax, rax, 10; add rax, rdx; inc rcx; jmp .wvi_l
.wvi_d: ret

wv_en_add:
    mov rax, qword ptr [WV_EN_CNT]; cmp rax, 24; jge .wvea_d
    imul rcx, rax, 48; lea r8, [WV_EN + rcx]
    push rsi; push rdx; push r8; mov rsi, rdi; mov rdi, r8; call wv_cp32; pop r8; pop rdx; pop rsi
    mov qword ptr [r8 + 32], rsi; mov qword ptr [r8 + 40], rdx; inc qword ptr [WV_EN_CNT]
.wvea_d: ret
wv_en_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.wvef_l:
    cmp rbx, qword ptr [WV_EN_CNT]; jge .wvef_n
    imul rax, rbx, 48; lea rdi, [WV_EN + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .wvef_y; inc rbx; jmp .wvef_l
.wvef_y: imul rax, rbx, 48; lea rax, [WV_EN + rax]; pop r12; pop rbx; ret
.wvef_n: xor rax, rax; pop r12; pop rbx; ret
wv_st_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.wvsf_l:
    cmp rbx, qword ptr [WV_ST_CNT]; jge .wvsf_n
    mov rax, rbx; shl rax, 8; lea rdi, [WV_ST + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .wvsf_y; inc rbx; jmp .wvsf_l
.wvsf_y: mov rax, rbx; pop r12; pop rbx; ret
.wvsf_n: mov rax, -1; pop r12; pop rbx; ret
wv_st_foff:
    push rbx; push r12; push r13; mov r12, rsi
    mov rax, rdi; shl rax, 8; lea r13, [WV_ST + rax]; xor rbx, rbx
.wvfo_l:
    cmp rbx, qword ptr [r13 + 32]; jge .wvfo_n
    imul rax, rbx, 24; lea rdi, [r13 + 40 + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .wvfo_y; inc rbx; jmp .wvfo_l
.wvfo_y: mov rax, rbx; shl rax, 2; pop r13; pop r12; pop rbx; ret   # 4B per field in WASM i32
.wvfo_n: mov rax, -1; pop r13; pop r12; pop rbx; ret
wv_lc_add:                          # rdi=name, rsi=kind, rdx=extra, rcx=bytes -> rax=entry
    push rbx; push r12; push r13; push r14
    mov r12, rsi; mov r13, rdx; mov r14, rcx
    mov rax, qword ptr [WV_LC_CNT]; cmp rax, 32; jge .wvla_o
    shl rax, 6; lea rbx, [WV_LC + rax]
    mov rsi, rdi; mov rdi, rbx; call wv_cp32
    mov rax, qword ptr [WV_NEXT_ADDR]; mov qword ptr [rbx + 32], rax
    add rax, r14; mov qword ptr [WV_NEXT_ADDR], rax
    mov qword ptr [rbx + 48], r12; mov qword ptr [rbx + 56], r13
    inc qword ptr [WV_LC_CNT]; mov rax, rbx
    pop r14; pop r13; pop r12; pop rbx; ret
.wvla_o: lea rax, [WV_LC]; pop r14; pop r13; pop r12; pop rbx; ret
wv_lc_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.wvlf_l:
    cmp rbx, qword ptr [WV_LC_CNT]; jge .wvlf_n
    mov rax, rbx; shl rax, 6; lea rdi, [WV_LC + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .wvlf_y; inc rbx; jmp .wvlf_l
.wvlf_y: mov rax, rbx; shl rax, 6; lea rax, [WV_LC + rax]; pop r12; pop rbx; ret
.wvlf_n: xor rax, rax; pop r12; pop rbx; ret

# Emit WASM expression leaving i32 on top of stack
wv_expr:
    call wv_prim
.wvex_l:
    lea rdi, [wvp_plus]; call wv_ceq; test eax, eax; jz .wvex_m
    call wv_adv; call wv_prim; mov dl, 0x6a; call wv_b; jmp .wvex_l # i32.add
.wvex_m:
    lea rdi, [wvp_minus]; call wv_ceq; test eax, eax; jz .wvex_t
    call wv_adv; call wv_prim; mov dl, 0x6b; call wv_b; jmp .wvex_l # i32.sub
.wvex_t:
    lea rdi, [wvp_star]; call wv_ceq; test eax, eax; jz .wvex_d
    call wv_adv; call wv_prim; mov dl, 0x6c; call wv_b; jmp .wvex_l # i32.mul
.wvex_d: ret

wv_prim:
    push rbx; push r12
    call wv_cur; mov rbx, rax
    cmp qword ptr [rbx + 0], 2; jne .wvp_id
    call wv_adv; mov rdi, rbx; call wv_ti64; mov rdx, rax; call wv_i32_const
    pop r12; pop rbx; ret
.wvp_id:
    cmp qword ptr [rbx + 0], 1; jne .wvp_z
    mov rdi, rbx; lea rsi, [WV_TMP1]; call copy_tok_str; call wv_adv
    lea rdi, [wvp_dcol]; call wv_ceq; test eax, eax; jz .wvp_lc
    call wv_adv; call wv_cur; mov rdi, rax; lea rsi, [WV_TMP1]; call copy_tok_str; call wv_adv
.wvp_lc:
    lea rdi, [WV_TMP1]; call wv_lc_find; test rax, rax; jz .wvp_z
    mov rbx, rax; mov r12, qword ptr [rbx + 32]
    lea rdi, [wvp_dot]; call wv_ceq; test eax, eax; jz .wvpl_ld
    call wv_adv; call wv_cur; mov rdi, rax; lea rsi, [WV_TMP2]; call copy_tok_str; call wv_adv
    mov rdi, qword ptr [rbx + 56]; lea rsi, [WV_TMP2]; call wv_st_foff
    test rax, rax; js .wvp_z; add r12, rax
.wvpl_ld:
    mov rdx, r12; call wv_i32_const
    mov dl, 0x28; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b # i32.load
    pop r12; pop rbx; ret
.wvp_z:
    xor rdx, rdx; call wv_i32_const; pop r12; pop rbx; ret

wv_stmt:
    push rbx; push r12; push r13
    lea rdi, [wvp_semi]; call wv_ceq; test eax, eax; jz .wvs_let
    call wv_adv; jmp .wvs_d
.wvs_let:
    lea rdi, [wvk_let]; call wv_ceq; test eax, eax; jz .wvs_mat
    call wv_adv
    lea rdi, [wvk_mut]; call wv_ceq; test eax, eax; jz .wvsl_n; call wv_adv
.wvsl_n:
    call wv_cur; mov rdi, rax; lea rsi, [WV_TMP1]; call copy_tok_str; call wv_adv
.wvsl_eq:
    call wv_cur; cmp qword ptr [rax + 0], 0; je .wvs_d
    lea rdi, [wvp_eq]; call wv_ceq; test eax, eax; jnz .wvsl_v
    lea rdi, [wvp_semi]; call wv_ceq; test eax, eax; jnz .wvs_d
    call wv_adv; jmp .wvsl_eq
.wvsl_v:
    call wv_adv; sub rsp, 32; mov rdi, rsp; lea rsi, [WV_TMP1]; call wv_cp32
    call wv_cur; mov rdi, rax; lea rsi, [WV_TMP2]; call copy_tok_str
    lea rdi, [WV_TMP2]; call wv_st_find; test rax, rax; js .wvsl_en
    mov r12, rax; call wv_adv
    mov rdi, rsp; mov rsi, 1; mov rdx, r12; mov rcx, 32; call wv_lc_add
    mov r13, qword ptr [rax + 32]
    lea rdi, [wvp_lb]; call wv_ceq; test eax, eax; jz .wvsl_e; call wv_adv
.wvst_l:
    lea rdi, [wvp_rb]; call wv_ceq; test eax, eax; jnz .wvst_e
    call wv_cur; mov rdi, rax; lea rsi, [WV_TMP2]; call copy_tok_str; call wv_adv
    lea rdi, [wvp_col]; call wv_ceq; test eax, eax; jz .wvst_l; call wv_adv
    mov rdi, r12; lea rsi, [WV_TMP2]; call wv_st_foff
    push rax; add rax, r13; mov rdx, rax; call wv_i32_const; pop rax
    call wv_expr
    mov dl, 0x36; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b # i32.store
    lea rdi, [wvp_comma]; call wv_ceq; test eax, eax; jz .wvst_l; call wv_adv; jmp .wvst_l
.wvst_e: call wv_adv; jmp .wvsl_e
.wvsl_en:
    lea rdi, [WV_TMP2]; call wv_en_find; test rax, rax; jz .wvsl_ex
    mov r12, rax; call wv_adv
    mov rdi, rsp; mov rsi, 2; xor rdx, rdx; mov rcx, 8; call wv_lc_add
    mov r13, qword ptr [rax + 32]
    mov rdx, r13; call wv_i32_const; mov rdx, qword ptr [r12 + 32]; call wv_i32_const
    mov dl, 0x36; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
    lea rdi, [wvp_lp]; call wv_ceq; test eax, eax; jz .wvsl_e; call wv_adv
    lea rdx, [r13 + 4]; call wv_i32_const; call wv_expr
    mov dl, 0x36; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
    lea rdi, [wvp_rp]; call wv_ceq; test eax, eax; jz .wvsl_e; call wv_adv; jmp .wvsl_e
.wvsl_ex:
    mov rdi, rsp; xor rsi, rsi; xor rdx, rdx; mov rcx, 4; call wv_lc_add
    mov rdx, qword ptr [rax + 32]; call wv_i32_const; call wv_expr
    mov dl, 0x36; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
.wvsl_e:
    add rsp, 32
    lea rdi, [wvp_semi]; call wv_ceq; test eax, eax; jz .wvs_d; call wv_adv; jmp .wvs_d

.wvs_mat:
    lea rdi, [wvk_match]; call wv_ceq; test eax, eax; jz .wvs_pr
    call wv_adv; call wv_cur; mov rdi, rax; lea rsi, [WV_TMP1]; call copy_tok_str; call wv_adv
    lea rdi, [WV_TMP1]; call wv_lc_find; test rax, rax; jz .wvs_d
    mov r12, qword ptr [rax + 32]
    lea rdi, [wvp_lb]; call wv_ceq; test eax, eax; jz .wvs_d; call wv_adv
    xor r13, r13                    # nesting depth of `if` blocks
.wvm_l:
    lea rdi, [wvp_rb]; call wv_ceq; test eax, eax; jnz .wvm_e
    call wv_cur; mov rdi, rax; lea rsi, [WV_TMP1]; call copy_tok_str; call wv_adv
    lea rdi, [WV_TMP1]; call wv_en_find; test rax, rax; jz .wvm_w
    mov rbx, qword ptr [rax + 32]   # tag
    mov byte ptr [WV_TMP2], 0
    lea rdi, [wvp_lp]; call wv_ceq; test eax, eax; jz .wvm_c
    call wv_adv; call wv_cur; mov rdi, rax; lea rsi, [WV_TMP2]; call copy_tok_str; call wv_adv
    lea rdi, [wvp_rp]; call wv_ceq; test eax, eax; jz .wvm_c; call wv_adv
.wvm_c:
    # if (mem[r12] == tag) { ... } else { ... }
    mov rdx, r12; call wv_i32_const
    mov dl, 0x28; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
    mov rdx, rbx; call wv_i32_const
    mov dl, 0x46; call wv_b         # i32.eq
    mov dl, 0x04; call wv_b; mov dl, 0x40; call wv_b # if (void)
    cmp byte ptr [WV_TMP2], 0; je .wvm_f
    lea rdi, [WV_TMP2]; xor rsi, rsi; xor rdx, rdx; mov rcx, 4; call wv_lc_add
    mov rdx, qword ptr [rax + 32]; call wv_i32_const
    lea rdx, [r12 + 4]; call wv_i32_const
    mov dl, 0x28; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
    mov dl, 0x36; call wv_b; mov dl, 0x02; call wv_b; mov dl, 0x00; call wv_b
.wvm_f:
    lea rdi, [wvp_fat]; call wv_ceq; test eax, eax; jz .wvm_b; call wv_adv
.wvm_b:
    call wv_stmt
    mov dl, 0x05; call wv_b         # else
    inc r13
    lea rdi, [wvp_comma]; call wv_ceq; test eax, eax; jz .wvm_l; call wv_adv; jmp .wvm_l
.wvm_w:
    lea rdi, [wvp_fat]; call wv_ceq; test eax, eax; jz .wvm_wb; call wv_adv
.wvm_wb:
    call wv_stmt
    lea rdi, [wvp_comma]; call wv_ceq; test eax, eax; jz .wvm_l; call wv_adv; jmp .wvm_l
.wvm_e:
    call wv_adv
.wvm_cl:
    test r13, r13; jz .wvs_d; mov dl, 0x0b; call wv_b; dec r13; jmp .wvm_cl

.wvs_pr:
    lea rdi, [wvk_print]; call wv_ceq; test eax, eax; jnz .wvsp_g
    lea rdi, [wvk_println]; call wv_ceq; test eax, eax; jz .wvs_sk
.wvsp_g:
    call wv_adv
    lea rdi, [wvp_lp]; call wv_ceq; test eax, eax; jz .wvs_d; call wv_adv
    call wv_expr
    call wv_emit_print_i32
    lea rdi, [wvp_rp]; call wv_ceq; test eax, eax; jz .wvsp_s; call wv_adv
.wvsp_s:
    lea rdi, [wvp_semi]; call wv_ceq; test eax, eax; jz .wvs_d; call wv_adv; jmp .wvs_d
.wvs_sk:
    call wv_adv
.wvs_d:
    pop r13; pop r12; pop rbx; ret

.global compile_ax_v6_wasm
compile_ax_v6_wasm:
    push rbx; push r12; push r13; push r14; push r15
    push rdx
    mov qword ptr [WV_OUT_LEN], 0
    mov qword ptr [WV_BODY_LEN], 0
    mov qword ptr [WV_ST_CNT], 0
    mov qword ptr [WV_EN_CNT], 0
    mov qword ptr [WV_LC_CNT], 0
    mov qword ptr [WV_NEXT_ADDR], 256
    call lex_source
    mov qword ptr [WV_TOK_CNT], rax

    lea rdi, [wvk_ok];   mov rsi, 0; mov rdx, 1; call wv_en_add
    lea rdi, [wvk_err];  mov rsi, 1; mov rdx, 1; call wv_en_add
    lea rdi, [wvk_some]; mov rsi, 0; mov rdx, 1; call wv_en_add
    lea rdi, [wvk_none]; mov rsi, 1; mov rdx, 0; call wv_en_add

    xor r12, r12; xor r13, r13; mov r14, -1; mov r15, -1
.wvp1:
    cmp r12, qword ptr [WV_TOK_CNT]; jge .wvp1_d
    mov rdi, r12; call wv_tok; mov rbx, rax
    cmp qword ptr [rbx + 0], 0; je .wvp1_d
    mov rdi, rbx; lea rsi, [wvp_lb]; call tok_eq; test eax, eax; jz .wvp1_rb; inc r13; jmp .wvp1_n
.wvp1_rb:
    mov rdi, rbx; lea rsi, [wvp_rb]; call tok_eq; test eax, eax; jz .wvp1_kw; test r13, r13; jz .wvp1_n; dec r13; jmp .wvp1_n
.wvp1_kw:
    test r13, r13; jnz .wvp1_n
    mov rdi, rbx; lea rsi, [wvk_struct]; call tok_eq; test eax, eax; jz .wvp1_en
    inc r12; mov rdi, r12; call wv_tok; mov rdi, rax; lea rsi, [WV_TMP1]; call copy_tok_str
    mov rax, qword ptr [WV_ST_CNT]; cmp rax, 16; jge .wvp1_n
    shl rax, 8; lea rdi, [WV_ST + rax]; push rdi; lea rsi, [WV_TMP1]; call wv_cp32; pop r8
    mov qword ptr [r8 + 32], 0
.wvcs_o: inc r12; mov rdi, r12; call wv_tok; mov rdi, rax; lea rsi, [wvp_lb]; call tok_eq; test eax, eax; jz .wvcs_o
.wvcs_f:
    inc r12; mov rdi, r12; call wv_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [wvp_rb]; call tok_eq; test eax, eax; jnz .wvcs_d
    cmp qword ptr [rbx + 0], 1; jne .wvcs_f
    mov rdi, rbx; lea rsi, [WV_TMP1]; call copy_tok_str
    mov rcx, qword ptr [r8 + 32]; cmp rcx, 8; jge .wvcs_s
    imul rax, rcx, 24; lea rdi, [r8 + 40 + rax]; lea rsi, [WV_TMP1]; call wv_cp32; inc qword ptr [r8 + 32]
.wvcs_s:
    inc r12; mov rdi, r12; call wv_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [wvp_comma]; call tok_eq; test eax, eax; jnz .wvcs_f
    mov rdi, rbx; lea rsi, [wvp_rb]; call tok_eq; test eax, eax; jnz .wvcs_d; jmp .wvcs_s
.wvcs_d: inc qword ptr [WV_ST_CNT]; jmp .wvp1_n
.wvp1_en:
    mov rdi, rbx; lea rsi, [wvk_enum]; call tok_eq; test eax, eax; jz .wvp1_fn
.wvce_o: inc r12; mov rdi, r12; call wv_tok; mov rdi, rax; lea rsi, [wvp_lb]; call tok_eq; test eax, eax; jz .wvce_o
    xor r8, r8
.wvce_v:
    inc r12; mov rdi, r12; call wv_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [wvp_rb]; call tok_eq; test eax, eax; jnz .wvp1_n
    cmp qword ptr [rbx + 0], 1; jne .wvce_v
    mov rdi, rbx; lea rsi, [WV_TMP1]; call copy_tok_str
    push r8; lea rdi, [WV_TMP1]; mov rsi, r8; mov rdx, 1; call wv_en_add; pop r8; inc r8
.wvce_s:
    inc r12; mov rdi, r12; call wv_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [wvp_comma]; call tok_eq; test eax, eax; jnz .wvce_v
    mov rdi, rbx; lea rsi, [wvp_rb]; call tok_eq; test eax, eax; jnz .wvp1_n; jmp .wvce_s
.wvp1_fn:
    mov rdi, rbx; lea rsi, [wvk_fn]; call tok_eq; test eax, eax; jz .wvp1_n
    inc r12; mov rdi, r12; call wv_tok; mov rdi, rax; lea rsi, [WV_TMP1]; call copy_tok_str
    lea rdi, [WV_TMP1]; lea rsi, [wvk_main]; call str_eq; test rax, rax; jz .wvp1_n
.wvfm_o: inc r12; mov rdi, r12; call wv_tok; mov rdi, rax; lea rsi, [wvp_lb]; call tok_eq; test eax, eax; jz .wvfm_o
    lea r14, [r12 + 1]; mov rcx, 1
.wvfm_m:
    inc r12; cmp r12, qword ptr [WV_TOK_CNT]; jge .wvp1_d
    mov rdi, r12; call wv_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [wvp_lb]; call tok_eq; test eax, eax; jz .wvfm_r; inc rcx; jmp .wvfm_m
.wvfm_r:
    mov rdi, rbx; lea rsi, [wvp_rb]; call tok_eq; test eax, eax; jz .wvfm_m; dec rcx; jnz .wvfm_m
    mov r15, r12
.wvp1_n: inc r12; jmp .wvp1
.wvp1_d:
    test r14, r14; js .wv_end
    mov qword ptr [WV_POS], r14
.wv_bl: cmp qword ptr [WV_POS], r15; jge .wv_end; call wv_stmt; jmp .wv_bl
.wv_end:
    mov dl, 0x0b; call wv_b         # end _start

    # Emit WASI MVP module sections
    lea rdx, [wv_magic];      mov rcx, 8;  call wv_out_bs
    lea rdx, [wv_sec_type];   mov rcx, 14; call wv_out_bs
    lea rdx, [wv_sec_import]; mov rcx, 38; call wv_out_bs
    lea rdx, [wv_sec_func];   mov rcx, 4;  call wv_out_bs
    lea rdx, [wv_sec_mem];    mov rcx, 5;  call wv_out_bs
    lea rdx, [wv_sec_export]; mov rcx, 21; call wv_out_bs
    # Code section: 1 func with 1 local decl group (2 × i32 = 3 bytes: 0x01 0x02 0x7f)
    mov dl, 0x0a; call wv_out_b
    mov rbx, qword ptr [WV_BODY_LEN]; add rbx, 3   # body_size incl locals header
    mov rax, rbx; add rax, 2
    cmp rbx, 128; jl .wvc_s1; inc rax; cmp rbx, 16384; jl .wvc_s1; inc rax
.wvc_s1:
    mov rdx, rax; call wv_out_u
    mov dl, 0x01; call wv_out_b                    # 1 func
    mov rdx, rbx; call wv_out_u
    mov dl, 0x01; call wv_out_b                    # 1 local group
    mov dl, 0x02; call wv_out_b                    # 2 locals
    mov dl, 0x7f; call wv_out_b                    # i32
    lea rdx, [WV_BODY]; mov rcx, qword ptr [WV_BODY_LEN]; call wv_out_bs

    pop rdi; lea rsi, [WV_OUT]; mov rdx, qword ptr [WV_OUT_LEN]; mov rcx, 0644; call write_file_all
    test rax, rax; js .wv_err
    mov rax, qword ptr [WV_OUT_LEN]; pop r15; pop r14; pop r13; pop r12; pop rbx; ret
.wv_err:
    mov rax, -1; pop r15; pop r14; pop r13; pop r12; pop rbx; ret
