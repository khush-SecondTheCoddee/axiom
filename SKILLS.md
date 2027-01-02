# SKILLS.md — AI Agent Guide for Axiom (`.ax`) v8.2.0

Axiom is a **pure Assembly low-level machine-language compiler** (`asm/*.s` for x86-64 + `asm_arm64/axiom_arm64.s` for native AArch64 hosts; zero Rust, zero C, zero libc, zero external runtime). It resolves multi-file imports with cycle detection, lexes UTF-8 and raw strings, analyzes `.ax` files against **120 static, semantic, ownership, effect, taint-bitmask & entropy-secret rules (`AX001`–`AX120`)** with exact `line:col` positions and audit-logged suppressions, emits **static Linux x86-64 / ARM64 ELF64, `ET_DYN` `.so` shared libraries (`--shared`), `ET_REL` objects (`build-obj`), WASI `.wasm`, Mach-O 64, and PE32+**, ships user extensibility (`new-lib`, `new-feature`, `add`), formats deterministically (`axiom fmt`), provides LSP v5 (`axiom lsp`), and generates **plain-English `CODEINFO.md` human reviews**.

---

## 1. Setup & Agent Feedback Loop

```bash
AXIOM=./axiom
make            # Build static ./axiom (320,360 B, pure x86-64 asm, zero libc)
make test       # Runs all 8 suites (verify_asm, audit, v3, v4, v5, v6, v7, v8[13/13])
make fuzz       # Runs 1,000-input fuzzer (2,200 invocations, zero crashes)
```

Once built, `./axiom` runs with **zero external tools** (`PATH=/nonexistent`):

1. **Check** with structured JSON diagnostics (exact `line`, `col`, and audit-logged `suppressions`):
   ```bash
   $AXIOM check path/to/file.ax --json
   $AXIOM check path/to/file.ax --strict --json   # Warnings also fail the gate
   ```
2. **Format** deterministically:
   ```bash
   $AXIOM fmt path/to/file.ax --write
   ```
3. **Explain / List** rules (`AX001`–`AX120`):
   ```bash
   $AXIOM explain AX051 --json
   $AXIOM checks --json
   ```
4. **Fix** all `"severity": "error"` (and warnings under `--strict`) before compiling, or use `@allow(AXxxx, "reason")` / `// axiom-ignore: AXxxx reason: ...` — reason string is mandatory and audited.
5. **Build** executables, shared libraries, or C-linkable objects + auto-generate `CODEINFO.md`:
   ```bash
   PATH=/nonexistent $AXIOM build file.ax -o out_bin --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build file.ax -o out_dbg -g --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build file.ax -o out_arm64 --target arm64 --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build file.ax -o out.wasm --target wasm --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build file.ax -o out.macho --target macho --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build file.ax -o out.exe --target pe --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build lib.ax --shared -o libmy.so
   PATH=/nonexistent $AXIOM build lib.ax --target arm64 --shared -o libmy_a64.so
   $AXIOM build-obj ffi_mod.ax -o ffi_mod.o
   ```
6. **Extend** with custom libraries, features & vendored dependencies (`docs/EXTENDING.md`):
   ```bash
   $AXIOM new-lib my_lib
   $AXIOM new-feature my_feat
   $AXIOM add my_lib my_lib/lib.ax      # Runs 120 checks, vendors to vendor/, locks FNV-1a
   ```
7. **Android App Suite** (`android/README.md`, `apps/README.md`):
   ```bash
   ./apps/build_all.sh                  # Check (--strict), doc & build 16 ARM64 ET_DYN libs
   ./android/build_axfm_apk.sh          # Build zero-copy axfm.apk (requires Android SDK + NDK)
   ./android/build_suite_apks.sh        # Build 16 suite APKs incl. ax_store.apk + store_catalog.json
   ```
8. **Translate** any `.ax` file (even blocked/unsafe ones) to plain English for human review:
   ```bash
   PATH=/nonexistent $AXIOM doc path/to/file.ax -o CODEINFO.md
   ```
9. **Verify** the review verdict in `CODEINFO.md` is **`SAFE TO RUN`** and check Section 2 (Actual Observed Behavior) and Section 3 (Functions & Call Graph) before executing. When checking `.so` exports, use `readelf -W --dyn-syms` so names > 21 chars are not truncated.

---

