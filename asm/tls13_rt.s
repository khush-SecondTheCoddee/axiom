.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v7.0.0 — Zero-Libc PIC x86-64 TLS 1.3 Crypto & X.509 DER Blob
# Contains:
#   - FIPS 197 AES-128 (exact S-box, MixColumns, 10-round key schedule)
#   - NIST SP 800-38D GF(2^128) GHASH & AES-128-GCM AEAD (seal + open)
#     with branchless constant-time 16-byte tag verification
#   - RFC 8446 §7.1 HKDF-Expand-Label (over HMAC-SHA256)
#   - RFC 8446 §5.2 TLS 1.3 TLSCiphertext record framing (seal/open/tamper-reject)
#   - RFC 5280 ASN.1 DER X.509 v3 certificate TLV parser & CN verifier
#
# Single PIC entry:
#   rt_v7_tls13_start(rdi = op, rsi = sha256_fn, rdx = hmac_fn) -> rax
#     op = 0: aes128_gcm_self_test() -> 1 (FIPS 197 + NIST TC2 + NIST TC4 + 1-bit tamper reject)
#     op = 1: tls13_record_roundtrip() -> 200 (HKDF-Expand-Label + RFC 8446 record + tamper reject)
#     op = 2: x509_der_verify() -> 3 (parses real OpenSSL EC P-256 DER X.509 v3 cert, CN="axiom.local", rejects truncated DER)
# ------------------------------------------------------------------

.text

.global rt_v7_tls13_start, rt_v7_tls13_end
rt_v7_tls13_start:
    cmp  edi, 0
    je   .t13_op0
    cmp  edi, 1
    je   .t13_op1
    cmp  edi, 2
    je   .t13_op2
    xor  eax, eax
    ret
.t13_op0:
    jmp  t13_aes_gcm_self_test
.t13_op1:
    mov  rdi, rsi                   # sha256_fn
    mov  rsi, rdx                   # hmac_fn
    jmp  t13_record_roundtrip
.t13_op2:
    jmp  t13_x509_verify

# ------------------------------------------------------------------
# Helpers: mem_zero16, ct_eq(rdi, rsi, rdx) -> eax = 1/0 (branchless!)
# ------------------------------------------------------------------
t13_ct_eq:                          # rdi=a, rsi=b, rdx=len -> rax=1 if equal
    xor  eax, eax
    xor  ecx, ecx
.cteq_l:
    cmp  rcx, rdx
    jge  .cteq_d
    movzx r8d, byte ptr [rdi + rcx]
    movzx r9d, byte ptr [rsi + rcx]
    xor  r8d, r9d
    or   eax, r8d
    inc  rcx
    jmp  .cteq_l
.cteq_d:
    test eax, eax
    setz al
    movzx eax, al
    ret

t13_copy:                           # rdi=dst, rsi=src, rdx=len
    xor  ecx, ecx
.tcp_l:
    cmp  rcx, rdx
    jge  .tcp_d
    mov  al, byte ptr [rsi + rcx]
    mov  byte ptr [rdi + rcx], al
    inc  rcx
    jmp  .tcp_l
.tcp_d:
    ret

t13_zero:                           # rdi=dst, rsi=len
    xor  ecx, ecx
.tz_l:
    cmp  rcx, rsi
    jge  .tz_d
    mov  byte ptr [rdi + rcx], 0
    inc  rcx
    jmp  .tz_l
.tz_d:
    ret

# ------------------------------------------------------------------
# FIPS 197 AES-128 Key Expansion: t13_aes_keyexp(rdi=key16, rsi=rk176)
# ------------------------------------------------------------------
t13_aes_keyexp:
    push rbx
    push r12
    push r13
    mov  r12, rsi                   # rk176
    lea  rbx, [rip + t13_sbox]
    lea  r13, [rip + t13_rcon]
    # Copy initial 16 bytes
    mov  rdx, 16
    xchg rdi, rsi
    call t13_copy
    # Generate words 4..43 (bytes 16..175)
    mov  ecx, 16
.ake_l:
    cmp  ecx, 176
    jge  .ake_d
    movzx r8d,  byte ptr [r12 + rcx - 4]
    movzx r9d,  byte ptr [r12 + rcx - 3]
    movzx r10d, byte ptr [r12 + rcx - 2]
    movzx r11d, byte ptr [r12 + rcx - 1]
    mov  eax, ecx
    and  eax, 15
    jnz  .ake_xor
    # RotWord + SubWord + Rcon[ecx/16 - 1]
    mov  eax, r8d                   # save t0
    movzx r8d,  byte ptr [rbx + r9]
    movzx r9d,  byte ptr [rbx + r10]
    movzx r10d, byte ptr [rbx + r11]
    movzx r11d, byte ptr [rbx + rax]
    mov  eax, ecx
    shr  eax, 4
    dec  eax
    xor  r8b, byte ptr [r13 + rax]
.ake_xor:
    xor  r8b,  byte ptr [r12 + rcx - 16]
    xor  r9b,  byte ptr [r12 + rcx - 15]
    xor  r10b, byte ptr [r12 + rcx - 14]
    xor  r11b, byte ptr [r12 + rcx - 13]
    mov  byte ptr [r12 + rcx + 0], r8b
    mov  byte ptr [r12 + rcx + 1], r9b
    mov  byte ptr [r12 + rcx + 2], r10b
    mov  byte ptr [r12 + rcx + 3], r11b
    add  ecx, 4
    jmp  .ake_l
.ake_d:
    pop  r13
    pop  r12
    pop  rbx
    ret

# xtime(al) -> al in GF(2^8) mod 0x11b
t13_xtime:
    movzx eax, dil
    add  eax, eax
    test eax, 0x100
    jz   .xt_d
    xor  eax, 0x11b
.xt_d:
    ret

# ------------------------------------------------------------------
# FIPS 197 AES-128 Block Encrypt: t13_aes_enc(rdi=in16, rsi=rk176, rdx=out16)
# ------------------------------------------------------------------
t13_aes_enc:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 40                    # state[16] at [rbp-56], tmp[16] at [rbp-72]
    mov  r12, rsi                   # rk176
    mov  r13, rdx                   # out16
    lea  rbx, [rip + t13_sbox]
    # AddRoundKey(0)
    xor  ecx, ecx
.ae_ark0:
    cmp  ecx, 16
    jge  .ae_rounds
    mov  al, byte ptr [rdi + rcx]
    xor  al, byte ptr [r12 + rcx]
    mov  byte ptr [rbp - 56 + rcx], al
    inc  ecx
    jmp  .ae_ark0

.ae_rounds:
    mov  r14d, 1                    # round = 1..9
.ae_rl:
    cmp  r14d, 10
    jge  .ae_final
    # SubBytes -> tmp with ShiftRows permutation!
    # state[col*4 + row]: ShiftRows puts src[(col+row)%4 * 4 + row] into dst[col*4 + row]
    xor  ecx, ecx
.ae_sr:
    movzx eax, byte ptr [rbp - 56 + rcx]
    mov  al, byte ptr [rbx + rax]
    mov  byte ptr [rbp - 72 + rcx], al
    inc  ecx
    cmp  ecx, 16
    jl   .ae_sr
    # ShiftRows in-place from tmp[rbp-72] -> state[rbp-56]
    # col 0..3:
    mov  al, [rbp-72+0];  mov [rbp-56+0], al
    mov  al, [rbp-72+5];  mov [rbp-56+1], al
    mov  al, [rbp-72+10]; mov [rbp-56+2], al
    mov  al, [rbp-72+15]; mov [rbp-56+3], al
    mov  al, [rbp-72+4];  mov [rbp-56+4], al
    mov  al, [rbp-72+9];  mov [rbp-56+5], al
    mov  al, [rbp-72+14]; mov [rbp-56+6], al
    mov  al, [rbp-72+3];  mov [rbp-56+7], al
    mov  al, [rbp-72+8];  mov [rbp-56+8], al
    mov  al, [rbp-72+13]; mov [rbp-56+9], al
    mov  al, [rbp-72+2];  mov [rbp-56+10], al
    mov  al, [rbp-72+7];  mov [rbp-56+11], al
    mov  al, [rbp-72+12]; mov [rbp-56+12], al
    mov  al, [rbp-72+1];  mov [rbp-56+13], al
    mov  al, [rbp-72+6];  mov [rbp-56+14], al
    mov  al, [rbp-72+11]; mov [rbp-56+15], al
    # MixColumns on each of 4 columns
    xor  r15d, r15d
.ae_mc:
    cmp  r15d, 16
    jge  .ae_ark
    movzx r8d,  byte ptr [rbp - 56 + r15 + 0] # a0
    movzx r9d,  byte ptr [rbp - 56 + r15 + 1] # a1
    movzx r10d, byte ptr [rbp - 56 + r15 + 2] # a2
    movzx r11d, byte ptr [rbp - 56 + r15 + 3] # a3
    # t = a0 ^ a1 ^ a2 ^ a3
    mov  ecx, r8d
    xor  ecx, r9d
    xor  ecx, r10d
    xor  ecx, r11d
    push rcx                        # save t
    # b0 = a0 ^ t ^ xtime(a0 ^ a1)
    mov  edi, r8d; xor edi, r9d; call t13_xtime
    mov  ecx, eax; xor ecx, r8d; xor ecx, dword ptr [rsp]
    mov  byte ptr [rbp - 72 + r15 + 0], cl
    # b1 = a1 ^ t ^ xtime(a1 ^ a2)
    mov  edi, r9d; xor edi, r10d; call t13_xtime
    mov  ecx, eax; xor ecx, r9d; xor ecx, dword ptr [rsp]
    mov  byte ptr [rbp - 72 + r15 + 1], cl
    # b2 = a2 ^ t ^ xtime(a2 ^ a3)
    mov  edi, r10d; xor edi, r11d; call t13_xtime
    mov  ecx, eax; xor ecx, r10d; xor ecx, dword ptr [rsp]
    mov  byte ptr [rbp - 72 + r15 + 2], cl
    # b3 = a3 ^ t ^ xtime(a3 ^ a0)
    mov  edi, r11d; xor edi, r8d; call t13_xtime
    mov  ecx, eax; xor ecx, r11d; xor ecx, dword ptr [rsp]
    mov  byte ptr [rbp - 72 + r15 + 3], cl
    pop  rcx
    # copy column back to state
    mov  eax, dword ptr [rbp - 72 + r15]
    mov  dword ptr [rbp - 56 + r15], eax
    add  r15d, 4
    jmp  .ae_mc
.ae_ark:
    mov  edx, r14d
    shl  edx, 4
    xor  ecx, ecx
.ae_ark_l:
    cmp  ecx, 16
    jge  .ae_rn
    mov  eax, edx
    add  eax, ecx
    mov  al, byte ptr [r12 + rax]
    xor  byte ptr [rbp - 56 + rcx], al
    inc  ecx
    jmp  .ae_ark_l
.ae_rn:
    inc  r14d
    jmp  .ae_rl

.ae_final:
    # SubBytes -> tmp
    xor  ecx, ecx
.ae_fsb:
    movzx eax, byte ptr [rbp - 56 + rcx]
    mov  al, byte ptr [rbx + rax]
    mov  byte ptr [rbp - 72 + rcx], al
    inc  ecx
    cmp  ecx, 16
    jl   .ae_fsb
    # ShiftRows -> state
    mov  al, [rbp-72+0];  mov [rbp-56+0], al
    mov  al, [rbp-72+5];  mov [rbp-56+1], al
    mov  al, [rbp-72+10]; mov [rbp-56+2], al
    mov  al, [rbp-72+15]; mov [rbp-56+3], al
    mov  al, [rbp-72+4];  mov [rbp-56+4], al
    mov  al, [rbp-72+9];  mov [rbp-56+5], al
    mov  al, [rbp-72+14]; mov [rbp-56+6], al
    mov  al, [rbp-72+3];  mov [rbp-56+7], al
    mov  al, [rbp-72+8];  mov [rbp-56+8], al
    mov  al, [rbp-72+13]; mov [rbp-56+9], al
    mov  al, [rbp-72+2];  mov [rbp-56+10], al
    mov  al, [rbp-72+7];  mov [rbp-56+11], al
    mov  al, [rbp-72+12]; mov [rbp-56+12], al
    mov  al, [rbp-72+1];  mov [rbp-56+13], al
    mov  al, [rbp-72+6];  mov [rbp-56+14], al
    mov  al, [rbp-72+11]; mov [rbp-56+15], al
    # AddRoundKey(10) -> out16
    xor  ecx, ecx
