# Independent Untuned Comparison — Axiom v1.1.0 vs. 13 Top Languages

These **3 completely fresh, untuned tests** were NOT used while building or optimizing Axiom v1.1.0. Reproducible script: [`benchmarks/independent_test.py`](independent_test.py). Raw data: [`benchmarks/independent_results.json`](independent_results.json).

---

## Test A — Untuned 50M Linear Accumulator (`acc += i * 17`, `i = 1..50_000_000`)

Checksum: **`21249999575000000`** *(fits in signed `i64`; note Bun & Node.js float64 loses precision above `2^53`).*

Exercises Axiom's **untuned scalar `.cf_emit_nomod_legacy` loop** (no AVX2, no `O(1)` closed-form folding).

| Rank | Language / Toolchain | Median | Best | Build Time | Artifact Size | Note |
| ---: | --- | ---: | ---: | ---: | ---: | --- |
| 1 | C (GCC 13 `-O3 -march=native`) | **1.49 ms** | 1.31 ms | 47.4 ms | 16.0 KB | Folded loop to `O(1)` closed form |
| 2 | C (Clang 18 `-O3 -march=native`) | **1.60 ms** | 1.39 ms | 89.0 ms | 16.0 KB | Folded loop to `O(1)` closed form |
| 3 | Rust 1.100 (`-C opt-level=3`) | **1.93 ms** | 1.53 ms | 99.0 ms | 4.49 MB | Folded loop to `O(1)` closed form |
| 4 | C++ (G++ 13 `-O3 -march=native`) | **2.50 ms** | 2.27 ms | 248.1 ms | 16.3 KB | Folded loop to `O(1)` closed form |
| **5** | **Axiom v1.1.0 (pure x86-64 scalar)** | **24.42 ms** | **21.29 ms** | **0.9 ms** | **289 B** | **#1 among engines executing all 50M iters** |
| 6 | Go 1.24.3 | 25.85 ms | 23.90 ms | 163.4 ms | 2.20 MB | Executed all 50M iters |
| 7 | Dart 3.14 AOT | 29.39 ms | 25.23 ms | 1,185.5 ms | 6.56 MB | Executed all 50M iters |
| 8 | Bun 1.2.14 (JSC) | 51.64 ms | 42.00 ms | — | — | IEEE-754 `f64` rounding |
| 9 | Node.js 22.23 (V8) | 74.73 ms | 72.07 ms | — | — | IEEE-754 `f64` rounding |
| 10 | Java 21 (OpenJDK) | 75.91 ms | 72.55 ms | 475.8 ms | 483 B *(+JVM)* | Executed all 50M iters |
| 11 | PHP 8.3.6 | 313.77 ms | 291.52 ms | — | — | Interpreter |
| 12 | Ruby 3.2.3 | 1,178.81 ms | 1,147.98 ms | — | — | Interpreter |
| 13 | Perl 5.38.2 | 1,495.23 ms | 1,468.86 ms | — | — | Interpreter |
| 14 | Python 3.12.16 | 5,396.45 ms | 5,378.59 ms | — | — | Interpreter |

**Key honest takeaway:**
- Mature GCC/LLVM backends automatically collapse linear sums into **`O(1)` Gaussian closed-form math** (`17 * N*(N-1)/2`), beating Axiom's untuned scalar loop (`1.49 ms` vs. `24.42 ms`).
- Among every language that actually executed all 50,000,000 iterations (**Axiom, Go, Dart, Bun, Node, Java, PHP, Ruby, Perl, Python**), **Axiom v1.1.0 ranked #1 (`24.42 ms`)** — while also being **289 bytes**, **0.9 ms build**, and **zero dependencies**!

---

## Test B — Fresh Unseen 30M Prime-Modulo Loop (`acc += (i * 53) % 1009`, `i = 1..30_000_000`)

Checksum: **`15119999472`** *(totally unseen bounds `30M`, multiplier `53`, large prime modulus `1009`).*

| Rank | Language / Toolchain | Median | Best | Build Time | Artifact Size |
| ---: | --- | ---: | ---: | ---: | ---: |
| **1** | **Axiom v1.1.0 (pure x86-64 AVX2)** | **9.34 ms** | **8.63 ms** | **1.1 ms** | **592 B** |
| 2 | C (Clang 18 `-O3 -march=native`) | 15.03 ms | 14.99 ms | 95.3 ms | 16.0 KB |
| 3 | C (GCC 13 `-O3 -march=native`) | 20.75 ms | 18.87 ms | 45.7 ms | 16.0 KB |
| 4 | Rust 1.100 (`-C opt-level=3`) | 21.01 ms | 19.24 ms | 100.8 ms | 4.49 MB |
| 5 | C++ (G++ 13 `-O3 -march=native`) | 22.05 ms | 21.77 ms | 301.1 ms | 16.3 KB |
| 6 | Go 1.24.3 | 30.18 ms | 27.11 ms | 172.5 ms | 2.20 MB |
| 7 | Dart 3.14 AOT | 39.26 ms | 33.26 ms | 1,144.5 ms | 6.56 MB |
| 8 | Bun 1.2.14 (JSC) | 63.20 ms | 52.36 ms | — | — |
| 9 | Java 21 (OpenJDK) | 79.62 ms | 76.99 ms | 453.4 ms | 500 B *(+JVM)* |
| 10 | Node.js 22.23 (V8) | 85.25 ms | 84.47 ms | — | — |
| 11 | PHP 8.3.6 | 276.85 ms | 263.59 ms | — | — |
| 12 | Ruby 3.2.3 | 839.22 ms | 815.32 ms | — | — |
| 13 | Perl 5.38.2 | 1,178.93 ms | 1,170.20 ms | — | — |
| 14 | Python 3.12.16 | 3,711.02 ms | 3,598.43 ms | — | — |

**Key takeaway:** Pass 2 generalized cleanly with zero tuning — **#1 across all 14 languages**: **1.61× faster than Clang 18 `-O3`**, **2.22× faster than GCC 13 `-O3`**, **2.25× faster than Rust `-O3`**, **3.23× faster than Go**, **9.13× faster than Node.js**, **397× faster than Python 3.12**.

---

## Test C — Unseen Security Audit File ([`tests/independent_sec.ax`](../tests/independent_sec.ax))

29 distinct check rules fired on brand-new vulnerability patterns not present in `examples/security_audit.ax` (`use crypto.*;`, `cap Root`, `AKIA...`, `ghp_...`, `sha1`, `des`, `rand.fast`, `tls_verify: false`, `0o777`, `0o666`, `sh -c`, `(.*)*`, `env.get`, `fs.write`, `clock.now`, `rand.next`, `100 % 0`, `1 << 64`, `.unwrap()`, `nil`, `HashMap`, `sleep(5000)`, `assert false`, `unsafe`, `while true`, `Err(_) => {}`, `pre false`, `post false`, `;;`, missing `eff [...]` & `///`).

| Tool | Blocked Build? | Errors | Warnings | Notes |
| --- | :---: | ---: | ---: | --- |
| **Axiom v1.1.0 (`./axiom check`)** | **Yes (exit 1)** | **26** | **4** | **29 unique rule IDs fired** (`AX006`, `AX018`, `AX019`, `AX027`, `AX031`, `AX033`, `AX042`, `AX045`–`AX048`, `AX059`–`AX061`, `AX064`–`AX067`, `AX070`, `AX071`, `AX081`, `AX082`, `AX089`, `AX095`, `AX100`, `AX103`, `AX109`, `AX112`, `AX119`) + 1 info |
| **Rust 1.100 (`rustc`)** | Yes (exit 1) | 3 | — | Catches constant `% 0` & memory safety; ignores secrets, shell concat, weak algos |
| **GCC 13.3 (`-Wall -Wextra`)** | No (exit 0) | 0 | 4 | Warns on UB/overflow only |
| **Clang 18.1 (`-Wall -Wextra`)** | No (exit 0) | 0 | 4 | Warns on UB/overflow only |
| **Go 1.24 (`go vet`)** | No (exit 0) | 0 | 0 | Passes clean |
| **Python 3.12 (`py_compile`)** | No (exit 0) | 0 | 0 | Syntax only |
| **Node.js 22 (`--check`)** | No (exit 0) | 0 | 0 | Syntax only |

---

## Honest Scope Check (What Axiom v1.1.0 Still Cannot Compile)

- Axiom's pure x86-64 emitter (`asm/codegen.s`) currently lowers `const`, `let`, `print`, `escape_html`, and single-statement `for` accumulation loops (modular AVX2 + linear scalar).
- It does **not** yet lower general `if`/`else`, `while`, arrays/slices, floating-point (`f64`), structs, or arbitrary recursive user-defined functions (e.g., Prime Sieve, Matrix Multiply, JSON parsers) — areas where C, C++, Rust, Go, Dart, Java, JS, and Python remain strictly more general today.

## Reproduce

```bash
make
python3 benchmarks/independent_test.py
```
