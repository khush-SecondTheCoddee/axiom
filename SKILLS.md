# SKILLS.md — AI Agent Guide for Axiom (`.ax`)

This file gives AI coding agents everything needed to write, verify, auto-repair, translate to plain English (`CODEINFO.md`), test, and compile **Axiom (`.ax`)** programs into standalone Linux x86-64 machine-code binaries (zero external compilers or libc required).

---

## 1. Compiler Location & Core Loop

```bash
AXIOM=./target/release/axiom
```

Always follow this tight agent feedback loop:

1. **Write** `.ax` source following the canonical rules below.
2. **Check** with structured JSON diagnostics (runs all 120 checks `AX001`–`AX120`):
   ```bash
   $AXIOM check path/to/file.ax --json
   ```
3. **Auto-fix** mechanical issues automatically:
   ```bash
   $AXIOM fix path/to/file.ax --write --json
   $AXIOM fmt path/to/file.ax --write
   ```
4. **Explain** any unfamiliar diagnostic code (`AX001`–`AX120`):
   ```bash
   $AXIOM explain AX051 --json
   ```
5. **Re-check** until `"errors": 0` (and `"warnings": 0` with `--strict` when possible).
6. **Test** built-in `test "..." { ... }` blocks natively (no external tools):
   ```bash
   PATH=/nonexistent $AXIOM test path/to/file.ax
   ```
7. **Build** standalone x86-64 ELF64 binary + auto-generate human-readable `CODEINFO.md`:
   ```bash
   PATH=/nonexistent $AXIOM build path/to/file.ax -o out_bin --profile safe
   ```
   - Use `--profile safe` (default) for runtime overflow, division-by-zero, bounds, and `pre`/`post` contract enforcement.
   - Use `--profile fast` for stripped single-cycle integer arithmetic.
   - Use `--backend c --profile fast` only if peak `clang -O3 -march=native -flto` loop speed is explicitly requested.
8. **Human review artifact**: Always inspect or share the generated `CODEINFO.md` (or run `$AXIOM doc file.ax -o CODEINFO.md`) so humans can verify permissions, verdict (`SAFE TO RUN` / `REVIEW NEEDED` / `BLOCKED`), and step-by-step behavior before executing.

---

## 2. Canonical Language Syntax Cheat Sheet

```axiom
mod my_module;

const MAX_LIMIT: i64 = 100;

/// Public functions MUST have a `///` doc comment (AX119).
pub fn clamp(val: i64, lo: i64, hi: i64) -> i64
  eff [pure]
  pre lo <= hi
  post ret >= lo && ret <= hi
  budget alloc 0
{
  if val < lo {
    return lo;
  }
  if val > hi {
    return hi;
  }
  return val;
}

fn main() -> i64 eff [io.write] {
  let result: i64 = clamp(50, 0, MAX_LIMIT);
  print(result);
  return 0;
}

test "clamp enforces bounds" {
  assert clamp(-1, 0, 10) == 0;
  assert clamp(15, 0, 10) == 10;
}
```

### Naming & Style Rules
- **2-space indentation**, no tabs (`AX002`), no trailing whitespace (`AX001`), max 100 chars/line (`AX003`).
- `snake_case` for functions, variables, parameters, struct fields (`AX007`).
- `PascalCase` for structs, enums, type aliases (`AX007`).
- `SCREAMING_SNAKE_CASE` for `const` declarations (`AX007`).
- Avoid ambiguous single-letter identifiers `l`, `I`, `O` and non-ASCII characters (`AX008`).
- Extract numeric literals `> 10` (except `100`, `1000`, and inside `const`/`test`) to named `const` values (`AX117`).
- Max function length: 60 lines (`AX118`); max nesting depth: 5 (`AX010`); max cyclomatic complexity: 12 (`AX099`).

---

## 3. Hard Security & Type Rules (Never Violate)

| Area | Rule | Required Pattern |
| --- | --- | --- |
| **No null** | `AX018` forbids `null`, `nil`, `undefined` | Use `Option<T>` (`Some(v)` / `None`) |
| **No panicking unwrap** | `AX019` forbids `.unwrap()` | Use exhaustive `match` (`AX093`) or `?` |
| **No ignored errors** | `AX091`, `AX100` forbid discarded `Result` or empty `Err` arm | Handle every `Ok`/`Err` explicitly |
| **Explicit casts only** | `AX016` forbids implicit numeric coercion | Use `cast<T>(expr)` |
| **Explicit effects** | `AX071`–`AX079` enforce exact `eff [...]` | `pure`, `io.read`, `io.write`, `net`, `proc`, `env`, `clock`, `rand`, `alloc`, `panic`, `state` |
| **Capabilities** | `AX041`–`AX050` forbid ambient authority & `static mut` | Pass `cap FsRead`, `cap FsWrite`, `cap Net`, `cap Proc`, `cap Env`, `cap Clock`, `cap Rand` (never `cap All`); acquire root clock only via `cap_clock()` in `main()` |
| **Taint tracking** | `AX051`–`AX060` block raw `Tainted<Str>` at sinks | Pass through `sanitize_sql`, `sanitize_cmd`, `sanitize_path`, `escape_html`, `sanitize_url`, or `sanitize_log` |
| **Secrets & crypto** | `AX061`–`AX070` guard keys, leaks, timing, weak algos | Never hardcode secrets (`sk-...`, passwords); never `print`/`log` `Secret<T>`; compare with `crypto.const_eq(a, b)`; avoid `md5`, `sha1`, `des`, `rc4`, `0o777` |
| **Contracts & bounds** | `AX081`–`AX090` check `pre`, `post`, `budget`, div guards | Guard division parameters with `pre d != 0`; constrain `ret` in `post`; no `pre false` / `post false` / `assert false` |
| **No wildcard imports** | `AX112` forbids `use foo.*;` | Import explicit symbols; remove unused imports (`AX113`) |
| **Precedence clarity** | `AX004` flags mixed bitwise/shift/cmp/arith without parens | Always parenthesize mixed operator expressions |

---

## 4. Machine-Readable Diagnostic Schema (`--json`)

`$AXIOM check <file> --json` outputs:

```json
{
  "ok": false,
  "file": "app.ax",
  "checks_run": 120,
  "errors": 1,
  "warnings": 0,
  "infos": 0,
  "diagnostics": [
    {
      "code": "AX051",
      "severity": "error",
      "message": "SQL injection: `Tainted<Str>` passed directly to SQL sink",
      "file": "app.ax",
      "line": 12,
      "col": 18,
      "start": 240,
      "end": 247,
      "hint": "Use parameterized `sql.bind(...)` or `sanitize_sql(...)`.",
      "fix": null
    }
  ]
}
```

When `"fix"` is non-null, it contains `{"start", "end", "replacement", "description"}` and can be applied directly via `$AXIOM fix <file> --write`.

---

## 5. Command Reference

| Command | Purpose |
| --- | --- |
| `axiom build <file.ax> [-o out] [--profile safe\|fast] [--backend native\|c] [--codeinfo path]` | Run 120 checks, emit standalone x86-64 ELF64 binary, and auto-generate `CODEINFO.md` |
| `axiom run <file.ax> [--profile safe\|fast] [--backend native\|c]` | Build, write `CODEINFO.md`, and execute standalone binary |
| `axiom test <file.ax> [--profile safe\|fast] [--backend native\|c]` | Compile and execute built-in `test "..."` blocks natively |
| `axiom doc <file.ax> [-o CODEINFO.md]` | Translate any `.ax` file (even unsafe/blocked ones) into plain-English `CODEINFO.md` |
| `axiom check <file.ax> [--json] [--strict] [--doc]` | Run all 120 static, security, effect, taint, and contract checks |
| `axiom fix <file.ax> [--write] [--json]` | Auto-apply safe machine-generated `FixEdit` patches |
| `axiom fmt <file.ax> [--write]` | Canonical 2-space deterministic formatter |
| `axiom checks [--json] [--category <cat>]` | List all 120 checks across all 12 categories |
| `axiom explain <AXxxx> [--json]` | Inspect rule metadata, description, and fix hint |
| `axiom ast <file.ax>` | Print parsed module summary |

---

## 6. Available Check Categories (`axiom checks --category <cat>`)

`syntax` (`AX001`–`AX010`) · `types` (`AX011`–`AX020`) · `memory` (`AX021`–`AX030`) · `numerics` (`AX031`–`AX040`) · `capabilities` (`AX041`–`AX050`) · `taint` (`AX051`–`AX060`) · `secrets` (`AX061`–`AX070`) · `effects` (`AX071`–`AX080`) · `contracts` (`AX081`–`AX090`) · `control-flow` (`AX091`–`AX100`) · `concurrency` (`AX101`–`AX110`) · `ai-ergonomics` (`AX111`–`AX120`)

---

## 7. Known v0.2.0 Backend Notes

- The default **native x86-64 ELF64** backend emits zero-dependency Linux x86-64 binaries supporting integers, booleans, strings, constants, structs/enum tags (match), functions/recursion, `if`/`else`, `while`, `for start..end`, `break`/`continue`, `arena { ... }`, `assert`, `pre`/`post` guards, overflow/div-zero traps, `print`, `str_len`, `escape_html`, `crypto.const_eq`, `clock_ns`, `cap_clock`, `abs`/`min`/`max`, and native `test` blocks.
- Use `--backend c` when compiling programs that need floating-point (`f64`), fixed-array C lowering, or peak `-O3 -march=native -flto` optimization.
