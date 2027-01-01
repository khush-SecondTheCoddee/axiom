.intel_syntax noprefix
.text

# ------------------------------------------------------------------
# Low-level Linux x86-64 syscalls (ZERO libc, ZERO external runtime)
# ------------------------------------------------------------------

# read_file_all(rdi = path, rsi = dst_buf, rdx = max_len) -> rax = bytes read (or -1)
.global read_file_all
read_file_all:
    push rbx
    push r12
    push r13
    push r15
    mov  r12, rsi          # dst_buf
    mov  r13, rdx          # max_len
    # openat(AT_FDCWD=-100, path, O_RDONLY=0, 0)
    mov  rsi, rdi
    mov  rdi, -100
    xor  rdx, rdx
    xor  r10, r10
    mov  rax, 257
    syscall
    test rax, rax
    js   .rf_err
    mov  rbx, rax          # fd
    xor  r15, r15          # total bytes
.rf_loop:
    mov  rdi, rbx
    mov  rsi, r12
    add  rsi, r15
    mov  rdx, r13
    sub  rdx, r15
    dec  rdx               # leave room for NUL
    jle  .rf_done
    xor  rax, rax          # sys_read
    syscall
    test rax, rax
    jle  .rf_done
    add  r15, rax
    jmp  .rf_loop
.rf_done:
    mov  byte ptr [r12 + r15], 0
    mov  rdi, rbx
    mov  rax, 3            # sys_close
    syscall
    mov  rax, r15
    pop  r15
    pop  r13
    pop  r12
    pop  rbx
    ret
.rf_err:
    mov  rax, -1
    pop  r15
    pop  r13
    pop  r12
    pop  rbx
    ret

# write_file_all(rdi = path, rsi = buf, rdx = len, rcx = mode) -> rax = 0 or -1
.global write_file_all
write_file_all:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rsi          # buf
    mov  r13, rdx          # len
    mov  r14, rcx          # mode
    # openat(AT_FDCWD=-100, path, O_WRONLY|O_CREAT|O_TRUNC=0x241, mode)
    mov  rsi, rdi
    mov  rdi, -100
    mov  rdx, 0x241
    mov  r10, r14
    mov  rax, 257
    syscall
    test rax, rax
    js   .wf_err
    mov  rbx, rax          # fd
    xor  r15, r15
.wf_loop:
    cmp  r15, r13
    jge  .wf_close
    mov  rdi, rbx
    mov  rsi, r12
    add  rsi, r15
    mov  rdx, r13
    sub  rdx, r15
    mov  rax, 1            # sys_write
    syscall
    test rax, rax
    jle  .wf_close_err
    add  r15, rax
    jmp  .wf_loop
.wf_close:
    mov  rdi, rbx
    mov  rsi, r14
    mov  rax, 91           # sys_fchmod
    syscall
    mov  rdi, rbx
    mov  rax, 3
    syscall
    xor  rax, rax
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
.wf_close_err:
    mov  rdi, rbx
    mov  rax, 3
    syscall
.wf_err:
    mov  rax, -1
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# sys_exit_code(rdi = code)
.global sys_exit_code
sys_exit_code:
    mov  rax, 60
    syscall

# ------------------------------------------------------------------
# String & Memory Utilities
# ------------------------------------------------------------------

# str_len(rdi = cstr) -> rax = len
.global str_len
str_len:
    xor  rax, rax
.sl_loop:
    cmp  byte ptr [rdi + rax], 0
    je   .sl_done
    inc  rax
    jmp  .sl_loop
.sl_done:
    ret

# str_eq(rdi = a, rsi = b) -> rax = 1 if equal else 0
.global str_eq
str_eq:
    xor  rcx, rcx
.seq_loop:
    mov  al, byte ptr [rdi + rcx]
    mov  dl, byte ptr [rsi + rcx]
    cmp  al, dl
    jne  .seq_no
    test al, al
    je   .seq_yes
    inc  rcx
    jmp  .seq_loop
.seq_yes:
    mov  rax, 1
    ret
.seq_no:
    xor  rax, rax
    ret

# str_eq_ci_n(rdi = a, rsi = b, rdx = n) -> rax = 1 if case-insensitive equal
.global str_eq_n
str_eq_n:
    xor  rcx, rcx
.seqn_loop:
    cmp  rcx, rdx
    jge  .seqn_yes
    mov  al, byte ptr [rdi + rcx]
    mov  r8b, byte ptr [rsi + rcx]
    cmp  al, r8b
    jne  .seqn_no
    inc  rcx
    jmp  .seqn_loop
