# Axiom (`.ax`) Language Specification — v8.2.0

## 1. Design Goals
- **Zero external runtime / zero libc**: pure static machine-code executables and `ET_DYN` shared libraries on Linux `x86_64` (full native v5–v8 language + `std_rt.s` + `tls13_rt.s` + `ui_rt.s`) and `arm64` (incl. Android `arm64-v8a` APKs & native host-side compiler `asm_arm64/axiom_arm64.s`), WASI WebAssembly `.wasm`, Mach-O 64 (`LC_MAIN`), and PE32+.
- **Security by construction**: 120 static, semantic, ownership, cross-function borrow (`AX021`–`AX026`, `AX029`), split-string return taint (`AX051`–`AX054`), secret-entropy (`AX061`), timing-safe (`AX063`), capability, and effect rules (`AX001`–`AX120`), with `--strict` warning-as-error gating.
- **User extensibility**: first-class custom libraries (`new-lib`), custom feature plugins (`new-feature`), and security-gated offline vendoring (`add` → `vendor/` + FNV-1a `axiom.lock`) with zero external runtime.
- **Debuggability & tooling**: per-statement DWARF v4 `.debug_line` (`-g`), CFG dead-function elimination, linear-scan register tracking, typed AST (`axiom ast`), and stdio LSP v5.0.0 (workspace cross-module `definition`, `rename`, `hover`, `completion`).
- **Human-reviewable by default**: automatic `CODEINFO.md` plain-English translation on every `build` and `doc`.
- **AI-native tooling**: deterministic JSON diagnostics (`line:col`), audit-logged suppressions, stdio LSP (`axiom lsp`), AST dump (`axiom ast`), formatter (`axiom fmt`), and sub-millisecond `axiom run`.

## 2. Lexical Grammar
- **Identifiers**: ASCII letters/underscore or UTF-8 bytes `>= 0x80`, followed by ASCII alphanumerics, underscore, or UTF-8 bytes `>= 0x80`.
- **Comments**: `//` line comments, `/* ... */` block comments, `///` doc comments (comments are strictly separated before analysis and never trigger code rules).
- **Strings**: `"..."` with backslash escapes (`\"`, `\\`, `\n`, `\t`), and raw strings `r"..."` with no escape processing.
- **Suppressions**: `// axiom-ignore: AXxxx reason: <why>` and `@allow(AXxxx, "<why>")`. A non-empty reason is mandatory; unreasoned suppressions are ignored and audit-logged.

## 3. Types, Declarations & Module Resolution
- **Primitives (grammar & checker)**: `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, `usize`, `f32`, `f64`, `bool`, `char`, `Str`, `Unit`, `Tainted<T>`, `Sanitized<T>`, `Secret<T>`, `Result<T, E>`, `Option<T>`.
- **Composites & Polymorphism**: `struct`, `enum` (tagged payloads), `impl`, `trait`, `impl Trait for Struct`, `dyn Trait` fat pointers, closures (`|x| expr`, `move |p, q| expr`, block-body), monomorphized generics `<T>`, `match`, `pub`, `const`, `let [mut]`, `fn`, `test "..." { ... }`, `import "file.ax";`, `use mod;`.
- **Effects & Capabilities**:
  - Effects: `eff [pure | io.read | io.write | net | proc | env | clock | rand | alloc | crypto]`.
  - Capabilities: `cap FsRead | FsWrite | Net | Proc | Env | Clock | Rand` (`cap All` / `cap Root` are forbidden by `AX048`).
  - Contracts: `pre <expr>`, `post <expr>`, `budget alloc <n>`.
- **Module Search Order (`asm/modules.s`)**:
  1. `<dir>/<name>.ax` (local module)
  2. `vendor/<name>.ax` (vendored dependency pinned via `axiom add` / `axiom.lock`)
  3. `features/<name>.ax` (custom feature plugin scaffolded via `axiom new-feature`)
  4. `std/<name>.ax` / `core/<name>.ax` (standard library)
- **Strict Check Flag**: `./axiom check <file.ax> --strict --json` returns non-zero if any error **or** warning is emitted.

## 4. Direct Machine-Code Emitters & Runtimes
- **Linux `x86_64` ELF64 (`asm/codegen_lang.s`, `asm/codegen.s`)**: Full native lowering for structs, tagged enums, `Result`/`Option`, `match`, generics, `trait`/`dyn` vtables, environment-capturing closures, `if`/`while`/`loop`/`for`/`break`/`continue`, `&&`/`||`, indirect fn pointers, constant folding, branchless `const_time_eq`, `O(1)` sums, and runtime `CPUID` AVX2 → `x86-64-v1` fallback. Optional `-g` appends DWARF v4 `.debug_line` (`asm/debug_elf.s`).
- **Zero-libc PIC Runtimes (`asm/std_rt.s`, `asm/tls13_rt.s`, `asm/ui_rt.s`)**: SHA-256, HMAC-SHA256, `getrandom` CSPRNG, UTF-8, JSON int parse, `mmap` arena/`Vec`/`Map`, file I/O, OS threads (`clone`+`futex`), `epoll` async I/O, TCP loopback HTTP/1.1, Prime Sieve, MatMul, FIPS 197 **AES-128**, NIST SP 800-38D **AES-128-GCM** (branchless tag verify), RFC 8446 **HKDF-Expand-Label + TLS 1.3 `TLSCiphertext` record framing**, **ASN.1 DER X.509 v3 parser**, and Linux GUI/IPC syscalls (`memfd_create=319`, `ftruncate=77`, `sendmsg=46`/`recvmsg=47` with `SCM_RIGHTS`, `clock_gettime=228`).
- **Shared Library Emitter (`--shared`, `asm/codegen_so.s`)**: Emits strict W^X (`R E` / `RW`), `0x10000`-aligned ELF64 `ET_DYN` `.so` files for both `x86_64` and `arm64` (`--target arm64 --shared`), callable from C, Python (`ctypes`), Android JNI, Node, or Rust.
  - Current fixed limits: up to **16 exported functions** (`CSO_MAX_FN`), **32 constants** (`CSO_MAX_CONST`), **16 variables** (`CSO_MAX_VAR`, 6 params + locals).
  - Non-overlapping dynamic tables: `.dynsym` at `0x0200` (`(1 + N) * 24 B`), `.dynstr` at `0x0400` (`2 KB`), and SysV `.hash` at `0x0C00` (`nbucket = 7`).
  - Tip: use `readelf -W --dyn-syms` when inspecting symbol names longer than 21 characters.
- **Linux `arm64` ELF64 (`asm/codegen_arm64.s`, `asm/codegen_arm64_v6.s`)**: Native ARM64 lowering for `struct`, `enum`, `Result`/`Option`, `match`, generic `<T>`, and branchless `const_time_eq` (`EM_AARCH64 = 183`, `p_align = 0x10000`), executed natively on `ubuntu-24.04-arm` (zero QEMU).
- **Native AArch64 Host-Side Compiler (`asm_arm64/axiom_arm64.s`)**: Standalone pure ARM64 assembly compiler supporting `--version`, comment-immune `check`, and `build` emitting static `EM_AARCH64` ELF64 + `CODEINFO.md` natively on ARM64 Linux.
- **WASI WebAssembly (`asm/codegen_wasm.s`, `asm/codegen_wasm_v6.s`)**: `print`, branchless `const_time_eq`, and `struct`/`enum`/`match`/generics lowering.
- **macOS Mach-O 64, Windows PE32+ & C FFI (`asm/codegen_extra.s`, `asm/codegen_ffi.s`)**: `MH_MAGIC_64` + `LC_MAIN` (verified with `otool` on `macos-latest`), PE32+ (`DllCharacteristics=0x8160`, executed natively on `windows-latest`), and System V AMD64 `ET_REL` object emission (`axiom build-obj`, incl. 5th/6th args `r8`/`r9`).

## 5. ABI-Accurate Filesystem Flags (`std/fs.ax`)
Linux `openat` flag bitmasks differ between AArch64 and x86-64; Axiom exposes explicit constants for both:

| Flag | AArch64 Value (`std/fs.ax`) | x86-64 Value (`std/fs.ax`) |
| --- | --- | --- |
| `O_DIRECTORY` | `0x4000` (`16384`) | `0x10000` (`65536`, `O_DIRECTORY_X64`) |
| `O_NOFOLLOW` | `0x8000` (`32768`) | `0x20000` (`131072`, `O_NOFOLLOW_X64`) |
| `O_DIRECT` | `0x10000` (`65536`) | `0x4000` (`16384`, `O_DIRECT_X64`) |
| `O_LARGEFILE` | `0x20000` (`131072`) | `0x8000` (`32768`, `O_LARGEFILE_X64`) |

## 6. Universal GUI, `AXUI v1` & Zero-Copy Framebuffer ABI
- **Display Backends**: `std/ui_wayland.ax` (Wayland LE wire framing + `memfd` double-buffered `ARGB8888`), `std/ui_x11.ax` (X11 / Termux-X11 fallback), `std/ui_axui.ax` (`AXUI v1` binary IPC protocol: `"AXUI"` 4B magic, `version=1`, `opcode: u8`, `flags: u16`, `payload_len: u32`, `seq: u32`), and `std/ui_ffi.ax` (`ffi/ui_bridge.h`).
- **Stride-Aware Rendering (`std/ui_draw.ax`, `std/ui_scene.ax`, `std/ui.ax`)**: `Canvas` supports both `mmap`-backed allocation and `Canvas.from_raw(ptr, width, height, stride_bytes)` for zero-copy drawing into caller-owned memory (`AndroidBitmap_lockPixels` / `AHardwareBuffer_lock`), with clip bounds, source-over alpha, 8×16 bitmap font, `SceneNode`/`DirtyRect` damage tracking, flex layout, dark/light `Theme`, and 10 widgets.
- **Axiom FM Zero-Copy & Pipe ABI (`asm_arm64/axfm_fb_arm64.s`, `asm/axfm_fb_rt.s`)**:
  - Standalone: `--fb <W> <H> --root <dir>` (default `480×800`, dynamic `SYS_MMAP`, emits exact `W * H * 4` `ARGB8888` bytes per frame; `T x y`, `M x y`, `U`, `Q` commands on stdin).
  - Shared library (`libaxfm.so`): `ax_fb_init(int w, int h, const char* root)`, `ax_fb_touch(int type, int x, int y)`, `ax_fb_render(void* pixels, int stride_bytes)` (returns `0` when static/clean, `1` after redraw).

> See [ROADMAP.md](ROADMAP.md), [docs/EXTENDING.md](docs/EXTENDING.md), [apps/README.md](apps/README.md), and [android/README.md](android/README.md) for full details.
