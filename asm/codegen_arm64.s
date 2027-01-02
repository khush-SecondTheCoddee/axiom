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
A64_BIN:        .skip 131072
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

# Dynamic string table (.dynstr) for ARM64 ET_DYN shared library (libaxfm.so)
a64_dynstr:
    .byte 0                                         # off 0: ""
    .asciz "libaxfm.so"                             # off 1
    .asciz "ax_fb_init"                             # off 12
    .asciz "ax_fb_touch"                            # off 23
    .asciz "ax_fb_render"                           # off 35
    .asciz "_start"                                 # off 48
a64_dynstr_end:

# Section header string table (.shstrtab)
a64_shstrtab:
    .byte 0                                         # off 0: ""
    .asciz ".text"                                  # off 1
    .asciz ".dynsym"                                # off 7
    .asciz ".dynstr"                                # off 15
    .asciz ".hash"                                  # off 23
    .asciz ".dynamic"                               # off 29
    .asciz ".bss"                                   # off 38
    .asciz ".shstrtab"                              # off 43
a64_shstrtab_end:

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
    cmp  qword ptr [SHARED_FLAG], 1
    jne  .a64_not_sh
    push rdi; push rsi; push rdx
    lea  rsi, [a64_kw_axfm]
    call str_contains
    test rax, rax
    pop  rdx; pop rsi; pop rdi
    jnz  compile_ax_arm64_shared
    mov  rcx, 1                     # arch = ARM64 (EM_AARCH64=183)
    jmp  compile_ax_custom_so
.a64_not_sh:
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

# ------------------------------------------------------------------
# Helper: SysV ELF hash(rdi=cstr) -> eax
# ------------------------------------------------------------------
a64_elf_hash:
    xor  eax, eax
.aeh_lp:
    movzx ecx, byte ptr [rdi]
    test ecx, ecx
    jz   .aeh_ret
    shl  eax, 4
    add  eax, ecx
    mov  edx, eax
    and  edx, 0xf0000000
    jz   .aeh_ng
    mov  r8d, edx
    shr  r8d, 24
    xor  eax, r8d
.aeh_ng:
    not  edx
    and  eax, edx
    inc  rdi
    jmp  .aeh_lp
.aeh_ret:
    ret

# ------------------------------------------------------------------
# Emits valid zero-libc ARM64 ET_DYN shared library (libaxfm.so)
#   - EM_AARCH64 (183), ET_DYN (3), 0x10000 page alignment
#   - Strict W^X:
#       PT_LOAD[0] PF_R|PF_X (5): 0x00000 .. 0x1000+blob_len (.dynsym/.dynstr/.hash/.text)
#       PT_LOAD[1] PF_R|PF_W (6): 0x10000 .. filesz=0x100, memsz=0x10000 (.dynamic + .bss)
#       PT_DYNAMIC PF_R|PF_W (6): 0x10000 (8 x Elf64_Dyn)
#       PT_GNU_STACK PF_R|PF_W (6): non-executable stack
#   - Exports: ax_fb_init, ax_fb_touch, ax_fb_render, _start
#   - Zero relocations inside .text; g_state at PC-relative 0x10100!
# ------------------------------------------------------------------
compile_ax_arm64_shared:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdx                   # out_path

    # Zero entire output image buffer up to 0x10700 (67,328 bytes)
    lea  rdi, [A64_BIN]
    mov  rsi, 0x10700
    call mem_zero

    # Compute blob_len
    lea  rsi, [a64_axfm_fb_start]
    lea  r13, [a64_axfm_fb_end]
    sub  r13, rsi                   # blob_len
    cmp  r13, 0xe800
    jg   .as_err

    # Copy pure PIC AArch64 .text blob at file offset 0x1000 (vaddr 0x1000)
    xor  rcx, rcx
.as_cp_txt:
    cmp  rcx, r13
    jge  .as_dynstr
    mov  al, byte ptr [rsi + rcx]
    mov  byte ptr [A64_BIN + 0x1000 + rcx], al
    inc  rcx
    jmp  .as_cp_txt

.as_dynstr:
    # Copy .dynstr at 0x0300
    lea  rsi, [a64_dynstr]
    lea  r14, [a64_dynstr_end]
    sub  r14, rsi                   # dynstr_len
    xor  rcx, rcx
