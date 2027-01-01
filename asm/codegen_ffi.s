.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v6.0.0 — True ELF64 Relocatable Object Emitter (`extern "C"` FFI)
# Emits a genuine System V AMD64 ELF64 ET_REL `.o` file:
#   - Exports global `main` (int main(void))
#   - Parses `extern "C" fn name(...) -> T;` prototypes
#   - Emits real `call rel32` + R_X86_64_PLT32 (-4) relocations in `.rela.text`
#   - Links directly with ANY C library via `cc out.o lib.c -o app`
#     (glibc, OpenSSL, SQLite, custom C libs, GPU/GUI toolkits!)
# ------------------------------------------------------------------

.equ FFI_MAX_EXT, 32
.equ FFI_MAX_REL, 64

.section .bss
.align 8
FFI_OBJ:        .skip 65536
FFI_TEXT:       .skip 16384
FFI_TEXT_LEN:   .skip 8
FFI_STR:        .skip 4096
FFI_STR_LEN:    .skip 8
FFI_RELA:       .skip FFI_MAX_REL * 24   # Elf64_Rela: r_offset(8), r_info(8), r_addend(8)
FFI_RELA_CNT:   .skip 8
FFI_EXT_CNT:    .skip 8
# Extern symbol: name[32], str_off(8), sym_idx(8)
FFI_EXT:        .skip FFI_MAX_EXT * 48
FFI_TOK_CNT:    .skip 8
FFI_POS:        .skip 8
FFI_TMP1:       .skip 64
FFI_LC_CNT:     .skip 8
FFI_LC:         .skip 32 * 48            # name[32], slot(8)

.section .rodata
ffi_shstr:
    .byte 0                              # 0: ""
    .asciz ".text"                       # 1
    .asciz ".rela.text"                  # 7
    .asciz ".symtab"                     # 18
    .asciz ".strtab"                     # 26
    .asciz ".shstrtab"                   # 34
    .asciz ".note.GNU-stack"             # 44
ffi_shstr_end:
.equ FFI_SHSTR_SZ, ffi_shstr_end - ffi_shstr

ffk_extern:     .asciz "extern"
ffk_fn:         .asciz "fn"
ffk_main:       .asciz "main"
ffk_let:        .asciz "let"
ffk_mut:        .asciz "mut"
ffk_return:     .asciz "return"
ffp_lb:         .asciz "{"
ffp_rb:         .asciz "}"
ffp_lp:         .asciz "("
ffp_rp:         .asciz ")"
ffp_comma:      .asciz ","
ffp_semi:       .asciz ";"
ffp_eq:         .asciz "="
ffp_plus:       .asciz "+"
ffp_minus:      .asciz "-"
ffp_star:       .asciz "*"

.text

ff_tb:                              # dil = byte into FFI_TEXT
    mov rax, qword ptr [FFI_TEXT_LEN]; mov byte ptr [FFI_TEXT + rax], dil; inc rax; mov qword ptr [FFI_TEXT_LEN], rax; ret
ff_t4:                              # edi = u32
    mov rax, qword ptr [FFI_TEXT_LEN]; mov dword ptr [FFI_TEXT + rax], edi; add rax, 4; mov qword ptr [FFI_TEXT_LEN], rax; ret
ff_t8:                              # rdi = u64
    mov rax, qword ptr [FFI_TEXT_LEN]; mov qword ptr [FFI_TEXT + rax], rdi; add rax, 8; mov qword ptr [FFI_TEXT_LEN], rax; ret

ff_str_add:                         # rdi = cstr -> rax = offset in FFI_STR
    mov rax, qword ptr [FFI_STR_LEN]; push rax; xor rcx, rcx
.fsa_l:
    mov dl, byte ptr [rdi + rcx]; mov byte ptr [FFI_STR + rax], dl; inc rax; inc rcx
    test dl, dl; jnz .fsa_l
    mov qword ptr [FFI_STR_LEN], rax; pop rax; ret

ff_tok:
    cmp rdi, qword ptr [FFI_TOK_CNT]; jl .ft_o
    mov rdi, qword ptr [FFI_TOK_CNT]; test rdi, rdi; jz .ft_z; dec rdi
.ft_o: shl rdi, 5; lea rax, [TOK_BUF + rdi]; ret
.ft_z: lea rax, [TOK_BUF]; ret
ff_cur: mov rdi, qword ptr [FFI_POS]; jmp ff_tok
ff_ceq: push rdi; call ff_cur; pop rsi; mov rdi, rax; jmp tok_eq
ff_adv: inc qword ptr [FFI_POS]; ret
ff_cp32:
    xor rcx, rcx
.fcp_l:
    cmp rcx, 31; jge .fcp_n; mov al, byte ptr [rsi + rcx]; test al, al; jz .fcp_n
    mov byte ptr [rdi + rcx], al; inc rcx; jmp .fcp_l
.fcp_n: mov byte ptr [rdi + rcx], 0; ret
ff_ti64:
    mov r8, qword ptr [rdi + 8]; mov r9, qword ptr [rdi + 16]; xor rax, rax; xor rcx, rcx
.fti_l:
    cmp rcx, r9; jge .fti_d; movzx edx, byte ptr [r8 + rcx]; sub edx, '0'; cmp edx, 9; ja .fti_d
    imul rax, rax, 10; add rax, rdx; inc rcx; jmp .fti_l
.fti_d: ret

