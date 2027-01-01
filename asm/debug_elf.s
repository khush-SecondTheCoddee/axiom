.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v5.0.0 — ELF64 Symbol & Per-Instruction DWARF v4 Debug Appender (`-g`)
# Reads an emitted static x86-64 ELF64 binary, appends:
#   - .debug_line (full DWARF v4 unit with file table, DW_LNE_set_address,
#                  per-statement DW_LNS_advance_pc/line/copy from V5_LINE_MAP,
#                  and DW_LNE_end_sequence — decodes cleanly in readelf & gdb!)
#   - .symtab     (NULL + _start global symbol at e_entry)
#   - .strtab     ("\0_start\0")
#   - .shstrtab   ("\0.text\0.symtab\0.strtab\0.shstrtab\0.debug_line\0")
#   - Section Header Table (6 Elf64_Shdr entries = 384 bytes)
# ------------------------------------------------------------------

.section .bss
.align 8
DBG_BUF:        .skip 131072
DBG_DL_BUF:     .skip 16384
DBG_DL_LEN:     .skip 8

.section .rodata
dbg_shstrtab:
    .byte 0                                # 0: ""
    .asciz ".text"                         # 1
    .asciz ".symtab"                       # 7
    .asciz ".strtab"                       # 15
    .asciz ".shstrtab"                     # 23
    .asciz ".debug_line"                   # 33
dbg_shstrtab_end:
.equ DBG_SHSTR_SZ, dbg_shstrtab_end - dbg_shstrtab

dbg_strtab:
    .byte 0                                # 0: ""
    .asciz "_start"                        # 1
dbg_strtab_end:
.equ DBG_STR_SZ, dbg_strtab_end - dbg_strtab

dbg_src_default:
    .asciz "source.ax"

.text

# dbg_pb(dil = byte)
dbg_pb:
    mov  rax, qword ptr [DBG_DL_LEN]
    cmp  rax, 16000
    jge  .dpb_d
    mov  byte ptr [DBG_DL_BUF + rax], dil
    inc  rax
    mov  qword ptr [DBG_DL_LEN], rax
.dpb_d:
    ret

# dbg_uleb(rdi = unsigned 64-bit)
dbg_uleb:
    push rbx
    mov  rbx, rdi
.dul_l:
    mov  rax, rbx
    and  eax, 0x7f
    shr  rbx, 7
    test rbx, rbx
    jz   .dul_last
    or   eax, 0x80
    mov  dil, al
    call dbg_pb
    jmp  .dul_l
.dul_last:
    mov  dil, al
    call dbg_pb
    pop  rbx
    ret

# dbg_sleb(rdi = signed 64-bit)
dbg_sleb:
    push rbx
    mov  rbx, rdi
.dsl_l:
    mov  eax, ebx
    and  eax, 0x7f
    sar  rbx, 7
    # Done if (rbx == 0 && (al & 0x40) == 0) || (rbx == -1 && (al & 0x40) != 0)
    test rbx, rbx
    jnz  .dsl_m1
    test al, 0x40
    jz   .dsl_last
.dsl_m1:
    cmp  rbx, -1
    jne  .dsl_more
    test al, 0x40
    jnz  .dsl_last
.dsl_more:
    or   eax, 0x80
    mov  dil, al
    call dbg_pb
    jmp  .dsl_l
.dsl_last:
    mov  dil, al
    call dbg_pb
    pop  rbx
    ret

# build_dwarf_line(rdi = e_entry) -> fills DBG_DL_BUF, DBG_DL_LEN
build_dwarf_line:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdi                          # e_entry
    mov  qword ptr [DBG_DL_LEN], 0

    # Reserve unit_length (4B at offset 0)
    mov dil, 0; call dbg_pb; call dbg_pb; call dbg_pb; call dbg_pb
    # version = 4 (u16 LE)
    mov dil, 4; call dbg_pb; mov dil, 0; call dbg_pb
    # Reserve header_length (4B at offset 6)
    mov dil, 0; call dbg_pb; call dbg_pb; call dbg_pb; call dbg_pb
    # Header body starts at offset 10:
    mov dil, 1; call dbg_pb                # minimum_instruction_length
    mov dil, 1; call dbg_pb                # maximum_operations_per_instruction
    mov dil, 1; call dbg_pb                # default_is_stmt
    mov dil, 0xfb; call dbg_pb             # line_base = -5
    mov dil, 14; call dbg_pb               # line_range = 14
    mov dil, 13; call dbg_pb               # opcode_base = 13
    # standard_opcode_lengths (12 bytes for opcodes 1..12)
    mov dil, 0; call dbg_pb
    mov dil, 1; call dbg_pb
    mov dil, 1; call dbg_pb
    mov dil, 1; call dbg_pb
    mov dil, 1; call dbg_pb
    mov dil, 0; call dbg_pb
    mov dil, 0; call dbg_pb
    mov dil, 0; call dbg_pb
    mov dil, 1; call dbg_pb
    mov dil, 0; call dbg_pb
    mov dil, 0; call dbg_pb
    mov dil, 1; call dbg_pb
    # include_directories: empty list (single NUL)
    mov dil, 0; call dbg_pb
    # file_names: "source.ax\0", dir=0, mtime=0, size=0, terminator=\0
    lea  rbx, [dbg_src_default]
.bdl_fn:
    mov  al, byte ptr [rbx]
    mov  dil, al
    push rax
    call dbg_pb
    pop  rax
    inc  rbx
    test al, al
    jnz  .bdl_fn
    mov dil, 0; call dbg_pb                # dir_idx
    mov dil, 0; call dbg_pb                # mtime
    mov dil, 0; call dbg_pb                # size
    mov dil, 0; call dbg_pb                # end of file_names

    # Patch header_length = cur_len - 10 at offset 6
    mov  rax, qword ptr [DBG_DL_LEN]
    sub  rax, 10
    mov  dword ptr [DBG_DL_BUF + 6], eax

    # Line number program:
    # 1. DW_LNE_set_address (0x00, 0x09, 0x02, u64 e_entry)
    mov dil, 0x00; call dbg_pb
    mov dil, 0x09; call dbg_pb
    mov dil, 0x02; call dbg_pb
    mov  rcx, 8
    mov  rax, r12
.bdl_sa:
    push rax; push rcx
    mov  dil, al; call dbg_pb
    pop  rcx; pop rax
    shr  rax, 8
    dec  rcx
    jnz  .bdl_sa

    # Track cur_addr = 0x78 (file off corresponding to e_entry), cur_line = 1
    mov  r13, 0x78                         # cur_off
    mov  r14, 1                            # cur_line
    mov  r15, qword ptr [V5_LINE_COUNT]
    test r15, r15
    jnz  .bdl_map_init
    # Legacy fallback: emit single row at e_entry line 1
    mov dil, 0x01; call dbg_pb             # DW_LNS_copy
    jmp  .bdl_end_seq

.bdl_map_init:
    xor  rbx, rbx
.bdl_ml:
    cmp  rbx, r15
    jge  .bdl_end_seq
    mov  rax, rbx
    shl  rax, 4
    mov  r8, qword ptr [V5_LINE_MAP + rax + 0]   # code_off
    mov  r9, qword ptr [V5_LINE_MAP + rax + 8]   # line_no
    # Emit DW_LNS_advance_pc (0x02) if code_off > cur_off
    cmp  r8, r13
    jle  .bdl_line
    push r8; push r9
    mov  dil, 0x02; call dbg_pb
    mov  rdi, r8
    sub  rdi, r13
    call dbg_uleb
    pop  r9; pop r8
    mov  r13, r8
.bdl_line:
    cmp  r9, r14
    je   .bdl_copy
    push r8; push r9
    mov  dil, 0x03; call dbg_pb            # DW_LNS_advance_line
    mov  rdi, r9
    sub  rdi, r14
    call dbg_sleb
    pop  r9; pop r8
    mov  r14, r9
.bdl_copy:
    mov  dil, 0x01; call dbg_pb            # DW_LNS_copy
    inc  rbx
    jmp  .bdl_ml

.bdl_end_seq:
    # DW_LNE_end_sequence (0x00, 0x01, 0x01)
    mov dil, 0x00; call dbg_pb
    mov dil, 0x01; call dbg_pb
    mov dil, 0x01; call dbg_pb

    # Patch unit_length = total_len - 4 at offset 0
    mov  rax, qword ptr [DBG_DL_LEN]
    sub  rax, 4
    mov  dword ptr [DBG_DL_BUF + 0], eax

    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# append_debug_sections(rdi = elf_path) -> rax = new_file_size or -1
.global append_debug_sections
append_debug_sections:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdi

    mov  rdi, r12
    lea  rsi, [DBG_BUF]
    mov  rdx, 120000
    call read_file_all
    test rax, rax
    js   .ad_err
    cmp  rax, 120
    jl   .ad_err
    mov  r13, rax                          # orig_size
    mov  r14, qword ptr [DBG_BUF + 24]     # e_entry

    # Build real per-instruction DWARF v4 .debug_line
    mov  rdi, r14
    call build_dwarf_line

    # Align write cursor to 8 bytes
    mov  rbx, r13
    add  rbx, 7
    and  rbx, -8

    # 1. Append .debug_line
    mov  r15, rbx                          # dl_off
    mov  r8, qword ptr [DBG_DL_LEN]        # dl_sz
    xor  rcx, rcx
.ad_dl:
    cmp  rcx, r8
    jge  .ad_dl_d
    mov  al, byte ptr [DBG_DL_BUF + rcx]
    mov  byte ptr [DBG_BUF + rbx], al
    inc  rbx
    inc  rcx
    jmp  .ad_dl