.seqn_yes:
    mov  rax, 1
    ret
.seqn_no:
    xor  rax, rax
    ret

# str_contains(rdi = haystack, rsi = needle) -> rax = ptr or 0
.global str_contains
str_contains:
    push rbx
    push r12
    mov  rbx, rdi
    mov  r12, rsi
    cmp  byte ptr [r12], 0
    je   .sc_hit
.sc_outer:
    cmp  byte ptr [rbx], 0
    je   .sc_miss
    xor  rcx, rcx
.sc_inner:
    mov  al, byte ptr [r12 + rcx]
    test al, al
    je   .sc_hit
    mov  dl, byte ptr [rbx + rcx]
    test dl, dl
    je   .sc_miss
    cmp  al, dl
    jne  .sc_next
    inc  rcx
    jmp  .sc_inner
.sc_next:
    inc  rbx
    jmp  .sc_outer
.sc_hit:
    mov  rax, rbx
    pop  r12
    pop  rbx
    ret
.sc_miss:
    xor  rax, rax
    pop  r12
    pop  rbx
    ret

# str_contains_n(rdi = hay, rsi = hay_len, rdx = needle) -> rax = 1 or 0
.global str_contains_n
str_contains_n:
    push rbx
    push r12
    push r13
    mov  rbx, rdi
    mov  r12, rsi
    mov  r13, rdx
    xor  r8, r8
.scn_outer:
    cmp  r8, r12
    jge  .scn_no
    xor  rcx, rcx
.scn_inner:
    mov  al, byte ptr [r13 + rcx]
    test al, al
    je   .scn_yes
    mov  r9, r8
    add  r9, rcx
    cmp  r9, r12
    jge  .scn_no
    cmp  byte ptr [rbx + r9], al
    jne  .scn_next
    inc  rcx
    jmp  .scn_inner
.scn_next:
    inc  r8
    jmp  .scn_outer
.scn_yes:
    mov  rax, 1
    pop  r13
    pop  r12
    pop  rbx
    ret
.scn_no:
    xor  rax, rax
    pop  r13
    pop  r12
    pop  rbx
    ret

# str_starts_with(rdi = hay, rsi = prefix) -> rax = 1 or 0
.global str_starts_with
str_starts_with:
    xor  rcx, rcx
.ssw_loop:
    mov  al, byte ptr [rsi + rcx]
    test al, al
    je   .ssw_yes
    cmp  byte ptr [rdi + rcx], al
    jne  .ssw_no
    inc  rcx
    jmp  .ssw_loop
.ssw_yes:
    mov  rax, 1
    ret
.ssw_no:
    xor  rax, rax
    ret

# print_fd_cstr(rdi = fd, rsi = cstr)
.global print_fd_cstr
print_fd_cstr:
    push rdi
    push rsi
    mov  rdi, rsi
    call str_len
    mov  rdx, rax
    pop  rsi
    pop  rdi
    mov  rax, 1
    syscall
    ret

# print_cstr(rdi = cstr)
.global print_cstr
print_cstr:
    mov  rsi, rdi
    mov  rdi, 1
    jmp  print_fd_cstr

# eprint_cstr(rdi = cstr)
.global eprint_cstr
eprint_cstr:
    mov  rsi, rdi
    mov  rdi, 2
    jmp  print_fd_cstr

# print_fd_i64(rdi = fd, rsi = val)
.global print_fd_i64
print_fd_i64:
    push rbp
    mov  rbp, rsp
    sub  rsp, 48
    push rdi
    lea  rdi, [rbp - 32]
    call fmt_i64
    mov  rdx, rax
    pop  rdi
    lea  rsi, [rbp - 32]
    mov  rax, 1
    syscall
    mov  rsp, rbp
    pop  rbp
    ret

# fmt_i64(rdi = dst_buf, rsi = signed val) -> rax = len (NUL-terminated)
.global fmt_i64
fmt_i64:
    push rbx
    push r12
    mov  r12, rdi
    mov  rax, rsi
    sub  rsp, 48
    lea  r8, [rsp + 47]
    mov  byte ptr [r8], 0
    xor  r9, r9            # neg flag
    test rax, rax
    jge  .fi_pos
    mov  r9, 1
    neg  rax
.fi_pos:
    mov  rcx, 10
.fi_div:
    dec  r8
    xor  rdx, rdx
    div  rcx               # unsigned div handles INT64_MIN too!
    add  dl, '0'
    mov  byte ptr [r8], dl
    test rax, rax
    jnz  .fi_div
    test r9, r9
    jz   .fi_copy
    dec  r8
    mov  byte ptr [r8], '-'
.fi_copy:
    xor  rcx, rcx
.fi_cl:
    mov  al, byte ptr [r8 + rcx]
    mov  byte ptr [r12 + rcx], al
    test al, al
    jz   .fi_done
    inc  rcx
    jmp  .fi_cl
.fi_done:
    mov  rax, rcx
    add  rsp, 48
    pop  r12
    pop  rbx
    ret

# buf_append_bytes(rdi = buf, rsi = &len, rdx = src, rcx = srclen)
.global buf_append_bytes
buf_append_bytes:
    mov  r8, qword ptr [rsi]
    xor  r9, r9
.bab_loop:
    cmp  r9, rcx
    jge  .bab_done
    mov  al, byte ptr [rdx + r9]
    mov  byte ptr [rdi + r8], al
    inc  r8
    inc  r9
    jmp  .bab_loop
.bab_done:
    mov  qword ptr [rsi], r8
    mov  byte ptr [rdi + r8], 0
    ret

# buf_append_cstr(rdi = buf, rsi = &len, rdx = cstr)
.global buf_append_cstr
buf_append_cstr:
    mov  r8, qword ptr [rsi]
    xor  r9, r9
.bac_loop:
    mov  al, byte ptr [rdx + r9]
    test al, al
    jz   .bac_done
    mov  byte ptr [rdi + r8], al
    inc  r8
    inc  r9
    jmp  .bac_loop
.bac_done:
    mov  qword ptr [rsi], r8
    mov  byte ptr [rdi + r8], 0
    ret

# buf_append_i64(rdi = buf, rsi = &len, rdx = val)
.global buf_append_i64
buf_append_i64:
    push rbp
    mov  rbp, rsp
    sub  rsp, 48
    push rdi
    push rsi
    lea  rdi, [rbp - 32]
    mov  rsi, rdx
    call fmt_i64
    mov  rcx, rax
    pop  rsi
    pop  rdi
    lea  rdx, [rbp - 32]
    call buf_append_bytes
    mov  rsp, rbp
    pop  rbp
    ret

# buf_append_json_escaped(rdi = buf, rsi = &len, rdx = cstr)
.global buf_append_json_escaped
buf_append_json_escaped:
    mov  r8, qword ptr [rsi]
    xor  r9, r9
.baje_loop:
    mov  al, byte ptr [rdx + r9]
    test al, al
    jz   .baje_done
    cmp  al, '"'
    je   .baje_q
    cmp  al, '\\'
    je   .baje_bs
    cmp  al, 10
    je   .baje_nl
    cmp  al, 13
    je   .baje_cr
    cmp  al, 9
    je   .baje_tab
    mov  byte ptr [rdi + r8], al
    inc  r8
    inc  r9
    jmp  .baje_loop
.baje_q:
    mov  byte ptr [rdi + r8], '\\'
    mov  byte ptr [rdi + r8 + 1], '"'
    add  r8, 2
    inc  r9
    jmp  .baje_loop
.baje_bs:
    mov  byte ptr [rdi + r8], '\\'
    mov  byte ptr [rdi + r8 + 1], '\\'
    add  r8, 2
    inc  r9
    jmp  .baje_loop
.baje_nl:
    mov  byte ptr [rdi + r8], '\\'
    mov  byte ptr [rdi + r8 + 1], 'n'
    add  r8, 2
    inc  r9
    jmp  .baje_loop
.baje_cr:
    mov  byte ptr [rdi + r8], '\\'
    mov  byte ptr [rdi + r8 + 1], 'r'
    add  r8, 2
    inc  r9
    jmp  .baje_loop
.baje_tab:
    mov  byte ptr [rdi + r8], '\\'
    mov  byte ptr [rdi + r8 + 1], 't'
    add  r8, 2
    inc  r9
    jmp  .baje_loop
.baje_done:
    mov  qword ptr [rsi], r8
    mov  byte ptr [rdi + r8], 0
    ret

# mem_zero(rdi = ptr, rsi = len)
.global mem_zero
mem_zero:
    xor  rcx, rcx
.mz_loop:
    cmp  rcx, rsi
    jge  .mz_done
    mov  byte ptr [rdi + rcx], 0
    inc  rcx
    jmp  .mz_loop
.mz_done:
    ret
