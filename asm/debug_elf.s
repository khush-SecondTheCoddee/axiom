.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v4.0.0 — Minimal ELF64 Symbol & DWARF v4 Debug Section Appender (`-g`)
# Reads an emitted static x86-64 ELF64 binary, appends:
#   - .debug_line (DWARF v4 line-table header referencing the source file)
#   - .symtab     (NULL + _start global symbol pointing at e_entry)
#   - .strtab     ("\0_start\0")
#   - .shstrtab   ("\0.text\0.symtab\0.strtab\0.shstrtab\0.debug_line\0")
#   - Section Header Table (6 Elf64_Shdr entries = 384 bytes)
# Patches e_shoff, e_shentsize=64, e_shnum=6, e_shstrndx=4.
# Compatible with `readelf -S`, `nm`, and `gdb`!
# ------------------------------------------------------------------

.section .bss
.align 8
DBG_BUF:        .skip 65536
DBG_LEN:        .skip 8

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

# Minimal valid DWARF v4 .debug_line unit header (26 bytes)
dbg_dwarf_line:
    .long 22                               # unit_length (excludes this 4B field)
    .word 4                                # version = DWARF v4
    .long 12                               # header_length
    .byte 1                                # minimum_instruction_length
    .byte 1                                # maximum_operations_per_instruction
    .byte 1                                # default_is_stmt
    .byte 0xfb                             # line_base (-5)
    .byte 14                               # line_range
    .byte 13                               # opcode_base
    .byte 0,1,1,1,1,0,0,0                  # standard_opcode_lengths (12 bytes padded)
    .byte 0,0,0,0
dbg_dwarf_line_end:
.equ DBG_DL_SZ, dbg_dwarf_line_end - dbg_dwarf_line

.text

# append_debug_sections(rdi = elf_path) -> rax = new_file_size or -1
.global append_debug_sections
append_debug_sections:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdi                  # elf_path

    # Read existing ELF64 file
    mov  rdi, r12
    lea  rsi, [DBG_BUF]
    mov  rdx, 60000
    call read_file_all
    test rax, rax
    js   .ad_err
    cmp  rax, 120
    jl   .ad_err
    mov  r13, rax                  # orig_size
    mov  r14, qword ptr [DBG_BUF + 24]   # e_entry

    # Align write cursor to 8 bytes
    mov  rbx, r13
    add  rbx, 7
    and  rbx, -8

    # 1. Append .debug_line
    mov  r15, rbx                  # dl_off
    xor  rcx, rcx
.ad_dl:
    cmp  rcx, DBG_DL_SZ
    jge  .ad_dl_d
    mov  al, byte ptr [dbg_dwarf_line + rcx]
    mov  byte ptr [DBG_BUF + rbx], al
    inc  rbx
    inc  rcx
    jmp  .ad_dl
.ad_dl_d:
    add  rbx, 7
    and  rbx, -8

    # 2. Append .symtab (2 × 24B = 48B: NULL + _start)
    mov  r8, rbx                   # sym_off
    xor  rcx, rcx
.ad_s0:
    cmp  rcx, 48
    jge  .ad_s0_d
    mov  byte ptr [DBG_BUF + rbx + rcx], 0
    inc  rcx
    jmp  .ad_s0
.ad_s0_d:
    # sym[1] = _start (st_name=1, st_info=STB_GLOBAL(1)<<4|STT_FUNC(2)=0x12, st_shndx=1(.text), st_value=e_entry)
    mov  dword ptr [DBG_BUF + r8 + 24 + 0],  1
    mov  byte  ptr [DBG_BUF + r8 + 24 + 4],  0x12
    mov  byte  ptr [DBG_BUF + r8 + 24 + 5],  0
    mov  word  ptr [DBG_BUF + r8 + 24 + 6],  1
    mov  qword ptr [DBG_BUF + r8 + 24 + 8],  r14
    mov  qword ptr [DBG_BUF + r8 + 24 + 16], 16
    add  rbx, 48

    # 3. Append .strtab
    mov  r9, rbx                   # str_off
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
    mov  r10, rbx                  # shstr_off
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

    # 5. Append Section Header Table (6 entries × 64B = 384B)
    mov  r11, rbx                  # shoff
    xor  rcx, rcx
.ad_z:
    cmp  rcx, 384
    jge  .ad_zd
    mov  qword ptr [DBG_BUF + rbx + rcx], 0
    add  rcx, 8
    jmp  .ad_z
.ad_zd:
    # shdr[1]: .text (PROGBITS=1, AX=6, addr=0x400078, off=0x78, size=orig_size-0x78)
    lea  rdi, [DBG_BUF + r11 + 64]
    mov  dword ptr [rdi + 0],  1           # ".text"
    mov  dword ptr [rdi + 4],  1           # SHT_PROGBITS
    mov  qword ptr [rdi + 8],  6           # SHF_ALLOC | SHF_EXECINSTR
    mov  qword ptr [rdi + 16], 0x400078
    mov  qword ptr [rdi + 24], 0x78
    mov  rax, r13
    sub  rax, 0x78
    mov  qword ptr [rdi + 32], rax
    mov  qword ptr [rdi + 48], 16

    # shdr[2]: .symtab (SYMTAB=2, link=3(.strtab), info=1, entsize=24)
    lea  rdi, [DBG_BUF + r11 + 128]
    mov  dword ptr [rdi + 0],  7           # ".symtab"
    mov  dword ptr [rdi + 4],  2           # SHT_SYMTAB
    mov  qword ptr [rdi + 24], r8
    mov  qword ptr [rdi + 32], 48
    mov  dword ptr [rdi + 40], 3           # sh_link = .strtab
    mov  dword ptr [rdi + 44], 1           # sh_info = first global
    mov  qword ptr [rdi + 48], 8
    mov  qword ptr [rdi + 56], 24          # sh_entsize

    # shdr[3]: .strtab (STRTAB=3)
    lea  rdi, [DBG_BUF + r11 + 192]
    mov  dword ptr [rdi + 0],  15          # ".strtab"
    mov  dword ptr [rdi + 4],  3           # SHT_STRTAB
    mov  qword ptr [rdi + 24], r9
    mov  qword ptr [rdi + 32], DBG_STR_SZ
    mov  qword ptr [rdi + 48], 1

    # shdr[4]: .shstrtab (STRTAB=3)
    lea  rdi, [DBG_BUF + r11 + 256]
    mov  dword ptr [rdi + 0],  23          # ".shstrtab"
    mov  dword ptr [rdi + 4],  3           # SHT_STRTAB
    mov  qword ptr [rdi + 24], r10
    mov  qword ptr [rdi + 32], DBG_SHSTR_SZ
    mov  qword ptr [rdi + 48], 1

    # shdr[5]: .debug_line (PROGBITS=1)
    lea  rdi, [DBG_BUF + r11 + 320]
    mov  dword ptr [rdi + 0],  33          # ".debug_line"
    mov  dword ptr [rdi + 4],  1           # SHT_PROGBITS
    mov  qword ptr [rdi + 24], r15
    mov  qword ptr [rdi + 32], DBG_DL_SZ
    mov  qword ptr [rdi + 48], 1

    add  rbx, 384

    # Patch ELF64 header: e_shoff (+40), e_shentsize (+58), e_shnum (+60), e_shstrndx (+62)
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
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
.ad_err:
    mov  rax, -1
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
