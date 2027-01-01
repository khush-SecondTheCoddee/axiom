# Axiom (`.ax`) Language Specification — v7.0.0

## 1. Design Goals
- **Zero external runtime / zero libc**: pure static machine-code executables on Linux `x86_64` (full native v5–v7 language + `std_rt.s` + `tls13_rt.s`) and `arm64` (plus native AArch64 host-side compiler `asm_arm64/axiom_arm64.s`), WASI WebAssembly `.wasm`, Mach-O 64 (`LC_MAIN`), and PE32+.
- **Security by construction**: 120 static, semantic, ownership, cross-function borrow (`AX021`–`AX026`, `AX029`), split-string return taint (`AX051`–`AX054`), secret-entropy (`AX061`), timing-safe (`AX063`), capability, and effect rules (`AX001`–`AX120`).
- **Debuggability & tooling**: per-statement DWARF v4 `.debug_line` (`-g`), CFG dead-function elimination, linear-scan register tracking, typed AST (`axiom ast`), and stdio LSP v5.0.0 (workspace cross-module `definition`, `rename`, `hover`, `completion`).
- **Human-reviewable by default**: automatic `CODEINFO.md` plain-English translation on every `build` and `doc`.
- **AI-native tooling**: deterministic JSON diagnostics (`line:col`), audit-logged suppressions, stdio LSP (`axiom lsp`), AST dump (`axiom ast`), formatter (`axiom fmt`), and sub-millisecond `axiom run`.

## 2. Lexical Grammar
- **Identifiers**: ASCII letters/underscore or UTF-8 bytes `>= 0x80`, followed by ASCII alphanumerics, underscore, or UTF-8 bytes `>= 0x80`.
- **Comments**: `//` line comments, `/* ... */` block comments, `///` doc comments (comments are strictly separated before analysis and never trigger code rules).
- **Strings**: `"..."` with backslash escapes (`\"`, `\\`, `\n`, `\t`), and raw strings `r"..."` with no escape processing.
- **Suppressions**: `// axiom-ignore: AXxxx reason: <why>` and `@allow(AXxxx, "<why>")`. A non-empty reason is mandatory; unreasoned suppressions are ignored and audit-logged.

## 3. Types & Declarations
- **Primitives (grammar & checker)**: `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, `usize`, `f32`, `f64`, `bool`, `char`, `Str`, `Unit`, `Tainted<T>`, `Sanitized<T>`, `Secret<T>`, `Result<T, E>`, `Option<T>`.
- **Composites & Polymorphism**: `struct`, `enum` (tagged payloads), `impl`, `trait`, `impl Trait for Struct`, `dyn Trait` fat pointers, closures (`|x| expr`, `move |p, q| expr`, block-body), monomorphized generics `<T>`, `match`, `pub`, `const`, `let [mut]`, `fn`, `test "..." { ... }`, `import "file.ax";`, `use mod;`.
- **Effects & Capabilities**:
  - Effects: `eff [pure | io.read | io.write | net | proc | env | clock | rand | alloc | crypto]`.
  - Capabilities: `cap FsRead | FsWrite | Net | Proc | Env | Clock | Rand` (`cap All` / `cap Root` are forbidden by `AX048`).
  - Contracts: `pre <expr>`, `post <expr>`, `budget alloc <n>`.

## 4. Direct Machine-Code Emitters & Runtimes
- **Linux `x86_64` ELF64 (`asm/codegen_lang.s`, `asm/codegen.s`)**: Full native lowering for structs, tagged enums, `Result`/`Option`, `match`, generics, `trait`/`dyn` vtables, environment-capturing closures, `if`/`while`/`loop`/`for`/`break`/`continue`, `&&`/`||`, indirect fn pointers, constant folding, branchless `const_time_eq`, `O(1)` sums, and runtime `CPUID` AVX2 → `x86-64-v1` fallback. Optional `-g` appends DWARF v4 `.debug_line` (`asm/debug_elf.s`).
- **Zero-libc PIC Runtimes (`asm/std_rt.s`, `asm/tls13_rt.s`)**: SHA-256, HMAC-SHA256, `getrandom` CSPRNG, UTF-8, JSON int parse, `mmap` arena/`Vec`/`Map`, file I/O, OS threads (`clone`+`futex`), `epoll` async I/O, TCP loopback HTTP/1.1, Prime Sieve, MatMul, FIPS 197 **AES-128**, NIST SP 800-38D **AES-128-GCM** (branchless tag verify), RFC 8446 **HKDF-Expand-Label + TLS 1.3 `TLSCiphertext` record framing**, and **ASN.1 DER X.509 v3 parser** (full OS PKI root-CA chains & X25519 handshakes can link OpenSSL/rustls via `extern "C"` FFI).
- **Linux `arm64` ELF64 (`asm/codegen_arm64.s`, `asm/codegen_arm64_v6.s`)**: Native ARM64 lowering for `struct`, `enum`, `Result`/`Option`, `match`, generic `<T>`, and branchless `const_time_eq` (`EM_AARCH64 = 183`), executed natively on `ubuntu-24.04-arm` (zero QEMU).
- **Native AArch64 Host-Side Compiler (`asm_arm64/axiom_arm64.s`)**: Standalone pure ARM64 assembly compiler supporting `--version`, comment-immune `check`, and `build` emitting static `EM_AARCH64` ELF64 + `CODEINFO.md` natively on ARM64 Linux.
- **WASI WebAssembly (`asm/codegen_wasm.s`, `asm/codegen_wasm_v6.s`)**: `print`, branchless `const_time_eq`, and `struct`/`enum`/`match`/generics lowering.
- **macOS Mach-O 64, Windows PE32+ & C FFI (`asm/codegen_extra.s`, `asm/codegen_ffi.s`)**: `MH_MAGIC_64` + `LC_MAIN` (verified with `otool` on `macos-latest`), PE32+ (`DllCharacteristics=0x8160`, executed natively on `windows-latest`), and System V AMD64 `ET_REL` object emission (`axiom build-obj`).

> See [ROADMAP.md](ROADMAP.md) for full checklist status.