.ae_fark:
    cmp  ecx, 16
    jge  .ae_done
    mov  al, byte ptr [rbp - 56 + rcx]
    xor  al, byte ptr [r12 + 160 + rcx]
    mov  byte ptr [r13 + rcx], al
    inc  ecx
    jmp  .ae_fark
.ae_done:
    add  rsp, 40
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret

# ------------------------------------------------------------------
# NIST SP 800-38D §6.3 GF(2^128) multiplication:
#   t13_gf128_mul(rdi = X16, rsi = Y16, rdx = out16)
# ------------------------------------------------------------------
t13_gf128_mul:
    push rbp
    mov  rbp, rsp
    sub  rsp, 48                    # Z[16] at [rbp-16], V[16] at [rbp-32], X[16] at [rbp-48]
    push rbx
    push r12
    push r13
    mov  rbx, rdx                   # out16
    mov  r12, rsi                   # Y16
    # Z = 0, V = Y16, X = X16
    lea  r13, [rbp - 48]
    push rdi
    mov  rsi, rdi; mov rdi, r13; mov edx, 16; call t13_copy
    pop  rdi
    lea  rdi, [rbp - 32]; mov rsi, r12; mov edx, 16; call t13_copy
    lea  rdi, [rbp - 16]; mov esi, 16; call t13_zero

    xor  ecx, ecx                   # bit index 0..127
.gm_bl:
    cmp  ecx, 128
    jge  .gm_done
    # Test bit ecx of X (MSB-first within each byte)
    mov  eax, ecx
    shr  eax, 3
    movzx r8d, byte ptr [rbp - 48 + rax]
    mov  r9d, ecx
    and  r9d, 7
    mov  r10d, 7
    sub  r10d, r9d
    bt   r8d, r10d
    jnc  .gm_shift
    # Z ^= V
    xor  eax, eax
.gm_xz:
    mov  dl, byte ptr [rbp - 32 + rax]
    xor  byte ptr [rbp - 16 + rax], dl
    inc  eax
    cmp  eax, 16
    jl   .gm_xz
.gm_shift:
    # lsb = V[15] & 1
    movzx r8d, byte ptr [rbp - 32 + 15]
    and  r8d, 1
    # Right-shift V by 1 bit (big-endian bytes 15 down to 0)
    mov  eax, 15
.gm_rs:
    movzx edx, byte ptr [rbp - 32 + rax]
    shr  edx, 1
    test eax, eax
    jz   .gm_rs_s
    movzx r9d, byte ptr [rbp - 32 + rax - 1]
    and  r9d, 1
    shl  r9d, 7
    or   edx, r9d
.gm_rs_s:
    mov  byte ptr [rbp - 32 + rax], dl
    dec  eax
    jns  .gm_rs
    test r8d, r8d
    jz   .gm_n
    xor  byte ptr [rbp - 32 + 0], 0xe1
.gm_n:
    inc  ecx
    jmp  .gm_bl
.gm_done:
    mov  rdi, rbx; lea rsi, [rbp - 16]; mov edx, 16; call t13_copy
    pop  r13
    pop  r12
    pop  rbx
    leave
    ret

# ------------------------------------------------------------------
# GHASH(H16=rdi, aad=rsi, aad_len=rdx, ct=rcx, ct_len=r8, out16=r9)
# ------------------------------------------------------------------
t13_ghash:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 72                    # Y[16]=[rbp-56], blk[16]=[rbp-72], H16=[rbp-88], vars
    mov  qword ptr [rbp - 80], rdi  # H16
    mov  qword ptr [rbp - 88], rsi  # aad
    mov  qword ptr [rbp - 96], rdx  # aad_len
    mov  qword ptr [rbp - 104], rcx # ct
    mov  qword ptr [rbp - 112], r8  # ct_len
    mov  r15, r9                    # out16
    lea  rdi, [rbp - 56]; mov esi, 16; call t13_zero

    # Absorb AAD blocks
    xor  r12, r12
.gh_a:
    cmp  r12, qword ptr [rbp - 96]
    jge  .gh_c_init
    lea  rdi, [rbp - 72]; mov esi, 16; call t13_zero
    mov  r13, qword ptr [rbp - 96]; sub r13, r12
    cmp  r13, 16; jle .gh_ac
    mov  r13, 16
.gh_ac:
    lea  rdi, [rbp - 72]
    mov  rsi, qword ptr [rbp - 88]; add rsi, r12
    mov  rdx, r13; call t13_copy
    xor  eax, eax
.gh_ax:
    mov  dl, byte ptr [rbp - 72 + rax]
    xor  byte ptr [rbp - 56 + rax], dl
    inc  eax; cmp eax, 16; jl .gh_ax
    lea  rdi, [rbp - 56]; mov rsi, qword ptr [rbp - 80]; lea rdx, [rbp - 56]; call t13_gf128_mul
    add  r12, 16
    jmp  .gh_a

.gh_c_init:
    xor  r12, r12
.gh_c:
    cmp  r12, qword ptr [rbp - 112]
    jge  .gh_len
    lea  rdi, [rbp - 72]; mov esi, 16; call t13_zero
    mov  r13, qword ptr [rbp - 112]; sub r13, r12
    cmp  r13, 16; jle .gh_cc
    mov  r13, 16
.gh_cc:
    lea  rdi, [rbp - 72]
    mov  rsi, qword ptr [rbp - 104]; add rsi, r12
    mov  rdx, r13; call t13_copy
    xor  eax, eax
.gh_cx:
    mov  dl, byte ptr [rbp - 72 + rax]
    xor  byte ptr [rbp - 56 + rax], dl
    inc  eax; cmp eax, 16; jl .gh_cx
    lea  rdi, [rbp - 56]; mov rsi, qword ptr [rbp - 80]; lea rdx, [rbp - 56]; call t13_gf128_mul
    add  r12, 16
    jmp  .gh_c

.gh_len:
    # Final block: be64(aad_len * 8) || be64(ct_len * 8)
    mov  rax, qword ptr [rbp - 96];  shl rax, 3; bswap rax
    mov  qword ptr [rbp - 72], rax
    mov  rax, qword ptr [rbp - 112]; shl rax, 3; bswap rax
    mov  qword ptr [rbp - 64], rax
    xor  eax, eax
