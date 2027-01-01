.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v4.0.0 — Structural Cross-Platform Emitters (Mach-O 64 & PE32+)
# Emits minimal standalone headers + raw x86-64 machine code stub:
#   - compile_ax_to_macho: macOS x86-64 Mach-O (MH_MAGIC_64=0xfeedfacf, LC_SEGMENT_64)
#   - compile_ax_to_pe:    Windows x86-64 PE32+ (MZ + PE\0\0 + AMD64 + .text)
# NOTE: Structurally verified via header/magic/section inspection on Linux.
#       Native macOS/Windows execution requires testing on those OSes.
# ------------------------------------------------------------------

.section .bss
.align 8
EX_BUF:         .skip 8192

.section .rodata
macho_segname:  .ascii "__TEXT\0\0\0\0\0\0\0\0\0\0"
macho_sectname: .ascii "__text\0\0\0\0\0\0\0\0\0\0"
pe_sectname:    .ascii ".text\0\0\0"

.text

# compile_ax_to_macho(rdi = src, rsi = len, rdx = out_path) -> rax = size (1024) or -1
.global compile_ax_to_macho
compile_ax_to_macho:
    push rbx
    push r12
    mov  r12, rdx                  # out_path
    # Zero 1024 bytes
    lea  rdi, [EX_BUF]
    xor  rcx, rcx
.mz_l:
    cmp  rcx, 1024
    jge  .mz_d
    mov  qword ptr [rdi + rcx], 0
    add  rcx, 8
    jmp  .mz_l
.mz_d:
    # mach_header_64 (32 bytes)
    mov  dword ptr [EX_BUF + 0],  0xfeedfacf   # MH_MAGIC_64
    mov  dword ptr [EX_BUF + 4],  0x01000007   # CPU_TYPE_X86_64
    mov  dword ptr [EX_BUF + 8],  3            # CPU_SUBTYPE_X86_64_ALL
    mov  dword ptr [EX_BUF + 12], 2            # MH_EXECUTE
    mov  dword ptr [EX_BUF + 16], 2            # ncmds = 2 (LC_SEGMENT_64 + LC_MAIN)
    mov  dword ptr [EX_BUF + 20], 176          # sizeofcmds (72 + 80 + 24)
    mov  dword ptr [EX_BUF + 24], 0x200085     # MH_NOUNDEFS | MH_DYLDLINK | MH_PIE

    # LC_SEGMENT_64 (72 bytes at offset 32)
    mov  dword ptr [EX_BUF + 32 + 0],  0x19    # LC_SEGMENT_64
    mov  dword ptr [EX_BUF + 32 + 4],  152     # cmdsize
    # segname "__TEXT"
    mov  rax, qword ptr [macho_segname + 0]; mov qword ptr [EX_BUF + 32 + 8], rax
    mov  rax, qword ptr [macho_segname + 8]; mov qword ptr [EX_BUF + 32 + 16], rax
    mov  rax, 0x100000000
    mov  qword ptr [EX_BUF + 32 + 24], rax           # vmaddr
    mov  qword ptr [EX_BUF + 32 + 32], 0x1000        # vmsize
    mov  qword ptr [EX_BUF + 32 + 40], 0             # fileoff
    mov  qword ptr [EX_BUF + 32 + 48], 1024          # filesize
    mov  dword ptr [EX_BUF + 32 + 56], 5             # maxprot (R|X)
    mov  dword ptr [EX_BUF + 32 + 60], 5             # initprot (R|X)
    mov  dword ptr [EX_BUF + 32 + 64], 1             # nsects

    # section_64 "__text" (80 bytes at offset 104)
    mov  rax, qword ptr [macho_sectname + 0]; mov qword ptr [EX_BUF + 104 + 0], rax
    mov  rax, qword ptr [macho_sectname + 8]; mov qword ptr [EX_BUF + 104 + 8], rax
    mov  rax, qword ptr [macho_segname + 0];  mov qword ptr [EX_BUF + 104 + 16], rax
    mov  rax, qword ptr [macho_segname + 8];  mov qword ptr [EX_BUF + 104 + 24], rax
    mov  rax, 0x100000200
    mov  qword ptr [EX_BUF + 104 + 32], rax          # addr
    mov  qword ptr [EX_BUF + 104 + 40], 16           # size
    mov  dword ptr [EX_BUF + 104 + 48], 512          # offset
    mov  dword ptr [EX_BUF + 104 + 64], 0x80000400   # S_ATTR_PURE_INSTRUCTIONS | SOME_INSTRUCTIONS

    # LC_MAIN (24 bytes at offset 184): entryoff = 512
    mov  dword ptr [EX_BUF + 184 + 0], 0x80000028    # LC_MAIN
    mov  dword ptr [EX_BUF + 184 + 4], 24            # cmdsize
    mov  qword ptr [EX_BUF + 184 + 8], 512           # entryoff
    mov  qword ptr [EX_BUF + 184 + 16], 0            # stacksize

    # Minimal macOS x86-64 exit(0) stub at offset 512:
    #   mov eax, 0x02000001 (SYS_exit); xor edi, edi; syscall
    mov  dword ptr [EX_BUF + 512 + 0], 0x000001b8
    mov  byte  ptr [EX_BUF + 512 + 4], 0x02
    mov  word  ptr [EX_BUF + 512 + 5], 0xff31
    mov  word  ptr [EX_BUF + 512 + 7], 0x050f

    mov  rdi, r12
    lea  rsi, [EX_BUF]
    mov  rdx, 1024
    mov  rcx, 493
    call write_file_all
    test rax, rax
    js   .mc_err
    mov  rax, 1024
    pop  r12
    pop  rbx
    ret
