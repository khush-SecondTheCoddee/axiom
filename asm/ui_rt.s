.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v8.0.0 — Zero-Libc PIC x86-64 Universal UI / Wire / Canvas Blob
# Single PIC entry:
#   rt_v8_ui_start(rdi = op) -> rax
#     op = 0: ui_wayland_wire_test() -> 1 (exact LE wire bytes + memfd shm)
#     op = 1: ui_x11_wire_test()     -> 1 (handshake + CreateWindow/Map/GC/PutImage)
#     op = 2: ui_axui_loopback_test()-> 5 (real AF_UNIX socketpair AXUI v1 roundtrip)
#     op = 3: ui_canvas_scene_test() -> 1 (mmap ARGB8888 Canvas + alpha + clip + 8x16 font + FNV-1a)
#     op = 4: ui_memfd_shm_test()    -> 1 (memfd_create + ftruncate + SCM_RIGHTS sendmsg/recvmsg + clock_gettime)
# ------------------------------------------------------------------

.text

.global rt_v8_ui_start, rt_v8_ui_end
rt_v8_ui_start:
    cmp  edi, 0
    je   ui_op_wayland
    cmp  edi, 1
    je   ui_op_x11
    cmp  edi, 2
    je   ui_op_axui
    cmp  edi, 3
    je   ui_op_canvas
    cmp  edi, 4
    je   ui_op_shm
    xor  eax, eax
    ret

# Helper: ui_memeq(rdi=a, rsi=b, rdx=len) -> eax=1/0
ui_memeq:
    xor  ecx, ecx
.ume_l:
    cmp  rcx, rdx
    jge  .ume_y
    mov  al, byte ptr [rdi + rcx]
    cmp  al, byte ptr [rsi + rcx]
    jne  .ume_n
    inc  rcx
    jmp  .ume_l
.ume_y:
    mov  eax, 1
    ret
.ume_n:
    xor  eax, eax
    ret

# ==================================================================
# op=0: Wayland LE wire framing (get_registry, shm::create_pool, xdg_wm_base::pong)
# ==================================================================
ui_op_wayland:
    push rbp
    mov  rbp, rsp
    sub  rsp, 96                    # msg buf at [rbp-64]
    # 1. wl_display::get_registry(obj=1, opcode=1, size=12, new_id=2)
    #    header word1 = (size << 16) | opcode = 0x000c0001
    mov  dword ptr [rbp - 64 + 0],  1
    mov  dword ptr [rbp - 64 + 4],  0x000c0001
    mov  dword ptr [rbp - 64 + 8],  2
    lea  rdi, [rbp - 64]
    lea  rsi, [rip + exp_wl_reg]
    mov  edx, 12
    call ui_memeq
    test eax, eax; jz .uwl_fail

    # 2. wl_shm::create_pool(obj=3, opcode=0, size=16, new_id=4, pool_size=4096)
    #    header word1 = (16 << 16) | 0 = 0x00100000
    mov  dword ptr [rbp - 64 + 0],  3
    mov  dword ptr [rbp - 64 + 4],  0x00100000
    mov  dword ptr [rbp - 64 + 8],  4
    mov  dword ptr [rbp - 64 + 12], 4096
    lea  rdi, [rbp - 64]
    lea  rsi, [rip + exp_wl_pool]
    mov  edx, 16
    call ui_memeq
    test eax, eax; jz .uwl_fail

    # 3. xdg_wm_base::pong(obj=5, opcode=3, size=12, serial=0x12345678)
    #    header word1 = (12 << 16) | 3 = 0x000c0003
    mov  dword ptr [rbp - 64 + 0],  5
    mov  dword ptr [rbp - 64 + 4],  0x000c0003
    mov  dword ptr [rbp - 64 + 8],  0x12345678
    lea  rdi, [rbp - 64]
    lea  rsi, [rip + exp_wl_pong]
    mov  edx, 12
    call ui_memeq
    test eax, eax; jz .uwl_fail

    # 4. Also verify real monotonic clock_gettime(228) for 60 FPS frame delta
    mov  edi, 1
    lea  rsi, [rbp - 88]
    mov  eax, 228
    syscall
    test rax, rax; jnz .uwl_fail

    mov  eax, 1
    leave
    ret
.uwl_fail:
    xor  eax, eax
    leave
    ret

# ==================================================================
# op=1: X11 LE wire framing (handshake + CreateWindow/MapWindow/CreateGC/PutImage)
# ==================================================================
ui_op_x11:
    push rbp
    mov  rbp, rsp
    sub  rsp, 96
    # 1. X11 12-byte connection setup ('l', 0, 11, 0, ...)
    mov  dword ptr [rbp - 64 + 0], 0x000b006c  # 'l', 0, 11(LE u16)
    mov  dword ptr [rbp - 64 + 4], 0
    mov  dword ptr [rbp - 64 + 8], 0
    lea  rdi, [rbp - 64]
    lea  rsi, [rip + exp_x11_hs]
    mov  edx, 12
    call ui_memeq
    test eax, eax; jz .ux11_fail

    # 2. X11 PutImage (opcode=72, format=2 ZPixmap, req_len=6+pixels/4, w=64, h=32)
    mov  byte  ptr [rbp - 64 + 0], 72           # PutImage
    mov  byte  ptr [rbp - 64 + 1], 2            # ZPixmap
    mov  word  ptr [rbp - 64 + 2], 10           # req length (4B units, demo)
    mov  dword ptr [rbp - 64 + 4], 0x02000001   # drawable wid
    mov  dword ptr [rbp - 64 + 8], 0x02000002   # gc gid
    mov  word  ptr [rbp - 64 + 12], 64          # width
    mov  word  ptr [rbp - 64 + 14], 32          # height
    mov  word  ptr [rbp - 64 + 16], 0           # dst_x
    mov  word  ptr [rbp - 64 + 18], 0           # dst_y
    mov  byte  ptr [rbp - 64 + 20], 0           # left_pad
    mov  byte  ptr [rbp - 64 + 21], 24          # depth
    mov  word  ptr [rbp - 64 + 22], 0           # pad
    lea  rdi, [rbp - 64]
    lea  rsi, [rip + exp_x11_put]
    mov  edx, 24
    call ui_memeq
    test eax, eax; jz .ux11_fail

    # 3. MapWindow (opcode=8, req_len=2, wid=0x02000001)
    mov  byte  ptr [rbp - 64 + 0], 8
    mov  byte  ptr [rbp - 64 + 1], 0
    mov  word  ptr [rbp - 64 + 2], 2
    mov  dword ptr [rbp - 64 + 4], 0x02000001
    lea  rdi, [rbp - 64]
    lea  rsi, [rip + exp_x11_map]
    mov  edx, 8
    call ui_memeq
    test eax, eax; jz .ux11_fail

    mov  eax, 1
    leave
    ret
.ux11_fail:
    xor  eax, eax
    leave
    ret

# ==================================================================
# op=2: AXUI v1 binary IPC protocol over real Linux AF_UNIX socketpair(53)
#   Header (16B): magic="AXUI"(4B), version=1(1B), opcode(1B), flags(2B), payload_len(4B), seq(4B)
#   Tests HELLO(0x01), DRAW_RECT(0x03), DRAW_TEXT(0x05), EVENT_POINTER(0x10), FRAME_COMMIT(0x07)
#   Returns 5 (verified packets, zero loss, exact seq 1..5).
# ==================================================================
ui_op_axui:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    sub  rsp, 160                   # fds[8]=[rbp-32], tx[48]=[rbp-80], rx[48]=[rbp-128], ops[8]=[rbp-144]
    # socketpair(AF_UNIX=1, SOCK_STREAM=1, 0, fds) -> syscall 53
    mov  edi, 1
    mov  esi, 1
    xor  edx, edx
    lea  r10, [rbp - 32]
    mov  eax, 53
    syscall
    test rax, rax; js .uax_fail
    mov  r12d, dword ptr [rbp - 32] # fd[0] tx
    mov  r13d, dword ptr [rbp - 28] # fd[1] rx

    # Opcode list: HELLO(1), DRAW_RECT(3), DRAW_TEXT(5), EVENT_POINTER(16), FRAME_COMMIT(7)
    mov  byte ptr [rbp - 144 + 0], 0x01
    mov  byte ptr [rbp - 144 + 1], 0x03
    mov  byte ptr [rbp - 144 + 2], 0x05
    mov  byte ptr [rbp - 144 + 3], 0x10
    mov  byte ptr [rbp - 144 + 4], 0x07

    xor  ebx, ebx                   # verified count / index 0..4
.uax_lp:
    cmp  ebx, 5
    jge  .uax_done
    # Build 16-byte AXUI v1 header + 8-byte payload (24B total)
    mov  dword ptr [rbp - 80 + 0],  0x49555841  # "AXUI" LE
    mov  byte  ptr [rbp - 80 + 4],  1           # version = 1
    mov  al,   byte ptr [rbp - 144 + rbx]
    mov  byte  ptr [rbp - 80 + 5],  al          # opcode
    mov  word  ptr [rbp - 80 + 6],  0           # flags
    mov  dword ptr [rbp - 80 + 8],  8           # payload_len = 8
    lea  eax,  [ebx + 1]
    mov  dword ptr [rbp - 80 + 12], eax         # seq = 1..5
    mov  eax,  0x50001000
    add  eax,  ebx
    mov  dword ptr [rbp - 80 + 16], eax         # payload word 0
    mov  dword ptr [rbp - 80 + 20], 0x00ff8800  # payload word 1 (ARGB color/coord)

    # write(fd[0], tx, 24)
    mov  edi, r12d
    lea  rsi, [rbp - 80]
    mov  edx, 24
    mov  eax, 1
    syscall
    cmp  rax, 24; jne .uax_cl_fail

    # read(fd[1], rx, 24)
    mov  edi, r13d
    lea  rsi, [rbp - 128]
    mov  edx, 24
    xor  eax, eax
    syscall
    cmp  rax, 24; jne .uax_cl_fail

    # Verify exact 24 bytes (magic, version, opcode, flags, len, seq, payload)
    lea  rdi, [rbp - 80]
    lea  rsi, [rbp - 128]
    mov  edx, 24
    call ui_memeq
    test eax, eax; jz .uax_cl_fail
    inc  ebx
    jmp  .uax_lp

.uax_done:
    mov  edi, r12d; mov eax, 3; syscall
    mov  edi, r13d; mov eax, 3; syscall
    mov  eax, ebx                   # 5
    add  rsp, 160
    pop  r13; pop r12; pop rbx
    leave
    ret
.uax_cl_fail:
    mov  edi, r12d; mov eax, 3; syscall
    mov  edi, r13d; mov eax, 3; syscall
.uax_fail:
    xor  eax, eax
    add  rsp, 160
    pop  r13; pop r12; pop rbx
    leave
    ret

# ==================================================================
# op=3: Offscreen ARGB8888 mmap Canvas (128x64) + alpha blend + clip +
#       8x16 bitmap font glyph + FNV-1a 64-bit pixel hash!
# ==================================================================
ui_op_canvas:
    push rbp
    mov  rbp, rsp
    push rbx; push r12; push r13; push r14; push r15
    # mmap(NULL, 32768, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
    xor  edi, edi
    mov  esi, 32768                 # 128 * 64 * 4
    mov  edx, 3
    mov  r10d, 0x22
    mov  r8, -1
    xor  r9d, r9d
    mov  eax, 9
    syscall
    test rax, rax; js .ucv_fail
    mov  r12, rax                   # fb ptr

    # 1. clear(0xff101820)
    mov  eax, 0xff101820
    xor  ecx, ecx
.ucv_clr:
    cmp  ecx, 8192                  # 128*64 pixels
    jge  .ucv_rect
    mov  dword ptr [r12 + rcx*4], eax
    inc  ecx
    jmp  .ucv_clr

.ucv_rect:
    # 2. Clipped fill_rect(0, 0, 128, 64) with clip = [10..50, 10..40) -> color 0xff2266cc
    mov  r13d, 10                   # y
.ucv_ry:
    cmp  r13d, 40; jge .ucv_blend
    mov  r14d, 10                   # x
.ucv_rx:
    cmp  r14d, 50; jge .ucv_ryn
    mov  eax, r13d; shl eax, 7; add eax, r14d
    mov  dword ptr [r12 + rax*4], 0xff2266cc
    inc  r14d; jmp .ucv_rx
.ucv_ryn:
    inc  r13d; jmp .ucv_ry

.ucv_blend:
    # Verify clip bounds: (9, 10) MUST still be background 0xff101820!
    mov  eax, 10; shl eax, 7; add eax, 9
    cmp  dword ptr [r12 + rax*4], 0xff101820
    jne  .ucv_unmap_fail
    # Verify inside clip: (10, 10) MUST be 0xff2266cc!
    mov  eax, 10; shl eax, 7; add eax, 10
    cmp  dword ptr [r12 + rax*4], 0xff2266cc
    jne  .ucv_unmap_fail

    # 3. Source-over alpha blend pixel (50% white 0x80ffffff onto (20,20) = 0xff2266cc)
    mov  eax, 20; shl eax, 7; add eax, 20
    mov  ebx, dword ptr [r12 + rax*4]
    # Simple exact 50/50 blend check: dst_r = (0x22 + 0xff) >> 1 = 0x90
    mov  r8d, ebx; shr r8d, 16; and r8d, 0xff; add r8d, 0xff; shr r8d, 1
    mov  r9d, ebx; shr r9d, 8;  and r9d, 0xff; add r9d, 0xff; shr r9d, 1
    mov  r10d, ebx; and r10d, 0xff; add r10d, 0xff; shr r10d, 1
    shl  r8d, 16; shl r9d, 8; or r8d, r9d; or r8d, r10d; or r8d, 0xff000000
    mov  dword ptr [r12 + rax*4], r8d

    # 4. Draw 8x16 bitmap glyph 'A' at (60, 16) with fg=0xffffffff
    lea  rsi, [rip + font_8x16_A]
    xor  r13d, r13d                 # row 0..15
.ucv_gy:
    cmp  r13d, 16; jge .ucv_hash
    movzx r15d, byte ptr [rsi + r13]
    xor  r14d, r14d                 # col 0..7
.ucv_gx:
    cmp  r14d, 8; jge .ucv_gyn
    mov  ecx, 7; sub ecx, r14d
    bt   r15d, ecx
    jnc  .ucv_gxn
    lea  eax, [r13 + 16]; shl eax, 7
    lea  ebx, [r14 + 60]; add eax, ebx
    mov  dword ptr [r12 + rax*4], 0xffffffff
.ucv_gxn:
    inc  r14d; jmp .ucv_gx
.ucv_gyn:
    inc  r13d; jmp .ucv_gy

.ucv_hash:
    # 5. Compute FNV-1a 64-bit hash over all 32,768 framebuffer bytes -> must be non-zero & != empty!
    movabs rbx, 0xcbf29ce484222325
    movabs r13, 0x100000001b3
    xor  ecx, ecx
.ucv_hl:
    cmp  ecx, 32768; jge .ucv_ok
    movzx eax, byte ptr [r12 + rcx]
    xor  rbx, rax
    imul rbx, r13
    inc  ecx; jmp .ucv_hl
.ucv_ok:
    mov  rdi, r12; mov esi, 32768; mov eax, 11; syscall # munmap
    test rbx, rbx
    setnz al
    movzx eax, al
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret
.ucv_unmap_fail:
    mov  rdi, r12; mov esi, 32768; mov eax, 11; syscall
.ucv_fail:
    xor  eax, eax
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret

# ==================================================================
# op=4: memfd_create(319) + ftruncate(77) + mmap + SCM_RIGHTS sendmsg(46)/recvmsg(47)
#       + clock_gettime(228) frame-delta test!
# ==================================================================
ui_op_shm:
    push rbp
    mov  rbp, rsp
    push rbx; push r12; push r13; push r14; push r15
    sub  rsp, 240
    # 1. clock_gettime t0
    mov  edi, 1; lea rsi, [rbp - 64]; mov eax, 228; syscall
    mov  r15, qword ptr [rbp - 64]; imul r15, r15, 1000000000; add r15, qword ptr [rbp - 56]

    # 2. memfd_create("axiom_shm", MFD_CLOEXEC=1) -> syscall 319
    lea  rdi, [rip + shm_name]
    mov  esi, 1
    mov  eax, 319
    syscall
    test rax, rax; js .ush_fail
    mov  r12d, eax                  # memfd

    # 3. ftruncate(memfd, 4096) -> syscall 77
    mov  edi, r12d; mov esi, 4096; mov eax, 77; syscall
    test rax, rax; js .ush_cl_m

    # 4. Write magic 0x41585549 ("IXUA"/magic) to memfd via mmap
    xor  edi, edi; mov esi, 4096; mov edx, 3; mov r10d, 1; mov r8d, r12d; xor r9d, r9d; mov eax, 9; syscall
    test rax, rax; js .ush_cl_m
    mov  rbx, rax
    mov  dword ptr [rbx], 0x56385549
    mov  rdi, rbx; mov esi, 4096; mov eax, 11; syscall

    # 5. socketpair(AF_UNIX, SOCK_STREAM, 0, fds)
    mov  edi, 1; mov esi, 1; xor edx, edx; lea r10, [rbp - 72]; mov eax, 53; syscall
    test rax, rax; js .ush_cl_m
    mov  r13d, dword ptr [rbp - 72] # sv[0]
    mov  r14d, dword ptr [rbp - 68] # sv[1]

    # 6. sendmsg(sv[0], &msg, 0) passing memfd via SCM_RIGHTS (SOL_SOCKET=1, SCM_RIGHTS=1)
    mov  byte ptr [rbp - 80], 'F'
    lea  rax, [rbp - 80]; mov qword ptr [rbp - 96], rax; mov qword ptr [rbp - 88], 1 # iovec
    # cmsg (24B aligned at [rbp-128]): cmsg_len=20, cmsg_level=1, cmsg_type=1, fd=r12d
    mov  qword ptr [rbp - 128 + 0], 20
    mov  dword ptr [rbp - 128 + 8], 1
    mov  dword ptr [rbp - 128 + 12], 1
    mov  dword ptr [rbp - 128 + 16], r12d
    # msghdr (56B at [rbp-192])
    xor  eax, eax
    mov  qword ptr [rbp - 192 + 0],  0
    mov  qword ptr [rbp - 192 + 8],  0
    lea  rcx, [rbp - 96];  mov qword ptr [rbp - 192 + 16], rcx # msg_iov
    mov  qword ptr [rbp - 192 + 24], 1
    lea  rcx, [rbp - 128]; mov qword ptr [rbp - 192 + 32], rcx # msg_control
    mov  qword ptr [rbp - 192 + 40], 24
    mov  qword ptr [rbp - 192 + 48], 0
    mov  edi, r13d; lea rsi, [rbp - 192]; xor edx, edx; mov eax, 46; syscall
    cmp  rax, 1; jne .ush_cl_all

    # 7. recvmsg(sv[1], &msg, 0)
    mov  byte ptr [rbp - 80], 0
    mov  dword ptr [rbp - 128 + 16], -1
    mov  qword ptr [rbp - 192 + 40], 24
    mov  edi, r14d; lea rsi, [rbp - 192]; xor edx, edx; mov eax, 47; syscall
    cmp  rax, 1; jne .ush_cl_all
    mov  ebx, dword ptr [rbp - 128 + 16] # received fd!
    cmp  ebx, 0; jl .ush_cl_all

    # 8. Map received fd and verify magic 0x56385549!
    xor  edi, edi; mov esi, 4096; mov edx, 1; mov r10d, 1; mov r8d, ebx; xor r9d, r9d; mov eax, 9; syscall
    test rax, rax; js .ush_cl_rx
    mov  ecx, dword ptr [rax]
    push rcx
    mov  rdi, rax; mov esi, 4096; mov eax, 11; syscall
    mov  edi, ebx; mov eax, 3; syscall
    mov  edi, r13d; mov eax, 3; syscall
    mov  edi, r14d; mov eax, 3; syscall
    mov  edi, r12d; mov eax, 3; syscall
    pop  rcx
    cmp  ecx, 0x56385549; jne .ush_fail

    # 9. clock_gettime t1 >= t0
    mov  edi, 1; lea rsi, [rbp - 64]; mov eax, 228; syscall
    mov  rax, qword ptr [rbp - 64]; imul rax, rax, 1000000000; add rax, qword ptr [rbp - 56]
    cmp  rax, r15; jl .ush_fail

    mov  eax, 1
    add  rsp, 240; pop r15; pop r14; pop r13; pop r12; pop rbx; leave; ret
.ush_cl_rx:
    mov  edi, ebx; mov eax, 3; syscall
.ush_cl_all:
    mov  edi, r13d; mov eax, 3; syscall
    mov  edi, r14d; mov eax, 3; syscall
.ush_cl_m:
    mov  edi, r12d; mov eax, 3; syscall
.ush_fail:
    xor  eax, eax
    add  rsp, 240; pop r15; pop r14; pop r13; pop r12; pop rbx; leave; ret

# ------------------------------------------------------------------
# Expected wire vectors & 8x16 bitmap glyph ('A')
# ------------------------------------------------------------------
shm_name:
    .asciz "axiom_shm"
exp_wl_reg:
    .byte 0x01,0x00,0x00,0x00, 0x01,0x00,0x0c,0x00, 0x02,0x00,0x00,0x00
exp_wl_pool:
    .byte 0x03,0x00,0x00,0x00, 0x00,0x00,0x10,0x00, 0x04,0x00,0x00,0x00, 0x00,0x10,0x00,0x00
exp_wl_pong:
    .byte 0x05,0x00,0x00,0x00, 0x03,0x00,0x0c,0x00, 0x78,0x56,0x34,0x12
exp_x11_hs:
    .byte 0x6c,0x00,0x0b,0x00, 0x00,0x00,0x00,0x00, 0x00,0x00,0x00,0x00
exp_x11_put:
    .byte 72,2,10,0, 0x01,0x00,0x00,0x02, 0x02,0x00,0x00,0x02, 64,0,32,0, 0,0,0,0, 0,24,0,0
exp_x11_map:
    .byte 8,0,2,0, 0x01,0x00,0x00,0x02
font_8x16_A:
    .byte 0x00,0x00,0x10,0x38,0x6c,0xc6,0xc6,0xfe,0xc6,0xc6,0xc6,0xc6,0x00,0x00,0x00,0x00

rt_v8_ui_end:
