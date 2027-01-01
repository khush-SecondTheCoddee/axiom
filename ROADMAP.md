# Axiom Engineering Checklist & Roadmap (`v5.0.0`)

Honest status tracking across all systems-language layers:

## Pillar 1 — Core Language & Compiler Features
- [x] Multi-file module system (`use` / `import`) with DFS circular-import detection (`asm/modules.s`)
- [x] Full lexer hardening (UTF-8 identifiers, raw strings `r"..."`, exact `line:col`, comment immunity) (`asm/lexer.s`)
- [x] Inter-procedural effect inference & enforcement (`eff [pure|io.read|io.write|net|proc|env|clock|rand]`) (`asm/checker.s`)
- [x] Ownership & borrow checking across function boundaries (`AX021`–`AX026`, `AX029`, `AX030`, `AX096`, `AX116`)
- [x] Native x86-64 codegen for `struct`, `impl` methods, field mutation, tagged `enum` payloads, `Result<T, E>`, `Option<T>`, `match`, and monomorphized `<T>` generics (`asm/codegen_lang.s`)
- [x] Full control flow (`if`/`else`, `while`, `loop`, `for i in a..b`, `break`, `continue`, short-circuit `&&`/`||`, recursion, indirect function pointers)
- [x] Compile-time constant folding & CFG reachability dead-function elimination (DCE)
- [ ] Full lowering of structs/enums/generics to ARM64 & WASM backends (currently x86-64 native)
- [ ] Exhaustive trait/interface dynamic dispatch & closures capturing environment

## Pillar 2 — Security & Static Analysis Engine (`AX001`–`AX120`)
- [x] Entropy & prefix secret detection (`AX061`) incl. hex keys, base64, JWTs, API keys
- [x] Return-value split-string taint (`AX051`–`AX054`) across `let`/`const` fragments, `head + tail + clean`, and pass-through wrappers (`sanitize_filter(raw) -> raw`)
- [x] Verified per-sink sanitizer registry (`sanitize_sql`, `sanitize_cmd`, `sanitize_path`, `escape_html`, `sanitize_url`, `sanitize_log`)
- [x] Cross-function & `const`-secret timing-unsafe equality detection (`AX063`)
- [x] Branchless `const_time_eq` parity across **x86-64, ARM64, and WASI WASM**
- [x] Audit-logged suppressions (`@allow(AXxxx, "reason")` + `// axiom-ignore:`)

## Pillar 3 — Codegen, Runtime & Performance
- [x] Runtime CPUID AVX2 → `x86-64-v1` fallback (2.02× speedup on 20M modulo loop) & `O(1)` linear sums
- [x] Zero-libc PIC runtime (`asm/std_rt.s`): FIPS 180-4 SHA-256, RFC 2104 HMAC-SHA256, `getrandom` CSPRNG, UTF-8 scalar count, JSON int parse, `mmap` arena/`Vec`/`Map`, raw Linux file I/O, Prime Sieve, Matrix Multiply
- [x] Strict W^X (`PF_R | PF_X`) PT_LOAD segments on emitted v5 ELF64 binaries
- [x] Per-statement DWARF v4 `.debug_line` (`-g`) verified with `readelf --debug-dump=decodedline` (0 warnings)
- [x] Mach-O 64 (`LC_MAIN`, `entryoff=512`) & PE32+ (`DllCharacteristics=0x8160`, stack/heap reserves) structural headers
- [ ] Native macOS/Windows CI runner execution & full C FFI (`extern "C"`)
- [ ] OS threads (`clone`), channels, async `io_uring`, HTTP/TLS networking stack

## Pillar 4 — Tooling & Verification
- [x] GitHub Actions CI ([.github/workflows/ci.yml](.github/workflows/ci.yml))
- [x] Automated fuzzer: **1,000 inputs / 2,200 invocations, 0 crashes** (`tests/fuzz.sh`)
- [x] Deterministic formatter (`axiom fmt`), typed AST (`axiom ast`), `axiom run`, `axiom test`, `axiom init` (`axiom.toml` + FNV-1a `axiom.lock`)
- [x] LSP v5.0.0 (`axiom lsp`): diagnostics, hover, completion, workspace-indexed cross-module `definition`, `rename` (`WorkspaceEdit`)
- [x] Sustained compute benchmarks (`benchmarks/v5_bench.py`: MatMul 64×64, Prime Sieve 100k, SHA-256, JSON parse 10k, cold-start)
