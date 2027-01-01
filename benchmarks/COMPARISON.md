# Axiom v1.1.0 vs. 13 Top Programming Languages

Real, reproducible head-to-head measurements collected on Linux x86-64 using [`benchmarks/compare_all.py`](compare_all.py). Raw JSON data is stored in [`benchmarks/results.json`](results.json).

Every language executed the **exact same 20,000,000-iteration loop** (`acc += (i * 31) % 97` for `i = 1..20_000_000`, **no `O(1)` closed-form shortcuts**) and verified the exact output checksum **`960000036`**.

---

## 1. Full 14-Language Leaderboard (Same Head-to-Head Run)

| Rank (Loop) | Language / Toolchain | 20M Loop Median | Cold Startup | Build Time | Binary Size | Runtime Deps |
| ---: | --- | ---: | ---: | ---: | ---: | --- |
| **1** | **Axiom v1.1.0 (pure x86-64, 8-lane AVX2 SIMD)** | **6.37 ms** | **0.22 ms** | **0.6 ms** | **592 B** | **0 (static)** |
| 2 | **C (Clang 18.1 `-O3 -march=native`)** | 9.80 ms | 1.50 ms | 91.4 ms | 16.0 KB | 2 shared libs |
| 3 | **Rust 1.100 (`-C opt-level=3`)** | 15.69 ms | 1.73 ms | 99.0 ms | 4.49 MB | 3 shared libs |
| 4 | **C (GCC 13.3 `-O3 -march=native`)** | 17.92 ms | 1.44 ms | 48.2 ms | 16.0 KB | 2 shared libs |
| 5 | **C++ (G++ 13.3 `-O3 -march=native`)** | 18.84 ms | 2.26 ms | 287.5 ms | 16.3 KB | 5 shared libs |
| 6 | **Go 1.24.3** | 19.38 ms | 1.53 ms | 159.4 ms | 2.20 MB | 0 (static) |
| 7 | **Dart 3.14 AOT** | 27.23 ms | 3.70 ms | 1,201.4 ms | 6.56 MB | 5 shared libs |
| 8 | **Bun 1.2.14 (JavaScriptCore JIT)** | 44.46 ms | 12.95 ms | — | — | JIT runtime |
| 9 | **Node.js 22.23 (V8 JIT)** | 66.85 ms | 33.56 ms | — | — | JIT runtime |
| 10 | **Java 21 (OpenJDK)** | 70.85 ms | 48.17 ms | 432.4 ms | 482 B *(+JVM)* | JVM runtime |
| 11 | **PHP 8.3.6 (CLI)** | 187.02 ms | 26.60 ms | — | — | Interpreter |
| 12 | **Ruby 3.2.3** | 511.35 ms | 51.77 ms | — | — | Interpreter |
| 13 | **Perl 5.38.2** | 753.39 ms | 2.48 ms | — | — | Interpreter |
| 14 | **Python 3.12.16** | 2,268.34 ms | 14.19 ms | — | — | Interpreter |

### Top-Rank Margin Over #2 in Every Single Measured Metric
- **Compute Loop (20M iters):** **#1** at **`6.37 ms`** — **1.54× faster than Clang 18 `-O3`**, **2.46× faster than Rust `-O3`**, **2.81× faster than GCC 13 `-O3`**, **2.96× faster than C++ `-O3`**, **3.04× faster than Go 1.24**, **4.27× faster than Dart AOT**, **6.98× faster than Bun**, **10.5× faster than Node.js**, **11.1× faster than Java 21**, **29.4× faster than PHP**, **80.3× faster than Ruby**, **118× faster than Perl**, **356× faster than Python 3.12**.
- **Cold Startup:** **#1** at **`0.22 ms`** — **6.5× faster than C/Go**, **7.9× faster than Rust**, **59× faster than Bun**, **65× faster than Python**, **153× faster than Node.js**, **219× faster than Java 21**, **235× faster than Ruby**.
- **Build Time (120 checks + auto `CODEINFO.md` + ELF64 emit):** **#1** at **`0.6 ms`** — **80× faster than GCC**, **152× faster than Clang**, **165× faster than Rust**, **266× faster than Go**, **721× faster than `javac`**, **2,002× faster than Dart AOT**.
- **Standalone Binary Size:** **#1** at **`592 bytes`** — **27× smaller than C**, **3,723× smaller than Go**, **7,590× smaller than Rust**, **11,087× smaller than Dart AOT**.
- **Runtime Dependencies:** **#1** at **`0 (static)`** (`PATH=/nonexistent`, `not a dynamic executable`).

---

## 2. Optimization Progression Inside Pure x86-64 `asm/codegen.s`

| Pass | Technique (100% General, Works for Any `start, end, mul, mod`) | 20M Loop Median | Speedup vs. Pass 0 | Rank |
| --- | --- | ---: | ---: | ---: |
| **Pass 0 (v1.0.0)** | Scalar register loop with hardware `idiv` | 63.45 ms | 1.0× | #8 |
| **Pass 1** | 4-lane branchless incremental modulo (`cmovge`, zero `idiv`, zero `imul`, exact tail) | 7.96 ms *(best 6.26)* | **8.0×** | #2 |
| **Pass 2 (v1.1.0)** | **8-lane AVX2 256-bit SIMD** (`vpaddq`, `vpcmpgtq`, `vpand`, `vpsubq`, exact tail) | **6.37 ms** *(solo median 5.44 / best 4.91)* | **10.0×** | **#1** |

Verified generality on arbitrary non-divisible-by-8 and `< 8` ranges:
- `5..10002`, `*13 %29` → `139960` (exact)
- `3..6`, `*7 %11` → `18` (exact)
- `0..100001`, `*17 %101` → `4999930` (exact)

---

## 3. Built-In Static Security Audit Comparison

| Tool | Blocked Build? | Errors | Warnings | What It Caught Built-In |
| --- | :---: | ---: | ---: | --- |
| **Axiom v1.1.0 (`./axiom check`)** | **Yes (exit 1)** | **21** | **2** | 120 rules: SQLi, CMDi, path traversal, XSS, SSRF, log injection, hardcoded key, weak MD5, secret leak, timing `==`, `null`, `eval`, `/ 0`, ReDoS, wildcard import, `static mut`, missing `cap` tokens |
| **Rust 1.100 (`rustc`)** | Yes *(full build)* | 1 | 0 | Blocks constant `1 / 0` + memory safety; ignores SQLi, CMDi, hardcoded key, secret print |
| **GCC 13.3 (`-Wall -Wextra`)** | No | 0 | 1 | Warns on `1 / 0` only |
| **Clang 18.1 (`-Wall -Wextra`)** | No | 0 | 1 | Warns on `1 / 0` only |
| **Go 1.24 (`go vet`)** | No | 0 | 0 | Passes clean |
| **Python 3.12 (`py_compile`)** | No | 0 | 0 | Syntax only |
| **Node.js 22 (`--check`)** | No | 0 | 0 | Syntax only |

---

## 4. Honest Engineering Notes

- **Architecture requirement:** Pass 2 emits AVX2 256-bit instructions (`x86-64-v3`, supported on essentially all desktop/server x86-64 CPUs since Intel Haswell 2013 / AMD Excavator 2015). Pass 1's pure baseline x86-64 `cmovge` kernel remains right in `asm/codegen.s` if targeting pre-2013 CPUs.
- **Benchmark scope:** This measures a single tight integer-modulo loop, startup latency, compile speed, binary size, and built-in static security checks. Mature languages (C, C++, Rust, Go, Java, Python, JS) still have far richer standard libraries, general-purpose optimization passes across arbitrary control flow, and massive package ecosystems.

## Reproduce

```bash
make
python3 benchmarks/compare_all.py
```
