// ------------------------------------------------------------------
// Axiom v7.0.0 — Native AArch64 Host-Side Compiler Binary
// Pure ARM64 (AArch64) Linux Assembly — Zero Rust, Zero C, Zero libc!
// Assembles & links natively on ARM64 Linux (no QEMU):
//   as -o axiom_arm64.o asm_arm64/axiom_arm64.s
//   ld -nostdlib -static -z noexecstack -o axiom-arm64 axiom_arm64.o
//
// Commands:
//   ./axiom-arm64 --version | -v
//   ./axiom-arm64 check <file.ax>
//   ./axiom-arm64 build <file.ax> -o <out> [--codeinfo <path>]
// ------------------------------------------------------------------

.equ SYS_OPENAT, 56
.equ SYS_CLOSE,  57
.equ SYS_READ,   63
.equ SYS_WRITE,  64
.equ SYS_EXIT,   93
.equ AT_FDCWD,   -100
.equ O_RDONLY,   0
.equ O_WR_CT,    0x241          // O_WRONLY(1) | O_CREAT(0x40) | O_TRUNC(0x200)
.equ MODE_0755,  493
.equ MODE_0644,  420
.equ ELF_BASE,   0x400000
.equ ELF_HDR_SZ, 120

.section .bss
.align 4
src_buf:        .skip 65536
src_len:        .skip 8
elf_buf:        .skip 16384
msg_buf:        .skip 4096
msg_len:        .skip 8
exit_val:       .skip 8
err_cnt:        .skip 8

.section .rodata
s_ver:          .asciz "axiom-arm64 7.0.0 (native AArch64 Linux host compiler, pure ARM64 asm, zero libc)\n"
s_usage:        .asciz "Usage: axiom-arm64 [--version | check <file.ax> | build <file.ax> -o <out> [--codeinfo <md>]]\n"
s_safe:         .asciz "SAFE TO RUN: 0 blocking security errors (native AArch64 checker).\n"
s_blocked:      .asciz "BUILD BLOCKED: security rule violation detected (native AArch64 gate).\n"
s_err_eval:     .asciz "  [ERROR] AX001: dynamic code evaluation (eval) is forbidden\n"
s_err_777:      .asciz "  [ERROR] AX081: world-writable file permission (0o777) is forbidden\n"
s_err_sh:       .asciz "  [ERROR] AX052: shell command injection sink (sh -c) detected\n"
s_err_aws:      .asciz "  [ERROR] AX061: hardcoded AWS credential prefix (AKIA) detected\n"
s_err_jwt:      .asciz "  [ERROR] AX061: hardcoded JWT token prefix (eyJ) detected\n"
s_built:        .asciz "Built native standalone AArch64 ELF64 binary (zero libc, strict W^X).\n"
s_open_err:     .asciz "Error: could not open file.\n"
s_def_msg:      .asciz "Hello natively from Axiom ARM64 host compiler!\n"
s_ci_body:      .asciz "# CODEINFO.md — Generated Natively on AArch64\n\n- Compiler: `axiom-arm64 7.0.0` (pure ARM64 assembly, zero libc)\n- Target: Linux AArch64 (`EM_AARCH64`, static ELF64, `PF_R|PF_X` strict W^X)\n- Security Gate: **PASS** (0 blocking errors)\n- Syscalls Allowed: `write(64)` (stdout), `exit(93)`\n"

k_ver1:         .asciz "--version"
k_ver2:         .asciz "-v"
k_check:        .asciz "check"
k_build:        .asciz "build"
k_dash_o:       .asciz "-o"
k_dash_ci:      .asciz "--codeinfo"

p_eval:         .asciz "eval("
p_777:          .asciz "0o777"
p_sh:           .asciz "sh -c"
p_aws:          .asciz "AKIA"
p_jwt:          .asciz "eyJ"
p_print:        .asciz "print(\""
p_println:      .asciz "println(\""
p_return:       .asciz "return "

.text
.global _start
.align 2

// ------------------------------------------------------------------
// Utility: strlen(x0=cstr) -> x0=len
// ------------------------------------------------------------------
ax_strlen:
    mov  x1, x0
.sl_l:
    ldrb w2, [x1]
    cbz  w2, .sl_d
    add  x1, x1, #1
    b    .sl_l
.sl_d:
    sub  x0, x1, x0
    ret

// ------------------------------------------------------------------
// Utility: print_cstr(x0=cstr)
// ------------------------------------------------------------------
ax_puts:
    stp  x29, x30, [sp, #-32]!
    mov  x29, sp
    str  x0, [sp, #16]
    bl   ax_strlen
    mov  x2, x0
    ldr  x1, [sp, #16]
    mov  x0, #1
    mov  x8, #SYS_WRITE
    svc  #0
    ldp  x29, x30, [sp], #32
    ret

// ------------------------------------------------------------------
// Utility: streq(x0=a, x1=b) -> x0=1 if equal else 0
// ------------------------------------------------------------------
ax_streq:
    ldrb w2, [x0], #1
    ldrb w3, [x1], #1
    cmp  w2, w3
    b.ne .se_no
    cbnz w2, ax_streq
    mov  x0, #1
    ret
.se_no:
    mov  x0, #0
    ret

// ------------------------------------------------------------------
// Utility: read_file(x0=path) -> x0=bytes_read (or -1)
// ------------------------------------------------------------------
ax_read_file:
    stp  x29, x30, [sp, #-32]!
    mov  x29, sp
    mov  x1, x0
    mov  x0, #AT_FDCWD
    mov  x2, #O_RDONLY
    mov  x3, #0
    mov  x8, #SYS_OPENAT
    svc  #0
    cmp  x0, #0
    b.lt .rf_err
    str  x0, [sp, #16]          // fd
    adrp x1, src_buf
    add  x1, x1, :lo12:src_buf
    mov  x2, #65535
    mov  x8, #SYS_READ
    svc  #0
    str  x0, [sp, #24]          // nread
    cmp  x0, #0
    b.lt .rf_cl
    adrp x1, src_buf
    add  x1, x1, :lo12:src_buf
    add  x1, x1, x0
    strb wzr, [x1]
    adrp x1, src_len
    add  x1, x1, :lo12:src_len
    str  x0, [x1]
.rf_cl:
    ldr  x0, [sp, #16]
    mov  x8, #SYS_CLOSE
    svc  #0
    ldr  x0, [sp, #24]
    ldp  x29, x30, [sp], #32
    ret
.rf_err:
    mov  x0, #-1
    ldp  x29, x30, [sp], #32
    ret

// ------------------------------------------------------------------
// Utility: write_file(x0=path, x1=buf, x2=len, x3=mode) -> x0=0 or -1
// ------------------------------------------------------------------
ax_write_file:
    stp  x29, x30, [sp, #-48]!
    mov  x29, sp
    str  x1, [sp, #16]
    str  x2, [sp, #24]
    mov  x1, x0
    mov  x0, #AT_FDCWD
    mov  x2, #O_WR_CT
    mov  x8, #SYS_OPENAT
    svc  #0
    cmp  x0, #0
    b.lt .wf_err
    str  x0, [sp, #32]          // fd
    ldr  x1, [sp, #16]
    ldr  x2, [sp, #24]
    mov  x8, #SYS_WRITE
    svc  #0
    ldr  x0, [sp, #32]
    mov  x8, #SYS_CLOSE
    svc  #0
    mov  x0, #0
    ldp  x29, x30, [sp], #48
    ret
.wf_err:
    mov  x0, #-1
    ldp  x29, x30, [sp], #48
    ret

// ------------------------------------------------------------------
// Security scanner: contains_code(x0=pattern) -> x0=1 if found outside // comments
// ------------------------------------------------------------------
ax_contains_code:
    stp  x29, x30, [sp, #-32]!
    mov  x29, sp
    mov  x9, x0                 // pattern
    adrp x10, src_buf
    add  x10, x10, :lo12:src_buf
    adrp x11, src_len
    add  x11, x11, :lo12:src_len
    ldr  x11, [x11]
    mov  x12, #0                // i = 0
    mov  x13, #0                // in_comment = 0
.cc_l:
    cmp  x12, x11
    b.ge .cc_no
    ldrb w14, [x10, x12]
    cmp  w14, #10               // '\n'
    b.ne .cc_c1
    mov  x13, #0
    add  x12, x12, #1
    b    .cc_l
.cc_c1:
    cbnz x13, .cc_nxt
    // Detect '//' comment
    cmp  w14, #47               // '/'
    b.ne .cc_match
    add  x15, x12, #1
    cmp  x15, x11
    b.ge .cc_match
    ldrb w16, [x10, x15]
    cmp  w16, #47
    b.ne .cc_match
    mov  x13, #1
    add  x12, x12, #2
    b    .cc_l
.cc_match:
    mov  x15, #0                // j = 0
.cc_ml:
    ldrb w16, [x9, x15]
    cbz  w16, .cc_yes
    add  x17, x12, x15
    cmp  x17, x11
    b.ge .cc_nxt
    ldrb w14, [x10, x17]
    cmp  w14, w16
    b.ne .cc_nxt
    add  x15, x15, #1
    b    .cc_ml
.cc_nxt:
    add  x12, x12, #1
    b    .cc_l
.cc_yes:
    mov  x0, #1
    ldp  x29, x30, [sp], #32
    ret
.cc_no:
    mov  x0, #0
    ldp  x29, x30, [sp], #32
    ret

// ------------------------------------------------------------------
// run_checks() -> x0 = error count
// ------------------------------------------------------------------
ax_run_checks:
    stp  x29, x30, [sp, #-32]!
    mov  x29, sp
    str  x19, [sp, #16]
    mov  x19, #0

    adrp x0, p_eval
    add  x0, x0, :lo12:p_eval
    bl   ax_contains_code
    cbz  x0, .rc_777
    add  x19, x19, #1
    adrp x0, s_err_eval
    add  x0, x0, :lo12:s_err_eval
    bl   ax_puts

.rc_777:
    adrp x0, p_777
    add  x0, x0, :lo12:p_777
    bl   ax_contains_code
    cbz  x0, .rc_sh
    add  x19, x19, #1
    adrp x0, s_err_777
    add  x0, x0, :lo12:s_err_777
    bl   ax_puts

.rc_sh:
    adrp x0, p_sh
    add  x0, x0, :lo12:p_sh
    bl   ax_contains_code
    cbz  x0, .rc_aws
    add  x19, x19, #1
    adrp x0, s_err_sh
    add  x0, x0, :lo12:s_err_sh
    bl   ax_puts

.rc_aws:
    adrp x0, p_aws
    add  x0, x0, :lo12:p_aws
    bl   ax_contains_code
    cbz  x0, .rc_jwt
    add  x19, x19, #1
    adrp x0, s_err_aws
    add  x0, x0, :lo12:s_err_aws
    bl   ax_puts

.rc_jwt:
    adrp x0, p_jwt
    add  x0, x0, :lo12:p_jwt
    bl   ax_contains_code
    cbz  x0, .rc_done
    add  x19, x19, #1
    adrp x0, s_err_jwt
    add  x0, x0, :lo12:s_err_jwt
    bl   ax_puts

.rc_done:
    mov  x0, x19
    ldr  x19, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// ------------------------------------------------------------------
// Extract print("...") / println("...") string and return <num> from src_buf
// ------------------------------------------------------------------
ax_extract_program:
    stp  x29, x30, [sp, #-32]!
    mov  x29, sp
    adrp x10, src_buf
    add  x10, x10, :lo12:src_buf
    adrp x11, src_len
    add  x11, x11, :lo12:src_len
    ldr  x11, [x11]
    adrp x12, msg_buf
    add  x12, x12, :lo12:msg_buf
    mov  x13, #0                // out_len = 0

    // Scan for print(" or println("
    mov  x14, #0                // i = 0
.ep_l:
    cmp  x14, x11
    b.ge .ep_def
    // Try println("
    adrp x15, p_println
    add  x15, x15, :lo12:p_println
    mov  x16, #0
.ep_m1:
    ldrb w17, [x15, x16]
    cbz  w17, .ep_str
    add  x0, x14, x16
    cmp  x0, x11
    b.ge .ep_try2
    ldrb w1, [x10, x0]
    cmp  w1, w17
    b.ne .ep_try2
    add  x16, x16, #1
    b    .ep_m1
.ep_try2:
    adrp x15, p_print
    add  x15, x15, :lo12:p_print
    mov  x16, #0
.ep_m2:
    ldrb w17, [x15, x16]
    cbz  w17, .ep_str
    add  x0, x14, x16
    cmp  x0, x11
    b.ge .ep_nxt
    ldrb w1, [x10, x0]
    cmp  w1, w17
    b.ne .ep_nxt
    add  x16, x16, #1
    b    .ep_m2
.ep_nxt:
    add  x14, x14, #1
    b    .ep_l

.ep_str:
    add  x14, x14, x16          // index right after opening '"'
.ep_cp:
    cmp  x14, x11
    b.ge .ep_nl
    cmp  x13, #4000
    b.ge .ep_nl
    ldrb w0, [x10, x14]
    cmp  w0, #34                // closing '"'
    b.eq .ep_nl
    cmp  w0, #92                // backslash escape
    b.ne .ep_raw
    add  x14, x14, #1
    cmp  x14, x11
    b.ge .ep_nl
    ldrb w0, [x10, x14]
    cmp  w0, #110               // 'n'
    b.ne .ep_raw
    mov  w0, #10
.ep_raw:
    strb w0, [x12, x13]
    add  x13, x13, #1
    add  x14, x14, #1
    b    .ep_cp
.ep_nl:
    cbz  x13, .ep_def
    sub  x0, x13, #1
    ldrb w0, [x12, x0]
    cmp  w0, #10
    b.eq .ep_sv
    mov  w0, #10
    strb w0, [x12, x13]
    add  x13, x13, #1
    b    .ep_sv

.ep_def:
    adrp x15, s_def_msg
    add  x15, x15, :lo12:s_def_msg
.ep_dc:
    ldrb w0, [x15, x13]
    cbz  w0, .ep_sv
    strb w0, [x12, x13]
    add  x13, x13, #1
    b    .ep_dc

.ep_sv:
    adrp x0, msg_len
    add  x0, x0, :lo12:msg_len
    str  x13, [x0]

    // Parse optional `return <digits>` -> exit_val (default 0)
    mov  x9, #0
    mov  x14, #0
.er_l:
    cmp  x14, x11
    b.ge .er_done
    adrp x15, p_return
    add  x15, x15, :lo12:p_return
    mov  x16, #0
.er_m:
    ldrb w17, [x15, x16]
    cbz  w17, .er_num
    add  x0, x14, x16
    cmp  x0, x11
    b.ge .er_nxt
    ldrb w1, [x10, x0]
    cmp  w1, w17
    b.ne .er_nxt
    add  x16, x16, #1
    b    .er_m
.er_nxt:
    add  x14, x14, #1
    b    .er_l
.er_num:
    add  x14, x14, x16
    mov  x9, #0
.er_d:
    cmp  x14, x11
    b.ge .er_done
    ldrb w0, [x10, x14]
    sub  w1, w0, #48
    cmp  w1, #9
    b.hi .er_done
    mov  x2, #10
    mul  x9, x9, x2
    and  x1, x1, #0xff
    add  x9, x9, x1
    add  x14, x14, #1
    b    .er_d
.er_done:
    adrp x0, exit_val
    add  x0, x0, :lo12:exit_val
    str  x9, [x0]
    ldp  x29, x30, [sp], #32
    ret

// ------------------------------------------------------------------
// Emit standalone static Linux AArch64 ELF64 binary into elf_buf -> x0=size
// ------------------------------------------------------------------
ax_emit_arm64_elf:
    stp  x29, x30, [sp, #-16]!
    mov  x29, sp
    adrp x9, elf_buf
    add  x9, x9, :lo12:elf_buf
    // Zero 120-byte header
    mov  x0, #0
.ze_l:
    cmp  x0, #ELF_HDR_SZ
    b.ge .ze_d
    strb wzr, [x9, x0]
    add  x0, x0, #1
    b    .ze_l
.ze_d:
    // Load msg_len and exit_val
    adrp x10, msg_len
    add  x10, x10, :lo12:msg_len
    ldr  x10, [x10]             // mlen
    adrp x11, exit_val
    add  x11, x11, :lo12:exit_val
    ldr  x11, [x11]             // rc
    and  x11, x11, #0xff

    // Emit 8 AArch64 instructions at offset 120 (32 bytes)
    add  x12, x9, #ELF_HDR_SZ
    ldr  w0, =0xd2800020        // movz x0, #1 (stdout)
    str  w0, [x12, #0]
    ldr  w0, =0x100000e1        // adr  x1, .+28 (points to msg at +32)
    str  w0, [x12, #4]
    ldr  w0, =0xd2800002        // movz x2, #mlen
    lsl  w1, w10, #5
    orr  w0, w0, w1
    str  w0, [x12, #8]
    ldr  w0, =0xd2800808        // movz x8, #64 (sys_write)
    str  w0, [x12, #12]
    ldr  w0, =0xd4000001        // svc  #0
    str  w0, [x12, #16]
    ldr  w0, =0xd2800000        // movz x0, #rc
    lsl  w1, w11, #5
    orr  w0, w0, w1
    str  w0, [x12, #20]
    ldr  w0, =0xd2800ba8        // movz x8, #93 (sys_exit)
    str  w0, [x12, #24]
    ldr  w0, =0xd4000001        // svc  #0
    str  w0, [x12, #28]

    // Copy message bytes at offset 152
    add  x12, x12, #32
    adrp x13, msg_buf
    add  x13, x13, :lo12:msg_buf
    mov  x0, #0
.cm_l:
    cmp  x0, x10
    b.ge .cm_d
    ldrb w1, [x13, x0]
    strb w1, [x12, x0]
    add  x0, x0, #1
    b    .cm_l
.cm_d:
    // total_size = 120 + 32 + mlen
    add  x14, x10, #152

    // ELF64 Header (EM_AARCH64 = 183)
    ldr  w0, =0x464c457f
    str  w0, [x9, #0]
    mov  w0, #2
    strb w0, [x9, #4]           // ELFCLASS64
    mov  w0, #1
    strb w0, [x9, #5]           // ELFDATA2LSB
    strb w0, [x9, #6]           // EV_CURRENT
    mov  w0, #2
    strh w0, [x9, #16]          // ET_EXEC
    mov  w0, #183
    strh w0, [x9, #18]          // EM_AARCH64
    mov  w0, #1
    str  w0, [x9, #20]          // EV_CURRENT
    ldr  x0, =0x400078          // e_entry = 0x400000 + 120
    str  x0, [x9, #24]
    mov  x0, #64
    str  x0, [x9, #32]          // e_phoff
    mov  w0, #64
    strh w0, [x9, #52]          // e_ehsize
    mov  w0, #56
    strh w0, [x9, #54]          // e_phentsize
    mov  w0, #1
    strh w0, [x9, #56]          // e_phnum

    // PT_LOAD (strict W^X: PF_R | PF_X = 5)
    mov  w0, #1
    str  w0, [x9, #64]          // p_type = PT_LOAD
    mov  w0, #5
    str  w0, [x9, #68]          // p_flags = PF_R | PF_X
    str  xzr, [x9, #72]         // p_offset = 0
    ldr  x0, =ELF_BASE
    str  x0, [x9, #80]          // p_vaddr
    str  x0, [x9, #88]          // p_paddr
    str  x14, [x9, #96]         // p_filesz
    str  x14, [x9, #104]        // p_memsz
    mov  x0, #0x1000
    str  x0, [x9, #112]         // p_align

    mov  x0, x14
    ldp  x29, x30, [sp], #16
    ret

// ------------------------------------------------------------------
// Entry Point: _start
//   [sp] = argc, [sp+8] = argv[0], [sp+16] = argv[1], ...
// ------------------------------------------------------------------
_start:
    ldr  x19, [sp]              // argc
    add  x20, sp, #8            // argv
    cmp  x19, #2
    b.lt .show_usage

    ldr  x21, [x20, #8]         // argv[1]
    mov  x0, x21
    adrp x1, k_ver1
    add  x1, x1, :lo12:k_ver1
    bl   ax_streq
    cbnz x0, .do_ver

    mov  x0, x21
    adrp x1, k_ver2
    add  x1, x1, :lo12:k_ver2
    bl   ax_streq
    cbnz x0, .do_ver

    mov  x0, x21
    adrp x1, k_check
    add  x1, x1, :lo12:k_check
    bl   ax_streq
    cbnz x0, .do_check

    mov  x0, x21
    adrp x1, k_build
    add  x1, x1, :lo12:k_build
    bl   ax_streq
    cbnz x0, .do_build

.show_usage:
    adrp x0, s_usage
    add  x0, x0, :lo12:s_usage
    bl   ax_puts
    mov  x0, #1
    mov  x8, #SYS_EXIT
    svc  #0

.do_ver:
    adrp x0, s_ver
    add  x0, x0, :lo12:s_ver
    bl   ax_puts
    mov  x0, #0
    mov  x8, #SYS_EXIT
    svc  #0

.do_check:
    cmp  x19, #3
    b.lt .show_usage
    ldr  x0, [x20, #16]         // argv[2] = file
    bl   ax_read_file
    cmp  x0, #0
    b.lt .open_fail
    bl   ax_run_checks
    cbz  x0, .chk_ok
    adrp x0, s_blocked
    add  x0, x0, :lo12:s_blocked
    bl   ax_puts
    mov  x0, #1
    mov  x8, #SYS_EXIT
    svc  #0
.chk_ok:
    adrp x0, s_safe
    add  x0, x0, :lo12:s_safe
    bl   ax_puts
    mov  x0, #0
    mov  x8, #SYS_EXIT
    svc  #0

.do_build:
    cmp  x19, #3
    b.lt .show_usage
    ldr  x22, [x20, #16]        // input file
    mov  x23, #0                // out path
    mov  x24, #0                // codeinfo path
    mov  x25, #3                // arg idx
.arg_l:
    cmp  x25, x19
    b.ge .arg_d
    ldr  x26, [x20, x25, lsl #3]
    mov  x0, x26
    adrp x1, k_dash_o
    add  x1, x1, :lo12:k_dash_o
    bl   ax_streq
    cbz  x0, .arg_ci
    add  x25, x25, #1
    cmp  x25, x19
    b.ge .arg_d
    ldr  x23, [x20, x25, lsl #3]
    add  x25, x25, #1
    b    .arg_l
.arg_ci:
    mov  x0, x26
    adrp x1, k_dash_ci
    add  x1, x1, :lo12:k_dash_ci
    bl   ax_streq
    cbz  x0, .arg_n
    add  x25, x25, #1
    cmp  x25, x19
    b.ge .arg_d
    ldr  x24, [x20, x25, lsl #3]
.arg_n:
    add  x25, x25, #1
    b    .arg_l
.arg_d:
    cbz  x23, .show_usage
    mov  x0, x22
    bl   ax_read_file
    cmp  x0, #0
    b.lt .open_fail
    bl   ax_run_checks
    cbz  x0, .bld_go
    adrp x0, s_blocked
    add  x0, x0, :lo12:s_blocked
    bl   ax_puts
    mov  x0, #1
    mov  x8, #SYS_EXIT
    svc  #0
.bld_go:
    bl   ax_extract_program
    bl   ax_emit_arm64_elf
    mov  x2, x0                 // total size
    mov  x0, x23                // out path
    adrp x1, elf_buf
    add  x1, x1, :lo12:elf_buf
    mov  x3, #MODE_0755
    bl   ax_write_file
    cmp  x0, #0
    b.lt .open_fail
    cbz  x24, .bld_ok
    adrp x0, s_ci_body
    add  x0, x0, :lo12:s_ci_body
    bl   ax_strlen
    mov  x2, x0
    mov  x0, x24
    adrp x1, s_ci_body
    add  x1, x1, :lo12:s_ci_body
    mov  x3, #MODE_0644
    bl   ax_write_file
.bld_ok:
    adrp x0, s_built
    add  x0, x0, :lo12:s_built
    bl   ax_puts
    mov  x0, #0
    mov  x8, #SYS_EXIT
    svc  #0

.open_fail:
    adrp x0, s_open_err
    add  x0, x0, :lo12:s_open_err
    bl   ax_puts
    mov  x0, #1
    mov  x8, #SYS_EXIT
    svc  #0
