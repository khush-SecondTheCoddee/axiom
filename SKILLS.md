# SKILLS.md — AI Agent Guide for Axiom (`.ax`) v3.0.0

Axiom is a **pure x86-64 low-level machine-language compiler** (written directly in `asm/*.s`, zero Rust, zero C, zero libc, zero external runtime). It resolves multi-file imports with cycle detection, lexes UTF-8 and raw strings, analyzes `.ax` files against **120 static, semantic, ownership, effect, taint-bitmask & entropy-secret rules (`AX001`–`AX120`)** with exact `line:col` positions and audit-logged suppressions, emits **standalone static Linux x86-64 ELF64, ARM64 ELF64, or WASI WebAssembly binaries**, formats source deterministically (`axiom fmt`), and generates **accurate plain-English `CODEINFO.md` human reviews**.

---

## 1. Setup & Agent Feedback Loop

```bash
AXIOM=./axiom
make            # Build ./axiom once using GNU as + ld -nostdlib -static -z noexecstack
make test       # Runs verify_asm.sh (8) + audit_regression.sh (10) + v3_regression.sh (11)
make fuzz       # Runs 200-input fuzzer (400 invocations, zero crashes)
```

Once built, `./axiom` runs with **zero external tools** (`PATH=/nonexistent`):

1. **Check** with structured JSON diagnostics (exact `line`, `col`, and audit-logged `suppressions`):
   ```bash
   $AXIOM check path/to/file.ax --json
   ```
2. **Format** deterministically (strips trailing WS, tabs → 2 spaces, `;;` → `;`, preserves strings):
   ```bash
   $AXIOM fmt path/to/file.ax --write
   ```
3. **Explain** any rule ID (`AX001`–`AX120`):
   ```bash
   $AXIOM explain AX051 --json
   ```
4. **List** all 120 checks:
   ```bash
   $AXIOM checks --json
   ```
5. **Fix** all `"severity": "error"` diagnostics before compiling (or use `@allow(AXxxx, "reason")` / `// axiom-ignore: AXxxx reason: ...` — reason string is mandatory and audited!).
6. **Build** standalone static binary (`x86_64`, `--target arm64`, or `--target wasm`) + auto-generate `CODEINFO.md`:
   ```bash
   PATH=/nonexistent $AXIOM build path/to/file.ax -o out_bin --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build path/to/file.ax -o out_arm64 --target arm64 --codeinfo CODEINFO.md
   PATH=/nonexistent $AXIOM build path/to/file.ax -o out.wasm --target wasm --codeinfo CODEINFO.md
   ```
6. **Translate** any `.ax` file (even blocked/unsafe ones) to plain English for human review:
   ```bash
   PATH=/nonexistent $AXIOM doc path/to/file.ax -o CODEINFO.md
   ```
7. **Verify** the review verdict in `CODEINFO.md` is **`SAFE TO RUN`** and check Section 2 (Actual Observed Behavior) and Section 3 (Functions & Call Graph) before executing `./out_bin`.

---

## 2. Canonical Syntax (Current Machine-Code Emitters)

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

Currently lowered directly to raw machine code by `asm/codegen.s` (x86-64) and `asm/codegen_arm64.s` (ARM64):
- `const NAME: i64 = <int>;`
- `let [mut] name [: T] = <int | "str" | escape_html("...")>;`
- `print(<"str" | int | const | var | escape_html("...")>);`
- Hardened HTML escaping (`<`, `>`, `&`, `"`, and `'` → `&#39;`) with backslash-escape decoding (`\"`, `\n`, `\t`)
- x86-64 also lowers single-statement `for` accumulation loops (`O(1)` closed-form for linear sums; runtime `CPUID` AVX2 → `x86-64-v1` fallback for modular loops)
- Embedded bare-metal integer printing via raw `sys_write` and clean `sys_exit(0)` termination

---

## 3. Hard Rules Enforced by `asm/lexer.s` + `asm/checker.s`

- **Comment Immunity**: `//`, `/* */`, and `///` comments are tokenized separately and never trigger security or arithmetic rules.
- **Ownership, Moves, Borrows & Mutability (`AX021`–`AX025`, `AX030`, `AX096`, `AX116`)**: tracks `mut`, `init`, `moved`, `imm_bor` (`ref`), `mut_bor` (`mutref`), `for_var`, and shadowing per function.
- **Formatting (`AX001`–`AX006`)**: no trailing whitespace, no tabs (use 2 spaces), max 100 chars/line, no `;;`.
- **Null & Panic Safety (`AX018`–`AX019`, `AX031`, `AX033`, `AX036`)**: no `null`/`nil`/`undefined`, no `.unwrap()`, no `/ 0` or `% 0`, no `<< 64`, no float literal `==`.
- **Memory & Global State (`AX027`, `AX050`)**: no `unsafe` without `audit_unsafe`, no `static mut`.
- **Capabilities (`AX041`–`AX048`)**: declare `cap FsRead`, `cap FsWrite`, `cap Net`, `cap Proc`, `cap Env`, `cap Clock`, `cap Rand` before calling privileged sinks; never use `cap All` or `cap Root`.
- **Dataflow Taint & Injection (`AX051`–`AX060`)**: taint from `Tainted<T>`, `env`, and `net` propagates through aliases and helper-function calls to `sql.query`, `proc.exec`, `fs.read`, `http.html`, `net.get`, and `log.info`; sanitizers (`escape_html`, etc.) clear taint; no `eval(`, SQL/shell concat, or ReDoS `(a+)+` / `(.*)*`.
- **Upgraded Secrets & Crypto (`AX061`–`AX070`)**: flags broad case-insensitive secret names (`api_key`, `password`, `salt`, `jwt`, `hmac`, `token`, `auth`, `credential`, `bearer`, `access_key`), 13 credential/JWT prefixes (`sk-`, `pk_live`, `AKIA`, `ASIA`, `ghp_`, `gho_`, `github_pat_`, `glpat-`, `xoxb-`, `xoxp-`, `AIza`, `eyJ`, `-----BEGIN`), and high-entropy token literals (len ≥ 20, ≥ 3 char classes, no whitespace or `<`/`>`); propagates secret status through aliases to flag `AX062` (`print`/log leaks) and `AX063` (non-constant-time `==`).
- **Enforced Effects & Call Graph (`AX071`–`AX075`)**: every function must declare `eff [...]` (`AX071`); `eff [pure]` calling impure functions directly or transitively fails (`AX072`); undeclared observed effects fail (`AX073`); mixing `pure` and impure fails (`AX075`).
- **Contracts & AI Hygiene (`AX081`–`AX083`, `AX089`, `AX095`, `AX100`, `AX103`, `AX109`, `AX112`, `AX119`)**: document `pub fn` with `///`; no `pre false`/`post false`/`assert false`; no `while true` or empty `Err(_) => {}`; no `HashMap` iteration; no wildcard `use mod.*;`.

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
