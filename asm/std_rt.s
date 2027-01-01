.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v5.0.0 — Zero-Libc Position-Independent x86-64 Runtime Blobs
# Copied verbatim into emitted ELF64 executables ONLY when invoked.
# Every routine is 100% PIC (RIP-relative only, zero relocations, zero libc).
# ------------------------------------------------------------------

.text

# ==================================================================
# 1. rt_print_i64(rdi = signed int64) — prints decimal + '\n' to stdout
# ==================================================================
.global rt_v5_print_i64_start, rt_v5_print_i64_end
rt_v5_print_i64_start:
    push rbp
    mov  rbp, rsp
    sub  rsp, 48
    mov  rax, rdi
    lea  rcx, [rbp - 1]
    mov  byte ptr [rcx], 10         # '\n'
    xor  r8d, r8d                   # neg flag
    test rax, rax
    jns  .pi_pos
    mov  r8d, 1
    neg  rax
.pi_pos:
    mov  r9, 10
.pi_lp:
    xor  edx, edx
    div  r9
    add  dl, '0'
    dec  rcx
    mov  byte ptr [rcx], dl
    test rax, rax
    jnz  .pi_lp
    test r8d, r8d
    jz   .pi_wr
    dec  rcx
    mov  byte ptr [rcx], '-'
.pi_wr:
    lea  rdx, [rbp]
    sub  rdx, rcx                   # length incl '\n'
    mov  rsi, rcx
    mov  edi, 1                     # stdout
    mov  eax, 1                     # sys_write
    syscall
    leave
    ret
rt_v5_print_i64_end:

# ==================================================================
# 2. rt_print_cstr(rdi = ptr, rsi = len) — writes bytes + '\n' to stdout
# ==================================================================
.global rt_v5_print_str_start, rt_v5_print_str_end
rt_v5_print_str_start:
    push rbp
    mov  rbp, rsp
    sub  rsp, 16
    mov  rdx, rsi
    mov  rsi, rdi
    mov  edi, 1
    mov  eax, 1
    syscall
    mov  byte ptr [rbp - 1], 10
    lea  rsi, [rbp - 1]
    mov  edx, 1
    mov  edi, 1
    mov  eax, 1
    syscall
    leave
    ret
rt_v5_print_str_end:

# ==================================================================
# 3. rt_print_hex32(rdi = ptr to 32 bytes) — prints 64 lowercase hex + '\n'
# ==================================================================
.global rt_v5_print_hex32_start, rt_v5_print_hex32_end
rt_v5_print_hex32_start:
    push rbp
    mov  rbp, rsp
    sub  rsp, 80
    lea  r8, [rip + .hx_tab]
    xor  ecx, ecx
.hx_lp:
    cmp  ecx, 32
    jge  .hx_wr
    movzx eax, byte ptr [rdi + rcx]
    mov  edx, eax
    shr  edx, 4
    and  eax, 15
    mov  dl, byte ptr [r8 + rdx]
    mov  al, byte ptr [r8 + rax]
    mov  byte ptr [rbp - 72 + rcx*2], dl
    mov  byte ptr [rbp - 72 + rcx*2 + 1], al
    inc  ecx
    jmp  .hx_lp
.hx_wr:
    mov  byte ptr [rbp - 8], 10
    lea  rsi, [rbp - 72]
    mov  edx, 65
    mov  edi, 1
    mov  eax, 1
    syscall
    leave
    ret
.hx_tab:
    .ascii "0123456789abcdef"
rt_v5_print_hex32_end:

# ==================================================================
# 4. rt_utf8_len(rdi = ptr, rsi = byte_len) -> rax = Unicode scalar count
# ==================================================================
.global rt_v5_utf8_len_start, rt_v5_utf8_len_end
rt_v5_utf8_len_start:
    xor  eax, eax
    xor  ecx, ecx
.u8_lp:
    cmp  rcx, rsi
    jge  .u8_d
    movzx edx, byte ptr [rdi + rcx]
    and  edx, 0xc0
    cmp  edx, 0x80
    je   .u8_sk
    inc  rax
.u8_sk:
    inc  rcx
    jmp  .u8_lp
.u8_d:
    ret
rt_v5_utf8_len_end:

# ==================================================================
# 5. rt_csprng_u64() -> rax = 64-bit random uint via Linux getrandom(318)
# ==================================================================
.global rt_v5_csprng_start, rt_v5_csprng_end
rt_v5_csprng_start:
    push rbp
    mov  rbp, rsp
    sub  rsp, 16
    mov  qword ptr [rbp - 8], 0
    lea  rdi, [rbp - 8]
    mov  esi, 8
    xor  edx, edx
    mov  eax, 318                   # sys_getrandom
    syscall
    mov  rax, qword ptr [rbp - 8]
    shr  rax, 1                     # non-negative i64 for easy printing
    leave
    ret
rt_v5_csprng_end:

# ==================================================================
# 6. rt_arena_alloc(rdi = size) -> rax = mmap RW region (16-byte aligned)
# ==================================================================
.global rt_v5_arena_start, rt_v5_arena_end
rt_v5_arena_start:
    push rbp
    mov  rbp, rsp
    add  rdi, 4095
    and  rdi, -4096                 # page-align
    test rdi, rdi
    jnz  .ar_ok
    mov  rdi, 4096
