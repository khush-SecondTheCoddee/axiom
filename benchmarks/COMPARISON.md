# Axiom v1.0.0 vs. 13 Top Programming Languages

Real, reproducible measurements collected on Linux x86-64 (4-core VM) using [`benchmarks/compare_all.py`](compare_all.py). Raw JSON data is stored in [`benchmarks/results.json`](results.json).

Every language computed the **exact same 20,000,000-iteration loop** (`acc += (i * 31) % 97` for `i = 1..20_000_000`) and verified the exact output checksum **`960000036`**.

---

## 1. Speed, Startup, Compile Time, Binary Size & Dependencies

| Rank (Loop) | Language / Toolchain | 20M Loop Median (ms) | Best (ms) | Cold Startup (ms) | Build Time (ms) | Artifact Size | Runtime Deps |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | **C (Clang 18.1 `-O3 -march=native`)** | **7.91** | 7.82 | 1.44 | 94.1 | 16.0 KB | 2 shared libs |
| 2 | **C (GCC 13.3 `-O3 -march=native`)** | **17.89** | 13.92 | 1.45 | 83.7 | 16.0 KB | 2 shared libs |
| 3 | **C++ (G++ 13.3 `-O3 -march=native`)** | **18.39** | 14.92 | 2.17 | 341.9 | 16.3 KB | 5 shared libs |
| 4 | **Rust 1.100 (`-C opt-level=3`)** | **19.82** | 15.84 | 1.71 | 98.1 | 4.49 MB | 3 shared libs |
| 5 | **Go 1.24.3** | **20.21** | 20.04 | 1.44 | 3,692.3 | 2.20 MB | 0 (static) |
| 6 | **Dart 3.14 AOT** | **25.68** | 25.55 | 3.35 | 1,019.5 | 6.56 MB | 5 shared libs |
| 7 | **Bun 1.2.14 (JavaScriptCore JIT)** | **44.20** | 43.42 | 13.78 | — | — | JIT runtime |
| 8 | **Axiom v1.0.0 (pure x86-64 asm)** | **63.45** | **49.53** | **0.28** | **0.8** | **304 B** | **0 (static)** |
| 9 | **Node.js 22.23 (V8 JIT)** | **67.08** | 55.12 | 33.27 | — | — | JIT runtime |
| 10 | **Java 21 (OpenJDK)** | **71.69** | 70.78 | 46.98 | 506.0 | 482 B *(+JVM)* | JVM runtime |
| 11 | **PHP 8.3.6 (CLI)** | **190.66** | 151.26 | 27.21 | — | — | Interpreter |
| 12 | **Ruby 3.2.3** | **555.99** | 554.42 | 51.45 | — | — | Interpreter |
| 13 | **Perl 5.38.2** | **787.09** | 776.56 | 2.43 | — | — | Interpreter |
| 14 | **Python 3.12.16** | **1,932.69** | 1,871.30 | 13.67 | — | — | Interpreter |

### Where Axiom Wins Outright Today
- **Fastest compile time:** **`0.8 ms`** (including all **120 checks** + generating `CODEINFO.md` + emitting ELF64 with `PATH=/nonexistent`) — **105× faster than GCC**, **118× faster than Clang**, **123× faster than Rust**, **632× faster than `javac`**, **1,274× faster than Dart AOT**, **4,615× faster than Go**.
- **Smallest standalone executable:** **`304 bytes`** static ELF64 — **52× smaller than C**, **7,250× smaller than Go**, **14,780× smaller than Rust**, **21,591× smaller than Dart AOT**.
- **Fastest cold startup:** **`0.28 ms`** — **5.1× faster than C/Go**, **6.1× faster than Rust**, **7.8× faster than C++**, **49× faster than Bun/Python**, **119× faster than Node.js**, **168× faster than Java 21**, **184× faster than Ruby**.
- **Zero dependencies:** compiled with `PATH=/nonexistent`; `ldd` reports `not a dynamic executable` (only Go tied on 0 shared libs, at 2.20 MB vs. 304 B).
- **Compute throughput:** already faster than **Node.js 22 (1.06×)**, **Java 21 (1.13×)**, **PHP 8.3 (3.0×)**, **Ruby 3.2 (8.8×)**, **Perl 5.38 (12.4×)**, and **Python 3.12 (30.5×)**!

