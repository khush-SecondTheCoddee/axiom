# Axiom Engineering Checklist & Roadmap (`v8.2.0`)

Honest status tracking across all systems-language, GUI, extensibility, and Android layers:

## Pillar 1 — Core Language & Compiler Features
- [x] Multi-file module system (`use` / `import`) with DFS circular-import detection (`asm/modules.s`)
- [x] Full lexer hardening (UTF-8 identifiers, raw strings `r"..."`, exact `line:col`, comment immunity) (`asm/lexer.s`)
- [x] Inter-procedural effect inference & enforcement (`eff [pure|io.read|io.write|net|proc|env|clock|rand]`) (`asm/checker.s`)
- [x] Ownership & borrow checking across function boundaries (`AX021`–`AX026`, `AX029`, `AX030`, `AX096`, `AX116`)
- [x] Native x86-64 codegen for `struct`, `impl` methods, field mutation, tagged `enum` payloads, `Result<T, E>`, `Option<T>`, `match`, and monomorphized `<T>` generics (`asm/codegen_lang.s`)
- [x] ARM64 & WASI WASM lowering for `struct`, tagged `enum`, `Result`/`Option`, `match`, and generic `<T>` (`asm/codegen_arm64_v6.s`, `asm/codegen_wasm_v6.s`)
- [x] Full control flow (`if`/`else`, `while`, `loop`, `for i in a..b`, `break`, `continue`, short-circuit `&&`/`||`, recursion, indirect function pointers)
- [x] Compile-time constant folding & CFG reachability dead-function elimination (DCE)
- [x] Dynamic trait dispatch (`trait`, `impl Trait for Struct`, `dyn Trait` fat pointers `(data_ptr, vtable_ptr)`, indirect `call [vtable + slot*8]`) & environment-capturing closures (`|x| expr`, `move |p, q| expr`, block-body closures) (`asm/codegen_lang.s`)

## Pillar 2 — Security & Static Analysis Engine (`AX001`–`AX120`)
- [x] Entropy & prefix secret detection (`AX061`) incl. hex keys, base64, JWTs, API keys
- [x] Return-value split-string taint (`AX051`–`AX054`) across `let`/`const` fragments, `head + tail + clean`, and pass-through wrappers (`sanitize_filter(raw) -> raw`)
- [x] Verified per-sink sanitizer registry (`sanitize_sql`, `sanitize_cmd`, `sanitize_path`, `escape_html`, `sanitize_url`, `sanitize_log`)
- [x] Cross-function & `const`-secret timing-unsafe equality detection (`AX063`)
- [x] Branchless `const_time_eq` parity across **x86-64, ARM64, and WASI WASM**
- [x] Audit-logged suppressions (`@allow(AXxxx, "reason")` + `// axiom-ignore:`)
- [x] `--strict` mode on `axiom check` (warnings treated as build-blocking failures)

## Pillar 3 — Codegen, Runtime & Performance
- [x] Runtime CPUID AVX2 → `x86-64-v1` fallback (2.02× speedup on 20M modulo loop) & `O(1)` linear sums
- [x] Zero-libc PIC runtime (`asm/std_rt.s`): FIPS 180-4 SHA-256, RFC 2104 HMAC-SHA256, `getrandom` CSPRNG, UTF-8 scalar count, JSON int parse, `mmap` arena/`Vec`/`Map`, raw Linux file I/O, Prime Sieve, Matrix Multiply
- [x] Zero-libc Linux OS threads (`clone`+`mmap` stacks+`lock xadd`+`futex`), `epoll` async event loop (`pipe2`+`epoll_create1`+`epoll_ctl`+`epoll_wait`), and TCP loopback HTTP/1.1 (`socket`/`bind`/`listen`/`fork`/`connect`/`accept`)
- [x] True System V AMD64 ELF64 `ET_REL` C FFI (`extern "C"` via `axiom build-obj`, `.note.GNU-stack`, `R_X86_64_PLT32`, verified linking with `gcc`)
- [x] Strict W^X (`PF_R | PF_X` / `RW`) PT_LOAD segments on emitted ELF64 executables & shared libraries
- [x] Per-statement DWARF v4 `.debug_line` (`-g`) verified with `readelf --debug-dump=decodedline` (0 warnings)
- [x] Pure zero-libc x86-64 Assembly **FIPS 197 AES-128**, **NIST SP 800-38D AES-128-GCM** (GF(2^128) GHASH + branchless constant-time tag verify, TC2 & TC4 verified vs OpenSSL `libcrypto`), **RFC 8446 §7.1 HKDF-Expand-Label + §5.2 TLS 1.3 `TLSCiphertext` record framing** (incl. AAD downgrade tamper rejection), and **ASN.1 DER X.509 v3 certificate parser** (`asm/tls13_rt.s`, `std/tls.ax`). *(For full OS root-CA PKI chain verification and X25519 network handshakes, link OpenSSL/rustls via `extern "C"` FFI.)*
- [x] Native AArch64 host-side compiler binary (`asm_arm64/axiom_arm64.s`) built & executed natively on `ubuntu-24.04-arm` (zero QEMU!): `--version`, comment-immune `check`, and direct static `EM_AARCH64` ELF64 + `CODEINFO.md` emission (`build`). *(Focused host-side core subset; full 120-rule/v8 codegen lives in `asm/*.s`.)*
- [x] AArch64 & x86-64 `std/fs.ax` ABI-accurate `openat` flag constants (`O_DIRECTORY=0x4000` on AArch64 vs `0x10000` on x86-64)

## Pillar 4 — Tooling & Verification
- [x] 6-job native GitHub Actions CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)): `linux-x64`, `linux-arm64-native` (zero QEMU), `macos-native` (`otool` Mach-O 64), `windows-native` (PE32+ execution), `android-apks` (17 signed APKs + `store_catalog.json`), and `android-jni-arm64-native` (16/16 APK JNI bridges executed natively)
- [x] Automated fuzzer: **1,000 inputs / 2,200 invocations, 0 crashes** (`tests/fuzz.sh`)
- [x] Deterministic formatter (`axiom fmt`), typed AST (`axiom ast`), `axiom run`, `axiom test`, `axiom init` (`axiom.toml` + FNV-1a `axiom.lock`)
- [x] LSP v5.0.0 (`axiom lsp`): diagnostics, hover, completion, workspace-indexed cross-module `definition`, `rename` (`WorkspaceEdit`)
- [x] Sustained compute benchmarks (`benchmarks/v5_bench.py`: MatMul 64×64, Prime Sieve 100k, SHA-256, JSON parse 10k, cold-start)

## Pillar 5 — Universal Zero-Libc GUI, `AXUI v1` & `extern "C"` Bridges (`v8.0.0`)
- [x] Raw Linux GUI/IPC syscalls (`memfd_create=319`, `ftruncate=77`, `sendmsg=46`/`recvmsg=47` with verified `SCM_RIGHTS` fd passing, `clock_gettime=228`) (`asm/std_rt.s`, `asm/ui_rt.s`)
- [x] Pure zero-libc wire backends: Wayland (`std/ui_wayland.ax`), X11 / Termux-X11 fallback (`std/ui_x11.ax`), and custom `AXUI v1` binary IPC protocol (`std/ui_axui.ax`, verified 5/5 over `AF_UNIX` `socketpair`)
- [x] Stable `extern "C"` surface bridge ABI (`ffi/ui_bridge.h`, `std/ui_ffi.ax`, 5th/6th arg `r8`/`r9` in `asm/codegen_ffi.s`) + reference stubs (`ui_stub_linux_sdl.c`, `ui_stub_win32.c`, `ui_stub_macos_cocoa.m`, `ui_stub_android_jni.c`)
- [x] Immediate/retained `ARGB8888` `mmap` & `Canvas.from_raw` stride-aware rendering + clip bounds + source-over alpha + 8×16 bitmap font (`std/ui_draw.ax`), dirty-rect `SceneNode` tree (`std/ui_scene.ax`), unified `std/ui.ax` (10 widgets, dark/light `Theme`, flex layout), and flagship `examples/axfm_gui.ax`
- [x] `tests/v8_regression.sh` (**13/13 checks** incl. `UI_FFI_OK`, `libaxfm.so`, custom `.so`, `new-lib`/`new-feature`/`add`, `1080×2400` folder double-tap regression, 16/16 suite apps, strict `R E` W^X)

## Pillar 6 — Extension System & 17-App Android Suite (`v8.1.0`–`v8.2.0`)
- [x] User extensibility (`asm/ext.s`): `new-lib`, `new-feature`, and security-gated `add` (offline `vendor/` + 64-bit FNV-1a `axiom.lock` + `axiom.toml`), documented in [docs/EXTENDING.md](docs/EXTENDING.md)
- [x] ARM64 & x86-64 `ET_DYN` shared library emitter (`--shared`, `asm/codegen_so.s`): fixed `.dynsym` (`0x0200`) / `.dynstr` (`0x0400`) / SysV `.hash` (`0x0C00`) layout for up to 16 exported functions, `0x10000` page alignment, strict W^X
- [x] Fixed `libaxfm.so` folder double-tap `SIGSEGV` (`exit=139`) in `asm_arm64/axfm_fb_arm64.s` (+ regenerated `asm/axfm_fb_arm64_blob.s` and `asm/axfm_fb_rt.s` rollback parity): verified on valid, empty, and `chmod 000` unreadable directories at `1080×2400`
- [x] Native-resolution zero-copy `axfm.apk` (`dev.axiom.fm`, `v8.0.0`, `115,389 B`, `android/build_axfm_apk.sh`): NDK `AndroidBitmap_lockPixels` JNI bridge + `Choreographer` 60/90/120 Hz VSync + `MANAGE_EXTERNAL_STORAGE`
- [x] 16 ARM64 `ET_DYN` domain libraries (`apps/*/lib.ax`, `apps/build_all.sh`): all pass `--strict` (`0` errors, `0` warnings), generate `CODEINFO.md`, and vendor `ax_common.ax`
- [x] Shared `AxiomUi` OLED Dark / Clean Light design kit (`android/suite_apps/common/AxiomUi.java`), squircle gradient 192×192 PNG icons, and 15 real working Android apps (`android/build_suite_apks.sh`)
- [x] **Axiom App Store (`ax_store.apk`, `dev.axiom.store`, `v8.2.0`):** offline bundled `assets/catalog.json`, `QUERY_ALL_PACKAGES` install/update detection, search/category pills, optional remote catalog URL refresh, SHA-256-verified downloads, and `ApkProvider.java` install handoff
- [x] CI jobs `android-apks` + `android-jni-arm64-native` verifying **17 signed APKs** and **16/16 native ARM64 JNI bridges** (all 6/6 jobs green on `83cb445`)

## Future Enhancements (Post-`v8.2.0`)
- [ ] Optional camera barcode scanner integration for `ax_qr.apk` (currently generation-only)
- [ ] Release keystore signing + automated GitHub Releases upload job inside CI (using `GITHUB_TOKEN`)
- [ ] RISC-V (`rv64gc`) backend and expanded `asm_arm64/` host-side compiler parity