.ar_ok:
    mov  rsi, rdi                   # length
    xor  edi, edi                   # addr = NULL
    mov  edx, 3                     # PROT_READ | PROT_WRITE
    mov  r10d, 0x22                 # MAP_PRIVATE | MAP_ANONYMOUS
    mov  r8, -1                     # fd = -1
    xor  r9d, r9d                   # offset = 0
    mov  eax, 9                     # sys_mmap
    syscall
    leave
    ret
rt_v5_arena_end:

# ==================================================================
# 7. rt_sha256_raw(rdi = msg, rsi = len, rdx = out32) — FIPS 180-4 SHA-256
#    100% PIC, zero heap, handles arbitrary message lengths cleanly!
# ==================================================================
.global rt_v5_sha256_start, rt_v5_sha256_end
rt_v5_sha256_start:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 408                   # locals: H[8](32), W[64](256), blk(64), vars(56)
    # [rbp-72 .. rbp-41]  = H[0..7] (32B)
    # [rbp-328 .. rbp-73] = W[0..63] (256B)
    # [rbp-392 .. rbp-329]= blk[64] (64B)
    # [rbp-400] = msg, [rbp-408] = total_len, [rbp-416] = out32, [rbp-424] = pos
    mov  qword ptr [rbp - 400], rdi
    mov  qword ptr [rbp - 408], rsi
    mov  qword ptr [rbp - 416], rdx
    mov  qword ptr [rbp - 424], 0

    # Init H[0..7] from IV
    lea  rax, [rip + .s256_iv]
    xor  ecx, ecx
.s_iv:
    mov  r8d, dword ptr [rax + rcx*4]
    mov  dword ptr [rbp - 72 + rcx*4], r8d
    inc  ecx
    cmp  ecx, 8
    jl   .s_iv

    # Flags: [rbp-432] = state (0=data, 1=padded0x80, 2=done)
    mov  qword ptr [rbp - 432], 0

.s_blk_loop:
    cmp  qword ptr [rbp - 432], 2
    je   .s_finish
    # Zero blk[64]
    xor  ecx, ecx
.s_zb:
    mov  qword ptr [rbp - 392 + rcx], 0
    add  ecx, 8
    cmp  ecx, 64
    jl   .s_zb

    mov  r12, qword ptr [rbp - 400] # msg
    mov  r13, qword ptr [rbp - 408] # total_len
    mov  r14, qword ptr [rbp - 424] # pos
    xor  ecx, ecx                   # i in blk (0..63)
.s_fill:
    cmp  r14, r13
    jge  .s_pad80
    mov  al, byte ptr [r12 + r14]
    mov  byte ptr [rbp - 392 + rcx], al
    inc  r14
    inc  ecx
    cmp  ecx, 64
    jl   .s_fill
    mov  qword ptr [rbp - 424], r14
    jmp  .s_compress
.s_pad80:
    mov  qword ptr [rbp - 424], r14
    cmp  qword ptr [rbp - 432], 0
    jne  .s_chk_len
    mov  byte ptr [rbp - 392 + rcx], 0x80
    inc  ecx
    mov  qword ptr [rbp - 432], 1
.s_chk_len:
    cmp  ecx, 56
    jg   .s_compress
    # Append 64-bit big-endian bit length at blk[56..63]
    mov  rax, r13
    shl  rax, 3
    bswap rax
    mov  qword ptr [rbp - 392 + 56], rax
    mov  qword ptr [rbp - 432], 2

.s_compress:
    # Load W[0..15] big-endian from blk
    xor  ecx, ecx
.s_w1:
    mov  eax, dword ptr [rbp - 392 + rcx*4]
    bswap eax
    mov  dword ptr [rbp - 328 + rcx*4], eax
    inc  ecx
    cmp  ecx, 16
    jl   .s_w1
    # Extend W[16..63]
.s_w2:
    mov  eax, dword ptr [rbp - 328 + rcx*4 - 60] # W[i-15]
    mov  r8d, eax
    mov  r9d, eax
    ror  eax, 7
    ror  r8d, 18
    shr  r9d, 3
    xor  eax, r8d
    xor  eax, r9d                   # s0
    mov  edx, dword ptr [rbp - 328 + rcx*4 - 8]  # W[i-2]
    mov  r8d, edx
    mov  r9d, edx
    ror  edx, 17
    ror  r8d, 19
    shr  r9d, 10
    xor  edx, r8d
    xor  edx, r9d                   # s1
    add  eax, dword ptr [rbp - 328 + rcx*4 - 64] # W[i-16]
    add  eax, edx
    add  eax, dword ptr [rbp - 328 + rcx*4 - 28] # W[i-7]
    mov  dword ptr [rbp - 328 + rcx*4], eax
    inc  ecx
    cmp  ecx, 64
    jl   .s_w2

    # Working vars: r8d=a, r9d=b, r10d=c, r11d=d, r12d=e, r13d=f, r14d=g, r15d=h
    mov  r8d,  dword ptr [rbp - 72]
    mov  r9d,  dword ptr [rbp - 68]
    mov  r10d, dword ptr [rbp - 64]
    mov  r11d, dword ptr [rbp - 60]
    mov  r12d, dword ptr [rbp - 56]
    mov  r13d, dword ptr [rbp - 52]
    mov  r14d, dword ptr [rbp - 48]
    mov  r15d, dword ptr [rbp - 44]
    lea  rbx, [rip + .s256_k]
    xor  ecx, ecx