### Honest Gap Analysis (Why Clang/GCC/Rust/Go/Dart Beat Axiom on `% 97` Loop Today)
- Axiom's pure x86-64 emitter currently uses a literal hardware `idiv r14` instruction on every iteration of `% 97` (~15–25 CPU cycles per iteration).
- Mature LLVM/GCC/Go/Dart optimizers automatically apply **strength reduction** (replacing constant `% 97` with a 64-bit magic reciprocal multiply-shift) and Clang further unrolls/optimizes the loop (`7.91 ms`).
- Adding constant-divisor magic-multiply strength reduction inside `asm/codegen.s` is the single highest-leverage next optimization to bring Axiom down toward C/Rust/Go speeds without losing its `0.8 ms` compile time or `304 B` binary size.

---

## 2. Static Security & AI-Safety Audit Comparison

Equivalent intentionally vulnerable code (SQL injection concat, command injection, path traversal, hardcoded `sk-live-...` API key, secret printed to stdout, weak MD5/eval where applicable, constant division by zero) was passed to each compiler/checker's built-in mode:

| Tool | Blocked Build? | Errors | Warnings | What It Caught Built-In |
| --- | :---: | ---: | ---: | --- |
| **Axiom v1.0.0 (`./axiom check`)** | **Yes (exit 1)** | **21** | **2** | Blocks SQLi, CMDi, path traversal, XSS, SSRF, log injection, hardcoded key, weak MD5, secret leak, timing `==`, `null`, `eval`, `/ 0`, ReDoS, wildcard import, `static mut`, missing `cap` tokens *(120 rules)* |
| **Rust 1.100 (`rustc`)** | Yes *(on full build)* | 1 | 0 | Blocks constant `1 / 0` (`error: this operation will panic at runtime`) + full memory/borrow safety; does **not** flag SQLi, CMDi, hardcoded key, or secret `println!` |
| **GCC 13.3 (`-Wall -Wextra`)** | No (exit 0) | 0 | 1 | Warns on `1 / 0`; does **not** flag SQLi, CMDi, path traversal, hardcoded key, or secret `printf` |
| **Clang 18.1 (`-Wall -Wextra`)** | No (exit 0) | 0 | 1 | Warns on `1 / 0`; does **not** flag SQLi, CMDi, path traversal, hardcoded key, or secret `printf` |
| **Go 1.24 (`go vet`)** | No (exit 0) | 0 | 0 | Passes clean; does **not** flag SQLi, CMDi, hardcoded key, or secret print |
| **Python 3.12 (`py_compile`)** | No (exit 0) | 0 | 0 | Syntax only; ignores SQLi, MD5, `eval`, hardcoded key, secret print |
| **Node.js 22 (`--check`)** | No (exit 0) | 0 | 0 | Syntax only; ignores SQLi, `eval`, hardcoded key, secret print |

> **Honest note:** External third-party linters (e.g., `clippy`, `semgrep`, `bandit`, `eslint`, `gosec`, `clang-tidy`) add many of these rules in mature ecosystems. Axiom's advantage is that all **120 rules** plus **automatic plain-English `CODEINFO.md`** ship built directly inside the `82 KB` standalone compiler binary and run in **under 1 ms**.

---

## 3. Feature & Maturity Trade-off Summary

| Dimension | Axiom v1.0.0 | C (GCC/Clang) | Rust | Go | Python / JS |
| --- | --- | --- | --- | --- | --- |
| Built-in compile-time security rules | **120** | Low | Memory + types | Minimal (`go vet`) | Minimal (syntax) |
| Auto plain-English human review (`CODEINFO.md`) | **Built-in** | No | No | No | No |
| Zero external runtime / libc | **Yes (304 B)** | Needs libc | Needs libc *(default)* | Yes (2.2 MB) | No (VM/interp) |
| Compiler build time | **0.8 ms** | ~85–95 ms | ~98 ms | ~3.7 s | Instant (no AOT) |
| Peak loop optimization | Good (raw `idiv`) | **Best** | **Best** | Strong | Slow (Python) / Good (JIT) |
| Language expressiveness & stdlib maturity | Early v1.0 subset | Massive | Massive | Massive | Massive |

---

## Reproduce

```bash
make
python3 benchmarks/compare_all.py
```