.as_cp_ds:
    cmp  rcx, r14
    jge  .as_dynsym
    mov  al, byte ptr [rsi + rcx]
    mov  byte ptr [A64_BIN + 0x0300 + rcx], al
    inc  rcx
    jmp  .as_cp_ds

.as_dynsym:
    # Populate .dynsym at 0x0200 (5 entries x 24B = 120B)
    # [0] STN_UNDEF already zeroed
    # Helper macro for Elf64_Sym at A64_BIN + 0x200 + idx*24
    # st_name(4), st_info(1), st_other(1), st_shndx(2), st_value(8), st_size(8)
    # [1] ax_fb_init (dynstr off 12)
    mov  dword ptr [A64_BIN + 0x200 + 24 + 0], 12
    mov  byte  ptr [A64_BIN + 0x200 + 24 + 4], 0x12   # STB_GLOBAL | STT_FUNC
    mov  word  ptr [A64_BIN + 0x200 + 24 + 6], 1      # shndx = .text
    mov  rax, qword ptr [a64_axfm_off_init]
    add  rax, 0x1000
    mov  qword ptr [A64_BIN + 0x200 + 24 + 8], rax
    mov  qword ptr [A64_BIN + 0x200 + 24 + 16], 48

    # [2] ax_fb_touch (dynstr off 23)
    mov  dword ptr [A64_BIN + 0x200 + 48 + 0], 23
    mov  byte  ptr [A64_BIN + 0x200 + 48 + 4], 0x12
    mov  word  ptr [A64_BIN + 0x200 + 48 + 6], 1
    mov  rax, qword ptr [a64_axfm_off_touch]
    add  rax, 0x1000
    mov  qword ptr [A64_BIN + 0x200 + 48 + 8], rax
    mov  qword ptr [A64_BIN + 0x200 + 48 + 16], 48

    # [3] ax_fb_render (dynstr off 35)
    mov  dword ptr [A64_BIN + 0x200 + 72 + 0], 35
    mov  byte  ptr [A64_BIN + 0x200 + 72 + 4], 0x12
    mov  word  ptr [A64_BIN + 0x200 + 72 + 6], 1
    mov  rax, qword ptr [a64_axfm_off_render]
    add  rax, 0x1000
    mov  qword ptr [A64_BIN + 0x200 + 72 + 8], rax
    mov  qword ptr [A64_BIN + 0x200 + 72 + 16], 48

    # [4] _start (dynstr off 48)
    mov  dword ptr [A64_BIN + 0x200 + 96 + 0], 48
    mov  byte  ptr [A64_BIN + 0x200 + 96 + 4], 0x12
    mov  word  ptr [A64_BIN + 0x200 + 96 + 6], 1
    mov  qword ptr [A64_BIN + 0x200 + 96 + 8], 0x1000
    mov  qword ptr [A64_BIN + 0x200 + 96 + 16], 48

    # Build SysV .hash table at 0x0400 (nbucket=3, nchain=5, buckets[3], chains[5] = 40B)
    mov  dword ptr [A64_BIN + 0x400 + 0], 3           # nbucket
    mov  dword ptr [A64_BIN + 0x400 + 4], 5           # nchain
    # Insert symbols 1..4 into buckets/chains
    mov  rbx, 1
.as_hl:
    cmp  rbx, 5
    jge  .as_dynamic
    imul rax, rbx, 24
    mov  ecx, dword ptr [A64_BIN + 0x200 + rax]       # st_name
    lea  rdi, [A64_BIN + 0x300 + rcx]
    call a64_elf_hash
    xor  edx, edx
    mov  ecx, 3
    div  ecx                                          # edx = bucket idx (0..2)
    # Chain insert: old = buckets[edx]; buckets[edx] = rbx; chains[rbx] = old
    mov  r8d, dword ptr [A64_BIN + 0x400 + 8 + rdx*4]
    mov  dword ptr [A64_BIN + 0x400 + 8 + rdx*4], ebx
    mov  dword ptr [A64_BIN + 0x400 + 20 + rbx*4], r8d
    inc  rbx
    jmp  .as_hl

