# SKILLS.md — AI Agent Guide for Axiom (`.ax`) v1.0.0

Axiom is a **pure x86-64 low-level machine-language compiler** (written directly in `asm/*.s`, zero Rust, zero C, zero libc, zero external runtime). It checks `.ax` files against **120 static & security rules (`AX001`–`AX120`)**, emits **standalone static Linux x86-64 ELF64 binaries**, and automatically generates **plain-English `CODEINFO.md` human reviews**.

---

## 1. Setup & Agent Feedback Loop

```bash
AXIOM=./axiom
make            # Build ./axiom once using GNU as + ld -nostdlib -static
```

Once built, `./axiom` runs with **zero external tools** (`PATH=/nonexistent`):

1. **Check** with structured JSON diagnostics (all 120 rules):
   ```bash
   $AXIOM check path/to/file.ax --json
   ```
2. **Explain** any rule ID (`AX001`–`AX120`):
   ```bash
   $AXIOM explain AX051 --json
   ```
3. **List** all 120 checks:
   ```bash
   $AXIOM checks --json
   ```
4. **Fix** all `"severity": "error"` diagnostics before compiling.
5. **Build** standalone static ELF64 binary + auto-generate `CODEINFO.md`:
   ```bash
   PATH=/nonexistent $AXIOM build path/to/file.ax -o out_bin --codeinfo CODEINFO.md
   ```
6. **Translate** any `.ax` file (even blocked/unsafe ones) to plain English for human review:
   ```bash
   PATH=/nonexistent $AXIOM doc path/to/file.ax -o CODEINFO.md
   ```
7. **Verify** the review verdict in `CODEINFO.md` is **`SAFE TO RUN`** before executing `./out_bin`.

---

## 2. Canonical Syntax (Current Pure x86-64 Emitter)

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

Currently lowered directly to raw x86-64 machine code by `asm/codegen.s`:
- `const NAME: i64 = <int>;`
- `let [mut] name [: T] = <int | "str" | escape_html("...")>;`
- `print(<"str" | int | const | var | escape_html("...")>);`
- Automatic HTML escaping (`<`, `>`, `&`, `"`) into `.rodata`
- Embedded bare-metal x86-64 `__rt_print_i64` routine using `sys_write`
- Clean `sys_exit(0)` termination

---

## 3. Hard Rules Enforced by `asm/checker.s`

- **Formatting (`AX001`–`AX006`)**: no trailing whitespace, no tabs (use 2 spaces), max 100 chars/line, no `;;`.
- **Null & Panic Safety (`AX018`–`AX019`, `AX031`, `AX033`, `AX036`)**: no `null`/`nil`/`undefined`, no `.unwrap()`, no `/ 0` or `% 0`, no `<< 64`, no float literal `==`.
- **Memory & Global State (`AX027`, `AX050`)**: no `unsafe` without `audit_unsafe`, no `static mut`.
- **Capabilities (`AX041`–`AX048`)**: declare `cap FsRead`, `cap FsWrite`, `cap Net`, `cap Proc`, `cap Env`, `cap Clock`, `cap Rand` before calling privileged sinks; never use `cap All` or `cap Root`.
- **Taint & Injection (`AX051`–`AX060`)**: do not pass `Tainted<Str>` straight to `sql.query`, `proc.exec`, `fs.read`, `http.html`, `net.get`, or `log.info`; no `eval(`; no SQL/shell string concat; no ReDoS `(a+)+` / `(.*)*`.
- **Secrets & Crypto (`AX061`–`AX070`)**: no hardcoded `"sk-"`/`"AKIA"`/`"ghp_"`; never `print(token)` or `token ==` on `Secret<T>`; no `md5`/`sha1`/`rc4`/`des`/`rand.fast`; no `tls_verify: false`; no `0o777`/`0o666`.
- **Effects, Contracts & AI Hygiene (`AX071`, `AX081`–`AX083`, `AX089`, `AX095`, `AX100`, `AX103`, `AX109`, `AX112`, `AX119`)**: document `pub fn` with `///`; declare `eff [...]`; no `pre false`/`post false`/`assert false`; no `while true` or empty `Err(_) => {}`; no `HashMap` iteration; no wildcard `use mod.*;`.

---

## 4. JSON Output Schema

`./axiom check file.ax --json`:
```json
{"ok":false,"checks_run":120,"errors":21,"warnings":4,"infos":0,"diagnostics":[{"code":"AX112","severity":"error","line":2,"col":1,"hint":"Import explicit symbols."}]}
```

`./axiom checks --json`:
```json
{"total":120,"checks":[{"id":"AX001","category":"syntax","severity":"warning","title":"Trailing whitespace","description":"...","fix_hint":"...","auto_fixable":true}]}
```
