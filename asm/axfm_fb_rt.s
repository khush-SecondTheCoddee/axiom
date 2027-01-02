.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v8.0.0 — Zero-Libc PIC Dynamic-Resolution Live-FS x86-64 Engine
# Parity with asm_arm64/axfm_fb_arm64.s:
#   - Parses /proc/self/cmdline for "--fb <W> <H> --root <path>" (defaults: 480x800, ".")
#   - Allocates state (32KB) + ARGB8888 framebuffer (W*H*4) via sys_mmap (9)
#   - DPI scaling: scale = clamp(W / 360, 1, 3) with scaled 8x16 bitmap font
#   - Live Linux x86-64 syscalls (zero libc):
#       openat(257), close(3), getdents64(217), newfstatat(262), read(0), write(1)
#   - Enforces sanitize_path (AX053) on every dir change & file open
#   - Real 4 KB file preview in TXT and HEX dump modes
#   - Controls: BACK, REFR, THEME, HEX/TXT, EXIT, Q\n, tap T <x> <y>, drag M <x> <y>
#   - Dirty-rect damage tracking + in-place scroll pixel shifting
# ------------------------------------------------------------------

.equ X_DEFAULT_W,     480
.equ X_DEFAULT_H,     800
.equ X_MAX_DIM,       4096
.equ X_MAX_ENTRIES,   128
.equ X_ENTRY_SZ,      64
.equ X_STATE_SZ,      0x8000
.equ X_AT_FDCWD,      -100
.equ X_O_DIRECTORY,   0x10000
.equ X_DT_DIR,        4

# State offsets (relative to rbx = state_ptr)
.equ XS_FB_PTR,       0x0000
.equ XS_FB_BYTES,     0x0008
.equ XS_W,            0x0010
.equ XS_H,            0x0014
.equ XS_STRIDE,       0x0018
.equ XS_SCALE,        0x001C
.equ XS_THEME,        0x0020
.equ XS_HEX,          0x0024
.equ XS_SEL,          0x0028
.equ XS_SCROLL,       0x002C
.equ XS_CNT,          0x0030
.equ XS_PREV_LEN,     0x0034
.equ XS_DRAG_ACT,     0x0038
.equ XS_DRAG_Y,       0x003C
.equ XS_DRAG_ACC,     0x0040
.equ XS_DIRTY_ACT,    0x0044
.equ XS_DIRTY_FLAGS,  0x0058
.equ XS_SHIFT_ROWS,   0x005C
.equ XS_SEL_PREV,     0x0064
.equ XS_EXIT_REQ,     0x0068
.equ XS_SEL_IS_DIR,   0x006C
.equ XS_SEL_SIZE,     0x0070

.equ XP_BG,           0x0080
.equ XP_TOPBAR,       0x0084
.equ XP_PANEL,        0x0088
.equ XP_BORDER,       0x008C
.equ XP_TEXT,         0x0090
.equ XP_MUTED,        0x0094
.equ XP_ACCENT,       0x0098
.equ XP_SEL_BG,       0x009C
.equ XP_BTN_BG,       0x00A0
.equ XP_GREEN,        0x00A4

.equ XL_TB_H,         0x00B0
.equ XL_PATH_Y,       0x00B4
.equ XL_PATH_H,       0x00B8
.equ XL_PANE_Y,       0x00BC
.equ XL_PANE_H,       0x00C0
.equ XL_STAT_Y,       0x00C4
.equ XL_STAT_H,       0x00C8
.equ XL_LEFT_X,       0x00CC
.equ XL_LEFT_W,       0x00D0
.equ XL_RIGHT_X,      0x00D4
.equ XL_RIGHT_W,      0x00D8
.equ XL_ROW_H,        0x00DC
.equ XL_FONT_W,       0x00E0
.equ XL_FONT_H,       0x00E4
.equ XL_LIST_Y,       0x00E8
.equ XL_VIS_ROWS,     0x00EC

.equ XS_CWD,          0x0100
.equ XS_SEL_PATH,     0x0300
.equ XS_LINE_BUF,     0x0500
.equ XS_TMP_STR,      0x0580
.equ XS_CMDLINE,      0x4980     # 1024B for /proc/self/cmdline
.equ XS_PREV_CWD,     0x4E00     # 512B rollback buffer for failed openat
.equ XS_DENTS,        0x0640
.equ XS_PREV_BUF,     0x1640
.equ XS_ENTRIES,      0x2640
.equ XS_STAT_BUF,     0x4640     # 144B (x86-64: st_mode=24, st_size=48)
.equ XS_SAN_BUF,      0x46D0     # 640B

.equ XDF_FULL,        1
.equ XDF_LIST,        2
.equ XDF_PREVIEW,     4
.equ XDF_STATUS,      8
.equ XDF_PATHBAR,     16
.equ XDF_SHIFT,       32

.text

.global rt_v8_axfm_pipe_start, rt_v8_axfm_pipe_end
rt_v8_axfm_pipe_start:
    push rbp
    mov  rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 32
    mov  qword ptr [rbp - 48], rdi  # theme_dark arg
    mov  qword ptr [rbp - 56], rsi  # hex_mode arg

    # Allocate 32 KB state struct via sys_mmap (9)
    xor  edi, edi
    mov  esi, X_STATE_SZ
    mov  edx, 3
    mov  r10d, 0x22
    mov  r8, -1
    xor  r9d, r9d
    mov  eax, 9
    syscall
    test rax, rax
    js   .xp_err
    mov  rbx, rax                   # rbx = state_ptr (preserved throughout!)

    # Defaults: W=480, H=800, root="."
    mov  dword ptr [rbx + XS_W], X_DEFAULT_W
    mov  dword ptr [rbx + XS_H], X_DEFAULT_H
    lea  rdi, [rbx + XS_CWD]
    lea  rsi, [rip + xstr_dot]
    call .xp_cstr_copy

    # Parse /proc/self/cmdline for "--fb <W> <H> --root <path>"
    mov  edi, X_AT_FDCWD
    lea  rsi, [rip + xstr_cmdline]
    xor  edx, edx
    xor  r10d, r10d
    mov  eax, 257                   # sys_openat
    syscall
    test rax, rax
    js   .xp_after_args
    mov  r12, rax                   # fd
    mov  rdi, r12
    lea  rsi, [rbx + XS_CMDLINE]
    mov  edx, 1020
    xor  eax, eax                   # sys_read
    syscall
    mov  r13, rax
    mov  rdi, r12
    mov  eax, 3                     # sys_close
    syscall
    test r13, r13
    jle  .xp_after_args
    mov  byte ptr [rbx + XS_CMDLINE + r13], 0
    mov  byte ptr [rbx + XS_CMDLINE + r13 + 1], 0

    xor  r14, r14                   # pos in cmdline
.xp_arg_l:
    cmp  r14, r13
    jge  .xp_after_args
    lea  rdi, [rbx + XS_CMDLINE + r14]
    lea  rsi, [rip + xstr_opt_fb]
    call .xp_cstr_eq
    test eax, eax
    jnz  .xp_got_fb
    lea  rdi, [rbx + XS_CMDLINE + r14]
    lea  rsi, [rip + xstr_opt_root]
    call .xp_cstr_eq
    test eax, eax
    jnz  .xp_got_root
    jmp  .xp_arg_next
.xp_got_fb:
    call .xp_adv_arg
    cmp  r14, r13; jge .xp_after_args
    lea  rdi, [rbx + XS_CMDLINE + r14]
    call .xp_atoi
    cmp  eax, 0; jle .xp_fb_skipw
    cmp  eax, X_MAX_DIM; jle .xp_fb_sw
    mov  eax, X_MAX_DIM
.xp_fb_sw:
    mov  dword ptr [rbx + XS_W], eax
.xp_fb_skipw:
    call .xp_adv_arg
    cmp  r14, r13; jge .xp_after_args
    lea  rdi, [rbx + XS_CMDLINE + r14]
    call .xp_atoi
    cmp  eax, 0; jle .xp_arg_next
    cmp  eax, X_MAX_DIM; jle .xp_fb_sh
    mov  eax, X_MAX_DIM
.xp_fb_sh:
    mov  dword ptr [rbx + XS_H], eax
    jmp  .xp_arg_next
.xp_got_root:
    call .xp_adv_arg
    cmp  r14, r13; jge .xp_after_args
    lea  rdi, [rbx + XS_CMDLINE + r14]
    lea  rsi, [rbx + XS_CWD]
    call .xp_sanitize_path
    test eax, eax
    jns  .xp_arg_next
    lea  rdi, [rbx + XS_CWD]
    lea  rsi, [rip + xstr_dot]
    call .xp_cstr_copy
.xp_arg_next:
    call .xp_adv_arg
    jmp  .xp_arg_l

.xp_adv_arg:
    cmp  r14, r13; jge .xaa_d
    cmp  byte ptr [rbx + XS_CMDLINE + r14], 0
    je   .xaa_z
    inc  r14; jmp .xp_adv_arg
.xaa_z:
    inc  r14
.xaa_d:
    ret

.xp_after_args:
    # Compute scale = clamp(W / 360, 1, 3)
    mov  eax, dword ptr [rbx + XS_W]
    xor  edx, edx
    mov  ecx, 360
    div  ecx
    cmp  eax, 1; jge .xs_hi; mov eax, 1
.xs_hi:
    cmp  eax, 3; jle .xs_ok; mov eax, 3
.xs_ok:
    mov  dword ptr [rbx + XS_SCALE], eax

    # Theme & hex mode from caller args
    mov  eax, 1
    cmp  qword ptr [rbp - 48], 0
    jne  .xt_ok
    xor  eax, eax
.xt_ok:
    mov  dword ptr [rbx + XS_THEME], eax
    xor  eax, eax
    cmp  qword ptr [rbp - 56], 0
    je   .xh_ok
    mov  eax, 1
.xh_ok:
    mov  dword ptr [rbx + XS_HEX], eax

    call .xp_compute_layout
    call .xp_scan_dir
    call .xp_load_preview

    # mmap framebuffer (W * H * 4)
    mov  eax, dword ptr [rbx + XS_W]
    mov  ecx, dword ptr [rbx + XS_H]
    imul rax, rcx
    shl  rax, 2
    mov  qword ptr [rbx + XS_FB_BYTES], rax
    mov  ecx, dword ptr [rbx + XS_W]
    shl  ecx, 2
    mov  dword ptr [rbx + XS_STRIDE], ecx

    xor  edi, edi
    mov  rsi, rax
    mov  edx, 3
    mov  r10d, 0x22
    mov  r8, -1
    xor  r9d, r9d
    mov  eax, 9
    syscall
    test rax, rax
    js   .xp_fail_state
    mov  qword ptr [rbx + XS_FB_PTR], rax
    mov  r12, rax                   # r12 = pixels
    mov  r15d, dword ptr [rbx + XS_STRIDE]

    mov  edi, XDF_FULL
    call .xp_mark_dirty

.xp_draw_send:
    call .xp_render_dirty
    call .xp_write_fb
    test eax, eax
    js   .xp_exit_ok

.xp_read_line:
    xor  r13d, r13d
.xp_rb_l:
    cmp  r13d, 126; jge .xp_rb_end
    xor  edi, edi
    lea  rsi, [rbx + XS_LINE_BUF + r13]
    mov  edx, 1
    xor  eax, eax
    syscall
    cmp  rax, 0; jle .xp_rb_eof
    movzx ecx, byte ptr [rbx + XS_LINE_BUF + r13]
    inc  r13d
    cmp  ecx, 10; je .xp_rb_end
    jmp  .xp_rb_l
.xp_rb_eof:
    test r13d, r13d; jz .xp_exit_ok
.xp_rb_end:
    mov  byte ptr [rbx + XS_LINE_BUF + r13], 0
    lea  r14, [rbx + XS_LINE_BUF]
.xp_sk:
    movzx ecx, byte ptr [r14]
    cmp  ecx, ' '; je .xp_ska
    cmp  ecx, 13;  je .xp_ska
    jmp  .xp_cmd
.xp_ska:
    inc  r14; jmp .xp_sk
.xp_cmd:
    movzx ecx, byte ptr [r14]
    cmp  ecx, 'Q'; je .xp_exit_ok
    cmp  ecx, 'q'; je .xp_exit_ok
    cmp  ecx, 'U'; je .xp_cmd_u
    cmp  ecx, 'u'; je .xp_cmd_u
    cmp  ecx, 'M'; je .xp_cmd_m
    cmp  ecx, 'm'; je .xp_cmd_m
    cmp  ecx, 'T'; je .xp_cmd_t
    cmp  ecx, 't'; je .xp_cmd_t
    jmp  .xp_read_line

.xp_cmd_u:
    mov  dword ptr [rbx + XS_DRAG_ACT], 0
    mov  dword ptr [rbx + XS_DRAG_ACC], 0
    jmp  .xp_read_line

.xp_cmd_m:
    inc  r14
    call .xp_parse_int
    mov  edi, eax
    call .xp_parse_int
    mov  esi, eax
    call .xp_handle_move
    jmp  .xp_draw_send

.xp_cmd_t:
    inc  r14
    call .xp_parse_int
    mov  edi, eax
    call .xp_parse_int
    mov  esi, eax
    call .xp_handle_tap
    test eax, eax
    jnz  .xp_exit_ok
    jmp  .xp_draw_send

.xp_exit_ok:
    mov  rdi, qword ptr [rbx + XS_FB_PTR]
    mov  rsi, qword ptr [rbx + XS_FB_BYTES]
    test rdi, rdi; jz .xp_unmap_st
    mov  eax, 11
    syscall
.xp_unmap_st:
    mov  rdi, rbx
    mov  esi, X_STATE_SZ
    mov  eax, 11
    syscall
    xor  eax, eax
    add  rsp, 32
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret

.xp_fail_state:
    mov  rdi, rbx; mov esi, X_STATE_SZ; mov eax, 11; syscall
.xp_err:
    mov  eax, 1
    add  rsp, 32
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    leave
    ret

.xp_compute_layout:
    mov  r8d, dword ptr [rbx + XS_W]
    mov  r9d, dword ptr [rbx + XS_H]
    mov  r10d, dword ptr [rbx + XS_SCALE]
    mov  eax, 8;   imul eax, r10d; mov dword ptr [rbx + XL_FONT_W], eax
    mov  eax, 16;  imul eax, r10d; mov dword ptr [rbx + XL_FONT_H], eax
    mov  eax, 56;  imul eax, r10d; mov dword ptr [rbx + XL_TB_H], eax
    mov  eax, 64;  imul eax, r10d; mov dword ptr [rbx + XL_PATH_Y], eax
    mov  eax, 32;  imul eax, r10d; mov dword ptr [rbx + XL_PATH_H], eax
    mov  eax, 104; imul eax, r10d; mov dword ptr [rbx + XL_PANE_Y], eax
    mov  eax, 36;  imul eax, r10d; mov dword ptr [rbx + XL_STAT_H], eax
    mov  ecx, r9d; sub ecx, eax; mov dword ptr [rbx + XL_STAT_Y], ecx
    mov  eax, ecx; sub eax, dword ptr [rbx + XL_PANE_Y]
    mov  edx, 8; imul edx, r10d; sub eax, edx
    cmp  eax, 64; jge .xcl_ph; mov eax, 64
.xcl_ph:
    mov  dword ptr [rbx + XL_PANE_H], eax
    mov  dword ptr [rbx + XL_LEFT_X], edx
    mov  eax, r8d; imul eax, 43; push rdx; xor edx, edx; mov ecx, 100; div ecx; pop rdx
    mov  dword ptr [rbx + XL_LEFT_W], eax
    lea  ecx, [edx + eax]; add ecx, edx
    mov  dword ptr [rbx + XL_RIGHT_X], ecx
    mov  eax, r8d; sub eax, ecx; sub eax, edx
    mov  dword ptr [rbx + XL_RIGHT_W], eax
    mov  eax, 48; imul eax, r10d; mov dword ptr [rbx + XL_ROW_H], eax
    mov  eax, 32; imul eax, r10d; add eax, dword ptr [rbx + XL_PANE_Y]
    mov  dword ptr [rbx + XL_LIST_Y], eax
    mov  ecx, dword ptr [rbx + XL_PANE_H]
    add  ecx, dword ptr [rbx + XL_PANE_Y]
    sub  ecx, eax; sub ecx, edx
    cmp  ecx, dword ptr [rbx + XL_ROW_H]; jge .xcl_vr; mov ecx, dword ptr [rbx + XL_ROW_H]
.xcl_vr:
    mov  eax, ecx; xor edx, edx; div dword ptr [rbx + XL_ROW_H]
    cmp  eax, 1; jge .xcl_vok; mov eax, 1
.xcl_vok:
    mov  dword ptr [rbx + XL_VIS_ROWS], eax
    ret

.xp_handle_tap:
    push r12; push r13; push r14; push r15
    mov  r12d, edi                  # x
    mov  r13d, esi                  # y
    mov  dword ptr [rbx + XS_DRAG_Y], r13d
    mov  dword ptr [rbx + XS_DRAG_ACC], 0
    mov  dword ptr [rbx + XS_DRAG_ACT], 1
    mov  r14d, dword ptr [rbx + XS_W]
    mov  r15d, dword ptr [rbx + XS_SCALE]

    # Top toolbar y in [12*s, 44*s]
    mov  eax, 12; imul eax, r15d
    cmp  r13d, eax; jl .xt_chk_hex
    mov  eax, 44; imul eax, r15d
    cmp  r13d, eax; jg .xt_chk_hex
    # [EXIT] [W-76*s, W-12*s]
    mov  eax, 76; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jl .xt_thm
    mov  eax, 12; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jg .xt_thm
    mov  eax, 1; jmp .xt_ret
.xt_thm:
    mov  eax, 144; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jl .xt_refr
    mov  eax, 84; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jg .xt_refr
    xor  dword ptr [rbx + XS_THEME], 1
    mov  edi, XDF_FULL; call .xp_mark_dirty
    xor  eax, eax; jmp .xt_ret
.xt_refr:
    mov  eax, 208; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jl .xt_back
    mov  eax, 152; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jg .xt_back
    call .xp_scan_dir; call .xp_load_preview
    mov  edi, XDF_FULL; call .xp_mark_dirty
    xor  eax, eax; jmp .xt_ret
.xt_back:
    mov  eax, 272; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jl .xt_chk_hex
    mov  eax, 216; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jg .xt_chk_hex
    lea  rdi, [rbx + XS_PREV_CWD]; lea rsi, [rbx + XS_CWD]; call .xp_cstr_copy
    call .xp_go_parent
    call .xp_scan_dir
    test eax, eax; jns .xt_back_ok
    lea  rdi, [rbx + XS_CWD]; lea rsi, [rbx + XS_PREV_CWD]; call .xp_cstr_copy
.xt_back_ok:
    call .xp_load_preview
    mov  edi, XDF_FULL; call .xp_mark_dirty
    xor  eax, eax; jmp .xt_ret

.xt_chk_hex:
    mov  eax, 88; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jl .xt_list
    mov  eax, 16; imul eax, r15d; mov ecx, r14d; sub ecx, eax
    cmp  r12d, ecx; jg .xt_list
    mov  ecx, dword ptr [rbx + XL_PANE_Y]
    mov  eax, 4; imul eax, r15d; add eax, ecx
    cmp  r13d, eax; jl .xt_list
    mov  eax, 32; imul eax, r15d; add eax, ecx
    cmp  r13d, eax; jg .xt_list
    xor  dword ptr [rbx + XS_HEX], 1
    mov  edi, (XDF_PREVIEW | XDF_STATUS); call .xp_mark_dirty
    xor  eax, eax; jmp .xt_ret

.xt_list:
    mov  eax, dword ptr [rbx + XL_LEFT_X]
    cmp  r12d, eax; jl .xt_done
    add  eax, dword ptr [rbx + XL_LEFT_W]
    cmp  r12d, eax; jge .xt_done
    mov  eax, dword ptr [rbx + XL_LIST_Y]
    cmp  r13d, eax; jl .xt_done
    mov  ecx, dword ptr [rbx + XL_VIS_ROWS]
    imul ecx, dword ptr [rbx + XL_ROW_H]
    add  ecx, eax
    cmp  r13d, ecx; jge .xt_done
    mov  eax, r13d; sub eax, dword ptr [rbx + XL_LIST_Y]
    xor  edx, edx; div dword ptr [rbx + XL_ROW_H]
    add  eax, dword ptr [rbx + XS_SCROLL]
    test eax, eax; js .xt_done
    cmp  eax, dword ptr [rbx + XS_CNT]; jge .xt_done
    cmp  eax, X_MAX_ENTRIES; jge .xt_done
    mov  ecx, dword ptr [rbx + XS_SEL]
    cmp  eax, ecx; jne .xt_sel_new
    # Re-tap dir -> enter (with rollback on overflow or failed openat)
    imul rdx, rax, X_ENTRY_SZ
    cmp  byte ptr [rbx + XS_ENTRIES + rdx + 56], X_DT_DIR
    jne  .xt_done
    mov  edi, eax
    call .xp_enter_dir
    test eax, eax; js .xt_done
    call .xp_scan_dir
    test eax, eax; jns .xt_enter_ok
    lea  rdi, [rbx + XS_CWD]; lea rsi, [rbx + XS_PREV_CWD]; call .xp_cstr_copy
.xt_enter_ok:
    call .xp_load_preview
    mov  edi, XDF_FULL; call .xp_mark_dirty
    xor  eax, eax; jmp .xt_ret
.xt_sel_new:
    mov  dword ptr [rbx + XS_SEL_PREV], ecx
    mov  dword ptr [rbx + XS_SEL], eax
    call .xp_load_preview
    mov  edi, (XDF_LIST | XDF_PREVIEW | XDF_PATHBAR); call .xp_mark_dirty
.xt_done:
    xor  eax, eax
.xt_ret:
    pop  r15; pop r14; pop r13; pop r12
    ret

.xp_handle_move:
    cmp  dword ptr [rbx + XS_DRAG_ACT], 0
    jne  .xm_go
    mov  dword ptr [rbx + XS_DRAG_ACT], 1
    mov  dword ptr [rbx + XS_DRAG_Y], esi
    mov  dword ptr [rbx + XS_DRAG_ACC], 0
    ret
.xm_go:
    mov  eax, dword ptr [rbx + XS_DRAG_Y]
    sub  eax, esi
    mov  dword ptr [rbx + XS_DRAG_Y], esi
    add  eax, dword ptr [rbx + XS_DRAG_ACC]
    mov  ecx, dword ptr [rbx + XL_ROW_H]
    cdq; idiv ecx                   # eax = delta rows, edx = remainder
    mov  dword ptr [rbx + XS_DRAG_ACC], edx
    test eax, eax; jz .xm_d
    mov  ecx, dword ptr [rbx + XS_SCROLL]
    add  ecx, eax
    mov  r8d, dword ptr [rbx + XS_CNT]
    sub  r8d, dword ptr [rbx + XL_VIS_ROWS]
    cmp  r8d, 0; jge .xm_cm; xor r8d, r8d
.xm_cm:
    cmp  ecx, 0; jge .xm_cl; xor ecx, ecx
.xm_cl:
    cmp  ecx, r8d; jle .xm_ch; mov ecx, r8d
.xm_ch:
    mov  r9d, ecx; sub r9d, dword ptr [rbx + XS_SCROLL]
    test r9d, r9d; jz .xm_d
    mov  dword ptr [rbx + XS_SCROLL], ecx
    add  dword ptr [rbx + XS_SHIFT_ROWS], r9d
    mov  edi, (XDF_LIST | XDF_SHIFT); call .xp_mark_dirty
.xm_d:
    ret

.xp_mark_dirty:
    or   dword ptr [rbx + XS_DIRTY_FLAGS], edi
    mov  dword ptr [rbx + XS_DIRTY_ACT], 1
    ret

.xp_render_dirty:
    cmp  dword ptr [rbx + XS_DIRTY_ACT], 0
    je   .xrd_clean
    call .xp_load_pal
    test dword ptr [rbx + XS_DIRTY_FLAGS], XDF_FULL
    jz   .xrd_part
    # Full redraw
    xor edi, edi; xor esi, esi
    mov edx, dword ptr [rbx + XS_W]; mov ecx, dword ptr [rbx + XS_H]
    mov r8d, dword ptr [rbx + XP_BG]; call .xp_fill_rect
    call .xp_draw_topbar
    call .xp_draw_pathbar
    call .xp_draw_list_pane
    call .xp_draw_right_pane
    call .xp_draw_status_bar
    jmp  .xrd_done
.xrd_part:
    test dword ptr [rbx + XS_DIRTY_FLAGS], XDF_PATHBAR
    jz   .xrd_l; call .xp_draw_pathbar
.xrd_l:
    test dword ptr [rbx + XS_DIRTY_FLAGS], XDF_LIST
    jz   .xrd_p
    test dword ptr [rbx + XS_DIRTY_FLAGS], XDF_SHIFT
    jz   .xrd_rows
    call .xp_draw_list_pane
    jmp  .xrd_p
.xrd_rows:
    mov edi, dword ptr [rbx + XS_SEL_PREV]; call .xp_draw_row
    mov edi, dword ptr [rbx + XS_SEL]; call .xp_draw_row
    call .xp_draw_scrollbar
.xrd_p:
    test dword ptr [rbx + XS_DIRTY_FLAGS], XDF_PREVIEW
    jz   .xrd_s; call .xp_draw_right_pane
.xrd_s:
    test dword ptr [rbx + XS_DIRTY_FLAGS], XDF_STATUS
    jz   .xrd_done; call .xp_draw_status_bar
.xrd_done:
    mov  dword ptr [rbx + XS_DIRTY_ACT], 0
    mov  dword ptr [rbx + XS_DIRTY_FLAGS], 0
    mov  dword ptr [rbx + XS_SHIFT_ROWS], 0
    mov  eax, dword ptr [rbx + XS_SEL]
    mov  dword ptr [rbx + XS_SEL_PREV], eax
    mov  eax, 1; ret
.xrd_clean:
    xor  eax, eax; ret

.xp_load_pal:
    cmp  dword ptr [rbx + XS_THEME], 0
    je   .xpl_lt
    mov  dword ptr [rbx + XP_BG],     0xff0d1117
    mov  dword ptr [rbx + XP_TOPBAR], 0xff161b22
    mov  dword ptr [rbx + XP_PANEL],  0xff1c2128
    mov  dword ptr [rbx + XP_BORDER], 0xff30363d
    mov  dword ptr [rbx + XP_TEXT],   0xffe6edf3
    mov  dword ptr [rbx + XP_MUTED],  0xff8b949e
    mov  dword ptr [rbx + XP_ACCENT], 0xff58a6ff
    mov  dword ptr [rbx + XP_SEL_BG], 0xff1f3a5f
    mov  dword ptr [rbx + XP_BTN_BG], 0xff262c36
    mov  dword ptr [rbx + XP_GREEN],  0xff3fb950
    ret
.xpl_lt:
    mov  dword ptr [rbx + XP_BG],     0xfff6f8fa
    mov  dword ptr [rbx + XP_TOPBAR], 0xffffffff
    mov  dword ptr [rbx + XP_PANEL],  0xffffffff
    mov  dword ptr [rbx + XP_BORDER], 0xffd0d7de
    mov  dword ptr [rbx + XP_TEXT],   0xff1f2328
    mov  dword ptr [rbx + XP_MUTED],  0xff57606a
    mov  dword ptr [rbx + XP_ACCENT], 0xff0969da
    mov  dword ptr [rbx + XP_SEL_BG], 0xffddf4ff
    mov  dword ptr [rbx + XP_BTN_BG], 0xffeef2f6
    mov  dword ptr [rbx + XP_GREEN],  0xff1a7f37
    ret

.xp_draw_topbar:
    push r13; push r14
    mov  r13d, dword ptr [rbx + XS_W]
    mov  r14d, dword ptr [rbx + XS_SCALE]
    xor edi, edi; xor esi, esi; mov edx, r13d; mov ecx, dword ptr [rbx + XL_TB_H]; mov r8d, dword ptr [rbx + XP_TOPBAR]; call .xp_fill_rect
    xor edi, edi; mov esi, dword ptr [rbx + XL_TB_H]; dec esi; mov edx, r13d; mov ecx, 1; mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_fill_rect
    mov edi, 14; imul edi, r14d; mov esi, 20; imul esi, r14d; lea rdx, [rip + xstr_title]; mov r8d, dword ptr [rbx + XP_ACCENT]; call .xp_draw_text
    # BACK, REFR, THEME, EXIT
    mov eax, 272; imul eax, r14d; mov edi, r13d; sub edi, eax; mov edx, 56; imul edx, r14d; lea r9, [rip + xstr_back]; mov r10d, dword ptr [rbx + XP_TEXT]; call .xp_tb_btn
    mov eax, 208; imul eax, r14d; mov edi, r13d; sub edi, eax; mov edx, 56; imul edx, r14d; lea r9, [rip + xstr_refr]; mov r10d, dword ptr [rbx + XP_TEXT]; call .xp_tb_btn
    mov eax, 144; imul eax, r14d; mov edi, r13d; sub edi, eax; mov edx, 60; imul edx, r14d; lea r9, [rip + xstr_thm];  mov r10d, dword ptr [rbx + XP_ACCENT]; call .xp_tb_btn
    mov eax, 76;  imul eax, r14d; mov edi, r13d; sub edi, eax; mov edx, 64; imul edx, r14d; lea r9, [rip + xstr_exit]; mov r10d, dword ptr [rbx + XP_TEXT]; call .xp_tb_btn
    pop r14; pop r13; ret

.xp_tb_btn:
    push rdi; push rdx; push r9; push r10
    mov esi, 12; imul esi, dword ptr [rbx + XS_SCALE]
    mov ecx, 32; imul ecx, dword ptr [rbx + XS_SCALE]
    mov r8d, dword ptr [rbx + XP_BTN_BG]; call .xp_fill_rect
    mov rdx, qword ptr [rsp + 16]; mov rdi, qword ptr [rsp + 24]
    mov esi, 12; imul esi, dword ptr [rbx + XS_SCALE]
    mov ecx, 32; imul ecx, dword ptr [rbx + XS_SCALE]
    mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_stroke_rect
    pop r10; pop r9; pop rdx; pop rdi
    mov eax, 10; imul eax, dword ptr [rbx + XS_SCALE]; add edi, eax
    mov esi, 20; imul esi, dword ptr [rbx + XS_SCALE]
    mov rdx, r9; mov r8d, r10d; call .xp_draw_text
    ret

.xp_draw_pathbar:
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, 8; imul edi, r10d
    mov esi, dword ptr [rbx + XL_PATH_Y]
    mov edx, dword ptr [rbx + XS_W]; mov eax, 16; imul eax, r10d; sub edx, eax
    mov ecx, dword ptr [rbx + XL_PATH_H]
    push rdi; push rsi; push rdx; push rcx
    mov r8d, dword ptr [rbx + XP_PANEL]; call .xp_fill_rect
    pop rcx; pop rdx; pop rsi; pop rdi
    mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_stroke_rect
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, 18; imul edi, r10d
    mov esi, dword ptr [rbx + XL_PATH_Y]; mov eax, 8; imul eax, r10d; add esi, eax
    lea rdx, [rbx + XS_CWD]; mov r8d, dword ptr [rbx + XP_TEXT]; call .xp_draw_text
    mov eax, dword ptr [rbx + XS_CNT]; test eax, eax; jz .xpb_d
    mov ecx, dword ptr [rbx + XS_SEL]; imul rdx, rcx, X_ENTRY_SZ
    lea rdx, [rbx + XS_ENTRIES + rdx]
    mov edi, dword ptr [rbx + XL_RIGHT_X]
    mov esi, dword ptr [rbx + XL_PATH_Y]; mov eax, 8; imul eax, dword ptr [rbx + XS_SCALE]; add esi, eax
    mov r8d, dword ptr [rbx + XP_ACCENT]; call .xp_draw_text
.xpb_d:
    ret

.xp_draw_list_pane:
    push r13; push r14
    mov edi, dword ptr [rbx + XL_LEFT_X]; mov esi, dword ptr [rbx + XL_PANE_Y]
    mov edx, dword ptr [rbx + XL_LEFT_W]; mov ecx, dword ptr [rbx + XL_PANE_H]
    push rdi; push rsi; push rdx; push rcx
    mov r8d, dword ptr [rbx + XP_PANEL]; call .xp_fill_rect
    pop rcx; pop rdx; pop rsi; pop rdi
    mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_stroke_rect
    lea rdi, [rbx + XS_TMP_STR]; lea rsi, [rip + xstr_files_pfx]; call .xp_cstr_copy
    lea rdi, [rbx + XS_TMP_STR]; mov esi, dword ptr [rbx + XS_CNT]; call .xp_append_u32
    lea rdi, [rbx + XS_TMP_STR]; lea rsi, [rip + xstr_rparen]; call .xp_cstr_cat
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, dword ptr [rbx + XL_LEFT_X]; mov eax, 10; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_PANE_Y]; mov eax, 9;  imul eax, r10d; add esi, eax
    lea rdx, [rbx + XS_TMP_STR]; mov r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    mov edi, dword ptr [rbx + XL_LEFT_X]; mov esi, dword ptr [rbx + XL_LIST_Y]; sub esi, 2
    mov edx, dword ptr [rbx + XL_LEFT_W]; mov ecx, 1; mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_fill_rect
    call .xp_draw_scrollbar
    mov r13d, dword ptr [rbx + XS_SCROLL]
    mov r14d, r13d; add r14d, dword ptr [rbx + XL_VIS_ROWS]
.xdlp_l:
    cmp r13d, r14d; jge .xdlp_d
    mov edi, r13d; call .xp_draw_row
    inc r13d; jmp .xdlp_l
.xdlp_d:
    pop r14; pop r13; ret

.xp_draw_scrollbar:
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, dword ptr [rbx + XL_LEFT_X]; add edi, dword ptr [rbx + XL_LEFT_W]
    mov edx, 6; imul edx, r10d; sub edi, edx; sub edi, 2
    mov esi, dword ptr [rbx + XL_LIST_Y]
    mov ecx, dword ptr [rbx + XL_PANE_H]; add ecx, dword ptr [rbx + XL_PANE_Y]; sub ecx, esi; sub ecx, 4
    push rdi; push rsi; push rdx; push rcx
    mov r8d, dword ptr [rbx + XP_BG]; call .xp_fill_rect
    pop rcx; pop rdx; pop rsi; pop rdi
    mov eax, 48; imul eax, dword ptr [rbx + XS_SCALE]
    cmp eax, ecx; jle .xsb_ok; mov eax, ecx
.xsb_ok:
    mov r9d, ecx; sub r9d, eax      # range
    mov r10d, dword ptr [rbx + XS_CNT]
    cmp r10d, 1; jle .xsb_p0
    push rdx; push rax
    mov eax, r9d; imul eax, dword ptr [rbx + XS_SEL]
    dec r10d; xor edx, edx; div r10d
    add esi, eax
    pop rax; pop rdx
.xsb_p0:
    mov ecx, eax; mov r8d, dword ptr [rbx + XP_ACCENT]; call .xp_fill_rect
    ret

.xp_draw_row:
    push r13; push r14
    mov r13d, edi                   # entry idx
    mov r14d, r13d; sub r14d, dword ptr [rbx + XS_SCROLL]
    test r14d, r14d; js .xdr_d
    cmp r14d, dword ptr [rbx + XL_VIS_ROWS]; jge .xdr_d
    imul r14d, dword ptr [rbx + XL_ROW_H]
    add  r14d, dword ptr [rbx + XL_LIST_Y]
    mov  r10d, dword ptr [rbx + XS_SCALE]
    mov  edi, dword ptr [rbx + XL_LEFT_X]; add edi, 2
    mov  esi, r14d
    mov  edx, dword ptr [rbx + XL_LEFT_W]; mov eax, 10; imul eax, r10d; sub edx, eax
    mov  ecx, dword ptr [rbx + XL_ROW_H]; dec ecx
    mov  r8d, dword ptr [rbx + XP_PANEL]
    cmp  r13d, dword ptr [rbx + XS_SEL]; jne .xdr_bg
    mov  r8d, dword ptr [rbx + XP_SEL_BG]
.xdr_bg:
    call .xp_fill_rect
    cmp  r13d, dword ptr [rbx + XS_CNT]; jge .xdr_d
    cmp  r13d, dword ptr [rbx + XS_SEL]; jne .xdr_txt
    mov  edi, dword ptr [rbx + XL_LEFT_X]; add edi, 2
    mov  esi, r14d
    mov  edx, 4; imul edx, dword ptr [rbx + XS_SCALE]
    mov  ecx, dword ptr [rbx + XL_ROW_H]; sub ecx, 2
    mov  r8d, dword ptr [rbx + XP_ACCENT]; call .xp_fill_rect
.xdr_txt:
    imul rax, r13, X_ENTRY_SZ
    lea  rdx, [rbx + XS_ENTRIES + rax]
    mov  r10d, dword ptr [rbx + XS_SCALE]
    mov  r8d, dword ptr [rbx + XP_TEXT]
    cmp  byte ptr [rdx + 56], X_DT_DIR; jne .xdr_nm
    mov  r8d, dword ptr [rbx + XP_ACCENT]
.xdr_nm:
    mov  edi, dword ptr [rbx + XL_LEFT_X]; mov eax, 12; imul eax, r10d; add edi, eax
    mov  esi, r14d; mov eax, 6; imul eax, r10d; add esi, eax
    call .xp_draw_text
    imul rax, r13, X_ENTRY_SZ
    lea  r9, [rbx + XS_ENTRIES + rax]
    cmp  byte ptr [r9 + 56], X_DT_DIR; je .xdr_dir
    mov  rdi, qword ptr [r9 + 48]; lea rsi, [rbx + XS_TMP_STR]; call .xp_fmt_size
    lea  rdx, [rbx + XS_TMP_STR]; jmp .xdr_sz
.xdr_dir:
    lea  rdx, [rip + xstr_dir_tag]
.xdr_sz:
    mov  r10d, dword ptr [rbx + XS_SCALE]
    mov  edi, dword ptr [rbx + XL_LEFT_X]; mov eax, 12; imul eax, r10d; add edi, eax
    mov  esi, r14d; mov eax, 24; imul eax, r10d; add esi, eax
    mov  r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    mov  r10d, dword ptr [rbx + XS_SCALE]
    mov  edi, dword ptr [rbx + XL_LEFT_X]; mov eax, 6; imul eax, r10d; add edi, eax
    mov  esi, r14d; add esi, dword ptr [rbx + XL_ROW_H]; sub esi, 2
    mov  edx, dword ptr [rbx + XL_LEFT_W]; mov eax, 16; imul eax, r10d; sub edx, eax
    mov  ecx, 1; mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_fill_rect
.xdr_d:
    pop r14; pop r13; ret

.xp_draw_right_pane:
    push r13; push r14
    mov r13d, dword ptr [rbx + XL_RIGHT_X]
    mov r14d, dword ptr [rbx + XL_RIGHT_W]
    mov edi, r13d; mov esi, dword ptr [rbx + XL_PANE_Y]; mov edx, r14d; mov ecx, dword ptr [rbx + XL_PANE_H]
    push rdi; push rsi; push rdx; push rcx
    mov r8d, dword ptr [rbx + XP_PANEL]; call .xp_fill_rect
    pop rcx; pop rdx; pop rsi; pop rdi
    mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_stroke_rect
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, r13d; mov eax, 12; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_PANE_Y]; mov eax, 9; imul eax, r10d; add esi, eax
    lea rdx, [rip + xstr_prev_hdr]; mov r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    # [HEX]/[TXT] button
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, dword ptr [rbx + XS_W]; mov eax, 88; imul eax, r10d; sub edi, eax
    mov esi, dword ptr [rbx + XL_PANE_Y]; mov eax, 6; imul eax, r10d; add esi, eax
    mov edx, 72; imul edx, r10d
    mov ecx, 24; imul ecx, r10d
    push rdi; push rsi; push rdx; push rcx
    mov r8d, dword ptr [rbx + XP_BTN_BG]; call .xp_fill_rect
    pop rcx; pop rdx; pop rsi; pop rdi
    mov r8d, dword ptr [rbx + XP_ACCENT]; call .xp_stroke_rect
    lea rdx, [rip + xstr_btn_hex]
    cmp dword ptr [rbx + XS_HEX], 0; je .xrp_bl
    lea rdx, [rip + xstr_btn_txt]
.xrp_bl:
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, dword ptr [rbx + XS_W]; mov eax, 76; imul eax, r10d; sub edi, eax
    mov esi, dword ptr [rbx + XL_PANE_Y]; mov eax, 10; imul eax, r10d; add esi, eax
    mov r8d, dword ptr [rbx + XP_ACCENT]; call .xp_draw_text
    mov edi, r13d; mov esi, dword ptr [rbx + XL_LIST_Y]; sub esi, 2
    mov edx, r14d; mov ecx, 1; mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_fill_rect
    # Metadata
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, r13d; mov eax, 12; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_LIST_Y]; mov eax, 12; imul eax, r10d; add esi, eax
    lea rdx, [rip + xstr_m_name]; mov r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    cmp dword ptr [rbx + XS_CNT], 0; je .xrp_body
    mov eax, dword ptr [rbx + XS_SEL]; imul rax, rax, X_ENTRY_SZ
    lea rdx, [rbx + XS_ENTRIES + rax]
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, r13d; mov eax, 60; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_LIST_Y]; mov eax, 12; imul eax, r10d; add esi, eax
    mov r8d, dword ptr [rbx + XP_TEXT]; call .xp_draw_text
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, r13d; mov eax, 12; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_LIST_Y]; mov eax, 34; imul eax, r10d; add esi, eax
    lea rdx, [rip + xstr_m_size]; mov r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    mov rdi, qword ptr [rbx + XS_SEL_SIZE]; lea rsi, [rbx + XS_TMP_STR]; call .xp_fmt_size
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, r13d; mov eax, 60; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_LIST_Y]; mov eax, 34; imul eax, r10d; add esi, eax
    lea rdx, [rbx + XS_TMP_STR]; mov r8d, dword ptr [rbx + XP_TEXT]; call .xp_draw_text
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, r13d; mov eax, 12; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_LIST_Y]; mov eax, 56; imul eax, r10d; add esi, eax
    lea rdx, [rip + xstr_m_safe]; mov r8d, dword ptr [rbx + XP_GREEN]; call .xp_draw_text
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, r13d; mov eax, 10; imul eax, r10d; add edi, eax
    mov esi, dword ptr [rbx + XL_LIST_Y]; mov eax, 82; imul eax, r10d; add esi, eax
    mov edx, r14d; mov eax, 20; imul eax, r10d; sub edx, eax
    mov ecx, 1; mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_fill_rect
.xrp_body:
    cmp dword ptr [rbx + XS_HEX], 0; jne .xrp_hex
    call .xp_draw_txt_prev; jmp .xrp_d
.xrp_hex:
    call .xp_draw_hex_prev
.xrp_d:
    pop r14; pop r13; ret

.xp_draw_txt_prev:
    push r13; push r14; push r15
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov r13d, dword ptr [rbx + XL_LIST_Y]; mov eax, 96; imul eax, r10d; add r13d, eax
    mov r14d, dword ptr [rbx + XS_PREV_LEN]
    test r14d, r14d; jnz .xdtp_go
    mov edi, dword ptr [rbx + XL_RIGHT_X]; mov eax, 12; imul eax, r10d; add edi, eax
    mov esi, r13d; lea rdx, [rip + xstr_dir_hint]; mov r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    jmp .xdtp_d
.xdtp_go:
    mov eax, dword ptr [rbx + XL_RIGHT_W]; mov ecx, 24; imul ecx, r10d; sub eax, ecx
    xor edx, edx; div dword ptr [rbx + XL_FONT_W]
    cmp eax, 48; jle .xdtp_mc; mov eax, 48
.xdtp_mc:
    mov r15d, eax                   # max_cols
    xor r9d, r9d                    # src off
.xdtp_ln:
    cmp r9d, r14d; jge .xdtp_d
    mov eax, dword ptr [rbx + XL_STAT_Y]; mov ecx, 28; imul ecx, dword ptr [rbx + XS_SCALE]; sub eax, ecx
    cmp r13d, eax; jge .xdtp_d
    xor r10d, r10d                  # col
.xdtp_ch:
    cmp r9d, r14d; jge .xdtp_em
    cmp r10d, r15d; jge .xdtp_em
    movzx eax, byte ptr [rbx + XS_PREV_BUF + r9]
    inc r9d
    cmp eax, 10; je .xdtp_em
    cmp eax, 13; je .xdtp_ch
    cmp eax, 32; jl .xdtp_dot
    cmp eax, 126; jg .xdtp_dot
    jmp .xdtp_st
.xdtp_dot:
    mov eax, '.'
.xdtp_st:
    mov byte ptr [rbx + XS_TMP_STR + r10], al
    inc r10d; jmp .xdtp_ch
.xdtp_em:
    mov byte ptr [rbx + XS_TMP_STR + r10], 0
    push r9
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, dword ptr [rbx + XL_RIGHT_X]; mov eax, 12; imul eax, r10d; add edi, eax
    mov esi, r13d; lea rdx, [rbx + XS_TMP_STR]; mov r8d, dword ptr [rbx + XP_TEXT]; call .xp_draw_text
    pop r9
    mov eax, 22; imul eax, dword ptr [rbx + XS_SCALE]; add r13d, eax
    jmp .xdtp_ln
.xdtp_d:
    pop r15; pop r14; pop r13; ret

.xp_draw_hex_prev:
    push r13; push r14
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov r13d, dword ptr [rbx + XL_LIST_Y]; mov eax, 92; imul eax, r10d; add r13d, eax
    mov edi, dword ptr [rbx + XL_RIGHT_X]; mov eax, 10; imul eax, r10d; add edi, eax
    mov esi, r13d
    mov edx, dword ptr [rbx + XL_RIGHT_W]; mov eax, 20; imul eax, r10d; sub edx, eax
    mov ecx, 24; imul ecx, r10d; mov r8d, dword ptr [rbx + XP_SEL_BG]; call .xp_fill_rect
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, dword ptr [rbx + XL_RIGHT_X]; mov eax, 14; imul eax, r10d; add edi, eax
    mov esi, r13d; mov eax, 4; imul eax, r10d; add esi, eax
    lea rdx, [rip + xstr_h0]; mov r8d, dword ptr [rbx + XP_ACCENT]; call .xp_draw_text
    mov eax, 32; imul eax, dword ptr [rbx + XS_SCALE]; add r13d, eax
    mov r14d, dword ptr [rbx + XS_PREV_LEN]
    xor r9d, r9d
.xdhp_l:
    cmp r9d, r14d; jge .xdhp_d
    mov eax, dword ptr [rbx + XL_STAT_Y]; mov ecx, 28; imul ecx, dword ptr [rbx + XS_SCALE]; sub eax, ecx
    cmp r13d, eax; jge .xdhp_d
    mov edi, r9d; lea rsi, [rbx + XS_TMP_STR]; call .xp_fmt_hex16
    mov byte ptr [rbx + XS_TMP_STR + 4], ':'
    mov r10d, 5; xor r11d, r11d
    lea r8, [rip + xstr_hex]
.xdhp_b:
    cmp r11d, 6; jge .xdhp_em
    lea eax, [r9d + r11d]; cmp eax, r14d; jge .xdhp_em
    mov byte ptr [rbx + XS_TMP_STR + r10], ' '; inc r10d
    movzx eax, byte ptr [rbx + XS_PREV_BUF + rax]
    mov ecx, eax; shr ecx, 4; movzx ecx, byte ptr [r8 + rcx]
    mov byte ptr [rbx + XS_TMP_STR + r10], cl; inc r10d
    and eax, 15; movzx ecx, byte ptr [r8 + rax]
    mov byte ptr [rbx + XS_TMP_STR + r10], cl; inc r10d
    inc r11d; jmp .xdhp_b
.xdhp_em:
    mov byte ptr [rbx + XS_TMP_STR + r10], 0
    push r9
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, dword ptr [rbx + XL_RIGHT_X]; mov eax, 12; imul eax, r10d; add edi, eax
    mov esi, r13d; lea rdx, [rbx + XS_TMP_STR]; mov r8d, dword ptr [rbx + XP_TEXT]; call .xp_draw_text
    pop r9
    add r9d, 6
    mov eax, 22; imul eax, dword ptr [rbx + XS_SCALE]; add r13d, eax
    jmp .xdhp_l
.xdhp_d:
    pop r14; pop r13; ret

.xp_draw_status_bar:
    mov r10d, dword ptr [rbx + XS_SCALE]
    xor edi, edi; mov esi, dword ptr [rbx + XL_STAT_Y]; mov edx, dword ptr [rbx + XS_W]
    mov ecx, dword ptr [rbx + XL_STAT_H]; mov r8d, dword ptr [rbx + XP_TOPBAR]; call .xp_fill_rect
    xor edi, edi; mov esi, dword ptr [rbx + XL_STAT_Y]; mov edx, dword ptr [rbx + XS_W]
    mov ecx, 1; mov r8d, dword ptr [rbx + XP_BORDER]; call .xp_fill_rect
    lea rdx, [rip + xstr_st_dk]
    cmp dword ptr [rbx + XS_THEME], 0; jne .xds1
    lea rdx, [rip + xstr_st_lt]
.xds1:
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, 12; imul edi, r10d
    mov esi, dword ptr [rbx + XL_STAT_Y]; mov eax, 10; imul eax, r10d; add esi, eax
    mov r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    lea rdx, [rip + xstr_st_tx]
    cmp dword ptr [rbx + XS_HEX], 0; je .xds2
    lea rdx, [rip + xstr_st_hx]
.xds2:
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, 120; imul edi, r10d
    mov esi, dword ptr [rbx + XL_STAT_Y]; mov eax, 10; imul eax, r10d; add esi, eax
    mov r8d, dword ptr [rbx + XP_ACCENT]; call .xp_draw_text
    mov byte ptr [rbx + XS_TMP_STR], 0
    lea rdi, [rbx + XS_TMP_STR]; mov esi, dword ptr [rbx + XS_W]; call .xp_append_u32
    lea rdi, [rbx + XS_TMP_STR]; lea rsi, [rip + xstr_x]; call .xp_cstr_cat
    lea rdi, [rbx + XS_TMP_STR]; mov esi, dword ptr [rbx + XS_H]; call .xp_append_u32
    lea rdi, [rbx + XS_TMP_STR]; lea rsi, [rip + xstr_live]; call .xp_cstr_cat
    mov r10d, dword ptr [rbx + XS_SCALE]
    mov edi, 216; imul edi, r10d
    mov esi, dword ptr [rbx + XL_STAT_Y]; mov eax, 10; imul eax, r10d; add esi, eax
    lea rdx, [rbx + XS_TMP_STR]; mov r8d, dword ptr [rbx + XP_MUTED]; call .xp_draw_text
    ret

# Fill rect (stride-aware): edi=x, esi=y, edx=w, ecx=h, r8d=color
.xp_fill_rect:
    push r13; push r14
    mov r9d, edi; add r9d, edx
    mov r10d, esi; add r10d, ecx
    test edi, edi; jns .xfr_x0; xor edi, edi
.xfr_x0:
    test esi, esi; jns .xfr_y0; xor esi, esi
.xfr_y0:
    cmp r9d, dword ptr [rbx + XS_W]; jle .xfr_x1; mov r9d, dword ptr [rbx + XS_W]
.xfr_x1:
    cmp r10d, dword ptr [rbx + XS_H]; jle .xfr_y1; mov r10d, dword ptr [rbx + XS_H]
.xfr_y1:
    mov r13d, esi
.xfr_yl:
    cmp r13d, r10d; jge .xfr_d
    mov eax, r13d; imul rax, r15
    lea r14, [r12 + rax]
    mov eax, edi
.xfr_xl:
    cmp eax, r9d; jge .xfr_yn
    mov dword ptr [r14 + rax*4], r8d
    inc eax; jmp .xfr_xl
.xfr_yn:
    inc r13d; jmp .xfr_yl
.xfr_d:
    pop r14; pop r13; ret

.xp_stroke_rect:
    push rdi; push rsi; push rdx; push rcx; push r8
    mov ecx, 1; call .xp_fill_rect
    pop r8; pop rcx; pop rdx; pop rsi; pop rdi
    push rdi; push rsi; push rdx; push rcx; push r8
    add esi, ecx; dec esi; mov ecx, 1; call .xp_fill_rect
    pop r8; pop rcx; pop rdx; pop rsi; pop rdi
    push rdi; push rsi; push rdx; push rcx; push r8
    mov edx, 1; call .xp_fill_rect
    pop r8; pop rcx; pop rdx; pop rsi; pop rdi
    add edi, edx; dec edi; mov edx, 1; call .xp_fill_rect
    ret

# Scaled 8x16 bitmap font: edi=x, esi=y, rdx=cstr, r8d=fg
.xp_draw_text:
    push r13; push r14; push rbp
    mov r13d, edi                   # cur_x
    mov r14d, esi                   # base_y
    mov rbp, rdx                    # str ptr
    lea r9, [rip + axfm_font_8x16]
.xdt_ch:
    movzx eax, byte ptr [rbp]
    test eax, eax; jz .xdt_d
    cmp eax, 32; jl .xdt_adv
    cmp eax, 126; jg .xdt_adv
    sub eax, 32; shl eax, 4
    lea r10, [r9 + rax]
    xor ecx, ecx                    # row 0..15
.xdt_ry:
    cmp ecx, 16; jge .xdt_adv
    movzx r11d, byte ptr [r10 + rcx]
    test r11d, r11d; jz .xdt_ryn
    xor edx, edx                    # col 0..7
.xdt_rx:
    cmp edx, 8; jge .xdt_ryn
    mov edi, 7; sub edi, edx
    bt  r11d, edi; jnc .xdt_rxn
    push rcx; push rdx; push r9; push r10; push r11
    mov eax, dword ptr [rbx + XS_SCALE]
    mov edi, edx; imul edi, eax; add edi, r13d
    mov esi, ecx; imul esi, eax; add esi, r14d
    mov edx, eax; mov ecx, eax
    call .xp_fill_rect
    pop r11; pop r10; pop r9; pop rdx; pop rcx
.xdt_rxn:
    inc edx; jmp .xdt_rx
.xdt_ryn:
    inc ecx; jmp .xdt_ry
.xdt_adv:
    mov eax, dword ptr [rbx + XS_SCALE]; shl eax, 3; add r13d, eax
    inc rbp; jmp .xdt_ch
.xdt_d:
    pop rbp; pop r14; pop r13; ret

# Live Linux x86-64 filesystem scan
.xp_scan_dir:
    push r12; push r13; push r14; push r15
    mov edi, X_AT_FDCWD
    lea rsi, [rbx + XS_CWD]
    mov edx, X_O_DIRECTORY
    xor r10d, r10d
    mov eax, 257                    # sys_openat
    syscall
    test rax, rax; js .xsd_fail
    mov r12, rax                    # dirfd
    mov dword ptr [rbx + XS_CNT], 0
    mov dword ptr [rbx + XS_SEL], 0
    mov dword ptr [rbx + XS_SEL_PREV], 0
    mov dword ptr [rbx + XS_SCROLL], 0
.xsd_lp:
    mov rdi, r12; lea rsi, [rbx + XS_DENTS]; mov edx, 4096
    mov eax, 217                    # sys_getdents64
    syscall
    cmp rax, 0; jle .xsd_cl
    cmp rax, 4096; jle .xsd_nrok
    mov rax, 4096
.xsd_nrok:
    mov r13, rax; xor r14, r14
.xsd_e:
    mov rax, r13; sub rax, r14
    cmp rax, 19; jl .xsd_lp
    mov eax, dword ptr [rbx + XS_CNT]
    cmp eax, X_MAX_ENTRIES; jge .xsd_cl
    lea r15, [rbx + XS_DENTS + r14]
    movzx ecx, word ptr [r15 + 16]  # d_reclen
    cmp ecx, 19; jl .xsd_cl
    mov rax, r13; sub rax, r14
    cmp rcx, rax; jg .xsd_cl
    push rcx
    movzx r8d, byte ptr [r15 + 18]  # d_type
    lea rsi, [r15 + 19]             # d_name
    cmp byte ptr [rsi], '.'; jne .xsd_st
    cmp byte ptr [rsi + 1], 0; je .xsd_nx
    cmp byte ptr [rsi + 1], '.'; jne .xsd_st
    cmp byte ptr [rsi + 2], 0; je .xsd_nx
.xsd_st:
    mov eax, dword ptr [rbx + XS_CNT]
    imul rdi, rax, X_ENTRY_SZ
    lea rdi, [rbx + XS_ENTRIES + rdi]
    mov edx, ecx; sub edx, 19       # max bytes in record
    cmp edx, 46; jle .xsd_maxok
    mov edx, 46
.xsd_maxok:
    xor ecx, ecx
.xsd_cp:
    cmp ecx, edx; jge .xsd_cpd
    mov al, byte ptr [rsi + rcx]; test al, al; jz .xsd_cpd
    mov byte ptr [rdi + rcx], al; inc ecx; jmp .xsd_cp
.xsd_cpd:
    mov byte ptr [rdi + rcx], 0
    mov byte ptr [rdi + 56], r8b
    mov qword ptr [rdi + 48], 0
    push rdi
    mov rsi, rdi                    # guaranteed NUL-terminated copy
    mov rdi, r12; lea rdx, [rbx + XS_STAT_BUF]; xor r10d, r10d
    mov eax, 262                    # sys_newfstatat
    syscall
    pop rdi
    test rax, rax; jnz .xsd_inc
    mov rax, qword ptr [rbx + XS_STAT_BUF + 48]   # st_size
    mov qword ptr [rdi + 48], rax
    mov eax, dword ptr [rbx + XS_STAT_BUF + 24]   # st_mode (x86-64 offset 24)
    and eax, 0xf000
    cmp eax, 0x4000; jne .xsd_inc
    mov byte ptr [rdi + 56], X_DT_DIR
.xsd_inc:
    inc dword ptr [rbx + XS_CNT]
.xsd_nx:
    pop rcx
    add r14, rcx; jmp .xsd_e
.xsd_cl:
    mov rdi, r12; mov eax, 3; syscall
    xor eax, eax
    pop r15; pop r14; pop r13; pop r12; ret
.xsd_fail:
    mov eax, -1
    pop r15; pop r14; pop r13; pop r12; ret

.xp_load_preview:
    push r12
    mov dword ptr [rbx + XS_PREV_LEN], 0
    mov qword ptr [rbx + XS_SEL_SIZE], 0
    mov dword ptr [rbx + XS_SEL_IS_DIR], 0
    cmp dword ptr [rbx + XS_CNT], 0; jle .xlp_d
    mov eax, dword ptr [rbx + XS_SEL]
    test eax, eax; js .xlp_d
    cmp eax, dword ptr [rbx + XS_CNT]; jge .xlp_d
    cmp eax, X_MAX_ENTRIES; jge .xlp_d
    imul rcx, rax, X_ENTRY_SZ
    lea r12, [rbx + XS_ENTRIES + rcx]
    mov rax, qword ptr [r12 + 48]; mov qword ptr [rbx + XS_SEL_SIZE], rax
    cmp byte ptr [r12 + 56], X_DT_DIR; jne .xlp_f
    mov dword ptr [rbx + XS_SEL_IS_DIR], 1; jmp .xlp_d
.xlp_f:
    lea rdi, [rbx + XS_SAN_BUF]; lea rsi, [rbx + XS_CWD]; mov rdx, r12; call .xp_safe_join
    test eax, eax; js .xlp_d
    lea rdi, [rbx + XS_SAN_BUF]; lea rsi, [rbx + XS_SEL_PATH]; call .xp_sanitize_path
    test eax, eax; js .xlp_d
    mov edi, X_AT_FDCWD; lea rsi, [rbx + XS_SEL_PATH]; xor edx, edx; xor r10d, r10d
    mov eax, 257; syscall
    test rax, rax; js .xlp_d
    mov r12, rax
    mov rdi, r12; lea rsi, [rbx + XS_PREV_BUF]; mov edx, 4096; xor eax, eax; syscall
    test rax, rax; jle .xlp_cl
    cmp rax, 4096; jle .xlp_plok
    mov rax, 4096
.xlp_plok:
    mov dword ptr [rbx + XS_PREV_LEN], eax
.xlp_cl:
    mov rdi, r12; mov eax, 3; syscall
.xlp_d:
    pop r12; ret

# Bounded path join: rdi=dst (512B), rsi=cwd, rdx=name -> eax (0=ok, -1=overflow)
.xp_safe_join:
    xor ecx, ecx
.xsj_c:
    mov al, byte ptr [rsi + rcx]
    test al, al; jz .xsj_sl
    cmp ecx, 500; jge .xsj_ovf
    mov byte ptr [rdi + rcx], al; inc ecx; jmp .xsj_c
.xsj_sl:
    test ecx, ecx; jz .xsj_put_sl
    cmp byte ptr [rdi + rcx - 1], '/'; je .xsj_nm
.xsj_put_sl:
    cmp ecx, 500; jge .xsj_ovf
    mov byte ptr [rdi + rcx], '/'; inc ecx
.xsj_nm:
    xor r8d, r8d
.xsj_nl:
    mov al, byte ptr [rdx + r8]
    test al, al; jz .xsj_end
    cmp ecx, 500; jge .xsj_ovf
    mov byte ptr [rdi + rcx], al; inc ecx; inc r8d; jmp .xsj_nl
.xsj_end:
    mov byte ptr [rdi + rcx], 0; xor eax, eax; ret
.xsj_ovf:
    mov byte ptr [rdi], 0; mov eax, -1; ret

.xp_enter_dir:
    test edi, edi; js .xed_err
    cmp edi, dword ptr [rbx + XS_CNT]; jge .xed_err
    cmp edi, X_MAX_ENTRIES; jge .xed_err
    imul rax, rdi, X_ENTRY_SZ
    lea r8, [rbx + XS_ENTRIES + rax]
    push r8
    lea rdi, [rbx + XS_PREV_CWD]; lea rsi, [rbx + XS_CWD]; call .xp_cstr_copy
    pop rdx
    lea rdi, [rbx + XS_SAN_BUF]; lea rsi, [rbx + XS_CWD]; call .xp_safe_join
    test eax, eax; js .xed_err
    lea rdi, [rbx + XS_SAN_BUF]; lea rsi, [rbx + XS_CWD]; call .xp_sanitize_path
    ret
.xed_err:
    mov eax, -1; ret

.xp_go_parent:
    lea rdi, [rbx + XS_CWD]
    xor ecx, ecx; mov r8, -1
.xgp_l:
    mov al, byte ptr [rdi + rcx]; test al, al; jz .xgp_e
    cmp al, '/'; jne .xgp_n; mov r8, rcx
.xgp_n:
    inc rcx; jmp .xgp_l
.xgp_e:
    cmp r8, 0; jl .xgp_r
    je  .xgp_r
    mov byte ptr [rdi + r8], 0; ret
.xgp_r:
    mov word ptr [rdi], 0x002f; ret

# sanitize_path (AX053): rdi=src, rsi=dst -> eax (0=ok, -1=blocked "..")
.xp_sanitize_path:
    xor ecx, ecx; xor r8d, r8d; xor r9d, r9d
    cmp byte ptr [rdi], 0; je .xsp_dot
.xsp_l:
    movzx eax, byte ptr [rdi + rcx]
    test al, al; jz .xsp_end
    cmp r8d, 500; jge .xsp_end
    cmp al, '.'; jne .xsp_sl
    test ecx, ecx; jz .xsp_dd
    cmp byte ptr [rdi + rcx - 1], '/'; jne .xsp_em
.xsp_dd:
    cmp byte ptr [rdi + rcx + 1], '.'; jne .xsp_em
    movzx edx, byte ptr [rdi + rcx + 2]
    test dl, dl; jz .xsp_rej
    cmp dl, '/'; je .xsp_rej
    jmp .xsp_em
.xsp_sl:
    cmp al, '/'; jne .xsp_em
    test r9d, r9d; jnz .xsp_sk
    mov r9d, 1; mov byte ptr [rsi + r8], al; inc r8d
.xsp_sk:
    inc rcx; jmp .xsp_l
.xsp_em:
    xor r9d, r9d; mov byte ptr [rsi + r8], al; inc r8d; inc rcx; jmp .xsp_l
.xsp_end:
    cmp r8d, 1; jle .xsp_t
    cmp byte ptr [rsi + r8 - 1], '/'; jne .xsp_t
    dec r8d
.xsp_t:
    mov byte ptr [rsi + r8], 0; xor eax, eax; ret
.xsp_dot:
    mov word ptr [rsi], 0x002e; xor eax, eax; ret
.xsp_rej:
    mov eax, -1; ret

.xp_write_fb:
    mov r13, qword ptr [rbx + XS_FB_PTR]
    mov r14, qword ptr [rbx + XS_FB_BYTES]
.xwf_l:
    test r14, r14; jle .xwf_ok
    mov edi, 1; mov rsi, r13; mov rdx, r14; mov eax, 1; syscall
    test rax, rax; jle .xwf_err
    add r13, rax; sub r14, rax; jmp .xwf_l
.xwf_ok:
    xor eax, eax; ret
.xwf_err:
    mov eax, -1; ret

.xp_parse_int:
    xor eax, eax
.xpi_ws:
    movzx ecx, byte ptr [r14]
    cmp ecx, ' '; je .xpi_a
    cmp ecx, 9;   je .xpi_a
    jmp .xpi_d
.xpi_a:
    inc r14; jmp .xpi_ws
.xpi_d:
    movzx ecx, byte ptr [r14]; sub ecx, '0'; cmp ecx, 9; ja .xpi_e
    imul eax, eax, 10; add eax, ecx; inc r14; jmp .xpi_d
.xpi_e:
    ret

.xp_atoi:
    xor eax, eax
.xat_l:
    movzx ecx, byte ptr [rdi]; sub ecx, '0'; cmp ecx, 9; ja .xat_d
    imul eax, eax, 10; add eax, ecx; inc rdi; jmp .xat_l
.xat_d:
    ret

.xp_cstr_eq:
    mov al, byte ptr [rdi]; mov cl, byte ptr [rsi]
    cmp al, cl; jne .xce_n
    test al, al; jz .xce_y
    inc rdi; inc rsi; jmp .xp_cstr_eq
.xce_y:
    mov eax, 1; ret
.xce_n:
    xor eax, eax; ret

.xp_cstr_copy:
    mov al, byte ptr [rsi]; mov byte ptr [rdi], al
    test al, al; jz .xcc_d
    inc rdi; inc rsi; jmp .xp_cstr_copy
.xcc_d:
    ret

.xp_cstr_cat:
    cmp byte ptr [rdi], 0; je .xp_cstr_copy
    inc rdi; jmp .xp_cstr_cat

.xp_append_u32:
    mov r8, rdi
.xau_e:
    cmp byte ptr [r8], 0; je .xau_go; inc r8; jmp .xau_e
.xau_go:
    sub rsp, 32
    mov eax, esi; xor ecx, ecx; mov r9d, 10
    test eax, eax; jnz .xau_d
    mov byte ptr [r8], '0'; inc r8; mov byte ptr [r8], 0; add rsp, 32; ret
.xau_d:
    test eax, eax; jz .xau_r
    xor edx, edx; div r9d; add dl, '0'; mov byte ptr [rsp + rcx], dl; inc ecx; jmp .xau_d
.xau_r:
    test ecx, ecx; jz .xau_done
    dec ecx; mov al, byte ptr [rsp + rcx]; mov byte ptr [r8], al; inc r8; jmp .xau_r
.xau_done:
    mov byte ptr [r8], 0; add rsp, 32; ret

.xp_fmt_size:
    mov byte ptr [rsi], 0
    cmp rdi, 1048576; jge .xfs_mb
    cmp rdi, 1024;    jge .xfs_kb
    mov r8, rsi; mov esi, edi; mov rdi, r8; call .xp_append_u32; ret
.xfs_kb:
    push rsi; mov r8, rsi; mov rsi, rdi; shr rsi, 10; mov rdi, r8; call .xp_append_u32
    pop rdi; lea rsi, [rip + xstr_kb]; call .xp_cstr_cat; ret
.xfs_mb:
    push rsi; mov r8, rsi; mov rsi, rdi; shr rsi, 20; mov rdi, r8; call .xp_append_u32
    pop rdi; lea rsi, [rip + xstr_mb]; call .xp_cstr_cat; ret

.xp_fmt_hex16:
    lea r8, [rip + xstr_hex]
    mov eax, edi; shr eax, 12; and eax, 15; mov cl, byte ptr [r8 + rax]; mov byte ptr [rsi + 0], cl
    mov eax, edi; shr eax, 8;  and eax, 15; mov cl, byte ptr [r8 + rax]; mov byte ptr [rsi + 1], cl
    mov eax, edi; shr eax, 4;  and eax, 15; mov cl, byte ptr [r8 + rax]; mov byte ptr [rsi + 2], cl
    mov eax, edi;              and eax, 15; mov cl, byte ptr [r8 + rax]; mov byte ptr [rsi + 3], cl
    ret

xstr_cmdline:   .asciz "/proc/self/cmdline"
xstr_opt_fb:    .asciz "--fb"
xstr_opt_root:  .asciz "--root"
xstr_dot:       .asciz "."
xstr_slash:     .asciz "/"
xstr_title:     .asciz "AXFM v8.0 LIVE"
xstr_back:      .asciz "BACK"
xstr_refr:      .asciz "REFR"
xstr_thm:       .asciz "THEME"
xstr_exit:      .asciz "EXIT"
xstr_files_pfx: .asciz "FILES ("
xstr_rparen:    .asciz ")"
xstr_prev_hdr:  .asciz "PREVIEW"
xstr_btn_hex:   .asciz "HEX"
xstr_btn_txt:   .asciz "TXT"
xstr_m_name:    .asciz "Name:"
xstr_m_size:    .asciz "Size:"
xstr_m_safe:    .asciz "AX053: SANITIZED"
xstr_dir_tag:   .asciz "dir"
xstr_dir_hint:  .asciz "[tap again to open]"
xstr_h0:        .asciz "HEX DUMP (6B/ROW)"
xstr_hex:       .asciz "0123456789abcdef"
xstr_st_dk:     .asciz "DARK"
xstr_st_lt:     .asciz "LIGHT"
xstr_st_tx:     .asciz "VIEW:TXT"
xstr_st_hx:     .asciz "VIEW:HEX"
xstr_x:         .asciz "x"
xstr_kb:        .asciz " KB"
xstr_mb:        .asciz " MB"
xstr_live:      .asciz " LIVE ZERO-LIBC"

.align 4
axfm_font_8x16:
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  # 32 ( )
    .byte 0x00,0x00,0x00,0x00,0x10,0x10,0x10,0x10,0x10,0x10,0x00,0x10,0x10,0x00,0x00,0x00  # 33 (!)
    .byte 0x00,0x00,0x00,0x00,0x6c,0x6c,0x6c,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  # 34 (")
    .byte 0x00,0x00,0x00,0x00,0x00,0x16,0x34,0x7e,0x2c,0x2c,0xfe,0x48,0x58,0x00,0x00,0x00  # 35 (#)
    .byte 0x00,0x00,0x00,0x00,0x10,0x3c,0x74,0x70,0x38,0x1c,0x14,0x5c,0x3c,0x10,0x10,0x00  # 36 ($)
    .byte 0x00,0x00,0x00,0x00,0x60,0xd0,0xd0,0x66,0x18,0x4c,0x1a,0x1a,0x0e,0x00,0x00,0x00  # 37 (%)
    .byte 0x00,0x00,0x00,0x00,0x38,0x60,0x60,0x70,0x7a,0xda,0xce,0x6c,0x7e,0x00,0x00,0x00  # 38 (&)
    .byte 0x00,0x00,0x00,0x00,0x10,0x10,0x10,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  # 39 (')
    .byte 0x00,0x00,0x00,0x08,0x18,0x10,0x30,0x30,0x30,0x30,0x30,0x10,0x18,0x08,0x00,0x00  # 40 (()
    .byte 0x00,0x00,0x00,0x30,0x30,0x10,0x18,0x18,0x18,0x18,0x18,0x10,0x30,0x30,0x00,0x00  # 41 ())
    .byte 0x00,0x00,0x00,0x00,0x10,0x54,0x3c,0x3c,0x54,0x10,0x00,0x00,0x00,0x00,0x00,0x00  # 42 (*)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x10,0x10,0x10,0xfe,0x10,0x10,0x10,0x00,0x00,0x00  # 43 (+)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x30,0x30,0x00  # 44 (,)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x3c,0x00,0x00,0x00,0x00,0x00,0x00  # 45 (-)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00,0x00,0x00  # 46 (.)
    .byte 0x00,0x00,0x00,0x00,0x04,0x0c,0x08,0x08,0x18,0x10,0x30,0x20,0x60,0x40,0x00,0x00  # 47 (/)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x64,0x66,0x76,0x66,0x64,0x6c,0x38,0x00,0x00,0x00  # 48 (0)
    .byte 0x00,0x00,0x00,0x00,0x78,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x7e,0x00,0x00,0x00  # 49 (1)
    .byte 0x00,0x00,0x00,0x00,0x38,0x4c,0x0c,0x0c,0x1c,0x18,0x30,0x60,0x7c,0x00,0x00,0x00  # 50 (2)
    .byte 0x00,0x00,0x00,0x00,0x38,0x4c,0x0c,0x0c,0x38,0x0c,0x04,0x4c,0x78,0x00,0x00,0x00  # 51 (3)
    .byte 0x00,0x00,0x00,0x00,0x0c,0x1c,0x3c,0x2c,0x6c,0x4c,0x7e,0x0c,0x0c,0x00,0x00,0x00  # 52 (4)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x60,0x60,0x78,0x0c,0x04,0x04,0x4c,0x38,0x00,0x00,0x00  # 53 (5)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x64,0x60,0x7c,0x6c,0x66,0x66,0x6c,0x38,0x00,0x00,0x00  # 54 (6)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x0c,0x0c,0x1c,0x18,0x18,0x30,0x30,0x30,0x00,0x00,0x00  # 55 (7)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x64,0x6c,0x38,0x6c,0x44,0x6c,0x3c,0x00,0x00,0x00  # 56 (8)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x4c,0x4c,0x6e,0x3c,0x04,0x4c,0x38,0x00,0x00,0x00  # 57 (9)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x00,0x00,0x00  # 58 (:)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x30,0x30,0x00  # 59 (;)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x06,0x1c,0x70,0x70,0x1c,0x06,0x00,0x00,0x00,0x00  # 60 (<)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xfe,0x00,0xfe,0x00,0x00,0x00,0x00,0x00  # 61 (=)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xc0,0x78,0x1e,0x0e,0x78,0xc0,0x00,0x00,0x00,0x00  # 62 (>)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x4c,0x0c,0x18,0x10,0x10,0x00,0x10,0x10,0x00,0x00,0x00  # 63 (?)
    .byte 0x00,0x00,0x00,0x00,0x00,0x3c,0x66,0xde,0xb6,0xb2,0xb2,0xf6,0xde,0x60,0x3c,0x00  # 64 (@)
    .byte 0x00,0x00,0x00,0x00,0x38,0x38,0x38,0x2c,0x6c,0x7c,0x44,0x46,0xc6,0x00,0x00,0x00  # 65 (A)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x4c,0x46,0x4c,0x7c,0x46,0x46,0x46,0x7c,0x00,0x00,0x00  # 66 (B)
    .byte 0x00,0x00,0x00,0x00,0x1c,0x30,0x60,0x60,0x60,0x60,0x60,0x30,0x1c,0x00,0x00,0x00  # 67 (C)
    .byte 0x00,0x00,0x00,0x00,0x78,0x6c,0x66,0x66,0x66,0x66,0x66,0x6c,0x78,0x00,0x00,0x00  # 68 (D)
    .byte 0x00,0x00,0x00,0x00,0x7e,0x60,0x60,0x60,0x7c,0x60,0x60,0x60,0x7e,0x00,0x00,0x00  # 69 (E)
    .byte 0x00,0x00,0x00,0x00,0x7e,0x60,0x60,0x60,0x7c,0x60,0x60,0x60,0x60,0x00,0x00,0x00  # 70 (F)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x60,0x60,0x60,0x60,0x6e,0x66,0x66,0x3c,0x00,0x00,0x00  # 71 (G)
    .byte 0x00,0x00,0x00,0x00,0x64,0x64,0x64,0x64,0x7c,0x64,0x64,0x64,0x64,0x00,0x00,0x00  # 72 (H)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x7c,0x00,0x00,0x00  # 73 (I)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x0c,0x0c,0x0c,0x0c,0x0c,0x0c,0x0c,0x78,0x00,0x00,0x00  # 74 (J)
    .byte 0x00,0x00,0x00,0x00,0x46,0x4c,0x78,0x78,0x78,0x78,0x4c,0x4c,0x46,0x00,0x00,0x00  # 75 (K)
    .byte 0x00,0x00,0x00,0x00,0x60,0x60,0x60,0x60,0x60,0x60,0x60,0x60,0x7e,0x00,0x00,0x00  # 76 (L)
    .byte 0x00,0x00,0x00,0x00,0xee,0xee,0xee,0xfe,0xde,0xd6,0xc6,0xc6,0xc6,0x00,0x00,0x00  # 77 (M)
    .byte 0x00,0x00,0x00,0x00,0x66,0x66,0x76,0x76,0x56,0x5e,0x4e,0x4e,0x4e,0x00,0x00,0x00  # 78 (N)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x66,0x46,0xc6,0x46,0x66,0x6c,0x38,0x00,0x00,0x00  # 79 (O)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x66,0x66,0x66,0x7c,0x60,0x60,0x60,0x60,0x00,0x00,0x00  # 80 (P)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x66,0x46,0xc6,0x46,0x66,0x6c,0x3c,0x0c,0x00,0x00  # 81 (Q)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x6c,0x64,0x6c,0x78,0x6c,0x6c,0x66,0x66,0x00,0x00,0x00  # 82 (R)
    .byte 0x00,0x00,0x00,0x00,0x38,0x64,0x60,0x70,0x3c,0x0c,0x06,0x4c,0x3c,0x00,0x00,0x00  # 83 (S)
    .byte 0x00,0x00,0x00,0x00,0xfe,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x00,0x00,0x00  # 84 (T)
    .byte 0x00,0x00,0x00,0x00,0x46,0x46,0x46,0x46,0x46,0x46,0x46,0x6c,0x3c,0x00,0x00,0x00  # 85 (U)
    .byte 0x00,0x00,0x00,0x00,0xc6,0x46,0x64,0x6c,0x6c,0x2c,0x38,0x38,0x38,0x00,0x00,0x00  # 86 (V)
    .byte 0x00,0x00,0x00,0x00,0xc2,0xc2,0xd6,0xde,0xfe,0x6e,0x6e,0x6c,0x6c,0x00,0x00,0x00  # 87 (W)
    .byte 0x00,0x00,0x00,0x00,0xc6,0x6c,0x3c,0x38,0x18,0x38,0x7c,0x6c,0xc6,0x00,0x00,0x00  # 88 (X)
    .byte 0x00,0x00,0x00,0x00,0xc6,0x66,0x6c,0x3c,0x38,0x18,0x18,0x18,0x18,0x00,0x00,0x00  # 89 (Y)
    .byte 0x00,0x00,0x00,0x00,0x7e,0x0e,0x0c,0x1c,0x38,0x30,0x70,0x60,0x7e,0x00,0x00,0x00  # 90 (Z)
    .byte 0x00,0x00,0x00,0x3c,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x3c,0x00,0x00  # 91 ([)
    .byte 0x00,0x00,0x00,0x00,0x40,0x60,0x20,0x30,0x10,0x18,0x08,0x08,0x0c,0x04,0x00,0x00  # 92 (bs)
    .byte 0x00,0x00,0x00,0x38,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x38,0x00,0x00  # 93 (])
    .byte 0x00,0x00,0x00,0x00,0x38,0x3c,0x46,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  # 94 (^)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xfe  # 95 (_)
    .byte 0x00,0x00,0x00,0x20,0x10,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  # 96 (`)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x04,0x06,0x7e,0x66,0x6e,0x7e,0x00,0x00,0x00  # 97 (a)
    .byte 0x00,0x00,0x00,0x60,0x60,0x60,0x7c,0x6c,0x66,0x66,0x66,0x6c,0x7c,0x00,0x00,0x00  # 98 (b)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x60,0x60,0x60,0x60,0x60,0x3c,0x00,0x00,0x00  # 99 (c)
    .byte 0x00,0x00,0x00,0x04,0x04,0x04,0x3c,0x6c,0x4c,0xc4,0x4c,0x6c,0x3c,0x00,0x00,0x00  # 100 (d)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x38,0x6c,0x46,0x7e,0x40,0x60,0x3c,0x00,0x00,0x00  # 101 (e)
    .byte 0x00,0x00,0x00,0x1c,0x18,0x10,0x7c,0x10,0x10,0x10,0x10,0x10,0x10,0x00,0x00,0x00  # 102 (f)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x6c,0x44,0x44,0x44,0x6c,0x3c,0x04,0x4c,0x38  # 103 (g)
    .byte 0x00,0x00,0x00,0x60,0x60,0x60,0x7c,0x6c,0x6c,0x64,0x64,0x64,0x64,0x00,0x00,0x00  # 104 (h)
    .byte 0x00,0x00,0x00,0x18,0x18,0x00,0x78,0x18,0x18,0x18,0x18,0x18,0x7e,0x00,0x00,0x00  # 105 (i)
    .byte 0x00,0x00,0x00,0x18,0x18,0x00,0x78,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x70  # 106 (j)
    .byte 0x00,0x00,0x00,0x60,0x60,0x60,0x6c,0x7c,0x78,0x78,0x6c,0x6c,0x66,0x00,0x00,0x00  # 107 (k)
    .byte 0x00,0x00,0x00,0xf0,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x1c,0x00,0x00,0x00  # 108 (l)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xfc,0xd6,0xd6,0xd6,0xd6,0xd6,0xd6,0x00,0x00,0x00  # 109 (m)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x6c,0x6c,0x64,0x64,0x64,0x64,0x00,0x00,0x00  # 110 (n)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x38,0x6c,0x46,0x46,0x46,0x6c,0x38,0x00,0x00,0x00  # 111 (o)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x6c,0x66,0x66,0x66,0x6c,0x7c,0x60,0x60,0x60  # 112 (p)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x6c,0x4c,0xc4,0x4c,0x6c,0x3c,0x04,0x04,0x04  # 113 (q)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3e,0x32,0x30,0x20,0x20,0x20,0x20,0x00,0x00,0x00  # 114 (r)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x38,0x64,0x60,0x3c,0x0c,0x4c,0x3c,0x00,0x00,0x00  # 115 (s)
    .byte 0x00,0x00,0x00,0x00,0x30,0x30,0x7c,0x30,0x30,0x30,0x30,0x30,0x1c,0x00,0x00,0x00  # 116 (t)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x6c,0x6c,0x6c,0x6c,0x6c,0x6c,0x7c,0x00,0x00,0x00  # 117 (u)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x46,0x64,0x6c,0x6c,0x38,0x38,0x38,0x00,0x00,0x00  # 118 (v)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xc2,0xc2,0xd6,0x5e,0x7e,0x6c,0x6c,0x00,0x00,0x00  # 119 (w)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x6c,0x6c,0x38,0x38,0x38,0x6c,0x66,0x00,0x00,0x00  # 120 (x)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xc6,0x64,0x6c,0x2c,0x3c,0x38,0x18,0x18,0x30,0x70  # 121 (y)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x0c,0x1c,0x38,0x30,0x60,0x7c,0x00,0x00,0x00  # 122 (z)
    .byte 0x00,0x00,0x00,0x1c,0x18,0x18,0x18,0x30,0x70,0x30,0x18,0x18,0x18,0x1c,0x00,0x00  # 123 ({)
    .byte 0x00,0x00,0x00,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x00  # 124 (|)
    .byte 0x00,0x00,0x00,0x70,0x10,0x10,0x10,0x18,0x1c,0x18,0x10,0x10,0x10,0x70,0x00,0x00  # 125 (})
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x72,0x1c,0x00,0x00,0x00,0x00,0x00  # 126 (~)

rt_v8_axfm_pipe_end:
