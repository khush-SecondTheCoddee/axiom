.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v3.0.0 — Direct Zero-Dependency WebAssembly (WASI MVP) Emitter
# Emits a valid .wasm binary module (\0asm\x01\x00\x00\x00) straight from
# x86-64 assembly with zero external tools:
#   - Imports `wasi_snapshot_preview1.fd_write(i32, i32, i32, i32) -> i32`
#   - Exports linear `memory` (1 page) and `_start`
#   - Lowers `print("...")` and `print(escape_html("..."))` into WASI calls
# ------------------------------------------------------------------

.section .bss
.align 8
W_OUT:          .skip 65536
W_OUT_LEN:      .skip 8
W_DATA:         .skip 16384
W_DATA_LEN:     .skip 8
W_BODY:         .skip 16384
W_BODY_LEN:     .skip 8
W_TMP_STR:      .skip 4096

.section .rodata
w_magic:        .byte 0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00
# Type section (id=1): 2 types:
#   type 0: (i32, i32, i32, i32) -> (i32)   [fd_write]
#   type 1: () -> ()                         [_start]
w_sec_type:
    .byte 0x01, 0x0c, 0x02
    .byte 0x60, 0x04, 0x7f, 0x7f, 0x7f, 0x7f, 0x01, 0x7f
    .byte 0x60, 0x00, 0x00
# Import section (id=2): wasi_snapshot_preview1.fd_write : func type 0
w_sec_import:
    .byte 0x02, 0x24, 0x01
    .byte 0x16
    .ascii "wasi_snapshot_preview1"
    .byte 0x08
    .ascii "fd_write"
    .byte 0x00, 0x00
# Function section (id=3): 1 local func (_start = type 1)
w_sec_func:
    .byte 0x03, 0x02, 0x01, 0x01
# Memory section (id=5): 1 memory, min 1 page (64 KiB)
w_sec_mem:
    .byte 0x05, 0x03, 0x01, 0x00, 0x01
# Export section (id=7): "memory" (mem 0), "_start" (func 1)
w_sec_export:
    .byte 0x07, 0x13, 0x02
    .byte 0x06
    .ascii "memory"
    .byte 0x02, 0x00
    .byte 0x06
    .ascii "_start"
    .byte 0x00, 0x01

w_kw_print:     .asciz "print("
w_kw_cteq:      .asciz "const_time_eq(\""
w_kw_esc:       .asciz "escape_html(\""
w_kw_main:      .asciz "fn main"

.text

# w_emit_byte(rdi = dst, rsi = &len, dl = byte)
w_emit_byte:
    mov  rax, qword ptr [rsi]
    mov  byte ptr [rdi + rax], dl
    inc  rax
    mov  qword ptr [rsi], rax
    ret

# w_emit_bytes(rdi = dst, rsi = &len, rdx = src, rcx = n)
w_emit_bytes:
    mov  rax, qword ptr [rsi]
    xor  r8, r8
.web_l:
    cmp  r8, rcx
    jge  .web_d
    mov  r9b, byte ptr [rdx + r8]
    mov  byte ptr [rdi + rax], r9b
    inc  rax
    inc  r8
    jmp  .web_l
.web_d:
    mov  qword ptr [rsi], rax
    ret

# w_emit_uleb128(rdi = dst, rsi = &len, rdx = unsigned val)
w_emit_uleb128:
    mov  rax, qword ptr [rsi]
.wul_l:
    mov  rcx, rdx
    and  rcx, 0x7f
    shr  rdx, 7
    test rdx, rdx
    jz   .wul_last
    or   rcx, 0x80
    mov  byte ptr [rdi + rax], cl
    inc  rax
    jmp  .wul_l
.wul_last:
    mov  byte ptr [rdi + rax], cl
    inc  rax
    mov  qword ptr [rsi], rax
    ret

# w_add_data_str(rdi = ptr, rsi = len) -> rax = mem_offset (base 16, leaves iovec at 0..8, nwritten at 8..12)
w_add_data_str:
    mov  rax, qword ptr [W_DATA_LEN]
    push rax
    xor  rcx, rcx
.wds_l:
    cmp  rcx, rsi
    jge  .wds_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [W_DATA + rax], dl
    inc  rax
    inc  rcx
    jmp  .wds_l
.wds_d:
    mov  qword ptr [W_DATA_LEN], rax
    pop  rax
    add  rax, 16                   # data segment starts at linear memory offset 16
    ret

# w_emit_fd_write(rdi = mem_ptr, rsi = len)
w_emit_fd_write:
    push r12
    push r13
    mov  r12, rdi
    mov  r13, rsi
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; xor rdx, rdx; call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov rdx, r12; call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x36; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x02; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov rdx, 4;   call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov rdx, r13; call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x36; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x02; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x01; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x01; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x08; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x10; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x1a; call w_emit_byte
    pop  r13
    pop  r12
    ret

# w_emit_cteq(rdi = offA, rsi = offB, rdx = max_len, rcx = len_xor)
# Emits branchless WASM XOR/OR-accumulate + i32.eqz -> writes '0'/'1'+'\n' via fd_write
# Uses fixed linear-mem scratch at offset 12 (2 bytes) for output.
w_emit_cteq:
    push r12; push r13; push r14; push r15
    mov  r12, rdi; mov r13, rsi; mov r14, rdx; mov r15, rcx
    # Push destination addr (mem[12]) FIRST so i32.store8 consumes (12, '0'/'1') cleanly!
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 12;   call w_emit_uleb128
    # Push initial seed: i32.const (lenA ^ lenB)
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov rdx, r15; call w_emit_uleb128
    xor  rbx, rbx
.wct_l:
    cmp  rbx, r14
    jge  .wct_end
    # i32.const (offA + rbx); i32.load8_u 0 0
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; lea rdx, [r12 + rbx]; call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x2d; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    # i32.const (offB + rbx); i32.load8_u 0 0
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; lea rdx, [r13 + rbx]; call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x2d; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    # i32.xor (0x73); i32.or (0x72)
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x73; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x72; call w_emit_byte
    inc  rbx
    jmp  .wct_l
.wct_end:
    # i32.eqz (0x45) -> 1 if equal else 0; + '0' (0x30); i32.store8 -> mem[12]
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x45; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x30; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x6a; call w_emit_byte # i32.add
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x3a; call w_emit_byte # i32.store8
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    # Store '\n' at mem[13]
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 13;   call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x41; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 10;   call w_emit_uleb128
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x3a; call w_emit_byte # i32.store8
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x00; call w_emit_byte
    mov  rdi, 12; mov rsi, 2; call w_emit_fd_write
    pop  r15; pop r14; pop r13; pop r12
    ret

# compile_ax_to_wasm(rdi = src, rsi = src_len, rdx = out_path) -> rax = bytes written (or -1)
.global compile_ax_to_wasm
compile_ax_to_wasm:
    push rdi; push rsi; push rdx
    call src_needs_wasm_v6
    test rax, rax
    pop  rdx; pop rsi; pop rdi
    jz   .wasm_legacy
    jmp  compile_ax_v6_wasm
.wasm_legacy:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdi                  # src
    mov  r13, rsi                  # src_len
    mov  r15, rdx                  # out_path

    mov  qword ptr [W_OUT_LEN], 0
    mov  qword ptr [W_DATA_LEN], 0
    mov  qword ptr [W_BODY_LEN], 0

    # Find `fn main`
    mov  r14, r12
.wm_fm:
    cmp  byte ptr [r14], 0
    je   .wm_emit
    mov  rdi, r14
    lea  rsi, [w_kw_main]
    call str_starts_with
    test rax, rax
    jnz  .wm_scan
    inc  r14
    jmp  .wm_fm

.wm_scan:
    cmp  byte ptr [r14], 0
    je   .wm_emit
    mov  al, byte ptr [r14]
    cmp  al, ' '; je .wm_adv
    cmp  al, 9;   je .wm_adv
    cmp  al, 10;  je .wm_adv
    cmp  al, 13;  je .wm_adv
    # Check print(...)
    mov  rdi, r14
    lea  rsi, [w_kw_print]
    call str_starts_with
    test rax, rax
    jz   .wm_skip_ln
    add  r14, 6
    # Check print(const_time_eq("a", "b"))
    mov  rdi, r14
    lea  rsi, [w_kw_cteq]
    call str_starts_with
    test rax, rax
    jz   .wm_pr_str
    add  r14, 15
    xor  rcx, rcx
.wca_cp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'; je .wca_d
    test al, al;  jz .wca_d
    cmp  rcx, 255; jge .wca_d
    mov  byte ptr [W_TMP_STR + rcx], al
    inc  rcx; jmp .wca_cp
.wca_d:
    mov  r8, rcx
    lea  r14, [r14 + rcx]
    cmp  byte ptr [r14], '"'; jne .wm_skip_ln
    inc  r14
.wca_ws:
    mov  al, byte ptr [r14]
    cmp  al, ' '; je .wca_wsp
    cmp  al, ','; je .wca_wsp
    jmp  .wca_q2
.wca_wsp:
    inc  r14; jmp .wca_ws
.wca_q2:
    cmp  byte ptr [r14], '"'; jne .wm_skip_ln
    inc  r14
    xor  rcx, rcx
.wcb_cp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'; je .wcb_d
    test al, al;  jz .wcb_d
    cmp  rcx, 255; jge .wcb_d
    mov  byte ptr [W_TMP_STR + 256 + rcx], al
    inc  rcx; jmp .wcb_cp
.wcb_d:
    mov  r9, rcx
    mov  r10, r8
    cmp  r9, r10; jle .wct_mk; mov r10, r9
.wct_mk:
    test r10, r10; jnz .wct_pa; mov r10, 1
.wct_pa:
    mov  rcx, r8
.wct_pal:
    cmp  rcx, r10; jge .wct_pb
    mov  byte ptr [W_TMP_STR + rcx], 0; inc rcx; jmp .wct_pal
.wct_pb:
    mov  rcx, r9
.wct_pbl:
    cmp  rcx, r10; jge .wct_go
    mov  byte ptr [W_TMP_STR + 256 + rcx], 0; inc rcx; jmp .wct_pbl
.wct_go:
    push r8; push r9; push r10
    lea  rdi, [W_TMP_STR]; mov rsi, r10; call w_add_data_str
    push rax
    lea  rdi, [W_TMP_STR + 256]; mov rsi, qword ptr [rsp + 8]; call w_add_data_str
    mov  rsi, rax
    pop  rdi
    pop  rdx
    pop  r9
    pop  r8
    mov  rcx, r8
    xor  rcx, r9
    call w_emit_cteq
    jmp  .wm_skip_ln
.wm_pr_str:
    cmp  byte ptr [r14], '"'
    jne  .wm_skip_ln
    inc  r14
    xor  rcx, rcx
.wm_cp:
    mov  al, byte ptr [r14 + rcx]
    cmp  al, '"'
    je   .wm_cp_d
    test al, al
    jz   .wm_cp_d
    mov  byte ptr [W_TMP_STR + rcx], al
    inc  rcx
    jmp  .wm_cp
.wm_cp_d:
    mov  byte ptr [W_TMP_STR + rcx], 10
    inc  rcx
    push rcx
    lea  rdi, [W_TMP_STR]
    mov  rsi, rcx
    call w_add_data_str
    pop  rsi
    mov  rdi, rax
    call w_emit_fd_write
.wm_skip_ln:
    cmp  byte ptr [r14], 0
    je   .wm_emit
    cmp  byte ptr [r14], 10
    je   .wm_adv
    inc  r14
    jmp  .wm_skip_ln
.wm_adv:
    inc  r14
    jmp  .wm_scan

.wm_emit:
    # End opcode for _start
    lea rdi, [W_BODY]; lea rsi, [W_BODY_LEN]; mov dl, 0x0b; call w_emit_byte

    # Assemble W_OUT: magic + type + import + func + mem + export + code + data
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [w_magic];      mov rcx, 8;  call w_emit_bytes
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [w_sec_type];   mov rcx, 14; call w_emit_bytes
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [w_sec_import]; mov rcx, 38; call w_emit_bytes
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [w_sec_func];   mov rcx, 4;  call w_emit_bytes
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [w_sec_mem];    mov rcx, 5;  call w_emit_bytes
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [w_sec_export]; mov rcx, 21; call w_emit_bytes

    # Code section (id=10)
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x0a; call w_emit_byte
    # body_size = 1 (0 locals) + W_BODY_LEN
    mov  rbx, qword ptr [W_BODY_LEN]
    inc  rbx
    # sec_size = 1 (1 func) + uleb_len(body_size) + body_size (approx: write exact with tiny check)
    mov  rax, rbx
    add  rax, 2
    cmp  rbx, 128
    jl   .wc_s1
    inc  rax
    cmp  rbx, 16384
    jl   .wc_s1
    inc  rax
.wc_s1:
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov rdx, rax; call w_emit_uleb128
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x01; call w_emit_byte   # 1 func
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov rdx, rbx; call w_emit_uleb128
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x00; call w_emit_byte   # 0 locals
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [W_BODY]; mov rcx, qword ptr [W_BODY_LEN]; call w_emit_bytes

    # Data section (id=11) if W_DATA_LEN > 0
    mov  rbx, qword ptr [W_DATA_LEN]
    test rbx, rbx
    jz   .w_write_file
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x0b; call w_emit_byte
    # sec_size = 1 (1 seg) + 1 (flags=0) + 2 (i32.const 16) + 1 (end) + uleb_len(rbx) + rbx
    mov  rax, rbx
    add  rax, 6
    cmp  rbx, 128
    jl   .wd_s1
    inc  rax
.wd_s1:
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov rdx, rax; call w_emit_uleb128
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x01; call w_emit_byte   # 1 segment
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x00; call w_emit_byte   # flags=0 (mem 0 active)
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x41; call w_emit_byte   # i32.const
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x10; call w_emit_byte   # offset 16
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov dl, 0x0b; call w_emit_byte   # end
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; mov rdx, rbx; call w_emit_uleb128
    lea rdi, [W_OUT]; lea rsi, [W_OUT_LEN]; lea rdx, [W_DATA]; mov rcx, rbx; call w_emit_bytes

.w_write_file:
    mov  rdi, r15
    lea  rsi, [W_OUT]
    mov  rdx, qword ptr [W_OUT_LEN]
    mov  rcx, 0644
    call write_file_all
    test rax, rax
    js   .w_err
    mov  rax, qword ptr [W_OUT_LEN]
    jmp  .w_ret
.w_err:
    mov  rax, -1
.w_ret:
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