ff_ext_find:                        # rdi = cstr -> rax = sym_idx (or 0 if not found)
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.fef_l:
    cmp rbx, qword ptr [FFI_EXT_CNT]; jge .fef_n
    imul rax, rbx, 48; lea rdi, [FFI_EXT + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .fef_y; inc rbx; jmp .fef_l
.fef_y: imul rax, rbx, 48; mov rax, qword ptr [FFI_EXT + rax + 40]; pop r12; pop rbx; ret
.fef_n: xor rax, rax; pop r12; pop rbx; ret

ff_lc_add:
    mov rax, qword ptr [FFI_LC_CNT]; cmp rax, 32; jge .fla_o
    imul rcx, rax, 48; lea r8, [FFI_LC + rcx]
    push r8; push rax; mov rsi, rdi; mov rdi, r8; call ff_cp32; pop rax; pop r8
    mov qword ptr [r8 + 32], rax; inc qword ptr [FFI_LC_CNT]; ret
.fla_o: xor rax, rax; ret
ff_lc_find:
    push rbx; push r12; mov r12, rdi; xor rbx, rbx
.flf_l:
    cmp rbx, qword ptr [FFI_LC_CNT]; jge .flf_n
    imul rax, rbx, 48; lea rdi, [FFI_LC + rax]; mov rsi, r12; call str_eq
    test rax, rax; jnz .flf_y; inc rbx; jmp .flf_l
.flf_y: imul rax, rbx, 48; mov rax, qword ptr [FFI_LC + rax + 32]; pop r12; pop rbx; ret
.flf_n: mov rax, -1; pop r12; pop rbx; ret

ff_emit_load:                       # rdi = slot -> mov rax, [rbp - 8*(slot+1)]
    inc rdi; shl rdi, 3; neg rdi; push rdi
    mov dil, 0x48; call ff_tb; mov dil, 0x8b; call ff_tb; mov dil, 0x85; call ff_tb; pop rdi; jmp ff_t4
ff_emit_store:                      # rdi = slot -> mov [rbp - 8*(slot+1)], rax
    inc rdi; shl rdi, 3; neg rdi; push rdi
    mov dil, 0x48; call ff_tb; mov dil, 0x89; call ff_tb; mov dil, 0x85; call ff_tb; pop rdi; jmp ff_t4

ff_expr:
    call ff_prim
.ffex_l:
    lea rdi, [ffp_plus]; call ff_ceq; test eax, eax; jz .ffex_m
    call ff_adv; mov dil, 0x50; call ff_tb; call ff_prim
    mov dil, 0x59; call ff_tb; mov dil, 0x48; call ff_tb; mov dil, 0x01; call ff_tb; mov dil, 0xc8; call ff_tb; jmp .ffex_l
.ffex_m:
    lea rdi, [ffp_minus]; call ff_ceq; test eax, eax; jz .ffex_t
    call ff_adv; mov dil, 0x50; call ff_tb; call ff_prim
    mov dil, 0x48; call ff_tb; mov dil, 0x89; call ff_tb; mov dil, 0xc1; call ff_tb
    mov dil, 0x58; call ff_tb; mov dil, 0x48; call ff_tb; mov dil, 0x29; call ff_tb; mov dil, 0xc8; call ff_tb; jmp .ffex_l
.ffex_t:
    lea rdi, [ffp_star]; call ff_ceq; test eax, eax; jz .ffex_d
    call ff_adv; mov dil, 0x50; call ff_tb; call ff_prim
    mov dil, 0x59; call ff_tb; mov dil, 0x48; call ff_tb; mov dil, 0x0f; call ff_tb; mov dil, 0xaf; call ff_tb; mov dil, 0xc1; call ff_tb; jmp .ffex_l
.ffex_d: ret

ff_prim:
    push rbx; push r12
    call ff_cur; mov rbx, rax
    cmp qword ptr [rbx + 0], 2; jne .ffp_id
    call ff_adv; mov rdi, rbx; call ff_ti64
    push rax; mov dil, 0x48; call ff_tb; mov dil, 0xb8; call ff_tb; pop rdi; call ff_t8
    pop r12; pop rbx; ret
.ffp_id:
    cmp qword ptr [rbx + 0], 1; jne .ffp_z
    mov rdi, rbx; lea rsi, [FFI_TMP1]; call copy_tok_str; call ff_adv
    # Check extern "C" call `sym(args...)`!
    lea rdi, [FFI_TMP1]; call ff_ext_find
    test rax, rax; jz .ffp_lc
    mov r12, rax                    # sym_idx in .symtab
    # Parse args onto stack
    xor rbx, rbx
    lea rdi, [ffp_lp]; call ff_ceq; test eax, eax; jz .ffp_call
    call ff_adv
.ffa_l:
    lea rdi, [ffp_rp]; call ff_ceq; test eax, eax; jnz .ffa_e
    call ff_cur; cmp qword ptr [rax + 0], 0; je .ffa_e
    call ff_expr; mov dil, 0x50; call ff_tb; inc rbx
    lea rdi, [ffp_comma]; call ff_ceq; test eax, eax; jz .ffa_l; call ff_adv; jmp .ffa_l
.ffa_e: call ff_adv
.ffa_p:
    test rbx, rbx; jz .ffp_call; dec rbx
    cmp rbx, 0; jne .fa1; mov dil, 0x5f; call ff_tb; jmp .ffa_p
.fa1: cmp rbx, 1; jne .fa2; mov dil, 0x5e; call ff_tb; jmp .ffa_p
.fa2: cmp rbx, 2; jne .fa3; mov dil, 0x5a; call ff_tb; jmp .ffa_p
.fa3: cmp rbx, 3; jne .fa4; mov dil, 0x59; call ff_tb; jmp .ffa_p
.fa4: cmp rbx, 4; jne .fa5; mov dil, 0x41; call ff_tb; mov dil, 0x58; call ff_tb; jmp .ffa_p
.fa5: mov dil, 0x41; call ff_tb; mov dil, 0x59; call ff_tb; jmp .ffa_p
.ffp_call:
    # Emit `call rel32` + R_X86_64_PLT32 (type=4, addend=-4) relocation!
    mov dil, 0xe8; call ff_tb
    mov rcx, qword ptr [FFI_RELA_CNT]; cmp rcx, FFI_MAX_REL; jge .ffp_c0
    imul rax, rcx, 24; lea r8, [FFI_RELA + rax]
    mov rdx, qword ptr [FFI_TEXT_LEN]; mov qword ptr [r8 + 0], rdx   # r_offset
    mov rax, r12; shl rax, 32; or rax, 4; mov qword ptr [r8 + 8], rax # (sym<<32)|R_X86_64_PLT32
    mov qword ptr [r8 + 16], -4                                      # r_addend
    inc qword ptr [FFI_RELA_CNT]
.ffp_c0:
    xor edi, edi; call ff_t4
    pop r12; pop rbx; ret
.ffp_lc:
    lea rdi, [FFI_TMP1]; call ff_lc_find
    test rax, rax; js .ffp_z
    mov rdi, rax; call ff_emit_load
    pop r12; pop rbx; ret
.ffp_z:
    mov dil, 0x31; call ff_tb; mov dil, 0xc0; call ff_tb
    pop r12; pop rbx; ret

ff_stmt:
    lea rdi, [ffp_semi]; call ff_ceq; test eax, eax; jz .ffs_let
    call ff_adv; ret
.ffs_let:
    lea rdi, [ffk_let]; call ff_ceq; test eax, eax; jz .ffs_ret
    call ff_adv
    lea rdi, [ffk_mut]; call ff_ceq; test eax, eax; jz .ffsl_n; call ff_adv
.ffsl_n:
    call ff_cur; mov rdi, rax; lea rsi, [FFI_TMP1]; call copy_tok_str; call ff_adv
    sub rsp, 32; mov rdi, rsp; lea rsi, [FFI_TMP1]; call ff_cp32
.ffsl_eq:
    call ff_cur; cmp qword ptr [rax + 0], 0; je .ffsl_e
    lea rdi, [ffp_eq]; call ff_ceq; test eax, eax; jnz .ffsl_v
    lea rdi, [ffp_semi]; call ff_ceq; test eax, eax; jnz .ffsl_e
    call ff_adv; jmp .ffsl_eq
.ffsl_v:
    call ff_adv; call ff_expr
    mov rdi, rsp; call ff_lc_add; mov rdi, rax; call ff_emit_store
.ffsl_e:
    add rsp, 32; lea rdi, [ffp_semi]; call ff_ceq; test eax, eax; jz .ffsd; call ff_adv
.ffsd: ret
.ffs_ret:
    lea rdi, [ffk_return]; call ff_ceq; test eax, eax; jz .ffs_ex
    call ff_adv
    lea rdi, [ffp_semi]; call ff_ceq; test eax, eax; jnz .ffsr_e; call ff_expr
.ffsr_e:
    mov dil, 0xc9; call ff_tb; mov dil, 0xc3; call ff_tb
    lea rdi, [ffp_semi]; call ff_ceq; test eax, eax; jz .ffsd; call ff_adv; ret
.ffs_ex:
    call ff_expr; lea rdi, [ffp_semi]; call ff_ceq; test eax, eax; jz .ffsd; call ff_adv; ret

# compile_ax_to_obj64(rdi=src, rsi=len, rdx=out_o_path) -> rax=size or -1
.global compile_ax_to_obj64
compile_ax_to_obj64:
    push rbx; push r12; push r13; push r14; push r15
    push rdx
    mov qword ptr [FFI_TEXT_LEN], 0
    mov qword ptr [FFI_STR_LEN], 0
    mov qword ptr [FFI_RELA_CNT], 0
    mov qword ptr [FFI_EXT_CNT], 0
    mov qword ptr [FFI_LC_CNT], 0
    call lex_source
    mov qword ptr [FFI_TOK_CNT], rax

    # .strtab: "\0main\0" (sym 0=NULL, sym 1=.text, sym 2=main, sym 3+=externs)
    mov byte ptr [FFI_STR], 0
    mov qword ptr [FFI_STR_LEN], 1
    lea rdi, [ffk_main]; call ff_str_add   # off 1 = "main"

    # Pass 1: collect `extern "C" fn NAME` and find `fn main`
    xor r12, r12; mov r14, -1; mov r15, -1
.ffp1:
    cmp r12, qword ptr [FFI_TOK_CNT]; jge .ffp1_d
    mov rdi, r12; call ff_tok; mov rbx, rax
    cmp qword ptr [rbx + 0], 0; je .ffp1_d
    mov rdi, rbx; lea rsi, [ffk_extern]; call tok_eq; test eax, eax; jz .ffp1_fn
    # skip optional "C" string then expect `fn NAME`
    inc r12; mov rdi, r12; call ff_tok
    cmp qword ptr [rax + 0], 4; jne .ff_exfn; inc r12
.ff_exfn:
    mov rdi, r12; call ff_tok; mov rdi, rax; lea rsi, [ffk_fn]; call tok_eq; test eax, eax; jz .ffp1_n
    inc r12; mov rdi, r12; call ff_tok; mov rdi, rax; lea rsi, [FFI_TMP1]; call copy_tok_str
    mov rax, qword ptr [FFI_EXT_CNT]; cmp rax, FFI_MAX_EXT; jge .ffp1_n
    imul rcx, rax, 48; lea r8, [FFI_EXT + rcx]
    push r8; push rax
    mov rdi, r8; lea rsi, [FFI_TMP1]; call ff_cp32
    lea rdi, [FFI_TMP1]; call ff_str_add
    pop rcx; pop r8
    mov qword ptr [r8 + 32], rax           # str_off
    add rcx, 3
    mov qword ptr [r8 + 40], rcx           # sym_idx (3 + i)
    inc qword ptr [FFI_EXT_CNT]
    jmp .ffp1_n
.ffp1_fn:
    mov rdi, rbx; lea rsi, [ffk_fn]; call tok_eq; test eax, eax; jz .ffp1_n
    inc r12; mov rdi, r12; call ff_tok; mov rdi, rax; lea rsi, [FFI_TMP1]; call copy_tok_str
    lea rdi, [FFI_TMP1]; lea rsi, [ffk_main]; call str_eq; test rax, rax; jz .ffp1_n
.ffm_o: inc r12; mov rdi, r12; call ff_tok; mov rdi, rax; lea rsi, [ffp_lb]; call tok_eq; test eax, eax; jz .ffm_o
    lea r14, [r12 + 1]; mov rcx, 1
.ffm_m:
    inc r12; cmp r12, qword ptr [FFI_TOK_CNT]; jge .ffp1_d
    mov rdi, r12; call ff_tok; mov rbx, rax
    mov rdi, rbx; lea rsi, [ffp_lb]; call tok_eq; test eax, eax; jz .ffm_r; inc rcx; jmp .ffm_m
.ffm_r:
    mov rdi, rbx; lea rsi, [ffp_rb]; call tok_eq; test eax, eax; jz .ffm_m; dec rcx; jnz .ffm_m
    mov r15, r12
.ffp1_n: inc r12; jmp .ffp1
.ffp1_d:
    # Emit main prologue: push rbp; mov rbp, rsp; sub rsp, 256
    mov dil, 0x55; call ff_tb
    mov dil, 0x48; call ff_tb; mov dil, 0x89; call ff_tb; mov dil, 0xe5; call ff_tb
    mov dil, 0x48; call ff_tb; mov dil, 0x81; call ff_tb; mov dil, 0xec; call ff_tb; mov edi, 256; call ff_t4
    test r14, r14; js .ff_ep
    mov qword ptr [FFI_POS], r14
.ff_bl: cmp qword ptr [FFI_POS], r15; jge .ff_ep; call ff_stmt; jmp .ff_bl
.ff_ep:
    mov dil, 0x31; call ff_tb; mov dil, 0xc0; call ff_tb
    mov dil, 0xc9; call ff_tb; mov dil, 0xc3; call ff_tb

    # Assemble ELF64 ET_REL into FFI_OBJ (zero first 64B header)
    lea rdi, [FFI_OBJ]; mov rsi, 64; call mem_zero
    mov rbx, 64                            # write cursor

    # 1. .text
    mov r12, rbx                           # text_off
    mov rcx, qword ptr [FFI_TEXT_LEN]; xor rdx, rdx
.fo_tx: cmp rdx, rcx; jge .fo_txd; mov al, byte ptr [FFI_TEXT + rdx]; mov byte ptr [FFI_OBJ + rbx], al; inc rbx; inc rdx; jmp .fo_tx
.fo_txd: add rbx, 7; and rbx, -8

    # 2. .rela.text
    mov r13, rbx                           # rela_off
    mov rcx, qword ptr [FFI_RELA_CNT]; imul rcx, rcx, 24; xor rdx, rdx
.fo_rl: cmp rdx, rcx; jge .fo_rld; mov al, byte ptr [FFI_RELA + rdx]; mov byte ptr [FFI_OBJ + rbx], al; inc rbx; inc rdx; jmp .fo_rl
.fo_rld: add rbx, 7; and rbx, -8

    # 3. .symtab: (3 + FFI_EXT_CNT) × 24B
    mov r14, rbx                           # sym_off
    mov r8, qword ptr [FFI_EXT_CNT]; add r8, 3; imul r9, r8, 24
    xor rcx, rcx
.fo_sz: cmp rcx, r9; jge .fo_szd; mov byte ptr [FFI_OBJ + rbx + rcx], 0; inc rcx; jmp .fo_sz
.fo_szd:
    # sym[1] = .text section local (STT_SECTION=3, shndx=1)
    mov byte ptr [FFI_OBJ + r14 + 24 + 4], 0x03
    mov word ptr [FFI_OBJ + r14 + 24 + 6], 1
    # sym[2] = main global func (STB_GLOBAL|STT_FUNC=0x12, shndx=1, size=FFI_TEXT_LEN)
    mov dword ptr [FFI_OBJ + r14 + 48 + 0], 1
    mov byte  ptr [FFI_OBJ + r14 + 48 + 4], 0x12
    mov word  ptr [FFI_OBJ + r14 + 48 + 6], 1
    mov rax, qword ptr [FFI_TEXT_LEN]; mov qword ptr [FFI_OBJ + r14 + 48 + 16], rax
    # sym[3+i] = extern UND global (st_info=0x10 STB_GLOBAL, shndx=0 SHN_UNDEF)
    xor rcx, rcx
.fo_es:
    cmp rcx, qword ptr [FFI_EXT_CNT]; jge .fo_esd
    imul rax, rcx, 48; mov edx, dword ptr [FFI_EXT + rax + 32]
    lea r10, [rcx + 3]; imul r10, r10, 24
    mov dword ptr [FFI_OBJ + r14 + r10 + 0], edx
    mov byte  ptr [FFI_OBJ + r14 + r10 + 4], 0x10
    mov word  ptr [FFI_OBJ + r14 + r10 + 6], 0
    inc rcx; jmp .fo_es
.fo_esd: add rbx, r9

    # 4. .strtab
    mov r15, rbx                           # str_off
    mov rcx, qword ptr [FFI_STR_LEN]; xor rdx, rdx
.fo_st: cmp rdx, rcx; jge .fo_std; mov al, byte ptr [FFI_STR + rdx]; mov byte ptr [FFI_OBJ + rbx], al; inc rbx; inc rdx; jmp .fo_st
.fo_std:

    # 5. .shstrtab
    mov r10, rbx                           # shstr_off
    xor rdx, rdx
.fo_shs: cmp rdx, FFI_SHSTR_SZ; jge .fo_shsd; mov al, byte ptr [ffi_shstr + rdx]; mov byte ptr [FFI_OBJ + rbx], al; inc rbx; inc rdx; jmp .fo_shs
.fo_shsd: add rbx, 7; and rbx, -8

    # 6. Section Header Table (7 × 64 = 448B; [6] = .note.GNU-stack non-exec)
    mov r11, rbx                           # shoff
    xor rcx, rcx
.fo_hz: cmp rcx, 448; jge .fo_hzd; mov qword ptr [FFI_OBJ + rbx + rcx], 0; add rcx, 8; jmp .fo_hz
.fo_hzd:
    lea rdi, [FFI_OBJ + r11 + 64]          # [1] .text
    mov dword ptr [rdi + 0], 1; mov dword ptr [rdi + 4], 1; mov qword ptr [rdi + 8], 6
    mov qword ptr [rdi + 24], r12; mov rax, qword ptr [FFI_TEXT_LEN]; mov qword ptr [rdi + 32], rax
    mov qword ptr [rdi + 48], 16
    lea rdi, [FFI_OBJ + r11 + 128]         # [2] .rela.text (SHT_RELA=4, link=3(.symtab), info=1(.text), entsize=24)
    mov dword ptr [rdi + 0], 7; mov dword ptr [rdi + 4], 4; mov qword ptr [rdi + 24], r13
    mov rax, qword ptr [FFI_RELA_CNT]; imul rax, rax, 24; mov qword ptr [rdi + 32], rax
    mov dword ptr [rdi + 40], 3; mov dword ptr [rdi + 44], 1; mov qword ptr [rdi + 48], 8; mov qword ptr [rdi + 56], 24
    lea rdi, [FFI_OBJ + r11 + 192]         # [3] .symtab (link=4(.strtab), info=2(first global))
    mov dword ptr [rdi + 0], 18; mov dword ptr [rdi + 4], 2; mov qword ptr [rdi + 24], r14
    mov qword ptr [rdi + 32], r9; mov dword ptr [rdi + 40], 4; mov dword ptr [rdi + 44], 2
    mov qword ptr [rdi + 48], 8; mov qword ptr [rdi + 56], 24
    lea rdi, [FFI_OBJ + r11 + 256]         # [4] .strtab
    mov dword ptr [rdi + 0], 26; mov dword ptr [rdi + 4], 3; mov qword ptr [rdi + 24], r15
    mov rax, qword ptr [FFI_STR_LEN]; mov qword ptr [rdi + 32], rax; mov qword ptr [rdi + 48], 1
    lea rdi, [FFI_OBJ + r11 + 320]         # [5] .shstrtab
    mov dword ptr [rdi + 0], 34; mov dword ptr [rdi + 4], 3; mov qword ptr [rdi + 24], r10
    mov qword ptr [rdi + 32], FFI_SHSTR_SZ; mov qword ptr [rdi + 48], 1
    lea rdi, [FFI_OBJ + r11 + 384]         # [6] .note.GNU-stack (PROGBITS=1, flags=0 -> non-exec stack)
    mov dword ptr [rdi + 0], 44; mov dword ptr [rdi + 4], 1; mov qword ptr [rdi + 48], 1
    add rbx, 448

    # ELF64 ET_REL Header
    mov dword ptr [FFI_OBJ + 0],  0x464c457f
    mov byte  ptr [FFI_OBJ + 4],  2
    mov byte  ptr [FFI_OBJ + 5],  1
    mov byte  ptr [FFI_OBJ + 6],  1
    mov word  ptr [FFI_OBJ + 16], 1        # ET_REL
    mov word  ptr [FFI_OBJ + 18], 62       # EM_X86_64
    mov dword ptr [FFI_OBJ + 20], 1
    mov qword ptr [FFI_OBJ + 40], r11      # e_shoff
    mov word  ptr [FFI_OBJ + 52], 64       # e_ehsize
    mov word  ptr [FFI_OBJ + 58], 64       # e_shentsize
    mov word  ptr [FFI_OBJ + 60], 7        # e_shnum
    mov word  ptr [FFI_OBJ + 62], 5        # e_shstrndx

    pop rdi; lea rsi, [FFI_OBJ]; mov rdx, rbx; mov rcx, 0644; call write_file_all
    test rax, rax; js .ff_err
    mov rax, rbx; pop r15; pop r14; pop r13; pop r12; pop rbx; ret
.ff_err:
    mov rax, -1; pop r15; pop r14; pop r13; pop r12; pop rbx; ret
