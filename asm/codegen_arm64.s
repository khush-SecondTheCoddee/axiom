.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v2.0 (Stable 1.0) — Direct Linux ARM64 (AArch64) ELF64 Emitter
# Cross-compiles .ax straight to standalone static ARM64 ELF64 executables
# using raw 32-bit AArch64 opcodes and Linux ARM64 syscalls:
#   SYS_WRITE = 64  (x0=fd, x1=buf, x2=len, x8=64, svc #0)
#   SYS_EXIT  = 93  (x0=code, x8=93, svc #0)
# ZERO cross-compiler, ZERO libc, ZERO external tools required!
# ------------------------------------------------------------------

.equ A64_BASE_VADDR, 0x00400000
.equ A64_HDR_TOTAL,  120            # 64 (ELF64 hdr) + 56 (1 PT_LOAD RX hdr)

.section .bss
.align 8
A64_LEN:        .skip 8
A64_RO_LEN:     .skip 8
A64_PATCH_CNT:  .skip 8
A64_CONST_CNT:  .skip 8
A64_VAR_CNT:    .skip 8
A64_BIN:        .skip 65536
A64_RO:         .skip 32768
# Patch (16 bytes): code_off_of_adr(8), ro_off(8)
A64_PATCHES:    .skip 256 * 16
# Const (40 bytes): name(32), val(8)
A64_CONSTS:     .skip 64 * 40
# Var (48 bytes): name(32), kind(8: 0=int, 1=ro_str), val_or_packed(8)
A64_VARS:       .skip 64 * 48
A64_TMP_NAME:   .skip 64
A64_TMP_STR:    .skip 1024

.section .rodata
a64_kw_const:   .asciz "const "
a64_kw_let:     .asciz "let "
a64_kw_mut:     .asciz "mut "
a64_kw_print:   .asciz "print("
a64_kw_escape:  .asciz "escape_html(\""
a64_kw_cteq:    .asciz "const_time_eq(\""
a64_kw_axfm:    .asciz "axfm_fb_pipe_run("
a64_kw_main:    .asciz "fn main("

.text

a64_emit_u32:
    mov  rax, qword ptr [A64_LEN]
    mov  dword ptr [A64_BIN + rax], edi
    add  rax, 4
    mov  qword ptr [A64_LEN], rax
    ret

a64_emit_bytes:
    mov  rax, qword ptr [A64_LEN]
    xor  rcx, rcx
.aeb_l:
    cmp  rcx, rsi
    jge  .aeb_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [A64_BIN + rax], dl
    inc  rax
    inc  rcx
    jmp  .aeb_l
.aeb_d:
    mov  qword ptr [A64_LEN], rax
    ret

a64_ro_bytes:
    mov  rax, qword ptr [A64_RO_LEN]
    push rax
    xor  rcx, rcx
.arb_l:
    cmp  rcx, rsi
    jge  .arb_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [A64_RO + rax], dl
    inc  rax
    inc  rcx
    jmp  .arb_l
.arb_d:
    mov  qword ptr [A64_RO_LEN], rax
    pop  rax
    ret

# Hardened HTML escaper (escapes <, >, &, ", ')
a64_ro_esc_html:
    push rbx
    push r12
    push r13
    mov  r12, rdi
    mov  r13, rsi
    mov  rbx, qword ptr [A64_RO_LEN]
    push rbx
    xor  rcx, rcx
.aeh_l:
    cmp  rcx, r13
    jge  .aeh_d
    mov  al, byte ptr [r12 + rcx]
    cmp  al, '<'
    je   .aeh_lt
    cmp  al, '>'
    je   .aeh_gt
    cmp  al, '&'
    je   .aeh_amp
    cmp  al, '"'
    je   .aeh_qt
    cmp  al, 39
    je   .aeh_ap
    mov  byte ptr [A64_RO + rbx], al
    inc  rbx
    jmp  .aeh_n
.aeh_lt:
    mov  dword ptr [A64_RO + rbx], 0x3b746c26
    add  rbx, 4
    jmp  .aeh_n
.aeh_gt:
    mov  dword ptr [A64_RO + rbx], 0x3b746726
    add  rbx, 4
    jmp  .aeh_n
.aeh_amp:
    mov  dword ptr [A64_RO + rbx], 0x706d6126
    mov  byte ptr [A64_RO + rbx + 4], ';'
    add  rbx, 5
    jmp  .aeh_n
.aeh_qt:
    mov  dword ptr [A64_RO + rbx], 0x6f757126
    mov  word ptr [A64_RO + rbx + 4], 0x3b74
    add  rbx, 6
    jmp  .aeh_n
.aeh_ap:
    mov  dword ptr [A64_RO + rbx], 0x39332326
    mov  byte ptr [A64_RO + rbx + 4], ';'
    add  rbx, 5
.aeh_n:
    inc  rcx
    jmp  .aeh_l
.aeh_d:
    mov  byte ptr [A64_RO + rbx], 10
    inc  rbx
    mov  qword ptr [A64_RO_LEN], rbx
    pop  rax
    mov  rdx, rbx
    sub  rdx, rax
    pop  r13
    pop  r12
    pop  rbx
    ret

# Emit AArch64 write(1, ro_off, len)
a64_emit_write_ro:
    push rdi
    push rsi
    # movz x0, #1 -> 0xd2800020
    mov  edi, 0xd2800020
    call a64_emit_u32
    # adr x1, <patched> -> 0x10000001
    mov  rax, qword ptr [A64_LEN]
    mov  rcx, qword ptr [A64_PATCH_CNT]
    shl  rcx, 4
    mov  qword ptr [A64_PATCHES + rcx + 0], rax
    pop  rsi
    pop  rdi
    mov  qword ptr [A64_PATCHES + rcx + 8], rdi
    inc  qword ptr [A64_PATCH_CNT]
    push rsi
    mov  edi, 0x10000001
    call a64_emit_u32
    # movz x2, #len -> 0xd2800002 | ((len & 0xffff) << 5)
    pop  rax
    and  eax, 0xffff
    shl  eax, 5
    or   eax, 0xd2800002
    mov  edi, eax
    call a64_emit_u32
    # movz x8, #64 (SYS_WRITE) -> 0xd2800808
    mov  edi, 0xd2800808
    call a64_emit_u32
    # svc #0 -> 0xd4000001
    mov  edi, 0xd4000001
    call a64_emit_u32
    ret

a64_skip_ws:
    mov  rax, rdi
.aws_l:
    mov  cl, byte ptr [rax]
    cmp  cl, ' '
    je   .aws_n
    cmp  cl, 9
    je   .aws_n
    ret
.aws_n:
    inc  rax
    jmp  .aws_l

a64_parse_id:
    xor  rcx, rcx
.api_l:
    mov  dl, byte ptr [rdi + rcx]
    cmp  dl, '_'
    je   .api_ok
    cmp  dl, 'a'
    jl   .api_u
    cmp  dl, 'z'
    jle  .api_ok
.api_u:
    cmp  dl, 'A'
    jl   .api_d
    cmp  dl, 'Z'
    jle  .api_ok
.api_d:
    cmp  dl, '0'
    jl   .api_end
    cmp  dl, '9'
    jle  .api_ok
    jmp  .api_end
.api_ok:
    cmp  rcx, 30
    jge  .api_end
    mov  byte ptr [rsi + rcx], dl
    inc  rcx
    jmp  .api_l
.api_end:
    mov  byte ptr [rsi + rcx], 0
    lea  rax, [rdi + rcx]
    ret

a64_parse_int:
    xor  rax, rax
    xor  r8, r8
    xor  rcx, rcx
    cmp  byte ptr [rdi], '-'
    jne  .aint_l
    mov  r8, 1
    inc  rdi
.aint_l:
    mov  dl, byte ptr [rdi + rcx]
    cmp  dl, '0'
    jl   .aint_e
    cmp  dl, '9'
    jg   .aint_e
    imul rax, rax, 10
    sub  dl, '0'
    movzx r9, dl
    add  rax, r9
    inc  rcx
    jmp  .aint_l
.aint_e:
    test rcx, rcx
    jz   .aint_no
    test r8, r8
    jz   .aint_ok
    neg  rax
.aint_ok:
    mov  rdx, 1
    ret
.aint_no:
    xor  rdx, rdx
    ret

# compile_ax_to_arm64(rdi=src_buf, rsi=src_len, rdx=out_path) -> rax = bytes (or -1)
.global compile_ax_to_arm64
compile_ax_to_arm64:
    push rdi; push rsi; push rdx
    lea  rsi, [a64_kw_axfm]
    call str_contains
    test rax, rax
    pop  rdx; pop rsi; pop rdi
    jnz  compile_ax_arm64_axfm
    push rdi; push rsi; push rdx
    call src_needs_a64_v6
    test rax, rax
    pop  rdx; pop rsi; pop rdi
    jz   .a64_legacy
    jmp  compile_ax_v6_arm64

# Emits standalone static Linux AArch64 ELF64 (EM_AARCH64=183, strict W^X)
# containing the full 480x800 ARGB8888 framebuffer pipe engine + 8x16 font.
compile_ax_arm64_axfm:
    push rbx
    push r12
    push r13
    mov  r12, rdx                   # out_path
    lea  rdi, [A64_BIN]
    mov  rsi, A64_HDR_TOTAL
    call mem_zero

    # Copy pure PIC AArch64 flat machine-code blob at offset 120 (0x78)
    lea  rsi, [a64_axfm_fb_start]
    lea  r13, [a64_axfm_fb_end]
    sub  r13, rsi                   # blob_len (5020 bytes)
    xor  rcx, rcx
.axf_cp:
    cmp  rcx, r13
    jge  .axf_hdr
    mov  al, byte ptr [rsi + rcx]
    mov  byte ptr [A64_BIN + A64_HDR_TOTAL + rcx], al
    inc  rcx
    jmp  .axf_cp

.axf_hdr:
    lea  rbx, [r13 + A64_HDR_TOTAL] # total ELF size (5140 bytes)
    # ELF64 header
    mov  dword ptr [A64_BIN + 0],  0x464c457f
    mov  byte  ptr [A64_BIN + 4],  2            # ELFCLASS64
    mov  byte  ptr [A64_BIN + 5],  1            # ELFDATA2LSB
    mov  byte  ptr [A64_BIN + 6],  1            # EV_CURRENT
    mov  word  ptr [A64_BIN + 16], 2            # ET_EXEC
    mov  word  ptr [A64_BIN + 18], 183          # EM_AARCH64
    mov  dword ptr [A64_BIN + 20], 1            # EV_CURRENT
    mov  rax, A64_BASE_VADDR + A64_HDR_TOTAL
    mov  qword ptr [A64_BIN + 24], rax          # e_entry = 0x400078
    mov  qword ptr [A64_BIN + 32], 64           # e_phoff
    mov  word  ptr [A64_BIN + 52], 64           # e_ehsize
    mov  word  ptr [A64_BIN + 54], 56           # e_phentsize
    mov  word  ptr [A64_BIN + 56], 1            # e_phnum
    # PT_LOAD (strict W^X: PF_R | PF_X = 5, 64KB aligned for 4K/64K ARM64 kernels)
    mov  dword ptr [A64_BIN + 64 + 0],  1
    mov  dword ptr [A64_BIN + 64 + 4],  5
    mov  qword ptr [A64_BIN + 64 + 8],  0
    mov  rax, A64_BASE_VADDR
    mov  qword ptr [A64_BIN + 64 + 16], rax
    mov  qword ptr [A64_BIN + 64 + 24], rax
    mov  qword ptr [A64_BIN + 64 + 32], rbx
    mov  qword ptr [A64_BIN + 64 + 40], rbx
    mov  qword ptr [A64_BIN + 64 + 48], 0x10000

    mov  rdi, r12
    lea  rsi, [A64_BIN]
    mov  rdx, rbx
    mov  rcx, 493                   # 0755
    call write_file_all
    test rax, rax
    js   .axf_err
    mov  rax, rbx
    pop  r13; pop r12; pop rbx
    ret
.axf_err:
    mov  rax, -1
    pop  r13; pop r12; pop rbx
    ret

.a64_legacy:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 32

    mov  r12, rdi
    mov  r13, rsi
    mov  qword ptr [rsp + 0], rdx

    mov  qword ptr [A64_LEN], A64_HDR_TOTAL
    mov  qword ptr [A64_RO_LEN], 0
    mov  qword ptr [A64_PATCH_CNT], 0
    mov  qword ptr [A64_CONST_CNT], 0
    mov  qword ptr [A64_VAR_CNT], 0
    lea  rdi, [A64_BIN]
    mov  rsi, A64_HDR_TOTAL
    call mem_zero

    # Pass 1: collect integer consts
    xor  rbx, rbx
.ap1_l:
    cmp  rbx, r13
    jge  .ap1_done
    lea  rdi, [r12 + rbx]
    call a64_skip_ws
    mov  r14, rax
    mov  rdi, r14
    lea  rsi, [a64_kw_const]
    call str_starts_with
    test rax, rax
    jz   .ap1_n
    add  r14, 6
    mov  rdi, r14
    lea  rsi, [A64_TMP_NAME]
    call a64_parse_id
    mov  r14, rax
.ap1_eq:
    mov  al, byte ptr [r14]
    test al, al
    jz   .ap1_n
    cmp  al, 10
    je   .ap1_n
    cmp  al, '='
    je   .ap1_geq
    inc  r14
    jmp  .ap1_eq
.ap1_geq:
    inc  r14
    mov  rdi, r14
    call a64_skip_ws
    mov  rdi, rax
    call a64_parse_int
    test rdx, rdx
    jz   .ap1_n
    mov  rcx, qword ptr [A64_CONST_CNT]
    cmp  rcx, 64
    jge  .ap1_n
    imul r8, rcx, 40
    lea  r8, [A64_CONSTS + r8]
    xor  r9, r9
.ac_cp:
    mov  dl, byte ptr [A64_TMP_NAME + r9]
    mov  byte ptr [r8 + r9], dl
    test dl, dl
    jz   .ac_sv
    inc  r9
    jmp  .ac_cp
.ac_sv:
    mov  qword ptr [r8 + 32], rax
    inc  qword ptr [A64_CONST_CNT]
.ap1_n:
    cmp  rbx, r13
    jge  .ap1_done
    mov  al, byte ptr [r12 + rbx]
    inc  rbx
    cmp  al, 10
    jne  .ap1_n
    jmp  .ap1_l
.ap1_done:

    # Pass 2: compile fn main() statements to ARM64 instructions
    mov  rdi, r12
    lea  rsi, [a64_kw_main]
    call str_contains
    test rax, rax
    jz   .a64_exit
    mov  r14, rax
.a_fb:
    mov  al, byte ptr [r14]
    test al, al
    jz   .a64_exit
    inc  r14
    cmp  al, '{'
    jne  .a_fb
    mov  r15, 1
.a_sl:
    mov  al, byte ptr [r14]
    test al, al
    jz   .a64_exit
    mov  rdi, r14
    call a64_skip_ws
    mov  r14, rax
    mov  al, byte ptr [r14]
    cmp  al, 10
    jne  .a_lb
    inc  r14
    jmp  .a_sl
.a_lb:
    cmp  al, '{'
    jne  .a_rb
    inc  r15
    inc  r14
    jmp  .a_sl
.a_rb:
    cmp  al, '}'
    jne  .a_let
    dec  r15
    inc  r14
    test r15, r15
    jz   .a64_exit
    jmp  .a_sl

.a_let:
    mov  rdi, r14
    lea  rsi, [a64_kw_let]
    call str_starts_with
    test rax, rax
    jz   .a_pr
    add  r14, 4
    mov  rdi, r14
    lea  rsi, [a64_kw_mut]
    call str_starts_with
    test rax, rax
    jz   .a_lnm
    add  r14, 4
.a_lnm:
    mov  rdi, r14
    lea  rsi, [A64_TMP_NAME]
    call a64_parse_id
    mov  r14, rax
.a_leq:
    mov  al, byte ptr [r14]
    cmp  al, '='
    je   .a_lval
    cmp  al, 10
    je   .a_nxt
    test al, al
    jz   .a64_exit
    inc  r14
    jmp  .a_leq
.a_lval:
    inc  r14
    mov  rdi, r14
    call a64_skip_ws
    mov  r14, rax
    mov  rdi, r14
    lea  rsi, [a64_kw_escape]
    call str_starts_with
    test rax, rax
    jz   .a_nxt
    add  r14, 13
    xor  rcx, rcx
    xor  rdx, rdx
.a_ecp:
    mov  al, byte ptr [r14 + rdx]
    cmp  al, '"'
    je   .a_eend
    test al, al
    jz   .a_eend
    cmp  al, 92
    jne  .a_est
    inc  rdx
    mov  al, byte ptr [r14 + rdx]
    test al, al
    jz   .a_eend
.a_est:
    mov  byte ptr [A64_TMP_STR + rcx], al
    inc  rcx
    inc  rdx
    jmp  .a_ecp
.a_eend:
    lea  rdi, [A64_TMP_STR]
    mov  rsi, rcx
    call a64_ro_esc_html
    shl  rdx, 32
    or   rdx, rax
    mov  rcx, qword ptr [A64_VAR_CNT]
    cmp  rcx, 64
    jge  .a_nxt
    imul r8, rcx, 48
    lea  r8, [A64_VARS + r8]
    xor  r9, r9
.av_cp:
    mov  r10b, byte ptr [A64_TMP_NAME + r9]
    mov  byte ptr [r8 + r9], r10b
    test r10b, r10b
    jz   .av_sv
    inc  r9
    jmp  .av_cp
.av_sv:
    mov  qword ptr [r8 + 32], 1
    mov  qword ptr [r8 + 40], rdx
    inc  qword ptr [A64_VAR_CNT]
    jmp  .a_nxt

.a_pr:
    mov  rdi, r14
    lea  rsi, [a64_kw_print]
    call str_starts_with
    test rax, rax
    jz   .a_nxt
    add  r14, 6
    mov  rdi, r14
    call a64_skip_ws
    mov  r14, rax
    cmp  byte ptr [r14], '"'
    jne  .a_pr_esc
    inc  r14
    xor  rcx, rcx
.a_pscp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .a_psend
    test al, al
    jz   .a_psend
    mov  byte ptr [A64_TMP_STR + rcx], al
    inc  rcx
    jmp  .a_pscp
.a_psend:
    mov  byte ptr [A64_TMP_STR + rcx], 10
    inc  rcx
    push rcx
    lea  rdi, [A64_TMP_STR]
    mov  rsi, rcx
    call a64_ro_bytes
    pop  rsi
    mov  rdi, rax
    call a64_emit_write_ro
    jmp  .a_nxt
.a_pr_esc:
    mov  rdi, r14
    lea  rsi, [a64_kw_escape]
    call str_starts_with
    test rax, rax
    jz   .a_pr_id
    add  r14, 13
    xor  rcx, rcx
    xor  rdx, rdx
.a_pecp:
    mov  al, byte ptr [r14 + rdx]
    cmp  al, '"'
    je   .a_peend
    test al, al
    jz   .a_peend
    cmp  al, 92
    jne  .a_pest
    inc  rdx
    mov  al, byte ptr [r14 + rdx]
    test al, al
    jz   .a_peend
.a_pest:
    mov  byte ptr [A64_TMP_STR + rcx], al
    inc  rcx
    inc  rdx
    jmp  .a_pecp
.a_peend:
    lea  rdi, [A64_TMP_STR]
    mov  rsi, rcx
    call a64_ro_esc_html
    mov  rdi, rax
    mov  rsi, rdx
    call a64_emit_write_ro
    jmp  .a_nxt
.a_pr_id:
    mov  rdi, r14
    lea  rsi, [a64_kw_cteq]
    call str_starts_with
    test rax, rax
    jz   .a_pr_int
    add  r14, 15                   # skip 'const_time_eq("'
    xor  rcx, rcx
.act_a:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .act_ad
    test al, al
    jz   .act_ad
    cmp  rcx, 255
    jge  .act_ad
    mov  byte ptr [A64_TMP_STR + rcx], al
    inc  rcx
    jmp  .act_a
.act_ad:
    mov  r8, rcx                   # lenA
    lea  r14, [r14 + rcx]
    cmp  byte ptr [r14], '"'
    jne  .a_nxt
    inc  r14
.act_ws:
    mov  al, byte ptr [r14]
    cmp  al, ' '
    je   .act_wsp
    cmp  al, ','
    je   .act_wsp
    jmp  .act_q2
.act_wsp:
    inc  r14
    jmp  .act_ws
.act_q2:
    cmp  byte ptr [r14], '"'
    jne  .a_nxt
    inc  r14
    xor  rcx, rcx
.act_b:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .act_bd
    test al, al
    jz   .act_bd
    cmp  rcx, 255
    jge  .act_bd
    mov  byte ptr [A64_TMP_STR + 256 + rcx], al
    inc  rcx
    jmp  .act_b
.act_bd:
    mov  r9, rcx                   # lenB
    mov  r10, r8
    cmp  r9, r10
    jle  .act_mk
    mov  r10, r9
.act_mk:
    test r10, r10
    jnz  .act_pa
    mov  r10, 1
.act_pa:
    mov  rcx, r8
.act_pal:
    cmp  rcx, r10
    jge  .act_pb
    mov  byte ptr [A64_TMP_STR + rcx], 0
    inc  rcx
    jmp  .act_pal
.act_pb:
    mov  rcx, r9
.act_pbl:
    cmp  rcx, r10
    jge  .act_ro
    mov  byte ptr [A64_TMP_STR + 256 + rcx], 0
    inc  rcx
    jmp  .act_pbl
.act_ro:
    push r8; push r9; push r10
    lea  rdi, [A64_TMP_STR]
    mov  rsi, r10
    call a64_ro_bytes
    push rax                       # offA
    lea  rdi, [A64_TMP_STR + 256]
    mov  rsi, qword ptr [rsp + 8]
    call a64_ro_bytes
    mov  r11, rax                  # offB
    pop  rcx                       # offA
    pop  r10                       # max_len
    pop  r9                        # lenB
    pop  r8                        # lenA
    # movz w9, #(lenA ^ lenB)
    mov  edi, r8d
    xor  edi, r9d
    and  edi, 0xffff
    shl  edi, 5
    or   edi, 0x52800009
    push r10; push r11; push rcx
    call a64_emit_u32
    # movz x10, #max_len
    mov  edi, dword ptr [rsp + 16]
    and  edi, 0xffff
    shl  edi, 5
    or   edi, 0xd280000a
    call a64_emit_u32
    # adr x11, offA
    mov  rax, qword ptr [A64_LEN]
    mov  rdx, qword ptr [A64_PATCH_CNT]
    shl  rdx, 4
    mov  qword ptr [A64_PATCHES + rdx + 0], rax
    pop  rcx
    mov  qword ptr [A64_PATCHES + rdx + 8], rcx
    inc  qword ptr [A64_PATCH_CNT]
    mov  edi, 0x1000000b           # adr x11, .
    call a64_emit_u32
    # adr x12, offB
    mov  rax, qword ptr [A64_LEN]
    mov  rdx, qword ptr [A64_PATCH_CNT]
    shl  rdx, 4
    mov  qword ptr [A64_PATCHES + rdx + 0], rax
    pop  r11
    mov  qword ptr [A64_PATCHES + rdx + 8], r11
    inc  qword ptr [A64_PATCH_CNT]
    pop  r10
    mov  edi, 0x1000000c           # adr x12, .
    call a64_emit_u32
    # Branchless 6-instruction AArch64 XOR/ORR loop:
    mov  edi, 0x3840156d; call a64_emit_u32   # ldrb w13, [x11], #1
    mov  edi, 0x3840158e; call a64_emit_u32   # ldrb w14, [x12], #1
    mov  edi, 0x4a0e01ad; call a64_emit_u32   # eor  w13, w13, w14
    mov  edi, 0x2a0d0129; call a64_emit_u32   # orr  w9,  w9,  w13
    mov  edi, 0xf100054a; call a64_emit_u32   # subs x10, x10, #1
    mov  edi, 0x54ffff61; call a64_emit_u32   # b.ne -20
    # Convert w9==0 -> '1'/'0' + '\n', sys_write(1, sp, 2)
    mov  edi, 0x7100013f; call a64_emit_u32   # cmp  w9, #0
    mov  edi, 0x1a9f17ed; call a64_emit_u32   # cset w13, eq
    mov  edi, 0x1100c1ad; call a64_emit_u32   # add  w13, w13, #'0'
    mov  edi, 0x5280014e; call a64_emit_u32   # movz w14, #'\n'
    mov  edi, 0xd10043ff; call a64_emit_u32   # sub  sp, sp, #16
    mov  edi, 0x390003ed; call a64_emit_u32   # strb w13, [sp, #0]
    mov  edi, 0x390007ee; call a64_emit_u32   # strb w14, [sp, #1]
    mov  edi, 0xd2800020; call a64_emit_u32   # movz x0, #1
    mov  edi, 0x910003e1; call a64_emit_u32   # mov  x1, sp
    mov  edi, 0xd2800042; call a64_emit_u32   # movz x2, #2
    mov  edi, 0xd2800808; call a64_emit_u32   # movz x8, #64 (SYS_WRITE)
    mov  edi, 0xd4000001; call a64_emit_u32   # svc  #0
    mov  edi, 0x910043ff; call a64_emit_u32   # add  sp, sp, #16
    jmp  .a_nxt
.a_pr_int:
    mov  rdi, r14
    call a64_parse_int
    test rdx, rdx
    jz   .a_pr_name
    # format integer straight into rodata + '\n'
    push rax
    lea  rdi, [A64_TMP_STR]
    pop  rsi
    call fmt_i64
    mov  byte ptr [A64_TMP_STR + rax], 10
    inc  rax
    push rax
    lea  rdi, [A64_TMP_STR]
    mov  rsi, rax
    call a64_ro_bytes
    pop  rsi
    mov  rdi, rax
    call a64_emit_write_ro
    jmp  .a_nxt
.a_pr_name:
    mov  rdi, r14
    lea  rsi, [A64_TMP_NAME]
    call a64_parse_id
    # Search consts first
    xor  rbx, rbx
.a_fc:
    cmp  rbx, qword ptr [A64_CONST_CNT]
    jge  .a_fv_init
    imul r8, rbx, 40
    lea  rdi, [A64_CONSTS + r8]
    lea  rsi, [A64_TMP_NAME]
    call str_eq
    test rax, rax
    jnz  .a_fc_hit
    inc  rbx
    jmp  .a_fc
.a_fc_hit:
    imul r8, rbx, 40
    mov  rsi, qword ptr [A64_CONSTS + r8 + 32]
    lea  rdi, [A64_TMP_STR]
    call fmt_i64
    mov  byte ptr [A64_TMP_STR + rax], 10
    inc  rax
    push rax
    lea  rdi, [A64_TMP_STR]
    mov  rsi, rax
    call a64_ro_bytes
    pop  rsi
    mov  rdi, rax
    call a64_emit_write_ro
    jmp  .a_nxt
.a_fv_init:
    xor  rbx, rbx
.a_fv:
    cmp  rbx, qword ptr [A64_VAR_CNT]
    jge  .a_nxt
    imul r8, rbx, 48
    lea  rdi, [A64_VARS + r8]
    lea  rsi, [A64_TMP_NAME]
    call str_eq
    test rax, rax
    jnz  .a_fv_hit
    inc  rbx
    jmp  .a_fv
.a_fv_hit:
    imul r8, rbx, 48
    mov  rcx, qword ptr [A64_VARS + r8 + 40]
    mov  edi, ecx
    mov  rsi, rcx
    shr  rsi, 32
    call a64_emit_write_ro

.a_nxt:
    mov  al, byte ptr [r14]
    test al, al
    jz   .a64_exit
    inc  r14
    cmp  al, 10
    jne  .a_nxt
    jmp  .a_sl

.a64_exit:
    # movz x0, #0 -> 0xd2800000
    mov  edi, 0xd2800000
    call a64_emit_u32
    # movz x8, #93 (SYS_EXIT) -> 0xd2800ba8
    mov  edi, 0xd2800ba8
    call a64_emit_u32
    # svc #0 -> 0xd4000001
    mov  edi, 0xd4000001
    call a64_emit_u32

    # Append .rodata after .text
    mov  r14, qword ptr [A64_LEN]
    lea  rdi, [A64_RO]
    mov  rsi, qword ptr [A64_RO_LEN]
    call a64_emit_bytes

    # Patch every AArch64 `adr x1, <pc-rel>` instruction!
    xor  rbx, rbx
.a_pl:
    cmp  rbx, qword ptr [A64_PATCH_CNT]
    jge  .a_pd
    mov  rax, rbx
    shl  rax, 4
    mov  rcx, qword ptr [A64_PATCHES + rax + 0]   # code_off
    mov  rdx, qword ptr [A64_PATCHES + rax + 8]   # ro_off
    add  rdx, r14                                  # target file offset
    sub  rdx, rcx                                  # pc-relative byte delta
    # Encode ADR x1: 0x10000001 | ((delta & 3) << 29) | (((delta >> 2) & 0x7ffff) << 5)
    mov  eax, edx
    and  eax, 3
    shl  eax, 29
    mov  r8d, edx
    sar  r8d, 2
    and  r8d, 0x7ffff
    shl  r8d, 5
    or   eax, r8d
    mov  r9d, dword ptr [A64_BIN + rcx]
    and  r9d, 0x1f
    or   eax, r9d
    or   eax, 0x10000000
    mov  dword ptr [A64_BIN + rcx], eax
    inc  rbx
    jmp  .a_pl
.a_pd:

    # Stamp valid static Linux ARM64 (EM_AARCH64 = 183) ELF64 Header (64 bytes)
    mov  dword ptr [A64_BIN + 0],  0x464c457f
    mov  byte  ptr [A64_BIN + 4],  2              # ELFCLASS64
    mov  byte  ptr [A64_BIN + 5],  1              # ELFDATA2LSB
    mov  byte  ptr [A64_BIN + 6],  1              # EV_CURRENT
    mov  word  ptr [A64_BIN + 16], 2              # ET_EXEC
    mov  word  ptr [A64_BIN + 18], 183            # EM_AARCH64 (ARM64)
    mov  dword ptr [A64_BIN + 20], 1
    mov  rax, A64_BASE_VADDR + A64_HDR_TOTAL
    mov  qword ptr [A64_BIN + 24], rax            # e_entry
    mov  qword ptr [A64_BIN + 32], 64             # e_phoff
    mov  word  ptr [A64_BIN + 52], 64             # e_ehsize
    mov  word  ptr [A64_BIN + 54], 56             # e_phentsize
    mov  word  ptr [A64_BIN + 56], 1              # e_phnum

    # PT_LOAD RX Header (56 bytes at offset 64, p_align = 0x10000 for ARM64)
    mov  rbx, qword ptr [A64_LEN]
    mov  dword ptr [A64_BIN + 64 + 0],  1
    mov  dword ptr [A64_BIN + 64 + 4],  5         # PF_R | PF_X
    mov  qword ptr [A64_BIN + 64 + 8],  0
    mov  rax, A64_BASE_VADDR
    mov  qword ptr [A64_BIN + 64 + 16], rax
    mov  qword ptr [A64_BIN + 64 + 24], rax
    mov  qword ptr [A64_BIN + 64 + 32], rbx
    mov  qword ptr [A64_BIN + 64 + 40], rbx
    mov  qword ptr [A64_BIN + 64 + 48], 0x10000

    mov  rdi, qword ptr [rsp + 0]
    lea  rsi, [A64_BIN]
    mov  rdx, rbx
    mov  rcx, 493
    call write_file_all
    test rax, rax
    js   .a_err
    mov  rax, rbx
    jmp  .a_ret
.a_err:
    mov  rax, -1
.a_ret:
    add  rsp, 32
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