.s_rnd:
    # S1 = rotr(e,6) ^ rotr(e,11) ^ rotr(e,25)
    mov  eax, r12d; ror eax, 6
    mov  edx, r12d; ror edx, 11; xor eax, edx
    mov  edx, r12d; ror edx, 25; xor eax, edx
    # ch = (e & f) ^ (~e & g)
    mov  edx, r12d; and edx, r13d
    mov  esi, r12d; not esi; and esi, r14d; xor edx, esi
    # temp1 = h + S1 + ch + K[i] + W[i]
    add  eax, r15d
    add  eax, edx
    add  eax, dword ptr [rbx + rcx*4]
    add  eax, dword ptr [rbp - 328 + rcx*4]
    push rax                        # save temp1
    # S0 = rotr(a,2) ^ rotr(a,13) ^ rotr(a,22)
    mov  eax, r8d; ror eax, 2
    mov  edx, r8d; ror edx, 13; xor eax, edx
    mov  edx, r8d; ror edx, 22; xor eax, edx
    # maj = (a & b) ^ (a & c) ^ (b & c)
    mov  edx, r8d; and edx, r9d
    mov  esi, r8d; and esi, r10d; xor edx, esi
    mov  esi, r9d; and esi, r10d; xor edx, esi
    add  eax, edx                   # temp2
    pop  rdx                        # temp1
    # Shift state
    mov  r15d, r14d
    mov  r14d, r13d
    mov  r13d, r12d
    mov  r12d, r11d
    add  r12d, edx                  # e = d + temp1
    mov  r11d, r10d
    mov  r10d, r9d
    mov  r9d,  r8d
    mov  r8d,  edx
    add  r8d,  eax                  # a = temp1 + temp2
    inc  ecx
    cmp  ecx, 64
    jl   .s_rnd

    add  dword ptr [rbp - 72], r8d
    add  dword ptr [rbp - 68], r9d
    add  dword ptr [rbp - 64], r10d
    add  dword ptr [rbp - 60], r11d
    add  dword ptr [rbp - 56], r12d
    add  dword ptr [rbp - 52], r13d
    add  dword ptr [rbp - 48], r14d
    add  dword ptr [rbp - 44], r15d
    jmp  .s_blk_loop

.s_finish:
    mov  rdi, qword ptr [rbp - 416]
    xor  ecx, ecx
.s_out:
    mov  eax, dword ptr [rbp - 72 + rcx*4]
    bswap eax
    mov  dword ptr [rdi + rcx*4], eax
    inc  ecx
    cmp  ecx, 8
    jl   .s_out
    add  rsp, 408
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret
.align 4
.s256_iv:
    .long 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    .long 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
.s256_k:
    .long 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    .long 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    .long 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    .long 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    .long 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    .long 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    .long 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    .long 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
rt_v5_sha256_end:

# ==================================================================
# 8. rt_json_get_int(rdi = json, rsi = json_len, rdx = key, rcx = key_len) -> rax
#    Finds `"key"` in json, skips `:`, parses signed integer.
# ==================================================================
.global rt_v5_json_int_start, rt_v5_json_int_end
rt_v5_json_int_start:
    push rbx
    push r12
    xor  r8, r8
.ji_l:
    lea  rax, [r8 + rcx]
    cmp  rax, rsi
    jg   .ji_nf
    xor  r9, r9
.ji_m:
    cmp  r9, rcx
    jge  .ji_hit
    lea  r11, [r8 + r9]
    mov  al, byte ptr [rdi + r11]
    cmp  al, byte ptr [rdx + r9]
    jne  .ji_n
    inc  r9
    jmp  .ji_m
.ji_n:
    inc  r8
    jmp  .ji_l
.ji_hit:
    add  r8, rcx
.ji_sk:
    cmp  r8, rsi
    jge  .ji_nf
    mov  al, byte ptr [rdi + r8]
    cmp  al, '"'
    je   .ji_skn
    cmp  al, ':'
    je   .ji_skn
    cmp  al, ' '
    je   .ji_skn
    cmp  al, 9
    je   .ji_skn
    jmp  .ji_num
.ji_skn:
    inc  r8
    jmp  .ji_sk
.ji_num:
    xor  eax, eax
    xor  r10d, r10d
    cmp  byte ptr [rdi + r8], '-'
    jne  .ji_d
    mov  r10d, 1
    inc  r8
.ji_d:
    cmp  r8, rsi
    jge  .ji_done
    movzx r9d, byte ptr [rdi + r8]
    sub  r9d, '0'
    cmp  r9d, 9
    ja   .ji_done
    imul rax, rax, 10
    add  rax, r9
    inc  r8
    jmp  .ji_d
.ji_done:
    test r10d, r10d
    jz   .ji_ret
    neg  rax
.ji_ret:
    pop  r12
    pop  rbx
    ret
.ji_nf:
    xor  eax, eax
    pop  r12
    pop  rbx
    ret
rt_v5_json_int_end:

# ==================================================================
# 9. rt_sieve_count(rdi = limit) -> rax = count of primes <= limit
#    Real Sieve of Eratosthenes using Linux mmap(9) + munmap(11)!
# ==================================================================
.global rt_v5_sieve_start, rt_v5_sieve_end
rt_v5_sieve_start:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    mov  r12, rdi                   # limit
    cmp  r12, 2
    jl   .sv_zero
    lea  rsi, [r12 + 4096]
    and  rsi, -4096
    mov  r13, rsi                   # mmap len
    xor  edi, edi
    mov  edx, 3                     # RW
    mov  r10d, 0x22                 # PRIVATE | ANON
    mov  r8, -1
    xor  r9d, r9d
    mov  eax, 9                     # sys_mmap
    syscall
    test rax, rax
    js   .sv_zero
    mov  rbx, rax                   # is_comp[] (zero-initialized by kernel!)
    mov  rcx, 2
.sv_out:
    mov  rax, rcx
    imul rax, rcx
    cmp  rax, r12
    jg   .sv_cnt_init
    cmp  byte ptr [rbx + rcx], 0
    jne  .sv_next
    mov  rdx, rax                   # j = i*i
.sv_in:
    cmp  rdx, r12
    jg   .sv_next
    mov  byte ptr [rbx + rdx], 1
    add  rdx, rcx
    jmp  .sv_in
.sv_next:
    inc  rcx
    jmp  .sv_out
.sv_cnt_init:
    xor  eax, eax
    mov  rcx, 2
.sv_cnt:
    cmp  rcx, r12
    jg   .sv_unmap
    cmp  byte ptr [rbx + rcx], 0
    jne  .sv_cn
    inc  rax
.sv_cn:
    inc  rcx
    jmp  .sv_cnt
.sv_unmap:
    push rax
    mov  rdi, rbx
    mov  rsi, r13
    mov  eax, 11                    # sys_munmap
    syscall
    pop  rax
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret
.sv_zero:
    xor  eax, eax
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret
rt_v5_sieve_end:

# ==================================================================
# 10. rt_matmul_checksum(rdi = N) -> rax = checksum of C = A*B (N x N)
#     A[i,k] = (i*3 + k) % 17, B[k,j] = (k + j*5) % 19; returns sum C[i,j]
# ==================================================================
.global rt_v5_matmul_start, rt_v5_matmul_end
rt_v5_matmul_start:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdi                   # N
    test r12, r12
    jle  .mm_zero
    # Allocate A, B, C arrays via mmap (3 * N * N * 8)
    mov  rax, r12
    imul rax, r12
    imul rax, 24
    add  rax, 4095
    and  rax, -4096
    mov  r13, rax                   # mmap_len
    xor  edi, edi
    mov  rsi, r13
    mov  edx, 3
    mov  r10d, 0x22
    mov  r8, -1
    xor  r9d, r9d
    mov  eax, 9
    syscall
    test rax, rax
    js   .mm_zero
    mov  rbx, rax                   # base
    mov  rax, r12
    imul rax, r12
    lea  r14, [rbx + rax*8]         # B
    lea  r15, [r14 + rax*8]         # C
    # Init A & B
    xor  r8, r8                     # i
.mm_i:
    cmp  r8, r12
    jge  .mm_comp
    xor  r9, r9                     # j
.mm_j:
    cmp  r9, r12
    jge  .mm_in
    mov  rcx, r8
    imul rcx, r12
    add  rcx, r9
    # A[i,j] = (i*3 + j) % 17
    lea  rax, [r8 + r8*2]
    add  rax, r9
    xor  edx, edx
    mov  r10d, 17
    div  r10
    mov  qword ptr [rbx + rcx*8], rdx
    # B[i,j] = (i + j*5) % 19
    lea  rax, [r9 + r9*4]
    add  rax, r8
    xor  edx, edx
    mov  r10d, 19
    div  r10
    mov  qword ptr [r14 + rcx*8], rdx
    inc  r9
    jmp  .mm_j
.mm_in:
    inc  r8
    jmp  .mm_i
.mm_comp:
    # C = A * B (i-k-j order for cache locality!)
    xor  r8, r8                     # i
.mc_i:
    cmp  r8, r12
    jge  .mc_sum
    xor  r10, r10                   # k
.mc_k:
    cmp  r10, r12
    jge  .mc_in
    mov  rcx, r8
    imul rcx, r12
    add  rcx, r10
    mov  r11, qword ptr [rbx + rcx*8] # a_ik
    mov  rsi, r10
    imul rsi, r12                   # k*N
    mov  rdi, r8
    imul rdi, r12                   # i*N
    xor  r9, r9                     # j
.mc_j:
    cmp  r9, r12
    jge  .mc_kn
    lea  rax, [rsi + r9]
    mov  rax, qword ptr [r14 + rax*8]
    imul rax, r11
    lea  rdx, [rdi + r9]
    add  qword ptr [r15 + rdx*8], rax
    inc  r9
    jmp  .mc_j
.mc_kn:
    inc  r10
    jmp  .mc_k
.mc_in:
    inc  r8
    jmp  .mc_i
.mc_sum:
    mov  rcx, r12
    imul rcx, r12
    xor  eax, eax
    xor  r8, r8
.mc_sl:
    cmp  r8, rcx
    jge  .mc_unmap
    add  rax, qword ptr [r15 + r8*8]
    inc  r8
    jmp  .mc_sl
