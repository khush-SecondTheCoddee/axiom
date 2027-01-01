# Axiom (`.ax`) v7.0.0 — Pure Assembly Production Systems Language

**Zero Rust. Zero C. Zero Python. Zero Node. Zero libc. Zero external runtime.**

Axiom is an AI-native, capability-secure, low-level programming language whose **entire compiler (`asm/*.s` for x86-64 + `asm_arm64/axiom_arm64.s` native AArch64 host compiler), multi-file module resolver, UTF-8/raw-string lexer, typed AST (`axiom ast`), formatter (`axiom fmt`), stdio LSP v5.0.0 (`axiom lsp`), one-step runner (`axiom run`), test runner (`axiom test`), project scaffolder (`axiom init`), semantic/ownership/cross-function borrow/call-graph analyzer, 120-rule security checker (`AX001`–`AX120`), plain-English `CODEINFO.md` translator, per-statement DWARF v4 `-g` appender, zero-libc `std_rt.s` + `tls13_rt.s` runtimes (FIPS 197 AES-128, NIST SP 800-38D AES-128-GCM, RFC 8446 TLS 1.3 record framing + HKDF-Expand-Label, ASN.1 DER X.509 v3 parser, SHA-256, HMAC-SHA256, `getrandom` CSPRNG, UTF-8, JSON, `mmap` arena/`Vec`/`Map`, raw Linux file I/O, OS threads via `clone`+`futex`, `epoll` async I/O, TCP loopback HTTP/1.1, Sieve, MatMul), dynamic trait vtables & environment-capturing closures, ELF64 `ET_REL` C FFI emitter (`axiom build-obj`), and direct x86-64 ELF64, ARM64 ELF64, WASI WebAssembly, Mach-O 64 (`LC_MAIN`), and PE32+ emitters** are written in **pure Assembly**.

---

## What's New in v7.0.0
1. **Dynamic Trait Dispatch & Environment-Capturing Closures:** `asm/codegen_lang.s` compiles `trait`, `impl Trait for Struct`, `dyn Trait` fat pointers `(data_ptr, vtable_ptr)` with indirect `call [vtable + slot*8]` across function boundaries, and `|x| expr` / `move |p, q| expr` / block-body closures capturing outer locals into heap environment structs (`1,322 B` standalone binary -> `15\n30\n31\n142`).
2. **Pure x86-64 Assembly AES-128-GCM, TLS 1.3 Record Framing & X.509 DER Parser:** [asm/tls13_rt.s](asm/tls13_rt.s) implements zero-libc PIC **FIPS 197 AES-128**, **GF(2^128) GHASH + NIST SP 800-38D AES-128-GCM** (branchless constant-time 16-byte tag verification; TC2 & TC4 verified against OpenSSL `libcrypto` + 1-bit tamper rejection), **RFC 8446 §7.1 HKDF-Expand-Label + §5.2 `TLSCiphertext` record framing** (incl. AAD downgrade rejection), and an **ASN.1 DER X.509 v3 parser** (verified on a real 390B OpenSSL EC P-256 cert, `CN=axiom.local`, truncated DER rejection). For full OS root-CA PKI chain verification and X25519 network handshakes, link OpenSSL/rustls via `extern "C"` FFI.
3. **Native AArch64 Host-Side Compiler Binary:** [asm_arm64/axiom_arm64.s](asm_arm64/axiom_arm64.s) is a pure ARM64 Linux Assembly compiler (`SYS_OPENAT=56`, `SYS_READ=63`, `SYS_WRITE=64`, `SYS_EXIT=93`, zero libc) assembled and tested directly on `ubuntu-24.04-arm` in CI (zero QEMU!): `--version`, comment-immune security gate (`check`), and direct static `EM_AARCH64` ELF64 + `CODEINFO.md` emission (`build`).
4. **v7.0.0 Regression Suite:** [tests/v7_regression.sh](tests/v7_regression.sh) (6/6 checks, now 7 suites total under `make test`).

---

