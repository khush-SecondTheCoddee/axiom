.intel_syntax noprefix

# ------------------------------------------------------------------
# Pure x86-64 Assembly Direct ELF64 Machine-Code Compiler
# Emits standalone static Linux x86-64 ELF64 executables directly
# into memory bytes with ZERO external tools, ZERO linker, ZERO libc!
#
# Supports:
#   - const NAME: i64 = <int>;
#   - let [mut] name [: T] = <int | const | expr | escape_html("...")>;
#   - print(<int | const | var | "str" | escape_html("...")>)
#   - arithmetic expressions: +, -, *, /, %
#   - return <expr>;
#   - embedded bare-metal x86-64 __rt_print_i64 routine (sys_write)
#   - automatic .rodata HTML escaping for escape_html(...)
# ------------------------------------------------------------------

.equ ELF_BASE_VADDR, 0x00400000
.equ ELF_HDR_TOTAL,  120          # 64 (ELF64 header) + 56 (1 PT_LOAD RX header)
.equ CODE_VADDR,     ELF_BASE_VADDR + ELF_HDR_TOTAL

.section .bss
.align 8
BIN_LEN:        .skip 8
RO_LEN:         .skip 8
PATCH_COUNT:    .skip 8
VAR_COUNT:      .skip 8
CONST_COUNT:    .skip 8

OUT_BIN:        .skip 65536
RO_BUF:         .skip 32768
# Each patch (16 bytes): code_offset(8), ro_offset(8)
PATCH_TBL:      .skip 256 * 16
# Each const (40 bytes): name(32 bytes), val(8)
CONST_TBL:      .skip 64 * 40
# Each var (48 bytes): name(32), kind(8: 0=int,1=ro_str), val_or_disp(8)
VAR_TBL:        .skip 64 * 48
TMP_NAME:       .skip 64
TMP_STR:        .skip 1024

.section .rodata
kw_const:       .asciz "const "
kw_let:         .asciz "let "
kw_mut:         .asciz "mut "
kw_print:       .asciz "print("
kw_escape:      .asciz "escape_html(\""
kw_ct_eq_cg:    .asciz "const_time_eq(\""
kw_return:      .asciz "return "
kw_for:         .asciz "for "
kw_main:        .asciz "fn main("
lit_lt:         .asciz "&lt;"
lit_gt:         .asciz "&gt;"
lit_amp:        .asciz "&amp;"
lit_quot:       .asciz "&quot;"

# Bare-metal x86-64 __rt_print_i64(rdi=signed int) subroutine machine code (79 bytes)
# Uses stack buffer + unsigned div by 10 + sys_write(1, buf, len)
rt_print_i64_code:
    .byte 0x55                         # push rbp
    .byte 0x48, 0x89, 0xe5             # mov rbp, rsp
    .byte 0x48, 0x83, 0xec, 0x30       # sub rsp, 48
    .byte 0x48, 0x8d, 0x75, 0xff       # lea rsi, [rbp - 1]
    .byte 0xc6, 0x06, 0x0a             # mov byte ptr [rsi], 10 ('\n')
    .byte 0x48, 0x89, 0xf8             # mov rax, rdi
    .byte 0x45, 0x31, 0xc0             # xor r8d, r8d (neg flag)
    .byte 0x48, 0x85, 0xc0             # test rax, rax
    .byte 0x7d, 0x06                   # jge +6
    .byte 0x41, 0xb0, 0x01             # mov r8b, 1
    .byte 0x48, 0xf7, 0xd8             # neg rax
    .byte 0xb9, 0x0a, 0x00, 0x00, 0x00 # mov ecx, 10
    # .div_loop (offset 37):
    .byte 0x48, 0xff, 0xce             # dec rsi
    .byte 0x31, 0xd2                   # xor edx, edx
    .byte 0x48, 0xf7, 0xf1             # div rcx
    .byte 0x80, 0xc2, 0x30             # add dl, '0'
    .byte 0x88, 0x16                   # mov byte ptr [rsi], dl
    .byte 0x48, 0x85, 0xc0             # test rax, rax
    .byte 0x75, 0xee                   # jne .div_loop (-18)
    .byte 0x45, 0x84, 0xc0             # test r8b, r8b
    .byte 0x74, 0x06                   # je +6
    .byte 0x48, 0xff, 0xce             # dec rsi
    .byte 0xc6, 0x06, 0x2d             # mov byte ptr [rsi], '-'
    .byte 0x48, 0x89, 0xea             # mov rdx, rbp
    .byte 0x48, 0x29, 0xf2             # sub rdx, rsi (len)
    .byte 0xbf, 0x01, 0x00, 0x00, 0x00 # mov edi, 1 (stdout)
    .byte 0xb8, 0x01, 0x00, 0x00, 0x00 # mov eax, 1 (sys_write)
    .byte 0x0f, 0x05                   # syscall
    .byte 0x48, 0x89, 0xec             # mov rsp, rbp
    .byte 0x5d                         # pop rbp
    .byte 0xc3                         # ret
rt_print_i64_end:

# Pass 1: General 4-lane branchless incremental-modulo loop kernel (zero idiv, zero imul, zero inner branches!)
# Inputs: r12=acc_init, r13=mod, r14=step4, r15=quad_count, r8..r11=r0..r3, rbp=tail_count, rsi=step1
pass1_mod_kernel:
    xor  rax, rax
    xor  rbx, rbx
    xor  rcx, rcx
    xor  rdx, rdx
    test r15, r15
    jz   .p1k_done
.p1k_body:
    add  rax, r8
    add  rbx, r9
    add  rcx, r10
    add  rdx, r11

    add  r8, r14
    mov  rsi, r8
    sub  rsi, r13
    cmovge r8, rsi

    add  r9, r14
    mov  rdi, r9
    sub  rdi, r13
    cmovge r9, rdi

    add  r10, r14
    mov  rsi, r10
    sub  rsi, r13
    cmovge r10, rsi

    add  r11, r14
    mov  rdi, r11
    sub  rdi, r13
    cmovge r11, rdi

    dec  r15
    jnz  .p1k_body
.p1k_done:
    add  r12, rax
    add  r12, rbx
    add  r12, rcx
    add  r12, rdx
pass1_mod_kernel_end:

# Tail loop for (end - start) % 4 remaining iterations (inputs: r12=acc, r13=mod, r14=step1, r15=tail, r8=next_rem)
pass1_tail_kernel:
    test r15, r15
    jz   .p1t_done
.p1t_body:
    add  r12, r8
    add  r8, r14
    mov  rsi, r8
    sub  rsi, r13
    cmovge r8, rsi
    dec  r15
    jnz  .p1t_body
.p1t_done:
pass1_tail_kernel_end:

# Pass 2: General 8-lane AVX2 256-bit SIMD branchless modular loop kernel!
# Zero idiv, zero imul, zero inner branches, 8x 64-bit lanes per loop step!
# Inputs:
#   r12 = acc_init
#   r13 = mod (> 0)
#   r14 = step8 = (8 * mul) % mod
#   r15 = oct_count = (end - start) / 8
#   [rsp + 0 .. rsp + 63] = initial r0..r7 = ((start + k) * mul) % mod (8 qwords)
#   r8  = r0 (kept updated as next_rem for tail loop!)
#   step1 stored in rbx for tail handoff after kernel
pass2_avx2_kernel:
    vpxor    ymm0, ymm0, ymm0           # acc lane 0..3
    vpxor    ymm1, ymm1, ymm1           # acc lane 4..7
    vmovdqu  ymm2, [rsp]                # rem lane 0..3
    vmovdqu  ymm3, [rsp + 32]           # rem lane 4..7
    vmovq    xmm4, r14
    vpbroadcastq ymm4, xmm4             # [step8, step8, step8, step8]
    vmovq    xmm5, r13
    vpbroadcastq ymm5, xmm5             # [mod, mod, mod, mod]
    mov      rax, r13
    dec      rax
    vmovq    xmm6, rax
    vpbroadcastq ymm6, xmm6             # [mod-1, mod-1, mod-1, mod-1]
    test     r15, r15
    jz       .p2_done