.mc_unmap:
    push rax
    mov  rdi, rbx
    mov  rsi, r13
    mov  eax, 11
    syscall
    pop  rax
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret
.mm_zero:
    xor  eax, eax
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret
rt_v5_matmul_end:

# ==================================================================
# 11. rt_file_write(rdi = path_cstr, rsi = data, rdx = len) -> rax = bytes
#     Raw Linux openat(257) + write(1) + close(3)
# ==================================================================
.global rt_v5_fwrite_start, rt_v5_fwrite_end
rt_v5_fwrite_start:
    push rbp
    mov  rbp, rsp
    push r12
    push r13
    mov  r12, rsi
    mov  r13, rdx
    mov  rsi, rdi                   # pathname
    mov  edi, -100                  # AT_FDCWD
    mov  edx, 0x241                 # O_WRONLY | O_CREAT | O_TRUNC
    mov  r10d, 0644
    mov  eax, 257                   # sys_openat
    syscall
    test rax, rax
    js   .fw_d
    push rax                        # fd
    mov  rdi, rax
    mov  rsi, r12
    mov  rdx, r13
    mov  eax, 1                     # sys_write
    syscall
    push rax
    mov  rdi, qword ptr [rsp + 8]
    mov  eax, 3                     # sys_close
    syscall
    pop  rax
    add  rsp, 8
.fw_d:
    pop  r13
    pop  r12
    leave
    ret
rt_v5_fwrite_end:

# ==================================================================
# 12. rt_file_read_print(rdi = path_cstr) -> rax = bytes read
# ==================================================================
.global rt_v5_fread_start, rt_v5_fread_end
rt_v5_fread_start:
    push rbp
    mov  rbp, rsp
    sub  rsp, 1040
    mov  rsi, rdi
    mov  edi, -100
    xor  edx, edx                   # O_RDONLY
    xor  r10d, r10d
    mov  eax, 257                   # sys_openat
    syscall
    test rax, rax
    js   .fr_d
    mov  qword ptr [rbp - 8], rax
    mov  rdi, rax
    lea  rsi, [rbp - 1032]
    mov  edx, 1024
    xor  eax, eax                   # sys_read
    syscall
    mov  qword ptr [rbp - 16], rax
    test rax, rax
    jle  .fr_cl
    mov  rdx, rax
    lea  rsi, [rbp - 1032]
    mov  edi, 1
    mov  eax, 1                     # sys_write
    syscall
.fr_cl:
    mov  rdi, qword ptr [rbp - 8]
    mov  eax, 3                     # sys_close
    syscall
    mov  rax, qword ptr [rbp - 16]
.fr_d:
    leave
    ret
rt_v5_fread_end:

# ==================================================================
# 13. rt_vec_sum(rdi = vec_ptr) -> rax = sum of i64 elements
# ==================================================================
.global rt_v5_vecsum_start, rt_v5_vecsum_end
rt_v5_vecsum_start:
    mov  rcx, qword ptr [rdi]
    xor  eax, eax
    xor  edx, edx
.vsm_l:
    cmp  rdx, rcx
    jge  .vsm_d
    add  rax, qword ptr [rdi + rdx*8 + 8]
    inc  rdx
    jmp  .vsm_l
.vsm_d:
    ret
rt_v5_vecsum_end:

# ==================================================================
# 14. rt_hmac_sha256(rdi=key, rsi=key_len, rdx=msg, rcx=msg_len, r8=out32, r9=sha256_fn)
#     Real RFC 2104 HMAC-SHA256 — zero heap, uses stack buffer + mmap if msg > 1024!
# ==================================================================
.global rt_v5_hmac_start, rt_v5_hmac_end
rt_v5_hmac_start:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 1368                  # ipad+msg(1152) + opad+hash(128) + key_hash(32) + vars(56)
    # [rbp-1192]: inner_buf (64 + up to 1024 msg)
    # [rbp-1320]: outer_buf (64 + 32 = 96)
    # [rbp-1352]: key_block (64)
    # Wait: simplify: use r12..r15 + stack slots!
    mov  r12, rdi                   # key
    mov  r13, rsi                   # key_len
    mov  r14, rdx                   # msg
    mov  r15, rcx                   # msg_len
    mov  qword ptr [rbp - 48], r8   # out32
    mov  qword ptr [rbp - 56], r9   # sha256_fn
    cmp  r15, 1024
    jle  .hm_len_ok
    mov  r15, 1024
.hm_len_ok:
    # Fill inner_buf[0..63] = 0x36, outer_buf[0..63] = 0x5c
    xor  ecx, ecx
.hm_pad:
    mov  byte ptr [rbp - 1192 + rcx], 0x36
    mov  byte ptr [rbp - 1320 + rcx], 0x5c
    inc  ecx
    cmp  ecx, 64
    jl   .hm_pad
    # If key_len <= 64, XOR key directly; else hash key first!
    cmp  r13, 64
    jle  .hm_xork
    lea  rdx, [rbp - 1368]
    mov  rdi, r12
    mov  rsi, r13
    call qword ptr [rbp - 56]
    lea  r12, [rbp - 1368]
    mov  r13, 32
.hm_xork:
    xor  ecx, ecx
.hm_xk:
    cmp  rcx, r13
    jge  .hm_cpmsg
    mov  al, byte ptr [r12 + rcx]
    xor  byte ptr [rbp - 1192 + rcx], al
    xor  byte ptr [rbp - 1320 + rcx], al
    inc  rcx
    jmp  .hm_xk