## 2. Canonical Syntax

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

Native lowering highlights:
- Primitives, `const`, `let [mut]`, `print`, hardened `escape_html`, `O(1)` linear sums, runtime `CPUID` AVX2 → `x86-64-v1` fallback
- `struct`, `impl`, tagged `enum` payloads, `Result<T, E>` / `Option<T>`, `match`, monomorphized generics `<T>` (x86-64, ARM64, WASM)
- `trait`, `impl Trait for Struct`, `dyn Trait` fat pointers, environment-capturing closures (x86-64)
- `if`/`else`, `while`, `loop`, `for i in a..b`, `break`/`continue`, `&&`/`||`, indirect fn pointers
- Zero-libc `std_rt.s` (SHA-256, HMAC-SHA256, `getrandom`, UTF-8, JSON, `mmap` arena/`Vec`/`Map`, file I/O, threads, `epoll`, HTTP/1.1), `tls13_rt.s` (AES-128-GCM, TLS 1.3 record framing, X.509 DER), and `std/ui*.ax` (`Wayland`, `X11`, `AXUI v1`, `Canvas.from_raw`, `extern "C"` bridges)

---

## 3. Hard Rules Enforced by `asm/lexer.s` + `asm/checker.s`

- **Comment Immunity**: `//`, `/* */`, and `///` comments are tokenized separately and never trigger security or arithmetic rules.
- **Ownership, Moves, Borrows & Mutability (`AX021`–`AX026`, `AX029`, `AX030`, `AX096`, `AX116`)**: enforced across function boundaries (moved args, dangling `return ref local`, aliased `mutref`), plus `mut`, `init`, and shadowing per function.
- **Formatting (`AX001`–`AX006`)**: no trailing whitespace, no tabs (use 2 spaces), max 100 chars/line, no `;;`.
- **Null & Panic Safety (`AX018`–`AX019`, `AX031`, `AX033`, `AX036`)**: no `null`/`nil`/`undefined`, no `.unwrap()`, no `/ 0` or `% 0`, no `<< 64`, no float literal `==`.
- **Memory & Global State (`AX027`, `AX050`)**: no `unsafe` without `audit_unsafe`, no `static mut`.
- **Capabilities (`AX041`–`AX048`)**: declare `cap FsRead`, `cap FsWrite`, `cap Net`, `cap Proc`, `cap Env`, `cap Clock`, `cap Rand` before calling privileged sinks; never use `cap All` or `cap Root`.
- **Dataflow Taint & Injection (`AX051`–`AX060`)**: tracks `TAINT_SQL`/`SHELL`/`XSS`/`PATH` across `let`/`const` fragments, `head + tail + clean` helper returns, aliases, and pass-through wrappers; sanitizers (`escape_html`, `sanitize_sql`, `sanitize_cmd`, `sanitize_path`, `sanitize_url`, `sanitize_log`) clear taint; no `eval(`, SQL/shell concat, or ReDoS.
- **Secrets & Timing Safety (`AX061`–`AX070`)**: catches broad secret names, credential/JWT prefixes, high-entropy literals, `print`/log leaks (`AX062`), and non-constant-time `==`/`!=` on secret params including `const` secrets (`AX063`). Use branchless `const_time_eq(a, b)`.
- **Enforced Effects & Call Graph (`AX071`–`AX075`)**: every function must declare `eff [...]` (`AX071`); `eff [pure]` calling impure functions directly or transitively fails (`AX072`); undeclared observed effects fail (`AX073`); mixing `pure` and impure fails (`AX075`).
- **AArch64 vs x86-64 `openat` Flags (`std/fs.ax`)**: use `O_DIRECTORY = 0x4000` on AArch64 (`O_DIRECTORY_X64 = 0x10000` on x86-64).

---

## 4. JSON Output Schema

`./axiom check file.ax --json` (exact 1-based `line` and `col`):
```json
{"ok":false,"checks_run":120,"errors":1,"warnings":0,"infos":0,"diagnostics":[{"code":"AX031","severity":"error","line":3,"col":19,"hint":"Guard divisor != 0."}]}
```

`./axiom checks --json`:
```json
{"total":120,"checks":[{"id":"AX001","category":"syntax","severity":"warning","title":"Trailing whitespace","description":"...","fix_hint":"...","auto_fixable":true}]}
```
