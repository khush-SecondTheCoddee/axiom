# Axiom (`.ax`) v0.2.0

**A standalone machine-code, AI-native, capability-secure programming language with 120 enforced checks and automatic plain-English `CODEINFO.md` review generation.**

> AI Agents: see [SKILLS.md](SKILLS.md) for the complete machine-readable workflow, syntax cheat sheet, and repair loop.

Axiom is built specifically for AI agents and LLMs generating high-assurance, high-speed software that humans can safely review before running:
- **True standalone machine language (default)**: Emits **static Linux x86-64 ELF64 executables** directly from pure Rust (`src/x86_64.rs` + `src/elf64.rs`) using Linux syscalls (`write`, `exit`, `clock_gettime`). **Zero C compiler, zero assembler, zero linker, zero libc, zero external language required** at build time or runtime (verified with `PATH=/nonexistent`; binaries are ~2–3 KB). An optional `--backend c` (`clang -O3 -march=native -flto`) backend is also included for peak loop optimization.
- **Automatic Human Normal Language (`CODEINFO.md`)**: Every `axiom build`, `axiom run`, and `axiom doc` automatically translates the program into clear, plain English in `CODEINFO.md` — explaining verdict (`SAFE TO RUN` / `REVIEW NEEDED` / `BLOCKED`), allowed vs. blocked permissions, constants, every function step by step, contracts, self-tests, and security findings.
- **Zero ambient authority**: Side effects require explicit `eff [...]` annotations and unforgeable `cap <Name>` capability tokens (`FsRead`, `FsWrite`, `Net`, `Proc`, `Env`, `Clock`, `Rand`).
- **Compile-time injection & secret defense**: Built-in `Tainted<T>`, `Sanitized<T>`, and `Secret<T>` types block SQLi, CMDi, path traversal, XSS, SSRF, log injection, secret leakage, and non-constant-time secret comparisons at compile time.
- **120 verified static checks (`AX001`–`AX120`)**: Organized across 12 categories (10 checks each), every single one enforced in the compiler and verified by integration tests (`cargo test`).
- **AI-native tooling**: Structured `--json` diagnostics on every command with exact byte/line/col spans, rule explanations (`axiom explain AX051`), and machine-applicable `fix` patch edits (`axiom fix --write`).

> **Design note on trade-offs**: No programming language is strictly best at every possible task. Axiom intentionally trades away implicit coercions, dynamic `eval`, null pointers, exceptions, wildcard imports, and global mutable state so that AI-generated programs remain fast, auditable, deterministic, and easy to auto-repair.

## Quick Start

```bash
cd axiom
cargo build --release

# Build a standalone x86-64 ELF64 binary (zero external tools needed!) + auto CODEINFO.md
PATH=/nonexistent ./target/release/axiom build examples/hello_safe.ax -o /tmp/hello
/tmp/hello
# Also inspect the auto-generated plain-English review: examples/CODEINFO.md

# Translate any .ax file (even blocked unsafe code) to plain-English CODEINFO.md
./target/release/axiom doc examples/security_audit.ax -o examples/SECURITY_CODEINFO.md

# Run built-in native self-tests (zero external tools!)
PATH=/nonexistent ./target/release/axiom test examples/hello_safe.ax

# Inspect all 120 checks (human or JSON)
./target/release/axiom checks
./target/release/axiom checks --json
./target/release/axiom explain AX051

# Check, auto-fix, and format
./target/release/axiom check examples/hello_safe.ax
./target/release/axiom check examples/security_audit.ax --json
./target/release/axiom fix messy.ax --write
./target/release/axiom fmt messy.ax --write

# Optional optimizing C11 backend for peak compute throughput
./target/release/axiom build benchmarks/bench_compute.ax -o /tmp/bench_fast --backend c --profile fast
```

## Example

```axiom
/// Safely clamps an integer value within inclusive bounds [lo, hi].
pub fn clamp(val: i64, lo: i64, hi: i64) -> i64
  eff [pure]
  pre lo <= hi
  post ret >= lo && ret <= hi
{
  if val < lo {
    return lo;
  }
  if val > hi {
    return hi;
  }
  return val;
}
```