.as_dynamic:
    # Populate .dynamic at 0x10000 (inside RW PT_LOAD[1])
    # DT_HASH(4) = 0x400
    mov  qword ptr [A64_BIN + 0x10000 + 0],   4
    mov  qword ptr [A64_BIN + 0x10000 + 8],   0x400
    # DT_STRTAB(5) = 0x300
    mov  qword ptr [A64_BIN + 0x10000 + 16],  5
    mov  qword ptr [A64_BIN + 0x10000 + 24],  0x300
    # DT_SYMTAB(6) = 0x200
    mov  qword ptr [A64_BIN + 0x10000 + 32],  6
    mov  qword ptr [A64_BIN + 0x10000 + 40],  0x200
    # DT_STRSZ(10) = dynstr_len
    mov  qword ptr [A64_BIN + 0x10000 + 48],  10
    mov  qword ptr [A64_BIN + 0x10000 + 56],  r14
    # DT_SYMENT(11) = 24
    mov  qword ptr [A64_BIN + 0x10000 + 64],  11
    mov  qword ptr [A64_BIN + 0x10000 + 72],  24
    # DT_SONAME(14) = 1 ("libaxfm.so")
    mov  qword ptr [A64_BIN + 0x10000 + 80],  14
    mov  qword ptr [A64_BIN + 0x10000 + 88],  1
    # DT_NULL(0)
    mov  qword ptr [A64_BIN + 0x10000 + 96],  0
    mov  qword ptr [A64_BIN + 0x10000 + 104], 0

    # Copy .shstrtab at 0x10400
    lea  rsi, [a64_shstrtab]
    lea  r15, [a64_shstrtab_end]
    sub  r15, rsi
    xor  rcx, rcx
.as_cp_shs:
    cmp  rcx, r15
    jge  .as_hdrs
    mov  al, byte ptr [rsi + rcx]
    mov  byte ptr [A64_BIN + 0x10400 + rcx], al
    inc  rcx
    jmp  .as_cp_shs

.as_hdrs:
    # ELF64 Header (ET_DYN=3, EM_AARCH64=183)
    mov  dword ptr [A64_BIN + 0],  0x464c457f
    mov  byte  ptr [A64_BIN + 4],  2                  # ELFCLASS64
    mov  byte  ptr [A64_BIN + 5],  1                  # ELFDATA2LSB
    mov  byte  ptr [A64_BIN + 6],  1                  # EV_CURRENT
    mov  word  ptr [A64_BIN + 16], 3                  # ET_DYN (shared object)
    mov  word  ptr [A64_BIN + 18], 183                # EM_AARCH64
    mov  dword ptr [A64_BIN + 20], 1                  # EV_CURRENT
    mov  qword ptr [A64_BIN + 24], 0x1000             # e_entry
    mov  qword ptr [A64_BIN + 32], 64                 # e_phoff
    mov  qword ptr [A64_BIN + 40], 0x10500            # e_shoff
    mov  word  ptr [A64_BIN + 52], 64                 # e_ehsize
    mov  word  ptr [A64_BIN + 54], 56                 # e_phentsize
    mov  word  ptr [A64_BIN + 56], 4                  # e_phnum
    mov  word  ptr [A64_BIN + 58], 64                 # e_shentsize
    mov  word  ptr [A64_BIN + 60], 8                  # e_shnum
    mov  word  ptr [A64_BIN + 62], 7                  # e_shstrndx

    # Phdr[0]: PT_LOAD (PF_R | PF_X = 5) at 0x0, filesz/memsz = 0x1000 + blob_len, align = 0x10000
    lea  rax, [r13 + 0x1000]
    mov  dword ptr [A64_BIN + 64 + 0],  1             # PT_LOAD
    mov  dword ptr [A64_BIN + 64 + 4],  5             # PF_R | PF_X
    mov  qword ptr [A64_BIN + 64 + 8],  0             # p_offset
    mov  qword ptr [A64_BIN + 64 + 16], 0             # p_vaddr
    mov  qword ptr [A64_BIN + 64 + 24], 0             # p_paddr
    mov  qword ptr [A64_BIN + 64 + 32], rax           # p_filesz
    mov  qword ptr [A64_BIN + 64 + 40], rax           # p_memsz
    mov  qword ptr [A64_BIN + 64 + 48], 0x10000       # p_align

    # Phdr[1]: PT_LOAD (PF_R | PF_W = 6) at 0x10000, filesz=0x100, memsz=0x10000, align=0x10000
    mov  dword ptr [A64_BIN + 120 + 0],  1            # PT_LOAD
    mov  dword ptr [A64_BIN + 120 + 4],  6            # PF_R | PF_W
    mov  qword ptr [A64_BIN + 120 + 8],  0x10000      # p_offset
    mov  qword ptr [A64_BIN + 120 + 16], 0x10000      # p_vaddr
    mov  qword ptr [A64_BIN + 120 + 24], 0x10000      # p_paddr
    mov  qword ptr [A64_BIN + 120 + 32], 0x100        # p_filesz
    mov  qword ptr [A64_BIN + 120 + 40], 0x10000      # p_memsz
    mov  qword ptr [A64_BIN + 120 + 48], 0x10000      # p_align

    # Phdr[2]: PT_DYNAMIC (PF_R | PF_W = 6) at 0x10000, size=128
    mov  dword ptr [A64_BIN + 176 + 0],  2            # PT_DYNAMIC
    mov  dword ptr [A64_BIN + 176 + 4],  6            # PF_R | PF_W
    mov  qword ptr [A64_BIN + 176 + 8],  0x10000      # p_offset
    mov  qword ptr [A64_BIN + 176 + 16], 0x10000      # p_vaddr
    mov  qword ptr [A64_BIN + 176 + 24], 0x10000      # p_paddr
    mov  qword ptr [A64_BIN + 176 + 32], 128          # p_filesz
    mov  qword ptr [A64_BIN + 176 + 40], 128          # p_memsz
    mov  qword ptr [A64_BIN + 176 + 48], 8            # p_align

    # Phdr[3]: PT_GNU_STACK (PF_R | PF_W = 6) non-executable stack
    mov  dword ptr [A64_BIN + 232 + 0],  0x6474e551   # PT_GNU_STACK
    mov  dword ptr [A64_BIN + 232 + 4],  6            # PF_R | PF_W
    mov  qword ptr [A64_BIN + 232 + 48], 16

    # Section Headers at 0x10500 (8 x 64B = 512B -> total file = 0x10700 = 67,328B)
    # Shdr[0]: SHT_NULL (already zero)
    # Shdr[1]: .text (name off 1, SHT_PROGBITS=1, SHF_ALLOC|SHF_EXECINSTR=6)
    mov  dword ptr [A64_BIN + 0x10540 + 0],  1
    mov  dword ptr [A64_BIN + 0x10540 + 4],  1
    mov  qword ptr [A64_BIN + 0x10540 + 8],  6
    mov  qword ptr [A64_BIN + 0x10540 + 16], 0x1000
    mov  qword ptr [A64_BIN + 0x10540 + 24], 0x1000
    mov  qword ptr [A64_BIN + 0x10540 + 32], r13
    mov  qword ptr [A64_BIN + 0x10540 + 48], 16

    # Shdr[2]: .dynsym (name off 7, SHT_DYNSYM=11, SHF_ALLOC=2, link=3, info=1, entsize=24)
    mov  dword ptr [A64_BIN + 0x10580 + 0],  7
    mov  dword ptr [A64_BIN + 0x10580 + 4],  11
    mov  qword ptr [A64_BIN + 0x10580 + 8],  2
    mov  qword ptr [A64_BIN + 0x10580 + 16], 0x200
    mov  qword ptr [A64_BIN + 0x10580 + 24], 0x200
    mov  qword ptr [A64_BIN + 0x10580 + 32], 120
    mov  dword ptr [A64_BIN + 0x10580 + 40], 3
    mov  dword ptr [A64_BIN + 0x10580 + 44], 1
    mov  qword ptr [A64_BIN + 0x10580 + 48], 8
    mov  qword ptr [A64_BIN + 0x10580 + 56], 24

    # Shdr[3]: .dynstr (name off 15, SHT_STRTAB=3, SHF_ALLOC=2)
    mov  dword ptr [A64_BIN + 0x105c0 + 0],  15
    mov  dword ptr [A64_BIN + 0x105c0 + 4],  3
    mov  qword ptr [A64_BIN + 0x105c0 + 8],  2
    mov  qword ptr [A64_BIN + 0x105c0 + 16], 0x300
    mov  qword ptr [A64_BIN + 0x105c0 + 24], 0x300
    mov  qword ptr [A64_BIN + 0x105c0 + 32], r14
    mov  qword ptr [A64_BIN + 0x105c0 + 48], 1

    # Shdr[4]: .hash (name off 23, SHT_HASH=5, SHF_ALLOC=2, link=2, entsize=4)
    mov  dword ptr [A64_BIN + 0x10600 + 0],  23
    mov  dword ptr [A64_BIN + 0x10600 + 4],  5
    mov  qword ptr [A64_BIN + 0x10600 + 8],  2
    mov  qword ptr [A64_BIN + 0x10600 + 16], 0x400
    mov  qword ptr [A64_BIN + 0x10600 + 24], 0x400
    mov  qword ptr [A64_BIN + 0x10600 + 32], 40
    mov  dword ptr [A64_BIN + 0x10600 + 40], 2
    mov  qword ptr [A64_BIN + 0x10600 + 48], 8
    mov  qword ptr [A64_BIN + 0x10600 + 56], 4

    # Shdr[5]: .dynamic (name off 29, SHT_DYNAMIC=6, SHF_ALLOC|SHF_WRITE=3, link=3, entsize=16)
    mov  dword ptr [A64_BIN + 0x10640 + 0],  29
    mov  dword ptr [A64_BIN + 0x10640 + 4],  6
    mov  qword ptr [A64_BIN + 0x10640 + 8],  3
    mov  qword ptr [A64_BIN + 0x10640 + 16], 0x10000
    mov  qword ptr [A64_BIN + 0x10640 + 24], 0x10000
    mov  qword ptr [A64_BIN + 0x10640 + 32], 128
    mov  dword ptr [A64_BIN + 0x10640 + 40], 3
    mov  qword ptr [A64_BIN + 0x10640 + 48], 8
    mov  qword ptr [A64_BIN + 0x10640 + 56], 16

    # Shdr[6]: .bss (name off 38, SHT_NOBITS=8, SHF_ALLOC|SHF_WRITE=3)
    mov  dword ptr [A64_BIN + 0x10680 + 0],  38
    mov  dword ptr [A64_BIN + 0x10680 + 4],  8
    mov  qword ptr [A64_BIN + 0x10680 + 8],  3
    mov  qword ptr [A64_BIN + 0x10680 + 16], 0x10100
    mov  qword ptr [A64_BIN + 0x10680 + 24], 0x10100
    mov  qword ptr [A64_BIN + 0x10680 + 32], 0x8000
    mov  qword ptr [A64_BIN + 0x10680 + 48], 16

    # Shdr[7]: .shstrtab (name off 43, SHT_STRTAB=3)
    mov  dword ptr [A64_BIN + 0x106c0 + 0],  43
    mov  dword ptr [A64_BIN + 0x106c0 + 4],  3
    mov  qword ptr [A64_BIN + 0x106c0 + 8],  0
    mov  qword ptr [A64_BIN + 0x106c0 + 16], 0
    mov  qword ptr [A64_BIN + 0x106c0 + 24], 0x10400
    mov  qword ptr [A64_BIN + 0x106c0 + 32], r15
    mov  qword ptr [A64_BIN + 0x106c0 + 48], 1

    # Write libaxfm.so (0x10700 bytes, mode 0755)
    mov  rdi, r12
    lea  rsi, [A64_BIN]
    mov  rdx, 0x10700
    mov  rcx, 493
    call write_file_all
    test rax, rax
    js   .as_err
    mov  rax, 0x10700
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret
.as_err:
    mov  rax, -1
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret

# Emits standalone static Linux AArch64 ELF64 (EM_AARCH64=183, strict W^X)
# containing the full dynamic-resolution live-fs ARGB8888 axfm engine + 8x16 font.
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
    sub  r13, rsi                   # blob_len
    xor  rcx, rcx
.axf_cp:
    cmp  rcx, r13
    jge  .axf_hdr
    mov  al, byte ptr [rsi + rcx]
    mov  byte ptr [A64_BIN + A64_HDR_TOTAL + rcx], al
    inc  rcx
    jmp  .axf_cp

.axf_hdr:
    lea  rbx, [r13 + A64_HDR_TOTAL] # total ELF size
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