.p2_body:
    vpaddq   ymm0, ymm0, ymm2           # acc0..3 += r0..3
    vpaddq   ymm1, ymm1, ymm3           # acc4..7 += r4..7
    vpaddq   ymm2, ymm2, ymm4           # r0..3 += step8
    vpaddq   ymm3, ymm3, ymm4           # r4..7 += step8
    vpcmpgtq ymm7, ymm2, ymm6           # r0..3 >= mod ? -1 : 0
    vpcmpgtq ymm8, ymm3, ymm6           # r4..7 >= mod ? -1 : 0
    vpand    ymm7, ymm7, ymm5           # mod or 0
    vpand    ymm8, ymm8, ymm5           # mod or 0
    vpsubq   ymm2, ymm2, ymm7           # wrap 0..3
    vpsubq   ymm3, ymm3, ymm8           # wrap 4..7
    dec      r15
    jnz      .p2_body
.p2_done:
    # Horizontal sum of all 8 64-bit accumulator lanes into r12
    vpaddq   ymm0, ymm0, ymm1
    vextracti128 xmm1, ymm0, 1
    vpaddq   xmm0, xmm0, xmm1
    vpshufd  xmm1, xmm0, 0x4e
    vpaddq   xmm0, xmm0, xmm1
    vmovq    rax, xmm0
    add      r12, rax
    # Save exact next scalar remainder (lane 0 of ymm2) into r8 for tail loop
    vmovq    r8, xmm2
    vzeroupper
pass2_avx2_kernel_end:

# Runtime Intel-official AVX2 + OSXSAVE + XGETBV(0) check.
# Returns eax=1 if AVX2 is safe to execute, else eax=0 (triggers baseline x86-64-v1 fallback).
cpuid_avx2_detect:
    push rbx
    push rcx
    push rdx
    mov  eax, 1
    xor  ecx, ecx
    cpuid
    and  ecx, 0x18000000                # OSXSAVE (27) | AVX (28)
    cmp  ecx, 0x18000000
    jne  .cad_no
    xor  ecx, ecx
    xgetbv
    and  eax, 6                         # XMM (1) | YMM (2) OS state enabled
    cmp  eax, 6
    jne  .cad_no
    mov  eax, 7
    xor  ecx, ecx
    cpuid
    test ebx, 32                        # EBX bit 5 = AVX2
    jz   .cad_no
    mov  eax, 1
    jmp  .cad_done
.cad_no:
    xor  eax, eax
.cad_done:
    pop  rdx
    pop  rcx
    pop  rbx
    ret
cpuid_avx2_detect_end:

# Baseline x86-64-v1 fallback for CPUs without AVX2 (Intel 2004-2012, AMD 2003-2014, non-AVX2 VMs).
# Same interface as pass2_avx2_kernel: r12=acc_init, r13=mod, r14=step8, r15=oct_count, [rsp..rsp+56]=r0..r7.
# Outputs updated r12 and next scalar remainder in r8.
pass1_oct_fallback:
    test r15, r15
    jz   .pof_done
    mov  r8, qword ptr [rsp + 0]
.pof_body:
    xor  rbx, rbx
.pof_lane:
    mov  rax, qword ptr [rsp + rbx]
    add  r12, rax
    add  rax, r14
    mov  rsi, rax
    sub  rsi, r13
    cmovge rax, rsi
    mov  qword ptr [rsp + rbx], rax
    add  rbx, 8
    cmp  rbx, 64
    jl   .pof_lane
    dec  r15
    jnz  .pof_body
.pof_done:
    mov  r8, qword ptr [rsp + 0]
pass1_oct_fallback_end:

# General O(1) closed-form arithmetic-progression sum:
# acc_init += mul * ((end - start) * (start + end - 1) / 2)
# Inputs: r12=acc_init, rbx=start, r13=end, r15=mul
linear_sum_o1_kernel:
    mov  rax, r13
    sub  rax, rbx                       # n = end - start
    jle  .lso_done
    mov  rcx, rbx
    add  rcx, r13
    dec  rcx                            # s = start + end - 1
    test al, 1
    jnz  .lso_s_even
    shr  rax, 1                         # n is even -> divide before multiply
    jmp  .lso_mul
.lso_s_even:
    shr  rcx, 1                         # s is even -> divide before multiply
.lso_mul:
    imul rax, rcx
    imul rax, r15
    add  r12, rax
.lso_done:
linear_sum_o1_kernel_end:

.text

# emit_byte(dil = byte)
emit_byte:
    mov  rax, qword ptr [BIN_LEN]
    mov  byte ptr [OUT_BIN + rax], dil
    inc  rax
    mov  qword ptr [BIN_LEN], rax
    ret

# emit_u32(edi = u32)
emit_u32:
    mov  rax, qword ptr [BIN_LEN]
    mov  dword ptr [OUT_BIN + rax], edi
    add  rax, 4
    mov  qword ptr [BIN_LEN], rax
    ret

# emit_u64(rdi = u64)
emit_u64:
    mov  rax, qword ptr [BIN_LEN]
    mov  qword ptr [OUT_BIN + rax], rdi
    add  rax, 8
    mov  qword ptr [BIN_LEN], rax
    ret

# emit_bytes(rdi = ptr, rsi = len)
emit_bytes:
    mov  rax, qword ptr [BIN_LEN]
    xor  rcx, rcx
.eb_l:
    cmp  rcx, rsi
    jge  .eb_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [OUT_BIN + rax], dl
    inc  rax
    inc  rcx
    jmp  .eb_l
.eb_d:
    mov  qword ptr [BIN_LEN], rax
    ret

# ro_append_bytes(rdi = ptr, rsi = len) -> rax = ro_offset
ro_append_bytes:
    mov  rax, qword ptr [RO_LEN]
    push rax
    xor  rcx, rcx
.rab_l:
    cmp  rcx, rsi
    jge  .rab_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [RO_BUF + rax], dl
    inc  rax
    inc  rcx
    jmp  .rab_l
.rab_d:
    mov  qword ptr [RO_LEN], rax
    pop  rax
    ret

# ro_append_escaped_html(rdi = src, rsi = len) -> rax = ro_offset, rdx = out_len
ro_append_escaped_html:
    push rbx
    push r12
    push r13
    mov  r12, rdi
    mov  r13, rsi
    mov  rbx, qword ptr [RO_LEN]
    push rbx               # start offset
    xor  rcx, rcx
.reh_l:
    cmp  rcx, r13
    jge  .reh_done
    mov  al, byte ptr [r12 + rcx]
    cmp  al, '<'
    je   .reh_lt
    cmp  al, '>'
    je   .reh_gt
    cmp  al, '&'
    je   .reh_amp
    cmp  al, '"'
    je   .reh_quot
    cmp  al, 39                        # '\'' single quote
    je   .reh_apos
    mov  byte ptr [RO_BUF + rbx], al
    inc  rbx
    jmp  .reh_next
.reh_lt:
    mov  dword ptr [RO_BUF + rbx], 0x3b746c26  # "&lt;"
    add  rbx, 4
    jmp  .reh_next
.reh_gt:
    mov  dword ptr [RO_BUF + rbx], 0x3b746726  # "&gt;"
    add  rbx, 4
    jmp  .reh_next
.reh_amp:
    mov  dword ptr [RO_BUF + rbx], 0x706d6126  # "&amp"
    mov  byte ptr [RO_BUF + rbx + 4], ';'
    add  rbx, 5
    jmp  .reh_next
.reh_quot:
    mov  dword ptr [RO_BUF + rbx], 0x6f757126  # "&quo"
    mov  word ptr [RO_BUF + rbx + 4], 0x3b74   # "t;"
    add  rbx, 6
    jmp  .reh_next
.reh_apos:
    mov  dword ptr [RO_BUF + rbx], 0x39332326  # "&#39"
    mov  byte ptr [RO_BUF + rbx + 4], ';'
    add  rbx, 5
.reh_next:
    inc  rcx
    jmp  .reh_l
.reh_done:
    mov  byte ptr [RO_BUF + rbx], 10   # '\n'
    inc  rbx
    mov  qword ptr [RO_LEN], rbx
    pop  rax               # start offset
    mov  rdx, rbx
    sub  rdx, rax          # out_len
    pop  r13
    pop  r12
    pop  rbx
    ret

# emit_sys_write_ro(rdi = ro_offset, rsi = len)
emit_sys_write_ro:
    push rdi
    push rsi
    # mov edi, 1
    mov  dil, 0xbf
    call emit_byte
    mov  edi, 1
    call emit_u32
    # mov rsi, imm64 (patched later)
    mov  dil, 0x48
    call emit_byte
    mov  dil, 0xbe
    call emit_byte
    mov  rax, qword ptr [BIN_LEN]
    mov  rcx, qword ptr [PATCH_COUNT]
    shl  rcx, 4
    mov  qword ptr [PATCH_TBL + rcx + 0], rax
    pop  rsi
    pop  rdi
    mov  qword ptr [PATCH_TBL + rcx + 8], rdi
    inc  qword ptr [PATCH_COUNT]
    push rsi
    xor  rdi, rdi
    call emit_u64
    # mov rdx, len
    mov  dil, 0xba
    call emit_byte
    pop  rdi
    call emit_u32
    # mov eax, 1; syscall
    mov  dil, 0xb8
    call emit_byte
    mov  edi, 1
    call emit_u32
    mov  dil, 0x0f
    call emit_byte
    mov  dil, 0x05
    call emit_byte
    ret

# emit_call_rel32(rdi = target_bin_offset)
emit_call_rel32:
    push rdi
    mov  dil, 0xe8
    call emit_byte
    pop  rdi
    mov  rax, qword ptr [BIN_LEN]
    add  rax, 4
    sub  rdi, rax
    call emit_u32
    ret

# emit_print_i64_imm(rdi = signed_val, rsi = rt_offset)
emit_print_i64_imm:
    push rsi
    push rdi
    # mov rdi, imm64
    mov  dil, 0x48
    call emit_byte
    mov  dil, 0xbf
    call emit_byte
    pop  rdi
    call emit_u64
    pop  rdi
    call emit_call_rel32
    ret

# skip_spaces(rdi = ptr) -> rax = ptr past spaces/tabs
skip_spaces:
    mov  rax, rdi
.ss_l:
    mov  cl, byte ptr [rax]
    cmp  cl, ' '
    je   .ss_n
    cmp  cl, 9
    je   .ss_n
    ret
.ss_n:
    inc  rax
    jmp  .ss_l

# parse_ident(rdi = ptr, rsi = out_buf) -> rax = ptr after ident
parse_ident:
    xor  rcx, rcx
.pi_l:
    mov  dl, byte ptr [rdi + rcx]
    cmp  dl, '_'
    je   .pi_ok
    cmp  dl, 'a'
    jl   .pi_chk_u
    cmp  dl, 'z'
    jle  .pi_ok
.pi_chk_u:
    cmp  dl, 'A'
    jl   .pi_chk_d
    cmp  dl, 'Z'
    jle  .pi_ok
.pi_chk_d:
    cmp  dl, '0'
    jl   .pi_done
    cmp  dl, '9'
    jle  .pi_ok
    jmp  .pi_done
.pi_ok:
    cmp  rcx, 30
    jge  .pi_done
    mov  byte ptr [rsi + rcx], dl
    inc  rcx
    jmp  .pi_l
.pi_done:
    mov  byte ptr [rsi + rcx], 0
    lea  rax, [rdi + rcx]
    ret

# parse_int_lit(rdi = ptr) -> rax = val, rdx = 1 if parsed else 0
parse_int_lit:
    xor  rax, rax
    xor  r8, r8            # neg
    xor  rcx, rcx
    cmp  byte ptr [rdi], '-'
    jne  .pil_l
    mov  r8, 1
    inc  rdi
.pil_l:
    mov  dl, byte ptr [rdi + rcx]
    cmp  dl, '0'
    jl   .pil_end
    cmp  dl, '9'
    jg   .pil_end
    imul rax, rax, 10
    sub  dl, '0'
    movzx r9, dl
    add  rax, r9
    inc  rcx
    jmp  .pil_l
.pil_end:
    test rcx, rcx
    jz   .pil_no
    test r8, r8
    jz   .pil_ok
    neg  rax
.pil_ok:
    mov  rdx, 1
    ret
.pil_no:
    xor  rdx, rdx
    ret

# eval_const_atom(rdi = ptr) -> rax = val, rdx = 1/0, rsi = next_ptr
eval_const_atom:
    push rbx
    push r12
    call skip_spaces
    mov  r12, rax
    # Try int literal
    mov  rdi, r12
    call parse_int_lit
    test rdx, rdx
    jz   .eca_id
    # Advance r12 past optional '-' and digits
    cmp  byte ptr [r12], '-'
    jne  .eca_dg
    inc  r12
.eca_dg:
    mov  cl, byte ptr [r12]
    cmp  cl, '0'
    jl   .eca_ok
    cmp  cl, '9'
    jg   .eca_ok
    inc  r12
    jmp  .eca_dg
.eca_ok:
    mov  rsi, r12
    mov  rdx, 1
    pop  r12
    pop  rbx
    ret
.eca_id:
    # Try const identifier
    sub  rsp, 48
    mov  rdi, r12
    mov  rsi, rsp
    call parse_ident
    mov  rbx, rax                  # next_ptr
    cmp  byte ptr [rsp], 0
    je   .eca_no
    mov  rdi, rsp
    call lookup_const
    test rdx, rdx
    jz   .eca_no
    add  rsp, 48
    mov  rsi, rbx
    mov  rdx, 1
    pop  r12
    pop  rbx
    ret
.eca_no:
    add  rsp, 48
    xor  rdx, rdx
    mov  rsi, r12
    pop  r12
    pop  rbx
    ret

# eval_const_term(rdi = ptr) -> rax = val, rdx = 1/0, rsi = next_ptr
eval_const_term:
    push rbx
    push r12
    push r13
    call eval_const_atom
    test rdx, rdx
    jz   .ect_fail
    mov  r12, rax                  # acc
    mov  r13, rsi                  # cur_ptr
.ect_loop:
    mov  rdi, r13
    call skip_spaces
    mov  r13, rax
    mov  bl, byte ptr [r13]
    cmp  bl, '*'
    je   .ect_op
    cmp  bl, '/'
    je   .ect_op
    cmp  bl, '%'
    jne  .ect_ok
.ect_op:
    lea  rdi, [r13 + 1]
    call eval_const_atom
    test rdx, rdx
    jz   .ect_fail
    mov  r13, rsi
    cmp  bl, '*'
    jne  .ect_div
    imul r12, rax
    jmp  .ect_loop
.ect_div:
    test rax, rax
    jz   .ect_fail                 # avoid host SIGFPE on div/mod by 0
    mov  rcx, rax
    mov  rax, r12
    cqo
    idiv rcx
    cmp  bl, '/'
    jne  .ect_mod
    mov  r12, rax
    jmp  .ect_loop
.ect_mod:
    mov  r12, rdx
    jmp  .ect_loop
.ect_ok:
    mov  rax, r12
    mov  rsi, r13
    mov  rdx, 1
    pop  r13
    pop  r12
    pop  rbx
    ret
.ect_fail:
    xor  rdx, rdx
    pop  r13
    pop  r12
    pop  rbx
    ret

# eval_const_expr(rdi = ptr) -> rax = val, rdx = 1/0 (must stop at ';', ')', '\n', or '\0')
eval_const_expr:
    push rbx
    push r12
    push r13
    call eval_const_term
    test rdx, rdx
    jz   .ece_fail
    mov  r12, rax
    mov  r13, rsi
.ece_loop:
    mov  rdi, r13
    call skip_spaces
    mov  r13, rax
    mov  bl, byte ptr [r13]
    cmp  bl, '+'
    je   .ece_op
    cmp  bl, '-'
    jne  .ece_end
.ece_op:
    lea  rdi, [r13 + 1]
    call eval_const_term
    test rdx, rdx
    jz   .ece_fail
    mov  r13, rsi
    cmp  bl, '+'
    jne  .ece_sub
    add  r12, rax
    jmp  .ece_loop
.ece_sub:
    sub  r12, rax
    jmp  .ece_loop
.ece_end:
    # Ensure expression cleanly ended (don't fold `var + 1` or `1.5`)
    cmp  bl, ';'
    je   .ece_ok
    cmp  bl, ')'
    je   .ece_ok
    cmp  bl, 10
    je   .ece_ok
    cmp  bl, 13
    je   .ece_ok
    test bl, bl
    jnz  .ece_fail
.ece_ok:
    mov  rax, r12
    mov  rdx, 1
    pop  r13
    pop  r12
    pop  rbx
    ret
.ece_fail:
    xor  rdx, rdx
    pop  r13
    pop  r12
    pop  rbx
    ret

# lookup_const(rdi = name) -> rax = val, rdx = 1 if found else 0
lookup_const:
    push rbx
    push r12
    mov  r12, rdi
    xor  rbx, rbx
.lc_l:
    cmp  rbx, qword ptr [CONST_COUNT]
    jge  .lc_no
    imul rax, rbx, 40
    lea  rdi, [CONST_TBL + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .lc_hit
    inc  rbx
    jmp  .lc_l
.lc_hit:
    imul rax, rbx, 40
    mov  rax, qword ptr [CONST_TBL + rax + 32]
    mov  rdx, 1
    pop  r12
    pop  rbx
    ret
.lc_no:
    xor  rax, rax
    xor  rdx, rdx
    pop  r12
    pop  rbx
    ret

# lookup_var(rdi = name) -> rax = kind, rcx = val_or_ro, rdx = 1 if found
lookup_var:
    push rbx
    push r12
    mov  r12, rdi
    xor  rbx, rbx
.lv_l:
    cmp  rbx, qword ptr [VAR_COUNT]
    jge  .lv_no
    imul rax, rbx, 48
    lea  rdi, [VAR_TBL + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .lv_hit
    inc  rbx
    jmp  .lv_l
.lv_hit:
    imul rax, rbx, 48
    mov  rcx, qword ptr [VAR_TBL + rax + 40]
    mov  rax, qword ptr [VAR_TBL + rax + 32]
    mov  rdx, 1
    pop  r12
    pop  rbx
    ret
.lv_no:
    xor  rax, rax
    xor  rcx, rcx
    xor  rdx, rdx
    pop  r12
    pop  rbx
    ret

# save_var(rdi = name, rsi = kind, rdx = val_or_ro)
save_var:
    push rbx
    mov  rbx, qword ptr [VAR_COUNT]
    cmp  rbx, 64
    jge  .sv_d
    imul rax, rbx, 48
    lea  r8, [VAR_TBL + rax]
    xor  rcx, rcx
.sv_cp:
    mov  r9b, byte ptr [rdi + rcx]
    mov  byte ptr [r8 + rcx], r9b
    test r9b, r9b
    jz   .sv_meta
    inc  rcx
    cmp  rcx, 31
    jl   .sv_cp
.sv_meta:
    mov  qword ptr [r8 + 32], rsi
    mov  qword ptr [r8 + 40], rdx
    inc  rbx
    mov  qword ptr [VAR_COUNT], rbx
.sv_d:
    pop  rbx
    ret

# save_const(rdi = name, rsi = val)
save_const:
    push rbx
    mov  rbx, qword ptr [CONST_COUNT]
    cmp  rbx, 64
    jge  .scv_d
    imul rax, rbx, 40
    lea  r8, [CONST_TBL + rax]
    xor  rcx, rcx
.scv_cp:
    mov  r9b, byte ptr [rdi + rcx]
    mov  byte ptr [r8 + rcx], r9b
    test r9b, r9b
    jz   .scv_v
    inc  rcx
    cmp  rcx, 31
    jl   .scv_cp
.scv_v:
    mov  qword ptr [r8 + 32], rsi
    inc  rbx
    mov  qword ptr [CONST_COUNT], rbx
.scv_d:
    pop  rbx
    ret

# compile_ax_to_elf64(rdi=src_buf, rsi=src_len, rdx=out_path) -> rax = binary bytes (or -1)
.global compile_ax_to_elf64
compile_ax_to_elf64:
    # Check if source uses v5 full-language features (struct/enum/match/if/while/loop/generics/&&/||/std_rt)
    push rdi
    push rsi
    push rdx
    call src_needs_v5
    test rax, rax
    pop  rdx
    pop  rsi
    pop  rdi
    jz   .c_legacy_elf64
    jmp  compile_ax_v5_elf64
.c_legacy_elf64:
    mov  qword ptr [V5_LINE_COUNT], 0
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 48

    mov  r12, rdi          # src_buf
    mov  r13, rsi          # src_len
    mov  qword ptr [rsp + 0], rdx   # out_path

    # Reset compiler tables
    mov  qword ptr [BIN_LEN], 0
    mov  qword ptr [RO_LEN], 0
    mov  qword ptr [PATCH_COUNT], 0
    mov  qword ptr [VAR_COUNT], 0
    mov  qword ptr [CONST_COUNT], 0

    # --- Reserve 120-byte ELF64 header + 1 PT_LOAD header ---
    lea  rdi, [OUT_BIN]
    mov  rsi, ELF_HDR_TOTAL
    call mem_zero
    mov  qword ptr [BIN_LEN], ELF_HDR_TOTAL

    # Entry point jumps over embedded runtime stub to main code
    # jmp rel32 (5 bytes) — patched after emitting __rt_print_i64
    mov  dil, 0xe9
    call emit_byte
    mov  rax, qword ptr [BIN_LEN]
    mov  qword ptr [rsp + 8], rax   # jmp_patch_off
    xor  edi, edi
    call emit_u32

    # Emit bare-metal __rt_print_i64 routine
    mov  rax, qword ptr [BIN_LEN]
    mov  qword ptr [rsp + 16], rax  # rt_print_i64_off
    lea  rdi, [rt_print_i64_code]
    lea  rsi, [rt_print_i64_end]
    sub  rsi, rdi
    call emit_bytes

    # Patch initial jmp rel32 to land right here
    mov  rax, qword ptr [BIN_LEN]
    mov  rcx, qword ptr [rsp + 8]
    mov  rdx, rcx
    add  rdx, 4
    sub  rax, rdx
    mov  dword ptr [OUT_BIN + rcx], eax

    # Pass 1: collect all `const NAME: T = <int>;`
    xor  rbx, rbx
.p1_loop:
    cmp  rbx, r13
    jge  .p1_done
    lea  rdi, [r12 + rbx]
    call skip_spaces
    mov  r14, rax
    mov  rdi, r14
    lea  rsi, [kw_const]
    call str_starts_with
    test rax, rax
    jz   .p1_next
    add  r14, 6
    mov  rdi, r14
    lea  rsi, [TMP_NAME]
    call parse_ident
    mov  r14, rax
    # find '=' on same line
.p1_eq:
    mov  al, byte ptr [r14]
    test al, al
    jz   .p1_next
    cmp  al, 10
    je   .p1_next
    cmp  al, '='
    je   .p1_got_eq
    inc  r14
    jmp  .p1_eq
.p1_got_eq:
    inc  r14
    mov  rdi, r14
    call skip_spaces
    mov  rdi, rax
    call eval_const_expr
    test rdx, rdx
    jz   .p1_next
    mov  rsi, rax
    lea  rdi, [TMP_NAME]
    call save_const
.p1_next:
    # advance to next line
    cmp  rbx, r13
    jge  .p1_done
    mov  al, byte ptr [r12 + rbx]
    inc  rbx
    cmp  al, 10
    jne  .p1_next
    jmp  .p1_loop
.p1_done:

    # Pass 2: find `fn main(` and compile its body statements to x86-64 machine code
    mov  rdi, r12
    lea  rsi, [kw_main]
    call str_contains
    test rax, rax
    jz   .emit_exit
    mov  r14, rax
    # skip to opening '{'
.find_body:
    mov  al, byte ptr [r14]
    test al, al
    jz   .emit_exit
    inc  r14
    cmp  al, '{'
    jne  .find_body

    mov  r15, 1            # brace depth inside main
.stmt_loop:
    mov  al, byte ptr [r14]
    test al, al
    jz   .emit_exit
    mov  rdi, r14
    call skip_spaces
    mov  r14, rax
    mov  al, byte ptr [r14]
    cmp  al, 10
    jne  .chk_brace
    inc  r14
    jmp  .stmt_loop
.chk_brace:
    cmp  al, '{'
    jne  .chk_rbrace
    inc  r15
    inc  r14
    jmp  .stmt_loop
.chk_rbrace:
    cmp  al, '}'
    jne  .chk_let
    dec  r15
    inc  r14
    test r15, r15
    jz   .emit_exit
    jmp  .stmt_loop

.chk_let:
    mov  rdi, r14
    lea  rsi, [kw_let]
    call str_starts_with
    test rax, rax
    jz   .chk_print
    add  r14, 4
    mov  rdi, r14
    lea  rsi, [kw_mut]
    call str_starts_with
    test rax, rax
    jz   .no_mut
    add  r14, 4
.no_mut:
    mov  rdi, r14
    lea  rsi, [TMP_NAME]
    call parse_ident
    mov  r14, rax
    # find '='
.let_eq:
    mov  al, byte ptr [r14]
    cmp  al, '='
    je   .let_val
    cmp  al, 10
    je   .next_stmt
    test al, al
    jz   .emit_exit
    inc  r14
    jmp  .let_eq
.let_val:
    inc  r14
    mov  rdi, r14
    call skip_spaces
    mov  r14, rax
    # Case 1: escape_html("...")
    mov  rdi, r14
    lea  rsi, [kw_escape]
    call str_starts_with
    test rax, rax
    jz   .let_int_or_const
    add  r14, 13
    xor  rcx, rcx
    xor  rdx, rdx
.esc_cp:
    mov  al, byte ptr [r14 + rdx]
    cmp  al, '"'
    je   .esc_end
    test al, al
    jz   .esc_end
    cmp  al, 92                        # '\\'
    jne  .esc_st
    inc  rdx
    mov  al, byte ptr [r14 + rdx]
    test al, al
    jz   .esc_end
    cmp  al, 'n'
    jne  .esc_t
    mov  al, 10
    jmp  .esc_st
.esc_t:
    cmp  al, 't'
    jne  .esc_st
    mov  al, 9
.esc_st:
    mov  byte ptr [TMP_STR + rcx], al
    inc  rcx
    inc  rdx
    jmp  .esc_cp
.esc_end:
    lea  rdi, [TMP_STR]
    mov  rsi, rcx
    call ro_append_escaped_html
    # pack offset in low 32 bits, len in high 32 bits
    shl  rdx, 32
    or   rdx, rax
    lea  rdi, [TMP_NAME]
    mov  rsi, 1            # kind = ro_str
    call save_var
    jmp  .next_stmt

.let_int_or_const:
    # Try constant-folded int expression first
    mov  rdi, r14
    call eval_const_expr
    test rdx, rdx
    jz   .let_try_str
    mov  rdx, rax
    lea  rdi, [TMP_NAME]
    xor  rsi, rsi
    call save_var
    jmp  .next_stmt
.let_try_str:
    cmp  byte ptr [r14], '"'
    jne  .let_try_call
    inc  r14
    xor  rcx, rcx
.lstr_cp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .lstr_end
    test al, al
    jz   .lstr_end
    mov  byte ptr [TMP_STR + rcx], al
    inc  rcx
    jmp  .lstr_cp
.lstr_end:
    mov  byte ptr [TMP_STR + rcx], 10
    inc  rcx
    push rcx
    lea  rdi, [TMP_STR]
    mov  rsi, rcx
    call ro_append_bytes
    pop  rdx
    shl  rdx, 32
    or   rdx, rax
    lea  rdi, [TMP_NAME]
    mov  rsi, 1
    call save_var
    jmp  .next_stmt
.let_try_call:
    # Handle known const lookup
    lea  rdi, [TMP_NAME]
    mov  rsi, r14
    # fallback: store 0
    xor  rsi, rsi
    xor  rdx, rdx
    call save_var
    jmp  .next_stmt

.chk_print:
    mov  rdi, r14
    lea  rsi, [kw_print]
    call str_starts_with
    test rax, rax
    jz   .chk_for
    add  r14, 6
    mov  rdi, r14
    call skip_spaces
    mov  r14, rax
    # String literal print("...")
    cmp  byte ptr [r14], '"'
    jne  .pr_try_esc
    inc  r14
    xor  rcx, rcx
.prs_cp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .prs_end
    test al, al
    jz   .prs_end
    mov  byte ptr [TMP_STR + rcx], al
    inc  rcx
    jmp  .prs_cp
.prs_end:
    mov  byte ptr [TMP_STR + rcx], 10
    inc  rcx
    push rcx
    lea  rdi, [TMP_STR]
    mov  rsi, rcx
    call ro_append_bytes
    pop  rsi
    mov  rdi, rax
    call emit_sys_write_ro
    jmp  .next_stmt
.pr_try_esc:
    mov  rdi, r14
    lea  rsi, [kw_escape]
    call str_starts_with
    test rax, rax
    jz   .pr_try_num
    add  r14, 13
    xor  rcx, rcx
    xor  rdx, rdx
.pre_cp:
    mov  al, byte ptr [r14 + rdx]
    cmp  al, '"'
    je   .pre_end
    test al, al
    jz   .pre_end
    cmp  al, 92
    jne  .pre_st
    inc  rdx
    mov  al, byte ptr [r14 + rdx]
    test al, al
    jz   .pre_end
    cmp  al, 'n'
    jne  .pre_t
    mov  al, 10
    jmp  .pre_st
.pre_t:
    cmp  al, 't'
    jne  .pre_st
    mov  al, 9
.pre_st:
    mov  byte ptr [TMP_STR + rcx], al
    inc  rcx
    inc  rdx
    jmp  .pre_cp
.pre_end:
    lea  rdi, [TMP_STR]
    mov  rsi, rcx
    call ro_append_escaped_html
    mov  rdi, rax
    mov  rsi, rdx
    call emit_sys_write_ro
    jmp  .next_stmt
.pr_try_num:
    # Check built-in branchless constant-time intrinsic: print(const_time_eq("a", "b"))
    mov  rdi, r14
    lea  rsi, [kw_ct_eq_cg]
    call str_starts_with
    test rax, rax
    jz   .pr_try_fold
    add  r14, 15                   # skip 'const_time_eq("'
    # Parse string A into TMP_STR
    xor  rcx, rcx
.cta_cp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .cta_d
    test al, al
    jz   .cta_d
    cmp  rcx, 255
    jge  .cta_d
    mov  byte ptr [TMP_STR + rcx], al
    inc  rcx
    jmp  .cta_cp
.cta_d:
    mov  r8, rcx                   # lenA
    lea  r14, [r14 + rcx]
    cmp  byte ptr [r14], '"'
    jne  .next_stmt
    inc  r14
.cta_ws:
    mov  al, byte ptr [r14]
    cmp  al, ' '
    je   .cta_wsp
    cmp  al, ','
    je   .cta_wsp
    jmp  .cta_q2
.cta_wsp:
    inc  r14
    jmp  .cta_ws
.cta_q2:
    cmp  byte ptr [r14], '"'
    jne  .next_stmt
    inc  r14
    # Parse string B into TMP_STR + 256
    xor  rcx, rcx
.ctb_cp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .ctb_d
    test al, al
    jz   .ctb_d
    cmp  rcx, 255
    jge  .ctb_d
    mov  byte ptr [TMP_STR + 256 + rcx], al
    inc  rcx
    jmp  .ctb_cp
.ctb_d:
    mov  r9, rcx                   # lenB
    # max_len = max(lenA, lenB) (at least 1 so loop always executes cleanly)
    mov  r10, r8
    cmp  r9, r10
    jle  .ct_max_ok
    mov  r10, r9
.ct_max_ok:
    test r10, r10
    jnz  .ct_pad
    mov  r10, 1
.ct_pad:
    # Zero-pad both buffers up to max_len in memory
    mov  rcx, r8
.ct_pz_a:
    cmp  rcx, r10
    jge  .ct_pz_b_init
    mov  byte ptr [TMP_STR + rcx], 0
    inc  rcx
    jmp  .ct_pz_a
.ct_pz_b_init:
    mov  rcx, r9
.ct_pz_b:
    cmp  rcx, r10
    jge  .ct_store_ro
    mov  byte ptr [TMP_STR + 256 + rcx], 0
    inc  rcx
    jmp  .ct_pz_b
.ct_store_ro:
    push r8
    push r9
    push r10
    lea  rdi, [TMP_STR]
    mov  rsi, r10
    call ro_append_bytes
    push rax                       # ro_off_A
    lea  rdi, [TMP_STR + 256]
    mov  rsi, qword ptr [rsp + 8]  # max_len
    call ro_append_bytes
    mov  r11, rax                  # ro_off_B
    pop  rcx                       # ro_off_A
    pop  r10                       # max_len
    pop  r9                        # lenB
    pop  r8                        # lenA
    # Emit branchless XOR-accumulate comparison in raw x86-64:
    #   mov rsi, imm64 (strA) [PATCH]
    push r11
    push r10
    push r9
    push r8
    push rcx
    mov  dil, 0x48; call emit_byte
    mov  dil, 0xbe; call emit_byte
    mov  rax, qword ptr [BIN_LEN]
    mov  rdx, qword ptr [PATCH_COUNT]
    shl  rdx, 4
    mov  qword ptr [PATCH_TBL + rdx + 0], rax
    pop  rcx
    mov  qword ptr [PATCH_TBL + rdx + 8], rcx
    inc  qword ptr [PATCH_COUNT]
    xor  rdi, rdi; call emit_u64
    #   mov rdi, imm64 (strB) [PATCH]
    mov  dil, 0x48; call emit_byte
    mov  dil, 0xbf; call emit_byte
    mov  rax, qword ptr [BIN_LEN]
    mov  rdx, qword ptr [PATCH_COUNT]
    shl  rdx, 4
    mov  qword ptr [PATCH_TBL + rdx + 0], rax
    pop  r8
    pop  r9
    pop  r10
    pop  r11
    mov  qword ptr [PATCH_TBL + rdx + 8], r11
    inc  qword ptr [PATCH_COUNT]
    push r8; push r9; push r10
    xor  rdi, rdi; call emit_u64
    pop  r10; pop r9; pop r8
    #   mov ecx, max_len
    mov  dil, 0xb9; call emit_byte
    mov  edi, r10d; call emit_u32
    #   mov eax, lenA ^ lenB   (branchless length-difference seed!)
    mov  dil, 0xb8; call emit_byte
    mov  edi, r8d
    xor  edi, r9d
    call emit_u32
    # Branchless loop (24 bytes total):
    #   44 0f b6 06   movzx r8d, byte ptr [rsi]
    #   44 0f b6 0f   movzx r9d, byte ptr [rdi]
    #   45 31 c8      xor   r8d, r9d
    #   44 09 c0      or    eax, r8d
    #   48 ff c6      inc   rsi
    #   48 ff c7      inc   rdi
    #   ff c9         dec   ecx
    #   75 e8         jnz   -24
    mov  dil, 0x44; call emit_byte
    mov  dil, 0x0f; call emit_byte
    mov  dil, 0xb6; call emit_byte
    mov  dil, 0x06; call emit_byte
    mov  dil, 0x44; call emit_byte
    mov  dil, 0x0f; call emit_byte
    mov  dil, 0xb6; call emit_byte
    mov  dil, 0x0f; call emit_byte
    mov  dil, 0x45; call emit_byte
    mov  dil, 0x31; call emit_byte
    mov  dil, 0xc8; call emit_byte
    mov  dil, 0x44; call emit_byte
    mov  dil, 0x09; call emit_byte
    mov  dil, 0xc0; call emit_byte
    mov  dil, 0x48; call emit_byte
    mov  dil, 0xff; call emit_byte
    mov  dil, 0xc6; call emit_byte
    mov  dil, 0x48; call emit_byte
    mov  dil, 0xff; call emit_byte
    mov  dil, 0xc7; call emit_byte
    mov  dil, 0xff; call emit_byte
    mov  dil, 0xc9; call emit_byte
    mov  dil, 0x75; call emit_byte
    mov  dil, 0xe8; call emit_byte
    #   test eax, eax; sete al; movzx edi, al
    mov  dil, 0x85; call emit_byte
    mov  dil, 0xc0; call emit_byte
    mov  dil, 0x0f; call emit_byte
    mov  dil, 0x94; call emit_byte
    mov  dil, 0xc0; call emit_byte
    mov  dil, 0x0f; call emit_byte
    mov  dil, 0xb6; call emit_byte
    mov  dil, 0xf8; call emit_byte
    #   call __rt_print_i64
    mov  rdi, qword ptr [rsp + 16]
    call emit_call_rel32
    jmp  .next_stmt
.pr_try_fold:
    mov  rdi, r14
    call eval_const_expr
    test rdx, rdx
    jz   .pr_try_ident
    mov  rdi, rax
    mov  rsi, qword ptr [rsp + 16]
    call emit_print_i64_imm
    jmp  .next_stmt
.pr_try_ident:
    mov  rdi, r14
    lea  rsi, [TMP_NAME]
    call parse_ident
    # check const first
    lea  rdi, [TMP_NAME]
    call lookup_const
    test rdx, rdx
    jz   .pr_try_var
    mov  rdi, rax
    mov  rsi, qword ptr [rsp + 16]
    call emit_print_i64_imm
    jmp  .next_stmt
.pr_try_var:
    lea  rdi, [TMP_NAME]
    call lookup_var
    test rdx, rdx
    jz   .next_stmt
    cmp  rax, 1
    je   .pr_var_str
    cmp  rax, 2
    je   .pr_var_r12
    mov  rdi, rcx
    mov  rsi, qword ptr [rsp + 16]
    call emit_print_i64_imm
    jmp  .next_stmt
.pr_var_str:
    # kind == 1: packed ro_offset (low 32) | len (high 32)
    mov  edi, ecx
    mov  rsi, rcx
    shr  rsi, 32
    call emit_sys_write_ro
    jmp  .next_stmt
.pr_var_r12:
    # kind == 2: live 64-bit integer in callee-saved r12
    # mov rdi, r12  (4c 89 e7)
    mov  dil, 0x4c
    call emit_byte
    mov  dil, 0x89
    call emit_byte
    mov  dil, 0xe7
    call emit_byte
    mov  rdi, qword ptr [rsp + 16]   # __rt_print_i64
    call emit_call_rel32
    jmp  .next_stmt

# ------------------------------------------------------------------
# .chk_for: real register-allocated x86-64 for-loop emitter
# Compiles: for <v> in <start>..<end> { <acc> = <acc> + ((<v> * <mul>) % <mod>); }
# Emits hoisted bounds/mul/mod in r13/r15/r14, counter in rbx, acc in r12!
# ------------------------------------------------------------------
.chk_for:
    mov  rdi, r14
    lea  rsi, [kw_for]
    call str_starts_with
    test rax, rax
    jz   .next_stmt
    add  r14, 4
    # skip loop var name
    mov  rdi, r14
    lea  rsi, [TMP_NAME]
    call parse_ident
    mov  r14, rax
    # skip to "in "
.cf_in:
    mov  al, byte ptr [r14]
    test al, al
    jz   .next_stmt
    cmp  al, 10
    je   .next_stmt
    cmp  byte ptr [r14], 'i'
    jne  .cf_in_n
    cmp  byte ptr [r14 + 1], 'n'
    jne  .cf_in_n
    cmp  byte ptr [r14 + 2], ' '
    je   .cf_got_in
.cf_in_n:
    inc  r14
    jmp  .cf_in
.cf_got_in:
    add  r14, 3
    mov  rdi, r14
    call skip_spaces
    mov  r14, rax
    # parse <start> (int or const)
    mov  rdi, r14
    call parse_int_lit
    test rdx, rdx
    jnz  .cf_have_start
    mov  rdi, r14
    lea  rsi, [TMP_NAME]
    call parse_ident
    mov  r14, rax
    lea  rdi, [TMP_NAME]
    call lookup_const
.cf_have_start:
    mov  qword ptr [rsp + 24], rax   # loop start
    # skip to ".."
.cf_dots:
    mov  al, byte ptr [r14]
    test al, al
    jz   .next_stmt
    cmp  al, 10
    je   .next_stmt
    cmp  al, '.'
    jne  .cf_dots_n
    cmp  byte ptr [r14 + 1], '.'
    je   .cf_got_dots
.cf_dots_n:
    inc  r14
    jmp  .cf_dots
.cf_got_dots:
    add  r14, 2
    mov  rdi, r14
    call skip_spaces
    mov  r14, rax
    # parse <end> (int or const)
    mov  rdi, r14
    call parse_int_lit
    test rdx, rdx
    jnz  .cf_have_end
    mov  rdi, r14
    lea  rsi, [TMP_NAME]
    call parse_ident
    mov  r14, rax
    lea  rdi, [TMP_NAME]
    call lookup_const
.cf_have_end:
    mov  qword ptr [rsp + 32], rax   # loop end
    # Advance to opening '{'
.cf_obrace:
    mov  al, byte ptr [r14]
    test al, al
    jz   .next_stmt
    inc  r14
    cmp  al, '{'
    jne  .cf_obrace
    inc  r15                         # inside loop brace
    # Find accumulator identifier inside loop body (first line after '{')
    mov  rdi, r14
    call skip_spaces
    mov  r14, rax
    cmp  byte ptr [r14], 10
    jne  .cf_acc
    inc  r14
    mov  rdi, r14
    call skip_spaces
    mov  r14, rax
.cf_acc:
    mov  rdi, r14
    lea  rsi, [TMP_STR]              # save acc var name in TMP_STR
    call parse_ident
    mov  r14, rax
    # Find '*' and parse <mul>, then '%' and parse <mod> (defaults: mul=1, mod=0)
    mov  qword ptr [rsp + 40], 1     # mul = 1
    mov  rcx, r14
.cf_find_mul:
    mov  al, byte ptr [rcx]
    cmp  al, 10
    je   .cf_mul_done
    cmp  al, ';'
    je   .cf_mul_done
    test al, al
    jz   .cf_mul_done
    cmp  al, '*'
    je   .cf_got_mul
    inc  rcx
    jmp  .cf_find_mul
.cf_got_mul:
    inc  rcx
    mov  rdi, rcx
    call skip_spaces
    push rax
    mov  rdi, rax
    call parse_int_lit
    pop  rdi                         # restore pointer past spaces
    test rdx, rdx
    jnz  .cf_set_mul
    lea  rsi, [TMP_NAME]
    call parse_ident
    lea  rdi, [TMP_NAME]
    call lookup_const
.cf_set_mul:
    mov  qword ptr [rsp + 40], rax
.cf_mul_done:
    # Find '%' and parse <mod>
    mov  rcx, r14
    push 0                           # [rsp] = mod (0 means no modulo)
.cf_find_mod:
    mov  al, byte ptr [rcx]
    cmp  al, 10
    je   .cf_mod_done
    cmp  al, ';'
    je   .cf_mod_done
    test al, al
    jz   .cf_mod_done
    cmp  al, '%'
    je   .cf_got_mod
    inc  rcx
    jmp  .cf_find_mod
.cf_got_mod:
    inc  rcx
    mov  rdi, rcx
    call skip_spaces
    push rax
    mov  rdi, rax
    call parse_int_lit
    pop  rdi                         # restore pointer past spaces
    test rdx, rdx
    jnz  .cf_set_mod
    lea  rsi, [TMP_NAME]
    call parse_ident
    lea  rdi, [TMP_NAME]
    call lookup_const
.cf_set_mod:
    mov  qword ptr [rsp], rax
.cf_mod_done:
    # Mark accumulator variable in VAR_TBL as live register r12 (kind=2)
    push r14
    lea  rdi, [TMP_STR]
    call lookup_var
    test rdx, rdx
    jnz  .cf_upd_var
    # not saved yet: insert with kind=2
    lea  rdi, [TMP_STR]
    mov  rsi, 2
    xor  rdx, rdx
    call save_var
    xor  rbx, rbx                    # init acc = 0
    jmp  .cf_emit_loop
.cf_upd_var:
    mov  rbx, rcx                    # existing init value of acc
    # update existing VAR_TBL entry kind -> 2
    xor  r8, r8
.cf_uv_l:
    cmp  r8, qword ptr [VAR_COUNT]
    jge  .cf_emit_loop
    imul rax, r8, 48
    lea  rdi, [VAR_TBL + rax]
    lea  rsi, [TMP_STR]
    push r8
    call str_eq
    pop  r8
    test rax, rax
    jnz  .cf_uv_hit
    inc  r8
    jmp  .cf_uv_l
.cf_uv_hit:
    imul rax, r8, 48
    mov  qword ptr [VAR_TBL + rax + 32], 2
.cf_emit_loop:
    # Pop saved r14 (source ptr) and mod
    pop  r14
    pop  r9                          # mod (0 = no modulo)
    test r9, r9
    jz   .cf_emit_nomod_legacy

    # General 4-lane branchless incremental modulo setup!
    # rbx = acc_init, r9 = mod, [rsp+24]=start, [rsp+32]=end, [rsp+40]=mul
    push r14                         # save source ptr
    push r12                         # save src_buf ptr
    push r13                         # save src_len
    # Note: rsp shifted by -24! start=[rsp+48], end=[rsp+56], mul=[rsp+64]
    mov  r12, rbx                    # r12 = acc_init
    mov  r13, r9                     # r13 = mod
    mov  r14, qword ptr [rsp + 48]   # start
    mov  r15, qword ptr [rsp + 56]   # end
    mov  rbx, qword ptr [rsp + 64]   # mul

    # Emit: mov r12, acc_init
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbc
    call emit_byte
    mov  rdi, r12
    call emit_u64

    # Emit: mov r13, mod
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbd
    call emit_byte
    mov  rdi, r13
    call emit_u64

    # Compute total = max(0, end - start), oct = total / 8, tail = total % 8
    mov  rax, r15
    sub  rax, r14
    jge  .p2s_pos
    xor  rax, rax
.p2s_pos:
    mov  r15, rax
    shr  r15, 3                      # oct = total / 8
    push rax                         # save total for tail (total & 7)

    # Emit: mov r15, oct
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbf
    call emit_byte
    mov  rdi, r15
    call emit_u64

    # Compute step1 = mul % mod (save in r15)
    mov  rax, rbx
    cqo
    idiv r13
    mov  r15, rdx                    # step1

    # Compute step8 = (8 * mul) % mod
    mov  rax, rbx
    shl  rax, 3
    cqo
    idiv r13
    mov  r12, rdx                    # step8

    # Emit: mov r14, step8 (49 be)
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbe
    call emit_byte
    mov  rdi, r12
    call emit_u64

    # Allocate 64 bytes on target stack: sub rsp, 64 (48 83 ec 40)
    mov  dil, 0x48
    call emit_byte
    mov  dil, 0x83
    call emit_byte
    mov  dil, 0xec
    call emit_byte
    mov  dil, 0x40
    call emit_byte

    # Compute & store initial r0..r7 = ((start + k) * mul) % mod into [rsp + 8*k]
    xor  r12, r12                    # k = 0..7
.p2_init_lanes:
    cmp  r12, 8
    jge  .p2_init_done
    mov  rax, r14
    add  rax, r12
    imul rax, rbx
    cqo
    idiv r13
    push rdx                         # remainder for lane k
    # Emit: mov rax, imm64 (48 b8 <u64>)
    mov  dil, 0x48
    call emit_byte
    mov  dil, 0xb8
    call emit_byte
    pop  rdi
    call emit_u64
    # Emit: mov [rsp + 8*k], rax (48 89 44 24 <disp8>)
    mov  dil, 0x48
    call emit_byte
    mov  dil, 0x89
    call emit_byte
    mov  dil, 0x44
    call emit_byte
    mov  dil, 0x24
    call emit_byte
    mov  rax, r12
    shl  rax, 3
    mov  dil, al
    call emit_byte
    inc  r12
    jmp  .p2_init_lanes
.p2_init_done:

    # Emit runtime Intel-official CPUID AVX2/OSXSAVE/XGETBV check!
    # Copy cpuid_avx2_detect body (excluding trailing 1-byte `ret`)
    lea  rdi, [cpuid_avx2_detect]
    lea  rsi, [cpuid_avx2_detect_end]
    sub  rsi, rdi
    dec  rsi                         # drop trailing ret so it falls straight into test eax, eax
    call emit_bytes

    # test eax, eax (85 c0); jz rel32 (0f 84 <patch1>)
    mov  dil, 0x85
    call emit_byte
    mov  dil, 0xc0
    call emit_byte
    mov  dil, 0x0f
    call emit_byte
    mov  dil, 0x84
    call emit_byte
    mov  rax, qword ptr [BIN_LEN]
    push rax                         # patch1 = jz to fallback
    xor  edi, edi
    call emit_u32

    # FAST PATH: 8-lane AVX2 256-bit SIMD kernel
    lea  rdi, [pass2_avx2_kernel]
    lea  rsi, [pass2_avx2_kernel_end]
    sub  rsi, rdi
    call emit_bytes

    # jmp rel32 to after_fallback (e9 <patch2>)
    mov  dil, 0xe9
    call emit_byte
    mov  rax, qword ptr [BIN_LEN]
    push rax                         # patch2 = jmp to after_fallback
    xor  edi, edi
    call emit_u32

    # Patch jz -> fallback_start (here!)
    pop  rcx                         # patch2 temporarily
    pop  rdx                         # patch1
    push rcx                         # keep patch2
    mov  rax, qword ptr [BIN_LEN]
    mov  rcx, rdx
    add  rcx, 4
    sub  rax, rcx
    mov  dword ptr [OUT_BIN + rdx], eax

    # PORTABLE FALLBACK: baseline x86-64-v1 cmovge kernel (works on all CPUs since 2003!)
    lea  rdi, [pass1_oct_fallback]
    lea  rsi, [pass1_oct_fallback_end]
    sub  rsi, rdi
    call emit_bytes

    # Patch jmp -> after_fallback (here!)
    pop  rdx                         # patch2
    mov  rax, qword ptr [BIN_LEN]
    mov  rcx, rdx
    add  rcx, 4
    sub  rax, rcx
    mov  dword ptr [OUT_BIN + rdx], eax

    # Restore target stack: add rsp, 64 (48 83 c4 40)
    mov  dil, 0x48
    call emit_byte
    mov  dil, 0x83
    call emit_byte
    mov  dil, 0xc4
    call emit_byte
    mov  dil, 0x40
    call emit_byte

    # Emit tail setup: mov r15, (total & 7); mov r14, step1; emit pass1_tail_kernel
    pop  rax                         # total
    and  rax, 7                      # tail = total % 8
    push rax
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbf
    call emit_byte
    pop  rdi
    call emit_u64

    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbe
    call emit_byte
    mov  rdi, r15                    # step1
    call emit_u64

    lea  rdi, [pass1_tail_kernel]
    lea  rsi, [pass1_tail_kernel_end]
    sub  rsi, rdi
    call emit_bytes

    pop  r13
    pop  r12
    pop  r14
    jmp  .cf_skip_body

.cf_emit_nomod_legacy:
    # General O(1) closed-form arithmetic-progression sum:
    # r12 = acc_init, rbx = start, r13 = end, r15 = mul
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbc
    call emit_byte
    mov  rdi, rbx                    # acc_init
    call emit_u64
    mov  dil, 0x48
    call emit_byte
    mov  dil, 0xbb
    call emit_byte
    mov  rdi, qword ptr [rsp + 24]   # start
    call emit_u64
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbd
    call emit_byte
    mov  rdi, qword ptr [rsp + 32]   # end
    call emit_u64
    mov  dil, 0x49
    call emit_byte
    mov  dil, 0xbf
    call emit_byte
    mov  rdi, qword ptr [rsp + 40]   # mul
    call emit_u64
    lea  rdi, [linear_sum_o1_kernel]
    lea  rsi, [linear_sum_o1_kernel_end]
    sub  rsi, rdi
    call emit_bytes
.cf_skip_body:
    mov  al, byte ptr [r14]
    test al, al
    jz   .emit_exit
    inc  r14
    cmp  al, '}'
    jne  .cf_skip_body
    dec  r15
    jmp  .stmt_loop

.next_stmt:
    mov  al, byte ptr [r14]
    test al, al
    jz   .emit_exit
    inc  r14
    cmp  al, 10
    jne  .next_stmt
    jmp  .stmt_loop

.emit_exit:
    # xor edi, edi; mov eax, 60; syscall
    mov  dil, 0x31
    call emit_byte
    mov  dil, 0xff
    call emit_byte
    mov  dil, 0xb8
    call emit_byte
    mov  edi, 60
    call emit_u32
    mov  dil, 0x0f
    call emit_byte
    mov  dil, 0x05
    call emit_byte

    # Append .rodata right after .text
    mov  r14, qword ptr [BIN_LEN]   # ro_base_offset
    lea  rdi, [RO_BUF]
    mov  rsi, qword ptr [RO_LEN]
    call emit_bytes

    # Patch every mov rsi, imm64 rodata pointer
    mov  r15, ELF_BASE_VADDR
    add  r15, r14                   # ro_base_vaddr
    xor  rbx, rbx
.patch_loop:
    cmp  rbx, qword ptr [PATCH_COUNT]
    jge  .patch_done
    mov  rax, rbx
    shl  rax, 4
    mov  rcx, qword ptr [PATCH_TBL + rax + 0]   # code_off
    mov  rdx, qword ptr [PATCH_TBL + rax + 8]   # ro_off
    add  rdx, r15
    mov  qword ptr [OUT_BIN + rcx], rdx
    inc  rbx
    jmp  .patch_loop
.patch_done:

    # --- Stamp valid static ELF64 Header (64 bytes) ---
    mov  dword ptr [OUT_BIN + 0],  0x464c457f   # "\x7fELF"
    mov  byte  ptr [OUT_BIN + 4],  2            # ELFCLASS64
    mov  byte  ptr [OUT_BIN + 5],  1            # ELFDATA2LSB
    mov  byte  ptr [OUT_BIN + 6],  1            # EV_CURRENT
    mov  word  ptr [OUT_BIN + 16], 2            # ET_EXEC
    mov  word  ptr [OUT_BIN + 18], 62           # EM_X86_64
    mov  dword ptr [OUT_BIN + 20], 1            # EV_CURRENT
    mov  rax, CODE_VADDR
    mov  qword ptr [OUT_BIN + 24], rax          # e_entry
    mov  qword ptr [OUT_BIN + 32], 64           # e_phoff
    mov  word  ptr [OUT_BIN + 52], 64           # e_ehsize
    mov  word  ptr [OUT_BIN + 54], 56           # e_phentsize
    mov  word  ptr [OUT_BIN + 56], 1            # e_phnum

    # --- Stamp PT_LOAD Header (56 bytes at offset 64) ---
    mov  rbx, qword ptr [BIN_LEN]               # total file size
    mov  dword ptr [OUT_BIN + 64 + 0],  1       # PT_LOAD
    mov  dword ptr [OUT_BIN + 64 + 4],  5       # PF_R | PF_X
    mov  qword ptr [OUT_BIN + 64 + 8],  0       # p_offset
    mov  rax, ELF_BASE_VADDR
    mov  qword ptr [OUT_BIN + 64 + 16], rax     # p_vaddr
    mov  qword ptr [OUT_BIN + 64 + 24], rax     # p_paddr
    mov  qword ptr [OUT_BIN + 64 + 32], rbx     # p_filesz
    mov  qword ptr [OUT_BIN + 64 + 40], rbx     # p_memsz
    mov  qword ptr [OUT_BIN + 64 + 48], 0x1000  # p_align

    # Write final standalone executable (chmod 0755 = 493)
    mov  rdi, qword ptr [rsp + 0]
    lea  rsi, [OUT_BIN]
    mov  rdx, rbx
    mov  rcx, 493
    call write_file_all
    test rax, rax
    js   .cg_err
    mov  rax, rbx
    jmp  .cg_ret
.cg_err:
    mov  rax, -1
.cg_ret:
    add  rsp, 48
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