## 120 Enforced Checks (`AX001`–`AX120`)

| Range | Category | Highlights |
| --- | --- | --- |
| `AX001`–`AX010` | Syntax, Grammar & Canonical Form | Trailing WS, tab indent, line length, ambiguous precedence, casing, homoglyphs, nesting depth |
| `AX011`–`AX020` | Type Safety & Null Elimination | Undefined refs, signature mismatch, no implicit coercion, no `null`/`nil`/`undefined`, no `.unwrap()` |
| `AX021`–`AX030` | Memory Safety, Ownership & Lifetimes | Use-after-move, double move, immutability, borrow conflicts, dangling refs, `unsafe` audit, arena escape |
| `AX031`–`AX040` | Bounds, Arithmetic & Numeric Safety | Div-by-zero, const overflow, invalid shifts, static OOB, float `==`, negative alloc, signed bitwise |
| `AX041`–`AX050` | Capability-Based Security & Sandboxing | Explicit `cap FsRead`/`FsWrite`/`Net`/`Proc`/`Env`/`Clock`/`Rand`, no `cap All`, no global mut |
| `AX051`–`AX060` | Taint Tracking & Injection Defense | SQLi, CMDi, path traversal, XSS, SSRF, log injection, no `eval`, SQL/shell concat, ReDoS regex |
| `AX061`–`AX070` | Secrets, Cryptography & Auth Security | Hardcoded keys, `Secret<T>` leak, timing side-channel `==`, weak hashes/ciphers, TLS off, `0o777` |
| `AX071`–`AX080` | Effect System & Purity | Required `eff [...]`, pure-calls-impure, undeclared/unused effects, pure contracts/guards/loop conds |
| `AX081`–`AX090` | Contracts, Invariants & Formal Guarantees | Constant-false/tautological `pre`/`post`, bad `ret`, unguarded div params, step budget, recursion guard |
| `AX091`–`AX100` | Control Flow, Errors & Reliability | Ignored `Result`, unreachable code, non-exhaustive `match`, duplicate arms, infinite loop, swallowed `Err` |
| `AX101`–`AX110` | Concurrency, Determinism & Resource Bounds | Mutable `spawn` capture, blocking IO in `async`/`pure`, `HashMap` order, zero-alloc violations, lock order |
| `AX111`–`AX120` | AI-Ergonomics & Hallucination Guards | Duplicate decls, wildcard imports, unused imports/vars/fns, shadowing, magic literals, docstrings, dup branches |

## Architecture

- [src/span.rs](src/span.rs) — Byte offset & line/column source spans
- [src/checks.rs](src/checks.rs) — Complete 120-check registry (`AX001`–`AX120`)
- [src/diag.rs](src/diag.rs) — Human & structured JSON diagnostics with `FixEdit` patches
- [src/lexer.rs](src/lexer.rs) — Zero-copy-friendly tokenizer with doc comments & numeric literals
- [src/ast.rs](src/ast.rs) — Typed AST with expressions, contracts, ownership, capabilities, effects
- [src/parser.rs](src/parser.rs) — Recursive-descent parser with auto-fixable error recovery
- [src/analyzer.rs](src/analyzer.rs) — Multi-pass 120-check semantic, security, taint, effect & contract analyzer
- [src/codegen.rs](src/codegen.rs) — Native C11 backend (`safe` and `fast` profiles + built-in test harness)
- [src/fixer.rs](src/fixer.rs) — Machine-applicable patch applier & canonical 2-space formatter
- [src/main.rs](src/main.rs) — AI-native CLI (`check`, `fix`, `fmt`, `build`, `run`, `test`, `checks`, `explain`, `ast`)
- [runtime/axiom_rt.h](runtime/axiom_rt.h) — Zero-GC arena allocator, checked arithmetic, bounds guards, constant-time compare, sanitizers

## Running Tests

```bash
cargo test
```

Verifies:
1. All 120 check IDs (`AX001`–`AX120`) exist uniquely and sequentially with descriptions and fix hints.
2. Every single one of the 120 checks triggers on a real violating Axiom snippet.
3. The auto-fixer and canonical formatter repair violations cleanly.