.gh_lx:
    mov  dl, byte ptr [rbp - 72 + rax]
    xor  byte ptr [rbp - 56 + rax], dl
    inc  eax; cmp eax, 16; jl .gh_lx
    lea  rdi, [rbp - 56]; mov rsi, qword ptr [rbp - 80]; mov rdx, r15; call t13_gf128_mul
    add  rsp, 72
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret

# ------------------------------------------------------------------
# AES-128-GCM Seal:
#   t13_gcm_seal(rdi=params_ptr)
#     params layout (8*8 = 64B):
#       +0: key16, +8: iv12, +16: aad, +24: aad_len,
#       +32: pt, +40: len, +48: ct, +56: tag16
# ------------------------------------------------------------------
t13_gcm_seal:
    push rbp
    mov  rbp, rsp
    push rbx; push r12; push r13; push r14; push r15
    sub  rsp, 280                   # rk[176]=[rbp-216], H[16]=[rbp-232], J0[16]=[rbp-248], ctr[16]=[rbp-264], enc[16]=[rbp-280], S[16]=[rbp-296], tmp[16]=[rbp-312]
    mov  rbx, rdi                   # params ptr
    # rk = key_expand(key16)
    mov  rdi, qword ptr [rbx + 0]
    lea  rsi, [rbp - 216]
    call t13_aes_keyexp
    # H = AES_K(0^128)
    lea  rdi, [rbp - 312]; mov esi, 16; call t13_zero
    lea  rdi, [rbp - 312]; lea rsi, [rbp - 216]; lea rdx, [rbp - 232]; call t13_aes_enc
    # J0 = iv12 || 0x00000001
    lea  rdi, [rbp - 248]; mov rsi, qword ptr [rbx + 8]; mov edx, 12; call t13_copy
    mov  byte ptr [rbp - 248 + 12], 0
    mov  byte ptr [rbp - 248 + 13], 0
    mov  byte ptr [rbp - 248 + 14], 0
    mov  byte ptr [rbp - 248 + 15], 1
    # ctr = inc32(J0)
    lea  rdi, [rbp - 264]; lea rsi, [rbp - 248]; mov edx, 16; call t13_copy
    mov  r12, qword ptr [rbx + 32]  # pt
    mov  r13, qword ptr [rbx + 48]  # ct
    mov  r14, qword ptr [rbx + 40]  # len
    xor  r15, r15                   # pos
.gs_enc_l:
    cmp  r15, r14
    jge  .gs_tag
    # inc32(ctr) (big-endian last 4 bytes)
    mov  eax, dword ptr [rbp - 264 + 12]
    bswap eax
    inc  eax
    bswap eax
    mov  dword ptr [rbp - 264 + 12], eax
    lea  rdi, [rbp - 264]; lea rsi, [rbp - 216]; lea rdx, [rbp - 280]; call t13_aes_enc
    xor  ecx, ecx
.gs_xb:
    cmp  ecx, 16; jge .gs_xn
    lea  rax, [r15 + rcx]
    cmp  rax, r14; jge .gs_xn
    mov  dl, byte ptr [r12 + rax]
    xor  dl, byte ptr [rbp - 280 + rcx]
    mov  byte ptr [r13 + rax], dl
    inc  ecx; jmp .gs_xb
.gs_xn:
    add  r15, 16
    jmp  .gs_enc_l
.gs_tag:
    # S = GHASH(H, aad, aad_len, ct, len)
    lea  rdi, [rbp - 232]
    mov  rsi, qword ptr [rbx + 16]
    mov  rdx, qword ptr [rbx + 24]
    mov  rcx, qword ptr [rbx + 48]
    mov  r8,  qword ptr [rbx + 40]
    lea  r9,  [rbp - 296]
    call t13_ghash
    # enc = AES_K(J0); tag = S ^ enc
    lea  rdi, [rbp - 248]; lea rsi, [rbp - 216]; lea rdx, [rbp - 280]; call t13_aes_enc
    mov  rdx, qword ptr [rbx + 56]
    xor  ecx, ecx
.gs_tl:
    mov  al, byte ptr [rbp - 296 + rcx]
    xor  al, byte ptr [rbp - 280 + rcx]
    mov  byte ptr [rdx + rcx], al
    inc  ecx; cmp ecx, 16; jl .gs_tl
    add  rsp, 280
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret

# ------------------------------------------------------------------
# AES-128-GCM Open (verifies tag BEFORE decrypting using branchless ct_eq!):
#   t13_gcm_open(rdi=params_ptr) -> rax = 1 if tag valid & decrypted, 0 if tampered!
#     params layout (8*8 = 64B):
#       +0: key16, +8: iv12, +16: aad, +24: aad_len,
#       +32: ct, +40: len, +48: pt_out, +56: expected_tag16
# ------------------------------------------------------------------
t13_gcm_open:
    push rbp
    mov  rbp, rsp
    push rbx; push r12; push r13; push r14; push r15
    sub  rsp, 296
    mov  rbx, rdi
    mov  rdi, qword ptr [rbx + 0]; lea rsi, [rbp - 216]; call t13_aes_keyexp
    lea  rdi, [rbp - 312]; mov esi, 16; call t13_zero
    lea  rdi, [rbp - 312]; lea rsi, [rbp - 216]; lea rdx, [rbp - 232]; call t13_aes_enc
    lea  rdi, [rbp - 248]; mov rsi, qword ptr [rbx + 8]; mov edx, 12; call t13_copy
    mov  dword ptr [rbp - 248 + 12], 0x01000000 # big-endian 1
    # S = GHASH(H, aad, aad_len, ct, len)
    lea  rdi, [rbp - 232]
    mov  rsi, qword ptr [rbx + 16]
    mov  rdx, qword ptr [rbx + 24]
    mov  rcx, qword ptr [rbx + 32]  # ct
    mov  r8,  qword ptr [rbx + 40]
    lea  r9,  [rbp - 296]
    call t13_ghash
    # enc = AES_K(J0); computed_tag = S ^ enc
    lea  rdi, [rbp - 248]; lea rsi, [rbp - 216]; lea rdx, [rbp - 280]; call t13_aes_enc
    xor  ecx, ecx
.go_tl:
    mov  al, byte ptr [rbp - 296 + rcx]
    xor  byte ptr [rbp - 280 + rcx], al
    inc  ecx; cmp ecx, 16; jl .go_tl
    # Branchless constant-time tag verify!
    lea  rdi, [rbp - 280]
    mov  rsi, qword ptr [rbx + 56]
    mov  edx, 16
    call t13_ct_eq
    test eax, eax
    jz   .go_fail
    # Tag verified! Decrypt with GCTR(K, inc32(J0), ct) -> pt_out
    lea  rdi, [rbp - 264]; lea rsi, [rbp - 248]; mov edx, 16; call t13_copy
    mov  r12, qword ptr [rbx + 32]  # ct
    mov  r13, qword ptr [rbx + 48]  # pt_out
    mov  r14, qword ptr [rbx + 40]  # len
    xor  r15, r15
.go_dl:
    cmp  r15, r14
    jge  .go_ok
    mov  eax, dword ptr [rbp - 264 + 12]; bswap eax; inc eax; bswap eax
    mov  dword ptr [rbp - 264 + 12], eax
    lea  rdi, [rbp - 264]; lea rsi, [rbp - 216]; lea rdx, [rbp - 280]; call t13_aes_enc
    xor  ecx, ecx
.go_xb:
    cmp  ecx, 16; jge .go_xn
    lea  rax, [r15 + rcx]
    cmp  rax, r14; jge .go_xn
    mov  dl, byte ptr [r12 + rax]
    xor  dl, byte ptr [rbp - 280 + rcx]
    mov  byte ptr [r13 + rax], dl
    inc  ecx; jmp .go_xb
.go_xn:
    add  r15, 16; jmp .go_dl
.go_ok:
    mov  eax, 1
    jmp  .go_end
.go_fail:
    xor  eax, eax
.go_end:
    add  rsp, 296
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret

# ------------------------------------------------------------------
# op=0: FIPS 197 + NIST SP 800-38D TC2 + TC4 (multi-block + AAD) + tamper reject
# ------------------------------------------------------------------
t13_aes_gcm_self_test:
    push rbp
    mov  rbp, rsp
    push rbx
    sub  rsp, 480
    # 1. FIPS 197 Appendix B
    lea  rdi, [rip + tv_f197_k]; lea rsi, [rbp - 200]; call t13_aes_keyexp
    lea  rdi, [rip + tv_f197_pt]; lea rsi, [rbp - 200]; lea rdx, [rbp - 216]; call t13_aes_enc
    lea  rdi, [rbp - 216]; lea rsi, [rip + tv_f197_ct]; mov edx, 16; call t13_ct_eq
    test eax, eax; jz .st_fail

    # 2. NIST SP 800-38D Test Case 2 (key=0^16, iv=0^12, aad="", pt=0^16)
    lea  rdi, [rbp - 232]; mov esi, 16; call t13_zero # zero key/iv/pt
    lea  rax, [rbp - 232]
    mov  qword ptr [rbp - 296 + 0],  rax
    mov  qword ptr [rbp - 296 + 8],  rax
    mov  qword ptr [rbp - 296 + 16], rax
    mov  qword ptr [rbp - 296 + 24], 0
    mov  qword ptr [rbp - 296 + 32], rax
    mov  qword ptr [rbp - 296 + 40], 16
    lea  rcx, [rbp - 320]; mov qword ptr [rbp - 296 + 48], rcx # ct
    lea  rcx, [rbp - 336]; mov qword ptr [rbp - 296 + 56], rcx # tag
    lea  rdi, [rbp - 296]; call t13_gcm_seal
    lea  rdi, [rbp - 320]; lea rsi, [rip + tv_tc2_ct];  mov edx, 16; call t13_ct_eq
    test eax, eax; jz .st_fail
    lea  rdi, [rbp - 336]; lea rsi, [rip + tv_tc2_tag]; mov edx, 16; call t13_ct_eq
    test eax, eax; jz .st_fail

    # 3. NIST SP 800-38D Test Case 4 (60-byte multi-block PT + 20-byte AAD!)
    lea  rax, [rip + tv_tc4_k];   mov qword ptr [rbp - 296 + 0],  rax
    lea  rax, [rip + tv_tc4_iv];  mov qword ptr [rbp - 296 + 8],  rax
    lea  rax, [rip + tv_tc4_aad]; mov qword ptr [rbp - 296 + 16], rax
    mov  qword ptr [rbp - 296 + 24], 20
    lea  rax, [rip + tv_tc4_pt];  mov qword ptr [rbp - 296 + 32], rax
    mov  qword ptr [rbp - 296 + 40], 60
    lea  rcx, [rbp - 400]; mov qword ptr [rbp - 296 + 48], rcx # ct[60]
    lea  rcx, [rbp - 416]; mov qword ptr [rbp - 296 + 56], rcx # tag[16]
    lea  rdi, [rbp - 296]; call t13_gcm_seal
    lea  rdi, [rbp - 400]; lea rsi, [rip + tv_tc4_ct];  mov edx, 60; call t13_ct_eq
    test eax, eax; jz .st_fail
    lea  rdi, [rbp - 416]; lea rsi, [rip + tv_tc4_tag]; mov edx, 16; call t13_ct_eq
    test eax, eax; jz .st_fail

    # 4. Decrypt TC4 and verify exact plaintext recovery
    lea  rcx, [rbp - 400]; mov qword ptr [rbp - 296 + 32], rcx # ct in
    lea  rcx, [rbp - 480]; mov qword ptr [rbp - 296 + 48], rcx # pt out
    lea  rdi, [rbp - 296]; call t13_gcm_open
    test eax, eax; jz .st_fail
    lea  rdi, [rbp - 480]; lea rsi, [rip + tv_tc4_pt]; mov edx, 60; call t13_ct_eq
    test eax, eax; jz .st_fail

    # 5. Flip 1 bit in TC4 ciphertext -> MUST reject (return 0)!
    xor  byte ptr [rbp - 400 + 7], 0x01
    lea  rdi, [rbp - 296]; call t13_gcm_open
    test eax, eax; jnz .st_fail

    mov  eax, 1
    jmp  .st_end
.st_fail:
    xor  eax, eax
.st_end:
    add  rsp, 480
    pop  rbx
    leave
    ret

# ------------------------------------------------------------------
# op=1: RFC 8446 §7.1 HKDF-Expand-Label + §5.2 TLS 1.3 TLSCiphertext record
#       framing roundtrip + 1-bit tamper rejection!
#       rdi = sha256_fn, rsi = hmac_fn -> returns 200 on full PASS
# ------------------------------------------------------------------
t13_record_roundtrip:
    push rbp
    mov  rbp, rsp
    push rbx; push r12; push r13; push r14; push r15
    sub  rsp, 400
    mov  r12, rdi                   # sha256_fn
    mov  r13, rsi                   # hmac_fn

    # Derive traffic_key (16B) via HKDF-Expand-Label(secret, "key", "", 16)
    # HkdfLabel = 00 10 09 "tls13 key" 00 01 (1+1+1+9+1+1 = 14B)
    lea  rdi, [rbp - 100]
    lea  rsi, [rip + t13_lbl_key]
    mov  edx, 14
    call t13_copy
    lea  rdi, [rip + t13_secret]    # key = secret (32B)
    mov  esi, 32
    lea  rdx, [rbp - 100]           # msg = HkdfLabel || 0x01
    mov  ecx, 14
    lea  r8,  [rbp - 140]           # out32 -> first 16B = traffic_key
    mov  r9,  r12                   # sha256_fn
    call r13

    # Derive traffic_iv (12B) via HKDF-Expand-Label(secret, "iv", "", 12)
    # HkdfLabel = 00 0c 08 "tls13 iv" 00 01 (13B)
    lea  rdi, [rbp - 100]
    lea  rsi, [rip + t13_lbl_iv]
    mov  edx, 13
    call t13_copy
    lea  rdi, [rip + t13_secret]
    mov  esi, 32
    lea  rdx, [rbp - 100]
    mov  ecx, 13
    lea  r8,  [rbp - 180]           # out32 -> first 12B = static_iv
    mov  r9,  r12
    call r13

    # Per-record nonce = static_iv ^ be64(seq_num = 1) in bytes 4..11
    xor  byte ptr [rbp - 180 + 11], 0x01

    # Inner plaintext (21B): "GET /health HTTP/1.1" + inner content_type 0x17
    lea  rdi, [rbp - 220]
    lea  rsi, [rip + t13_http_msg]
    mov  edx, 20
    call t13_copy
    mov  byte ptr [rbp - 220 + 20], 0x17

    # 5-byte TLS 1.3 TLSCiphertext header (also AAD):
    #   0x17 (application_data) 0x03 0x03 (legacy_record_version) 0x00 0x25 (21+16 = 37)
    mov  byte ptr [rbp - 232 + 0], 0x17
    mov  byte ptr [rbp - 232 + 1], 0x03
    mov  byte ptr [rbp - 232 + 2], 0x03
    mov  byte ptr [rbp - 232 + 3], 0x00
    mov  byte ptr [rbp - 232 + 4], 37

    # Seal TLS 1.3 record into record_ct[21] (-336) + record_tag[16] (-368)
    lea  rax, [rbp - 140]; mov qword ptr [rbp - 304 + 0],  rax # key16
    lea  rax, [rbp - 180]; mov qword ptr [rbp - 304 + 8],  rax # nonce12
    lea  rax, [rbp - 232]; mov qword ptr [rbp - 304 + 16], rax # aad5
    mov  qword ptr [rbp - 304 + 24], 5
    lea  rax, [rbp - 220]; mov qword ptr [rbp - 304 + 32], rax # inner_pt21
    mov  qword ptr [rbp - 304 + 40], 21
    lea  rax, [rbp - 336]; mov qword ptr [rbp - 304 + 48], rax # ct21
    lea  rax, [rbp - 368]; mov qword ptr [rbp - 304 + 56], rax # tag16
    lea  rdi, [rbp - 304]; call t13_gcm_seal

    # Open TLS 1.3 record and verify header, content_type, and plaintext
    lea  rax, [rbp - 336]; mov qword ptr [rbp - 304 + 32], rax # ct21 in
    lea  rax, [rbp - 400]; mov qword ptr [rbp - 304 + 48], rax # pt21 out
    lea  rdi, [rbp - 304]; call t13_gcm_open
    test eax, eax; jz .tr_fail
    cmp  byte ptr [rbp - 400 + 20], 0x17; jne .tr_fail
    lea  rdi, [rbp - 400]; lea rsi, [rip + t13_http_msg]; mov edx, 20; call t13_ct_eq
    test eax, eax; jz .tr_fail

    # Flip 1 bit in AAD header (version downgrade attempt!) -> MUST reject!
    xor  byte ptr [rbp - 232 + 2], 0x01
    lea  rdi, [rbp - 304]; call t13_gcm_open
    test eax, eax; jnz .tr_fail

    mov  eax, 200
    jmp  .tr_end
.tr_fail:
    xor  eax, eax
.tr_end:
    add  rsp, 400
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret

# ------------------------------------------------------------------
# op=2: ASN.1 DER X.509 v3 TLV parser (verifies outer SEQ, tbsCertificate,
#       [0] EXPLICIT version == v3 (2), OID 2.5.4.3 CN == "axiom.local",
#       and rejects truncated/corrupted DER!)
#       Returns 3 on success, 0 on error.
# ------------------------------------------------------------------
t13_der_len:                        # rdi=buf, rsi=pos, rdx=total -> rax=len, rcx=new_pos (or -1)
    cmp  rsi, rdx
    jge  .dl_bad
    movzx eax, byte ptr [rdi + rsi]
    inc  rsi
    test eax, 0x80
    jz   .dl_short
    and  eax, 0x7f
    cmp  eax, 1
    je   .dl_1
    cmp  eax, 2
    je   .dl_2
    jmp  .dl_bad
.dl_1:
    cmp  rsi, rdx; jge .dl_bad
    movzx eax, byte ptr [rdi + rsi]; inc rsi
.dl_short:
    mov  rcx, rsi
    ret
.dl_2:
    lea  r8, [rsi + 2]
    cmp  r8, rdx; jg .dl_bad
    movzx eax, byte ptr [rdi + rsi]
    shl  eax, 8
    movzx r8d, byte ptr [rdi + rsi + 1]
    or   eax, r8d
    add  rsi, 2
    mov  rcx, rsi
    ret
.dl_bad:
    mov  rax, -1
    ret

t13_x509_check_buf:                 # rdi=der, rsi=der_len -> eax=version (1..3) or 0
    push rbx; push r12; push r13; push r14; push r15
    mov  r12, rdi                   # der
    mov  r13, rsi                   # total_len
    xor  r14, r14                   # pos = 0
    # 1. Outer Certificate SEQUENCE (0x30)
    cmp  r13, 16; jl .x_bad
    cmp  byte ptr [r12 + r14], 0x30; jne .x_bad
    inc  r14
    mov  rdi, r12; mov rsi, r14; mov rdx, r13; call t13_der_len
    test rax, rax; js .x_bad
    lea  r8, [rcx + rax]
    cmp  r8, r13; jne .x_bad        # exact length match required!
    mov  r14, rcx
    # 2. tbsCertificate SEQUENCE (0x30)
    cmp  byte ptr [r12 + r14], 0x30; jne .x_bad
    inc  r14
    mov  rdi, r12; mov rsi, r14; mov rdx, r13; call t13_der_len
    test rax, rax; js .x_bad
    mov  r14, rcx
    # 3. [0] EXPLICIT Version (0xa0 0x03 0x02 0x01 <ver>)
    mov  r15d, 1                    # default v1
    cmp  byte ptr [r12 + r14], 0xa0; jne .x_cn
    cmp  byte ptr [r12 + r14 + 1], 0x03; jne .x_bad
    cmp  byte ptr [r12 + r14 + 2], 0x02; jne .x_bad
    cmp  byte ptr [r12 + r14 + 3], 0x01; jne .x_bad
    movzx r15d, byte ptr [r12 + r14 + 4]
    inc  r15d                       # 0->v1, 1->v2, 2->v3
.x_cn:
    # 4. Scan DER for OID 2.5.4.3 (06 03 55 04 03) + UTF8String (0c 0b "axiom.local")
    xor  rcx, rcx
.x_sc:
    lea  rax, [rcx + 18]
    cmp  rax, r13; jg .x_bad
    cmp  byte ptr [r12 + rcx + 0], 0x06; jne .x_sn
    cmp  byte ptr [r12 + rcx + 1], 0x03; jne .x_sn
    cmp  byte ptr [r12 + rcx + 2], 0x55; jne .x_sn
    cmp  byte ptr [r12 + rcx + 3], 0x04; jne .x_sn
    cmp  byte ptr [r12 + rcx + 4], 0x03; jne .x_sn
    cmp  byte ptr [r12 + rcx + 5], 0x0c; jne .x_sn
    cmp  byte ptr [r12 + rcx + 6], 11;   jne .x_sn
    lea  rdi, [r12 + rcx + 7]
    lea  rsi, [rip + t13_expect_cn]
    mov  edx, 11
    push rcx; call t13_ct_eq; pop rcx
    test eax, eax; jnz .x_ok
.x_sn:
    inc  rcx; jmp .x_sc
.x_ok:
    mov  eax, r15d
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret
.x_bad:
    xor  eax, eax
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret

t13_x509_verify:
    # 1. Valid real OpenSSL EC P-256 X.509 v3 DER cert -> must return 3!
    lea  rdi, [rip + t13_sample_cert]
    mov  esi, 390
    call t13_x509_check_buf
    cmp  eax, 3
    jne  .xv_fail
    # 2. Truncated DER (320 bytes) -> MUST return 0!
    lea  rdi, [rip + t13_sample_cert]
    mov  esi, 320
    call t13_x509_check_buf
    test eax, eax
    jnz  .xv_fail
    mov  eax, 3
    ret
.xv_fail:
    xor  eax, eax
    ret

# ------------------------------------------------------------------
# Embedded FIPS 197 Tables, Test Vectors, RFC 8446 Labels & Real DER Cert
# ------------------------------------------------------------------
t13_rcon:
    .byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36

t13_sbox:
    .byte 0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76
    .byte 0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0
    .byte 0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15
    .byte 0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75
    .byte 0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84
    .byte 0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf
    .byte 0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8
    .byte 0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2
    .byte 0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73
    .byte 0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb
    .byte 0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79
    .byte 0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08
    .byte 0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a
    .byte 0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e
    .byte 0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf
    .byte 0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16

# FIPS 197 Appendix B
tv_f197_k:
    .byte 0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c
tv_f197_pt:
    .byte 0x32,0x43,0xf6,0xa8,0x88,0x5a,0x30,0x8d,0x31,0x31,0x98,0xa2,0xe0,0x37,0x07,0x34
tv_f197_ct:
    .byte 0x39,0x25,0x84,0x1d,0x02,0xdc,0x09,0xfb,0xdc,0x11,0x85,0x97,0x19,0x6a,0x0b,0x32

# NIST SP 800-38D Test Case 2
tv_tc2_ct:
    .byte 0x03,0x88,0xda,0xce,0x60,0xb6,0xa3,0x92,0xf3,0x28,0xc2,0xb9,0x71,0xb2,0xfe,0x78
tv_tc2_tag:
    .byte 0xab,0x6e,0x47,0xd4,0x2c,0xec,0x13,0xbd,0xf5,0x3a,0x67,0xb2,0x12,0x57,0xbd,0xdf

# NIST SP 800-38D Test Case 4 (60-byte PT + 20-byte AAD)
tv_tc4_k:
    .byte 0xfe,0xff,0xe9,0x92,0x86,0x65,0x73,0x1c,0x6d,0x6a,0x8f,0x94,0x67,0x30,0x83,0x08
tv_tc4_iv:
    .byte 0xca,0xfe,0xba,0xbe,0xfa,0xce,0xdb,0xad,0xde,0xca,0xf8,0x88
tv_tc4_aad:
    .byte 0xfe,0xed,0xfa,0xce,0xde,0xad,0xbe,0xef,0xfe,0xed,0xfa,0xce,0xde,0xad,0xbe,0xef,0xab,0xad,0xda,0xd2
tv_tc4_pt:
    .byte 0xd9,0x31,0x32,0x25,0xf8,0x84,0x06,0xe5,0xa5,0x59,0x09,0xc5,0xaf,0xf5,0x26,0x9a
    .byte 0x86,0xa7,0xa9,0x53,0x15,0x34,0xf7,0xda,0x2e,0x4c,0x30,0x3d,0x8a,0x31,0x8a,0x72
    .byte 0x1c,0x3c,0x0c,0x95,0x95,0x68,0x09,0x53,0x2f,0xcf,0x0e,0x24,0x49,0xa6,0xb5,0x25
    .byte 0xb1,0x6a,0xed,0xf5,0xaa,0x0d,0xe6,0x57,0xba,0x63,0x7b,0x39
tv_tc4_ct:
    .byte 0x42,0x83,0x1e,0xc2,0x21,0x77,0x74,0x24,0x4b,0x72,0x21,0xb7,0x84,0xd0,0xd4,0x9c
    .byte 0xe3,0xaa,0x21,0x2f,0x2c,0x02,0xa4,0xe0,0x35,0xc1,0x7e,0x23,0x29,0xac,0xa1,0x2e
    .byte 0x21,0xd5,0x14,0xb2,0x54,0x66,0x93,0x1c,0x7d,0x8f,0x6a,0x5a,0xac,0x84,0xaa,0x05
    .byte 0x1b,0xa3,0x0b,0x39,0x6a,0x0a,0xac,0x97,0x3d,0x58,0xe0,0x91
tv_tc4_tag:
    .byte 0x5b,0xc9,0x4f,0xbc,0x32,0x21,0xa5,0xdb,0x94,0xfa,0xe9,0x5a,0xe7,0x12,0x1a,0x47

# RFC 8446 HKDF-Expand-Label inputs & sample secret
t13_secret:
    .byte 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f
    .byte 0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f
t13_lbl_key:
    .byte 0x00,0x10,0x09
    .ascii "tls13 key"
    .byte 0x00,0x01
t13_lbl_iv:
    .byte 0x00,0x0c,0x08
    .ascii "tls13 iv"
    .byte 0x00,0x01
t13_http_msg:
    .ascii "GET /health HTTP/1.1"
t13_expect_cn:
    .ascii "axiom.local"

# Genuine 390-byte OpenSSL-generated EC P-256 X.509 v3 DER certificate (CN=axiom.local)
t13_sample_cert:
    .byte 0x30, 0x82, 0x01, 0x82, 0x30, 0x82, 0x01, 0x27, 0xa0, 0x03, 0x02, 0x01, 0x02, 0x02, 0x14, 0x1c
    .byte 0x53, 0x54, 0xa5, 0x84, 0x99, 0x03, 0x24, 0x0d, 0xbd, 0x04, 0x64, 0x21, 0xf5, 0xc5, 0xe2, 0x62
    .byte 0x98, 0x1c, 0x52, 0x30, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02, 0x30
    .byte 0x16, 0x31, 0x14, 0x30, 0x12, 0x06, 0x03, 0x55, 0x04, 0x03, 0x0c, 0x0b, 0x61, 0x78, 0x69, 0x6f
    .byte 0x6d, 0x2e, 0x6c, 0x6f, 0x63, 0x61, 0x6c, 0x30, 0x1e, 0x17, 0x0d, 0x32, 0x37, 0x30, 0x31, 0x30
    .byte 0x31, 0x31, 0x35, 0x31, 0x37, 0x32, 0x32, 0x5a, 0x17, 0x0d, 0x32, 0x38, 0x30, 0x31, 0x30, 0x31
    .byte 0x31, 0x35, 0x31, 0x37, 0x32, 0x32, 0x5a, 0x30, 0x16, 0x31, 0x14, 0x30, 0x12, 0x06, 0x03, 0x55
    .byte 0x04, 0x03, 0x0c, 0x0b, 0x61, 0x78, 0x69, 0x6f, 0x6d, 0x2e, 0x6c, 0x6f, 0x63, 0x61, 0x6c, 0x30
    .byte 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86
    .byte 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00, 0x04, 0xca, 0x45, 0x5b, 0xff, 0xf9, 0x51
    .byte 0xcd, 0xbd, 0x9a, 0x3d, 0xea, 0x0e, 0xbc, 0x80, 0x23, 0xe9, 0x93, 0x99, 0xe2, 0x2d, 0x4e, 0xc4
    .byte 0x40, 0x6d, 0x8c, 0x29, 0x07, 0xf8, 0x00, 0x3e, 0x9b, 0xd6, 0xfe, 0x97, 0x83, 0xfe, 0x0c, 0x93
    .byte 0xb6, 0xfd, 0xde, 0x44, 0xef, 0x4e, 0x39, 0x3a, 0x26, 0xae, 0xc4, 0x82, 0x2c, 0x8e, 0xe4, 0x8b
    .byte 0x31, 0x27, 0xb1, 0x67, 0xdb, 0x9e, 0x96, 0x1c, 0xb7, 0x83, 0xa3, 0x53, 0x30, 0x51, 0x30, 0x1d
    .byte 0x06, 0x03, 0x55, 0x1d, 0x0e, 0x04, 0x16, 0x04, 0x14, 0x15, 0x7b, 0xbf, 0xb9, 0xda, 0x2a, 0x31
    .byte 0x62, 0x78, 0xb3, 0xe8, 0x71, 0x2d, 0x65, 0xa1, 0x2d, 0x2a, 0x2c, 0xcd, 0xf0, 0x30, 0x1f, 0x06
    .byte 0x03, 0x55, 0x1d, 0x23, 0x04, 0x18, 0x30, 0x16, 0x80, 0x14, 0x15, 0x7b, 0xbf, 0xb9, 0xda, 0x2a
    .byte 0x31, 0x62, 0x78, 0xb3, 0xe8, 0x71, 0x2d, 0x65, 0xa1, 0x2d, 0x2a, 0x2c, 0xcd, 0xf0, 0x30, 0x0f
    .byte 0x06, 0x03, 0x55, 0x1d, 0x13, 0x01, 0x01, 0xff, 0x04, 0x05, 0x30, 0x03, 0x01, 0x01, 0xff, 0x30
    .byte 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02, 0x03, 0x49, 0x00, 0x30, 0x46
    .byte 0x02, 0x21, 0x00, 0xed, 0x46, 0xfb, 0x04, 0x5c, 0xee, 0xb0, 0xcf, 0xcd, 0xc1, 0x77, 0x83, 0x6e
    .byte 0xe5, 0x59, 0x78, 0x34, 0x81, 0x8d, 0x0b, 0xbe, 0x00, 0xcb, 0x13, 0x3b, 0x92, 0x8e, 0x7a, 0x9f
    .byte 0xa1, 0x74, 0x89, 0x02, 0x21, 0x00, 0xea, 0x94, 0x20, 0x70, 0x90, 0x64, 0xec, 0xa1, 0x78, 0xf6
    .byte 0x1d, 0xff, 0x99, 0x3f, 0x76, 0x2d, 0xcb, 0x2d, 0x2c, 0xdb, 0x1d, 0xd8, 0x02, 0x9f, 0xa9, 0x9d
    .byte 0xb1, 0x6d, 0x31, 0xe6, 0xde, 0xd9

rt_v7_tls13_end:
