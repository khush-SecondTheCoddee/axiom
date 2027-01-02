.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v3.0.0 — Pure x86-64 Multi-File Module Resolver & Cycle Detector
# Supports:
#   import "relative/path.ax";
#   use module_name;   (resolves module_name.ax next to importer or cwd)
# Detects circular imports at compile time using DFS states (VISITING/DONE)
# and merges all resolved files into a single buffer for unified checking.
# ------------------------------------------------------------------

.equ MAX_MODS, 32
.equ MOD_STRIDE, 144     # +0: path(128), +128: state(8: 0=new,1=visiting,2=done), +136: len(8)

.section .bss
.align 8
.global MOD_COUNT
MOD_COUNT:      .skip 8
.global MOD_CYCLE_ERR
MOD_CYCLE_ERR:  .skip 8
MOD_TBL:        .skip MAX_MODS * MOD_STRIDE
MOD_TMP_BUF:    .skip 131072         # 128 KiB scratch buffer per imported file
MOD_PATH_BUF:   .skip 256
MOD_DIR_BUF:    .skip 256
MOD_MERGED_LEN: .skip 8
MOD_MERGED_MAX: .skip 8
MOD_MERGED_PTR: .skip 8

.section .rodata
s_kw_import:    .asciz "import"
s_kw_use:       .asciz "use"
s_ax_ext:       .asciz ".ax"
s_slash:        .asciz "/"
s_pfx_vendor:   .asciz "vendor/"
s_pfx_feat:     .asciz "features/"
s_pfx_std:      .asciz "std/"
s_pfx_core:     .asciz "core/"

.text

# mod_extract_dir(rdi = path, rsi = dst_dir)
mod_extract_dir:
    xor  rcx, rcx
    mov  r8, -1                      # last '/' index
.med_l:
    mov  al, byte ptr [rdi + rcx]
    test al, al
    jz   .med_end
    cmp  al, '/'
    jne  .med_n
    mov  r8, rcx
.med_n:
    inc  rcx
    cmp  rcx, 200
    jl   .med_l
.med_end:
    cmp  r8, 0
    jl   .med_empty
    xor  rcx, rcx
.med_cp:
    cmp  rcx, r8
    jg   .med_nul
    mov  al, byte ptr [rdi + rcx]
    mov  byte ptr [rsi + rcx], al
    inc  rcx
    jmp  .med_cp
.med_nul:
    mov  byte ptr [rsi + rcx], 0
    ret
.med_empty:
    mov  byte ptr [rsi], 0
    ret

# mod_find(rdi = path) -> rax = idx or -1
mod_find:
    push rbx
    push r12
    mov  r12, rdi
    xor  rbx, rbx
.mf_l:
    cmp  rbx, qword ptr [MOD_COUNT]
    jge  .mf_no
    imul rax, rbx, MOD_STRIDE
    lea  rdi, [MOD_TBL + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .mf_hit
    inc  rbx
    jmp  .mf_l
.mf_hit:
    mov  rax, rbx
    pop  r12
    pop  rbx
    ret
.mf_no:
    mov  rax, -1
    pop  r12
    pop  rbx
    ret

# mod_copy_cstr(rdi = dst, rsi = src, rdx = max_bytes) -> rax = len
mod_copy_cstr:
    xor  rcx, rcx
.mcc_l:
    cmp  rcx, rdx
    jge  .mcc_d
    mov  al, byte ptr [rsi + rcx]
    test al, al
    jz   .mcc_d
    mov  byte ptr [rdi + rcx], al
    inc  rcx
    jmp  .mcc_l
.mcc_d:
    mov  byte ptr [rdi + rcx], 0
    mov  rax, rcx
    ret

# mod_append_bytes(rdi = src, rsi = len)
mod_append_bytes:
    mov  r8, qword ptr [MOD_MERGED_PTR]
    mov  r9, qword ptr [MOD_MERGED_LEN]
    mov  r10, qword ptr [MOD_MERGED_MAX]
    xor  rcx, rcx
.mab_l:
    cmp  rcx, rsi
    jge  .mab_d
    lea  rax, [r9 + 2]
    cmp  rax, r10
    jge  .mab_d
    mov  dl, byte ptr [rdi + rcx]
    mov  byte ptr [r8 + r9], dl
    inc  r9
    inc  rcx
    jmp  .mab_l
.mab_d:
    mov  byte ptr [r8 + r9], 0
    mov  qword ptr [MOD_MERGED_LEN], r9
    ret

# mod_append_nl()
mod_append_nl:
    mov  r8, qword ptr [MOD_MERGED_PTR]
    mov  r9, qword ptr [MOD_MERGED_LEN]
    mov  r10, qword ptr [MOD_MERGED_MAX]
    lea  rax, [r9 + 2]
    cmp  rax, r10
    jge  .man_d
    mov  byte ptr [r8 + r9], 10
    inc  r9
    mov  byte ptr [r8 + r9], 0
    mov  qword ptr [MOD_MERGED_LEN], r9
.man_d:
    ret

# mod_visit(rdi = path) -> rax = 0 ok, -1 read error, -2 circular import
mod_visit:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub  rsp, 512                    # local copy of this file's text/dir/path
    mov  r12, rdi                    # path

    # Check if already registered
    mov  rdi, r12
    call mod_find
    test rax, rax
    js   .mv_new
    imul rcx, rax, MOD_STRIDE
    mov  rdx, qword ptr [MOD_TBL + rcx + 128]
    cmp  rdx, 1                      # VISITING -> CYCLE!
    je   .mv_cycle
    xor  rax, rax                    # DONE -> skip cleanly
    jmp  .mv_ret

.mv_new:
    mov  rbx, qword ptr [MOD_COUNT]
    cmp  rbx, MAX_MODS
    jge  .mv_ok
    imul rcx, rbx, MOD_STRIDE
    lea  rdi, [MOD_TBL + rcx]
    mov  rsi, r12
    mov  rdx, 127
    call mod_copy_cstr
    imul rcx, rbx, MOD_STRIDE
    mov  qword ptr [MOD_TBL + rcx + 128], 1    # state = VISITING
    inc  qword ptr [MOD_COUNT]

    # Save importer's path & dir on stack frame
    lea  rdi, [rsp + 0]              # dir (256)
    mov  rsi, r12
    mov  rdi, r12
    lea  rsi, [rsp + 0]
    call mod_extract_dir

    # Read this file into local heap? We use MOD_TMP_BUF carefully:
    # First read file into MOD_TMP_BUF, scan imports into local list BEFORE recursing!
    mov  rdi, r12
    lea  rsi, [MOD_TMP_BUF]
    mov  rdx, 131072
    call read_file_all
    test rax, rax
    js   .mv_read_err
    mov  r13, rax                    # file len

    # Copy imported file content into merged buffer first? Wait: dependencies BEFORE importer!
    # Wait: collect up to 4 import paths onto stack [rsp+256..], or append content directly for single-level/multi-level
    # Note: to preserve exact line numbers of the ROOT file, we append root LAST and imports FIRST?
    # Better: for root file, append root FIRST so root line numbers stay 1-based exact!
    lea  rdi, [MOD_TMP_BUF]
    mov  rsi, r13
    call mod_append_bytes
    call mod_append_nl

    # Scan MOD_TMP_BUF for `import "foo.ax";` and `use foo;`
    # Save found paths into stack buffer [rsp+256] (up to 4? No, read line-by-line & save pos!)
    # Even simpler: keep a small local copy of the import list (max 4 imports * 64 = 256 bytes at rsp+256)
    xor  r14, r14                    # pos in MOD_TMP_BUF
    xor  r15, r15                    # queued import count (0..3)
.mv_scan:
    cmp  r14, r13
    jge  .mv_recurse
    cmp  r15, 4
    jge  .mv_recurse
    # Skip leading spaces on line
.mv_ws:
    cmp  r14, r13
    jge  .mv_recurse
    mov  al, byte ptr [MOD_TMP_BUF + r14]
    cmp  al, ' '
    je   .mv_ws_n
    cmp  al, 9
    je   .mv_ws_n
    jmp  .mv_chk_imp
.mv_ws_n:
    inc  r14
    jmp  .mv_ws
.mv_chk_imp:
    # Skip comments
    cmp  byte ptr [MOD_TMP_BUF + r14], '/'
    je   .mv_skip_ln
    # Check `import "`
    lea  rdi, [MOD_TMP_BUF + r14]
    lea  rsi, [s_kw_import]
    call str_starts_with
    test rax, rax
    jz   .mv_chk_use
    add  r14, 6
.mv_iws:
    cmp  r14, r13
    jge  .mv_recurse
    cmp  byte ptr [MOD_TMP_BUF + r14], ' '
    jne  .mv_iq
    inc  r14
    jmp  .mv_iws
.mv_iq:
    cmp  byte ptr [MOD_TMP_BUF + r14], '"'
    jne  .mv_skip_ln
    inc  r14
    # Build full path: dir + imported
    mov  rax, r15
    shl  rax, 6
    lea  rdi, [rsp + 256 + rax]      # dst slot (64B)
    lea  rsi, [rsp + 0]              # dir
    mov  rdx, 32
    call mod_copy_cstr
    mov  rcx, rax
    lea  rsi, [rsp + 256]
    mov  rax, r15
    shl  rax, 6
    add  rsi, rax
    xor  r8, r8
.mv_icp:
    cmp  r14, r13
    jge  .mv_iend
    mov  al, byte ptr [MOD_TMP_BUF + r14]
    cmp  al, '"'
    je   .mv_iend
    cmp  rcx, 62
    jge  .mv_iend
    mov  byte ptr [rsi + rcx], al
    inc  rcx
    inc  r14
    jmp  .mv_icp
.mv_iend:
    mov  byte ptr [rsi + rcx], 0
    inc  r15
    jmp  .mv_skip_ln

.mv_chk_use:
    # Check `use name;` (ignore std.* / core.*)
    lea  rdi, [MOD_TMP_BUF + r14]
    lea  rsi, [s_kw_use]
    call str_starts_with
    test rax, rax
    jz   .mv_skip_ln
    mov  al, byte ptr [MOD_TMP_BUF + r14 + 3]
    cmp  al, ' '
    jne  .mv_skip_ln
    add  r14, 4
    # Read identifier (only simple local module names, no `::` or `.*`)
    lea  rdi, [MOD_PATH_BUF]
    xor  rcx, rcx
.mv_un:
    cmp  r14, r13
    jge  .mv_skip_ln
    mov  al, byte ptr [MOD_TMP_BUF + r14]
    cmp  al, ';'
    je   .mv_uend
    cmp  al, '.'
    je   .mv_skip_ln                 # skip std.* wildcard etc.
    cmp  al, ':'
    je   .mv_skip_ln
    cmp  al, ' '
    je   .mv_uend
    cmp  rcx, 40
    jge  .mv_skip_ln
    mov  byte ptr [rdi + rcx], al
    inc  rcx
    inc  r14
    jmp  .mv_un
.mv_uend:
    test rcx, rcx
    jz   .mv_skip_ln
    mov  byte ptr [rdi + rcx], '.'
    mov  byte ptr [rdi + rcx + 1], 'a'
    mov  byte ptr [rdi + rcx + 2], 'x'
    mov  byte ptr [rdi + rcx + 3], 0
    # Probe resolution order: <dir>/<name>.ax, vendor/<name>.ax, features/<name>.ax, std/<name>.ax, core/<name>.ax
    mov  rax, r15
    shl  rax, 6
    lea  r12, [rsp + 256 + rax]      # queue slot (64B)
    # 1. Try <dir>/<name>.ax
    mov  rdi, r12; lea rsi, [rsp + 0]; mov rdx, 30; call mod_copy_cstr
    lea  rdi, [r12 + rax]; lea rsi, [MOD_PATH_BUF]; mov rdx, 30; call mod_copy_cstr
    mov  rdi, r12; lea rsi, [MOD_DIR_BUF]; mov rdx, 8; call read_file_all
    test rax, rax; jns .mv_u_ok
    # 2. Try vendor/<name>.ax
    mov  rdi, r12; lea rsi, [s_pfx_vendor]; mov rdx, 16; call mod_copy_cstr
    lea  rdi, [r12 + rax]; lea rsi, [MOD_PATH_BUF]; mov rdx, 44; call mod_copy_cstr
    mov  rdi, r12; lea rsi, [MOD_DIR_BUF]; mov rdx, 8; call read_file_all
    test rax, rax; jns .mv_u_ok
    # 3. Try features/<name>.ax
    mov  rdi, r12; lea rsi, [s_pfx_feat]; mov rdx, 16; call mod_copy_cstr
    lea  rdi, [r12 + rax]; lea rsi, [MOD_PATH_BUF]; mov rdx, 44; call mod_copy_cstr
    mov  rdi, r12; lea rsi, [MOD_DIR_BUF]; mov rdx, 8; call read_file_all
    test rax, rax; jns .mv_u_ok
    # 4. Try std/<name>.ax
    mov  rdi, r12; lea rsi, [s_pfx_std]; mov rdx, 16; call mod_copy_cstr
    lea  rdi, [r12 + rax]; lea rsi, [MOD_PATH_BUF]; mov rdx, 44; call mod_copy_cstr
    mov  rdi, r12; lea rsi, [MOD_DIR_BUF]; mov rdx, 8; call read_file_all
    test rax, rax; jns .mv_u_ok
    # 5. Try core/<name>.ax
    mov  rdi, r12; lea rsi, [s_pfx_core]; mov rdx, 16; call mod_copy_cstr
    lea  rdi, [r12 + rax]; lea rsi, [MOD_PATH_BUF]; mov rdx, 44; call mod_copy_cstr
    mov  rdi, r12; lea rsi, [MOD_DIR_BUF]; mov rdx, 8; call read_file_all
    test rax, rax; js .mv_skip_ln
.mv_u_ok:
    inc  r15
    jmp  .mv_skip_ln

.mv_skip_ln:
    cmp  r14, r13
    jge  .mv_recurse
    cmp  byte ptr [MOD_TMP_BUF + r14], 10
    je   .mv_snl
    inc  r14
    jmp  .mv_skip_ln
.mv_snl:
    inc  r14
    jmp  .mv_scan

.mv_recurse:
    xor  r14, r14
.mv_rl:
    cmp  r14, r15
    jge  .mv_mark_done
    mov  rax, r14
    shl  rax, 6
    lea  rdi, [rsp + 256 + rax]
    call mod_visit
    test rax, rax
    js   .mv_ret
    inc  r14
    jmp  .mv_rl

.mv_mark_done:
    imul rcx, rbx, MOD_STRIDE
    mov  qword ptr [MOD_TBL + rcx + 128], 2    # state = DONE
.mv_ok:
    xor  rax, rax
    jmp  .mv_ret
.mv_cycle:
    mov  qword ptr [MOD_CYCLE_ERR], 1
    mov  rax, -2
    jmp  .mv_ret
.mv_read_err:
    mov  rax, -1
.mv_ret:
    add  rsp, 512
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# load_ax_with_imports(rdi = root_path, rsi = dst_buf, rdx = max_len)
#   -> rax = merged byte len (>=0), -1 read error, -2 circular import error
.global load_ax_with_imports
load_ax_with_imports:
    mov  qword ptr [MOD_COUNT], 0
    mov  qword ptr [MOD_CYCLE_ERR], 0
    mov  qword ptr [MOD_MERGED_PTR], rsi
    mov  qword ptr [MOD_MERGED_LEN], 0
    mov  qword ptr [MOD_MERGED_MAX], rdx
    mov  byte ptr [rsi], 0
    call mod_visit
    test rax, rax
    js   .lawi_err
    mov  rax, qword ptr [MOD_MERGED_LEN]
    ret
.lawi_err:
    ret
