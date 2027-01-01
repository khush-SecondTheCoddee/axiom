# Axiom (`.ax`) v1.0.0 — Pure x86-64 Machine-Language Compiler

**Zero Rust. Zero C. Zero Python. Zero Node. Zero libc. Zero external runtime.**

Axiom is an AI-native, capability-secure, low-level programming language whose **entire compiler, 120-rule security checker, plain-English `CODEINFO.md` translator, and direct ELF64 machine-code emitter** are written in **pure x86-64 Assembly (`asm/*.s`)** talking directly to Linux kernel syscalls.

> AI Agents: see [SKILLS.md](SKILLS.md) for the complete machine-readable workflow, rules, and CLI reference.
> Benchmarks: see [benchmarks/COMPARISON.md](benchmarks/COMPARISON.md) for reproducible results vs. 13 top languages (C/GCC, C/Clang, C++, Rust, Go, Dart AOT, Java 21, Bun, Node.js, PHP, Ruby, Perl, Python).

## Why Axiom Is Different

- **Pure low-level machine language all the way down**: `./axiom` itself is an **82 KB static Linux x86-64 ELF64 binary** (`ld -nostdlib -static`, `not a dynamic executable`). It directly emits **~391-byte standalone ELF64 executables** straight from raw machine-code bytes in memory — no `clang`, no `gcc`, no `rustc`, no `libc`, no interpreter required at build time or runtime (`PATH=/nonexistent`).
- **120 enforced static, security & AI-ergonomic checks (`AX001`–`AX120`)**: 12 categories × 10 rules covering syntax, types/null-elimination, ownership/memory, bounds/numerics, capability sandboxing, taint/injection defense (SQLi, CMDi, path traversal, XSS, SSRF, log injection), secrets/crypto, effects/purity, contracts/budgets, control flow, concurrency/determinism, and AI hallucination guards.
- **Automatic plain-English human review (`CODEINFO.md`)**: Every `./axiom build` and `./axiom doc` automatically translates the `.ax` program into clear, normal English — verdict (`SAFE TO RUN` / `REVIEW NEEDED` / `BLOCKED`), allowed vs. blocked permissions (files, screen, internet, shell, env, clock, randomness), functions, self-tests, and a full security findings table.
- **AI-native JSON diagnostics**: `./axiom check --json`, `./axiom checks --json`, and `./axiom explain AX051 --json` emit compact structured JSON straight from x86-64 assembly.

> **Honest engineering note:** Assembling the compiler source (`asm/*.s`) once uses GNU binutils (`as` + `ld -nostdlib -static`). Once built, `./axiom` itself requires **zero external tools** (`PATH=/nonexistent`) to check, translate, and compile `.ax` files into standalone static x86-64 ELF64 binaries.

## Quick Start

```bash
cd axiom
make              # Assembles asm/*.s -> 82 KB static x86-64 ELF64 ./axiom (zero libc)
make test         # Runs full verification suite

# Build a 391-byte standalone x86-64 executable + auto CODEINFO.md (zero external tools!)
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o /tmp/machine_demo
/tmp/machine_demo

# Read the plain-English human review
cat CODEINFO.md

# Check any program with all 120 rules (human or JSON)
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
| [asm/checker.s](asm/checker.s) | Line- & context-aware static/security/capability/taint/secret analyzer |
| [asm/human.s](asm/human.s) | Automatic plain-English `CODEINFO.md` generator |
| [asm/codegen.s](asm/codegen.s) | Direct raw x86-64 opcode & static ELF64 executable emitter (embedded bare-metal `__rt_print_i64` + HTML escaper) |
| [asm/main.s](asm/main.s) | `_start` entrypoint & CLI (`build`, `check`, `doc`, `checks`, `explain`, `--version`) |
| [Makefile](Makefile) | Builds `./axiom` with only `as --64` and `ld -nostdlib -static` |
| [tests/verify_asm.sh](tests/verify_asm.sh) | End-to-end verification (ELF64 static check, 120 rules, `PATH=/nonexistent` build & run, `CODEINFO.md`) |

## 120 Enforced Check Categories (`AX001`–`AX120`)

| Range | Category | Highlights |
| --- | --- | --- |
| `AX001`–`AX010` | `syntax` | Trailing WS, tab indent, line > 100 chars, precedence parens, `;;`, casing, nesting |
| `AX011`–`AX020` | `types` | Undefined refs, signature mismatch, no implicit coercion, no `null`/`nil`/`undefined`, no `.unwrap()` |
| `AX021`–`AX030` | `memory` | Use-after-move, double move, immutability, borrow conflicts, dangling refs, unjustified `unsafe`, arena escape |
| `AX031`–`AX040` | `numerics` | Div/mod by 0, const overflow, shift >= 64, OOB index, float `==`, negative alloc, signed bitwise |
| `AX041`–`AX050` | `capabilities` | Explicit `cap FsRead`/`FsWrite`/`Net`/`Proc`/`Env`/`Clock`/`Rand`, no `cap All`, no `static mut` |
| `AX051`–`AX060` | `taint` | SQLi, CMDi, path traversal, XSS, SSRF, log injection, no `eval`, SQL/shell concat, ReDoS |
| `AX061`–`AX070` | `secrets` | Hardcoded keys, `Secret` leak, timing-unsafe `==`, weak hashes/ciphers, TLS off, `0o777` |
| `AX071`–`AX080` | `effects` | Required `eff [...]`, pure-calls-impure, undeclared/unused effects, pure contracts/guards |
| `AX081`–`AX090` | `contracts` | `pre false`, `post false`, `pre true`, bad `ret`, div guards, budgets, `assert false` |
| `AX091`–`AX100` | `control-flow` | Ignored `Result`, unreachable code, non-exhaustive `match`, `while true`, swallowed `Err` |
| `AX101`–`AX110` | `concurrency` | Mutable `spawn`, blocking IO in `async`/`pure`, `HashMap` order, zero-alloc, lock order, magic `sleep` |
| `AX111`–`AX120` | `ai-ergonomics` | Duplicate decls, wildcard imports, unused imports/vars/fns, shadowing, magic literals, docstrings |