## What's New in v6.0.0
1. **ARM64 & WASM Lowering for `struct`/`enum`/`Result`/`match`/Generics:** [codegen_arm64_v6.s](asm/codegen_arm64_v6.s) (`808 B` `EM_AARCH64` ELF64 with `SYS_WRITE=64`/`SYS_EXIT=93` & runtime decimal print) and [codegen_wasm_v6.s](asm/codegen_wasm_v6.s) (`804 B` WASI `.wasm` with linear-memory `i32.store`/`i32.load`/`i32.eq`/`if`/`else`/`end`).
2. **OS Threads, Async `epoll` I/O & Loopback TCP/HTTP/1.1:** Zero-libc Linux syscalls in [std_rt.s](asm/std_rt.s): `thread_parallel_sum(4, 10000)` (`clone`+`mmap` stacks+`lock xadd`+`futex` = `50005000`, `751 B`), `epoll_async_echo(424242)` (`pipe2`+`epoll_create1`+`epoll_ctl`+`epoll_wait`, `511 B`), and `http_loopback_status()` (`socket`/`bind`/`getsockname`/`listen`/`fork`/`connect`/`accept`/`GET /health` -> `200 OK`, `873 B`).
3. **True C FFI (`extern "C"`):** [codegen_ffi.s](asm/codegen_ffi.s) emits genuine System V AMD64 ELF64 `ET_REL` objects (`axiom build-obj`) with `R_X86_64_PLT32` relocations and `.note.GNU-stack` (zero linker warnings). Tested linking natively with `gcc` against C functions (`C_FFI_OK=142`).
4. **Native Multi-OS CI Matrix (zero QEMU):** [.github/workflows/ci.yml](.github/workflows/ci.yml) runs `ubuntu-latest` (x86-64), **`ubuntu-24.04-arm` (native AArch64 silicon execution + native host compiler build!)**, **`macos-latest` (`otool` Mach-O 64 verification)**, and **`windows-latest` (native PE32+ `demo.exe` execution)**.

---

## Verified v5.0.0 Benchmarks (`benchmarks/v5_bench.py`)

| Benchmark | Binary Size | Build Time | Median Run | Min Run | Output |
|---|---:|---:|---:|---:|---|
| Cold-start (`machine_demo.ax`) | **391 B** | **0.588 ms** | **0.162 ms** | 0.141 ms | exact |
| 20M modulo loop (AVX2) | **728 B** | **0.298 ms** | **5.458 ms** | 5.107 ms | `960000036` |
| 20M modulo loop (`x86-64-v1` fallback) | 728 B | — | 11.028 ms | 8.820 ms | `960000036` |
| 64×64 Matrix Multiply | **642 B** | **0.668 ms** | **0.818 ms** | 0.664 ms | `18858330` |
| Prime Sieve (`100,000`) | **483 B** | **0.617 ms** | **0.783 ms** | 0.742 ms | `9592` |
| SHA-256 (`"The quick brown fox..."`) | **1,293 B** | **0.578 ms** | **0.281 ms** | 0.146 ms | FIPS 180-4 exact |
| JSON Parse (10,000× `json_get_int`) | **657 B** | **0.433 ms** | **0.722 ms** | 0.618 ms | `80800000` |
| ARM64 ELF64 (`machine_demo.ax`) | **304 B** | < 1 ms | *(structural)* | — | `EM_AARCH64` |
| WASI `.wasm` (`machine_demo.ax`) | **175 B** | < 1 ms | *(structural)* | — | `\0asm` v1 + `fd_write` |

*(Compiler static binary: **209,864 B** — strict W^X `PF_R|PF_X` segments on v5 binaries.)*

---

## What's New in v5.0.0

1. **Return-Value Split-String Taint (`AX051`–`AX054`):** Propagates `SYM_FRAG_SQL`/`SHELL`/`XSS`/`PATH` and `FN_RET_*` across `let` literals, `const` fragments, `head + tail + clean` helper returns, aliases, and pass-through wrappers (`sanitize_filter(raw) -> raw`). Verified by `hidden_vulns_v4.ax` catching `AX051`, `AX052`, `AX053`, `AX061`, `AX063`, `AX071`, and `AX073`.
2. **Full Native Codegen (`asm/codegen_lang.s`):** Real runnable x86-64 machine code for `struct` + `impl` methods + field mutation, tagged `enum` with payloads, `Result<T, E>` / `Option<T>`, `match` dispatch with payload binding, monomorphized generics (`fn add_gen<T>`), `if`/`else`, `while`, `loop`, `for i in a..b`, `break`/`continue`, short-circuiting `&&`/`||`, recursion, and indirect function pointers (`call rax`).
3. **Cross-Function Borrow Enforcement:** Enforces `AX021` (moved value passed across function boundary), `AX026` (dangling `return ref local`), and `AX029` (aliased `mutref` arguments), alongside `AX022`–`AX025`, `AX030`, `AX096`, `AX116`.
4. **Real Zero-Libc `std/` Runtime (`asm/std_rt.s`):** Lazily emitted PIC blobs for FIPS 180-4 **SHA-256**, RFC 2104 **HMAC-SHA256**, Linux `getrandom(318)` **CSPRNG**, **UTF-8** scalar count, **JSON** integer extraction, **`mmap`** arena / `Vec` / open-addressed `Map`, raw Linux `openat`/`read`/`write`/`close` file I/O, **Prime Sieve**, and **Matrix Multiply**.
5. **Per-Statement DWARF v4 `-g`, DCE & Cross-Platform Headers:** [debug_elf.s](asm/debug_elf.s) emits valid DWARF v4 `.debug_line` programs verified with `readelf --debug-dump=decodedline` (zero warnings, 56+ line rows on full programs). CFG reachability eliminates dead functions completely. Mach-O 64 adds `LC_MAIN` (`0x80000028`, `entryoff=512`); PE32+ adds `DllCharacteristics=0x8160` (NX/ASLR/High-Entropy) and stack/heap reserves.
6. **LSP v5.0.0 & 1,000-Input Fuzzer:** [lsp.s](asm/lsp.s) adds workspace symbol indexing, cross-module `textDocument/definition`, and `textDocument/rename` (`WorkspaceEdit`). [fuzz.sh](tests/fuzz.sh) runs **1,000 inputs / 2,200 compiler invocations** (including structs, enums, match, generics, multi-file imports) with **0 crashes**.

---

## Build, Test & Run

```bash
make clean && make          # Builds static 204 KB ./axiom (pure x86-64 asm)
make test                   # Runs all 5 suites (verify_asm, audit, v3, v4, v5)
make fuzz                   # Runs 1,000-input / 2,200-invocation fuzzer
python3 benchmarks/v5_bench.py

./axiom build examples/machine_demo.ax -o demo --codeinfo CODEINFO.md
./axiom build app.ax -o app_dbg -g
./axiom build app.ax -o app_arm64 --target arm64
./axiom build app.ax -o app.wasm --target wasm
./axiom build app.ax -o app.macho --target macho
./axiom build app.ax -o app.exe --target pe
./axiom run app.ax
./axiom test app.ax
./axiom init
./axiom ast app.ax
./axiom fmt app.ax --write
./axiom lsp
```

## Honest Verification Scope
- **Natively executed & verified on Linux `x86_64`:** static `x86_64` ELF64, full v5 language codegen (`struct`/`enum`/`match`/`generics`/`while`/`loop`/`&&`/`||`/`fnptr`), zero-libc `std_rt.s` (SHA-256, HMAC-SHA256, `getrandom`, UTF-8, JSON, `Vec`/`Map`/arena, file I/O, Sieve, MatMul), DCE, `-g` DWARF v4 `.debug_line` (`readelf --debug-dump=decodedline` zero warnings), `run`, `test`, `init`, `ast`, `fmt`, `lsp` (`hover`, cross-module `definition`, `rename`, `completion`), and `x86_64` `const_time_eq`.
- **Structurally verified on Linux (no target OS/emulator installed):** `arm64` ELF64 (incl. `const_time_eq`), WASI `.wasm` (incl. `const_time_eq`), macOS Mach-O 64 (`LC_MAIN`), and Windows PE32+ (`DllCharacteristics=0x8160`).
- **Remaining roadmap:** See [ROADMAP.md](ROADMAP.md) (e.g., native ARM64/WASM lowering of full v5 structs/enums, full C FFI, TLS/HTTP/threads, full `std/json` string/object AST).