.mc_err:
    mov  rax, -1
    pop  r12
    pop  rbx
    ret

# compile_ax_to_pe(rdi = src, rsi = len, rdx = out_path) -> rax = size (1024) or -1
.global compile_ax_to_pe
compile_ax_to_pe:
    push rbx
    push r12
    mov  r12, rdx
    # Zero 1024 bytes
    lea  rdi, [EX_BUF]
    xor  rcx, rcx
.pz_l:
    cmp  rcx, 1024
    jge  .pz_d
    mov  qword ptr [rdi + rcx], 0
    add  rcx, 8
    jmp  .pz_l
.pz_d:
    # DOS Header ("MZ") + e_lfanew = 0x80
    mov  word  ptr [EX_BUF + 0],    0x5a4d     # "MZ"
    mov  dword ptr [EX_BUF + 0x3c], 0x80       # e_lfanew

    # PE Signature + COFF Header (at 0x80)
    mov  dword ptr [EX_BUF + 0x80],      0x00004550   # "PE\0\0"
    mov  word  ptr [EX_BUF + 0x84 + 0],  0x8664       # IMAGE_FILE_MACHINE_AMD64
    mov  word  ptr [EX_BUF + 0x84 + 2],  1            # NumberOfSections
    mov  word  ptr [EX_BUF + 0x84 + 16], 0xf0         # SizeOfOptionalHeader (240 for PE32+)
    mov  word  ptr [EX_BUF + 0x84 + 18], 0x0022       # EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE

    # PE32+ Optional Header (at 0x98, 240 bytes)
    mov  word  ptr [EX_BUF + 0x98 + 0],  0x020b       # PE32+ magic
    mov  dword ptr [EX_BUF + 0x98 + 16], 0x1000       # AddressOfEntryPoint
    mov  dword ptr [EX_BUF + 0x98 + 20], 0x1000       # BaseOfCode
    mov  rax, 0x140000000
    mov  qword ptr [EX_BUF + 0x98 + 24], rax          # ImageBase
    mov  dword ptr [EX_BUF + 0x98 + 32], 0x1000       # SectionAlignment
    mov  dword ptr [EX_BUF + 0x98 + 36], 0x200        # FileAlignment
    mov  word  ptr [EX_BUF + 0x98 + 48], 6            # MajorSubsystemVersion
    mov  dword ptr [EX_BUF + 0x98 + 56], 0x2000       # SizeOfImage
    mov  dword ptr [EX_BUF + 0x98 + 60], 0x200        # SizeOfHeaders
    mov  word  ptr [EX_BUF + 0x98 + 68], 3            # IMAGE_SUBSYSTEM_WINDOWS_CUI
    mov  word  ptr [EX_BUF + 0x98 + 70], 0x8160       # DllCharacteristics (NX|DYNAMIC_BASE|HIGH_ENTROPY|TSA)
    mov  qword ptr [EX_BUF + 0x98 + 72], 0x100000     # SizeOfStackReserve
    mov  qword ptr [EX_BUF + 0x98 + 80], 0x1000       # SizeOfStackCommit
    mov  qword ptr [EX_BUF + 0x98 + 88], 0x100000     # SizeOfHeapReserve
    mov  qword ptr [EX_BUF + 0x98 + 96], 0x1000       # SizeOfHeapCommit
    mov  dword ptr [EX_BUF + 0x98 + 108], 16          # NumberOfRvaAndSizes

    # Section Header ".text" (40 bytes at 0x188)
    mov  rax, qword ptr [pe_sectname]
    mov  qword ptr [EX_BUF + 0x188 + 0],  rax
    mov  dword ptr [EX_BUF + 0x188 + 8],  0x200       # VirtualSize
    mov  dword ptr [EX_BUF + 0x188 + 12], 0x1000      # VirtualAddress
    mov  dword ptr [EX_BUF + 0x188 + 16], 0x200       # SizeOfRawData
    mov  dword ptr [EX_BUF + 0x188 + 20], 0x200       # PointerToRawData
    mov  dword ptr [EX_BUF + 0x188 + 36], 0x60000020  # CODE | EXECUTE | READ

    # Minimal x86-64 return-0 entrypoint at offset 0x200: xor eax, eax; ret
    mov  word  ptr [EX_BUF + 0x200 + 0], 0xc031
    mov  byte  ptr [EX_BUF + 0x200 + 2], 0xc3

    mov  rdi, r12
    lea  rsi, [EX_BUF]
    mov  rdx, 1024
    mov  rcx, 493
    call write_file_all
    test rax, rax
    js   .pe_err
    mov  rax, 1024
    pop  r12
    pop  rbx
    ret
.pe_err:
    mov  rax, -1
    pop  r12
    pop  rbx
    ret
