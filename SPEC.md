# Axiom (`.ax`) Language Specification — v5.0.0

## 1. Design Goals
- **Zero external runtime / zero libc**: pure static machine-code executables on Linux `x86_64` (full native v5 language + `std_rt.s`) and `arm64`, plus WASI WebAssembly `.wasm`, Mach-O 64 (`LC_MAIN`), and PE32+.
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
- **Composites (grammar & AST)**: `struct`, `enum`, `trait`, `pub`, `const`, `let [mut]`, `fn`, `test "..." { ... }`, `import "file.ax";`, `use mod;`.
- **Effects & Capabilities**:
  - Effects: `eff [pure | io.read | io.write | net | proc | env | clock | rand | alloc]`.
  - Capabilities: `cap FsRead | FsWrite | Net | Proc | Env | Clock | Rand` (`cap All` / `cap Root` are forbidden by `AX048`).
  - Contracts: `pre <expr>`, `post <expr>`, `budget alloc <n>`.

## 4. Direct Machine-Code Emitters (Current Implementation Scope)
- **Linux `x86_64` ELF64 (`asm/codegen.s`)**: `const`, `let`, `print`, `escape_html` (incl. `&#39;`), constant folding (`+`, `-`, `*`, `/`, `%`), branchless `const_time_eq`, `O(1)` linear sums, and runtime `CPUID` AVX2 → `x86-64-v1` `cmovge` modular loops. Optional `-g` appends `.symtab`, `.strtab`, `.shstrtab`, and DWARF v4 `.debug_line` (`asm/debug_elf.s`).
- **Linux `arm64` ELF64 (`asm/codegen_arm64.s`)**: `const`, `let`, `print`, `escape_html`, and branchless AArch64 `const_time_eq` (`EM_AARCH64 = 183`, `p_align = 0x10000`).
- **WASI WebAssembly (`asm/codegen_wasm.s`)**: `print("...")` and branchless `const_time_eq` (`\0asm` v1, `wasi_snapshot_preview1.fd_write`, `_start`).
- **macOS Mach-O 64 & Windows PE32+ (`asm/codegen_extra.s`)**: Structural header/segment emitters (`MH_MAGIC_64` / `MZ`+`PE\0\0`).

> Full composite runtime lowering (structs, enums, exhaustive `match` codegen, `Vec`/`Map`, threads/sockets/TLS, C FFI) is tracked explicitly in [ROADMAP.md](ROADMAP.md).
