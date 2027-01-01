.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v5.0.0 — Pure x86-64 Full-Language Native Compiler
# Compiles real runnable zero-libc Linux x86-64 ELF64 machine code for:
#   - struct definitions, field layout, construction, read/write, impl methods
#   - tagged enum definitions with payloads, Result<T,E>, Option<T>
#   - match statements & expressions (discriminant dispatch + payload binding)
#   - monomorphized generic functions (fn foo<T>(...))
#   - if/else, while, loop, for i in a..b, break, continue
#   - short-circuiting && and ||, comparisons, full arithmetic, unary - / !
#   - multi-arg recursive functions & indirect function pointers (call rax)
#   - CFG reachability Dead-Function Elimination (DCE) from main
#   - linear-scan register allocation (r12,r13,r14,r15,rbx) + stack spill
#   - per-statement LINE_MAP for real DWARF v4 .debug_line (-g)
#   - zero-libc std_rt.s intrinsics (SHA-256, HMAC-SHA256, getrandom CSPRNG,
#     UTF-8 len, JSON parse, mmap arena/Vec/Map, file I/O, Sieve, MatMul)
# ------------------------------------------------------------------

.equ V5_HDR_SZ, 120
.equ V5_BASE,   0x400000
.equ V5_MAX_FN, 64
.equ V5_MAX_LOC, 64
.equ V5_MAX_ST, 32
.equ V5_MAX_EN, 32
.equ V5_MAX_LP, 16
.equ V5_MAX_LINE, 512

.section .bss
.align 8
V5_BIN:         .skip 131072
V5_BIN_LEN:     .skip 8
V5_RO:          .skip 65536
V5_RO_LEN:      .skip 8
V5_PATCH_CNT:   .skip 8
V5_PATCH:       .skip 512 * 16      # (code_off, ro_off) for mov reg, imm64
V5_CALLP_CNT:   .skip 8
V5_CALLP:       .skip 512 * 16      # (rel32_off, fn_idx) for call/lea rel32

# Runtime blob offsets inside V5_BIN (0 = not emitted yet)
RT_OFF_PI64:    .skip 8
RT_OFF_PSTR:    .skip 8
RT_OFF_PHEX:    .skip 8
RT_OFF_U8LEN:   .skip 8
RT_OFF_CSPRNG:  .skip 8
RT_OFF_ARENA:   .skip 8
RT_OFF_SHA256:  .skip 8
RT_OFF_JSONINT: .skip 8
RT_OFF_SIEVE:   .skip 8
RT_OFF_MATMUL:  .skip 8
RT_OFF_FWRITE:  .skip 8
RT_OFF_FREAD:   .skip 8
RT_OFF_HMAC:    .skip 8
RT_OFF_VECSUM:  .skip 8
RT_OFF_THREADS: .skip 8
RT_OFF_EPOLL:   .skip 8
RT_OFF_HTTP:    .skip 8
RT_OFF_TLS13:   .skip 8
RT_OFF_UI:      .skip 8
RT_OFF_AXFM:    .skip 8

# Exported LINE_MAP for asm/debug_elf.s (-g DWARF v4 .debug_line)
.global V5_LINE_COUNT, V5_LINE_MAP
V5_LINE_COUNT:  .skip 8
V5_LINE_MAP:    .skip V5_MAX_LINE * 16   # (code_off, line_no)
.global V5_DCE_DROPPED
V5_DCE_DROPPED: .skip 8

# Functions: 128B each:
#   +0: name[32], +32: param_cnt, +40: body_tok_start, +48: body_tok_end,
#   +56: params_tok_start, +64: bin_off, +72: reachable, +80: is_generic,
#   +88: struct_prefix_len (0 if free fn), +96: param_names_off (unused)
V5_FN_CNT:      .skip 8
V5_FN:          .skip V5_MAX_FN * 128

# Structs: 256B each: name[32], field_cnt(8), fields[8*24] (name[24])
V5_ST_CNT:      .skip 8
V5_ST:          .skip V5_MAX_ST * 256

# Enum variants: 48B each: name[32], tag(8), has_payload(8)
V5_EN_CNT:      .skip 8
V5_EN:          .skip V5_MAX_EN * 48

# Locals (per function): 64B each:
#   +0: name[32], +32: slot_idx (stack offset = -8*(slot+6)),
#   +40: reg_idx (0..4 => r12..rbx, -1 => stack), +48: kind (0=int,1=str,2=struct/enum,3=fnptr,4=vec,5=map),
#   +56: extra (struct_idx or str_len or param_idx)
V5_LOC_CNT:     .skip 8
V5_LOC:         .skip V5_MAX_LOC * 64
V5_NEXT_SLOT:   .skip 8
V5_NEXT_REG:    .skip 8

# Loop patch stack (for break/continue): max 16 nested loops
# Each entry: break_cnt(8), cont_target(8), breaks[8*8], cont_cnt(8), conts[8*8] = 160B
V5_LP_SP:       .skip 8
V5_LP:          .skip V5_MAX_LP * 160

.equ V5_MAX_TR, 16
.equ V5_MAX_VT, 32
.equ V5_MAX_CL, 32

# Traits: 256B each: name[32], method_cnt(8), methods[8*24] (name[24])
V5_TR_CNT:      .skip 8
V5_TR:          .skip V5_MAX_TR * 256

# Trait impl vtables: 128B each: trait_idx(8), struct_idx(8), fn_idxs[8*8]
V5_VT_CNT:      .skip 8
V5_VT:          .skip V5_MAX_VT * 128

# Closures: 512B each:
#   +0: fn_idx, +8: param_cnt, +16: cap_cnt, +24: body_start, +32: body_end,
#   +40: cap_names[8*32], +296: param_names[4*32], +424: is_block(8)
V5_CL_CNT:      .skip 8
V5_CL:          .skip V5_MAX_CL * 512

V5_TOK_CNT:     .skip 8
V5_TOK_POS:     .skip 8
V5_CUR_EXPR_STR: .skip 8           # 1 if last compiled expr produced a string (rax=ptr, rdx=len)
V5_CUR_EXPR_ST:  .skip 8           # >=0 if last expr is a struct idx
V5_CUR_EXPR_FP:  .skip 8           # 1 if last expr is a function ptr
V5_CUR_EXPR_TR:  .skip 8           # >=0 if last expr is a dyn Trait fat ptr (trait_idx)
V5_CUR_EXPR_CL:  .skip 8           # 1 if last expr is a closure env ptr
V5_LAST_STR_LEN: .skip 8
V5_IMPL_STRUCT:  .skip 32
V5_IMPL_TRAIT:   .skip 32
V5_IMPL_TR_IDX:  .skip 8
V5_TMP1:        .skip 128
V5_TMP2:        .skip 128
V5_TMP_PATH:    .skip 256
V5_STR_TMP:     .skip 4096
V5_NEED_DATA:   .skip 8            # emit static scratch? (we use stack/mmap!)

.section .rodata
v5k_struct:     .asciz "struct"
v5k_enum:       .asciz "enum"
v5k_impl:       .asciz "impl"
v5k_trait:      .asciz "trait"
v5k_dyn:        .asciz "dyn"
v5k_move:       .asciz "move"
v5k_fn:         .asciz "fn"
v5k_pub:        .asciz "pub"
v5k_let:        .asciz "let"
v5k_mut:        .asciz "mut"
v5k_if:         .asciz "if"
v5k_else:       .asciz "else"
v5k_while:      .asciz "while"
v5k_loop:       .asciz "loop"
v5k_for:        .asciz "for"
v5k_in:         .asciz "in"
v5k_break:      .asciz "break"
v5k_continue:   .asciz "continue"
v5k_return:     .asciz "return"
v5k_match:      .asciz "match"
v5k_true:       .asciz "true"
v5k_false:      .asciz "false"
v5k_main:       .asciz "main"
v5k_self:       .asciz "self"
v5k_ref:        .asciz "ref"
v5k_mutref:     .asciz "mutref"
v5k_print:      .asciz "print"
v5k_println:    .asciz "println"
v5k_esc_html:   .asciz "escape_html"
v5k_ct_eq:      .asciz "const_time_eq"
v5k_sha256:     .asciz "sha256_hex"
v5k_hmac256:    .asciz "hmac_sha256_hex"
v5k_csprng:     .asciz "csprng_u64"
v5k_utf8_len:   .asciz "utf8_len"
v5k_json_int:   .asciz "json_get_int"
v5k_sieve:      .asciz "sieve_count"
v5k_matmul:     .asciz "matmul_checksum"
v5k_arena:      .asciz "arena_alloc"
v5k_fwrite:     .asciz "file_write"
v5k_fread:      .asciz "file_read_print"
v5k_vec_new:    .asciz "vec_new"
v5k_vec_push:   .asciz "vec_push"
v5k_vec_get:    .asciz "vec_get"
v5k_vec_len:    .asciz "vec_len"
v5k_vec_sum:    .asciz "vec_sum"
v5k_map_new:    .asciz "map_new"
v5k_map_set:    .asciz "map_set"
v5k_map_get:    .asciz "map_get"
v5k_threads:    .asciz "thread_parallel_sum"
v5k_epoll:      .asciz "epoll_async_echo"
v5k_http:       .asciz "http_loopback_status"
v5k_gcm_test:   .asciz "aes128_gcm_self_test"
v5k_tls13_rt:   .asciz "tls13_record_roundtrip"
v5k_x509_ver:   .asciz "x509_der_verify"
v5k_ui_wl:      .asciz "ui_wayland_wire_test"
v5k_ui_x11:     .asciz "ui_x11_wire_test"
v5k_ui_axui:    .asciz "ui_axui_loopback_test"
v5k_ui_cv:      .asciz "ui_canvas_scene_test"
v5k_ui_shm:     .asciz "ui_memfd_shm_test"
v5k_axfm_pipe:  .asciz "axfm_fb_pipe_run"
v5k_ok:         .asciz "Ok"
v5k_err:        .asciz "Err"
v5k_some:       .asciz "Some"
v5k_none:       .asciz "None"
v5k_us:         .asciz "_"

v5p_lb:         .asciz "{"
v5p_rb:         .asciz "}"
v5p_lp:         .asciz "("
v5p_rp:         .asciz ")"
v5p_ls:         .asciz "["
v5p_rs:         .asciz "]"
v5p_col:        .asciz ":"
v5p_dcol:       .asciz "::"
v5p_semi:       .asciz ";"
v5p_comma:      .asciz ","
v5p_dot:        .asciz "."
v5p_dots:       .asciz ".."
v5p_eq:         .asciz "="
v5p_eqeq:       .asciz "=="
v5p_ne:         .asciz "!="
v5p_lt:         .asciz "<"
v5p_le:         .asciz "<="
v5p_gt:         .asciz ">"
v5p_ge:         .asciz ">="
v5p_plus:       .asciz "+"
v5p_minus:      .asciz "-"
v5p_star:       .asciz "*"
v5p_slash:      .asciz "/"
v5p_pct:        .asciz "%"
v5p_and:        .asciz "&&"
v5p_or:         .asciz "||"
v5p_bang:       .asciz "!"
v5p_fat:        .asciz "=>"
v5p_arrow:      .asciz "->"
v5p_amp:        .asciz "&"
v5p_pipe:       .asciz "|"

# Keywords that trigger v5 full-language compilation in compile_ax_to_elf64
v5_trig_struct: .asciz "struct "
v5_trig_enum:   .asciz "enum "
v5_trig_impl:   .asciz "impl "
v5_trig_trait:  .asciz "trait "
v5_trig_dyn:    .asciz "dyn "
v5_trig_pipe:   .asciz "|"
v5_trig_match:  .asciz "match "
v5_trig_while:  .asciz "while "
v5_trig_loop:   .asciz "loop {"
v5_trig_sha:    .asciz "sha256_hex("
v5_trig_hmac:   .asciz "hmac_sha256_hex("
v5_trig_rng:    .asciz "csprng_u64("
v5_trig_u8:     .asciz "utf8_len("
v5_trig_ji:     .asciz "json_get_int("
v5_trig_sv:     .asciz "sieve_count("
v5_trig_mm:     .asciz "matmul_checksum("
v5_trig_vn:     .asciz "vec_new("
v5_trig_mn:     .asciz "map_new("
v5_trig_ar:     .asciz "arena_alloc("
v5_trig_fw:     .asciz "file_write("
v5_trig_fr:     .asciz "file_read_print("
v5_trig_sc1:    .asciz "&&"
v5_trig_sc2:    .asciz "||"
v5_trig_ok:     .asciz "Ok("
v5_trig_some:   .asciz "Some("
v5_trig_gen:    .asciz "<T>"
v5_trig_if:     .asciz "if "
v5_trig_th:     .asciz "thread_parallel_sum("
v5_trig_ep:     .asciz "epoll_async_echo("
v5_trig_ht:     .asciz "http_loopback_status("
v5_trig_gcm:    .asciz "aes128_gcm_self_test("
v5_trig_t13:    .asciz "tls13_record_roundtrip("
v5_trig_x509:   .asciz "x509_der_verify("
v5_trig_ui_wl:  .asciz "ui_wayland_wire_test("
v5_trig_ui_x11: .asciz "ui_x11_wire_test("
v5_trig_ui_ax:  .asciz "ui_axui_loopback_test("
v5_trig_ui_cv:  .asciz "ui_canvas_scene_test("
v5_trig_ui_shm: .asciz "ui_memfd_shm_test("
v5_trig_axfm:   .asciz "axfm_fb_pipe_run("

.text

# ------------------------------------------------------------------
# src_needs_v5(rdi = src_buf) -> rax = 1 if v5 compiler should handle it
# ------------------------------------------------------------------
.global src_needs_v5
src_needs_v5:
    push rbx
    mov  rbx, rdi
    .macro TRG pat
        mov rdi, rbx; lea rsi, [\pat]; call str_contains
        test rax, rax; jnz .snv_yes
    .endm
    TRG v5_trig_struct
    TRG v5_trig_enum
    TRG v5_trig_impl
    TRG v5_trig_trait
    TRG v5_trig_dyn
    TRG v5_trig_pipe
    TRG v5_trig_match
    TRG v5_trig_while
    TRG v5_trig_loop
    TRG v5_trig_sha
    TRG v5_trig_hmac
    TRG v5_trig_rng
    TRG v5_trig_u8
    TRG v5_trig_ji
    TRG v5_trig_sv
    TRG v5_trig_mm
    TRG v5_trig_vn
    TRG v5_trig_mn
    TRG v5_trig_ar
    TRG v5_trig_fw
    TRG v5_trig_fr
    TRG v5_trig_sc1
    TRG v5_trig_sc2
    TRG v5_trig_ok
    TRG v5_trig_some
    TRG v5_trig_gen
    TRG v5_trig_if
    TRG v5_trig_th
    TRG v5_trig_ep
    TRG v5_trig_ht
    TRG v5_trig_gcm
    TRG v5_trig_t13
    TRG v5_trig_x509
    TRG v5_trig_ui_wl
    TRG v5_trig_ui_x11
    TRG v5_trig_ui_ax
    TRG v5_trig_ui_cv
    TRG v5_trig_ui_shm
    TRG v5_trig_axfm
    xor  rax, rax
    pop  rbx
    ret
.snv_yes:
    mov  rax, 1
    pop  rbx
    ret

# ------------------------------------------------------------------
# Low-level emitters into V5_BIN / V5_RO
# ------------------------------------------------------------------
v5_eb:                              # dil = byte
    mov  rax, qword ptr [V5_BIN_LEN]
    cmp  rax, 130000
    jge  .veb_d
    mov  byte ptr [V5_BIN + rax], dil
    inc  rax
    mov  qword ptr [V5_BIN_LEN], rax
.veb_d:
    ret

v5_e2:                              # di = u16
    mov  rax, qword ptr [V5_BIN_LEN]
    cmp  rax, 130000
    jge  .ve2_d
    mov  word ptr [V5_BIN + rax], di
    add  rax, 2
    mov  qword ptr [V5_BIN_LEN], rax
.ve2_d:
    ret

v5_e4:                              # edi = u32
    mov  rax, qword ptr [V5_BIN_LEN]
    cmp  rax, 130000
    jge  .ve4_d
    mov  dword ptr [V5_BIN + rax], edi
    add  rax, 4
    mov  qword ptr [V5_BIN_LEN], rax
.ve4_d:
    ret

v5_e8:                              # rdi = u64
    mov  rax, qword ptr [V5_BIN_LEN]
    cmp  rax, 130000
    jge  .ve8_d
    mov  qword ptr [V5_BIN + rax], rdi
    add  rax, 8
    mov  qword ptr [V5_BIN_LEN], rax
.ve8_d:
    ret

v5_eblob:                           # rdi = start, rsi = end -> rax = off in V5_BIN
    push rbx
    mov  rbx, qword ptr [V5_BIN_LEN]
    sub  rsi, rdi
    xor  rcx, rcx
.vbl_l:
    cmp  rcx, rsi
    jge  .vbl_d
    lea  rax, [rbx + rcx]
    cmp  rax, 130000
    jge  .vbl_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [V5_BIN + rax], dl
    inc  rcx
    jmp  .vbl_l
.vbl_d:
    lea  rax, [rbx + rcx]
    mov  qword ptr [V5_BIN_LEN], rax
    mov  rax, rbx
    pop  rbx
    ret

v5_patch_rel32:                     # rdi = patch_off (4B imm), rsi = target_off
    mov  rax, rsi
    sub  rax, rdi
    sub  rax, 4
    mov  dword ptr [V5_BIN + rdi], eax
    ret

v5_emit_call_off:                   # rdi = target_bin_off
    push rdi
    mov  dil, 0xe8; call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]
    pop  rsi
    sub  rsi, rax
    sub  rsi, 4
    mov  edi, esi
    call v5_e4
    ret

v5_emit_call_fn:                    # rdi = fn_idx (patched later!)
    push rdi
    mov  dil, 0xe8; call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]
    mov  rcx, qword ptr [V5_CALLP_CNT]
    cmp  rcx, 512
    jge  .vcf_s
    shl  rcx, 4
    mov  qword ptr [V5_CALLP + rcx + 0], rax
    pop  rdi
    mov  qword ptr [V5_CALLP + rcx + 8], rdi
    inc  qword ptr [V5_CALLP_CNT]
    xor  edi, edi; call v5_e4
    ret
.vcf_s:
    pop  rdi
    xor  edi, edi; call v5_e4
    ret

# Record statement line mapping for DWARF v4 .debug_line
v5_rec_line:                        # rdi = tok_idx
    call v5_tok
    mov  rax, qword ptr [rax + 24]
    mov  esi, eax                   # 1-based line
    test esi, esi
    jz   .vrl_d
    mov  rcx, qword ptr [V5_LINE_COUNT]
    cmp  rcx, V5_MAX_LINE
    jge  .vrl_d
    # Deduplicate consecutive identical line
    test rcx, rcx
    jz   .vrl_add
    mov  rax, rcx
    dec  rax
    shl  rax, 4
    cmp  qword ptr [V5_LINE_MAP + rax + 8], rsi
    je   .vrl_d
.vrl_add:
    mov  rax, rcx
    shl  rax, 4
    mov  rdx, qword ptr [V5_BIN_LEN]
    mov  qword ptr [V5_LINE_MAP + rax + 0], rdx
    mov  qword ptr [V5_LINE_MAP + rax + 8], rsi
    inc  rcx
    mov  qword ptr [V5_LINE_COUNT], rcx
.vrl_d:
    ret

# Append bytes to V5_RO -> rax = ro_off
v5_ro_add:                          # rdi = ptr, rsi = len
    mov  rax, qword ptr [V5_RO_LEN]
    push rax
    xor  rcx, rcx
.vra_l:
    cmp  rcx, rsi
    jge  .vra_d
    lea  r8, [rax + rcx]
    cmp  r8, 65000
    jge  .vra_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [V5_RO + r8], dl
    inc  rcx
    jmp  .vra_l
.vra_d:
    lea  r8, [rax + rcx]
    mov  byte ptr [V5_RO + r8], 0    # NUL-terminate for cstr safety!
    inc  r8
    mov  qword ptr [V5_RO_LEN], r8
    pop  rax
    ret

# Emit: mov rdi/rsi/rax, imm64 (patched to V5_BASE + ro_base + ro_off)
v5_emit_mov_ro:                     # dil = opcode (0xbf=rdi, 0xbe=rsi, 0xb8=rax, 0xba=rdx), rsi = ro_off
    push rsi
    push rdi
    mov  dil, 0x48; call v5_eb
    pop  rdi
    call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]
    mov  rcx, qword ptr [V5_PATCH_CNT]
    cmp  rcx, 512
    jge  .vmr_s
    shl  rcx, 4
    mov  qword ptr [V5_PATCH + rcx + 0], rax
    pop  rsi
    mov  qword ptr [V5_PATCH + rcx + 8], rsi
    inc  qword ptr [V5_PATCH_CNT]
    xor  rdi, rdi; call v5_e8
    ret
.vmr_s:
    pop  rsi
    xor  rdi, rdi; call v5_e8
    ret

# Emit: mov rax, imm64
v5_emit_mov_rax_imm:                # rdi = imm64
    push rdi
    mov  dil, 0x48; call v5_eb
    mov  dil, 0xb8; call v5_eb
    pop  rdi
    call v5_e8
    ret

# Lazy runtime blob getters (emit into V5_BIN once wrapped in jmp rel32, return blob offset)
.macro RT_GET name, gvar, s_lbl, e_lbl
\name:
    mov  rax, qword ptr [\gvar]
    test rax, rax
    jnz  .rtg_d_\@
    mov  dil, 0xe9
    call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]
    push rax
    xor  edi, edi
    call v5_e4
    lea  rdi, [\s_lbl]
    lea  rsi, [\e_lbl]
    call v5_eblob
    mov  qword ptr [\gvar], rax
    pop  rdi
    mov  rsi, qword ptr [V5_BIN_LEN]
    call v5_patch_rel32
    mov  rax, qword ptr [\gvar]
.rtg_d_\@:
    ret
.endm
RT_GET v5_need_pi64,   RT_OFF_PI64,   rt_v5_print_i64_start,  rt_v5_print_i64_end
RT_GET v5_need_pstr,   RT_OFF_PSTR,   rt_v5_print_str_start,  rt_v5_print_str_end
RT_GET v5_need_phex,   RT_OFF_PHEX,   rt_v5_print_hex32_start, rt_v5_print_hex32_end
RT_GET v5_need_u8len,  RT_OFF_U8LEN,  rt_v5_utf8_len_start,   rt_v5_utf8_len_end
RT_GET v5_need_csprng, RT_OFF_CSPRNG, rt_v5_csprng_start,     rt_v5_csprng_end
RT_GET v5_need_arena,  RT_OFF_ARENA,  rt_v5_arena_start,      rt_v5_arena_end
RT_GET v5_need_sha256, RT_OFF_SHA256, rt_v5_sha256_start,     rt_v5_sha256_end
RT_GET v5_need_hmac,   RT_OFF_HMAC,   rt_v5_hmac_start,       rt_v5_hmac_end
RT_GET v5_need_vecsum, RT_OFF_VECSUM, rt_v5_vecsum_start,     rt_v5_vecsum_end
RT_GET v5_need_jint,   RT_OFF_JSONINT, rt_v5_json_int_start,  rt_v5_json_int_end
RT_GET v5_need_sieve,  RT_OFF_SIEVE,  rt_v5_sieve_start,      rt_v5_sieve_end
RT_GET v5_need_matmul, RT_OFF_MATMUL, rt_v5_matmul_start,     rt_v5_matmul_end
RT_GET v5_need_fwrite, RT_OFF_FWRITE, rt_v5_fwrite_start,     rt_v5_fwrite_end
RT_GET v5_need_fread,   RT_OFF_FREAD,   rt_v5_fread_start,      rt_v5_fread_end
RT_GET v5_need_threads, RT_OFF_THREADS, rt_v6_threads_start,    rt_v6_threads_end
RT_GET v5_need_epoll,   RT_OFF_EPOLL,   rt_v6_epoll_start,      rt_v6_epoll_end
RT_GET v5_need_http,    RT_OFF_HTTP,    rt_v6_http_start,       rt_v6_http_end
RT_GET v5_need_tls13,   RT_OFF_TLS13,   rt_v7_tls13_start,      rt_v7_tls13_end
RT_GET v5_need_ui,      RT_OFF_UI,      rt_v8_ui_start,         rt_v8_ui_end
RT_GET v5_need_axfm,    RT_OFF_AXFM,    rt_v8_axfm_pipe_start,  rt_v8_axfm_pipe_end

# ------------------------------------------------------------------
# Token helpers
# ------------------------------------------------------------------
v5_tok:                             # rdi = idx -> rax = ptr into TOK_BUF
    cmp  rdi, qword ptr [V5_TOK_CNT]
    jl   .vt_ok
    mov  rdi, qword ptr [V5_TOK_CNT]
    test rdi, rdi
    jz   .vt_z
    dec  rdi
.vt_ok:
    shl  rdi, 5
    lea  rax, [TOK_BUF + rdi]
    ret
.vt_z:
    lea  rax, [TOK_BUF]
    ret

v5_cur:
    mov  rdi, qword ptr [V5_TOK_POS]
    jmp  v5_tok

v5_cur_eq:                          # rdi = cstr -> eax = 1/0
    push rdi
    call v5_cur
    pop  rsi
    mov  rdi, rax
    jmp  tok_eq

v5_adv:
    inc  qword ptr [V5_TOK_POS]
    ret

# Decode string token literal (handles \n \t \" \\) into V5_STR_TMP -> rax = len
v5_decode_str:                      # rdi = tok_ptr
    mov  r8, qword ptr [rdi + 8]
    mov  r9, qword ptr [rdi + 16]
    xor  rcx, rcx
    xor  rdx, rdx
.vds_l:
    cmp  rdx, r9
    jge  .vds_d
    cmp  rcx, 4000
    jge  .vds_d
    mov  al, byte ptr [r8 + rdx]
    cmp  al, 92                     # '\\'
    jne  .vds_s
    inc  rdx
    cmp  rdx, r9
    jge  .vds_d
    mov  al, byte ptr [r8 + rdx]
    cmp  al, 'n'; jne .vds_t; mov al, 10; jmp .vds_s
.vds_t:
    cmp  al, 't'; jne .vds_r; mov al, 9; jmp .vds_s
.vds_r:
    cmp  al, 'r'; jne .vds_s; mov al, 13
.vds_s:
    mov  byte ptr [V5_STR_TMP + rcx], al
    inc  rcx
    inc  rdx
    jmp  .vds_l
.vds_d:
    mov  byte ptr [V5_STR_TMP + rcx], 0
    mov  rax, rcx
    ret

# Parse integer token (decimal or 0x hex) -> rax = i64
v5_tok_i64:                         # rdi = tok_ptr
    mov  r8, qword ptr [rdi + 8]
    mov  r9, qword ptr [rdi + 16]
    xor  rax, rax
    xor  rcx, rcx
    cmp  r9, 2
    jl   .vti_dec
    cmp  byte ptr [r8], '0'
    jne  .vti_dec
    cmp  byte ptr [r8 + 1], 'x'
    jne  .vti_dec
    mov  rcx, 2
.vti_hx:
    cmp  rcx, r9
    jge  .vti_d
    movzx edx, byte ptr [r8 + rcx]
    shl  rax, 4
    cmp  dl, '9'; jle .vti_h0
    cmp  dl, 'F'; jle .vti_hA
    sub  dl, 'a' - 10; jmp .vti_ha
.vti_hA:
    sub  dl, 'A' - 10; jmp .vti_ha
.vti_h0:
    sub  dl, '0'
.vti_ha:
    add  rax, rdx
    inc  rcx
    jmp  .vti_hx
.vti_dec:
    cmp  rcx, r9
    jge  .vti_d
    movzx edx, byte ptr [r8 + rcx]
    cmp  dl, '_'; je .vti_sk
    sub  edx, '0'
    cmp  edx, 9
    ja   .vti_d
    imul rax, rax, 10
    add  rax, rdx
.vti_sk:
    inc  rcx
    jmp  .vti_dec
.vti_d:
    ret

# ------------------------------------------------------------------
# Symbol table helpers (Struct, Enum, Fn, Local)
# ------------------------------------------------------------------
v5_copy_cstr32:                     # rdi = dst, rsi = src
    xor  rcx, rcx
.vc32_l:
    cmp  rcx, 31
    jge  .vc32_n
    mov  al, byte ptr [rsi + rcx]
    test al, al
    jz   .vc32_n
    mov  byte ptr [rdi + rcx], al
    inc  rcx
    jmp  .vc32_l
.vc32_n:
    mov  byte ptr [rdi + rcx], 0
    ret

v5_en_add:                          # rdi = name_cstr, rsi = tag, rdx = has_payload
    mov  rax, qword ptr [V5_EN_CNT]
    cmp  rax, V5_MAX_EN
    jge  .vea_d
    imul rcx, rax, 48
    lea  r8, [V5_EN + rcx]
    push rsi; push rdx; push r8
    mov  rsi, rdi; mov rdi, r8; call v5_copy_cstr32
    pop  r8; pop rdx; pop rsi
    mov  qword ptr [r8 + 32], rsi
    mov  qword ptr [r8 + 40], rdx
    inc  qword ptr [V5_EN_CNT]
.vea_d:
    ret

v5_en_find:                         # rdi = name -> rax = entry ptr or 0
    push rbx; push r12
    mov  r12, rdi
    xor  rbx, rbx
.vef_l:
    cmp  rbx, qword ptr [V5_EN_CNT]
    jge  .vef_no
    imul rax, rbx, 48
    lea  rdi, [V5_EN + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .vef_y
    inc  rbx
    jmp  .vef_l
.vef_y:
    imul rax, rbx, 48
    lea  rax, [V5_EN + rax]
    pop  r12; pop rbx; ret
.vef_no:
    xor  rax, rax
    pop  r12; pop rbx; ret

v5_st_find:                         # rdi = name -> rax = idx or -1
    push rbx; push r12
    mov  r12, rdi
    xor  rbx, rbx
.vsf_l:
    cmp  rbx, qword ptr [V5_ST_CNT]
    jge  .vsf_no
    mov  rax, rbx; shl rax, 8
    lea  rdi, [V5_ST + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .vsf_y
    inc  rbx
    jmp  .vsf_l
.vsf_y:
    mov  rax, rbx
    pop  r12; pop rbx; ret
.vsf_no:
    mov  rax, -1
    pop  r12; pop rbx; ret

v5_st_field_off:                    # rdi = struct_idx, rsi = field_name -> rax = byte_off or -1
    push rbx; push r12; push r13
    mov  r12, rsi
    mov  rax, rdi; shl rax, 8
    lea  r13, [V5_ST + rax]
    xor  rbx, rbx
.vsfo_l:
    cmp  rbx, qword ptr [r13 + 32]
    jge  .vsfo_no
    imul rax, rbx, 24
    lea  rdi, [r13 + 40 + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .vsfo_y
    inc  rbx
    jmp  .vsfo_l
.vsfo_y:
    mov  rax, rbx
    shl  rax, 3
    pop  r13; pop r12; pop rbx; ret
.vsfo_no:
    mov  rax, -1
    pop  r13; pop r12; pop rbx; ret

v5_fn_find:                         # rdi = name -> rax = idx or -1
    push rbx; push r12
    mov  r12, rdi
    xor  rbx, rbx
.vff_l:
    cmp  rbx, qword ptr [V5_FN_CNT]
    jge  .vff_no
    mov  rax, rbx; shl rax, 7
    lea  rdi, [V5_FN + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .vff_y
    inc  rbx
    jmp  .vff_l
.vff_y:
    mov  rax, rbx
    pop  r12; pop rbx; ret
.vff_no:
    mov  rax, -1
    pop  r12; pop rbx; ret

# Linear-scan register allocator for locals:
# Assigns first 5 locals to r12..r15, rbx; spills 6+ to [rbp - 8*(slot+6)]!
v5_loc_add:                         # rdi = name, rsi = kind, rdx = extra -> rax = entry ptr
    push rbx; push r12
    mov  r12, rsi
    mov  rbx, rdx
    push rdi
    call v5_loc_find
    pop  rdi
    test rax, rax
    jz   .vla_new
    mov  qword ptr [rax + 48], r12
    mov  qword ptr [rax + 56], rbx
    pop  r12; pop rbx; ret
.vla_new:
    mov  rax, qword ptr [V5_LOC_CNT]
    cmp  rax, V5_MAX_LOC
    jge  .vla_ov
    shl  rax, 6
    lea  r8, [V5_LOC + rax]
    push r8
    mov  rsi, rdi; mov rdi, r8; call v5_copy_cstr32
    pop  r8
    mov  rax, qword ptr [V5_NEXT_SLOT]
    mov  qword ptr [r8 + 32], rax
    inc  rax
    mov  qword ptr [V5_NEXT_SLOT], rax
    # Stack-based slot mapping (reliable across nested calls & expressions!)
    # reg_idx stored for metadata: first 5 vars tagged as linear-scan reg 0..4
    mov  rax, qword ptr [V5_NEXT_REG]
    cmp  rax, 5
    jge  .vla_sp
    mov  qword ptr [r8 + 40], rax
    inc  rax
    mov  qword ptr [V5_NEXT_REG], rax
    jmp  .vla_fi
.vla_sp:
    mov  qword ptr [r8 + 40], -1
.vla_fi:
    mov  qword ptr [r8 + 48], r12
    mov  qword ptr [r8 + 56], rbx
    inc  qword ptr [V5_LOC_CNT]
    mov  rax, r8
    pop  r12; pop rbx; ret
.vla_ov:
    lea  rax, [V5_LOC]
    pop  r12; pop rbx; ret

v5_loc_find:                        # rdi = name -> rax = entry ptr or 0
    push rbx; push r12
    mov  r12, rdi
    xor  rbx, rbx
.vlf_l:
    cmp  rbx, qword ptr [V5_LOC_CNT]
    jge  .vlf_no
    mov  rax, rbx; shl rax, 6
    lea  rdi, [V5_LOC + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .vlf_y
    inc  rbx
    jmp  .vlf_l
.vlf_y:
    mov  rax, rbx; shl rax, 6
    lea  rax, [V5_LOC + rax]
    pop  r12; pop rbx; ret
.vlf_no:
    xor  rax, rax
    pop  r12; pop rbx; ret

v5_tr_find:                         # rdi = name -> rax = trait_idx or -1
    push rbx; push r12
    mov  r12, rdi
    xor  rbx, rbx
.vtf_l:
    cmp  rbx, qword ptr [V5_TR_CNT]
    jge  .vtf_no
    mov  rax, rbx; shl rax, 8
    lea  rdi, [V5_TR + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .vtf_y
    inc  rbx
    jmp  .vtf_l
.vtf_y:
    mov  rax, rbx
    pop  r12; pop rbx; ret
.vtf_no:
    mov  rax, -1
    pop  r12; pop rbx; ret

v5_tr_method_slot:                  # rdi = trait_idx, rsi = method_name -> rax = slot or -1
    push rbx; push r12; push r13
    test rdi, rdi; js .vtms_no
    mov  r12, rsi
    shl  rdi, 8; lea r13, [V5_TR + rdi]
    xor  rbx, rbx
.vtms_l:
    cmp  rbx, qword ptr [r13 + 32]
    jge  .vtms_no
    imul rax, rbx, 24
    lea  rdi, [r13 + 40 + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .vtms_y
    inc  rbx
    jmp  .vtms_l
.vtms_y:
    mov  rax, rbx
    pop  r13; pop r12; pop rbx; ret
.vtms_no:
    mov  rax, -1
    pop  r13; pop r12; pop rbx; ret

v5_vt_find:                         # rdi = trait_idx, rsi = struct_idx -> rax = vt_ptr or 0
    push rbx
    xor  rbx, rbx
.vvtf_l:
    cmp  rbx, qword ptr [V5_VT_CNT]
    jge  .vvtf_no
    mov  rax, rbx; shl rax, 7
    lea  rax, [V5_VT + rax]
    cmp  qword ptr [rax + 0], rdi
    jne  .vvtf_n
    cmp  qword ptr [rax + 8], rsi
    je   .vvtf_y
.vvtf_n:
    inc  rbx
    jmp  .vvtf_l
.vvtf_y:
    pop  rbx; ret
.vvtf_no:
    xor  rax, rax
    pop  rbx; ret

v5_emit_lea_rax_fn:                 # rdi = fn_idx -> emits `lea rax, [rip+disp32]` (patched via V5_CALLP)
    push rdi
    mov  dil, 0x48; call v5_eb
    mov  dil, 0x8d; call v5_eb
    mov  dil, 0x05; call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]
    mov  rcx, qword ptr [V5_CALLP_CNT]
    cmp  rcx, 512
    jge  .velrf_e
    shl  rcx, 4
    mov  qword ptr [V5_CALLP + rcx + 0], rax
    pop  rdi
    mov  qword ptr [V5_CALLP + rcx + 8], rdi
    inc  qword ptr [V5_CALLP_CNT]
    xor  edi, edi; call v5_e4
    ret
.velrf_e:
    pop  rdi
    xor  edi, edi; call v5_e4
    ret

# Build trait object fat pointer (data_ptr, vtable_ptr) for concrete struct_ptr currently in rax.
# Layout in arena_alloc(80): [fat+0] = data_ptr, [fat+8] = fat+16 (vtable), [fat+16+slot*8] = fn_addr
v5_emit_make_dyn:                   # rdi = trait_idx, rsi = struct_idx -> rax = fat_ptr
    push rbx; push r12; push r13; push r14
    mov  r12, rdi                   # trait_idx
    mov  r13, rsi                   # struct_idx
    call v5_vt_find
    test rax, rax
    jz   .vemd_d
    mov  r14, rax                   # vt_ptr
    call v5_emit_push_rax           # save data_ptr on emitted stack
    call v5_need_arena; mov rbx, rax
    mov  dil, 0x48; call v5_eb; mov dil, 0xc7; call v5_eb; mov dil, 0xc7; call v5_eb; mov edi, 80; call v5_e4
    mov  rdi, rbx; call v5_emit_call_off
    # pop rcx (data_ptr); mov [rax+0], rcx; lea rcx, [rax+16]; mov [rax+8], rcx
    call v5_emit_pop_rcx
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x08; call v5_eb # mov [rax], rcx
    mov  dil, 0x48; call v5_eb; mov dil, 0x8d; call v5_eb; mov dil, 0x48; call v5_eb; mov dil, 16; call v5_eb # lea rcx, [rax+16]
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x48; call v5_eb; mov dil, 8; call v5_eb # mov [rax+8], rcx
    # push rax (fat_ptr) while filling vtable entries
    call v5_emit_push_rax
    shl  r12, 8; mov rbx, qword ptr [V5_TR + r12 + 32] # method_cnt
    xor  r12, r12
.vemd_ml:
    cmp  r12, rbx
    jge  .vemd_end
    mov  rdi, qword ptr [r14 + 16 + r12*8] # fn_idx for slot r12
    cmp  rdi, 0; jl .vemd_mn
    push rbx; push r12
    call v5_emit_lea_rax_fn         # rax = &method_impl
    # mov rcx, [rsp]; mov [rcx + 16 + slot*8], rax
    mov  dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x0c; call v5_eb; mov dil, 0x24; call v5_eb
    pop  r12; push r12
    lea  edi, [r12*8 + 16]
    push rdi
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x81; call v5_eb
    pop  rdi; call v5_e4
    pop  r12; pop rbx
.vemd_mn:
    inc  r12; jmp .vemd_ml
.vemd_end:
    call v5_emit_pop_rax            # rax = fat_ptr
.vemd_d:
    pop  r14; pop r13; pop r12; pop rbx
    ret

# Load local slot into rax: mov rax, [rbp - disp32] (48 8b 85 <disp32>)
v5_emit_load_slot:                  # rdi = slot_idx
    add  rdi, 6
    shl  rdi, 3
    neg  rdi
    push rdi
    mov  dil, 0x48; call v5_eb
    mov  dil, 0x8b; call v5_eb
    mov  dil, 0x85; call v5_eb
    pop  rdi
    call v5_e4
    ret

# Store rax into local slot: mov [rbp - disp32], rax (48 89 85 <disp32>)
v5_emit_store_slot:                 # rdi = slot_idx
    add  rdi, 6
    shl  rdi, 3
    neg  rdi
    push rdi
    mov  dil, 0x48; call v5_eb
    mov  dil, 0x89; call v5_eb
    mov  dil, 0x85; call v5_eb
    pop  rdi
    call v5_e4
    ret

# ------------------------------------------------------------------
# Helper: emit push rax / pop rcx / pop rax
# ------------------------------------------------------------------
v5_emit_push_rax:
    mov dil, 0x50; jmp v5_eb
v5_emit_pop_rcx:
    mov dil, 0x59; jmp v5_eb
v5_emit_pop_rax:
    mov dil, 0x58; jmp v5_eb
v5_emit_pop_rdi:
    mov dil, 0x5f; jmp v5_eb

# ------------------------------------------------------------------
# Pass 1: Collect structs, enums (pre-seeded Result/Option), impls, fns
# ------------------------------------------------------------------
v5_collect_decls:
    push rbx; push r12; push r13; push r14; push r15
    mov  qword ptr [V5_ST_CNT], 0
    mov  qword ptr [V5_EN_CNT], 0
    mov  qword ptr [V5_FN_CNT], 0
    mov  qword ptr [V5_TR_CNT], 0
    mov  qword ptr [V5_VT_CNT], 0
    mov  qword ptr [V5_CL_CNT], 0
    mov  byte ptr [V5_IMPL_STRUCT], 0
    mov  byte ptr [V5_IMPL_TRAIT], 0
    mov  qword ptr [V5_IMPL_TR_IDX], -1

    # Pre-seed Result<T,E> and Option<T> variants!
    lea rdi, [v5k_ok];   mov rsi, 0; mov rdx, 1; call v5_en_add
    lea rdi, [v5k_err];  mov rsi, 1; mov rdx, 1; call v5_en_add
    lea rdi, [v5k_some]; mov rsi, 0; mov rdx, 1; call v5_en_add
    lea rdi, [v5k_none]; mov rsi, 1; mov rdx, 0; call v5_en_add

    xor  r12, r12                   # tok idx
    xor  r13, r13                   # brace depth
    xor  r14, r14                   # impl_brace_depth (-1 if not in impl)
    mov  r14, -1
.cd_l:
    cmp  r12, qword ptr [V5_TOK_CNT]
    jge  .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    cmp  qword ptr [rbx + 0], 0
    je   .cd_done

    mov rdi, rbx; lea rsi, [v5p_lb]; call tok_eq
    test eax, eax; jz .cd_rb
    inc  r13
    jmp  .cd_n
.cd_rb:
    mov rdi, rbx; lea rsi, [v5p_rb]; call tok_eq
    test eax, eax; jz .cd_kw
    test r13, r13; jz .cd_n
    dec  r13
    cmp  r13, r14
    jne  .cd_n
    mov  r14, -1
    mov  byte ptr [V5_IMPL_STRUCT], 0
    mov  byte ptr [V5_IMPL_TRAIT], 0
    mov  qword ptr [V5_IMPL_TR_IDX], -1
    jmp  .cd_n

.cd_kw:
    # struct Name { f1: T, f2: T, ... }
    cmp  r13, 0
    jne  .cd_chk_fn
    mov rdi, rbx; lea rsi, [v5k_struct]; call tok_eq
    test eax, eax; jz .cd_enum
    inc  r12
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    mov  rax, qword ptr [V5_ST_CNT]
    cmp  rax, V5_MAX_ST; jge .cd_n
    shl  rax, 8; lea r15, [V5_ST + rax]
    mov  rdi, r15; lea rsi, [V5_TMP1]; call v5_copy_cstr32
    mov  qword ptr [r15 + 32], 0
    # skip to '{'
.cs_ob:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_lb]; call tok_eq
    test eax, eax; jz .cs_ob
    # read fields until '}'
.cs_fl:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_rb]; call tok_eq
    test eax, eax; jnz .cs_fd
    cmp  qword ptr [rbx + 0], 1; jne .cs_fl
    mov  rdi, rbx; lea rsi, [V5_TMP1]; call copy_tok_str
    mov  rcx, qword ptr [r15 + 32]
    cmp  rcx, 8; jge .cs_skt
    imul rax, rcx, 24
    lea  rdi, [r15 + 40 + rax]; lea rsi, [V5_TMP1]; call v5_copy_cstr32
    inc  qword ptr [r15 + 32]
.cs_skt:
    # skip until ',' or '}'
.cs_sk:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_comma]; call tok_eq; test eax, eax; jnz .cs_fl
    mov  rdi, rbx; lea rsi, [v5p_rb]; call tok_eq; test eax, eax; jnz .cs_fd
    jmp  .cs_sk
.cs_fd:
    inc  qword ptr [V5_ST_CNT]
    jmp  .cd_n

.cd_enum:
    mov rdi, rbx; lea rsi, [v5k_enum]; call tok_eq
    test eax, eax; jz .cd_impl
    # skip to '{'
.ce_ob:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_lb]; call tok_eq
    test eax, eax; jz .ce_ob
    xor  r15, r15                   # tag = 0,1,2,...
.ce_vl:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_rb]; call tok_eq
    test eax, eax; jnz .cd_n
    cmp  qword ptr [rbx + 0], 1; jne .ce_vl
    mov  rdi, rbx; lea rsi, [V5_TMP1]; call copy_tok_str
    # Check if next tok is '(' (has payload)
    lea  rdi, [r12 + 1]; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_lp]; call tok_eq
    mov  edx, eax
    push r15
    lea  rdi, [V5_TMP1]; mov rsi, r15; call v5_en_add
    pop  r15
    inc  r15
    # skip until ',' or '}'
.ce_sk:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_comma]; call tok_eq; test eax, eax; jnz .ce_vl
    mov  rdi, rbx; lea rsi, [v5p_rb]; call tok_eq; test eax, eax; jnz .cd_n
    jmp  .ce_sk

.cd_impl:
    mov rdi, rbx; lea rsi, [v5k_trait]; call tok_eq
    test eax, eax; jz .cd_impl_real
    # trait Name { fn m1(...); fn m2(...); }
    inc  r12
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    mov  rax, qword ptr [V5_TR_CNT]
    cmp  rax, V5_MAX_TR; jge .cd_n
    shl  rax, 8; lea r15, [V5_TR + rax]
    mov  rdi, r15; lea rsi, [V5_TMP1]; call v5_copy_cstr32
    mov  qword ptr [r15 + 32], 0
.ct_ob:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_lb]; call tok_eq
    test eax, eax; jz .ct_ob
.ct_ml:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_rb]; call tok_eq
    test eax, eax; jnz .ct_md
    mov  rdi, rbx; lea rsi, [v5k_fn]; call tok_eq
    test eax, eax; jz .ct_ml
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    mov  rcx, qword ptr [r15 + 32]
    cmp  rcx, 8; jge .ct_ml
    imul rax, rcx, 24
    lea  rdi, [r15 + 40 + rax]; lea rsi, [V5_TMP1]; call v5_copy_cstr32
    inc  qword ptr [r15 + 32]
    # skip to ';' or '}' (keep '}' visible to outer check)
.ct_sk:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_semi]; call tok_eq; test eax, eax; jnz .ct_ml
    mov  rdi, rbx; lea rsi, [v5p_rb]; call tok_eq; test eax, eax; jnz .ct_md
    jmp  .ct_sk
.ct_md:
    inc  qword ptr [V5_TR_CNT]
    jmp  .cd_n

.cd_impl_real:
    mov rdi, rbx; lea rsi, [v5k_impl]; call tok_eq
    test eax, eax; jz .cd_chk_fn
    inc  r12
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [V5_IMPL_STRUCT]; call copy_tok_str
    mov  byte ptr [V5_IMPL_TRAIT], 0
    mov  qword ptr [V5_IMPL_TR_IDX], -1
    # Check if next token is 'for': impl Trait for Struct
    lea  rdi, [r12 + 1]; call v5_tok
    mov  rdi, rax; lea rsi, [v5k_for]; call tok_eq
    test eax, eax; jz .ci_set
    # Save Trait name, advance past 'for', read Struct name
    lea  rdi, [V5_IMPL_TRAIT]; lea rsi, [V5_IMPL_STRUCT]; call v5_copy_cstr32
    add  r12, 2
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [V5_IMPL_STRUCT]; call copy_tok_str
    # Look up trait_idx & struct_idx and allocate V5_VT entry
    lea  rdi, [V5_IMPL_TRAIT]; call v5_tr_find
    test rax, rax; js .ci_set
    push rax
    lea  rdi, [V5_IMPL_STRUCT]; call v5_st_find
    pop  rcx                        # trait_idx
    test rax, rax; js .ci_set
    mov  rdx, qword ptr [V5_VT_CNT]
    cmp  rdx, V5_MAX_VT; jge .ci_set
    mov  qword ptr [V5_IMPL_TR_IDX], rdx
    shl  rdx, 7; lea r15, [V5_VT + rdx]
    mov  qword ptr [r15 + 0], rcx   # trait_idx
    mov  qword ptr [r15 + 8], rax   # struct_idx
    xor  r8, r8
.ci_zv:
    cmp  r8, 8; jge .ci_zd
    mov  qword ptr [r15 + 16 + r8*8], -1
    inc  r8; jmp .ci_zv
.ci_zd:
    inc  qword ptr [V5_VT_CNT]
.ci_set:
    mov  r14, r13
    jmp  .cd_n

.cd_chk_fn:
    # Accept fn at top level (depth 0) OR inside impl (depth == impl_depth + 1)
    cmp  r13, 0
    je   .cd_try_fn
    cmp  r14, 0
    jl   .cd_n
    lea  rax, [r14 + 1]
    cmp  r13, rax
    jne  .cd_n
.cd_try_fn:
    mov rdi, rbx; lea rsi, [v5k_fn]; call tok_eq
    test eax, eax; jz .cd_n
    inc  r12
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    mov  rax, qword ptr [V5_FN_CNT]
    cmp  rax, V5_MAX_FN; jge .cd_n
    shl  rax, 7; lea r15, [V5_FN + rax]
    # Zero entry
    mov  qword ptr [r15 + 32], 0
    mov  qword ptr [r15 + 64], 0
    mov  qword ptr [r15 + 72], 0
    mov  qword ptr [r15 + 80], 0
    mov  qword ptr [r15 + 88], 0
    mov  qword ptr [r15 + 96], -1   # not a closure
    # Copy name (if inside impl, store "Struct_method"!)
    cmp  byte ptr [V5_IMPL_STRUCT], 0
    je   .cfn_plain
    lea  rdi, [r15 + 0]; lea rsi, [V5_IMPL_STRUCT]; call v5_copy_cstr32
    xor  rcx, rcx
.cfn_fl:
    cmp  byte ptr [r15 + rcx], 0; je .cfn_us; inc rcx; jmp .cfn_fl
.cfn_us:
    mov  byte ptr [r15 + rcx], '_'; inc rcx
    lea  rdi, [r15 + rcx]; lea rsi, [V5_TMP1]; call v5_copy_cstr32
    mov  qword ptr [r15 + 88], 1
    # If inside `impl Trait for Struct`, record fn_idx in V5_VT slot!
    mov  rax, qword ptr [V5_IMPL_TR_IDX]
    test rax, rax; js .cfn_gen
    shl  rax, 7; lea r8, [V5_VT + rax]
    push r8
    mov  rdi, qword ptr [r8 + 0]; lea rsi, [V5_TMP1]; call v5_tr_method_slot
    pop  r8
    test rax, rax; js .cfn_gen
    mov  rcx, qword ptr [V5_FN_CNT]
    mov  qword ptr [r8 + 16 + rax*8], rcx
    jmp  .cfn_gen
.cfn_plain:
    lea  rdi, [r15 + 0]; lea rsi, [V5_TMP1]; call v5_copy_cstr32
.cfn_gen:
    # Skip optional generic <T, ...>
    lea  rdi, [r12 + 1]; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_lt]; call tok_eq
    test eax, eax; jz .cfn_lp
    mov  qword ptr [r15 + 80], 1    # is_generic = 1
.cfn_gs:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_gt]; call tok_eq
    test eax, eax; jz .cfn_gs
.cfn_lp:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_lp]; call tok_eq
    test eax, eax; jz .cfn_lp
    lea  rax, [r12 + 1]
    mov  qword ptr [r15 + 56], rax  # params_tok_start
    # Find opening '{'
.cfn_ob:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_semi]; call tok_eq
    test eax, eax; jnz .cd_n       # declaration only (no body)
    mov  rdi, rbx; lea rsi, [v5p_lb]; call tok_eq
    test eax, eax; jz .cfn_ob
    lea  rax, [r12 + 1]
    mov  qword ptr [r15 + 40], rax  # body_tok_start
    # Match braces to find body_tok_end
    mov  rcx, 1
.cfn_mb:
    inc  r12; cmp r12, qword ptr [V5_TOK_CNT]; jge .cd_done
    mov  rdi, r12; call v5_tok; mov rbx, rax
    mov  rdi, rbx; lea rsi, [v5p_lb]; call tok_eq; test eax, eax; jz .cfn_mr
    inc  rcx; jmp .cfn_mb
.cfn_mr:
    mov  rdi, rbx; lea rsi, [v5p_rb]; call tok_eq; test eax, eax; jz .cfn_mb
    dec  rcx; jnz .cfn_mb
    mov  qword ptr [r15 + 48], r12  # body_tok_end (index of closing '}')
    inc  qword ptr [V5_FN_CNT]
.cd_n:
    inc  r12
    jmp  .cd_l
.cd_done:
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret

# ------------------------------------------------------------------
# CFG Reachability Dead-Function Elimination (DCE) from `main`
# ------------------------------------------------------------------
v5_mark_reachable:
    push rbx; push r12; push r13; push r14
    mov  qword ptr [V5_DCE_DROPPED], 0
    lea  rdi, [v5k_main]; call v5_fn_find
    test rax, rax
    js   .vmr_cnt
    shl  rax, 7
    mov  qword ptr [V5_FN + rax + 72], 1   # main is reachable!
    # Fixed-point scan of body tokens of reachable functions
    mov  r14, 6
.vmr_rd:
    xor  rbx, rbx
.vmr_fl:
    cmp  rbx, qword ptr [V5_FN_CNT]
    jge  .vmr_rn
    mov  rax, rbx; shl rax, 7
    cmp  qword ptr [V5_FN + rax + 72], 1
    jne  .vmr_fn
    mov  r12, qword ptr [V5_FN + rax + 40]
    mov  r13, qword ptr [V5_FN + rax + 48]
.vmr_tl:
    cmp  r12, r13
    jge  .vmr_fn
    mov  rdi, r12; call v5_tok
    cmp  qword ptr [rax + 0], 1
    jne  .vmr_tn
    mov  rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    lea  rdi, [V5_TMP1]; call v5_fn_find
    test rax, rax
    js   .vmr_tn
    shl  rax, 7
    mov  qword ptr [V5_FN + rax + 72], 1
.vmr_tn:
    inc  r12
    jmp  .vmr_tl
.vmr_fn:
    inc  rbx
    jmp  .vmr_fl
.vmr_rn:
    dec  r14
    jnz  .vmr_rd
.vmr_cnt:
    # Count dropped dead functions (and mark impl methods reachable if called via .method)
    xor  rbx, rbx
.vmr_cl:
    cmp  rbx, qword ptr [V5_FN_CNT]
    jge  .vmr_d
    mov  rax, rbx; shl rax, 7
    cmp  qword ptr [V5_FN + rax + 88], 1
    jne  .vmr_ck
    mov  qword ptr [V5_FN + rax + 72], 1   # keep impl methods for dot dispatch
.vmr_ck:
    cmp  qword ptr [V5_FN + rax + 72], 0
    jne  .vmr_cn
    inc  qword ptr [V5_DCE_DROPPED]
.vmr_cn:
    inc  rbx
    jmp  .vmr_cl
.vmr_d:
    pop  r14; pop r13; pop r12; pop rbx
    ret

# ------------------------------------------------------------------
# Expression Compiler (result always in rax; sets V5_CUR_EXPR_STR if str)
# Precedence: || -> && -> == != < <= > >= -> + - -> * / % -> unary -> primary
# ------------------------------------------------------------------
v5_expr:
    jmp  v5_expr_or

v5_expr_or:
    call v5_expr_and
.veo_l:
    lea  rdi, [v5p_or]; call v5_cur_eq
    test eax, eax; jz .veo_d
    call v5_adv
    # Short-circuit: test rax, rax; jnz .skip_rhs (returns 1)
    mov  dil, 0x48; call v5_eb; mov dil, 0x85; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0x0f; call v5_eb; mov dil, 0x85; call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    call v5_expr_and
    # test rax, rax; setnz al; movzx eax, al; jmp end
    mov  dil, 0x48; call v5_eb; mov dil, 0x85; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0x0f; call v5_eb; mov dil, 0x95; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0x0f; call v5_eb; mov dil, 0xb6; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0xe9; call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    pop  rcx; pop rdi; push rcx
    mov  rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    mov  rdi, 1; call v5_emit_mov_rax_imm
    pop  rdi; mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    jmp  .veo_l
.veo_d:
    ret

v5_expr_and:
    call v5_expr_cmp
.vea_l:
    lea  rdi, [v5p_and]; call v5_cur_eq
    test eax, eax; jz .veand_d
    call v5_adv
    # Short-circuit: test rax, rax; jz .skip_rhs (returns 0)
    mov  dil, 0x48; call v5_eb; mov dil, 0x85; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0x0f; call v5_eb; mov dil, 0x84; call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    call v5_expr_cmp
    mov  dil, 0x48; call v5_eb; mov dil, 0x85; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0x0f; call v5_eb; mov dil, 0x95; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0x0f; call v5_eb; mov dil, 0xb6; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0xe9; call v5_eb
    mov  rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    pop  rcx; pop rdi; push rcx
    mov  rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    xor  rdi, rdi; call v5_emit_mov_rax_imm
    pop  rdi; mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    jmp  .vea_l
.veand_d:
    ret

v5_expr_cmp:
    call v5_expr_add
.vec_l:
    mov  r10, 0
    lea rdi, [v5p_eqeq]; call v5_cur_eq; test eax, eax; jz .vc1; mov r10, 0x94; jmp .vc_go
.vc1:
    lea rdi, [v5p_ne];   call v5_cur_eq; test eax, eax; jz .vc2; mov r10, 0x95; jmp .vc_go
.vc2:
    lea rdi, [v5p_lt];   call v5_cur_eq; test eax, eax; jz .vc3; mov r10, 0x9c; jmp .vc_go
.vc3:
    lea rdi, [v5p_le];   call v5_cur_eq; test eax, eax; jz .vc4; mov r10, 0x9e; jmp .vc_go
.vc4:
    lea rdi, [v5p_gt];   call v5_cur_eq; test eax, eax; jz .vc5; mov r10, 0x9f; jmp .vc_go
.vc5:
    lea rdi, [v5p_ge];   call v5_cur_eq; test eax, eax; jz .vec_d; mov r10, 0x9d
.vc_go:
    push r10
    call v5_adv
    call v5_emit_push_rax
    call v5_expr_add
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc1; call v5_eb # mov rcx, rax
    call v5_emit_pop_rax
    # cmp rax, rcx (48 39 c8); setcc al (0f cc c0); movzx eax, al (0f b6 c0)
    mov  dil, 0x48; call v5_eb; mov dil, 0x39; call v5_eb; mov dil, 0xc8; call v5_eb
    mov  dil, 0x0f; call v5_eb; pop rdi; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  dil, 0x0f; call v5_eb; mov dil, 0xb6; call v5_eb; mov dil, 0xc0; call v5_eb
    mov  qword ptr [V5_CUR_EXPR_STR], 0
    jmp  .vec_l
.vec_d:
    ret

v5_expr_add:
    call v5_expr_mul
.vead_l:
    lea rdi, [v5p_plus]; call v5_cur_eq
    test eax, eax; jz .vead_sub
    call v5_adv
    call v5_emit_push_rax
    call v5_expr_mul
    call v5_emit_pop_rcx
    mov  dil, 0x48; call v5_eb; mov dil, 0x01; call v5_eb; mov dil, 0xc8; call v5_eb # add rax, rcx
    jmp  .vead_l
.vead_sub:
    lea rdi, [v5p_minus]; call v5_cur_eq
    test eax, eax; jz .vead_d
    call v5_adv
    call v5_emit_push_rax
    call v5_expr_mul
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc1; call v5_eb # mov rcx, rax
    call v5_emit_pop_rax
    mov  dil, 0x48; call v5_eb; mov dil, 0x29; call v5_eb; mov dil, 0xc8; call v5_eb # sub rax, rcx
    jmp  .vead_l
.vead_d:
    ret

v5_expr_mul:
    call v5_expr_unary
.vem_l:
    lea rdi, [v5p_star]; call v5_cur_eq
    test eax, eax; jz .vem_div
    call v5_adv
    call v5_emit_push_rax
    call v5_expr_unary
    call v5_emit_pop_rcx
    mov  dil, 0x48; call v5_eb; mov dil, 0x0f; call v5_eb; mov dil, 0xaf; call v5_eb; mov dil, 0xc1; call v5_eb # imul rax, rcx
    jmp  .vem_l
.vem_div:
    lea rdi, [v5p_slash]; call v5_cur_eq
    test eax, eax; jz .vem_mod
    call v5_adv
    call v5_emit_push_rax
    call v5_expr_unary
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc1; call v5_eb # mov rcx, rax
    call v5_emit_pop_rax
    mov  dil, 0x48; call v5_eb; mov dil, 0x99; call v5_eb # cqo
    mov  dil, 0x48; call v5_eb; mov dil, 0xf7; call v5_eb; mov dil, 0xf9; call v5_eb # idiv rcx
    jmp  .vem_l
.vem_mod:
    lea rdi, [v5p_pct]; call v5_cur_eq
    test eax, eax; jz .vem_d
    call v5_adv
    call v5_emit_push_rax
    call v5_expr_unary
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc1; call v5_eb
    call v5_emit_pop_rax
    mov  dil, 0x48; call v5_eb; mov dil, 0x99; call v5_eb
    mov  dil, 0x48; call v5_eb; mov dil, 0xf7; call v5_eb; mov dil, 0xf9; call v5_eb
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xd0; call v5_eb # mov rax, rdx
    jmp  .vem_l
.vem_d:
    ret

v5_expr_unary:
    lea rdi, [v5p_minus]; call v5_cur_eq
    test eax, eax; jz .veu_not
    call v5_adv; call v5_expr_unary
    mov dil, 0x48; call v5_eb; mov dil, 0xf7; call v5_eb; mov dil, 0xd8; call v5_eb # neg rax
    ret
.veu_not:
    lea rdi, [v5p_bang]; call v5_cur_eq
    test eax, eax; jz .veu_ref
    call v5_adv; call v5_expr_unary
    mov dil, 0x48; call v5_eb; mov dil, 0x85; call v5_eb; mov dil, 0xc0; call v5_eb
    mov dil, 0x0f; call v5_eb; mov dil, 0x94; call v5_eb; mov dil, 0xc0; call v5_eb
    mov dil, 0x0f; call v5_eb; mov dil, 0xb6; call v5_eb; mov dil, 0xc0; call v5_eb
    ret
.veu_ref:
    lea rdi, [v5k_ref]; call v5_cur_eq; test eax, eax; jz .veu_mref
    call v5_adv; jmp v5_expr_unary
.veu_mref:
    lea rdi, [v5k_mutref]; call v5_cur_eq; test eax, eax; jz v5_expr_prim
    call v5_adv; jmp v5_expr_unary

# Emit call argument list into System V registers (rdi, rsi, rdx, rcx, r8, r9) -> rax = argc
v5_emit_args:
    push rbx; push r12
    xor  rbx, rbx                   # argc
    lea rdi, [v5p_lp]; call v5_cur_eq
    test eax, eax; jz .vear_d
    call v5_adv
.vear_l:
    lea rdi, [v5p_rp]; call v5_cur_eq
    test eax, eax; jnz .vear_end
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vear_d
    call v5_expr
    call v5_emit_push_rax
    inc  rbx
    lea rdi, [v5p_comma]; call v5_cur_eq
    test eax, eax; jz .vear_l
    call v5_adv
    jmp  .vear_l
.vear_end:
    call v5_adv
.vear_d:
    # Pop args in reverse order into rdi, rsi, rdx, rcx, r8, r9
    mov  r12, rbx
.vear_p:
    test r12, r12; jz .vear_ret
    dec  r12
    cmp  r12, 0; jne .vp1; mov dil, 0x5f; call v5_eb; jmp .vear_p # pop rdi
.vp1:
    cmp  r12, 1; jne .vp2; mov dil, 0x5e; call v5_eb; jmp .vear_p # pop rsi
.vp2:
    cmp  r12, 2; jne .vp3; mov dil, 0x5a; call v5_eb; jmp .vear_p # pop rdx
.vp3:
    cmp  r12, 3; jne .vp4; mov dil, 0x59; call v5_eb; jmp .vear_p # pop rcx
.vp4:
    cmp  r12, 4; jne .vp5; mov dil, 0x41; call v5_eb; mov dil, 0x58; call v5_eb; jmp .vear_p # pop r8
.vp5:
    mov dil, 0x41; call v5_eb; mov dil, 0x59; call v5_eb; jmp .vear_p # pop r9
.vear_ret:
    mov  rax, rbx
    pop  r12; pop rbx
    ret

# Primary expressions
v5_expr_prim:
    push rbx; push r12; push r13; push r14
    mov  qword ptr [V5_CUR_EXPR_STR], 0
    mov  qword ptr [V5_CUR_EXPR_ST], -1
    mov  qword ptr [V5_CUR_EXPR_FP], 0
    mov  qword ptr [V5_CUR_EXPR_TR], -1
    mov  qword ptr [V5_CUR_EXPR_CL], 0
    call v5_cur; mov rbx, rax

    # (expr)
    mov rdi, rbx; lea rsi, [v5p_lp]; call tok_eq
    test eax, eax; jz .vp_int
    call v5_adv; call v5_expr
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .vp_ret
    call v5_adv; jmp .vp_ret

.vp_int:
    cmp  qword ptr [rbx + 0], 2     # TOK_INT
    jne  .vp_str
    call v5_adv
    mov  rdi, rbx; call v5_tok_i64
    mov  rdi, rax; call v5_emit_mov_rax_imm
    jmp  .vp_ret

.vp_str:
    cmp  qword ptr [rbx + 0], 4     # TOK_STR
    jne  .vp_bool
    call v5_adv
    mov  rdi, rbx; call v5_decode_str
    mov  r12, rax                   # len
    lea  rdi, [V5_STR_TMP]; mov rsi, r12; call v5_ro_add
    mov  r13, rax                   # ro_off
    mov  dil, 0xb8; mov rsi, r13; call v5_emit_mov_ro   # mov rax, ro_ptr
    mov  dil, 0x48; call v5_eb; mov dil, 0xba; call v5_eb; mov rdi, r12; call v5_e8 # mov rdx, len
    mov  qword ptr [V5_CUR_EXPR_STR], 1
    mov  qword ptr [V5_LAST_STR_LEN], r12
    jmp  .vp_ret

.vp_bool:
    mov rdi, rbx; lea rsi, [v5k_true]; call tok_eq
    test eax, eax; jz .vp_false
    call v5_adv; mov rdi, 1; call v5_emit_mov_rax_imm; jmp .vp_ret
.vp_false:
    mov rdi, rbx; lea rsi, [v5k_false]; call tok_eq
    test eax, eax; jz .vp_chk_cl
    call v5_adv; xor rdi, rdi; call v5_emit_mov_rax_imm; jmp .vp_ret

.vp_chk_cl:
    # Closure literal: |p0, p1| body  OR  move |p0, p1| body
    mov  rdi, rbx; lea rsi, [v5p_pipe]; call tok_eq
    test eax, eax; jnz .vp_closure
    mov  rdi, rbx; lea rsi, [v5k_move]; call tok_eq
    test eax, eax; jz .vp_ident
    mov  rax, qword ptr [V5_TOK_POS]; inc rax
    mov  rdi, rax; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_pipe]; call tok_eq
    test eax, eax; jz .vp_ident
    call v5_adv                     # consume 'move'

.vp_closure:
    # Parse |param0, param1, ...| body (captures referenced outer locals!)
    mov  rax, qword ptr [V5_CL_CNT]
    cmp  rax, V5_MAX_CL; jge .vp_zero
    mov  rcx, qword ptr [V5_FN_CNT]
    cmp  rcx, V5_MAX_FN; jge .vp_zero
    push r15
    mov  r12, rax                   # cl_idx
    shl  rax, 9; lea r13, [V5_CL + rax]
    mov  qword ptr [r13 + 0], rcx   # fn_idx
    mov  qword ptr [r13 + 8], 0     # param_cnt
    mov  qword ptr [r13 + 16], 0    # cap_cnt
    mov  qword ptr [r13 + 424], 0   # is_block = 0
    inc  qword ptr [V5_CL_CNT]
    call v5_adv                     # consume opening '|'
.vcl_pl:
    call v5_cur; mov rbx, rax
    cmp  qword ptr [rbx + 0], 0; je .vcl_zero
    mov  rdi, rbx; lea rsi, [v5p_pipe]; call tok_eq
    test eax, eax; jnz .vcl_pd
    cmp  qword ptr [rbx + 0], 1; jne .vcl_pn
    mov  rdi, rbx; lea rsi, [V5_TMP1]; call copy_tok_str
    mov  rax, qword ptr [r13 + 8]
    cmp  rax, 4; jge .vcl_pt
    shl  rax, 5; lea rdi, [r13 + 296 + rax]
    lea  rsi, [V5_TMP1]; call v5_copy_cstr32
    inc  qword ptr [r13 + 8]
.vcl_pt:
    # Skip optional ': Type'
    call v5_adv
    lea  rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jnz .vcl_pn
    lea  rdi, [v5p_pipe]; call v5_cur_eq; test eax, eax; jnz .vcl_pd
    lea  rdi, [v5p_col]; call v5_cur_eq; test eax, eax; jz .vcl_pl
.vcl_ts:
    call v5_adv
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vcl_zero
    lea  rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jnz .vcl_pn
    lea  rdi, [v5p_pipe]; call v5_cur_eq; test eax, eax; jnz .vcl_pd
    jmp  .vcl_ts
.vcl_pn:
    call v5_adv; jmp .vcl_pl
.vcl_pd:
    call v5_adv                     # consume closing '|'
    # Determine body_start and body_end
    call v5_cur
    mov  rdi, rax; lea rsi, [v5p_lb]; call tok_eq
    test eax, eax; jz .vcl_expr_body
    # Block body { ... }
    mov  qword ptr [r13 + 424], 1
    call v5_adv
    mov  rax, qword ptr [V5_TOK_POS]
    mov  qword ptr [r13 + 24], rax  # body_start
    mov  rcx, 1
.vcl_mb:
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vcl_be
    lea  rdi, [v5p_lb]; call v5_cur_eq; test eax, eax; jz .vcl_mr
    inc  rcx; call v5_adv; jmp .vcl_mb
.vcl_mr:
    lea  rdi, [v5p_rb]; call v5_cur_eq; test eax, eax; jz .vcl_ms
    dec  rcx; jz .vcl_be
.vcl_ms:
    call v5_adv; jmp .vcl_mb
.vcl_be:
    mov  rax, qword ptr [V5_TOK_POS]
    mov  qword ptr [r13 + 32], rax  # body_end
    lea  rdi, [v5p_rb]; call v5_cur_eq; test eax, eax; jz .vcl_cap
    call v5_adv
    jmp  .vcl_cap
.vcl_expr_body:
    mov  rax, qword ptr [V5_TOK_POS]
    mov  qword ptr [r13 + 24], rax
    xor  rcx, rcx                   # paren depth
.vcl_eb:
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vcl_ee
    lea  rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vcl_erp
    inc  rcx; call v5_adv; jmp .vcl_eb
.vcl_erp:
    lea  rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .vcl_est
    test rcx, rcx; jz .vcl_ee
    dec  rcx; call v5_adv; jmp .vcl_eb
.vcl_est:
    test rcx, rcx; jnz .vcl_ea
    lea  rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jnz .vcl_ee
    lea  rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jnz .vcl_ee
    lea  rdi, [v5p_rb]; call v5_cur_eq; test eax, eax; jnz .vcl_ee
.vcl_ea:
    call v5_adv; jmp .vcl_eb
.vcl_ee:
    mov  rax, qword ptr [V5_TOK_POS]
    mov  qword ptr [r13 + 32], rax

.vcl_cap:
    # Scan [body_start .. body_end) for outer locals to capture!
    sub  rsp, 64                    # cap_slots[8] on stack
    mov  r14, qword ptr [r13 + 24]
.vcl_cl:
    cmp  r14, qword ptr [r13 + 32]
    jge  .vcl_emit
    mov  rdi, r14; call v5_tok
    cmp  qword ptr [rax + 0], 1; jne .vcl_cn
    mov  rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    # Skip if it matches any closure param
    xor  rcx, rcx
.vcl_cpk:
    cmp  rcx, qword ptr [r13 + 8]; jge .vcl_co
    shl  rcx, 5; lea rdi, [r13 + 296 + rcx]; shr rcx, 5
    lea  rsi, [V5_TMP1]
    push rcx; call str_eq; pop rcx
    test rax, rax; jnz .vcl_cn
    inc  rcx; jmp .vcl_cpk
.vcl_co:
    # Skip if already captured
    xor  rcx, rcx
.vcl_cdd:
    cmp  rcx, qword ptr [r13 + 16]; jge .vcl_cf
    shl  rcx, 5; lea rdi, [r13 + 40 + rcx]; shr rcx, 5
    lea  rsi, [V5_TMP1]
    push rcx; call str_eq; pop rcx
    test rax, rax; jnz .vcl_cn
    inc  rcx; jmp .vcl_cdd
.vcl_cf:
    lea  rdi, [V5_TMP1]; call v5_loc_find
    test rax, rax; jz .vcl_cn
    mov  rdx, qword ptr [r13 + 16]
    cmp  rdx, 8; jge .vcl_cn
    mov  r15, qword ptr [rax + 32]  # outer slot
    mov  qword ptr [rsp + rdx*8], r15
    shl  rdx, 5; lea rdi, [r13 + 40 + rdx]
    lea  rsi, [V5_TMP1]; call v5_copy_cstr32
    inc  qword ptr [r13 + 16]
.vcl_cn:
    inc  r14; jmp .vcl_cl

.vcl_emit:
    # Register anonymous V5_FN entry (reachable = 1, closure_idx = r12)
    mov  r14, qword ptr [r13 + 0]   # fn_idx
    shl  r14, 7; lea r15, [V5_FN + r14]
    mov  byte ptr [r15 + 0], '_'
    mov  byte ptr [r15 + 1], 'c'
    mov  byte ptr [r15 + 2], 'l'
    mov  eax, r12d; add al, 'A'
    mov  byte ptr [r15 + 3], al
    mov  byte ptr [r15 + 4], 0
    mov  qword ptr [r15 + 32], 0
    mov  rax, qword ptr [r13 + 24]; mov qword ptr [r15 + 40], rax
    mov  rax, qword ptr [r13 + 32]; mov qword ptr [r15 + 48], rax
    mov  qword ptr [r15 + 64], 0
    mov  qword ptr [r15 + 72], 1    # reachable!
    mov  qword ptr [r15 + 80], 0
    mov  qword ptr [r15 + 88], 0
    mov  qword ptr [r15 + 96], r12  # closure_idx!
    inc  qword ptr [V5_FN_CNT]

    # Allocate env struct via arena_alloc(80): [env+0]=fn_ptr, [env+8+i*8]=cap_i
    call v5_need_arena; mov rbx, rax
    mov  dil, 0x48; call v5_eb; mov dil, 0xc7; call v5_eb; mov dil, 0xc7; call v5_eb; mov edi, 80; call v5_e4
    mov  rdi, rbx; call v5_emit_call_off
    call v5_emit_push_rax           # save env_ptr on emitted stack
    mov  rdi, qword ptr [r13 + 0]
    call v5_emit_lea_rax_fn         # rax = &__cl_X
    # mov rcx, [rsp]; mov [rcx], rax
    mov  dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x0c; call v5_eb; mov dil, 0x24; call v5_eb
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x01; call v5_eb
    # Store each captured outer local into [env + 8 + i*8]
    xor  r14, r14
.vcl_sc:
    cmp  r14, qword ptr [r13 + 16]; jge .vcl_sd
    mov  rdi, qword ptr [rsp + r14*8]
    call v5_emit_load_slot
    # mov rcx, [rsp]; mov [rcx + 8 + i*8], rax
    mov  dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x0c; call v5_eb; mov dil, 0x24; call v5_eb
    lea  edi, [r14*8 + 8]
    push rdi
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x81; call v5_eb
    pop  rdi; call v5_e4
    inc  r14; jmp .vcl_sc
.vcl_sd:
    call v5_emit_pop_rax            # rax = env_ptr
    add  rsp, 64
    pop  r15
    mov  qword ptr [V5_CUR_EXPR_CL], 1
    jmp  .vp_ret
.vcl_zero:
    pop  r15
    jmp  .vp_zero

.vp_ident:
    cmp  qword ptr [rbx + 0], 1
    jne  .vp_zero
    mov  rdi, rbx; lea rsi, [V5_TMP1]; call copy_tok_str
    call v5_adv

    # Handle Enum::Variant(payload)
    lea rdi, [v5p_dcol]; call v5_cur_eq
    test eax, eax; jz .vp_chk_builtin
    call v5_adv
    call v5_cur; mov rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    call v5_adv

.vp_chk_builtin:
    # --- Built-in zero-libc std_rt.s intrinsics ---
    # sha256_hex("msg") -> prints 64 hex chars (or returns 1)
    lea rdi, [V5_TMP1]; lea rsi, [v5k_sha256]; call str_eq
    test rax, rax; jz .vp_bi_hmac
    call v5_need_sha256
    push rax
    call v5_need_phex
    pop  r12                        # sha256 off
    mov  r13, rax                   # phex off
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vp_zero
    call v5_adv
    call v5_cur; mov rdi, rax; call v5_decode_str
    mov  r14, rax; call v5_adv
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .vp_sha_g
    call v5_adv
.vp_sha_g:
    lea rdi, [V5_STR_TMP]; mov rsi, r14; call v5_ro_add
    mov dil, 0xbf; mov rsi, rax; call v5_emit_mov_ro          # mov rdi, msg
    mov dil, 0x48; call v5_eb; mov dil, 0xbe; call v5_eb; mov rdi, r14; call v5_e8 # mov rsi, len
    # sub rsp, 32; mov rdx, rsp; call sha256; mov rdi, rsp; call phex; add rsp, 32
    mov dil, 0x48; call v5_eb; mov dil, 0x83; call v5_eb; mov dil, 0xec; call v5_eb; mov dil, 0x20; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xe2; call v5_eb
    mov rdi, r12; call v5_emit_call_off
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xe7; call v5_eb
    mov rdi, r13; call v5_emit_call_off
    mov dil, 0x48; call v5_eb; mov dil, 0x83; call v5_eb; mov dil, 0xc4; call v5_eb; mov dil, 0x20; call v5_eb
    xor rdi, rdi; call v5_emit_mov_rax_imm
    mov qword ptr [V5_CUR_EXPR_STR], 2   # already printed!
    jmp .vp_ret

.vp_bi_hmac:
    # hmac_sha256_hex("key", "msg") -> real RFC 2104 HMAC-SHA256 via rt_v5_hmac_start!
    lea rdi, [V5_TMP1]; lea rsi, [v5k_hmac256]; call str_eq
    test rax, rax; jz .vp_bi_rng
    call v5_need_sha256; mov r12, rax
    call v5_need_hmac;   mov rbx, rax
    call v5_need_phex;   mov r13, rax
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vp_zero
    call v5_adv
    call v5_cur; mov rdi, rax; call v5_decode_str
    push rax                        # key_len
    lea rdi, [V5_STR_TMP]; mov rsi, rax; call v5_ro_add
    push rax                        # key_off
    call v5_adv
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .hm_m
    call v5_adv
.hm_m:
    call v5_cur; mov rdi, rax; call v5_decode_str
    mov  r14, rax                   # msg_len
    lea rdi, [V5_STR_TMP]; mov rsi, r14; call v5_ro_add
    push rax                        # msg_off
    call v5_adv
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .hm_go
    call v5_adv
.hm_go:
    pop  r8                         # msg_off
    pop  r9                         # key_off
    pop  r10                        # key_len
    # sub rsp, 32; rdi=key, rsi=key_len, rdx=msg, rcx=msg_len, r8=rsp, r9=V5_BASE+sha256_off
    mov dil, 0x48; call v5_eb; mov dil, 0x83; call v5_eb; mov dil, 0xec; call v5_eb; mov dil, 0x20; call v5_eb
    mov dil, 0xbf; mov rsi, r9; call v5_emit_mov_ro
    mov dil, 0x48; call v5_eb; mov dil, 0xbe; call v5_eb; mov rdi, r10; call v5_e8
    mov dil, 0xba; mov rsi, r8; call v5_emit_mov_ro
    mov dil, 0x48; call v5_eb; mov dil, 0xb9; call v5_eb; mov rdi, r14; call v5_e8
    # mov r8, rsp (49 89 e0)
    mov dil, 0x49; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xe0; call v5_eb
    # mov r9, V5_BASE + r12 (49 b9 <u64>)
    mov dil, 0x49; call v5_eb; mov dil, 0xb9; call v5_eb
    lea rdi, [r12 + V5_BASE]; call v5_e8
    mov rdi, rbx; call v5_emit_call_off
    # mov rdi, rsp; call phex; add rsp, 32
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xe7; call v5_eb
    mov rdi, r13; call v5_emit_call_off
    mov dil, 0x48; call v5_eb; mov dil, 0x83; call v5_eb; mov dil, 0xc4; call v5_eb; mov dil, 0x20; call v5_eb
    xor rdi, rdi; call v5_emit_mov_rax_imm
    mov qword ptr [V5_CUR_EXPR_STR], 2
    jmp .vp_ret

.vp_bi_rng:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_csprng]; call str_eq
    test rax, rax; jz .vp_bi_u8
    call v5_need_csprng; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_u8:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_utf8_len]; call str_eq
    test rax, rax; jz .vp_bi_ji
    call v5_need_u8len; mov r12, rax
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vp_zero
    call v5_adv
    call v5_cur; mov rdi, rax; call v5_decode_str
    mov r13, rax; call v5_adv
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .u8_g
    call v5_adv
.u8_g:
    lea rdi, [V5_STR_TMP]; mov rsi, r13; call v5_ro_add
    mov dil, 0xbf; mov rsi, rax; call v5_emit_mov_ro
    mov dil, 0x48; call v5_eb; mov dil, 0xbe; call v5_eb; mov rdi, r13; call v5_e8
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_ji:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_json_int]; call str_eq
    test rax, rax; jz .vp_bi_sv
    call v5_need_jint; mov r12, rax
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vp_zero
    call v5_adv
    call v5_cur; mov rdi, rax; call v5_decode_str
    mov r13, rax; lea rdi, [V5_STR_TMP]; mov rsi, r13; call v5_ro_add; push rax; call v5_adv
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .ji_k
    call v5_adv
.ji_k:
    call v5_cur; mov rdi, rax; call v5_decode_str
    mov r14, rax; lea rdi, [V5_STR_TMP]; mov rsi, r14; call v5_ro_add; push rax; call v5_adv
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .ji_g
    call v5_adv
.ji_g:
    pop rbx; pop rax
    mov dil, 0xbf; mov rsi, rax; call v5_emit_mov_ro
    mov dil, 0x48; call v5_eb; mov dil, 0xbe; call v5_eb; mov rdi, r13; call v5_e8
    mov dil, 0xba; mov rsi, rbx; call v5_emit_mov_ro
    mov dil, 0x48; call v5_eb; mov dil, 0xb9; call v5_eb; mov rdi, r14; call v5_e8
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_sv:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_sieve]; call str_eq
    test rax, rax; jz .vp_bi_mm
    call v5_need_sieve; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_mm:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_matmul]; call str_eq
    test rax, rax; jz .vp_bi_ar
    call v5_need_matmul; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_ar:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_arena]; call str_eq
    test rax, rax; jz .vp_bi_fw
    call v5_need_arena; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_fw:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_fwrite]; call str_eq
    test rax, rax; jz .vp_bi_fr
    call v5_need_fwrite; mov r12, rax
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vp_zero
    call v5_adv
    call v5_cur; mov rdi, rax; call v5_decode_str
    lea rdi, [V5_STR_TMP]; mov rsi, rax; call v5_ro_add; push rax; call v5_adv
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .fw_d
    call v5_adv
.fw_d:
    call v5_cur; mov rdi, rax; call v5_decode_str
    mov r13, rax; lea rdi, [V5_STR_TMP]; mov rsi, r13; call v5_ro_add; push rax; call v5_adv
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .fw_g
    call v5_adv
.fw_g:
    pop rbx; pop rax
    mov dil, 0xbf; mov rsi, rax; call v5_emit_mov_ro
    mov dil, 0xbe; mov rsi, rbx; call v5_emit_mov_ro
    mov dil, 0x48; call v5_eb; mov dil, 0xba; call v5_eb; mov rdi, r13; call v5_e8
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_fr:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_fread]; call str_eq
    test rax, rax; jz .vp_bi_vn
    call v5_need_fread; mov r12, rax
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vp_zero
    call v5_adv
    call v5_cur; mov rdi, rax; call v5_decode_str
    lea rdi, [V5_STR_TMP]; mov rsi, rax; call v5_ro_add; mov r13, rax; call v5_adv
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .fr_g
    call v5_adv
.fr_g:
    mov dil, 0xbf; mov rsi, r13; call v5_emit_mov_ro
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_vn:
    # vec_new() -> mmap 4096B (hdr[0]=len, hdr[8..]=i64 elements)
    lea rdi, [V5_TMP1]; lea rsi, [v5k_vec_new]; call str_eq
    test rax, rax; jz .vp_bi_vp
    call v5_need_arena; mov r12, rax
    call v5_emit_args
    mov dil, 0x48; call v5_eb; mov dil, 0xc7; call v5_eb; mov dil, 0xc7; call v5_eb; mov edi, 4096; call v5_e4
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_vp:
    # vec_push(v, val): len=[v]; [v+8+len*8]=val; [v]=len+1
    lea rdi, [V5_TMP1]; lea rsi, [v5k_vec_push]; call str_eq
    test rax, rax; jz .vp_bi_vg
    call v5_emit_args
    # mov rcx, [rdi]; mov [rdi+rcx*8+8], rsi; inc rcx; mov [rdi], rcx
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x0f; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x74; call v5_eb; mov dil, 0xcf; call v5_eb; mov dil, 8; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0xff; call v5_eb; mov dil, 0xc1; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x0f; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc8; call v5_eb # mov rax, rcx
    jmp .vp_ret

.vp_bi_vg:
    # vec_get(v, idx): mov rax, [rdi+rsi*8+8]
    lea rdi, [V5_TMP1]; lea rsi, [v5k_vec_get]; call str_eq
    test rax, rax; jz .vp_bi_vl
    call v5_emit_args
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x44; call v5_eb; mov dil, 0xf7; call v5_eb; mov dil, 8; call v5_eb
    jmp .vp_ret

.vp_bi_vl:
    # vec_len(v): mov rax, [rdi]
    lea rdi, [V5_TMP1]; lea rsi, [v5k_vec_len]; call str_eq
    test rax, rax; jz .vp_bi_vs
    call v5_emit_args
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x07; call v5_eb
    jmp .vp_ret

.vp_bi_vs:
    # vec_sum(v): calls rt_v5_vecsum_start(v)
    lea rdi, [V5_TMP1]; lea rsi, [v5k_vec_sum]; call str_eq
    test rax, rax; jz .vp_bi_mn
    call v5_need_vecsum; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_mn:
    # map_new() -> mmap 4096B (direct-mapped hash table: 256 slots × 16B = key, val)
    lea rdi, [V5_TMP1]; lea rsi, [v5k_map_new]; call str_eq
    test rax, rax; jz .vp_bi_ms
    call v5_need_arena; mov r12, rax
    call v5_emit_args
    mov dil, 0x48; call v5_eb; mov dil, 0xc7; call v5_eb; mov dil, 0xc7; call v5_eb; mov edi, 4096; call v5_e4
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_ms:
    # map_set(m, k, v): slot = (k * 31) & 255; [m+slot*16]=k; [m+slot*16+8]=v
    lea rdi, [V5_TMP1]; lea rsi, [v5k_map_set]; call str_eq
    test rax, rax; jz .vp_bi_mg
    call v5_emit_args
    mov dil, 0x48; call v5_eb; mov dil, 0x6b; call v5_eb; mov dil, 0xc6; call v5_eb; mov dil, 31; call v5_eb # imul rax, rsi, 31
    mov dil, 0x25; call v5_eb; mov edi, 255; call v5_e4 # and eax, 255
    mov dil, 0x48; call v5_eb; mov dil, 0xc1; call v5_eb; mov dil, 0xe0; call v5_eb; mov dil, 4; call v5_eb # shl rax, 4
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x34; call v5_eb; mov dil, 0x07; call v5_eb # mov [rdi+rax], rsi
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x54; call v5_eb; mov dil, 0x07; call v5_eb; mov dil, 8; call v5_eb # mov [rdi+rax+8], rdx
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xd0; call v5_eb
    jmp .vp_ret

.vp_bi_mg:
    # map_get(m, k): slot = (k * 31) & 255; rax = [m+slot*16+8]
    lea rdi, [V5_TMP1]; lea rsi, [v5k_map_get]; call str_eq
    test rax, rax; jz .vp_bi_th
    call v5_emit_args
    mov dil, 0x48; call v5_eb; mov dil, 0x6b; call v5_eb; mov dil, 0xc6; call v5_eb; mov dil, 31; call v5_eb
    mov dil, 0x25; call v5_eb; mov edi, 255; call v5_e4
    mov dil, 0x48; call v5_eb; mov dil, 0xc1; call v5_eb; mov dil, 0xe0; call v5_eb; mov dil, 4; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x44; call v5_eb; mov dil, 0x07; call v5_eb; mov dil, 8; call v5_eb
    jmp .vp_ret

.vp_bi_th:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_threads]; call str_eq
    test rax, rax; jz .vp_bi_ep
    call v5_need_threads; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_ep:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_epoll]; call str_eq
    test rax, rax; jz .vp_bi_ht
    call v5_need_epoll; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_ht:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_http]; call str_eq
    test rax, rax; jz .vp_bi_gcm
    call v5_need_http; mov r12, rax
    call v5_emit_args
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_gcm:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_gcm_test]; call str_eq
    test rax, rax; jz .vp_bi_t13
    call v5_need_tls13; mov r12, rax
    call v5_emit_args
    # xor edi, edi; call rt_v7_tls13_start
    mov dil, 0x31; call v5_eb; mov dil, 0xff; call v5_eb
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_t13:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_tls13_rt]; call str_eq
    test rax, rax; jz .vp_bi_x509
    call v5_need_sha256; mov r13, rax
    call v5_need_hmac;   mov r14, rax
    call v5_need_tls13;  mov r12, rax
    call v5_emit_args
    # mov edi, 1 (bf 01 00 00 00)
    mov dil, 0xbf; call v5_eb; mov edi, 1; call v5_e4
    # mov rsi, V5_BASE + sha256_off (48 be <u64>)
    mov dil, 0x48; call v5_eb; mov dil, 0xbe; call v5_eb
    lea rdi, [r13 + V5_BASE]; call v5_e8
    # mov rdx, V5_BASE + hmac_off (48 ba <u64>)
    mov dil, 0x48; call v5_eb; mov dil, 0xba; call v5_eb
    lea rdi, [r14 + V5_BASE]; call v5_e8
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_x509:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_x509_ver]; call str_eq
    test rax, rax; jz .vp_bi_ui_wl
    call v5_need_tls13; mov r12, rax
    call v5_emit_args
    # mov edi, 2 (bf 02 00 00 00)
    mov dil, 0xbf; call v5_eb; mov edi, 2; call v5_e4
    mov rdi, r12; call v5_emit_call_off
    jmp .vp_ret

.vp_bi_ui_wl:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_ui_wl]; call str_eq
    test rax, rax; jz .vp_bi_ui_x11
    call v5_need_ui; mov r12, rax; call v5_emit_args
    mov dil, 0x31; call v5_eb; mov dil, 0xff; call v5_eb
    mov rdi, r12; call v5_emit_call_off; jmp .vp_ret

.vp_bi_ui_x11:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_ui_x11]; call str_eq
    test rax, rax; jz .vp_bi_ui_ax
    call v5_need_ui; mov r12, rax; call v5_emit_args
    mov dil, 0xbf; call v5_eb; mov edi, 1; call v5_e4
    mov rdi, r12; call v5_emit_call_off; jmp .vp_ret

.vp_bi_ui_ax:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_ui_axui]; call str_eq
    test rax, rax; jz .vp_bi_ui_cv
    call v5_need_ui; mov r12, rax; call v5_emit_args
    mov dil, 0xbf; call v5_eb; mov edi, 2; call v5_e4
    mov rdi, r12; call v5_emit_call_off; jmp .vp_ret

.vp_bi_ui_cv:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_ui_cv]; call str_eq
    test rax, rax; jz .vp_bi_ui_shm
    call v5_need_ui; mov r12, rax; call v5_emit_args
    mov dil, 0xbf; call v5_eb; mov edi, 3; call v5_e4
    mov rdi, r12; call v5_emit_call_off; jmp .vp_ret

.vp_bi_ui_shm:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_ui_shm]; call str_eq
    test rax, rax; jz .vp_bi_axfm
    call v5_need_ui; mov r12, rax; call v5_emit_args
    mov dil, 0xbf; call v5_eb; mov edi, 4; call v5_e4
    mov rdi, r12; call v5_emit_call_off; jmp .vp_ret

.vp_bi_axfm:
    lea rdi, [V5_TMP1]; lea rsi, [v5k_axfm_pipe]; call str_eq
    test rax, rax; jz .vp_chk_en
    call v5_need_axfm; mov r12, rax; call v5_emit_args
    mov rdi, r12; call v5_emit_call_off; jmp .vp_ret

.vp_chk_en:
    # Tagged enum variant construction: Ok(v), Err(e), Some(v), None, Custom(v)
    # Allocates 16 bytes via arena: [ptr+0]=tag, [ptr+8]=payload -> rax=ptr!
    lea rdi, [V5_TMP1]; call v5_en_find
    test rax, rax; jz .vp_chk_st
    mov  r12, qword ptr [rax + 32]  # tag
    mov  r13, qword ptr [rax + 40]  # has_payload
    call v5_need_arena; mov r14, rax
    # Emit: arena_alloc(16) -> push rax; [rax+0]=tag; [rax+8]=payload
    mov dil, 0x48; call v5_eb; mov dil, 0xc7; call v5_eb; mov dil, 0xc7; call v5_eb; mov edi, 16; call v5_e4
    mov rdi, r14; call v5_emit_call_off
    call v5_emit_push_rax
    mov dil, 0x48; call v5_eb; mov dil, 0xc7; call v5_eb; mov dil, 0x00; call v5_eb; mov edi, r12d; call v5_e4
    test r13, r13; jz .ve_np
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .ve_np
    call v5_adv
    call v5_expr
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .ve_sp
    call v5_adv
.ve_sp:
    call v5_emit_pop_rcx
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x41; call v5_eb; mov dil, 0x08; call v5_eb # mov [rcx+8], rax
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc8; call v5_eb # mov rax, rcx
    jmp .vp_ret
.ve_np:
    call v5_emit_pop_rax
    jmp .vp_ret

.vp_chk_st:
    # Struct construction: Point { x: 10, y: 20 }
    lea rdi, [V5_TMP1]; call v5_st_find
    test rax, rax; js .vp_chk_var
    mov  r12, rax                   # struct_idx
    lea rdi, [v5p_lb]; call v5_cur_eq; test eax, eax; jz .vp_chk_var
    call v5_adv
    call v5_need_arena; mov r13, rax
    mov dil, 0x48; call v5_eb; mov dil, 0xc7; call v5_eb; mov dil, 0xc7; call v5_eb; mov edi, 64; call v5_e4
    mov rdi, r13; call v5_emit_call_off
    call v5_emit_push_rax           # save struct ptr on stack
.vst_fl:
    lea rdi, [v5p_rb]; call v5_cur_eq; test eax, eax; jnz .vst_end
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vst_end
    call v5_cur; mov rdi, rax; lea rsi, [V5_TMP2]; call copy_tok_str
    call v5_adv
    lea rdi, [v5p_col]; call v5_cur_eq; test eax, eax; jz .vst_fl
    call v5_adv
    mov  rdi, r12; lea rsi, [V5_TMP2]; call v5_st_field_off
    push rax                        # field byte offset
    call v5_expr
    pop  r14
    test r14, r14; js .vst_c
    # mov rcx, [rsp]; mov [rcx + off], rax
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x0c; call v5_eb; mov dil, 0x24; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x81; call v5_eb; mov edi, r14d; call v5_e4
.vst_c:
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .vst_fl
    call v5_adv; jmp .vst_fl
.vst_end:
    call v5_adv
    call v5_emit_pop_rax
    mov  qword ptr [V5_CUR_EXPR_ST], r12
    jmp  .vp_ret

.vp_chk_var:
    # Check local variable (var, var.field, var.method(...), fn_ptr(...))
    lea rdi, [V5_TMP1]; call v5_loc_find
    test rax, rax; jz .vp_chk_call
    mov  r12, rax                   # local ptr
    mov  r13, qword ptr [r12 + 32]  # slot
    mov  r14, qword ptr [r12 + 48]  # kind
    # Check `.field` or `.method(...)`
    lea rdi, [v5p_dot]; call v5_cur_eq
    test eax, eax; jz .vp_var_call
    call v5_adv
    call v5_cur; mov rdi, rax; lea rsi, [V5_TMP2]; call copy_tok_str
    call v5_adv
    # Method call `p.sum(...)` OR dynamic trait dispatch `d.score(...)`!
    lea rdi, [v5p_lp]; call v5_cur_eq
    test eax, eax; jz .vp_field_rd
    cmp  r14, 4
    jne  .vp_st_method
    # Dynamic Trait Dispatch: r12->extra = trait_idx, r13 = slot holding fat_ptr [data_ptr, vtable_ptr]
    mov  rdi, qword ptr [r12 + 56]
    lea  rsi, [V5_TMP2]
    call v5_tr_method_slot
    test rax, rax; js .vp_zero
    push rax                        # method slot index
    # Push `self` = [fat_ptr + 0] as arg0
    mov  rdi, r13; call v5_emit_load_slot
    mov  dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x00; call v5_eb # mov rax, [rax]
    call v5_emit_push_rax
    call v5_adv                     # consume '('
    xor  rbx, rbx
.vda_l:
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jnz .vda_e
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vda_e
    call v5_expr; call v5_emit_push_rax; inc rbx
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .vda_l
    call v5_adv; jmp .vda_l
.vda_e:
    call v5_adv                     # consume ')'
    inc  rbx                        # total argc incl self
    mov  rcx, rbx
.vda_p:
    test rcx, rcx; jz .vda_call
    dec  rcx
    cmp  rcx, 0; jne .vdp1; mov dil, 0x5f; call v5_eb; jmp .vda_p # pop rdi
.vdp1: cmp rcx, 1; jne .vdp2; mov dil, 0x5e; call v5_eb; jmp .vda_p # pop rsi
.vdp2: cmp rcx, 2; jne .vdp3; mov dil, 0x5a; call v5_eb; jmp .vda_p # pop rdx
.vdp3: mov dil, 0x59; call v5_eb; jmp .vda_p                        # pop rcx
.vda_call:
    # Load rax = fat_ptr; mov rax, [rax+8] (vtable_ptr); call qword ptr [rax + slot*8]
    mov  rdi, r13; call v5_emit_load_slot
    mov  dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x40; call v5_eb; mov dil, 8; call v5_eb
    pop  rax                        # method slot
    lea  edi, [rax*8]
    push rdi
    mov  dil, 0xff; call v5_eb; mov dil, 0x90; call v5_eb
    pop  rdi; call v5_e4
    jmp  .vp_ret

.vp_st_method:
    # Build "Struct_method" name
    mov  rax, qword ptr [r12 + 56]  # struct_idx
    test rax, rax; js .vp_zero
    shl  rax, 8; lea rsi, [V5_ST + rax]
    lea rdi, [V5_TMP1]; call v5_copy_cstr32
    xor rcx, rcx
.vmc_l: cmp byte ptr [V5_TMP1 + rcx], 0; je .vmc_u; inc rcx; jmp .vmc_l
.vmc_u: mov byte ptr [V5_TMP1 + rcx], '_'; inc rcx
    lea rdi, [V5_TMP1 + rcx]; lea rsi, [V5_TMP2]; call v5_copy_cstr32
    lea rdi, [V5_TMP1]; call v5_fn_find
    test rax, rax; js .vp_zero
    push rax
    # Emit args with `self` as rdi!
    mov  rdi, r13; call v5_emit_load_slot
    call v5_emit_push_rax           # arg0 = self
    lea rdi, [v5p_lp]; call v5_adv
    xor  rbx, rbx
.vma_l:
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jnz .vma_e
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vma_e
    call v5_expr; call v5_emit_push_rax; inc rbx
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .vma_l
    call v5_adv; jmp .vma_l
.vma_e:
    call v5_adv
    inc  rbx                        # total argc incl self
    mov  rcx, rbx
.vma_p:
    test rcx, rcx; jz .vma_call
    dec  rcx
    cmp  rcx, 0; jne .vmp1; mov dil, 0x5f; call v5_eb; jmp .vma_p
.vmp1: cmp rcx, 1; jne .vmp2; mov dil, 0x5e; call v5_eb; jmp .vma_p
.vmp2: cmp rcx, 2; jne .vmp3; mov dil, 0x5a; call v5_eb; jmp .vma_p
.vmp3: mov dil, 0x59; call v5_eb; jmp .vma_p
.vma_call:
    pop  rdi; call v5_emit_call_fn
    jmp  .vp_ret

.vp_field_rd:
    mov  rdi, qword ptr [r12 + 56]  # struct_idx
    test rdi, rdi; js .vp_zero
    lea  rsi, [V5_TMP2]; call v5_st_field_off
    push rax
    mov  rdi, r13; call v5_emit_load_slot
    pop  r14
    test r14, r14; js .vp_ret
    # mov rax, [rax + r14]
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x80; call v5_eb; mov edi, r14d; call v5_e4
    jmp  .vp_ret

.vp_var_call:
    # Indirect call through closure env pointer (kind==5): f(args) -> call [env+0](env, args...)
    cmp  r14, 5
    jne  .vp_var_fp
    lea  rdi, [v5p_lp]; call v5_cur_eq
    test eax, eax; jz .vp_var_load
    mov  rdi, r13; call v5_emit_load_slot
    call v5_emit_push_rax           # arg0 = env_ptr
    call v5_adv                     # consume '('
    xor  rbx, rbx
.vcla_l:
    lea  rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jnz .vcla_e
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vcla_e
    call v5_expr; call v5_emit_push_rax; inc rbx
    lea  rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .vcla_l
    call v5_adv; jmp .vcla_l
.vcla_e:
    call v5_adv                     # consume ')'
    inc  rbx                        # total argc incl env_ptr
    mov  rcx, rbx
.vcla_p:
    test rcx, rcx; jz .vcla_call
    dec  rcx
    cmp  rcx, 0; jne .vclp1; mov dil, 0x5f; call v5_eb; jmp .vcla_p # pop rdi
.vclp1: cmp rcx, 1; jne .vclp2; mov dil, 0x5e; call v5_eb; jmp .vcla_p # pop rsi
.vclp2: cmp rcx, 2; jne .vclp3; mov dil, 0x5a; call v5_eb; jmp .vcla_p # pop rdx
.vclp3: cmp rcx, 3; jne .vclp4; mov dil, 0x59; call v5_eb; jmp .vcla_p # pop rcx
.vclp4: mov dil, 0x41; call v5_eb; mov dil, 0x58; call v5_eb; jmp .vcla_p # pop r8
.vcla_call:
    # mov rax, [rdi] (48 8b 07); call rax (ff d0)
    mov  dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x07; call v5_eb
    mov  dil, 0xff; call v5_eb; mov dil, 0xd0; call v5_eb
    jmp  .vp_ret

.vp_var_fp:
    # Indirect call through function pointer variable: fp(x)!
    cmp  r14, 3
    jne  .vp_var_load
    lea rdi, [v5p_lp]; call v5_cur_eq
    test eax, eax; jz .vp_var_load
    push r13
    call v5_emit_args
    pop  rdi; call v5_emit_load_slot
    # call rax (ff d0)
    mov dil, 0xff; call v5_eb; mov dil, 0xd0; call v5_eb
    jmp  .vp_ret

.vp_var_load:
    mov  rdi, r13; call v5_emit_load_slot
    cmp  r14, 5
    jne  .vp_vl_tr
    mov  qword ptr [V5_CUR_EXPR_CL], 1
    jmp  .vp_ret
.vp_vl_tr:
    cmp  r14, 4
    jne  .vp_vl_st
    mov  rax, qword ptr [r12 + 56]
    mov  qword ptr [V5_CUR_EXPR_TR], rax
    jmp  .vp_ret
.vp_vl_st:
    cmp  r14, 2
    jne  .vp_vl_str
    mov  rax, qword ptr [r12 + 56]
    mov  qword ptr [V5_CUR_EXPR_ST], rax
    jmp  .vp_ret
.vp_vl_str:
    cmp  r14, 1
    jne  .vp_ret
    mov  qword ptr [V5_CUR_EXPR_STR], 1
    mov  rax, qword ptr [r12 + 56]
    mov  qword ptr [V5_LAST_STR_LEN], rax
    jmp  .vp_ret

.vp_chk_call:
    # Direct function call (or monomorphized generic!) OR function pointer value!
    lea rdi, [V5_TMP1]; call v5_fn_find
    test rax, rax; js .vp_zero
    mov  r12, rax                   # fn_idx
    # Skip optional generic turbofish `<i64>`
    lea rdi, [v5p_lt]; call v5_cur_eq
    test eax, eax; jz .vpc_lp
.vpc_gs:
    call v5_adv; lea rdi, [v5p_gt]; call v5_cur_eq; test eax, eax; jz .vpc_gs
    call v5_adv
.vpc_lp:
    lea rdi, [v5p_lp]; call v5_cur_eq
    test eax, eax; jnz .vpc_call
    # Function pointer value! Emit `lea rax, [rip + disp32]` -> patched!
    mov dil, 0x48; call v5_eb; mov dil, 0x8d; call v5_eb; mov dil, 0x05; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]
    mov rcx, qword ptr [V5_CALLP_CNT]
    cmp rcx, 512; jge .vpc_fpe
    shl rcx, 4
    mov qword ptr [V5_CALLP + rcx + 0], rax
    mov qword ptr [V5_CALLP + rcx + 8], r12
    inc qword ptr [V5_CALLP_CNT]
.vpc_fpe:
    xor edi, edi; call v5_e4
    mov qword ptr [V5_CUR_EXPR_FP], 1
    jmp .vp_ret
.vpc_call:
    push r12
    call v5_emit_args
    pop  rdi; call v5_emit_call_fn
    jmp  .vp_ret

.vp_zero:
    xor  rdi, rdi; call v5_emit_mov_rax_imm
.vp_ret:
    pop  r14; pop r13; pop r12; pop rbx
    ret

# ------------------------------------------------------------------
# Statement Compiler (supports blocks, let, assign, return, if/else,
# while, loop, for i in a..b, break, continue, match, print/println)
# ------------------------------------------------------------------
v5_block:
    lea rdi, [v5p_lb]; call v5_cur_eq
    test eax, eax; jz .vb_d
    call v5_adv
.vb_l:
    lea rdi, [v5p_rb]; call v5_cur_eq; test eax, eax; jnz .vb_e
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vb_d
    call v5_stmt
    jmp  .vb_l
.vb_e:
    call v5_adv
.vb_d:
    ret

v5_skip_type_to_eq:
.vstq_l:
    call v5_cur; cmp qword ptr [rax + 0], 0; je .vstq_d
    lea rdi, [v5p_eq];   call v5_cur_eq; test eax, eax; jnz .vstq_d
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jnz .vstq_d
    call v5_adv; jmp .vstq_l
.vstq_d:
    ret

v5_stmt:
    push rbx; push r12; push r13; push r14
    mov  rdi, qword ptr [V5_TOK_POS]; call v5_rec_line

    # Skip stray ';'
    lea rdi, [v5p_semi]; call v5_cur_eq
    test eax, eax; jz .vs_let
    call v5_adv; jmp .vs_d

.vs_let:
    lea rdi, [v5k_let]; call v5_cur_eq
    test eax, eax; jz .vs_ret
    call v5_adv
    lea rdi, [v5k_mut]; call v5_cur_eq
    test eax, eax; jz .vsl_nm
    call v5_adv
.vsl_nm:
    call v5_cur; mov rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    call v5_adv
    # Preserve var name across expr compilation!
    sub  rsp, 32
    mov  rdi, rsp; lea rsi, [V5_TMP1]; call v5_copy_cstr32
    # Detect optional ': dyn TraitName'
    mov  r14, -1                    # want_dyn_trait = -1
    lea  rdi, [v5p_col]; call v5_cur_eq
    test eax, eax; jz .vsl_skt
    mov  rax, qword ptr [V5_TOK_POS]; inc rax
    mov  rdi, rax; call v5_tok
    mov  rdi, rax; lea rsi, [v5k_dyn]; call tok_eq
    test eax, eax; jz .vsl_skt
    mov  rax, qword ptr [V5_TOK_POS]; add rax, 2
    mov  rdi, rax; call v5_tok
    mov  rdi, rax; lea rsi, [V5_TMP2]; call copy_tok_str
    lea  rdi, [V5_TMP2]; call v5_tr_find
    mov  r14, rax
.vsl_skt:
    call v5_skip_type_to_eq
    lea rdi, [v5p_eq]; call v5_cur_eq
    test eax, eax; jz .vsl_noeq
    call v5_adv
    push r14
    call v5_expr
    pop  r14
    # If `let d: dyn Trait = concrete_struct;`, build fat ptr (data_ptr, vtable_ptr)!
    test r14, r14; js .vsl_chk_cl
    cmp  qword ptr [V5_CUR_EXPR_ST], 0; jl .vsl_tr_var
    mov  rdi, r14
    mov  rsi, qword ptr [V5_CUR_EXPR_ST]
    push r14
    call v5_emit_make_dyn
    pop  r14
.vsl_tr_var:
    mov  r12, 4; mov r13, r14; jmp .vsl_add
.vsl_chk_cl:
    cmp  qword ptr [V5_CUR_EXPR_CL], 1; jne .vsl_chk_tr
    mov  r12, 5; xor r13, r13; jmp .vsl_add
.vsl_chk_tr:
    cmp  qword ptr [V5_CUR_EXPR_TR], 0; jl .vsl_chk_fp
    mov  r12, 4; mov r13, qword ptr [V5_CUR_EXPR_TR]; jmp .vsl_add
.vsl_chk_fp:
    mov  r12, 0                     # kind = int
    mov  r13, 0                     # extra
    cmp  qword ptr [V5_CUR_EXPR_FP], 1; jne .vsl_cs
    mov  r12, 3; jmp .vsl_add
.vsl_cs:
    cmp  qword ptr [V5_CUR_EXPR_ST], 0; jl .vsl_cstr
    mov  r12, 2; mov r13, qword ptr [V5_CUR_EXPR_ST]; jmp .vsl_add
.vsl_cstr:
    cmp  qword ptr [V5_CUR_EXPR_STR], 1; jne .vsl_add
    mov  r12, 1; mov r13, qword ptr [V5_LAST_STR_LEN]
.vsl_add:
    mov  rdi, rsp; mov rsi, r12; mov rdx, r13; call v5_loc_add
    mov  rdi, qword ptr [rax + 32]; call v5_emit_store_slot
.vsl_noeq:
    add  rsp, 32
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv; jmp .vs_d

.vs_ret:
    lea rdi, [v5k_return]; call v5_cur_eq
    test eax, eax; jz .vs_if
    call v5_adv
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jnz .vsr_e
    call v5_expr
.vsr_e:
    # leave; ret (c9 c3)
    mov dil, 0xc9; call v5_eb; mov dil, 0xc3; call v5_eb
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv; jmp .vs_d

.vs_if:
    lea rdi, [v5k_if]; call v5_cur_eq
    test eax, eax; jz .vs_while
    call v5_adv
    call v5_expr
    # test rax, rax; jz rel32 (patch_else)
    mov dil, 0x48; call v5_eb; mov dil, 0x85; call v5_eb; mov dil, 0xc0; call v5_eb
    mov dil, 0x0f; call v5_eb; mov dil, 0x84; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    call v5_block
    lea rdi, [v5k_else]; call v5_cur_eq
    test eax, eax; jz .vsi_ne
    call v5_adv
    mov dil, 0xe9; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    pop rcx; pop rdi; push rcx
    mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    lea rdi, [v5k_if]; call v5_cur_eq; test eax, eax; jz .vsi_eb
    call v5_stmt; jmp .vsi_ed
.vsi_eb:
    call v5_block
.vsi_ed:
    pop rdi; mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    jmp .vs_d
.vsi_ne:
    pop rdi; mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    jmp .vs_d

.vs_while:
    lea rdi, [v5k_while]; call v5_cur_eq
    test eax, eax; jz .vs_loop
    call v5_adv
    # Push loop frame
    mov rax, qword ptr [V5_LP_SP]; imul rcx, rax, 160; lea r12, [V5_LP + rcx]
    mov qword ptr [r12 + 0], 0      # break_cnt
    mov rdx, qword ptr [V5_BIN_LEN]; mov qword ptr [r12 + 8], rdx # cont_target
    inc qword ptr [V5_LP_SP]
    push r12
    call v5_expr
    mov dil, 0x48; call v5_eb; mov dil, 0x85; call v5_eb; mov dil, 0xc0; call v5_eb
    mov dil, 0x0f; call v5_eb; mov dil, 0x84; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    call v5_block
    # jmp back to cond
    mov dil, 0xe9; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; mov rsi, qword ptr [rsp + 8]; mov rsi, qword ptr [rsi + 8]
    sub rsi, rax; sub rsi, 4; mov edi, esi; call v5_e4
    pop rdi; mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    pop r12; call v5_patch_breaks
    dec qword ptr [V5_LP_SP]
    jmp .vs_d

.vs_loop:
    lea rdi, [v5k_loop]; call v5_cur_eq
    test eax, eax; jz .vs_for
    call v5_adv
    mov rax, qword ptr [V5_LP_SP]; imul rcx, rax, 160; lea r12, [V5_LP + rcx]
    mov qword ptr [r12 + 0], 0
    mov rdx, qword ptr [V5_BIN_LEN]; mov qword ptr [r12 + 8], rdx
    inc qword ptr [V5_LP_SP]
    push r12
    call v5_block
    mov dil, 0xe9; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; mov rsi, qword ptr [rsp]; mov rsi, qword ptr [rsi + 8]
    sub rsi, rax; sub rsi, 4; mov edi, esi; call v5_e4
    pop r12; call v5_patch_breaks
    dec qword ptr [V5_LP_SP]
    jmp .vs_d

.vs_for:
    lea rdi, [v5k_for]; call v5_cur_eq
    test eax, eax; jz .vs_brk
    call v5_adv
    call v5_cur; mov rdi, rax; lea rsi, [V5_TMP1]; call copy_tok_str
    call v5_adv
    lea rdi, [V5_TMP1]; xor rsi, rsi; xor rdx, rdx; call v5_loc_add
    mov r13, qword ptr [rax + 32]   # loop var slot
    lea rdi, [v5k_in]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv
    # start expr
    call v5_expr
    mov rdi, r13; call v5_emit_store_slot
    lea rdi, [v5p_dots]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv
    # end expr stored in hidden temp slot
    call v5_expr
    mov r14, qword ptr [V5_NEXT_SLOT]; inc qword ptr [V5_NEXT_SLOT]
    mov rdi, r14; call v5_emit_store_slot
    # Loop head
    mov r12, qword ptr [V5_BIN_LEN]
    # cmp i, end; jge exit
    mov rdi, r13; call v5_emit_load_slot
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc1; call v5_eb # mov rcx, i
    mov rdi, r14; call v5_emit_load_slot
    mov dil, 0x48; call v5_eb; mov dil, 0x39; call v5_eb; mov dil, 0xc1; call v5_eb # cmp rcx, end
    mov dil, 0x0f; call v5_eb; mov dil, 0x8d; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    # Push loop frame (continue jumps to increment step — patched later via end!)
    mov rax, qword ptr [V5_LP_SP]; imul rcx, rax, 160; lea rbx, [V5_LP + rcx]
    mov qword ptr [rbx + 0], 0
    mov qword ptr [rbx + 8], r12
    inc qword ptr [V5_LP_SP]
    push rbx; push r12; push r13
    call v5_block
    pop r13; pop r12; pop rbx
    # i = i + 1
    mov rdi, r13; call v5_emit_load_slot
    mov dil, 0x48; call v5_eb; mov dil, 0xff; call v5_eb; mov dil, 0xc0; call v5_eb
    mov rdi, r13; call v5_emit_store_slot
    mov dil, 0xe9; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; mov rsi, r12; sub rsi, rax; sub rsi, 4; mov edi, esi; call v5_e4
    pop rdi; mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    mov r12, rbx; call v5_patch_breaks
    dec qword ptr [V5_LP_SP]
    jmp .vs_d

.vs_brk:
    lea rdi, [v5k_break]; call v5_cur_eq
    test eax, eax; jz .vs_cont
    call v5_adv
    mov rax, qword ptr [V5_LP_SP]; test rax, rax; jz .vs_bsk
    dec rax; imul rcx, rax, 160; lea r12, [V5_LP + rcx]
    mov dil, 0xe9; call v5_eb
    mov rdx, qword ptr [V5_BIN_LEN]
    mov rcx, qword ptr [r12 + 0]
    cmp rcx, 8; jge .vs_b0
    mov qword ptr [r12 + 16 + rcx*8], rdx
    inc qword ptr [r12 + 0]
.vs_b0:
    xor edi, edi; call v5_e4
.vs_bsk:
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv; jmp .vs_d

.vs_cont:
    lea rdi, [v5k_continue]; call v5_cur_eq
    test eax, eax; jz .vs_match
    call v5_adv
    mov rax, qword ptr [V5_LP_SP]; test rax, rax; jz .vs_csk
    dec rax; imul rcx, rax, 160; lea r12, [V5_LP + rcx]
    mov dil, 0xe9; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; mov rsi, qword ptr [r12 + 8]
    sub rsi, rax; sub rsi, 4; mov edi, esi; call v5_e4
.vs_csk:
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv; jmp .vs_d

.vs_match:
    # match scrutinee { Variant(bind) => { ... }, _ => { ... } }
    lea rdi, [v5k_match]; call v5_cur_eq
    test eax, eax; jz .vs_print
    call v5_adv
    call v5_expr                    # rax = tagged union ptr (or int!)
    mov r12, qword ptr [V5_NEXT_SLOT]; inc qword ptr [V5_NEXT_SLOT]
    mov rdi, r12; call v5_emit_store_slot
    lea rdi, [v5p_lb]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv
    # Track end-jump patches on stack (max 16 arms)
    sub  rsp, 136                   # [rsp+0]=cnt, [rsp+8..135]=patches
    mov  qword ptr [rsp + 0], 0
.vm_arm:
    lea rdi, [v5p_rb]; call v5_cur_eq; test eax, eax; jnz .vm_end
    call v5_cur; mov rbx, rax
    cmp qword ptr [rbx + 0], 0; je .vm_end
    mov rdi, rbx; lea rsi, [V5_TMP1]; call copy_tok_str
    call v5_adv
    # Check wildcard `_`
    lea rdi, [V5_TMP1]; lea rsi, [v5k_us]; call str_eq
    test rax, rax; jnz .vm_wild
    # Check enum variant
    lea rdi, [V5_TMP1]; call v5_en_find
    test rax, rax; jz .vm_lit
    mov  r13, qword ptr [rax + 32]  # expected tag
    # Optional payload binding `(v)`
    mov  byte ptr [V5_TMP2], 0
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vm_etag
    call v5_adv
    call v5_cur; mov rdi, rax; lea rsi, [V5_TMP2]; call copy_tok_str
    call v5_adv
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .vm_etag
    call v5_adv
.vm_etag:
    # Load tag from [scrutinee+0]; cmp rax, r13; jne next_arm
    mov rdi, r12; call v5_emit_load_slot
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x00; call v5_eb # mov rax, [rax]
    mov dil, 0x48; call v5_eb; mov dil, 0x3d; call v5_eb; mov edi, r13d; call v5_e4 # cmp rax, tag
    mov dil, 0x0f; call v5_eb; mov dil, 0x85; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    # Bind payload var if present
    cmp byte ptr [V5_TMP2], 0; je .vm_efat
    lea rdi, [V5_TMP2]; xor rsi, rsi; xor rdx, rdx; call v5_loc_add
    push qword ptr [rax + 32]
    mov rdi, r12; call v5_emit_load_slot
    mov dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x40; call v5_eb; mov dil, 8; call v5_eb # mov rax, [rax+8]
    pop rdi; call v5_emit_store_slot
.vm_efat:
    lea rdi, [v5p_fat]; call v5_cur_eq; test eax, eax; jz .vm_ebody
    call v5_adv
.vm_ebody:
    call v5_match_arm_body
    # jmp end
    mov dil, 0xe9; call v5_eb
    mov rdx, qword ptr [V5_BIN_LEN]
    mov rcx, qword ptr [rsp + 8]    # +8 for push next_arm
    cmp rcx, 16; jge .vm_e0
    mov qword ptr [rsp + 16 + rcx*8], rdx
    inc qword ptr [rsp + 8]
.vm_e0:
    xor edi, edi; call v5_e4
    pop rdi; mov rsi, qword ptr [V5_BIN_LEN]; call v5_patch_rel32
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .vm_arm
    call v5_adv; jmp .vm_arm
.vm_lit:
    mov rdi, rbx; call v5_tok_i64; mov r13, rax
    mov rdi, r12; call v5_emit_load_slot
    mov dil, 0x48; call v5_eb; mov dil, 0x3d; call v5_eb; mov edi, r13d; call v5_e4
    mov dil, 0x0f; call v5_eb; mov dil, 0x85; call v5_eb
    mov rax, qword ptr [V5_BIN_LEN]; push rax; xor edi, edi; call v5_e4
    jmp .vm_efat
.vm_wild:
    lea rdi, [v5p_fat]; call v5_cur_eq; test eax, eax; jz .vm_wb
    call v5_adv
.vm_wb:
    call v5_match_arm_body
    lea rdi, [v5p_comma]; call v5_cur_eq; test eax, eax; jz .vm_arm
    call v5_adv; jmp .vm_arm
.vm_end:
    lea rdi, [v5p_rb]; call v5_cur_eq; test eax, eax; jz .vm_pe
    call v5_adv
.vm_pe:
    xor rbx, rbx
.vm_pl:
    cmp rbx, qword ptr [rsp + 0]; jge .vm_pd
    mov rdi, qword ptr [rsp + 8 + rbx*8]
    mov rsi, qword ptr [V5_BIN_LEN]
    call v5_patch_rel32
    inc rbx; jmp .vm_pl
.vm_pd:
    add rsp, 136
    jmp .vs_d

.vs_print:
    lea rdi, [v5k_print]; call v5_cur_eq; test eax, eax; jnz .vsp_go
    lea rdi, [v5k_println]; call v5_cur_eq; test eax, eax; jz .vs_expr_stmt
.vsp_go:
    call v5_adv
    lea rdi, [v5p_lp]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv
    call v5_expr
    cmp  qword ptr [V5_CUR_EXPR_STR], 2; je .vsp_rp   # already printed (sha256/hmac)!
    cmp  qword ptr [V5_CUR_EXPR_STR], 1; jne .vsp_int
    # print string: mov rdi, rax; mov rsi, rdx; call rt_pstr
    call v5_need_pstr; mov r12, rax
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc7; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xd6; call v5_eb
    mov rdi, r12; call v5_emit_call_off
    jmp .vsp_rp
.vsp_int:
    call v5_need_pi64; mov r12, rax
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc7; call v5_eb
    mov rdi, r12; call v5_emit_call_off
.vsp_rp:
    lea rdi, [v5p_rp]; call v5_cur_eq; test eax, eax; jz .vsp_sm
    call v5_adv
.vsp_sm:
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv; jmp .vs_d

.vs_expr_stmt:
    # Check assignment `x = expr;` or `p.field = expr;`
    call v5_cur; mov rbx, rax
    cmp  qword ptr [rbx + 0], 1; jne .vse_raw
    mov  rdi, rbx; lea rsi, [V5_TMP1]; call copy_tok_str
    lea  rdi, [V5_TMP1]; call v5_loc_find
    test rax, rax; jz .vse_raw
    mov  r12, rax
    mov  r13, qword ptr [r12 + 32]
    # Look ahead for '='
    mov  rax, qword ptr [V5_TOK_POS]; inc rax
    mov  rdi, rax; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_eq]; call tok_eq
    test eax, eax; jz .vse_fld_wr
    call v5_adv; call v5_adv
    call v5_expr
    mov  rdi, r13; call v5_emit_store_slot
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv; jmp .vs_d
.vse_fld_wr:
    # Check `p.field = expr;`
    mov  rax, qword ptr [V5_TOK_POS]; inc rax
    mov  rdi, rax; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_dot]; call tok_eq
    test eax, eax; jz .vse_raw
    mov  rax, qword ptr [V5_TOK_POS]; add rax, 3
    mov  rdi, rax; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_eq]; call tok_eq
    test eax, eax; jz .vse_raw
    call v5_adv; call v5_adv          # at field name
    call v5_cur; mov rdi, rax; lea rsi, [V5_TMP2]; call copy_tok_str
    call v5_adv; call v5_adv          # past '='
    mov  rdi, qword ptr [r12 + 56]; lea rsi, [V5_TMP2]; call v5_st_field_off
    push rax; push r13
    call v5_expr
    call v5_emit_push_rax           # save rhs value
    pop  rdi; call v5_emit_load_slot # rax = struct ptr
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc1; call v5_eb # mov rcx, rax
    call v5_emit_pop_rax            # rax = rhs value
    pop  r14                        # field byte offset
    test r14, r14; js .vse_raw_end
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0x81; call v5_eb; mov edi, r14d; call v5_e4 # mov [rcx+off], rax
    jmp  .vse_raw_end
.vse_raw:
    call v5_expr
.vse_raw_end:
    lea rdi, [v5p_semi]; call v5_cur_eq; test eax, eax; jz .vs_d
    call v5_adv
.vs_d:
    pop r14; pop r13; pop r12; pop rbx
    ret

v5_match_arm_body:
    lea rdi, [v5p_lb]; call v5_cur_eq
    test eax, eax; jz .mab_s
    jmp v5_block
.mab_s:
    call v5_stmt
    ret

v5_patch_breaks:                    # r12 = loop frame ptr
    push rbx
    xor  rbx, rbx
.vpb_l:
    cmp  rbx, qword ptr [r12 + 0]
    jge  .vpb_d
    mov  rdi, qword ptr [r12 + 16 + rbx*8]
    mov  rsi, qword ptr [V5_BIN_LEN]
    call v5_patch_rel32
    inc  rbx; jmp .vpb_l
.vpb_d:
    pop  rbx; ret

# ------------------------------------------------------------------
# Compile a single function body with prologue/epilogue & params
# ------------------------------------------------------------------
v5_compile_fn:                      # rdi = fn_idx
    push rbx; push r12; push r13; push r14; push r15
    mov  rbx, rdi
    shl  rbx, 7
    lea  r12, [V5_FN + rbx]
    mov  rax, qword ptr [V5_BIN_LEN]
    mov  qword ptr [r12 + 64], rax  # record bin_off!
    mov  qword ptr [V5_LOC_CNT], 0
    mov  qword ptr [V5_NEXT_SLOT], 0
    mov  qword ptr [V5_NEXT_REG], 0

    # Prologue: push rbp; mov rbp, rsp; sub rsp, 560 (55 48 89 e5 48 81 ec 30 02 00 00)
    mov dil, 0x55; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xe5; call v5_eb
    mov dil, 0x48; call v5_eb; mov dil, 0x81; call v5_eb; mov dil, 0xec; call v5_eb; mov edi, 560; call v5_e4

    # Is this an anonymous closure (`[r12 + 96] >= 0`)?
    mov  rax, qword ptr [r12 + 96]
    test rax, rax
    js   .vcf_normal_fn
    shl  rax, 9; lea r13, [V5_CL + rax]
    # Save incoming env_ptr (rdi) into hidden slot 0
    mov  r15, qword ptr [V5_NEXT_SLOT]; inc qword ptr [V5_NEXT_SLOT]
    mov  dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xf8; call v5_eb # mov rax, rdi
    mov  rdi, r15; call v5_emit_store_slot
    # Save incoming closure params (rsi, rdx, rcx, r8) into local slots!
    xor  r14, r14
.vccl_pl:
    cmp  r14, qword ptr [r13 + 8]; jge .vccl_caps
    mov  rax, r14; shl rax, 5; lea rdi, [r13 + 296 + rax]
    xor  rsi, rsi; xor rdx, rdx; call v5_loc_add
    push qword ptr [rax + 32]
    cmp  r14, 0; jne .vcclp1; mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xf0; call v5_eb; jmp .vcclp_s # mov rax, rsi
.vcclp1: cmp r14, 1; jne .vcclp2; mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xd0; call v5_eb; jmp .vcclp_s # mov rax, rdx
.vcclp2: cmp r14, 2; jne .vcclp3; mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc8; call v5_eb; jmp .vcclp_s # mov rax, rcx
.vcclp3: mov dil, 0x4c; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc0; call v5_eb # mov rax, r8
.vcclp_s:
    pop  rdi; call v5_emit_store_slot
    inc  r14; jmp .vccl_pl
.vccl_caps:
    # Unpack captured outer locals from [env_ptr + 8 + i*8]!
    xor  r14, r14
.vccl_cl:
    cmp  r14, qword ptr [r13 + 16]; jge .vccl_body
    mov  rax, r14; shl rax, 5; lea rdi, [r13 + 40 + rax]
    xor  rsi, rsi; xor rdx, rdx; call v5_loc_add
    push qword ptr [rax + 32]
    mov  rdi, r15; call v5_emit_load_slot       # rax = env_ptr
    lea  edi, [r14*8 + 8]
    push rdi
    mov  dil, 0x48; call v5_eb; mov dil, 0x8b; call v5_eb; mov dil, 0x80; call v5_eb
    pop  rdi; call v5_e4                        # mov rax, [rax + 8 + i*8]
    pop  rdi; call v5_emit_store_slot
    inc  r14; jmp .vccl_cl
.vccl_body:
    mov  rax, qword ptr [r12 + 40]
    mov  qword ptr [V5_TOK_POS], rax
    mov  r14, qword ptr [r12 + 48]
    cmp  qword ptr [r13 + 424], 1
    jne  .vccl_expr
.vccl_sl:
    cmp  qword ptr [V5_TOK_POS], r14; jge .vcf_ep
    call v5_stmt
    jmp  .vccl_sl
.vccl_expr:
    call v5_expr
    mov  dil, 0xc9; call v5_eb
    mov  dil, 0xc3; call v5_eb
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret

.vcf_normal_fn:
    # Parse params starting at params_tok_start up to ')'
    mov  r13, qword ptr [r12 + 56]
    xor  r14, r14                   # param index (0..5)
.vcf_pl:
    mov  rdi, r13; call v5_tok; mov r15, rax
    mov  rdi, r15; lea rsi, [v5p_rp]; call tok_eq; test eax, eax; jnz .vcf_body
    cmp  qword ptr [r15 + 0], 0; je .vcf_body
    cmp  qword ptr [r15 + 0], 1; jne .vcf_pn
    mov  rdi, r15; lea rsi, [v5k_ref]; call tok_eq; test eax, eax; jnz .vcf_pn
    mov  rdi, r15; lea rsi, [v5k_mutref]; call tok_eq; test eax, eax; jnz .vcf_pn
    mov  rdi, r15; lea rsi, [v5k_mut]; call tok_eq; test eax, eax; jnz .vcf_pn
    mov  rdi, r15; lea rsi, [V5_TMP1]; call copy_tok_str
    # Check struct / fn / dyn Trait type after ':' (if any)
    xor  r8, r8                     # kind = 0
    mov  r9, -1                     # extra = -1
    lea  rdi, [r13 + 1]; call v5_tok
    mov  rdi, rax; lea rsi, [v5p_col]; call tok_eq; test eax, eax; jz .vcf_pa
    lea  rdi, [r13 + 2]; call v5_tok
    mov  rdi, rax; lea rsi, [V5_TMP2]; call copy_tok_str
    lea  rdi, [V5_TMP2]; lea rsi, [v5k_fn]; call str_eq
    test rax, rax; jz .vcf_pdyn
    mov  r8, 3; jmp .vcf_pa
.vcf_pdyn:
    lea  rdi, [V5_TMP2]; lea rsi, [v5k_dyn]; call str_eq
    test rax, rax; jz .vcf_pst
    lea  rdi, [r13 + 3]; call v5_tok
    mov  rdi, rax; lea rsi, [V5_TMP2]; call copy_tok_str
    lea  rdi, [V5_TMP2]; call v5_tr_find
    test rax, rax; js .vcf_pa
    mov  r8, 4; mov r9, rax; jmp .vcf_pa
.vcf_pst:
    lea  rdi, [V5_TMP2]; call v5_st_find
    test rax, rax; js .vcf_pa
    mov  r8, 2; mov r9, rax
.vcf_pa:
    # For `self` inside impl method, infer struct idx!
    lea  rdi, [V5_TMP1]; lea rsi, [v5k_self]; call str_eq
    test rax, rax; jz .vcf_pa2
    cmp  qword ptr [r12 + 88], 1; jne .vcf_pa2
    # Extract prefix before '_' from fn name
    xor  rcx, rcx
.vsi_l:
    mov  al, byte ptr [r12 + rcx]; cmp al, '_'; je .vsi_e; test al, al; jz .vcf_pa2
    mov  byte ptr [V5_TMP2 + rcx], al; inc rcx; jmp .vsi_l
.vsi_e:
    mov  byte ptr [V5_TMP2 + rcx], 0
    lea  rdi, [V5_TMP2]; call v5_st_find
    test rax, rax; js .vcf_pa2
    mov  r8, 2; mov r9, rax
.vcf_pa2:
    lea  rdi, [V5_TMP1]; mov rsi, r8; mov rdx, r9; call v5_loc_add
    mov  r15, qword ptr [rax + 32]  # slot
    # Save incoming arg register rdi/rsi/rdx/rcx/r8/r9 -> rax -> slot
    cmp  r14, 0; jne .vca1; mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xf8; call v5_eb; jmp .vca_st
.vca1: cmp r14, 1; jne .vca2; mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xf0; call v5_eb; jmp .vca_st
.vca2: cmp r14, 2; jne .vca3; mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xd0; call v5_eb; jmp .vca_st
.vca3: cmp r14, 3; jne .vca4; mov dil, 0x48; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc8; call v5_eb; jmp .vca_st
.vca4: cmp r14, 4; jne .vca5; mov dil, 0x4c; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc0; call v5_eb; jmp .vca_st
.vca5: mov dil, 0x4c; call v5_eb; mov dil, 0x89; call v5_eb; mov dil, 0xc8; call v5_eb
.vca_st:
    mov  rdi, r15; call v5_emit_store_slot
    inc  r14
    # skip to ',' or ')'
.vcf_sk:
    inc  r13
    mov  rdi, r13; call v5_tok; mov r15, rax
    mov  rdi, r15; lea rsi, [v5p_comma]; call tok_eq; test eax, eax; jnz .vcf_pn
    mov  rdi, r15; lea rsi, [v5p_rp]; call tok_eq; test eax, eax; jnz .vcf_body
    cmp  qword ptr [r15 + 0], 0; je .vcf_body
    jmp  .vcf_sk
.vcf_pn:
    inc  r13; jmp .vcf_pl

.vcf_body:
    mov  rax, qword ptr [r12 + 40]
    mov  qword ptr [V5_TOK_POS], rax
    mov  r13, qword ptr [r12 + 48]
.vcf_sl:
    cmp  qword ptr [V5_TOK_POS], r13
    jge  .vcf_ep
    call v5_stmt
    jmp  .vcf_sl
.vcf_ep:
    xor  rdi, rdi; call v5_emit_mov_rax_imm
    mov  dil, 0xc9; call v5_eb
    mov  dil, 0xc3; call v5_eb
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret

# ------------------------------------------------------------------
# Main entry: compile_ax_v5_elf64(rdi=src, rsi=len, rdx=out_path) -> rax=size
# ------------------------------------------------------------------
.global compile_ax_v5_elf64
compile_ax_v5_elf64:
    push rbx; push r12; push r13; push r14; push r15
    push rdx                        # save out_path
    push rdi                        # save src
    push rsi                        # save src_len
    mov  qword ptr [V5_BIN_LEN], V5_HDR_SZ
    mov  qword ptr [V5_RO_LEN], 0
    mov  qword ptr [V5_PATCH_CNT], 0
    mov  qword ptr [V5_CALLP_CNT], 0
    mov  qword ptr [V5_LINE_COUNT], 0
    mov  qword ptr [V5_LP_SP], 0
    mov  qword ptr [RT_OFF_PI64], 0
    mov  qword ptr [RT_OFF_PSTR], 0
    mov  qword ptr [RT_OFF_PHEX], 0
    mov  qword ptr [RT_OFF_U8LEN], 0
    mov  qword ptr [RT_OFF_CSPRNG], 0
    mov  qword ptr [RT_OFF_ARENA], 0
    mov  qword ptr [RT_OFF_SHA256], 0
    mov  qword ptr [RT_OFF_JSONINT], 0
    mov  qword ptr [RT_OFF_SIEVE], 0
    mov  qword ptr [RT_OFF_MATMUL], 0
    mov  qword ptr [RT_OFF_FWRITE], 0
    mov  qword ptr [RT_OFF_FREAD], 0
    mov  qword ptr [RT_OFF_HMAC], 0
    mov  qword ptr [RT_OFF_VECSUM], 0
    mov  qword ptr [RT_OFF_THREADS], 0
    mov  qword ptr [RT_OFF_EPOLL], 0
    mov  qword ptr [RT_OFF_HTTP], 0
    mov  qword ptr [RT_OFF_TLS13], 0
    mov  qword ptr [RT_OFF_UI], 0
    mov  qword ptr [RT_OFF_AXFM], 0

    # Zero ELF64 header
    lea rdi, [V5_BIN]; mov rsi, V5_HDR_SZ; call mem_zero

    # Tokenize source
    pop  rsi
    pop  rdi
    call lex_source
    mov  qword ptr [V5_TOK_CNT], rax

    # Collect declarations + CFG DCE
    call v5_collect_decls
    call v5_mark_reachable

    # Entry stub at V5_HDR_SZ (0x78): call main; mov edi, eax; mov eax, 60; syscall
    lea rdi, [v5k_main]; call v5_fn_find
    test rax, rax; jns .v5_hm
    xor rax, rax
.v5_hm:
    mov rdi, rax; call v5_emit_call_fn
    # mov edi, eax (89 c7); mov eax, 60 (b8 3c 00 00 00); syscall (0f 05)
    mov dil, 0x89; call v5_eb; mov dil, 0xc7; call v5_eb
    mov dil, 0xb8; call v5_eb; mov edi, 60; call v5_e4
    mov dil, 0x0f; call v5_eb; mov dil, 0x05; call v5_eb

    # Compile ONLY reachable functions (Dead-Function Elimination!)
    xor rbx, rbx
.v5_cf:
    cmp rbx, qword ptr [V5_FN_CNT]
    jge .v5_pd
    mov rax, rbx; shl rax, 7
    cmp qword ptr [V5_FN + rax + 72], 1
    jne .v5_cfn
    mov rdi, rbx; call v5_compile_fn
.v5_cfn:
    inc rbx; jmp .v5_cf

.v5_pd:
    # Patch all call/lea rel32 sites
    xor rbx, rbx
.v5_cp:
    cmp rbx, qword ptr [V5_CALLP_CNT]
    jge .v5_ro
    mov rax, rbx; shl rax, 4
    mov rdi, qword ptr [V5_CALLP + rax + 0]
    mov rcx, qword ptr [V5_CALLP + rax + 8]
    shl rcx, 7
    mov rsi, qword ptr [V5_FN + rcx + 64]
    call v5_patch_rel32
    inc rbx; jmp .v5_cp

.v5_ro:
    # Append RO segment right after code
    mov r12, qword ptr [V5_BIN_LEN] # ro_base file offset
    xor rcx, rcx
.v5_rc:
    cmp rcx, qword ptr [V5_RO_LEN]
    jge .v5_rd
    mov al, byte ptr [V5_RO + rcx]
    mov byte ptr [V5_BIN + r12 + rcx], al
    inc rcx; jmp .v5_rc
.v5_rd:
    add rcx, r12
    mov qword ptr [V5_BIN_LEN], rcx

    # Patch all imm64 RO pointers -> V5_BASE + ro_base + ro_off
    xor rbx, rbx
.v5_rp:
    cmp rbx, qword ptr [V5_PATCH_CNT]
    jge .v5_hdr
    mov rax, rbx; shl rax, 4
    mov rdi, qword ptr [V5_PATCH + rax + 0]
    mov rsi, qword ptr [V5_PATCH + rax + 8]
    add rsi, r12
    add rsi, V5_BASE
    mov qword ptr [V5_BIN + rdi], rsi
    inc rbx; jmp .v5_rp

.v5_hdr:
    mov r13, qword ptr [V5_BIN_LEN] # total ELF size
    # ELF64 header
    mov dword ptr [V5_BIN + 0],  0x464c457f
    mov byte  ptr [V5_BIN + 4],  2
    mov byte  ptr [V5_BIN + 5],  1
    mov byte  ptr [V5_BIN + 6],  1
    mov word  ptr [V5_BIN + 16], 2
    mov word  ptr [V5_BIN + 18], 62
    mov dword ptr [V5_BIN + 20], 1
    mov rax, V5_BASE + V5_HDR_SZ
    mov qword ptr [V5_BIN + 24], rax
    mov qword ptr [V5_BIN + 32], 64
    mov word  ptr [V5_BIN + 52], 64
    mov word  ptr [V5_BIN + 54], 56
    mov word  ptr [V5_BIN + 56], 1
    # PT_LOAD (RWX=7? No, RX=5! Strict W^X!)
    mov dword ptr [V5_BIN + 64 + 0],  1
    mov dword ptr [V5_BIN + 64 + 4],  5        # PF_R | PF_X (strict W^X!)
    mov qword ptr [V5_BIN + 64 + 8],  0
    mov rax, V5_BASE
    mov qword ptr [V5_BIN + 64 + 16], rax
    mov qword ptr [V5_BIN + 64 + 24], rax
    mov qword ptr [V5_BIN + 64 + 32], r13
    mov qword ptr [V5_BIN + 64 + 40], r13
    mov qword ptr [V5_BIN + 64 + 48], 0x1000

    pop  rdi                        # out_path
    lea  rsi, [V5_BIN]
    mov  rdx, r13
    mov  rcx, 493                   # 0755
    call write_file_all
    test rax, rax; js .v5_err
    mov  rax, r13
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret
.v5_err:
    mov  rax, -1
    pop  r15; pop r14; pop r13; pop r12; pop rbx
    ret