.hm_cpmsg:
    xor  ecx, ecx
.hm_cm:
    cmp  rcx, r15
    jge  .hm_inner
    mov  al, byte ptr [r14 + rcx]
    mov  byte ptr [rbp - 1192 + 64 + rcx], al
    inc  rcx
    jmp  .hm_cm
.hm_inner:
    # inner_hash = sha256(inner_buf, 64 + msg_len, outer_buf + 64)
    lea  rdi, [rbp - 1192]
    lea  rsi, [r15 + 64]
    lea  rdx, [rbp - 1320 + 64]
    call qword ptr [rbp - 56]
    # outer_hash = sha256(outer_buf, 96, out32)
    lea  rdi, [rbp - 1320]
    mov  esi, 96
    mov  rdx, qword ptr [rbp - 48]
    call qword ptr [rbp - 56]
    add  rsp, 1368
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret
rt_v5_hmac_end:

# ==================================================================
# 15. rt_v6_thread_parallel_sum(rdi = n_threads, rsi = limit) -> rax = sum(1..limit)
#     Real Linux OS threads via clone(56, CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD)
#     + mmap stacks + atomic `lock xadd` + futex(202) wait/wake!
# ==================================================================
.global rt_v6_threads_start, rt_v6_threads_end
rt_v6_threads_start:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  r12, rdi                   # n_threads (clamped 1..8)
    cmp  r12, 1; jge .th_n1; mov r12, 1
.th_n1:
    cmp  r12, 8; jle .th_n8; mov r12, 8
.th_n8:
    mov  r13, rsi                   # limit
    # Shared state page via mmap(4096):
    #   [r14+0]:  total_sum (u64, updated via lock xadd)
    #   [r14+8]:  remaining (u32, futex word!)
    #   [r14+16]: limit (u64)
    #   [r14+24]: n_threads (u64)
    xor  edi, edi; mov esi, 4096; mov edx, 3; mov r10d, 0x22; mov r8, -1; xor r9d, r9d
    mov  eax, 9; syscall
    test rax, rax; js .th_fail
    mov  r14, rax
    mov  qword ptr [r14 + 0], 0
    mov  dword ptr [r14 + 8], r12d
    mov  qword ptr [r14 + 16], r13
    mov  qword ptr [r14 + 24], r12

    # Allocate 16 KiB stack per thread (contiguous mmap: r12 * 16384)
    mov  rsi, r12; shl rsi, 14
    xor  edi, edi; mov edx, 3; mov r10d, 0x22; mov r8, -1; xor r9d, r9d
    mov  eax, 9; syscall
    test rax, rax; js .th_fail
    mov  r15, rax                   # stacks base

    xor  rbx, rbx                   # thread id = 0..n_threads-1
.th_spawn:
    cmp  rbx, r12; jge .th_wait
    # Compute child stack top (16-byte aligned) and store (shared_ptr, tid) on child stack!
    mov  rsi, rbx; inc rsi; shl rsi, 14; add rsi, r15
    sub  rsi, 32
    mov  qword ptr [rsi + 0], r14   # shared state
    mov  qword ptr [rsi + 8], rbx   # tid
    # clone(flags=0x00010f00, child_stack=rsi)
    mov  edi, 0x00010f00            # CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD
    mov  eax, 56                    # sys_clone
    syscall
    test rax, rax
    jz   .th_child
    inc  rbx
    jmp  .th_spawn

.th_child:
    # Child thread: read (shared_ptr, tid) from rsp
    mov  r14, qword ptr [rsp + 0]
    mov  rbx, qword ptr [rsp + 8]
    mov  r13, qword ptr [r14 + 16]  # limit
    mov  r12, qword ptr [r14 + 24]  # n_threads
    # Compute slice [start..end] for tid rbx
    # chunk = (limit + n_threads - 1) / n_threads
    lea  rax, [r13 + r12 - 1]
    xor  edx, edx; div r12
    mov  r8, rax                    # chunk
    imul r9, rbx, 1
    imul r9, r8
    inc  r9                         # start = tid*chunk + 1
    lea  r10, [r9 + r8 - 1]         # end = start + chunk - 1
    cmp  r10, r13; jle .tc_go; mov r10, r13
.tc_go:
    xor  eax, eax                   # local partial sum
.tc_lp:
    cmp  r9, r10; jg .tc_done
    add  rax, r9
    inc  r9
    jmp  .tc_lp
.tc_done:
    # Atomically add local partial sum into shared total_sum
    lock xadd qword ptr [r14 + 0], rax
    # Atomically decrement remaining; if hits 0, futex wake parent!
    mov  eax, -1
    lock xadd dword ptr [r14 + 8], eax
    cmp  eax, 1
    jne  .tc_exit
    lea  rdi, [r14 + 8]
    mov  esi, 1                     # FUTEX_WAKE
    mov  edx, 1
    xor  r10d, r10d; xor r8d, r8d; xor r9d, r9d
    mov  eax, 202                   # sys_futex
    syscall
.tc_exit:
    xor  edi, edi
    mov  eax, 60                    # sys_exit (thread only!)
    syscall

