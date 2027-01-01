# Axiom Engineering Checklist & Roadmap (`v3.0.0`)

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
| Cross-Function Timing-Unsafe Equality (`AX063`) | **Implemented & Tested** | Marks callees receiving `SYM_SECRET` arguments and flags `==`/`!=` on parameters even when the callee is declared before the caller. |
| Built-in Constant-Time Intrinsics (`const_time_eq`) | **Implemented & Tested** | [asm/codegen.s](asm/codegen.s) emits branchless XOR-accumulate x86-64 machine code seeded with `lenA ^ lenB`. ARM64 codegen support for `const_time_eq` is planned next. |
| Audit-Logged Suppressions | **Implemented & Tested** | `@allow(AXxxx, "reason")` and `// axiom-ignore: AXxxx reason: ...` require a non-empty reason; unreasoned suppressions are ignored & logged in both `--json` and `CODEINFO.md`. |

## Pillar 3 — Codegen, Runtime & Performance

| Feature | Status | Details |
| --- | --- | --- |
| Sustained Compute Optimizations | **Partial (AVX2 + O(1) Done)** | Runtime `CPUID` AVX2 → `x86-64-v1` `cmovge` fallback and `O(1)` linear-sum folding implemented. General register allocation & ARM64 NEON are planned next. |
| Zero-libc Standard Library (`core/`) | **Foundation Ready** | Audited `core/math.ax` and `core/security.ax` pass all 120 checks. Strings/buffered I/O/JSON/SHA-256/arena runtime libraries are planned next. |
| Cross-Platform Targets | **3 Backends Ready** | Static `x86_64` ELF64 (executed natively), static `arm64` ELF64 (verified via `file`/`readelf`), and WASI MVP `.wasm` (verified magic/sections). Mach-O & PE are planned next. |
| DWARF Debug Info (`-g`) | **Planned** | Line-table and symbol debug sections for `gdb`/`lldb`. |

## Pillar 4 — Testing, Tooling & Developer Experience

| Feature | Status | Details |
| --- | --- | --- |
| Automated Fuzzing & Regression Suite | **Implemented & Tested** | `verify_asm.sh` (8), `audit_regression.sh` (10), `v3_regression.sh` (11), and `fuzz.sh` (200 corrupted/nested/UTF-8/raw inputs, 400 runs, 0 crashes). |
| Deterministic Formatter (`axiom fmt`) | **Implemented & Tested** | [asm/fmt.s](asm/fmt.s) strips trailing WS, converts leading tabs → 2 spaces, collapses `;;` → `;`, preserves strings & comments, ensures single trailing newline. |
| Language Server (LSP) | **Planned** | JSON diagnostics (`--json`) with exact `line:col` provide the foundation; full stdio LSP server is planned next. |
| Package Manager & Lockfile (`axiom.toml`) | **Planned** | Content-addressed lockfile and offline vendor cache. |
| Benchmark Suite (Cold-Start + Compute) | **Implemented & Tested** | `benchmarks/compare_all.py`, `benchmarks/independent_test.py`, and `benchmarks/v3_bench.py` (`benchmarks/v3_results.json`). |
