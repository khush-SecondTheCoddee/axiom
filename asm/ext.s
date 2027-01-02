.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v8.0.0 — User Extensibility: Custom Libraries, Dependencies & Features
# Pure x86-64 assembly (zero libc, zero external tools):
#   - ./axiom new-lib <name>           Scaffold custom library (<name>/lib.ax, axiom.toml, axiom.lock)
#   - ./axiom new-feature <name>       Scaffold feature plugin (features/<name>.ax)
#   - ./axiom add <name> <path.ax>     Security-gate (120 checks), vendor into vendor/<name>.ax,
#                                      update axiom.toml & pin FNV-1a 64-bit hash in axiom.lock
# ------------------------------------------------------------------

.section .bss
.align 8
EXT_BUF:        .skip 131072
EXT_OUT:        .skip 16384
EXT_OUT_LEN:    .skip 8
EXT_PATH:       .skip 512
EXT_LOCK_BUF:   .skip 16384
EXT_TOML_BUF:   .skip 16384

.section .rodata
ext_d_vendor:   .asciz "vendor"
ext_d_feat:     .asciz "features"
ext_f_toml:     .asciz "axiom.toml"
ext_f_lock:     .asciz "axiom.lock"
ext_s_slash:    .asciz "/"
ext_s_ax:       .asciz ".ax"
ext_s_libax:    .asciz "/lib.ax"
ext_s_ltoml:    .asciz "/axiom.toml"
ext_s_llock:    .asciz "/axiom.lock"
ext_s_v_pfx:    .asciz "vendor/"
ext_s_f_pfx:    .asciz "features/"

# Template fragments for `new-lib <name>`
nl_mod1:        .asciz "mod "
nl_mod2:        .asciz ";\n\n/// Custom Axiom library `"
nl_mod3:        .asciz "` — compile as shared lib with:\n"
nl_mod4:        .asciz "///   ./axiom build "
nl_mod5:        .asciz "/lib.ax --shared -o lib"
nl_mod6:        .asciz ".so\n"
nl_mod7:        .asciz "///   ./axiom build "
nl_mod8:        .asciz "/lib.ax --target arm64 --shared -o lib"
nl_mod9:        .asciz "_a64.so\n\n"
nl_fn1:         .asciz "/// Returns library API version.\npub fn "
nl_fn2:         .asciz "_version() -> i64\n  eff [pure]\n{\n  return 1;\n}\n\n"
nl_fn3:         .asciz "/// Adds two 64-bit integers.\npub fn "
nl_fn4:         .asciz "_add(a: i64, b: i64) -> i64\n  eff [pure]\n{\n  return a + b;\n}\n\n"
nl_fn5:         .asciz "/// Custom transform hook — replace with your own logic.\npub fn "
nl_fn6:         .asciz "_transform(x: i64) -> i64\n  eff [pure]\n{\n  return (x * 2) + 1;\n}\n"

nl_toml1:       .asciz "[package]\nname = \""
nl_toml2:       .asciz "\"\nversion = \"0.1.0\"\nkind = \"lib\"\nentry = \"lib.ax\"\n\n[dependencies]\n\n[features]\ndefault = []\n"

# Template fragments for `new-feature <name>`
nf_1:           .asciz "mod feat_"
nf_2:           .asciz ";\n\n/// Custom Axiom Feature Plugin: "
nf_3:           .asciz "\n/// Import anywhere with:  use "
nf_4:           .asciz ";\n/// Optional native C/OS bridge: declare extern \"C\" fn and link with `axiom build-obj`.\n\n"
nf_5:           .asciz "/// Reports whether custom feature `"
nf_6:           .asciz "` is compiled in.\npub fn "
nf_7:           .asciz "_enabled() -> i64\n  eff [pure]\n{\n  return 1;\n}\n\n"
nf_8:           .asciz "/// Entry hook for feature `"
nf_9:           .asciz "` — add your syscalls, protocol, or FFI logic here.\npub fn "
nf_10:          .asciz "_run(arg: i64) -> i64\n  eff [pure]\n{\n  return arg;\n}\n\n"
nf_11:          .asciz "/// Safe path helper enforcing AX053 for feature I/O.\npub fn "
nf_12:          .asciz "_safe_path(p: Str) -> Str\n  eff [pure]\n{\n  return sanitize_path(p);\n}\n"

# Lockfile / manifest append fragments for `add <name> <path.ax>`
ad_lock1:       .asciz "\n[[dependency]]\nname = \""
ad_lock2:       .asciz "\"\npath = \"vendor/"
ad_lock3:       .asciz ".ax\"\nfnv64 = \"0x"
ad_lock4:       .asciz "\"\n"
ad_toml_hdr:    .asciz "\n[dependencies]\n"
ad_toml_e1:     .asciz " = { path = \"vendor/"
ad_toml_e2:     .asciz ".ax\" }\n"
ad_toml_dep:    .asciz "[dependencies]"

ext_m_nlib:     .asciz "Created custom Axiom library package `"
ext_m_nlib2:    .asciz "/` (lib.ax, axiom.toml, axiom.lock).\n"
ext_m_nfeat:    .asciz "Created custom feature plugin `"
ext_m_nfeat2:   .asciz "` — import with `use <name>;`.\n"
ext_m_add1:     .asciz "Vendored verified dependency `"
ext_m_add2:     .asciz "` -> vendor/"
ext_m_add3:     .asciz ".ax (FNV-1a pinned in axiom.lock).\n"
ext_m_add_bad:  .asciz "Refused dependency: failed Axiom 120-check security gate.\n"
ext_m_err:      .asciz "Error: failed to read/write extension files.\n"
ext_m_usage:    .asciz "Usage: ./axiom new-lib <name> | new-feature <name> | add <name> <path.ax>\n"
ext_m_lockpfx:  .asciz "# Axiom content-addressed lockfile (FNV-1a 64-bit)\nlock_version = 1\n"
ext_m_lockh:    .asciz "content_fnv64 = \"0x"

.text

# Helper: mkdir(rdi=path, esi=0755)
ext_mkdir:
    mov  esi, 493
    mov  eax, 83                    # sys_mkdir
    syscall
    ret

# Helper: FNV-1a 64-bit(rdi=buf, rsi=len) -> rax
ext_fnv64:
    mov  rax, 0xcbf29ce484222325
    mov  r8,  0x100000001b3
    xor  rcx, rcx
.ef_l:
    cmp  rcx, rsi; jge .ef_d
    movzx rdx, byte ptr [rdi + rcx]
    xor  rax, rdx
    imul rax, r8
    inc  rcx; jmp .ef_l
.ef_d:
    ret

# Helper: append 16 lowercase hex digits of rdx into EXT_OUT[EXT_OUT_LEN]
ext_append_hex64:
    mov  r9, qword ptr [EXT_OUT_LEN]
    mov  rcx, 16
.eh_l:
    rol  rdx, 4
    mov  al, dl; and al, 0x0f
    cmp  al, 10; jl .eh_d
    add  al, ('a' - 10); jmp .eh_s
.eh_d:
    add  al, '0'
.eh_s:
    mov  byte ptr [EXT_OUT + r9], al
    inc  r9; dec rcx; jnz .eh_l
    mov  byte ptr [EXT_OUT + r9], 0
    mov  qword ptr [EXT_OUT_LEN], r9
    ret

.macro EA sym
    lea rdi, [EXT_OUT]; lea rsi, [EXT_OUT_LEN]; lea rdx, [\sym]; call buf_append_cstr
.endm
.macro EA_R reg
    lea rdi, [EXT_OUT]; lea rsi, [EXT_OUT_LEN]; mov rdx, \reg; call buf_append_cstr
.endm

# ------------------------------------------------------------------
# cmd_new_lib(rdi = name) -> exit code 0/1
# ------------------------------------------------------------------
.global cmd_new_lib
cmd_new_lib:
    push rbx; push r12
    mov  r12, rdi
    test r12, r12; jz .cnl_err
    cmp  byte ptr [r12], 0; je .cnl_err

    # mkdir <name>
    mov  rdi, r12; call ext_mkdir

    # 1. Build <name>/lib.ax
    mov  qword ptr [EXT_OUT_LEN], 0
    EA nl_mod1; EA_R r12; EA nl_mod2; EA_R r12; EA nl_mod3
    EA nl_mod4; EA_R r12; EA nl_mod5; EA_R r12; EA nl_mod6
    EA nl_mod7; EA_R r12; EA nl_mod8; EA_R r12; EA nl_mod9
    EA nl_fn1; EA_R r12; EA nl_fn2
    EA nl_fn3; EA_R r12; EA nl_fn4
    EA nl_fn5; EA_R r12; EA nl_fn6

    # Path = <name>/lib.ax
    mov  qword ptr [EXT_PATH], 0
    mov  rbx, 0
    lea  rdi, [EXT_PATH]; push rbx; mov qword ptr [rsp], 0
    mov  rsi, rsp; mov rdx, r12; call buf_append_cstr
    lea  rdi, [EXT_PATH]; mov rsi, rsp; lea rdx, [ext_s_libax]; call buf_append_cstr
    pop  rax

    lea  rdi, [EXT_PATH]; lea rsi, [EXT_OUT]; mov rdx, qword ptr [EXT_OUT_LEN]; mov rcx, 420
    call write_file_all
    test rax, rax; js .cnl_err

    # Compute FNV-1a hash of lib.ax for axiom.lock
    lea  rdi, [EXT_OUT]; mov rsi, qword ptr [EXT_OUT_LEN]; call ext_fnv64
    push rax

    # 2. Build <name>/axiom.toml
    mov  qword ptr [EXT_OUT_LEN], 0
    EA nl_toml1; EA_R r12; EA nl_toml2
    push 0
    lea  rdi, [EXT_PATH]; mov rsi, rsp; mov rdx, r12; call buf_append_cstr
    lea  rdi, [EXT_PATH]; mov rsi, rsp; lea rdx, [ext_s_ltoml]; call buf_append_cstr
    pop  rax
    lea  rdi, [EXT_PATH]; lea rsi, [EXT_OUT]; mov rdx, qword ptr [EXT_OUT_LEN]; mov rcx, 420
    call write_file_all

    # 3. Build <name>/axiom.lock
    pop  r10                        # hash
    mov  qword ptr [EXT_OUT_LEN], 0
    push r10
    EA ext_m_lockpfx; EA ext_m_lockh
    pop  rdx; call ext_append_hex64
    EA ad_lock4
    push 0
    lea  rdi, [EXT_PATH]; mov rsi, rsp; mov rdx, r12; call buf_append_cstr
    lea  rdi, [EXT_PATH]; mov rsi, rsp; lea rdx, [ext_s_llock]; call buf_append_cstr
    pop  rax
    lea  rdi, [EXT_PATH]; lea rsi, [EXT_OUT]; mov rdx, qword ptr [EXT_OUT_LEN]; mov rcx, 420
    call write_file_all

    lea  rdi, [ext_m_nlib]; call print_cstr
    mov  rdi, r12; call print_cstr
    lea  rdi, [ext_m_nlib2]; call print_cstr
    xor  eax, eax
    pop  r12; pop rbx; ret
.cnl_err:
    lea  rdi, [ext_m_err]; call eprint_cstr
    mov  eax, 1
    pop  r12; pop rbx; ret

# ------------------------------------------------------------------
# cmd_new_feature(rdi = name) -> exit code 0/1
# ------------------------------------------------------------------
.global cmd_new_feature
cmd_new_feature:
    push rbx; push r12
    mov  r12, rdi
    test r12, r12; jz .cnf_err
    cmp  byte ptr [r12], 0; je .cnf_err

    lea  rdi, [ext_d_feat]; call ext_mkdir

    mov  qword ptr [EXT_OUT_LEN], 0
    EA nf_1; EA_R r12; EA nf_2; EA_R r12; EA nf_3; EA_R r12; EA nf_4
    EA nf_5; EA_R r12; EA nf_6; EA_R r12; EA nf_7
    EA nf_8; EA_R r12; EA nf_9; EA_R r12; EA nf_10
    EA nf_11; EA_R r12; EA nf_12

    push 0
    lea  rdi, [EXT_PATH]; mov rsi, rsp; lea rdx, [ext_s_f_pfx]; call buf_append_cstr
    lea  rdi, [EXT_PATH]; mov rsi, rsp; mov rdx, r12; call buf_append_cstr
    lea  rdi, [EXT_PATH]; mov rsi, rsp; lea rdx, [ext_s_ax]; call buf_append_cstr
    pop  rax

    lea  rdi, [EXT_PATH]; lea rsi, [EXT_OUT]; mov rdx, qword ptr [EXT_OUT_LEN]; mov rcx, 420
    call write_file_all
    test rax, rax; js .cnf_err

    lea  rdi, [ext_m_nfeat]; call print_cstr
    lea  rdi, [EXT_PATH]; call print_cstr
    lea  rdi, [ext_m_nfeat2]; call print_cstr
    xor  eax, eax
    pop  r12; pop rbx; ret
.cnf_err:
    lea  rdi, [ext_m_err]; call eprint_cstr
    mov  eax, 1
    pop  r12; pop rbx; ret

# ------------------------------------------------------------------
# cmd_add_dep(rdi = name, rsi = src_path) -> exit code 0/1
# ------------------------------------------------------------------
.global cmd_add_dep
cmd_add_dep:
    push rbx; push r12; push r13; push r14
    mov  r12, rdi                   # dep name
    mov  r13, rsi                   # source file path

    # Read dependency source file
    mov  rdi, r13; lea rsi, [EXT_BUF]; mov rdx, 131072; call read_file_all
    test rax, rax; js .cad_err
    mov  r14, rax                   # len

    # Security gate: run all 120 checks before vendoring!
    lea  rdi, [EXT_BUF]; mov rsi, r14; call run_all_checks
    cmp  qword ptr [ERR_COUNT], 0
    je   .cad_ok
    lea  rdi, [ext_m_add_bad]; call eprint_cstr
    mov  eax, 1
    jmp  .cad_ret

.cad_ok:
    # Ensure vendor/ exists and write vendor/<name>.ax
    lea  rdi, [ext_d_vendor]; call ext_mkdir
    push 0
    lea  rdi, [EXT_PATH]; mov rsi, rsp; lea rdx, [ext_s_v_pfx]; call buf_append_cstr
    lea  rdi, [EXT_PATH]; mov rsi, rsp; mov rdx, r12; call buf_append_cstr
    lea  rdi, [EXT_PATH]; mov rsi, rsp; lea rdx, [ext_s_ax]; call buf_append_cstr
    pop  rax
    lea  rdi, [EXT_PATH]; lea rsi, [EXT_BUF]; mov rdx, r14; mov rcx, 420
    call write_file_all
    test rax, rax; js .cad_err

    # Compute content-addressed FNV-1a 64-bit hash
    lea  rdi, [EXT_BUF]; mov rsi, r14; call ext_fnv64
    mov  rbx, rax

    # Append dependency entry to axiom.lock (create if missing)
    mov  qword ptr [EXT_OUT_LEN], 0
    lea  rdi, [ext_f_lock]; lea rsi, [EXT_LOCK_BUF]; mov rdx, 16000; call read_file_all
    test rax, rax; js .cad_new_lock
    mov  r8, rax
    xor  rcx, rcx
.cad_cl:
    cmp  rcx, r8; jge .cad_lapp
    mov  dl, byte ptr [EXT_LOCK_BUF + rcx]
    mov  byte ptr [EXT_OUT + rcx], dl
    inc  rcx; jmp .cad_cl
.cad_lapp:
    mov  qword ptr [EXT_OUT_LEN], r8
    jmp  .cad_lwr
.cad_new_lock:
    EA ext_m_lockpfx
.cad_lwr:
    EA ad_lock1; EA_R r12; EA ad_lock2; EA_R r12; EA ad_lock3
    mov  rdx, rbx; call ext_append_hex64
    EA ad_lock4
    lea  rdi, [ext_f_lock]; lea rsi, [EXT_OUT]; mov rdx, qword ptr [EXT_OUT_LEN]; mov rcx, 420
    call write_file_all

    # Append [dependencies] entry to axiom.toml if present
    lea  rdi, [ext_f_toml]; lea rsi, [EXT_TOML_BUF]; mov rdx, 16000; call read_file_all
    test rax, rax; js .cad_msg
    mov  r8, rax
    mov  byte ptr [EXT_TOML_BUF + r8], 0
    mov  qword ptr [EXT_OUT_LEN], r8
    xor  rcx, rcx
.cad_ct:
    cmp  rcx, r8; jge .cad_tchk
    mov  dl, byte ptr [EXT_TOML_BUF + rcx]
    mov  byte ptr [EXT_OUT + rcx], dl
    inc  rcx; jmp .cad_ct
.cad_tchk:
    lea  rdi, [EXT_TOML_BUF]; lea rsi, [ad_toml_dep]; call str_contains
    test rax, rax; jnz .cad_tadd
    EA ad_toml_hdr
.cad_tadd:
    EA_R r12; EA ad_toml_e1; EA_R r12; EA ad_toml_e2
    lea  rdi, [ext_f_toml]; lea rsi, [EXT_OUT]; mov rdx, qword ptr [EXT_OUT_LEN]; mov rcx, 420
    call write_file_all

.cad_msg:
    lea  rdi, [ext_m_add1]; call print_cstr
    mov  rdi, r12; call print_cstr
    lea  rdi, [ext_m_add2]; call print_cstr
    mov  rdi, r12; call print_cstr
    lea  rdi, [ext_m_add3]; call print_cstr
    xor  eax, eax
    jmp  .cad_ret
.cad_err:
    lea  rdi, [ext_m_err]; call eprint_cstr
    mov  eax, 1
.cad_ret:
    pop  r14; pop r13; pop r12; pop rbx; ret
