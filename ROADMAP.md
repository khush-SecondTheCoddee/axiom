# Axiom Engineering Checklist & Roadmap (`v4.0.0`)

Honest status tracking against the full production-grade systems language specification:

## Pillar 1 — Core Language & Compiler Features

| Feature | Status | Details |
| --- | --- | --- |
| Multi-File Module System (`use` / `import`) | **Implemented & Tested** | [asm/modules.s](asm/modules.s) resolves relative `import "file.ax";` & `use mod;`, detects circular imports via DFS (`VISITING`/`DONE`), and merges modules for unified cross-file checking. |
| Full Lexer Hardening (UTF-8, raw strings, crash recovery) | **Implemented & Tested** | [asm/lexer.s](asm/lexer.s) supports UTF-8 identifiers, `r"..."` raw strings, backslash escapes, and graceful EOF/unterminated/deep-nesting recovery (200/200 fuzz inputs passed). |
| Inter-Procedural Effect Inference & Enforcement | **Implemented & Tested** | Fixed-point call-graph propagation in [asm/checker.s](asm/checker.s) blocks missing `eff [...]` (`AX071`), transitive `pure` violations (`AX072`), and undeclared effects (`AX073`) across merged modules. |
| Single-Function Ownership & Borrow Checker | **Implemented & Tested** | Enforces `AX021`–`AX025`, `AX030`, `AX096`, `AX116` inside functions. **Next milestone:** extend across return references, structs, and slices. |
| Generics, Structs, Enums & Pattern Matching | **Planned** | Static checks exist for exhaustiveness (`match`); full ADT codegen & zero-cost monomorphization are planned next. |
| Constant Folding & Dead-Code Elimination | **Partial (Folding Done)** | [asm/codegen.s](asm/codegen.s) folds `+`, `-`, `*`, `/`, `%` over integer literals & `const` names in `const`, `let`, and `print`. Full CFG dead-function elimination is planned next. |

## Pillar 2 — Built-in Security & Static Analysis Engine

| Feature | Status | Details |
| --- | --- | --- |
| Entropy & Pattern Secret Detection (`AX061`) | **Implemented & Tested** | Prefixes (13), broad case-insensitive names, raw hex keys (`>=32`), base64 tokens (`>=24`), and 128-bit unique-char entropy diversity scoring (no FPU/libc). |
| Inter-Procedural Taint Bitmasks (`AX051`/`AX052`) | **Implemented & Tested** | Tracks `TAINT_SQL`, `TAINT_SHELL`, `TAINT_XSS`, `TAINT_PATH` through aliases, `+` string concatenation, and helper calls. **Next milestone:** struct-field granularity. |
| Verified Sanitizer Registry (`AX054`) | **Implemented & Tested** | `escape_html` clears only `TAINT_XSS` (still flags SQLi!), `sanitize_sql` clears only `TAINT_SQL`, `sanitize_cmd` clears only `TAINT_SHELL`, `sanitize_path` clears only `TAINT_PATH`. |
| Cross-Function Timing-Unsafe Equality (`AX063`) | **Implemented & Tested** | Tracks both local `SYM_SECRET` vars and top-level `CONST_SEC_TBL` secret constants passed to callees comparing parameters with `==`/`!=`. |
| Built-in Constant-Time Intrinsics (`const_time_eq`) | **Implemented & Tested (x86-64 + ARM64 + WASM)** | Branchless XOR/OR-accumulate machine code seeded with `lenA ^ lenB` across all 3 execution targets. |
| Audit-Logged Suppressions | **Implemented & Tested** | `@allow(AXxxx, "reason")` and `// axiom-ignore: AXxxx reason: ...` require a non-empty reason; unreasoned suppressions are ignored & logged in both `--json` and `CODEINFO.md`. |

## Pillar 3 — Codegen, Runtime & Performance

| Feature | Status | Details |
| --- | --- | --- |
| Sustained Compute Optimizations | **Partial (AVX2 + O(1) Done)** | Runtime `CPUID` AVX2 → `x86-64-v1` `cmovge` fallback and `O(1)` linear-sum folding implemented. General register allocation & ARM64 NEON are planned next. |
| Zero-libc Standard Library (`core/` + `std/`) | **Interface Contracts Audited** | 10 modules (`core/math`, `core/security`, `std/strings`, `std/io`, `std/collections`, `std/crypto`, `std/json`, `std/net`, `std/time`, `std/concurrency`) pass all 120 checks. Full native runtime implementations (TLS/HTTP/JSON/SHA-256) planned next. |
| Cross-Platform Targets | **5 Emitters Ready** | Static `x86_64` ELF64 (executed natively), static `arm64` ELF64 (`file`/`readelf` + branchless `const_time_eq` opcodes), WASI `.wasm` (magic + `fd_write` + branchless `const_time_eq`), plus structural macOS Mach-O 64 (`--target macho`) & Windows PE32+ (`--target pe`) header/stub emitters. |
| DWARF Debug Info (`-g`) | **Minimal Implemented & Tested** | [asm/debug_elf.s](asm/debug_elf.s) appends `.symtab`, `.strtab`, `.shstrtab`, and DWARF v4 `.debug_line` header (`readelf -S` verified). Full per-instruction line entries & unwinding planned next. |

## Pillar 4 — Testing, Tooling & Developer Experience

| Feature | Status | Details |
| --- | --- | --- |
| GitHub Actions CI & Fuzzing | **Implemented & Tested** | [.github/workflows/ci.yml](.github/workflows/ci.yml) runs clean build, hygiene, `verify_asm.sh` (8), `audit_regression.sh` (10), `v3_regression.sh` (14), `v4_regression.sh` (9), `fuzz.sh` (200 inputs), benchmarks, 10 `core/`+`std/` checks, and all 5 targets + `-g`. |
| Typed AST, `axiom run`, `axiom test`, `axiom init` | **Implemented & Tested** | [asm/ast.s](asm/ast.s) prints typed AST; `run` executes via raw `fork`/`execve`/`wait4`; `test` verifies test blocks; `init` creates `axiom.toml`, FNV-1a `axiom.lock`, and `main.ax`. |
| Deterministic Formatter (`axiom fmt`) | **Implemented & Tested** | [asm/fmt.s](asm/fmt.s) strips trailing WS, converts leading tabs → 2 spaces, collapses `;;` → `;`, preserves strings & comments, ensures single trailing newline. |
| Language Server (LSP) | **Implemented & Tested (Stdio)** | [asm/lsp.s](asm/lsp.s) serves JSON-RPC 2.0 over stdio (`initialize`, `didOpen`/`didChange` → `publishDiagnostics`, `hover`, `definition`, `completion` w/ 18 items, `shutdown`, `exit`). Rename & workspace index planned next. |
| Spec & Editor Support | **Implemented** | [SPEC.md](SPEC.md) language specification and [editors/vscode/](editors/vscode/package.json) TextMate syntax grammar. |