.ad_dl_d:
    push r8                                # save dl_sz
    add  rbx, 7
    and  rbx, -8

    # 2. Append .symtab (2 × 24B = 48B: NULL + _start)
    mov  r8, rbx                           # sym_off
    xor  rcx, rcx
.ad_s0:
    cmp  rcx, 48
    jge  .ad_s0_d
    mov  byte ptr [DBG_BUF + rbx + rcx], 0
    inc  rcx
    jmp  .ad_s0
.ad_s0_d:
    mov  dword ptr [DBG_BUF + r8 + 24 + 0],  1
    mov  byte  ptr [DBG_BUF + r8 + 24 + 4],  0x12
    mov  byte  ptr [DBG_BUF + r8 + 24 + 5],  0
    mov  word  ptr [DBG_BUF + r8 + 24 + 6],  1
    mov  qword ptr [DBG_BUF + r8 + 24 + 8],  r14
    mov  qword ptr [DBG_BUF + r8 + 24 + 16], 16
    add  rbx, 48

    # 3. Append .strtab
    mov  r9, rbx                           # str_off
    xor  rcx, rcx
.ad_st:
    cmp  rcx, DBG_STR_SZ
    jge  .ad_st_d
    mov  al, byte ptr [dbg_strtab + rcx]
    mov  byte ptr [DBG_BUF + rbx], al
    inc  rbx
    inc  rcx
    jmp  .ad_st
.ad_st_d:

    # 4. Append .shstrtab
    mov  r10, rbx                          # shstr_off
    xor  rcx, rcx
.ad_shs:
    cmp  rcx, DBG_SHSTR_SZ
    jge  .ad_shs_d
    mov  al, byte ptr [dbg_shstrtab + rcx]
    mov  byte ptr [DBG_BUF + rbx], al
    inc  rbx
    inc  rcx
    jmp  .ad_shs
.ad_shs_d:
    add  rbx, 7
    and  rbx, -8

    # 5. Append Section Header Table (6 × 64B = 384B)
    mov  r11, rbx                          # shoff
    xor  rcx, rcx
.ad_z:
    cmp  rcx, 384
    jge  .ad_zd
    mov  qword ptr [DBG_BUF + rbx + rcx], 0
    add  rcx, 8
    jmp  .ad_z
.ad_zd:
    pop  rcx                               # dl_sz
    lea  rdi, [DBG_BUF + r11 + 64]         # .text
    mov  dword ptr [rdi + 0],  1
    mov  dword ptr [rdi + 4],  1
    mov  qword ptr [rdi + 8],  6
    mov  qword ptr [rdi + 16], 0x400078
    mov  qword ptr [rdi + 24], 0x78
    mov  rax, r13; sub rax, 0x78
    mov  qword ptr [rdi + 32], rax
    mov  qword ptr [rdi + 48], 16

    lea  rdi, [DBG_BUF + r11 + 128]        # .symtab
    mov  dword ptr [rdi + 0],  7
    mov  dword ptr [rdi + 4],  2
    mov  qword ptr [rdi + 24], r8
    mov  qword ptr [rdi + 32], 48
    mov  dword ptr [rdi + 40], 3
    mov  dword ptr [rdi + 44], 1
    mov  qword ptr [rdi + 48], 8
    mov  qword ptr [rdi + 56], 24

    lea  rdi, [DBG_BUF + r11 + 192]        # .strtab
    mov  dword ptr [rdi + 0],  15
    mov  dword ptr [rdi + 4],  3
    mov  qword ptr [rdi + 24], r9
    mov  qword ptr [rdi + 32], DBG_STR_SZ
    mov  qword ptr [rdi + 48], 1

    lea  rdi, [DBG_BUF + r11 + 256]        # .shstrtab
    mov  dword ptr [rdi + 0],  23
    mov  dword ptr [rdi + 4],  3
    mov  qword ptr [rdi + 24], r10
    mov  qword ptr [rdi + 32], DBG_SHSTR_SZ
    mov  qword ptr [rdi + 48], 1

    lea  rdi, [DBG_BUF + r11 + 320]        # .debug_line
    mov  dword ptr [rdi + 0],  33
    mov  dword ptr [rdi + 4],  1
    mov  qword ptr [rdi + 24], r15
    mov  qword ptr [rdi + 32], rcx
    mov  qword ptr [rdi + 48], 1

    add  rbx, 384

    mov  qword ptr [DBG_BUF + 40], r11
    mov  word  ptr [DBG_BUF + 58], 64
    mov  word  ptr [DBG_BUF + 60], 6
    mov  word  ptr [DBG_BUF + 62], 4

    mov  rdi, r12
    lea  rsi, [DBG_BUF]
    mov  rdx, rbx
    mov  rcx, 493
    call write_file_all
    test rax, rax
    js   .ad_err
    mov  rax, rbx
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret
.ad_err:
    mov  rax, -1
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret
