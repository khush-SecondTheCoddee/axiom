// ------------------------------------------------------------------
// Axiom v8.0.0 — Pure Zero-Libc Position-Independent AArch64
// Production Native-Resolution Live-Filesystem Axiom FM Engine
//
// Supports BOTH:
//   1. Standalone ET_EXEC (--fb <W> <H> --root <path>; default 480x800, ".")
//      - Allocates state + W*H*4 ARGB8888 framebuffer via SYS_MMAP=222
//      - Writes raw W*H*4 frames to stdout (fd 1) via SYS_WRITE=64
//      - Reads stdin (fd 0): "T <x> <y>\n", "M <x> <y>\n", "U\n", "Q\n"
//   2. Shared Library ET_DYN (libaxfm.so, --target arm64 --shared)
//      - Exports C/JNI ABI:
//          ax_fb_init(int w, int h, const char* root) -> int
//          ax_fb_touch(int type, int x, int y)        -> int (1=exit req)
//          ax_fb_render(void* pixels, int stride)     -> int (1=drew, 0=clean)
//      - Zero-copy writes directly into caller pixels + stride_bytes
//      - Dirty-rect damage tracking & in-place scroll pixel shifting
//
// Linux AArch64 syscalls (zero libc):
//   SYS_OPENAT     = 56   (AT_FDCWD=-100, O_RDONLY=0, O_DIRECTORY=0x10000)
//   SYS_CLOSE      = 57
//   SYS_GETDENTS64 = 61
//   SYS_READ       = 63
//   SYS_WRITE      = 64
//   SYS_NEWFSTATAT = 79
//   SYS_MUNMAP     = 215
//   SYS_MMAP       = 222
//   SYS_EXIT       = 93
//
// 100% single-section .text, PC-relative ONLY (zero relocations!).
// In ET_DYN mode, PT_LOAD[0] is at vaddr 0x0 (this blob starts at 0x1000),
// and PT_LOAD[1] (RW) is at vaddr 0x10000, so g_state lives at 0x10100.
// ------------------------------------------------------------------

.equ SYS_OPENAT,      56
.equ SYS_CLOSE,       57
.equ SYS_GETDENTS64,  61
.equ SYS_READ,        63
.equ SYS_WRITE,       64
.equ SYS_NEWFSTATAT,  79
.equ SYS_MUNMAP,      215
.equ SYS_MMAP,        222
.equ SYS_EXIT,        93

.equ AT_FDCWD,        -100
.equ O_RDONLY,        0
.equ O_DIRECTORY,     0x4000     // ARM64 Linux O_DIRECTORY = 040000 (octal) = 0x4000 (x86-64 is 0x10000)
.equ O_NOFOLLOW,      0x8000     // ARM64 Linux O_NOFOLLOW  = 0100000 (octal)
.equ O_DIRECT,        0x10000    // ARM64 Linux O_DIRECT    = 0200000 (octal)
.equ O_LARGEFILE,     0x20000    // ARM64 Linux O_LARGEFILE = 0400000 (octal)
.equ DT_DIR,          4
.equ DT_REG,          8

.equ DEFAULT_W,       480
.equ DEFAULT_H,       800
.equ MAX_DIM,         4096
.equ MAX_ENTRIES,     128
.equ ENTRY_SZ,        64
.equ STATE_MMAP_SZ,   0x8000     // 32 KB

// State struct offsets (relative to x29 = state_ptr)
.equ ST_FB_PTR,       0x0000     // u64 (standalone mmap buf)
.equ ST_FB_BYTES,     0x0008     // u64
.equ ST_W,            0x0010     // i32
.equ ST_H,            0x0014     // i32
.equ ST_STRIDE,       0x0018     // i32
.equ ST_SCALE,        0x001C     // i32
.equ ST_THEME,        0x0020     // i32 (1=dark, 0=light)
.equ ST_HEX,          0x0024     // i32 (0=TXT, 1=HEX)
.equ ST_SEL,          0x0028     // i32
.equ ST_SCROLL,       0x002C     // i32
.equ ST_CNT,          0x0030     // i32
.equ ST_PREV_LEN,     0x0034     // i32
.equ ST_DRAG_ACT,     0x0038     // i32
.equ ST_DRAG_Y,       0x003C     // i32
.equ ST_DRAG_ACC,     0x0040     // i32
.equ ST_DIRTY_ACT,    0x0044     // i32
.equ ST_DIRTY_X0,     0x0048     // i32
.equ ST_DIRTY_Y0,     0x004C     // i32
.equ ST_DIRTY_X1,     0x0050     // i32
.equ ST_DIRTY_Y1,     0x0054     // i32
.equ ST_DIRTY_FLAGS,  0x0058     // i32
.equ ST_SHIFT_ROWS,   0x005C     // i32 (signed)
.equ ST_INIT_DONE,    0x0060     // i32
.equ ST_SEL_PREV,     0x0064     // i32
.equ ST_EXIT_REQ,     0x0068     // i32
.equ ST_SEL_IS_DIR,   0x006C     // i32
.equ ST_SEL_SIZE,     0x0070     // i64
.equ ST_SEL_MODE,     0x0078     // u32
.equ ST_USE_FALLBACK, 0x007C     // i32

// Palette: 10 x u32 at 0x0080
.equ ST_PAL,          0x0080
.equ PAL_BG,          0x0080
.equ PAL_TOPBAR,      0x0084
.equ PAL_PANEL,       0x0088
.equ PAL_BORDER,      0x008C
.equ PAL_TEXT,        0x0090
.equ PAL_MUTED,       0x0094
.equ PAL_ACCENT,      0x0098
.equ PAL_SEL_BG,      0x009C
.equ PAL_BTN_BG,      0x00A0
.equ PAL_GREEN,       0x00A4

// Layout metrics (16 x i32 at 0x00B0)
.equ LY_TB_H,         0x00B0
.equ LY_PATH_Y,       0x00B4
.equ LY_PATH_H,       0x00B8
.equ LY_PANE_Y,       0x00BC
.equ LY_PANE_H,       0x00C0
.equ LY_STAT_Y,       0x00C4
.equ LY_STAT_H,       0x00C8
.equ LY_LEFT_X,       0x00CC
.equ LY_LEFT_W,       0x00D0
.equ LY_RIGHT_X,      0x00D4
.equ LY_RIGHT_W,      0x00D8
.equ LY_ROW_H,        0x00DC
.equ LY_FONT_W,       0x00E0
.equ LY_FONT_H,       0x00E4
.equ LY_LIST_Y,       0x00E8
.equ LY_VIS_ROWS,     0x00EC

// Buffers inside state
.equ ST_CWD,          0x0100     // 512B
.equ ST_SEL_PATH,     0x0300     // 512B
.equ ST_LINE_BUF,     0x0500     // 128B
.equ ST_TMP_STR,      0x0580     // 128B
.equ ST_DENTS,        0x0640     // 4096B
.equ ST_PREV_BUF,     0x1640     // 4096B
.equ ST_ENTRIES,      0x2640     // 128 * 64 = 8192B
.equ ST_STAT_BUF,     0x4640     // 144B
.equ ST_SAN_BUF,      0x46D0     // 640B
.equ ST_PREV_CWD,     0x4950     // 512B (saved cwd for rollback on EACCES/ENOENT)

// Dirty flags
.equ DF_FULL,         1
.equ DF_LIST,         2
.equ DF_PREVIEW,      4
.equ DF_STATUS,       8
.equ DF_PATHBAR,      16
.equ DF_SCROLL_SHIFT, 32

.macro LEA_ST reg, off
    add  \reg, x29, #((\off) & 0xff000)
    add  \reg, \reg, #((\off) & 0xfff)
.endm

.text
.global _start
.global ax_fb_init
.global ax_fb_touch
.global ax_fb_render
.align 2

// ==================================================================
// _start — Standalone ET_EXEC entrypoint (--fb <W> <H> --root <path>)
// ==================================================================
_start:
.L_so_base:
    // Save Linux startup argc/argv pointer before modifying sp
    mov  x22, sp                    // x22 = &argc
    // Allocate 32 KB state struct via SYS_MMAP=222
    mov  x0, #0
    mov  x1, #STATE_MMAP_SZ
    mov  x2, #3                     // PROT_READ | PROT_WRITE
    mov  x3, #0x22                  // MAP_PRIVATE | MAP_ANONYMOUS
    mov  x4, #-1
    mov  x5, #0
    mov  x8, #SYS_MMAP
    svc  #0
    cmp  x0, #0
    b.lt .st_fail
    mov  x29, x0                    // x29 = state_ptr

    // Default parameters: w=480, h=800, root="."
    mov  w23, #DEFAULT_W
    mov  w24, #DEFAULT_H
    adr  x25, str_dot

    // Parse argv: --fb <W> <H> --root <path>
    ldr  x26, [x22]                 // argc
    mov  x27, #1                    // i = 1
.st_arg_l:
    cmp  x27, x26
    b.ge .st_args_done
    add  x0, x22, #8
    ldr  x28, [x0, x27, lsl #3]     // argv[i]
    cbz  x28, .st_arg_n
    adr  x1, str_opt_fb
    mov  x0, x28
    bl   ap_cstr_eq
    cbnz w0, .st_parse_fb
    adr  x1, str_opt_root
    mov  x0, x28
    bl   ap_cstr_eq
    cbnz w0, .st_parse_root
    b    .st_arg_n
.st_parse_fb:
    add  x0, x27, #2
    cmp  x0, x26
    b.ge .st_arg_n
    add  x27, x27, #1
    add  x0, x22, #8
    ldr  x0, [x0, x27, lsl #3]
    bl   ap_atoi
    mov  w23, w0
    add  x27, x27, #1
    add  x0, x22, #8
    ldr  x0, [x0, x27, lsl #3]
    bl   ap_atoi
    mov  w24, w0
    b    .st_arg_n
.st_parse_root:
    add  x0, x27, #1
    cmp  x0, x26
    b.ge .st_arg_n
    add  x27, x27, #1
    add  x0, x22, #8
    ldr  x25, [x0, x27, lsl #3]
.st_arg_n:
    add  x27, x27, #1
    b    .st_arg_l

.st_args_done:
    // Initialize state (w, h, root)
    mov  w0, w23
    mov  w1, w24
    mov  x2, x25
    bl   ax_fb_init_impl

    // Compute fb_bytes = w * h * 4 and mmap framebuffer
    ldr  w0, [x29, #ST_W]
    ldr  w1, [x29, #ST_H]
    umull x2, w0, w1
    lsl  x2, x2, #2
    str  x2, [x29, #ST_FB_BYTES]
    lsl  w3, w0, #2
    str  w3, [x29, #ST_STRIDE]

    mov  x0, #0
    mov  x1, x2
    mov  x2, #3
    mov  x3, #0x22
    mov  x4, #-1
    mov  x5, #0
    mov  x8, #SYS_MMAP
    svc  #0
    cmp  x0, #0
    b.lt .st_fail_state
    str  x0, [x29, #ST_FB_PTR]
    mov  x19, x0
    ldr  w20, [x29, #ST_STRIDE]

.st_draw_send:
    mov  x0, x19
    mov  w1, w20
    bl   ax_fb_render_impl
    bl   ap_write_fb
    cmp  x0, #0
    b.lt .st_exit_ok

.st_read_line:
    mov  x23, #0
    add  x21, x29, #ST_LINE_BUF
.st_rb_l:
    cmp  x23, #126
    b.ge .st_rb_end
    mov  x0, #0
    add  x1, x21, x23
    mov  x2, #1
    mov  x8, #SYS_READ
    svc  #0
    cmp  x0, #0
    b.le .st_rb_eof
    ldrb w3, [x21, x23]
    add  x23, x23, #1
    cmp  w3, #10                    // '\n'
    b.eq .st_rb_end
    b    .st_rb_l
.st_rb_eof:
    cbz  x23, .st_exit_ok
.st_rb_end:
    strb wzr, [x21, x23]
    mov  x24, x21
.st_sk_ws:
    ldrb w3, [x24]
    cmp  w3, #32
    b.eq .st_sk_adv
    cmp  w3, #13
    b.eq .st_sk_adv
    b    .st_cmd
.st_sk_adv:
    add  x24, x24, #1
    b    .st_sk_ws
.st_cmd:
    ldrb w3, [x24]
    cmp  w3, #'Q'
    b.eq .st_exit_ok
    cmp  w3, #'q'
    b.eq .st_exit_ok
    cmp  w3, #'U'
    b.eq .st_cmd_up
    cmp  w3, #'u'
    b.eq .st_cmd_up
    cmp  w3, #'M'
    b.eq .st_cmd_move
    cmp  w3, #'m'
    b.eq .st_cmd_move
    cmp  w3, #'T'
    b.eq .st_cmd_tap
    cmp  w3, #'t'
    b.eq .st_cmd_tap
    b    .st_read_line

.st_cmd_up:
    mov  w0, #2
    mov  w1, #0
    mov  w2, #0
    bl   ax_fb_touch_impl
    b    .st_read_line

.st_cmd_move:
    add  x24, x24, #1
    bl   ap_parse_int
    mov  w25, w0
    bl   ap_parse_int
    mov  w26, w0
    mov  w0, #1                     // MOVE / DRAG
    mov  w1, w25
    mov  w2, w26
    bl   ax_fb_touch_impl
    b    .st_draw_send

.st_cmd_tap:
    add  x24, x24, #1
    bl   ap_parse_int
    mov  w25, w0
    bl   ap_parse_int
    mov  w26, w0
    mov  w0, #0                     // TAP / DOWN
    mov  w1, w25
    mov  w2, w26
    bl   ax_fb_touch_impl
    cbnz w0, .st_exit_ok
    b    .st_draw_send

.st_exit_ok:
    ldr  x0, [x29, #ST_FB_PTR]
    ldr  x1, [x29, #ST_FB_BYTES]
    cbz  x0, .st_unmap_st
    mov  x8, #SYS_MUNMAP
    svc  #0
.st_unmap_st:
    mov  x0, x29
    mov  x1, #STATE_MMAP_SZ
    mov  x8, #SYS_MUNMAP
    svc  #0
    mov  x0, #0
    mov  x8, #SYS_EXIT
    svc  #0

.st_fail_state:
    mov  x0, x29
    mov  x1, #STATE_MMAP_SZ
    mov  x8, #SYS_MUNMAP
    svc  #0
.st_fail:
    mov  x0, #1
    mov  x8, #SYS_EXIT
    svc  #0

// ==================================================================
// Public C/JNI ABI Exports for ET_DYN (libaxfm.so)
// Compute g_state PC-relatively inside PT_LOAD[1] RW segment (0x10100).
// Blob starts at vaddr 0x1000 inside PT_LOAD[0].
// ==================================================================
ap_get_so_state:
    adr  x9, .L_so_base
    lsr  x9, x9, #12
    lsl  x9, x9, #12                // load_base + 0x1000
    add  x9, x9, #0x0f, lsl #12     // load_base + 0x10000
    add  x9, x9, #0x100             // load_base + 0x10100 (g_state in RW .bss)
    ret

ax_fb_init:
    stp  x29, x30, [sp, #-64]!
    stp  x19, x20, [sp, #16]
    stp  x21, x22, [sp, #32]
    stp  x23, x24, [sp, #48]
    bl   ap_get_so_state
    mov  x29, x9
    bl   ax_fb_init_impl
    ldp  x23, x24, [sp, #48]
    ldp  x21, x22, [sp, #32]
    ldp  x19, x20, [sp, #16]
    ldp  x29, x30, [sp], #64
    ret

ax_fb_touch:
    stp  x29, x30, [sp, #-64]!
    stp  x19, x20, [sp, #16]
    stp  x21, x22, [sp, #32]
    stp  x23, x24, [sp, #48]
    bl   ap_get_so_state
    mov  x29, x9
    bl   ax_fb_touch_impl
    ldp  x23, x24, [sp, #48]
    ldp  x21, x22, [sp, #32]
    ldp  x19, x20, [sp, #16]
    ldp  x29, x30, [sp], #64
    ret

ax_fb_render:
    stp  x29, x30, [sp, #-64]!
    stp  x19, x20, [sp, #16]
    stp  x21, x22, [sp, #32]
    stp  x23, x24, [sp, #48]
    bl   ap_get_so_state
    mov  x29, x9
    bl   ax_fb_render_impl
    ldp  x23, x24, [sp, #48]
    ldp  x21, x22, [sp, #32]
    ldp  x19, x20, [sp, #16]
    ldp  x29, x30, [sp], #64
    ret

// ==================================================================
// ax_fb_init_impl(w0=width, w1=height, x2=root_cstr) -> w0=0
// ==================================================================
ax_fb_init_impl:
    stp  x29, x30, [sp, #-32]!
    stp  x19, x20, [sp, #16]
    mov  x19, x2                    // save root

    // Clamp dimensions (fallback 480x800 if <= 0)
    cmp  w0, #0
    b.le .in_def_w
    cmp  w0, #MAX_DIM
    b.le .in_ok_w
    mov  w0, #MAX_DIM
    b    .in_ok_w
.in_def_w:
    mov  w0, #DEFAULT_W
.in_ok_w:
    cmp  w1, #0
    b.le .in_def_h
    cmp  w1, #MAX_DIM
    b.le .in_ok_h
    mov  w1, #MAX_DIM
    b    .in_ok_h
.in_def_h:
    mov  w1, #DEFAULT_H
.in_ok_h:
    str  w0, [x29, #ST_W]
    str  w1, [x29, #ST_H]

    // scale = clamp(W / 360, 1, 3)
    mov  w3, #360
    udiv w2, w0, w3
    cmp  w2, #1
    b.ge .in_sc_hi
    mov  w2, #1
.in_sc_hi:
    cmp  w2, #3
    b.le .in_sc_ok
    mov  w2, #3
.in_sc_ok:
    str  w2, [x29, #ST_SCALE]

    // Compute proportional layout metrics
    bl   ap_compute_layout

    // Default state
    mov  w0, #1
    str  w0, [x29, #ST_THEME]
    str  wzr, [x29, #ST_HEX]
    str  wzr, [x29, #ST_SEL]
    str  wzr, [x29, #ST_SEL_PREV]
    str  wzr, [x29, #ST_SCROLL]
    str  wzr, [x29, #ST_DRAG_ACT]
    str  wzr, [x29, #ST_DRAG_ACC]
    str  wzr, [x29, #ST_SHIFT_ROWS]
    str  wzr, [x29, #ST_EXIT_REQ]
    str  w0, [x29, #ST_INIT_DONE]

    // Sanitize root path -> ST_CWD
    mov  x0, x19
    cbz  x0, .in_def_root
    ldrb w3, [x0]
    cbnz w3, .in_san
.in_def_root:
    adr  x0, str_dot
.in_san:
    add  x1, x29, #ST_CWD
    bl   ap_sanitize_path
    cmp  w0, #0
    b.ge .in_scan
    adr  x0, str_dot
    add  x1, x29, #ST_CWD
    bl   ap_cstr_copy

.in_scan:
    bl   ap_scan_dir
    bl   ap_load_selected_preview

    // Mark full screen dirty
    mov  w0, #DF_FULL
    bl   ap_mark_dirty

    mov  w0, #0
    ldp  x19, x20, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// ==================================================================
// Compute DPI-scaled layout geometry into [x29 + LY_*]
// Matches exact 480x800 coordinates when W=480, H=800, scale=1!
// ==================================================================
ap_compute_layout:
    ldr  w0, [x29, #ST_W]
    ldr  w1, [x29, #ST_H]
    ldr  w2, [x29, #ST_SCALE]

    mov  w3, #8;  mul w4, w3, w2; str w4, [x29, #LY_FONT_W]
    mov  w3, #16; mul w4, w3, w2; str w4, [x29, #LY_FONT_H]
    mov  w3, #56; mul w4, w3, w2; str w4, [x29, #LY_TB_H]
    mov  w3, #64; mul w4, w3, w2; str w4, [x29, #LY_PATH_Y]
    mov  w3, #32; mul w4, w3, w2; str w4, [x29, #LY_PATH_H]
    mov  w3, #104; mul w5, w3, w2; str w5, [x29, #LY_PANE_Y]
    mov  w3, #36; mul w6, w3, w2; str w6, [x29, #LY_STAT_H]
    sub  w7, w1, w6; str w7, [x29, #LY_STAT_Y]
    sub  w8, w7, w5
    mov  w3, #8; mul w9, w3, w2
    sub  w8, w8, w9
    cmp  w8, #64
    b.ge .cl_ph
    mov  w8, #64
.cl_ph:
    str  w8, [x29, #LY_PANE_H]

    // left_x = 8*s, left_w = (W * 43) / 100  (206 at 480, 464 at 1080)
    str  w9, [x29, #LY_LEFT_X]
    mov  w3, #43
    mul  w10, w0, w3
    mov  w3, #100
    udiv w10, w10, w3
    str  w10, [x29, #LY_LEFT_W]

    // right_x = left_x + left_w + 8*s, right_w = W - right_x - 8*s
    add  w11, w9, w10
    add  w11, w11, w9
    str  w11, [x29, #LY_RIGHT_X]
    sub  w12, w0, w11
    sub  w12, w12, w9
    str  w12, [x29, #LY_RIGHT_W]

    // row_h = 48*s, list_y = pane_y + 32*s (136 at 480x800, s=1)
    mov  w3, #48; mul w13, w3, w2; str w13, [x29, #LY_ROW_H]
    mov  w3, #32; mul w14, w3, w2; add w14, w5, w14; str w14, [x29, #LY_LIST_Y]
    sub  w15, w8, w14
    add  w15, w15, w5
    sub  w15, w15, w9
    cmp  w15, w13
    b.ge .cl_vr
    mov  w15, w13
.cl_vr:
    udiv w15, w15, w13
    cmp  w15, #1
    b.ge .cl_vr_ok
    mov  w15, #1
.cl_vr_ok:
    str  w15, [x29, #LY_VIS_ROWS]
    ret

// ==================================================================
// ax_fb_touch_impl(w0=type, w1=x, w2=y) -> w0 (1 if EXIT tapped, else 0)
//   type: 0=DOWN/TAP, 1=MOVE/DRAG, 2=UP, 3=BACK, 4=REFR, 5=THEME, 6=HEX
// ==================================================================
ax_fb_touch_impl:
    stp  x29, x30, [sp, #-48]!
    stp  x19, x20, [sp, #16]
    stp  x21, x22, [sp, #32]

    cmp  w0, #2
    b.eq .tc_up
    cmp  w0, #1
    b.eq .tc_move
    cmp  w0, #3
    b.eq .tc_act_back
    cmp  w0, #4
    b.eq .tc_act_refr
    cmp  w0, #5
    b.eq .tc_act_theme
    cmp  w0, #6
    b.eq .tc_act_hex

    // type == 0: DOWN / TAP
    mov  w19, w1                    // x
    mov  w20, w2                    // y
    str  w20, [x29, #ST_DRAG_Y]
    str  wzr, [x29, #ST_DRAG_ACC]
    mov  w3, #1
    str  w3, [x29, #ST_DRAG_ACT]

    ldr  w21, [x29, #ST_W]
    ldr  w22, [x29, #ST_SCALE]

    // Top toolbar buttons: y in [12*s, 44*s]
    mov  w3, #12; mul w4, w3, w22
    mov  w3, #44; mul w5, w3, w22
    cmp  w20, w4
    b.lt .tc_chk_hex
    cmp  w20, w5
    b.gt .tc_chk_hex

    // [EXIT]: [W - 76*s, W - 12*s]
    mov  w3, #76; mul w4, w3, w22; sub w4, w21, w4
    mov  w3, #12; mul w5, w3, w22; sub w5, w21, w5
    cmp  w19, w4
    b.lt .tc_tb_thm
    cmp  w19, w5
    b.gt .tc_tb_thm
    mov  w0, #1
    str  w0, [x29, #ST_EXIT_REQ]
    b    .tc_ret_exit

.tc_tb_thm:
    // [THEME]: [W - 144*s, W - 84*s]
    mov  w3, #144; mul w4, w3, w22; sub w4, w21, w4
    mov  w3, #84;  mul w5, w3, w22; sub w5, w21, w5
    cmp  w19, w4
    b.lt .tc_tb_refr
    cmp  w19, w5
    b.gt .tc_tb_refr
.tc_act_theme:
    ldr  w0, [x29, #ST_THEME]
    eor  w0, w0, #1
    str  w0, [x29, #ST_THEME]
    mov  w0, #DF_FULL
    bl   ap_mark_dirty
    b    .tc_ret_ok

.tc_tb_refr:
    // [REFR]: [W - 208*s, W - 152*s]
    mov  w3, #208; mul w4, w3, w22; sub w4, w21, w4
    mov  w3, #152; mul w5, w3, w22; sub w5, w21, w5
    cmp  w19, w4
    b.lt .tc_tb_back
    cmp  w19, w5
    b.gt .tc_tb_back
.tc_act_refr:
    bl   ap_scan_dir
    bl   ap_load_selected_preview
    mov  w0, #DF_FULL
    bl   ap_mark_dirty
    b    .tc_ret_ok

.tc_tb_back:
    // [BACK]: [W - 272*s, W - 216*s]
    mov  w3, #272; mul w4, w3, w22; sub w4, w21, w4
    mov  w3, #216; mul w5, w3, w22; sub w5, w21, w5
    cmp  w19, w4
    b.lt .tc_chk_hex
    cmp  w19, w5
    b.gt .tc_chk_hex
.tc_act_back:
    bl   ap_go_parent_dir
    bl   ap_scan_dir
    cmp  w0, #0
    b.ge .tc_back_ok
    add  x0, x29, #ST_CWD
    LEA_ST x1, ST_PREV_CWD
    bl   ap_cstr_copy
    b    .tc_back_dr
.tc_back_ok:
    bl   ap_load_selected_preview
.tc_back_dr:
    mov  w0, #DF_FULL
    bl   ap_mark_dirty
    b    .tc_ret_ok

.tc_chk_hex:
    // [HEX]/[TXT] toggle: x in [W - 88*s, W - 16*s], y in [pane_y + 4*s, pane_y + 32*s]
    ldr  w6, [x29, #LY_PANE_Y]
    mov  w3, #88; mul w4, w3, w22; sub w4, w21, w4
    mov  w3, #16; mul w5, w3, w22; sub w5, w21, w5
    cmp  w19, w4
    b.lt .tc_chk_list
    cmp  w19, w5
    b.gt .tc_chk_list
    mov  w3, #4;  mul w4, w3, w22; add w4, w6, w4
    mov  w3, #32; mul w5, w3, w22; add w5, w6, w5
    cmp  w20, w4
    b.lt .tc_chk_list
    cmp  w20, w5
    b.gt .tc_chk_list
.tc_act_hex:
    ldr  w0, [x29, #ST_HEX]
    eor  w0, w0, #1
    str  w0, [x29, #ST_HEX]
    mov  w0, #(DF_PREVIEW | DF_STATUS)
    bl   ap_mark_dirty
    b    .tc_ret_ok

.tc_chk_list:
    // Left-pane file list hit test
    ldr  w4, [x29, #LY_LEFT_X]
    ldr  w5, [x29, #LY_LEFT_W]
    add  w5, w4, w5
    cmp  w19, w4
    b.lt .tc_ret_ok
    cmp  w19, w5
    b.ge .tc_ret_ok
    ldr  w6, [x29, #LY_LIST_Y]
    ldr  w7, [x29, #LY_VIS_ROWS]
    ldr  w8, [x29, #LY_ROW_H]
    cbz  w8, .tc_ret_ok
    mul  w9, w7, w8
    add  w9, w6, w9
    cmp  w20, w6
    b.lt .tc_ret_ok
    cmp  w20, w9
    b.ge .tc_ret_ok

    sub  w10, w20, w6
    udiv w10, w10, w8               // visible row
    ldr  w11, [x29, #ST_SCROLL]
    cmp  w11, #0
    b.lt .tc_ret_ok
    add  w10, w10, w11              // absolute entry idx
    cmp  w10, #0
    b.lt .tc_ret_ok
    cmp  w10, #MAX_ENTRIES
    b.ge .tc_ret_ok
    ldr  w12, [x29, #ST_CNT]
    cmp  w12, #0
    b.le .tc_ret_ok
    cmp  w10, w12
    b.ge .tc_ret_ok

    ldr  w13, [x29, #ST_SEL]
    cmp  w10, w13
    b.ne .tc_select_new

    // Re-tapping an already-selected directory navigates into it safely!
    LEA_ST x0, ST_ENTRIES
    mov  w1, #ENTRY_SZ
    umaddl x0, w10, w1, x0
    ldrb w2, [x0, #56]              // d_type
    cmp  w2, #DT_DIR
    b.ne .tc_ret_ok
    mov  w0, w10                    // pass entry index explicitly in w0
    bl   ap_enter_dir
    mov  w0, #DF_FULL
    bl   ap_mark_dirty
    b    .tc_ret_ok

.tc_select_new:
    str  w13, [x29, #ST_SEL_PREV]
    str  w10, [x29, #ST_SEL]
    bl   ap_load_selected_preview
    mov  w0, #(DF_LIST | DF_PREVIEW | DF_PATHBAR)
    bl   ap_mark_dirty
    b    .tc_ret_ok

.tc_move:
    // Smooth drag scrolling (M <x> <y>)
    ldr  w3, [x29, #ST_DRAG_ACT]
    cbnz w3, .tc_mv_go
    mov  w3, #1
    str  w3, [x29, #ST_DRAG_ACT]
    str  w2, [x29, #ST_DRAG_Y]
    str  wzr, [x29, #ST_DRAG_ACC]
    b    .tc_ret_ok
.tc_mv_go:
    ldr  w3, [x29, #ST_DRAG_Y]
    sub  w4, w3, w2                 // dy > 0 means drag up -> scroll down
    str  w2, [x29, #ST_DRAG_Y]
    ldr  w5, [x29, #ST_DRAG_ACC]
    add  w5, w5, w4
    ldr  w6, [x29, #LY_ROW_H]
    sdiv w7, w5, w6                 // delta rows
    cbz  w7, .tc_mv_save
    mul  w8, w7, w6
    sub  w5, w5, w8
    str  w5, [x29, #ST_DRAG_ACC]

    ldr  w9, [x29, #ST_SCROLL]
    add  w10, w9, w7
    ldr  w11, [x29, #ST_CNT]
    ldr  w12, [x29, #LY_VIS_ROWS]
    sub  w13, w11, w12
    cmp  w13, #0
    b.ge .tc_mv_cmax
    mov  w13, #0
.tc_mv_cmax:
    cmp  w10, #0
    b.ge .tc_mv_cmin
    mov  w10, #0
.tc_mv_cmin:
    cmp  w10, w13
    b.le .tc_mv_cok
    mov  w10, w13
.tc_mv_cok:
    sub  w14, w10, w9               // actual rows shifted
    cbz  w14, .tc_ret_ok
    str  w10, [x29, #ST_SCROLL]
    ldr  w15, [x29, #ST_SHIFT_ROWS]
    add  w15, w15, w14
    str  w15, [x29, #ST_SHIFT_ROWS]
    mov  w0, #(DF_LIST | DF_SCROLL_SHIFT)
    bl   ap_mark_dirty
    b    .tc_ret_ok
.tc_mv_save:
    str  w5, [x29, #ST_DRAG_ACC]
    b    .tc_ret_ok

.tc_up:
    str  wzr, [x29, #ST_DRAG_ACT]
    str  wzr, [x29, #ST_DRAG_ACC]
.tc_ret_ok:
    mov  w0, #0
    ldp  x21, x22, [sp, #32]
    ldp  x19, x20, [sp, #16]
    ldp  x29, x30, [sp], #48
    ret
.tc_ret_exit:
    mov  w0, #1
    ldp  x21, x22, [sp, #32]
    ldp  x19, x20, [sp, #16]
    ldp  x29, x30, [sp], #48
    ret

// ==================================================================
// Dirty-rect damage tracking helper
// ==================================================================
ap_mark_dirty:
    ldr  w1, [x29, #ST_DIRTY_FLAGS]
    orr  w1, w1, w0
    str  w1, [x29, #ST_DIRTY_FLAGS]
    mov  w2, #1
    str  w2, [x29, #ST_DIRTY_ACT]
    ldr  w3, [x29, #ST_W]
    ldr  w4, [x29, #ST_H]
    str  wzr, [x29, #ST_DIRTY_X0]
    str  wzr, [x29, #ST_DIRTY_Y0]
    str  w3,  [x29, #ST_DIRTY_X1]
    str  w4,  [x29, #ST_DIRTY_Y1]
    ret

// ==================================================================
// ax_fb_render_impl(x0=pixels, w1=stride_bytes) -> w0 (1=drew, 0=clean)
// Zero-copy write directly into caller buffer respecting stride_bytes!
// ==================================================================
ax_fb_render_impl:
    stp  x29, x30, [sp, #-80]!
    stp  x19, x20, [sp, #16]
    stp  x21, x22, [sp, #32]
    stp  x23, x24, [sp, #48]
    stp  x25, x26, [sp, #64]

    cbz  x0, .rn_clean
    mov  x19, x0                    // pixels
    mov  w20, w1                    // stride_bytes
    ldr  w2, [x29, #ST_W]
    lsl  w3, w2, #2
    cmp  w20, w3
    b.ge .rn_st_ok
    mov  w20, w3                    // enforce stride >= width * 4
.rn_st_ok:
    str  w20, [x29, #ST_STRIDE]

    // Dirty gate: static frames redraw 0 pixels!
    ldr  w21, [x29, #ST_DIRTY_ACT]
    cbz  w21, .rn_clean

    // Ensure palette is loaded
    bl   ap_load_palette

    ldr  w22, [x29, #ST_DIRTY_FLAGS]
    tst  w22, #DF_FULL
    b.eq .rn_partial

    // Full redraw
    bl   ap_draw_full_ui
    b    .rn_done

.rn_partial:
    tst  w22, #DF_PATHBAR
    b.eq .rn_p_list
    bl   ap_draw_pathbar
.rn_p_list:
    tst  w22, #DF_LIST
    b.eq .rn_p_prev
    tst  w22, #DF_SCROLL_SHIFT
    b.eq .rn_p_rows
    // Scroll optimization: shift existing list pixels before painting exposed strip
    bl   ap_shift_list_pixels
    bl   ap_draw_list_pane
    b    .rn_p_prev
.rn_p_rows:
    // Row tap: redraw only previous & newly selected rows + scrollbar
    ldr  w0, [x29, #ST_SEL_PREV]
    bl   ap_draw_single_row
    ldr  w0, [x29, #ST_SEL]
    bl   ap_draw_single_row
    bl   ap_draw_scrollbar
.rn_p_prev:
    tst  w22, #DF_PREVIEW
    b.eq .rn_p_stat
    bl   ap_draw_right_pane
.rn_p_stat:
    tst  w22, #DF_STATUS
    b.eq .rn_done
    bl   ap_draw_status_bar

.rn_done:
    str  wzr, [x29, #ST_DIRTY_ACT]
    str  wzr, [x29, #ST_DIRTY_FLAGS]
    str  wzr, [x29, #ST_SHIFT_ROWS]
    ldr  w0, [x29, #ST_SEL]
    str  w0, [x29, #ST_SEL_PREV]
    mov  w0, #1
    b    .rn_exit
.rn_clean:
    mov  w0, #0
.rn_exit:
    ldp  x25, x26, [sp, #64]
    ldp  x23, x24, [sp, #48]
    ldp  x21, x22, [sp, #32]
    ldp  x19, x20, [sp, #16]
    ldp  x29, x30, [sp], #80
    ret

// ==================================================================
// Palette loader
// ==================================================================
ap_load_palette:
    ldr  w0, [x29, #ST_THEME]
    cbz  w0, .pl_lt
    ldr  w0, =0xff0d1117; str w0, [x29, #PAL_BG]
    ldr  w0, =0xff161b22; str w0, [x29, #PAL_TOPBAR]
    ldr  w0, =0xff1c2128; str w0, [x29, #PAL_PANEL]
    ldr  w0, =0xff30363d; str w0, [x29, #PAL_BORDER]
    ldr  w0, =0xffe6edf3; str w0, [x29, #PAL_TEXT]
    ldr  w0, =0xff8b949e; str w0, [x29, #PAL_MUTED]
    ldr  w0, =0xff58a6ff; str w0, [x29, #PAL_ACCENT]
    ldr  w0, =0xff1f3a5f; str w0, [x29, #PAL_SEL_BG]
    ldr  w0, =0xff262c36; str w0, [x29, #PAL_BTN_BG]
    ldr  w0, =0xff3fb950; str w0, [x29, #PAL_GREEN]
    ret
.pl_lt:
    ldr  w0, =0xfff6f8fa; str w0, [x29, #PAL_BG]
    ldr  w0, =0xffffffff; str w0, [x29, #PAL_TOPBAR]
    ldr  w0, =0xffffffff; str w0, [x29, #PAL_PANEL]
    ldr  w0, =0xffd0d7de; str w0, [x29, #PAL_BORDER]
    ldr  w0, =0xff1f2328; str w0, [x29, #PAL_TEXT]
    ldr  w0, =0xff57606a; str w0, [x29, #PAL_MUTED]
    ldr  w0, =0xff0969da; str w0, [x29, #PAL_ACCENT]
    ldr  w0, =0xffddf4ff; str w0, [x29, #PAL_SEL_BG]
    ldr  w0, =0xffeef2f6; str w0, [x29, #PAL_BTN_BG]
    ldr  w0, =0xff1a7f37; str w0, [x29, #PAL_GREEN]
    ret

// ==================================================================
// Full UI and Sub-Region Drawing Helpers (100% stride_bytes aware!)
// ==================================================================
ap_draw_full_ui:
    stp  x29, x30, [sp, #-16]!
    // Clear background
    mov  w0, #0
    mov  w1, #0
    ldr  w2, [x29, #ST_W]
    ldr  w3, [x29, #ST_H]
    ldr  w4, [x29, #PAL_BG]
    bl   ap_fill_rect
    bl   ap_draw_topbar
    bl   ap_draw_pathbar
    bl   ap_draw_list_pane
    bl   ap_draw_right_pane
    bl   ap_draw_status_bar
    ldp  x29, x30, [sp], #16
    ret

ap_draw_topbar:
    stp  x29, x30, [sp, #-32]!
    stp  x21, x22, [sp, #16]
    ldr  w21, [x29, #ST_W]
    ldr  w22, [x29, #ST_SCALE]

    mov  w0, #0; mov w1, #0; mov w2, w21; ldr w3, [x29, #LY_TB_H]; ldr w4, [x29, #PAL_TOPBAR]; bl ap_fill_rect
    ldr  w1, [x29, #LY_TB_H]; sub w1, w1, #1
    mov  w0, #0; mov w2, w21; mov w3, #1; ldr w4, [x29, #PAL_BORDER]; bl ap_fill_rect

    mov  w3, #14; mul w0, w3, w22
    mov  w3, #20; mul w1, w3, w22
    adr  x2, str_title
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_draw_text

    // [BACK]
    mov  w3, #272; mul w0, w3, w22; sub w0, w21, w0
    mov  w3, #56;  mul w2, w3, w22
    adr  x5, str_back; ldr w6, [x29, #PAL_TEXT]; bl ap_draw_tb_btn
    // [REFR]
    mov  w3, #208; mul w0, w3, w22; sub w0, w21, w0
    mov  w3, #56;  mul w2, w3, w22
    adr  x5, str_refr; ldr w6, [x29, #PAL_TEXT]; bl ap_draw_tb_btn
    // [THEME]
    mov  w3, #144; mul w0, w3, w22; sub w0, w21, w0
    mov  w3, #60;  mul w2, w3, w22
    adr  x5, str_thm;  ldr w6, [x29, #PAL_ACCENT]; bl ap_draw_tb_btn
    // [EXIT]
    mov  w3, #76;  mul w0, w3, w22; sub w0, w21, w0
    mov  w3, #64;  mul w2, w3, w22
    adr  x5, str_exit; ldr w6, [x29, #PAL_TEXT]; bl ap_draw_tb_btn

    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// w0=bx, w2=bw, x5=label, w6=fg
ap_draw_tb_btn:
    stp  x29, x30, [sp, #-48]!
    stp  x0, x2, [sp, #16]
    stp  x5, x6, [sp, #32]
    ldr  w7, [x29, #ST_SCALE]
    mov  w3, #12; mul w1, w3, w7
    mov  w3, #32; mul w3, w3, w7
    ldr  w4, [x29, #PAL_BTN_BG]
    bl   ap_fill_rect
    ldp  x0, x2, [sp, #16]
    ldr  w7, [x29, #ST_SCALE]
    mov  w3, #12; mul w1, w3, w7
    mov  w3, #32; mul w3, w3, w7
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_stroke_rect
    ldp  x0, x2, [sp, #16]
    ldp  x5, x6, [sp, #32]
    ldr  w7, [x29, #ST_SCALE]
    mov  w3, #10; mul w3, w3, w7; add w0, w0, w3
    mov  w3, #20; mul w1, w3, w7
    mov  x2, x5
    mov  w4, w6
    bl   ap_draw_text
    ldp  x29, x30, [sp], #48
    ret

ap_draw_pathbar:
    stp  x29, x30, [sp, #-32]!
    stp  x21, x22, [sp, #16]
    ldr  w21, [x29, #ST_W]
    ldr  w22, [x29, #ST_SCALE]
    mov  w3, #8; mul w0, w3, w22
    ldr  w1, [x29, #LY_PATH_Y]
    mov  w3, #16; mul w4, w3, w22; sub w2, w21, w4
    ldr  w3, [x29, #LY_PATH_H]
    ldr  w4, [x29, #PAL_PANEL]
    bl   ap_fill_rect

    mov  w3, #8; mul w0, w3, w22
    ldr  w1, [x29, #LY_PATH_Y]
    mov  w3, #16; mul w4, w3, w22; sub w2, w21, w4
    ldr  w3, [x29, #LY_PATH_H]
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_stroke_rect

    mov  w3, #18; mul w0, w3, w22
    ldr  w1, [x29, #LY_PATH_Y]
    mov  w3, #8; mul w4, w3, w22; add w1, w1, w4
    add  x2, x29, #ST_CWD
    ldr  w4, [x29, #PAL_TEXT]
    bl   ap_draw_text

    // Selected entry name on right side of path bar if entries exist
    ldr  w5, [x29, #ST_CNT]
    cbz  w5, .dpb_d
    ldr  w6, [x29, #ST_SEL]
    cmp  w6, w5
    b.ge .dpb_d
    LEA_ST x2, ST_ENTRIES
    mov  w3, #ENTRY_SZ
    umaddl x2, w6, w3, x2
    ldr  w0, [x29, #LY_RIGHT_X]
    ldr  w1, [x29, #LY_PATH_Y]
    mov  w3, #8; mul w4, w3, w22; add w1, w1, w4
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_draw_text
.dpb_d:
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

ap_draw_list_pane:
    stp  x29, x30, [sp, #-32]!
    stp  x21, x22, [sp, #16]
    ldr  w22, [x29, #ST_SCALE]
    ldr  w0, [x29, #LY_LEFT_X]
    ldr  w1, [x29, #LY_PANE_Y]
    ldr  w2, [x29, #LY_LEFT_W]
    ldr  w3, [x29, #LY_PANE_H]
    ldr  w4, [x29, #PAL_PANEL]
    bl   ap_fill_rect

    ldr  w0, [x29, #LY_LEFT_X]
    ldr  w1, [x29, #LY_PANE_Y]
    ldr  w2, [x29, #LY_LEFT_W]
    ldr  w3, [x29, #LY_PANE_H]
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_stroke_rect

    // Header: "FILES (<count>)"
    add  x0, x29, #ST_TMP_STR
    adr  x1, str_files_pfx
    bl   ap_cstr_copy
    add  x0, x29, #ST_TMP_STR
    ldr  w1, [x29, #ST_CNT]
    bl   ap_append_u32
    add  x0, x29, #ST_TMP_STR
    adr  x1, str_rparen
    bl   ap_cstr_cat

    ldr  w0, [x29, #LY_LEFT_X]; mov w3, #10; mul w4, w3, w22; add w0, w0, w4
    ldr  w1, [x29, #LY_PANE_Y]; mov w3, #9;  mul w4, w3, w22; add w1, w1, w4
    add  x2, x29, #ST_TMP_STR
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text

    ldr  w0, [x29, #LY_LEFT_X]
    ldr  w1, [x29, #LY_LIST_Y]; sub w1, w1, #2
    ldr  w2, [x29, #LY_LEFT_W]
    mov  w3, #1
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_fill_rect

    bl   ap_draw_scrollbar

    ldr  w21, [x29, #ST_SCROLL]
    ldr  w5,  [x29, #LY_VIS_ROWS]
    add  w22, w21, w5
.dlp_l:
    cmp  w21, w22
    b.ge .dlp_d
    mov  w0, w21
    bl   ap_draw_single_row
    add  w21, w21, #1
    b    .dlp_l
.dlp_d:
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// Shift existing list pixels vertically on scroll before redrawing exposed strip
ap_shift_list_pixels:
    ldr  w0, [x29, #ST_SHIFT_ROWS]
    cbz  w0, .slp_done
    ldr  w1, [x29, #LY_ROW_H]
    ldr  w2, [x29, #LY_VIS_ROWS]
    mul  w3, w2, w1                 // total list px height
    cmp  w0, #0
    b.gt .slp_up
    neg  w4, w0
    b    .slp_chk
.slp_up:
    mov  w4, w0
.slp_chk:
    mul  w4, w4, w1                 // shift_px
    cmp  w4, w3
    b.ge .slp_done
    ldr  w5, [x29, #LY_LEFT_X]; add w5, w5, #2
    ldr  w6, [x29, #LY_LEFT_W]; sub w6, w6, #12
    cmp  w6, #1
    b.le .slp_done
    ldr  w7, [x29, #LY_LIST_Y]
    sub  w8, w3, w4                 // copy_rows
    cmp  w0, #0
    b.lt .slp_down_loop

    // Scroll down: copy row [y+shift_px] -> [y] ascending
    mov  w9, #0
.slp_u_y:
    cmp  w9, w8
    b.ge .slp_done
    add  w10, w7, w9                // dst_y
    add  w11, w10, w4               // src_y
    umull x12, w10, w20
    umull x13, w11, w20
    add  x12, x12, x5, lsl #2
    add  x13, x13, x5, lsl #2
    add  x12, x19, x12
    add  x13, x19, x13
    mov  w14, #0
.slp_u_x:
    cmp  w14, w6
    b.ge .slp_u_n
    ldr  w15, [x13, x14, lsl #2]
    str  w15, [x12, x14, lsl #2]
    add  w14, w14, #1
    b    .slp_u_x
.slp_u_n:
    add  w9, w9, #1
    b    .slp_u_y

.slp_down_loop:
    // Scroll up: copy row [y] -> [y+shift_px] descending
    mov  w9, w8
.slp_d_y:
    cbz  w9, .slp_done
    sub  w9, w9, #1
    add  w11, w7, w9                // src_y
    add  w10, w11, w4               // dst_y
    umull x12, w10, w20
    umull x13, w11, w20
    add  x12, x12, x5, lsl #2
    add  x13, x13, x5, lsl #2
    add  x12, x19, x12
    add  x13, x19, x13
    mov  w14, #0
.slp_d_x:
    cmp  w14, w6
    b.ge .slp_d_y
    ldr  w15, [x13, x14, lsl #2]
    str  w15, [x12, x14, lsl #2]
    add  w14, w14, #1
    b    .slp_d_x
.slp_done:
    ret

ap_draw_scrollbar:
    stp  x29, x30, [sp, #-16]!
    ldr  w5, [x29, #ST_SCALE]
    ldr  w0, [x29, #LY_LEFT_X]
    ldr  w1, [x29, #LY_LEFT_W]
    add  w0, w0, w1
    mov  w2, #6; mul w2, w2, w5
    sub  w0, w0, w2
    sub  w0, w0, #2
    ldr  w1, [x29, #LY_LIST_Y]
    ldr  w3, [x29, #LY_PANE_H]
    ldr  w4, [x29, #LY_PANE_Y]
    add  w3, w3, w4
    sub  w3, w3, w1
    sub  w3, w3, #4
    ldr  w4, [x29, #PAL_BG]
    bl   ap_fill_rect

    // Thumb position
    ldr  w5, [x29, #ST_SCALE]
    ldr  w0, [x29, #LY_LEFT_X]
    ldr  w1, [x29, #LY_LEFT_W]
    add  w0, w0, w1
    mov  w2, #6; mul w2, w2, w5
    sub  w0, w0, w2
    sub  w0, w0, #2
    ldr  w1, [x29, #LY_LIST_Y]
    ldr  w6, [x29, #LY_PANE_H]
    ldr  w7, [x29, #LY_PANE_Y]
    add  w6, w6, w7
    sub  w6, w6, w1
    sub  w6, w6, #8                 // track_h
    mov  w3, #48; mul w3, w3, w5    // thumb_h
    cmp  w3, w6
    b.le .sb_ok
    mov  w3, w6
.sb_ok:
    sub  w8, w6, w3
    ldr  w9, [x29, #ST_CNT]
    cmp  w9, #1
    b.le .sb_pos0
    ldr  w10, [x29, #ST_SEL]
    mul  w8, w8, w10
    sub  w9, w9, #1
    udiv w8, w8, w9
    add  w1, w1, w8
.sb_pos0:
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_fill_rect
    ldp  x29, x30, [sp], #16
    ret

// Draw a single entry row by absolute entry index w0
ap_draw_single_row:
    stp  x29, x30, [sp, #-48]!
    stp  x21, x22, [sp, #16]
    stp  x23, x24, [sp, #32]
    mov  w21, w0                    // entry idx
    ldr  w1, [x29, #ST_SCROLL]
    sub  w22, w21, w1               // vis row
    cmp  w22, #0
    b.lt .dsr_done
    ldr  w2, [x29, #LY_VIS_ROWS]
    cmp  w22, w2
    b.ge .dsr_done

    ldr  w23, [x29, #ST_SCALE]
    ldr  w3, [x29, #LY_ROW_H]
    mul  w24, w22, w3
    ldr  w4, [x29, #LY_LIST_Y]
    add  w24, w24, w4               // row_y

    // Clear row background
    ldr  w0, [x29, #LY_LEFT_X]; add w0, w0, #2
    mov  w1, w24
    ldr  w2, [x29, #LY_LEFT_W]
    mov  w5, #10; mul w6, w5, w23; sub w2, w2, w6
    sub  w3, w3, #1
    ldr  w4, [x29, #PAL_PANEL]
    ldr  w7, [x29, #ST_SEL]
    cmp  w21, w7
    b.ne .dsr_bg
    ldr  w4, [x29, #PAL_SEL_BG]
.dsr_bg:
    bl   ap_fill_rect

    ldr  w7, [x29, #ST_CNT]
    cmp  w21, w7
    b.ge .dsr_done

    // Left accent bar if selected
    ldr  w7, [x29, #ST_SEL]
    cmp  w21, w7
    b.ne .dsr_txt
    ldr  w0, [x29, #LY_LEFT_X]; add w0, w0, #2
    mov  w1, w24
    mov  w2, #4; mul w2, w2, w23
    ldr  w3, [x29, #LY_ROW_H]; sub w3, w3, #2
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_fill_rect

.dsr_txt:
    // Entry ptr
    LEA_ST x2, ST_ENTRIES
    mov  w3, #ENTRY_SZ
    umaddl x2, w21, w3, x2
    mov  x22, x2                    // save entry ptr

    ldr  w0, [x29, #LY_LEFT_X]; mov w3, #12; mul w4, w3, w23; add w0, w0, w4
    mov  w3, #6; mul w4, w3, w23; add w1, w24, w4
    mov  x2, x22
    ldrb w5, [x22, #56]
    ldr  w4, [x29, #PAL_TEXT]
    cmp  w5, #DT_DIR
    b.ne .dsr_nm
    ldr  w4, [x29, #PAL_ACCENT]
.dsr_nm:
    bl   ap_draw_text

    // Format size or "dir"
    ldrb w5, [x22, #56]
    cmp  w5, #DT_DIR
    b.eq .dsr_isd
    ldr  x0, [x22, #48]             // st_size
    add  x1, x29, #ST_TMP_STR
    bl   ap_fmt_size
    add  x2, x29, #ST_TMP_STR
    b    .dsr_sz
.dsr_isd:
    adr  x2, str_dir_tag
.dsr_sz:
    ldr  w0, [x29, #LY_LEFT_X]; mov w3, #12; mul w4, w3, w23; add w0, w0, w4
    mov  w3, #24; mul w4, w3, w23; add w1, w24, w4
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text

    // Row separator
    ldr  w0, [x29, #LY_LEFT_X]; mov w3, #6; mul w4, w3, w23; add w0, w0, w4
    ldr  w3, [x29, #LY_ROW_H]; add w1, w24, w3; sub w1, w1, #2
    ldr  w2, [x29, #LY_LEFT_W]; mov w3, #16; mul w4, w3, w23; sub w2, w2, w4
    mov  w3, #1
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_fill_rect

.dsr_done:
    ldp  x23, x24, [sp, #32]
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #48
    ret

ap_draw_right_pane:
    stp  x29, x30, [sp, #-48]!
    stp  x21, x22, [sp, #16]
    stp  x23, x24, [sp, #32]
    ldr  w21, [x29, #ST_W]
    ldr  w22, [x29, #ST_SCALE]
    ldr  w23, [x29, #LY_RIGHT_X]
    ldr  w24, [x29, #LY_RIGHT_W]

    mov  w0, w23
    ldr  w1, [x29, #LY_PANE_Y]
    mov  w2, w24
    ldr  w3, [x29, #LY_PANE_H]
    ldr  w4, [x29, #PAL_PANEL]
    bl   ap_fill_rect

    mov  w0, w23
    ldr  w1, [x29, #LY_PANE_Y]
    mov  w2, w24
    ldr  w3, [x29, #LY_PANE_H]
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_stroke_rect

    mov  w3, #12; mul w4, w3, w22; add w0, w23, w4
    ldr  w1, [x29, #LY_PANE_Y]; mov w3, #9; mul w4, w3, w22; add w1, w1, w4
    adr  x2, str_prev_hdr
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text

    // [HEX]/[TXT] toggle button
    mov  w3, #88; mul w4, w3, w22; sub w0, w21, w4
    ldr  w1, [x29, #LY_PANE_Y]; mov w3, #6; mul w4, w3, w22; add w1, w1, w4
    mov  w3, #72; mul w2, w3, w22
    mov  w3, #24; mul w3, w3, w22
    ldr  w4, [x29, #PAL_BTN_BG]
    bl   ap_fill_rect

    mov  w3, #88; mul w4, w3, w22; sub w0, w21, w4
    ldr  w1, [x29, #LY_PANE_Y]; mov w3, #6; mul w4, w3, w22; add w1, w1, w4
    mov  w3, #72; mul w2, w3, w22
    mov  w3, #24; mul w3, w3, w22
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_stroke_rect

    adr  x2, str_btn_hex
    ldr  w5, [x29, #ST_HEX]
    cbz  w5, .drp_blbl
    adr  x2, str_btn_txt
.drp_blbl:
    mov  w3, #76; mul w4, w3, w22; sub w0, w21, w4
    ldr  w1, [x29, #LY_PANE_Y]; mov w3, #10; mul w4, w3, w22; add w1, w1, w4
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_draw_text

    mov  w0, w23
    ldr  w1, [x29, #LY_LIST_Y]; sub w1, w1, #2
    mov  w2, w24
    mov  w3, #1
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_fill_rect

    // Metadata block
    mov  w3, #12; mul w4, w3, w22; add w0, w23, w4
    ldr  w1, [x29, #LY_LIST_Y]; mov w3, #12; mul w4, w3, w22; add w1, w1, w4
    adr  x2, str_m_name
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text

    ldr  w5, [x29, #ST_CNT]
    cbz  w5, .drp_body
    ldr  w6, [x29, #ST_SEL]
    LEA_ST x2, ST_ENTRIES
    mov  w3, #ENTRY_SZ
    umaddl x2, w6, w3, x2
    mov  w3, #60; mul w4, w3, w22; add w0, w23, w4
    ldr  w1, [x29, #LY_LIST_Y]; mov w3, #12; mul w4, w3, w22; add w1, w1, w4
    ldr  w4, [x29, #PAL_TEXT]
    bl   ap_draw_text

    // Size line
    mov  w3, #12; mul w4, w3, w22; add w0, w23, w4
    ldr  w1, [x29, #LY_LIST_Y]; mov w3, #34; mul w4, w3, w22; add w1, w1, w4
    adr  x2, str_m_size
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text

    ldr  x0, [x29, #ST_SEL_SIZE]
    add  x1, x29, #ST_TMP_STR
    bl   ap_fmt_size
    mov  w3, #60; mul w4, w3, w22; add w0, w23, w4
    ldr  w1, [x29, #LY_LIST_Y]; mov w3, #34; mul w4, w3, w22; add w1, w1, w4
    add  x2, x29, #ST_TMP_STR
    ldr  w4, [x29, #PAL_TEXT]
    bl   ap_draw_text

    // Safety line
    mov  w3, #12; mul w4, w3, w22; add w0, w23, w4
    ldr  w1, [x29, #LY_LIST_Y]; mov w3, #56; mul w4, w3, w22; add w1, w1, w4
    adr  x2, str_m_safe
    ldr  w4, [x29, #PAL_GREEN]
    bl   ap_draw_text

    // Divider
    mov  w3, #10; mul w4, w3, w22; add w0, w23, w4
    ldr  w1, [x29, #LY_LIST_Y]; mov w3, #82; mul w4, w3, w22; add w1, w1, w4
    mov  w3, #20; mul w4, w3, w22; sub w2, w24, w4
    mov  w3, #1
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_fill_rect

.drp_body:
    ldr  w5, [x29, #ST_HEX]
    cbnz w5, .drp_hex
    bl   ap_draw_txt_preview
    b    .drp_done
.drp_hex:
    bl   ap_draw_hex_preview
.drp_done:
    ldp  x23, x24, [sp, #32]
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #48
    ret

ap_draw_txt_preview:
    stp  x29, x30, [sp, #-48]!
    stp  x21, x22, [sp, #16]
    stp  x23, x24, [sp, #32]
    ldr  w22, [x29, #ST_SCALE]
    ldr  w21, [x29, #LY_LIST_Y]; mov w3, #96; mul w4, w3, w22; add w21, w21, w4
    ldr  w23, [x29, #ST_PREV_LEN]
    cbnz w23, .dtp_go
    ldr  w0, [x29, #LY_RIGHT_X]; mov w3, #12; mul w4, w3, w22; add w0, w0, w4
    mov  w1, w21
    adr  x2, str_dir_hint
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text
    b    .dtp_done
.dtp_go:
    // Calculate max chars per line inside right pane
    ldr  w5, [x29, #LY_RIGHT_W]
    mov  w3, #24; mul w4, w3, w22; sub w5, w5, w4
    ldr  w6, [x29, #LY_FONT_W]
    udiv w24, w5, w6
    cmp  w24, #48
    b.le .dtp_mc
    mov  w24, #48
.dtp_mc:
    mov  w7, #0                     // src offset
    ldr  w8, [x29, #LY_STAT_Y]; mov w3, #28; mul w4, w3, w22; sub w8, w8, w4
    mov  w3, #22; mul w9, w3, w22   // line step
    LEA_ST x10, ST_PREV_BUF
    add  x11, x29, #ST_TMP_STR
.dtp_line:
    cmp  w7, w23
    b.ge .dtp_done
    cmp  w21, w8
    b.ge .dtp_done
    mov  w12, #0                    // col
.dtp_ch:
    cmp  w7, w23
    b.ge .dtp_emit
    cmp  w12, w24
    b.ge .dtp_emit
    ldrb w13, [x10, x7]
    add  w7, w7, #1
    cmp  w13, #10                   // '\n'
    b.eq .dtp_emit
    cmp  w13, #13
    b.eq .dtp_ch
    cmp  w13, #32
    b.lt .dtp_dot
    cmp  w13, #126
    b.gt .dtp_dot
    b    .dtp_st
.dtp_dot:
    mov  w13, #'.'
.dtp_st:
    strb w13, [x11, x12]
    add  w12, w12, #1
    b    .dtp_ch
.dtp_emit:
    strb wzr, [x11, x12]
    stp  x7, x8, [sp, #-32]!
    stp  x9, x10, [sp, #16]
    ldr  w0, [x29, #LY_RIGHT_X]; mov w3, #12; mul w4, w3, w22; add w0, w0, w4
    mov  w1, w21
    add  x2, x29, #ST_TMP_STR
    ldr  w4, [x29, #PAL_TEXT]
    bl   ap_draw_text
    ldp  x9, x10, [sp, #16]
    ldp  x7, x8, [sp], #32
    add  x11, x29, #ST_TMP_STR
    add  w21, w21, w9
    b    .dtp_line
.dtp_done:
    ldp  x23, x24, [sp, #32]
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #48
    ret

ap_draw_hex_preview:
    stp  x29, x30, [sp, #-48]!
    stp  x21, x22, [sp, #16]
    stp  x23, x24, [sp, #32]
    ldr  w22, [x29, #ST_SCALE]
    ldr  w21, [x29, #LY_LIST_Y]; mov w3, #92; mul w4, w3, w22; add w21, w21, w4
    // Header box
    ldr  w0, [x29, #LY_RIGHT_X]; mov w3, #10; mul w4, w3, w22; add w0, w0, w4
    mov  w1, w21
    ldr  w2, [x29, #LY_RIGHT_W]; mov w3, #20; mul w4, w3, w22; sub w2, w2, w4
    mov  w3, #24; mul w3, w3, w22
    ldr  w4, [x29, #PAL_SEL_BG]
    bl   ap_fill_rect
    ldr  w0, [x29, #LY_RIGHT_X]; mov w3, #14; mul w4, w3, w22; add w0, w0, w4
    mov  w3, #4; mul w4, w3, w22; add w1, w21, w4
    adr  x2, str_h0
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_draw_text

    mov  w3, #32; mul w4, w3, w22; add w21, w21, w4
    ldr  w23, [x29, #ST_PREV_LEN]
    ldr  w24, [x29, #LY_STAT_Y]; mov w3, #28; mul w4, w3, w22; sub w24, w24, w4
    mov  w7, #0                     // byte offset
.dhp_row:
    cmp  w7, w23
    b.ge .dhp_done
    cmp  w21, w24
    b.ge .dhp_done
    add  x11, x29, #ST_TMP_STR
    // Format 4 hex digits offset
    mov  w0, w7
    mov  x1, x11
    bl   ap_fmt_hex16
    mov  w12, #':'
    strb w12, [x11, #4]
    mov  w12, #5
    mov  w13, #0                    // 6 bytes per row (clean on 480px & up!)
    LEA_ST x10, ST_PREV_BUF
    adr  x14, str_hex_digits
.dhp_b:
    cmp  w13, #6
    b.ge .dhp_emit
    add  w15, w7, w13
    cmp  w15, w23
    b.ge .dhp_emit
    mov  w0, #32
    strb w0, [x11, x12]; add w12, w12, #1
    ldrb w0, [x10, x15]
    lsr  w1, w0, #4
    ldrb w1, [x14, x1]
    strb w1, [x11, x12]; add w12, w12, #1
    and  w1, w0, #15
    ldrb w1, [x14, x1]
    strb w1, [x11, x12]; add w12, w12, #1
    add  w13, w13, #1
    b    .dhp_b
.dhp_emit:
    strb wzr, [x11, x12]
    str  w7, [sp, #-16]!
    ldr  w0, [x29, #LY_RIGHT_X]; mov w3, #12; mul w4, w3, w22; add w0, w0, w4
    mov  w1, w21
    add  x2, x29, #ST_TMP_STR
    ldr  w4, [x29, #PAL_TEXT]
    bl   ap_draw_text
    ldr  w7, [sp], #16
    add  w7, w7, #6
    mov  w3, #22; mul w4, w3, w22; add w21, w21, w4
    b    .dhp_row
.dhp_done:
    ldp  x23, x24, [sp, #32]
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #48
    ret

ap_draw_status_bar:
    stp  x29, x30, [sp, #-32]!
    stp  x21, x22, [sp, #16]
    ldr  w21, [x29, #ST_W]
    ldr  w22, [x29, #ST_SCALE]
    mov  w0, #0
    ldr  w1, [x29, #LY_STAT_Y]
    mov  w2, w21
    ldr  w3, [x29, #LY_STAT_H]
    ldr  w4, [x29, #PAL_TOPBAR]
    bl   ap_fill_rect
    mov  w0, #0
    ldr  w1, [x29, #LY_STAT_Y]
    mov  w2, w21
    mov  w3, #1
    ldr  w4, [x29, #PAL_BORDER]
    bl   ap_fill_rect

    adr  x2, str_st_dk
    ldr  w0, [x29, #ST_THEME]
    cbnz w0, .dsb_1
    adr  x2, str_st_lt
.dsb_1:
    mov  w3, #12; mul w0, w3, w22
    ldr  w1, [x29, #LY_STAT_Y]; mov w3, #10; mul w4, w3, w22; add w1, w1, w4
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text

    adr  x2, str_st_tx
    ldr  w0, [x29, #ST_HEX]
    cbz  w0, .dsb_2
    adr  x2, str_st_hx
.dsb_2:
    mov  w3, #120; mul w0, w3, w22
    ldr  w1, [x29, #LY_STAT_Y]; mov w3, #10; mul w4, w3, w22; add w1, w1, w4
    ldr  w4, [x29, #PAL_ACCENT]
    bl   ap_draw_text

    // Resolution label: "<W>x<H> S<scale>"
    add  x0, x29, #ST_TMP_STR
    mov  w1, w21
    strb wzr, [x0]
    bl   ap_append_u32
    add  x0, x29, #ST_TMP_STR
    adr  x1, str_x
    bl   ap_cstr_cat
    add  x0, x29, #ST_TMP_STR
    ldr  w1, [x29, #ST_H]
    bl   ap_append_u32
    add  x0, x29, #ST_TMP_STR
    adr  x1, str_live_sfx
    bl   ap_cstr_cat

    mov  w3, #216; mul w0, w3, w22
    ldr  w1, [x29, #LY_STAT_Y]; mov w3, #10; mul w4, w3, w22; add w1, w1, w4
    add  x2, x29, #ST_TMP_STR
    ldr  w4, [x29, #PAL_MUTED]
    bl   ap_draw_text

    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// ==================================================================
// Low-level Drawing Primitives (respect stride_bytes in w20!)
// ==================================================================
ap_fill_rect:
    add  w5, w0, w2
    add  w6, w1, w3
    cmp  w0, #0; b.ge .fr_x0; mov w0, #0
.fr_x0:
    cmp  w1, #0; b.ge .fr_y0; mov w1, #0
.fr_y0:
    ldr  w7, [x29, #ST_W]; cmp w5, w7; b.le .fr_x1; mov w5, w7
.fr_x1:
    ldr  w7, [x29, #ST_H]; cmp w6, w7; b.le .fr_y1; mov w6, w7
.fr_y1:
    cmp  w0, w5; b.ge .fr_d
    cmp  w1, w6; b.ge .fr_d
    mov  w9, w1
.fr_yl:
    cmp  w9, w6; b.ge .fr_d
    umull x10, w9, w20              // y * stride_bytes
    add  x10, x19, x10
    mov  w11, w0
.fr_xl:
    cmp  w11, w5; b.ge .fr_yn
    str  w4, [x10, x11, lsl #2]
    add  w11, w11, #1
    b    .fr_xl
.fr_yn:
    add  w9, w9, #1
    b    .fr_yl
.fr_d:
    ret

ap_stroke_rect:
    stp  x29, x30, [sp, #-48]!
    stp  x0, x1, [sp, #16]
    stp  x2, x3, [sp, #32]
    mov  w15, w4
    mov  w3, #1; bl ap_fill_rect
    ldp  x0, x1, [sp, #16]; ldp x2, x3, [sp, #32]
    add  w1, w1, w3; sub w1, w1, #1; mov w3, #1; mov w4, w15; bl ap_fill_rect
    ldp  x0, x1, [sp, #16]; ldp x2, x3, [sp, #32]
    mov  w2, #1; mov w4, w15; bl ap_fill_rect
    ldp  x0, x1, [sp, #16]; ldp x2, x3, [sp, #32]
    add  w0, w0, w2; sub w0, w0, #1; mov w2, #1; mov w4, w15; bl ap_fill_rect
    ldp  x29, x30, [sp], #48
    ret

// DPI-scaled 8x16 bitmap text: w0=x, w1=y, x2=cstr, w4=fg
ap_draw_text:
    adr  x13, axfm_font_8x16
    mov  w14, w0                    // cur_x
    mov  w15, w1                    // base_y
    mov  x16, x2                    // str
    ldr  w17, [x29, #ST_SCALE]      // scale 1..3
    ldr  w0,  [x29, #ST_W]
    ldr  w1,  [x29, #ST_H]
.dt_ch:
    ldrb w5, [x16], #1
    cbz  w5, .dt_done
    cmp  w5, #32; b.lt .dt_adv
    cmp  w5, #126; b.gt .dt_adv
    sub  w5, w5, #32
    lsl  w5, w5, #4
    add  x6, x13, x5                // glyph ptr
    mov  w7, #0                     // row 0..15
.dt_ry:
    cmp  w7, #16; b.ge .dt_adv
    ldrb w9, [x6, x7]
    cbz  w9, .dt_ryn
    mov  w11, #0                    // col 0..7
.dt_rx:
    cmp  w11, #8; b.ge .dt_ryn
    mov  w12, #7; sub w12, w12, w11
    lsr  w12, w9, w12
    tbz  w12, #0, .dt_rxn
    // Draw scale x scale block respecting stride_bytes
    mul  w2, w7, w17; add w2, w15, w2   // py0
    mul  w3, w11, w17; add w3, w14, w3  // px0
    mov  w8, #0
.dt_sy:
    cmp  w8, w17; b.ge .dt_rxn
    add  w10, w2, w8
    cmp  w10, w1; b.hs .dt_syn
    umull x12, w10, w20
    add  x12, x19, x12
    mov  w10, #0
.dt_sx:
    cmp  w10, w17; b.ge .dt_syn
    add  w5, w3, w10
    cmp  w5, w0; b.hs .dt_sxn
    str  w4, [x12, x5, lsl #2]
.dt_sxn:
    add  w10, w10, #1; b .dt_sx
.dt_syn:
    add  w8, w8, #1; b .dt_sy
.dt_rxn:
    add  w11, w11, #1; b .dt_rx
.dt_ryn:
    add  w7, w7, #1; b .dt_ry
.dt_adv:
    lsl  w5, w17, #3                // 8 * scale
    add  w14, w14, w5
    b    .dt_ch
.dt_done:
    ret

// ==================================================================
// Live Linux AArch64 Filesystem I/O (zero libc)
//   SYS_OPENAT=56, SYS_CLOSE=57, SYS_GETDENTS64=61,
//   SYS_READ=63, SYS_NEWFSTATAT=79
// ==================================================================
ap_scan_dir:
    stp  x29, x30, [sp, #-48]!
    stp  x21, x22, [sp, #16]
    stp  x23, x24, [sp, #32]

    // openat(AT_FDCWD, cwd, O_RDONLY | O_DIRECTORY /* 0x4000 */, 0)
    // Do NOT clear existing entries or call getdents64/close if openat fails!
    mov  x0, #AT_FDCWD
    add  x1, x29, #ST_CWD
    mov  x2, #O_DIRECTORY
    mov  x3, #0
    mov  x8, #SYS_OPENAT
    svc  #0
    cmp  x0, #0
    b.lt .sd_open_err
    mov  x21, x0                    // dirfd

    // Open succeeded — reset listing before scanning
    str  wzr, [x29, #ST_CNT]
    str  wzr, [x29, #ST_SEL]
    str  wzr, [x29, #ST_SEL_PREV]
    str  wzr, [x29, #ST_SCROLL]

.sd_read_loop:
    mov  x0, x21
    add  x1, x29, #ST_DENTS
    mov  x2, #4096
    mov  x8, #SYS_GETDENTS64
    svc  #0
    cmp  x0, #0
    b.le .sd_close                  // nread <= 0 (EOF or error)
    cmp  x0, #4096
    b.le .sd_nr_ok
    mov  x0, #4096
.sd_nr_ok:
    mov  x22, x0                    // bytes read (clamped 1..4096)
    mov  x23, #0                    // pos
.sd_ent:
    cmp  x23, x22
    b.ge .sd_read_loop
    // Guard remaining header bytes >= 19
    sub  x9, x22, x23
    cmp  x9, #19
    b.lt .sd_close
    ldr  w5, [x29, #ST_CNT]
    cmp  w5, #MAX_ENTRIES
    b.ge .sd_close
    add  x24, x29, #ST_DENTS
    add  x24, x24, x23              // dirent64*
    ldrh w6, [x24, #16]             // d_reclen
    // Guard d_reclen == 0, < 19, or past nread
    cmp  w6, #19
    b.lt .sd_close
    cmp  x6, x9
    b.gt .sd_close
    ldrb w7, [x24, #18]             // d_type
    add  x8, x24, #19               // d_name
    sub  w14, w6, #19               // max name bytes inside dirent record
    cmp  w14, #46
    b.le .sd_nm_cap
    mov  w14, #46
.sd_nm_cap:

    // Skip "." and ".."
    ldrb w9, [x8]
    cmp  w9, #'.'
    b.ne .sd_store
    ldrb w9, [x8, #1]
    cbz  w9, .sd_next
    cmp  w9, #'.'
    b.ne .sd_store
    ldrb w9, [x8, #2]
    cbz  w9, .sd_next

.sd_store:
    // Destination entry slot (bounds guaranteed: 0 <= w5 < MAX_ENTRIES)
    LEA_ST x0, ST_ENTRIES
    mov  w1, #ENTRY_SZ
    umaddl x0, w5, w1, x0
    // Copy up to min(46, d_reclen - 19) bytes and NUL-terminate
    mov  w10, #0
.sd_cp:
    cmp  w10, w14
    b.ge .sd_cpd
    ldrb w11, [x8, x10]
    cbz  w11, .sd_cpd
    strb w11, [x0, x10]
    add  w10, w10, #1
    b    .sd_cp
.sd_cpd:
    strb wzr, [x0, x10]
    strb w7, [x0, #56]              // d_type
    str  xzr, [x0, #48]             // size = 0

    // Query real file size via SYS_NEWFSTATAT=79 (relative to dirfd, using NUL-terminated copy x0!)
    stp  x0, x6, [sp, #-16]!
    mov  x1, x0                     // entry name (guaranteed NUL-terminated!)
    mov  x0, x21                    // dirfd
    LEA_ST x2, ST_STAT_BUF
    mov  x3, #0
    mov  x8, #SYS_NEWFSTATAT
    svc  #0
    mov  x9, x0
    ldp  x0, x6, [sp], #16
    cmp  x9, #0
    b.ne .sd_inc
    LEA_ST x13, ST_STAT_BUF
    ldr  x10, [x13, #48]            // st_size (AArch64 offset 48)
    str  x10, [x0, #48]
    ldr  w11, [x13, #16]            // st_mode (AArch64 offset 16)
    // Infer DT_DIR if d_type was DT_UNKNOWN (0)
    and  w11, w11, #0xf000
    cmp  w11, #0x4000
    b.ne .sd_inc
    mov  w12, #DT_DIR
    strb w12, [x0, #56]
.sd_inc:
    ldr  w5, [x29, #ST_CNT]
    cmp  w5, #MAX_ENTRIES
    b.ge .sd_close
    add  w5, w5, #1
    str  w5, [x29, #ST_CNT]
.sd_next:
    add  x23, x23, x6
    b    .sd_ent

.sd_close:
    mov  x0, x21
    mov  x8, #SYS_CLOSE
    svc  #0
    mov  w0, #0                     // success
    b    .sd_done
.sd_open_err:
    mov  w0, #-1                    // caller keeps/restores previous cwd
.sd_done:
    ldp  x23, x24, [sp, #32]
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #48
    ret

ap_load_selected_preview:
    stp  x29, x30, [sp, #-32]!
    stp  x21, x22, [sp, #16]
    str  wzr, [x29, #ST_PREV_LEN]
    str  xzr, [x29, #ST_SEL_SIZE]
    str  wzr, [x29, #ST_SEL_IS_DIR]

    ldr  w0, [x29, #ST_CNT]
    cmp  w0, #0
    b.le .lp_done
    ldr  w1, [x29, #ST_SEL]
    cmp  w1, #0
    b.lt .lp_done
    cmp  w1, #MAX_ENTRIES
    b.ge .lp_done
    cmp  w1, w0
    b.ge .lp_done

    LEA_ST x21, ST_ENTRIES
    mov  w2, #ENTRY_SZ
    umaddl x21, w1, w2, x21
    ldr  x3, [x21, #48]
    str  x3, [x29, #ST_SEL_SIZE]
    ldrb w4, [x21, #56]
    cmp  w4, #DT_DIR
    b.ne .lp_file
    mov  w5, #1
    str  w5, [x29, #ST_SEL_IS_DIR]
    b    .lp_done

.lp_file:
    // Safe bounded path join: cwd + "/" + name -> ST_SAN_BUF (max 500 bytes)
    add  x0, x29, #ST_CWD
    mov  x1, x21
    LEA_ST x2, ST_SAN_BUF
    bl   ap_safe_path_join
    cmp  w0, #0
    b.lt .lp_done
    // Enforce sanitize_path (AX053)
    LEA_ST x0, ST_SAN_BUF
    add  x1, x29, #ST_SEL_PATH
    bl   ap_sanitize_path
    cmp  w0, #0
    b.lt .lp_done

    // openat(AT_FDCWD, sel_path, O_RDONLY, 0)
    mov  x0, #AT_FDCWD
    add  x1, x29, #ST_SEL_PATH
    mov  x2, #O_RDONLY
    mov  x3, #0
    mov  x8, #SYS_OPENAT
    svc  #0
    cmp  x0, #0
    b.lt .lp_done
    mov  x22, x0

    // read up to 4096 bytes into ST_PREV_BUF
    mov  x0, x22
    LEA_ST x1, ST_PREV_BUF
    mov  x2, #4096
    mov  x8, #SYS_READ
    svc  #0
    cmp  x0, #0
    b.le .lp_cls
    cmp  x0, #4096
    b.le .lp_sv
    mov  x0, #4096
.lp_sv:
    str  w0, [x29, #ST_PREV_LEN]
.lp_cls:
    mov  x0, x22
    mov  x8, #SYS_CLOSE
    svc  #0
.lp_done:
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// Safe path join: x0=cwd, x1=name, x2=dst (max 500 bytes + NUL) -> w0 (0=ok, -1=overflow)
ap_safe_path_join:
    mov  w3, #0                     // dst idx
    mov  w4, #0                     // last char written
.pj_c:
    ldrb w5, [x0], #1
    cbz  w5, .pj_sl
    cmp  w3, #500
    b.ge .pj_ovf
    strb w5, [x2, x3]
    mov  w4, w5
    add  w3, w3, #1
    b    .pj_c
.pj_sl:
    cmp  w3, #0
    b.eq .pj_nm
    cmp  w4, #'/'
    b.eq .pj_nm
    cmp  w3, #500
    b.ge .pj_ovf
    mov  w5, #'/'
    strb w5, [x2, x3]
    add  w3, w3, #1
.pj_nm:
    ldrb w5, [x1], #1
    cbz  w5, .pj_end
    cmp  w3, #500
    b.ge .pj_ovf
    strb w5, [x2, x3]
    add  w3, w3, #1
    b    .pj_nm
.pj_end:
    strb wzr, [x2, x3]
    mov  w0, #0
    ret
.pj_ovf:
    strb wzr, [x2]
    mov  w0, #-1
    ret

// Enter directory at entry index w0 safely (fixes x2 clobber NULL deref!)
// Saves previous cwd -> rolls back cleanly on overflow, traversal, or openat failure.
ap_enter_dir:
    stp  x29, x30, [sp, #-32]!
    stp  x21, x22, [sp, #16]

    // 1. Bounds-check entry index
    cmp  w0, #0
    b.lt .ed_fail
    cmp  w0, #MAX_ENTRIES
    b.ge .ed_fail
    ldr  w1, [x29, #ST_CNT]
    cmp  w0, w1
    b.ge .ed_fail

    // Save entry pointer in callee-saved x21 (never x2!)
    LEA_ST x21, ST_ENTRIES
    mov  w2, #ENTRY_SZ
    umaddl x21, w0, w2, x21
    ldrb w3, [x21, #56]
    cmp  w3, #DT_DIR
    b.ne .ed_fail

    // 2. Save previous cwd into ST_PREV_CWD
    LEA_ST x0, ST_PREV_CWD
    add  x1, x29, #ST_CWD
    bl   ap_cstr_copy

    // 3. Safe bounded path join: ST_CWD + "/" + entry.name -> ST_SAN_BUF
    add  x0, x29, #ST_CWD
    mov  x1, x21
    LEA_ST x2, ST_SAN_BUF
    bl   ap_safe_path_join
    cmp  w0, #0
    b.lt .ed_rollback

    // 4. Sanitize joined path (AX053) -> ST_CWD
    LEA_ST x0, ST_SAN_BUF
    add  x1, x29, #ST_CWD
    bl   ap_sanitize_path
    cmp  w0, #0
    b.lt .ed_rollback

    // 5. Open & scan target directory; rollback cwd if openat(O_DIRECTORY=0x4000) fails!
    bl   ap_scan_dir
    cmp  w0, #0
    b.lt .ed_rollback
    bl   ap_load_selected_preview
    mov  w0, #0
    b    .ed_done

.ed_rollback:
    add  x0, x29, #ST_CWD
    LEA_ST x1, ST_PREV_CWD
    bl   ap_cstr_copy
.ed_fail:
    mov  w0, #-1
.ed_done:
    ldp  x21, x22, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// Navigate to parent directory cleanly (stays at "/" and preserves cwd on error)
ap_go_parent_dir:
    stp  x29, x30, [sp, #-16]!
    LEA_ST x0, ST_PREV_CWD
    add  x1, x29, #ST_CWD
    bl   ap_cstr_copy

    add  x0, x29, #ST_CWD
    mov  w1, #0
    mov  w2, #-1                    // last slash idx
.gp_l:
    cmp  w1, #500
    b.ge .gp_e
    ldrb w3, [x0, x1]
    cbz  w3, .gp_e
    cmp  w3, #'/'
    b.ne .gp_n
    mov  w2, w1
.gp_n:
    add  w1, w1, #1
    b    .gp_l
.gp_e:
    cmp  w2, #0
    b.lt .gp_root
    cbz  w2, .gp_sl
    strb wzr, [x0, w2, sxtw]
    ldp  x29, x30, [sp], #16
    ret
.gp_sl:
    mov  w3, #'/'
    strb w3, [x0]
    strb wzr, [x0, #1]
    ldp  x29, x30, [sp], #16
    ret
.gp_root:
    mov  w3, #'/'
    strb w3, [x0]
    strb wzr, [x0, #1]
    ldp  x29, x30, [sp], #16
    ret

// ==================================================================
// sanitize_path (AX053): x0=src, x1=dst -> w0 (0=ok, -1=blocked "..")
// Rejects ".." traversal segments and collapses duplicate slashes.
// ==================================================================
ap_sanitize_path:
    mov  w2, #0                     // src idx
    mov  w3, #0                     // dst idx
    mov  w4, #0                     // prev was slash
    ldrb w5, [x0]
    cbz  w5, .sp_dot
.sp_l:
    ldrb w5, [x0, x2]
    cbz  w5, .sp_end
    cmp  w3, #500
    b.ge .sp_end
    // Detect ".." segment at start or right after '/'
    cmp  w5, #'.'
    b.ne .sp_chk_sl
    cmp  w2, #0
    b.eq .sp_chk_dd
    sub  w6, w2, #1
    ldrb w7, [x0, x6]
    cmp  w7, #'/'
    b.ne .sp_emit
.sp_chk_dd:
    add  w6, w2, #1
    ldrb w7, [x0, x6]
    cmp  w7, #'.'
    b.ne .sp_emit
    add  w6, w2, #2
    ldrb w7, [x0, x6]
    cbz  w7, .sp_reject
    cmp  w7, #'/'
    b.eq .sp_reject
    b    .sp_emit
.sp_chk_sl:
    cmp  w5, #'/'
    b.ne .sp_emit
    cbnz w4, .sp_skip
    mov  w4, #1
    strb w5, [x1, x3]
    add  w3, w3, #1
.sp_skip:
    add  w2, w2, #1
    b    .sp_l
.sp_emit:
    mov  w4, #0
    strb w5, [x1, x3]
    add  w3, w3, #1
    add  w2, w2, #1
    b    .sp_l
.sp_end:
    // Strip trailing '/' if len > 1
    cmp  w3, #1
    b.le .sp_term
    sub  w6, w3, #1
    ldrb w7, [x1, x6]
    cmp  w7, #'/'
    b.ne .sp_term
    mov  w3, w6
.sp_term:
    strb wzr, [x1, x3]
    mov  w0, #0
    ret
.sp_dot:
    mov  w5, #'.'
    strb w5, [x1]
    strb wzr, [x1, #1]
    mov  w0, #0
    ret
.sp_reject:
    mov  w0, #-1
    ret

// ==================================================================
// Small String / Number / Pipe Helpers
// ==================================================================
ap_write_fb:
    ldr  x9,  [x29, #ST_FB_PTR]
    ldr  x10, [x29, #ST_FB_BYTES]
.wf_l:
    cmp  x10, #0; b.le .wf_ok
    mov  x0, #1; mov x1, x9; mov x2, x10; mov x8, #SYS_WRITE; svc #0
    cmp  x0, #0; b.le .wf_err
    add  x9, x9, x0; sub x10, x10, x0
    b    .wf_l
.wf_ok:
    mov  x0, #0; ret
.wf_err:
    mov  x0, #-1; ret

ap_parse_int:
    mov  w0, #0
.pi_ws:
    ldrb w1, [x24]
    cmp  w1, #32; b.eq .pi_wsa
    cmp  w1, #9;  b.eq .pi_wsa
    b    .pi_dg
.pi_wsa:
    add  x24, x24, #1; b .pi_ws
.pi_dg:
    ldrb w1, [x24]
    sub  w2, w1, #48
    cmp  w2, #9; b.hi .pi_d
    mov  w3, #10; mul w0, w0, w3; add w0, w0, w2
    add  x24, x24, #1; b .pi_dg
.pi_d:
    ret

ap_atoi:
    mov  w1, #0
.at_l:
    ldrb w2, [x0], #1
    sub  w3, w2, #48
    cmp  w3, #9; b.hi .at_d
    mov  w4, #10; mul w1, w1, w4; add w1, w1, w3
    b    .at_l
.at_d:
    mov  w0, w1; ret

ap_cstr_eq:
    ldrb w2, [x0], #1
    ldrb w3, [x1], #1
    cmp  w2, w3; b.ne .ceq_no
    cbnz w2, ap_cstr_eq
    mov  w0, #1; ret
.ceq_no:
    mov  w0, #0; ret

ap_cstr_copy:
    ldrb w2, [x1], #1
    strb w2, [x0], #1
    cbnz w2, ap_cstr_copy
    ret

ap_cstr_cat:
.cc_e:
    ldrb w2, [x0]
    cbz  w2, .cc_c
    add  x0, x0, #1; b .cc_e
.cc_c:
    ldrb w2, [x1], #1
    strb w2, [x0], #1
    cbnz w2, .cc_c
    ret

ap_append_u32:
    mov  x2, x0
.au_e:
    ldrb w3, [x2]; cbz w3, .au_go; add x2, x2, #1; b .au_e
.au_go:
    sub  sp, sp, #32
    mov  x3, sp
    mov  w4, #0
    mov  w5, #10
    cbnz w1, .au_d
    mov  w6, #'0'; strb w6, [x2], #1; strb wzr, [x2]; add sp, sp, #32; ret
.au_d:
    cbz  w1, .au_r
    udiv w6, w1, w5
    msub w7, w6, w5, w1
    add  w7, w7, #48
    strb w7, [x3, x4]; add w4, w4, #1
    mov  w1, w6; b .au_d
.au_r:
    cbz  w4, .au_end
    sub  w4, w4, #1
    ldrb w7, [x3, x4]
    strb w7, [x2], #1; b .au_r
.au_end:
    strb wzr, [x2]
    add  sp, sp, #32
    ret

ap_fmt_size:
    // x0 = bytes, x1 = dst cstr
    stp  x29, x30, [sp, #-16]!
    strb wzr, [x1]
    mov  x2, #1048576
    cmp  x0, x2; b.ge .fs_mb
    mov  x2, #1024
    cmp  x0, x2; b.ge .fs_kb
    mov  w2, w0; mov x0, x1; mov w1, w2; bl ap_append_u32
    ldp  x29, x30, [sp], #16
    mov  x0, x1; ret
.fs_kb:
    lsr  w2, w0, #10;
    mov  x3, x1; mov x0, x1; mov w1, w2
    str  x3, [sp, #-16]!
    bl   ap_append_u32
    ldr  x0, [sp], #16
    adr  x1, str_kb; bl ap_cstr_cat
    ldp  x29, x30, [sp], #16; ret
.fs_mb:
    lsr  w2, w0, #20
    mov  x3, x1; mov x0, x1; mov w1, w2
    str  x3, [sp, #-16]!
    bl   ap_append_u32
    ldr  x0, [sp], #16
    adr  x1, str_mb; bl ap_cstr_cat
    ldp  x29, x30, [sp], #16; ret

ap_fmt_hex16:
    adr  x2, str_hex_digits
    lsr  w3, w0, #12; and w3, w3, #15; ldrb w3, [x2, x3]; strb w3, [x1, #0]
    lsr  w3, w0, #8;  and w3, w3, #15; ldrb w3, [x2, x3]; strb w3, [x1, #1]
    lsr  w3, w0, #4;  and w3, w3, #15; ldrb w3, [x2, x3]; strb w3, [x1, #2]
    and  w3, w0, #15;                  ldrb w3, [x2, x3]; strb w3, [x1, #3]
    ret

// ==================================================================
// Read-Only Strings & 8x16 Bitmap Font (ASCII 32-126, pure .text PIC)
// ==================================================================
.align 2
str_opt_fb:     .asciz "--fb"
str_opt_root:   .asciz "--root"
str_dot:        .asciz "."
str_slash:      .asciz "/"
str_title:      .asciz "AXFM v8.0 LIVE"
str_back:       .asciz "BACK"
str_refr:       .asciz "REFR"
str_thm:        .asciz "THEME"
str_exit:       .asciz "EXIT"
str_files_pfx:  .asciz "FILES ("
str_rparen:     .asciz ")"
str_prev_hdr:   .asciz "PREVIEW"
str_btn_hex:    .asciz "HEX"
str_btn_txt:    .asciz "TXT"
str_m_name:     .asciz "Name:"
str_m_size:     .asciz "Size:"
str_m_safe:     .asciz "AX053: SANITIZED"
str_dir_tag:    .asciz "dir"
str_dir_hint:   .asciz "[tap again to open]"
str_h0:         .asciz "HEX DUMP (6B/ROW)"
str_hex_digits: .asciz "0123456789abcdef"
str_st_dk:      .asciz "DARK"
str_st_lt:      .asciz "LIGHT"
str_st_tx:      .asciz "VIEW:TXT"
str_st_hx:      .asciz "VIEW:HEX"
str_x:          .asciz "x"
str_kb:         .asciz " KB"
str_mb:         .asciz " MB"
str_live_sfx:   .asciz " LIVE ZERO-LIBC"

.align 4
axfm_font_8x16:
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  // 32 ( )
    .byte 0x00,0x00,0x00,0x00,0x10,0x10,0x10,0x10,0x10,0x10,0x00,0x10,0x10,0x00,0x00,0x00  // 33 (!)
    .byte 0x00,0x00,0x00,0x00,0x6c,0x6c,0x6c,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  // 34 (")
    .byte 0x00,0x00,0x00,0x00,0x00,0x16,0x34,0x7e,0x2c,0x2c,0xfe,0x48,0x58,0x00,0x00,0x00  // 35 (#)
    .byte 0x00,0x00,0x00,0x00,0x10,0x3c,0x74,0x70,0x38,0x1c,0x14,0x5c,0x3c,0x10,0x10,0x00  // 36 ($)
    .byte 0x00,0x00,0x00,0x00,0x60,0xd0,0xd0,0x66,0x18,0x4c,0x1a,0x1a,0x0e,0x00,0x00,0x00  // 37 (%)
    .byte 0x00,0x00,0x00,0x00,0x38,0x60,0x60,0x70,0x7a,0xda,0xce,0x6c,0x7e,0x00,0x00,0x00  // 38 (&)
    .byte 0x00,0x00,0x00,0x00,0x10,0x10,0x10,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  // 39 (')
    .byte 0x00,0x00,0x00,0x08,0x18,0x10,0x30,0x30,0x30,0x30,0x30,0x10,0x18,0x08,0x00,0x00  // 40 (()
    .byte 0x00,0x00,0x00,0x30,0x30,0x10,0x18,0x18,0x18,0x18,0x18,0x10,0x30,0x30,0x00,0x00  // 41 ())
    .byte 0x00,0x00,0x00,0x00,0x10,0x54,0x3c,0x3c,0x54,0x10,0x00,0x00,0x00,0x00,0x00,0x00  // 42 (*)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x10,0x10,0x10,0xfe,0x10,0x10,0x10,0x00,0x00,0x00  // 43 (+)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x30,0x30,0x00  // 44 (,)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x3c,0x00,0x00,0x00,0x00,0x00,0x00  // 45 (-)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00,0x00,0x00  // 46 (.)
    .byte 0x00,0x00,0x00,0x00,0x04,0x0c,0x08,0x08,0x18,0x10,0x30,0x20,0x60,0x40,0x00,0x00  // 47 (/)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x64,0x66,0x76,0x66,0x64,0x6c,0x38,0x00,0x00,0x00  // 48 (0)
    .byte 0x00,0x00,0x00,0x00,0x78,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x7e,0x00,0x00,0x00  // 49 (1)
    .byte 0x00,0x00,0x00,0x00,0x38,0x4c,0x0c,0x0c,0x1c,0x18,0x30,0x60,0x7c,0x00,0x00,0x00  // 50 (2)
    .byte 0x00,0x00,0x00,0x00,0x38,0x4c,0x0c,0x0c,0x38,0x0c,0x04,0x4c,0x78,0x00,0x00,0x00  // 51 (3)
    .byte 0x00,0x00,0x00,0x00,0x0c,0x1c,0x3c,0x2c,0x6c,0x4c,0x7e,0x0c,0x0c,0x00,0x00,0x00  // 52 (4)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x60,0x60,0x78,0x0c,0x04,0x04,0x4c,0x38,0x00,0x00,0x00  // 53 (5)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x64,0x60,0x7c,0x6c,0x66,0x66,0x6c,0x38,0x00,0x00,0x00  // 54 (6)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x0c,0x0c,0x1c,0x18,0x18,0x30,0x30,0x30,0x00,0x00,0x00  // 55 (7)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x64,0x6c,0x38,0x6c,0x44,0x6c,0x3c,0x00,0x00,0x00  // 56 (8)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x4c,0x4c,0x6e,0x3c,0x04,0x4c,0x38,0x00,0x00,0x00  // 57 (9)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x00,0x00,0x00  // 58 (:)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00,0x00,0x18,0x18,0x30,0x30,0x00  // 59 (;)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x06,0x1c,0x70,0x70,0x1c,0x06,0x00,0x00,0x00,0x00  // 60 (<)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xfe,0x00,0xfe,0x00,0x00,0x00,0x00,0x00  // 61 (=)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xc0,0x78,0x1e,0x0e,0x78,0xc0,0x00,0x00,0x00,0x00  // 62 (>)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x4c,0x0c,0x18,0x10,0x10,0x00,0x10,0x10,0x00,0x00,0x00  // 63 (?)
    .byte 0x00,0x00,0x00,0x00,0x00,0x3c,0x66,0xde,0xb6,0xb2,0xb2,0xf6,0xde,0x60,0x3c,0x00  // 64 (@)
    .byte 0x00,0x00,0x00,0x00,0x38,0x38,0x38,0x2c,0x6c,0x7c,0x44,0x46,0xc6,0x00,0x00,0x00  // 65 (A)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x4c,0x46,0x4c,0x7c,0x46,0x46,0x46,0x7c,0x00,0x00,0x00  // 66 (B)
    .byte 0x00,0x00,0x00,0x00,0x1c,0x30,0x60,0x60,0x60,0x60,0x60,0x30,0x1c,0x00,0x00,0x00  // 67 (C)
    .byte 0x00,0x00,0x00,0x00,0x78,0x6c,0x66,0x66,0x66,0x66,0x66,0x6c,0x78,0x00,0x00,0x00  // 68 (D)
    .byte 0x00,0x00,0x00,0x00,0x7e,0x60,0x60,0x60,0x7c,0x60,0x60,0x60,0x7e,0x00,0x00,0x00  // 69 (E)
    .byte 0x00,0x00,0x00,0x00,0x7e,0x60,0x60,0x60,0x7c,0x60,0x60,0x60,0x60,0x00,0x00,0x00  // 70 (F)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x60,0x60,0x60,0x60,0x6e,0x66,0x66,0x3c,0x00,0x00,0x00  // 71 (G)
    .byte 0x00,0x00,0x00,0x00,0x64,0x64,0x64,0x64,0x7c,0x64,0x64,0x64,0x64,0x00,0x00,0x00  // 72 (H)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x7c,0x00,0x00,0x00  // 73 (I)
    .byte 0x00,0x00,0x00,0x00,0x3c,0x0c,0x0c,0x0c,0x0c,0x0c,0x0c,0x0c,0x78,0x00,0x00,0x00  // 74 (J)
    .byte 0x00,0x00,0x00,0x00,0x46,0x4c,0x78,0x78,0x78,0x78,0x4c,0x4c,0x46,0x00,0x00,0x00  // 75 (K)
    .byte 0x00,0x00,0x00,0x00,0x60,0x60,0x60,0x60,0x60,0x60,0x60,0x60,0x7e,0x00,0x00,0x00  // 76 (L)
    .byte 0x00,0x00,0x00,0x00,0xee,0xee,0xee,0xfe,0xde,0xd6,0xc6,0xc6,0xc6,0x00,0x00,0x00  // 77 (M)
    .byte 0x00,0x00,0x00,0x00,0x66,0x66,0x76,0x76,0x56,0x5e,0x4e,0x4e,0x4e,0x00,0x00,0x00  // 78 (N)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x66,0x46,0xc6,0x46,0x66,0x6c,0x38,0x00,0x00,0x00  // 79 (O)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x66,0x66,0x66,0x7c,0x60,0x60,0x60,0x60,0x00,0x00,0x00  // 80 (P)
    .byte 0x00,0x00,0x00,0x00,0x38,0x6c,0x66,0x46,0xc6,0x46,0x66,0x6c,0x3c,0x0c,0x00,0x00  // 81 (Q)
    .byte 0x00,0x00,0x00,0x00,0x7c,0x6c,0x64,0x6c,0x78,0x6c,0x6c,0x66,0x66,0x00,0x00,0x00  // 82 (R)
    .byte 0x00,0x00,0x00,0x00,0x38,0x64,0x60,0x70,0x3c,0x0c,0x06,0x4c,0x3c,0x00,0x00,0x00  // 83 (S)
    .byte 0x00,0x00,0x00,0x00,0xfe,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x00,0x00,0x00  // 84 (T)
    .byte 0x00,0x00,0x00,0x00,0x46,0x46,0x46,0x46,0x46,0x46,0x46,0x6c,0x3c,0x00,0x00,0x00  // 85 (U)
    .byte 0x00,0x00,0x00,0x00,0xc6,0x46,0x64,0x6c,0x6c,0x2c,0x38,0x38,0x38,0x00,0x00,0x00  // 86 (V)
    .byte 0x00,0x00,0x00,0x00,0xc2,0xc2,0xd6,0xde,0xfe,0x6e,0x6e,0x6c,0x6c,0x00,0x00,0x00  // 87 (W)
    .byte 0x00,0x00,0x00,0x00,0xc6,0x6c,0x3c,0x38,0x18,0x38,0x7c,0x6c,0xc6,0x00,0x00,0x00  // 88 (X)
    .byte 0x00,0x00,0x00,0x00,0xc6,0x66,0x6c,0x3c,0x38,0x18,0x18,0x18,0x18,0x00,0x00,0x00  // 89 (Y)
    .byte 0x00,0x00,0x00,0x00,0x7e,0x0e,0x0c,0x1c,0x38,0x30,0x70,0x60,0x7e,0x00,0x00,0x00  // 90 (Z)
    .byte 0x00,0x00,0x00,0x3c,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x3c,0x00,0x00  // 91 ([)
    .byte 0x00,0x00,0x00,0x00,0x40,0x60,0x20,0x30,0x10,0x18,0x08,0x08,0x0c,0x04,0x00,0x00  // 92 (bs)
    .byte 0x00,0x00,0x00,0x38,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x38,0x00,0x00  // 93 (])
    .byte 0x00,0x00,0x00,0x00,0x38,0x3c,0x46,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  // 94 (^)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xfe  // 95 (_)
    .byte 0x00,0x00,0x00,0x20,0x10,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00  // 96 (`)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x04,0x06,0x7e,0x66,0x6e,0x7e,0x00,0x00,0x00  // 97 (a)
    .byte 0x00,0x00,0x00,0x60,0x60,0x60,0x7c,0x6c,0x66,0x66,0x66,0x6c,0x7c,0x00,0x00,0x00  // 98 (b)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x60,0x60,0x60,0x60,0x60,0x3c,0x00,0x00,0x00  // 99 (c)
    .byte 0x00,0x00,0x00,0x04,0x04,0x04,0x3c,0x6c,0x4c,0xc4,0x4c,0x6c,0x3c,0x00,0x00,0x00  // 100 (d)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x38,0x6c,0x46,0x7e,0x40,0x60,0x3c,0x00,0x00,0x00  // 101 (e)
    .byte 0x00,0x00,0x00,0x1c,0x18,0x10,0x7c,0x10,0x10,0x10,0x10,0x10,0x10,0x00,0x00,0x00  // 102 (f)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x6c,0x44,0x44,0x44,0x6c,0x3c,0x04,0x4c,0x38  // 103 (g)
    .byte 0x00,0x00,0x00,0x60,0x60,0x60,0x7c,0x6c,0x6c,0x64,0x64,0x64,0x64,0x00,0x00,0x00  // 104 (h)
    .byte 0x00,0x00,0x00,0x18,0x18,0x00,0x78,0x18,0x18,0x18,0x18,0x18,0x7e,0x00,0x00,0x00  // 105 (i)
    .byte 0x00,0x00,0x00,0x18,0x18,0x00,0x78,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x70  // 106 (j)
    .byte 0x00,0x00,0x00,0x60,0x60,0x60,0x6c,0x7c,0x78,0x78,0x6c,0x6c,0x66,0x00,0x00,0x00  // 107 (k)
    .byte 0x00,0x00,0x00,0xf0,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x30,0x1c,0x00,0x00,0x00  // 108 (l)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xfc,0xd6,0xd6,0xd6,0xd6,0xd6,0xd6,0x00,0x00,0x00  // 109 (m)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x6c,0x6c,0x64,0x64,0x64,0x64,0x00,0x00,0x00  // 110 (n)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x38,0x6c,0x46,0x46,0x46,0x6c,0x38,0x00,0x00,0x00  // 111 (o)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x6c,0x66,0x66,0x66,0x6c,0x7c,0x60,0x60,0x60  // 112 (p)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3c,0x6c,0x4c,0xc4,0x4c,0x6c,0x3c,0x04,0x04,0x04  // 113 (q)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3e,0x32,0x30,0x20,0x20,0x20,0x20,0x00,0x00,0x00  // 114 (r)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x38,0x64,0x60,0x3c,0x0c,0x4c,0x3c,0x00,0x00,0x00  // 115 (s)
    .byte 0x00,0x00,0x00,0x00,0x30,0x30,0x7c,0x30,0x30,0x30,0x30,0x30,0x1c,0x00,0x00,0x00  // 116 (t)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x6c,0x6c,0x6c,0x6c,0x6c,0x6c,0x7c,0x00,0x00,0x00  // 117 (u)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x46,0x64,0x6c,0x6c,0x38,0x38,0x38,0x00,0x00,0x00  // 118 (v)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xc2,0xc2,0xd6,0x5e,0x7e,0x6c,0x6c,0x00,0x00,0x00  // 119 (w)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x6c,0x6c,0x38,0x38,0x38,0x6c,0x66,0x00,0x00,0x00  // 120 (x)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0xc6,0x64,0x6c,0x2c,0x3c,0x38,0x18,0x18,0x30,0x70  // 121 (y)
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x7c,0x0c,0x1c,0x38,0x30,0x60,0x7c,0x00,0x00,0x00  // 122 (z)
    .byte 0x00,0x00,0x00,0x1c,0x18,0x18,0x18,0x30,0x70,0x30,0x18,0x18,0x18,0x1c,0x00,0x00  // 123 ({)
    .byte 0x00,0x00,0x00,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x10,0x00  // 124 (|)
    .byte 0x00,0x00,0x00,0x70,0x10,0x10,0x10,0x18,0x1c,0x18,0x10,0x10,0x10,0x70,0x00,0x00  // 125 (})
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x72,0x1c,0x00,0x00,0x00,0x00,0x00  // 126 (~)