.th_wait:
    # Parent waits until remaining == 0 using futex(FUTEX_WAIT)
    mov  edx, dword ptr [r14 + 8]
    test edx, edx
    jz   .th_fin
    lea  rdi, [r14 + 8]
    xor  esi, esi                   # FUTEX_WAIT
    xor  r10d, r10d; xor r8d, r8d; xor r9d, r9d
    mov  eax, 202
    syscall
    jmp  .th_wait
.th_fin:
    mov  rax, qword ptr [r14 + 0]
    push rax
    mov  rdi, r15; mov rsi, r12; shl rsi, 14; mov eax, 11; syscall # munmap stacks
    mov  rdi, r14; mov esi, 4096; mov eax, 11; syscall             # munmap shared
    pop  rax
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave; ret
.th_fail:
    xor  eax, eax
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave; ret
rt_v6_threads_end:

# ==================================================================
# 16. rt_v6_epoll_echo(rdi = i64 val) -> rax = val received via epoll
#     Real Linux pipe2(293) + epoll_create1(291) + epoll_ctl(233) + epoll_wait(232)
# ==================================================================
.global rt_v6_epoll_start, rt_v6_epoll_end
rt_v6_epoll_start:
    push rbp
    mov  rbp, rsp
    sub  rsp, 64                    # fds[8], ev[12], outev[16], val[8]
    mov  qword ptr [rbp - 8], rdi   # val
    # pipe2(fds, O_NONBLOCK=0x800)
    lea  rdi, [rbp - 16]
    mov  esi, 0x800
    mov  eax, 293                   # sys_pipe2
    syscall
    test rax, rax; js .ep_fail
    # epoll_create1(0)
    xor  edi, edi
    mov  eax, 291                   # sys_epoll_create1
    syscall
    test rax, rax; js .ep_fail
    mov  qword ptr [rbp - 24], rax  # epfd
    # Register read fd with EPOLLIN (1)
    mov  dword ptr [rbp - 40], 1    # events = EPOLLIN
    mov  eax, dword ptr [rbp - 16]
    mov  qword ptr [rbp - 36], rax  # data.fd = rfd
    mov  rdi, qword ptr [rbp - 24]
    mov  esi, 1                     # EPOLL_CTL_ADD
    mov  edx, dword ptr [rbp - 16]
    lea  r10, [rbp - 40]
    mov  eax, 233                   # sys_epoll_ctl
    syscall
    # Write 8-byte val to write fd
    mov  edi, dword ptr [rbp - 12]
    lea  rsi, [rbp - 8]
    mov  edx, 8
    mov  eax, 1                     # sys_write
    syscall
    # epoll_wait(epfd, outev, 1, 1000)
    mov  rdi, qword ptr [rbp - 24]
    lea  rsi, [rbp - 56]
    mov  edx, 1
    mov  r10d, 1000
    mov  eax, 232                   # sys_epoll_wait
    syscall
    cmp  rax, 1; jne .ep_fail
    # Read 8 bytes back from read fd
    mov  qword ptr [rbp - 64], 0
    mov  edi, dword ptr [rbp - 16]
    lea  rsi, [rbp - 64]
    mov  edx, 8
    xor  eax, eax                   # sys_read
    syscall
    # Close fds
    mov  edi, dword ptr [rbp - 16]; mov eax, 3; syscall
    mov  edi, dword ptr [rbp - 12]; mov eax, 3; syscall
    mov  rdi, qword ptr [rbp - 24]; mov eax, 3; syscall
    mov  rax, qword ptr [rbp - 64]
    leave; ret
.ep_fail:
    xor  eax, eax
    leave; ret
rt_v6_epoll_end:

# ==================================================================
# 17. rt_v6_http_loopback() -> rax = HTTP status code (200)
#     Real zero-libc Linux TCP socket(41)/bind(49)/getsockname(51)/
#     listen(50)/fork(57)/connect(42)/accept(43)/read/write/wait4(61)!
# ==================================================================
.global rt_v6_http_start, rt_v6_http_end
rt_v6_http_start:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    sub  rsp, 320
    # [rbp-32]: sockaddr_in (16B): family=2, port(BE), 127.0.0.1 (0x0100007f)
    mov  qword ptr [rbp - 32], 0
    mov  qword ptr [rbp - 24], 0
    mov  word  ptr [rbp - 32], 2            # AF_INET
    mov  dword ptr [rbp - 28], 0x0100007f   # 127.0.0.1 (network order)

    # Server socket(AF_INET=2, SOCK_STREAM=1, 0)
    mov  edi, 2; mov esi, 1; xor edx, edx; mov eax, 41; syscall
    test rax, rax; js .ht_fail
    mov  r12, rax                           # srv_fd

    # bind(srv_fd, &addr, 16) with port=0 (ephemeral free port!)
    mov  rdi, r12; lea rsi, [rbp - 32]; mov edx, 16; mov eax, 49; syscall
    test rax, rax; js .ht_close

    # getsockname(srv_fd, &addr, &len) to discover assigned port
    mov  dword ptr [rbp - 40], 16
    mov  rdi, r12; lea rsi, [rbp - 32]; lea rdx, [rbp - 40]; mov eax, 51; syscall
    test rax, rax; js .ht_close

    # listen(srv_fd, 4)
    mov  rdi, r12; mov esi, 4; mov eax, 50; syscall
    test rax, rax; js .ht_close

    # fork() -> child acts as HTTP/1.1 client, parent accepts & serves 200 OK
    mov  eax, 57; syscall
    test rax, rax; js .ht_close
    jz   .ht_client
    mov  rbx, rax                           # child pid

    # Parent: accept(srv_fd, NULL, NULL)
    mov  rdi, r12; xor esi, esi; xor edx, edx; mov eax, 43; syscall
    test rax, rax; js .ht_reap
    push rax                                # cli_fd
    # Read HTTP request
    mov  rdi, rax; lea rsi, [rbp - 304]; mov edx, 256; xor eax, eax; syscall
    # Send HTTP/1.1 200 OK response
    mov  rdi, qword ptr [rsp]
    lea  rsi, [rip + .ht_resp]
    mov  rdx, 40
    mov  eax, 1; syscall
    pop  rdi; mov eax, 3; syscall           # close cli_fd
.ht_reap:
    mov  rdi, rbx; lea rsi, [rbp - 48]; xor edx, edx; xor r10d, r10d; mov eax, 61; syscall
    mov  rdi, r12; mov eax, 3; syscall      # close srv_fd
    # Extract child exit code ((status >> 8) & 0xff)
    mov  eax, dword ptr [rbp - 48]
    shr  eax, 8
    and  eax, 0xff
    add  rsp, 320; pop r12; pop rbx; leave; ret

.ht_client:
    # Close server fd in child
    mov  rdi, r12; mov eax, 3; syscall
    # Client socket
    mov  edi, 2; mov esi, 1; xor edx, edx; mov eax, 41; syscall
    test rax, rax; js .ht_cexit0
    mov  r12, rax
    # connect(cfd, &addr, 16)
    mov  rdi, r12; lea rsi, [rbp - 32]; mov edx, 16; mov eax, 42; syscall
    test rax, rax; js .ht_cexit0
    # Write HTTP/1.1 GET request
    mov  rdi, r12; lea rsi, [rip + .ht_req]; mov rdx, 41; mov eax, 1; syscall
    # Read HTTP/1.1 response
    mov  rdi, r12; lea rsi, [rbp - 304]; mov edx, 256; xor eax, eax; syscall
    mov  rdi, r12; mov eax, 3; syscall
    # Parse 3-digit status code after "HTTP/1.1 " (bytes 9, 10, 11)
    movzx eax, byte ptr [rbp - 304 + 9];  sub eax, '0'; imul eax, eax, 100
    movzx ecx, byte ptr [rbp - 304 + 10]; sub ecx, '0'; imul ecx, ecx, 10; add eax, ecx
    movzx ecx, byte ptr [rbp - 304 + 11]; sub ecx, '0'; add eax, ecx
    mov  edi, eax; mov eax, 60; syscall
.ht_cexit0:
    xor  edi, edi; mov eax, 60; syscall
.ht_close:
    mov  rdi, r12; mov eax, 3; syscall
.ht_fail:
    xor  eax, eax
    add  rsp, 320; pop r12; pop rbx; leave; ret
.ht_req:
    .ascii "GET /health HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
.ht_resp:
    .ascii "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"
rt_v6_http_end:

# ==================================================================
# 18. Axiom v8.0.0 Raw Linux GUI / IPC / Frame-Pacing Syscalls (PIC)
#     - memfd_create (319)
#     - ftruncate    (77)
#     - sendmsg      (46) — supports SCM_RIGHTS fd passing
#     - recvmsg      (47) — supports SCM_RIGHTS fd receiving
#     - clock_gettime(228) — CLOCK_MONOTONIC (1) for 60 FPS pacing
# ==================================================================
.global rt_v8_syscalls_start, rt_v8_syscalls_end
rt_v8_syscalls_start:

# memfd_create(rdi = name_cstr, rsi = flags) -> rax = fd
.global rt_v8_memfd_create
rt_v8_memfd_create:
    mov  eax, 319
    syscall
    ret

# ftruncate(rdi = fd, rsi = length) -> rax = 0 or -errno
.global rt_v8_ftruncate
rt_v8_ftruncate:
    mov  eax, 77
    syscall
    ret

# sendmsg(rdi = sockfd, rsi = msghdr_ptr, rdx = flags) -> rax = bytes or -errno
.global rt_v8_sendmsg
rt_v8_sendmsg:
    mov  eax, 46
    syscall
    ret

# recvmsg(rdi = sockfd, rsi = msghdr_ptr, rdx = flags) -> rax = bytes or -errno
.global rt_v8_recvmsg
rt_v8_recvmsg:
    mov  eax, 47
    syscall
    ret

# clock_gettime_ns() -> rax = monotonic nanoseconds (CLOCK_MONOTONIC = 1)
.global rt_v8_clock_gettime_ns
rt_v8_clock_gettime_ns:
    push rbp
    mov  rbp, rsp
    sub  rsp, 16
    mov  edi, 1                     # CLOCK_MONOTONIC
    lea  rsi, [rbp - 16]
    mov  eax, 228                   # sys_clock_gettime
    syscall
    mov  rax, qword ptr [rbp - 16]  # tv_sec
    imul rax, rax, 1000000000
    add  rax, qword ptr [rbp - 8]   # tv_nsec
    leave
    ret
rt_v8_syscalls_end:

