# Axiom (`.ax`) v4.0.0 — Pure x86-64 Machine-Language Compiler

**Zero Rust. Zero C. Zero Python. Zero Node. Zero libc. Zero external runtime.**

Axiom is an AI-native, capability-secure, low-level programming language whose **entire compiler, multi-file module resolver, UTF-8/raw-string lexer, typed AST builder (`axiom ast`), formatter (`axiom fmt`), stdio JSON-RPC 2.0 Language Server (`axiom lsp`), one-step runner (`axiom run`), test runner (`axiom test`), project scaffolder (`axiom init`), semantic/ownership/borrow/call-graph analyzer, 120-rule security checker, plain-English `CODEINFO.md` translator, ELF64/DWARF `-g` debug appender, and direct x86-64 ELF64, ARM64 ELF64, WASI WebAssembly, Mach-O 64, and PE32+ emitters** are written in **pure x86-64 Assembly (`asm/*.s`)** talking directly to Linux kernel syscalls.

> Language Spec: [SPEC.md](SPEC.md) · AI Agents: [SKILLS.md](SKILLS.md) · Roadmap & Honest Status: [ROADMAP.md](ROADMAP.md)
> Compatibility: [COMPATIBLE_DEVICES.md](COMPATIBLE_DEVICES.md) · Benchmarks: [benchmarks/v3_results.json](benchmarks/v3_results.json) · [benchmarks/COMPARISON.md](benchmarks/COMPARISON.md) · [benchmarks/INDEPENDENT_REPORT.md](benchmarks/INDEPENDENT_REPORT.md)
> CI: [.github/workflows/ci.yml](.github/workflows/ci.yml) (runs build, hygiene, all 4 test suites, 200-input fuzz, benchmarks, `core/`+`std/` checks, and all 5 targets + `-g` on every push & PR).

## What's New in v4.0.0

- **GitHub Actions CI ([.github/workflows/ci.yml](.github/workflows/ci.yml))**: Automated end-to-end verification across build, hygiene, 4 test suites (**41 assertions**), 200-input fuzzer (**400 runs**), benchmarks, 10 `core/`+`std/` modules, and all 5 targets + `-g`.
- **Typed AST Builder ([asm/ast.s](asm/ast.s))**: `./axiom ast <file.ax>` parses `mod`, `const`, `struct`, `enum`, `trait`, `fn`, `let`, `return`, `if`, `for`, `while`, `match`, `test`, and `import`/`use` into a typed node array and prints the AST tree.
- **One-Step Execution (`./axiom run`)**: Compiles and executes directly via raw Linux `fork` + `execve` + `wait4` syscalls (zero `/bin/sh`, zero libc) and propagates exit code.
- **Built-in Test Runner (`./axiom test`) & Scaffolder (`./axiom init`)**: Verifies all 120 checks + `test "..."` blocks; `init` generates `axiom.toml`, content-addressed FNV-1a `axiom.lock`, and starter `main.ax`.
- **Full `const_time_eq` Parity across x86-64, ARM64 & WASM ([asm/codegen_wasm.s](asm/codegen_wasm.s))**: Branchless XOR/OR-accumulate + `eqz` lowering now works on all 3 execution targets.
- **5 Cross-Platform Targets + `-g` Debug Sections ([asm/codegen_extra.s](asm/codegen_extra.s), [asm/debug_elf.s](asm/debug_elf.s))**: Added structural macOS Mach-O 64 (`--target macho`, `1024 B`) and Windows PE32+ (`--target pe`, `1024 B`) emitters, plus `-g` ELF64 `.symtab`, `.strtab`, and DWARF v4 `.debug_line` sections (`912 B`, verified via `readelf -S`).
- **Expanded Stdio LSP ([asm/lsp.s](asm/lsp.s))**: Added `textDocument/definition` and `textDocument/completion` (18 items) alongside `initialize`, `didOpen`/`didChange` → `publishDiagnostics`, `hover`, `shutdown`, and `exit`.
- **Zero-libc `std/` Library, Language Spec & VS Code Grammar**: Added 8 audited `std/*.ax` modules (`strings`, `io`, `collections`, `crypto`, `json`, `net`, `time`, `concurrency`), [SPEC.md](SPEC.md), and [editors/vscode/](editors/vscode/package.json).

## What's New in v3.1.0

- **Top-Level Secret Constant Tracking (`CONST_SEC_TBL`, [asm/checker.s](asm/checker.s))**: Closes cross-function `AX063` when `const` secrets (e.g., `SIGNING_SEED_HEX`) are passed into helper functions comparing parameters with `==`/`!=`.
- **Split SQL / Shell Concatenation (`AX051`/`AX052`/`AX058`/`AX059`)**: Case-insensitive matching across broader SQL (`select `, `insert `, `delete `, `update `, `drop `, `union `, `where `, `from `) and shell (`sh -c`, `bash -c`, `/bin/sh`, `cmd /c`, `tar `, `zip `, `rm -rf`, `curl `, `wget `, `ssh `, `sudo `) patterns on either side of `+`, including helper functions returning concatenated strings.
- **ARM64 Branchless `const_time_eq` ([asm/codegen_arm64.s](asm/codegen_arm64.s))**: Emits pure branchless AArch64 `ldrb`/`eor`/`orr`/`subs`/`b.ne`/`cset` machine code seeded with `lenA ^ lenB` (464 B `EM_AARCH64` ELF64; `Rd`-preserving `ADR` patcher).
- **Zero-libc Stdio LSP Server ([asm/lsp.s](asm/lsp.s))**: `./axiom lsp` speaks JSON-RPC 2.0 (`Content-Length:` framing) supporting `initialize`, `textDocument/didOpen`, `textDocument/didChange` (pushing `publishDiagnostics` with exact 0-based `line:character`), `textDocument/hover`, `shutdown`, and `exit(0)`.

## What's New in v3.0.0

- **Multi-File Module System ([asm/modules.s](asm/modules.s))**: Resolves `import "file.ax";` and `use mod;` across files with DFS circular-import detection and unified transitive effect checking.
- **Hardened Lexer ([asm/lexer.s](asm/lexer.s))**: Adds UTF-8 identifiers, raw string literals (`r"..."`), and graceful recovery on malformed/truncated/deeply-nested inputs (**200/200 fuzz inputs, 400 runs, 0 crashes** via `make fuzz`).
- **Per-Sink Taint Bitmasks & Concat Propagation ([asm/checker.s](asm/checker.s))**: Tracks `TAINT_SQL`, `TAINT_SHELL`, `TAINT_XSS`, `TAINT_PATH` through aliases, `+` string concatenation, and helper calls. Verified sanitizers clear only their own bit (`escape_html` clears `TAINT_XSS` while preserving `TAINT_SQL`).
- **Entropy, Hex & Base64 Secret Detection (`AX061`)**: Adds standalone hex keys (`≥32`), base64 tokens (`≥24`), and 128-bit unique-char diversity scoring (zero FPU/libc).
- **Cross-Function Timing-Unsafe `AX063` + Branchless `const_time_eq`**: Marks callees receiving `SYM_SECRET` arguments and flags `==`/`!=` on parameters; lowers `const_time_eq("a", "b")` straight to branchless XOR-accumulate x86-64 machine code seeded with `lenA ^ lenB`.
- **Audit-Logged Suppressions**: `@allow(AXxxx, "reason")` and `// axiom-ignore: AXxxx reason: ...` require a non-empty reason; unreasoned suppressions are ignored and recorded in both `--json` (`"suppressions":[...]`) and `CODEINFO.md`.
- **Compile-Time Constant Folding ([asm/codegen.s](asm/codegen.s))**: Precedence-aware folding of `+`, `-`, `*`, `/`, `%` over integer literals and `const` symbols in `const`, `let`, and `print`.
- **WebAssembly WASI MVP Emitter ([asm/codegen_wasm.s](asm/codegen_wasm.s))**: `--target wasm` emits a **175-byte** valid WASI `.wasm` module (`\0asm` v1, `fd_write`, `_start`).
- **Deterministic Formatter ([asm/fmt.s](asm/fmt.s))**: `./axiom fmt <file.ax> [--write]` strips trailing whitespace, converts leading tabs → 2 spaces, collapses `;;` → `;`, preserves strings & comments, and ensures a single trailing newline.
- **Zero-libc Core Stdlib Foundation (`core/`)**: Audited `core/math.ax` and `core/security.ax` pass all 120 checks with 0 errors.
- **Measured v3.0.0 Performance (`133 KB` compiler)**: `0.158 ms` cold-start (`391 B` x86-64), `0.236–0.685 ms` build, `6.395 ms` AVX2 / `11.308 ms` `x86-64-v1` fallback on 20M modular loop, `0.175 ms` `O(1)` 50M linear sum.

## What Was in v2.0.0 (Stable 1.0)

Built directly in response to the black-box Security & Static-Analysis Audit Report:

- **Proper Lexer (`asm/lexer.s`)**: Tokenizes `//`, `/* */`, and `///` comments separately from strings (`"..."` with backslash escapes), numbers, identifiers, and operators — **zero comment false positives** (verified by regression test).
- **Exact `line:col` Diagnostics**: Every finding in both human output and `--json` reports its real 1-based line and column (no more hardcoded `col: 1`).
- **Ownership, Moves, Borrows & Relationships (`asm/checker.s`)**: Tracks per-function symbol tables (`mut`, `init`, `moved`, `imm_bor`, `mut_bor`, `for_var`, `tainted`, `secret`) and checks `AX021` (use-after-move), `AX022` (double move), `AX023` (immutable write), `AX024`/`AX025` (borrow conflicts), `AX030` (uninit read), `AX096` (mutated `for` var), and `AX116` (shadowing).
- **Cross-Function Call Graph & Enforced Effects**: Builds a call graph across functions and runs fixed-point effect propagation — enforces `AX071` (missing `eff [...]`), `AX072` (`pure` calling impure directly or transitively), and `AX073` (undeclared side effects).
- **Dataflow Taint Tracking**: Propagates taint from `Tainted<T>`, `env`, and `net` through variable aliases and helper-function calls into sensitive sinks (`AX051`–`AX056`), cleared by sanitizers (`escape_html`, etc.).
- **Upgraded Secret Detection**: Broad case-insensitive names (`api_key`, `password`, `salt`, `jwt`, `hmac`, `token`, `auth`, `credential`, `bearer`, `access_key`), 13 credential/JWT prefixes (`sk-`, `pk_live`, `AKIA`, `ASIA`, `ghp_`, `gho_`, `github_pat_`, `glpat-`, `xoxb-`, `xoxp-`, `AIza`, `eyJ`, `-----BEGIN`), heuristic entropy check (len ≥ 20, ≥ 3 char classes, excluding whitespace and `<`/`>` markup), plus alias propagation to `AX062` (secret leak) and `AX063` (non-constant-time `==`).
- **Accurate `CODEINFO.md` (`asm/human.s`)**: Reports **actual observed behavior** (`[OBSERVED]` vs `[NONE OBSERVED]`), a **Functions table (Declared vs. Actual Effects)**, a **Call Graph**, and exact `Line:Col` findings.
- **Hardened `escape_html`**: Escapes single quotes (`'` → `&#39;`) in addition to `<`, `>`, `&`, and `"`, with backslash-escape decoding (`\"`, `\n`, `\t`) in both x86-64 and ARM64 backends.
- **Runtime `CPUID` AVX2 → `x86-64-v1` Fallback + `O(1)` Linear Sums (`asm/codegen.s`)**: Dispatches between 8-lane AVX2 SIMD and baseline `x86-64-v1` `cmovge` scalar at runtime with zero `SIGILL` risk, and folds pure linear accumulation loops to `O(1)` closed-form. The compiler itself also uses zero SSE4.2 `popcnt` instructions for baseline x86-64-v1 portability.
- **ARM64 (`aarch64`) Target Emitter (`asm/codegen_arm64.s`)**: Direct `--target arm64` / `--target aarch64` static Linux ARM64 ELF64 binary emission (`EM_AARCH64 = 183`, `p_align = 0x10000`, `SYS_WRITE = 64`, `SYS_EXIT = 93`). *(Verified structurally with `file` and `readelf -h -l` on this x86-64 host; not yet executed on ARM64 hardware or `qemu-aarch64`.)*
- **Expanded Regression Suite (`tests/audit_regression.sh`)**: 10 targeted regression tests covering every audit finding plus `tests/verify_asm.sh` (8 core checks).

> **Honest engineering note:** Assembling the compiler source (`asm/*.s`) once uses GNU binutils (`as` + `ld -nostdlib -static`). Once built, `./axiom` itself requires **zero external tools** (`PATH=/nonexistent`) to check, translate, and compile `.ax` files. The direct machine-code emitter currently lowers `const`, `let` (`escape_html`), `print`, and single-statement `for` accumulation loops (arbitrary `if`/`while`/arrays/floats/recursive functions are checked statically by all 120 rules, not yet emitted).

## Quick Start

```bash
cd axiom
make              # Assembles asm/*.s -> static x86-64 ELF64 ./axiom (zero libc)
make test         # Runs verify_asm.sh (8 checks) + audit_regression.sh (10 checks)

# Build a 391-byte standalone x86-64 executable + auto CODEINFO.md (zero external tools!)
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o /tmp/machine_demo
/tmp/machine_demo

# Build a 304-byte standalone ARM64 (aarch64) static ELF64 executable
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o /tmp/machine_demo_arm64 --target arm64

# Read the plain-English human review
cat CODEINFO.md

# Check any program with all 120 rules (exact line:col, human or JSON)
./axiom check examples/machine_demo.ax
./axiom check examples/security_audit.ax --json

# Generate plain-English BLOCKED report for vulnerable code
PATH=/nonexistent ./axiom doc examples/security_audit.ax -o examples/SECURITY_CODEINFO.md

# List or explain all 120 checks
./axiom checks
./axiom checks --json
./axiom explain AX051
```

## Example (`examples/machine_demo.ax`)

```axiom
mod machine_demo;

const ANSWER: i64 = 42;
const YEAR: i64 = 2027;

/// Prints greeting, numeric constants, and HTML-escaped untrusted input.
fn main() -> i64 eff [io.write] {
  print("Hello directly from pure x86-64 machine code!");
  print(ANSWER);
  print(YEAR);
  let safe_msg: Sanitized<Str> = escape_html("<script>alert(1)</script>");
  print(safe_msg);
  return 0;
}
```

Output of the **391-byte** compiled standalone binary:
```text
Hello directly from pure x86-64 machine code!
42
2027
&lt;script&gt;alert(1)&lt;/script&gt;
```

## Pure x86-64 Architecture

| File | Purpose |
| --- | --- |
| [asm/rt_syscalls.s](asm/rt_syscalls.s) | Raw Linux x86-64 syscalls (`openat`, `read`, `write`, `close`, `fchmod`, `exit`), strings, `fmt_i64`, JSON escaping |
| [asm/checks_table.s](asm/checks_table.s) | Complete 120-check registry (`AX001`–`AX120`) in `.rodata` |
| [asm/lexer.s](asm/lexer.s) | Tokenizer separating `//`, `/* */`, `///` comments, strings, numbers, identifiers, and operators with exact `line:col` |
| [asm/checker.s](asm/checker.s) | Token-driven semantic, ownership/borrow, call-graph, effect, taint, entropy/prefix secret, and 120-rule analyzer |
| [asm/human.s](asm/human.s) | Plain-English `CODEINFO.md` generator (actual observed effects, Functions table, Call Graph, exact `Line:Col` findings) |
| [asm/codegen.s](asm/codegen.s) | Direct x86-64 ELF64 emitter (`CPUID` AVX2 → `x86-64-v1` fallback, `O(1)` linear sums, hardened `escape_html` incl. `&#39;`) |
| [asm/codegen_arm64.s](asm/codegen_arm64.s) | Direct ARM64 (`aarch64`) static ELF64 emitter (`EM_AARCH64 = 183`, PC-relative `adr`, hardened `escape_html`) |
| [asm/main.s](asm/main.s) | `_start` entrypoint & CLI (`build [--target x86_64|arm64]`, `check`, `doc`, `checks`, `explain`, `--version`) |
| [Makefile](Makefile) | Builds `./axiom` with only `as --64` and `ld -nostdlib -static -z noexecstack` |
| [tests/verify_asm.sh](tests/verify_asm.sh) | Core verification suite (static ELF64, 120 rules, `PATH=/nonexistent` build & run, zero Rust files) |
| [tests/audit_regression.sh](tests/audit_regression.sh) | 10-part security audit regression suite (comments, secrets, taint, effects, ownership, `line:col`, `CODEINFO.md`, `&#39;`, ARM64, CPUID fallback) |

## 120 Enforced Check Categories (`AX001`–`AX120`)

| Range | Category | Highlights |
| --- | --- | --- |
| `AX001`–`AX010` | `syntax` | Trailing WS, tab indent, line > 100 chars, precedence parens, `;;`, casing, nesting |
| `AX011`–`AX020` | `types` | Undefined refs, signature mismatch, no implicit coercion, no `null`/`nil`/`undefined`, no `.unwrap()` |
| `AX021`–`AX030` | `memory` | Use-after-move, double move, immutability, borrow conflicts, uninit read, unjustified `unsafe`, arena escape |
| `AX031`–`AX040` | `numerics` | Div/mod by 0, const overflow, shift >= 64, OOB index, float `==`, negative alloc, signed bitwise |
| `AX041`–`AX050` | `capabilities` | Explicit `cap FsRead`/`FsWrite`/`Net`/`Proc`/`Env`/`Clock`/`Rand`, no `cap All`, no `static mut` |
| `AX051`–`AX060` | `taint` | Dataflow SQLi, CMDi, path traversal, XSS, SSRF, log injection, no `eval`, SQL/shell concat, ReDoS |
| `AX061`–`AX070` | `secrets` | Prefixes/entropy/broad names, aliased `Secret` leak, timing-unsafe `==`, weak hashes/ciphers, TLS off, `0o777` |
| `AX071`–`AX080` | `effects` | Required `eff [...]`, transitive pure-calls-impure, undeclared/unused effects, pure contracts/guards |
| `AX081`–`AX090` | `contracts` | `pre false`, `post false`, `pre true`, bad `ret`, div guards, budgets, `assert false` |
| `AX091`–`AX100` | `control-flow` | Ignored `Result`, unreachable code, non-exhaustive `match`, `while true`, mutated `for` var, swallowed `Err` |
| `AX101`–`AX110` | `concurrency` | Mutable `spawn`, blocking IO in `async`/`pure`, `HashMap` order, zero-alloc, lock order, magic `sleep` |
| `AX111`–`AX120` | `ai-ergonomics` | Duplicate decls, wildcard imports, unused imports/vars/fns, shadowing, magic literals, docstrings |
