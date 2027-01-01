use crate::json::json_str;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Severity {
    Error,
    Warning,
    Info,
}

impl Severity {
    pub fn as_str(self) -> &'static str {
        match self {
            Severity::Error => "error",
            Severity::Warning => "warning",
            Severity::Info => "info",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CheckCategory {
    Syntax,
    Types,
    Memory,
    Numerics,
    Capabilities,
    Taint,
    Secrets,
    Effects,
    Contracts,
    ControlFlow,
    Concurrency,
    AiErgonomics,
}

impl CheckCategory {
    pub fn as_str(self) -> &'static str {
        match self {
            CheckCategory::Syntax => "syntax",
            CheckCategory::Types => "types",
            CheckCategory::Memory => "memory",
            CheckCategory::Numerics => "numerics",
            CheckCategory::Capabilities => "capabilities",
            CheckCategory::Taint => "taint",
            CheckCategory::Secrets => "secrets",
            CheckCategory::Effects => "effects",
            CheckCategory::Contracts => "contracts",
            CheckCategory::ControlFlow => "control-flow",
            CheckCategory::Concurrency => "concurrency",
            CheckCategory::AiErgonomics => "ai-ergonomics",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            CheckCategory::Syntax => "Syntax, Grammar & Canonical Form",
            CheckCategory::Types => "Type Safety & Null Elimination",
            CheckCategory::Memory => "Memory Safety, Ownership & Lifetimes",
            CheckCategory::Numerics => "Bounds, Arithmetic & Numeric Safety",
            CheckCategory::Capabilities => "Capability-Based Security & Sandboxing",
            CheckCategory::Taint => "Taint Tracking & Injection Defense",
            CheckCategory::Secrets => "Secrets, Cryptography & Auth Security",
            CheckCategory::Effects => "Effect System & Purity",
            CheckCategory::Contracts => "Contracts, Invariants & Formal Guarantees",
            CheckCategory::ControlFlow => "Control Flow, Errors & Reliability",
            CheckCategory::Concurrency => "Concurrency, Determinism & Resource Bounds",
            CheckCategory::AiErgonomics => "AI-Ergonomics & Hallucination Guards",
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct CheckDef {
    pub id: &'static str,
    pub category: CheckCategory,
    pub severity: Severity,
    pub title: &'static str,
    pub description: &'static str,
    pub fix_hint: &'static str,
    pub auto_fixable: bool,
}

impl CheckDef {
    pub fn to_json(self) -> String {
        format!(
            "{{\"id\":{},\"category\":{},\"severity\":{},\"title\":{},\"description\":{},\"fix_hint\":{},\"auto_fixable\":{}}}",
            json_str(self.id),
            json_str(self.category.as_str()),
            json_str(self.severity.as_str()),
            json_str(self.title),
            json_str(self.description),
            json_str(self.fix_hint),
            self.auto_fixable
        )
    }
}

macro_rules! check {
    ($id:expr, $cat:ident, $sev:ident, $title:expr, $desc:expr, $fix:expr, $auto:expr) => {
        CheckDef {
            id: $id,
            category: CheckCategory::$cat,
            severity: Severity::$sev,
            title: $title,
            description: $desc,
            fix_hint: $fix,
            auto_fixable: $auto,
        }
    };
}

/// Complete registry of all 120 enforced Axiom static, security, and AI-ergonomic checks.
pub static CHECKS: &[CheckDef] = &[
    // 1. Syntax, Grammar & Canonical Form (AX001-AX010)
    check!("AX001", Syntax, Warning, "Trailing whitespace", "Line contains trailing spaces or tabs.", "Remove trailing whitespace.", true),
    check!("AX002", Syntax, Warning, "Tab indentation", "Tab character used instead of canonical 2-space indentation.", "Replace tab with two spaces.", true),
    check!("AX003", Syntax, Warning, "Line too long", "Line exceeds the canonical 100-character limit for AI context hygiene.", "Wrap expression across multiple lines.", false),
    check!("AX004", Syntax, Warning, "Ambiguous operator precedence", "Mixed bitwise/shift/comparison/logical operators without explicit parentheses.", "Add explicit parentheses to make precedence unambiguous.", false),
    check!("AX005", Syntax, Warning, "Empty block body", "Control-flow block has no statements.", "Add logic or an explicit comment explaining the intentional no-op.", false),
    check!("AX006", Syntax, Error, "Redundant or missing semicolon", "Double semicolon `;;` or malformed statement terminator.", "Remove the redundant semicolon or add the missing `;`.", true),
    check!("AX007", Syntax, Warning, "Non-canonical casing", "Identifier violates snake_case (fn/var), PascalCase (type), or SCREAMING_SNAKE (const).", "Rename identifier to follow Axiom canonical casing.", false),
    check!("AX008", Syntax, Warning, "Confusing identifier", "Identifier uses non-ASCII/homoglyph chars or ambiguous single letter (`l`, `I`, `O`).", "Use clear ASCII descriptive identifier names.", false),
    check!("AX009", Syntax, Info, "Redundant parentheses", "Unnecessary parentheses wrap a return value or single literal/identifier.", "Remove the redundant outer parentheses.", true),
    check!("AX010", Syntax, Warning, "Excessive nesting depth", "Control-flow nesting exceeds depth 5.", "Extract helper functions or use early returns.", false),

    // 2. Type Safety & Null Elimination (AX011-AX020)
    check!("AX011", Types, Error, "Undefined identifier", "Referenced variable, constant, or binding is not in scope.", "Declare the binding or fix the typo.", false),
    check!("AX012", Types, Error, "Undefined function", "Called function or method does not exist in scope.", "Import the module, define the function, or fix the name.", false),
    check!("AX013", Types, Error, "Type mismatch", "Assigned or initialized value does not match declared binding type.", "Match the expected type or convert explicitly with `cast<T>(...)`.", false),
    check!("AX014", Types, Error, "Call signature mismatch", "Wrong argument count or argument type in function call.", "Adjust arguments to match the declared function signature.", false),
    check!("AX015", Types, Error, "Return type mismatch", "Returned value type mismatches function return type or non-Unit path lacks return.", "Return a value matching the declared return type on every path.", false),
    check!("AX016", Types, Error, "Implicit numeric coercion", "Implicit conversion between distinct numeric types or widths is forbidden.", "Use explicit `cast<T>(value)` for numeric conversion.", false),
    check!("AX017", Types, Error, "Non-boolean condition", "Condition in `if`, `while`, or logical expression is not of type `bool`.", "Use an explicit boolean expression (e.g., `x != 0`).", false),
    check!("AX018", Types, Error, "Forbidden null literal", "Axiom eliminates null; `null`, `nil`, and `undefined` are disallowed.", "Use `Option<T>` (`Some(value)` / `None`).", false),
    check!("AX019", Types, Error, "Unchecked unwrap", "Calling `.unwrap()` can panic at runtime and is forbidden.", "Use exhaustive `match` or `?` error propagation.", false),
    check!("AX020", Types, Error, "Invalid binary operand types", "Binary operator applied to incompatible operand types.", "Ensure both operands share a compatible type.", false),

    // 3. Memory Safety, Ownership & Lifetimes (AX021-AX030)
    check!("AX021", Memory, Error, "Use after move", "Owned value was already moved and cannot be read again.", "Borrow with `ref` or clone explicitly before moving.", false),
    check!("AX022", Memory, Error, "Double move", "Owned value moved more than once.", "Pass by `ref` or produce a new value.", false),
    check!("AX023", Memory, Error, "Write to immutable binding", "Assignment mutates a binding declared without `mut`.", "Declare with `let mut` if mutation is intended.", true),
    check!("AX024", Memory, Error, "Borrow conflict", "Mutable borrow overlaps an active immutable borrow.", "End the immutable borrow before taking a mutable borrow.", false),
    check!("AX025", Memory, Error, "Multiple mutable borrows", "Two active exclusive mutable borrows refer to the same binding.", "Ensure only one `mutref` exists at a time.", false),
    check!("AX026", Memory, Error, "Dangling local reference", "Function returns a reference to a local stack variable.", "Return an owned value or allocate in caller-provided arena.", false),
    check!("AX027", Memory, Error, "Unjustified unsafe block", "Raw pointer or `unsafe` block used without `#[audit_unsafe]` annotation.", "Replace with safe Axiom abstractions or add `#[audit_unsafe]`.", false),
    check!("AX028", Memory, Error, "Arena escape", "Value allocated inside an `arena` block escapes its lifetime.", "Return a copied/owned value or widen the arena scope.", false),
    check!("AX029", Memory, Error, "Aliased mutable arguments", "Same binding passed multiple times mutably in one call.", "Pass distinct bindings to prevent mutable aliasing.", false),
    check!("AX030", Memory, Error, "Uninitialized variable read", "Variable declared without an initializer is read before assignment.", "Initialize the variable before reading it.", false),

    // 4. Bounds, Arithmetic & Numeric Safety (AX031-AX040)
    check!("AX031", Numerics, Error, "Division or modulo by zero", "Divisor is literal zero or provably zero.", "Guard divisor with `if d != 0` or a `pre d != 0` contract.", false),
    check!("AX032", Numerics, Error, "Constant integer overflow", "Constant arithmetic expression overflows 64-bit signed integer range.", "Use smaller operands, checked math, or wider representation.", false),
    check!("AX033", Numerics, Error, "Invalid bit shift", "Shift count is negative or >= target integer bit width (64).", "Ensure shift amount is in `0..64`.", false),
    check!("AX034", Numerics, Error, "Array index out of bounds", "Constant array index is negative or >= known array length.", "Keep index within `0..len`.", false),
    check!("AX035", Numerics, Warning, "Signed to unsigned cast", "Casting signed integer to unsigned may wrap negative values.", "Check `x >= 0` before casting to unsigned.", false),
    check!("AX036", Numerics, Error, "Floating-point equality", "Direct `==` or `!=` comparison on floating-point values.", "Use `approx_eq(a, b, eps)` for float comparisons.", false),
    check!("AX037", Numerics, Info, "Integer division truncation", "Integer division may silently discard fractional remainder.", "Confirm integer truncation is intended or cast operands to `f64`.", false),
    check!("AX038", Numerics, Warning, "Unchecked float division", "Floating-point division lacks finite/non-zero guard.", "Guard denominator against `0.0` and check `is_finite`.", false),
    check!("AX039", Numerics, Error, "Negative allocation size", "Array size or capacity literal is negative.", "Use a non-negative size.", false),
    check!("AX040", Numerics, Warning, "Bitwise op on signed int", "Bitwise operations on signed integers risk sign-extension bugs.", "Use unsigned integer types (`u8`–`u64`) for bit manipulation.", false),

    // 5. Capability-Based Security & Sandboxing (AX041-AX050)
    check!("AX041", Capabilities, Error, "Missing FsRead capability", "Filesystem read called without `cap FsRead` parameter.", "Add `fs: cap FsRead` to function signature.", false),
    check!("AX042", Capabilities, Error, "Missing FsWrite capability", "Filesystem write/delete called without `cap FsWrite` parameter.", "Add `fs: cap FsWrite` to function signature.", false),
    check!("AX043", Capabilities, Error, "Missing Net capability", "Network operation called without `cap Net` parameter.", "Add `net: cap Net` to function signature.", false),
    check!("AX044", Capabilities, Error, "Missing Proc capability", "Process spawn/exec called without `cap Proc` parameter.", "Add `proc_cap: cap Proc` to function signature.", false),
    check!("AX045", Capabilities, Error, "Missing Env capability", "Environment variable read called without `cap Env` parameter.", "Add `env: cap Env` to function signature.", false),
    check!("AX046", Capabilities, Error, "Missing Clock capability", "Wall-clock read introduces nondeterminism without `cap Clock`.", "Add `clk: cap Clock` to function signature.", false),
    check!("AX047", Capabilities, Error, "Missing Rand capability", "Random generator called without `cap Rand` parameter.", "Add `rng: cap Rand` to function signature.", false),
    check!("AX048", Capabilities, Error, "Overly broad capability", "`cap All` or `cap Root` violates principle of least privilege.", "Request only narrow capabilities (`FsRead`, `Net`, etc.).", false),
    check!("AX049", Capabilities, Warning, "Unused capability token", "Declared capability parameter is never exercised in function body.", "Remove unused capability to preserve least privilege.", false),
    check!("AX050", Capabilities, Error, "Global mutable state", "Top-level mutable state breaks sandboxing and determinism.", "Replace with explicit parameter passing or immutable `const`.", false),

    // 6. Taint Tracking & Injection Defense (AX051-AX060)
    check!("AX051", Taint, Error, "SQL injection risk", "`Tainted<Str>` flows directly into SQL execution sink.", "Use parameterized `sql.bind(...)` or `sanitize_sql(...)`.", false),
    check!("AX052", Taint, Error, "Command injection risk", "`Tainted<Str>` flows directly into process/shell execution sink.", "Pass argv array or validate via `sanitize_cmd(...)`.", false),
    check!("AX053", Taint, Error, "Path traversal risk", "`Tainted<Str>` flows directly into filesystem path sink.", "Validate and normalize via `sanitize_path(...)`.", false),
    check!("AX054", Taint, Error, "XSS / HTML injection risk", "`Tainted<Str>` flows directly into raw HTML output sink.", "Escape untrusted text via `escape_html(...)`.", false),
    check!("AX055", Taint, Error, "SSRF risk", "`Tainted<Str>` flows directly into outbound HTTP/network URL sink.", "Validate URL against an allowlist via `sanitize_url(...)`.", false),
    check!("AX056", Taint, Warning, "Log injection risk", "`Tainted<Str>` passed directly to logging sink without sanitization.", "Strip newlines/control chars via `sanitize_log(...)`.", false),
    check!("AX057", Taint, Error, "Dynamic eval forbidden", "`eval`/`exec_code`/`compile_str` enables arbitrary code execution.", "Replace dynamic evaluation with structured dispatch.", false),
    check!("AX058", Taint, Error, "SQL string concatenation", "SQL query built via string concatenation risks injection.", "Use parameterized queries instead of concatenating SQL.", false),
    check!("AX059", Taint, Error, "Shell string concatenation", "Shell command built via string concatenation risks injection.", "Pass structured argument arrays without a shell.", false),
    check!("AX060", Taint, Error, "ReDoS regex pattern", "Regex literal contains nested quantifiers susceptible to catastrophic backtracking.", "Rewrite regex without nested quantifiers (e.g., remove `(a+)+`).", false),

    // 7. Secrets, Cryptography & Auth Security (AX061-AX070)
    check!("AX061", Secrets, Error, "Hardcoded secret literal", "Literal resembles an API key, password, token, or private key.", "Load secrets at runtime via `env.get` with `cap Env`.", false),
    check!("AX062", Secrets, Error, "Secret leakage", "`Secret<T>` passed to print, log, or formatting sink.", "Never print or log secrets; redact before output.", false),
    check!("AX063", Secrets, Error, "Non-constant-time secret compare", "Comparing `Secret<T>` with `==`/`!=` exposes timing side channels.", "Use `crypto.const_eq(a, b)` for secret comparison.", false),
    check!("AX064", Secrets, Error, "Weak hash algorithm", "Deprecated hash (`md5`, `sha1`, `crc32`) used in security context.", "Use `sha256`, `sha512`, or `argon2id`.", false),
    check!("AX065", Secrets, Error, "Weak cipher or mode", "Insecure cipher (`des`, `rc4`, `aes_ecb`) detected.", "Use authenticated encryption (`aes_gcm` or `chacha20_poly1305`).", false),
    check!("AX066", Secrets, Error, "Insecure RNG in crypto", "Fast non-crypto PRNG used in token/key/nonce context.", "Use `crypto.rand_bytes(...)` with `cap Rand`.", false),
    check!("AX067", Secrets, Error, "Disabled TLS verification", "TLS certificate validation disabled (`tls_verify: false`).", "Keep TLS verification enabled in production.", false),
    check!("AX068", Secrets, Warning, "Overly permissive CORS/auth", "Wildcard `\"*\"` origin or open auth configuration detected.", "Restrict allowed origins to an explicit allowlist.", false),
    check!("AX069", Secrets, Error, "Weak signing key", "Hardcoded JWT/HMAC key literal shorter than 32 characters.", "Provide a 256-bit+ key via secret manager / `cap Env`.", false),
    check!("AX070", Secrets, Error, "World-writable permission", "Overly permissive file mode literal (`777`/`666`/`0o777`/`0o666`).", "Use least-privilege permissions (e.g., `0o600` or `0o644`).", false),

    // 8. Effect System & Purity (AX071-AX080)
    check!("AX071", Effects, Warning, "Missing effect annotation", "Function lacks explicit `eff [...]` declaration.", "Add `eff [pure]` or list required effects explicitly.", true),
    check!("AX072", Effects, Error, "Pure function calls impure", "Function declared `eff [pure]` invokes a side-effecting function.", "Remove side effect or update `eff [...]` declaration.", false),
    check!("AX073", Effects, Error, "Undeclared effect", "Function body performs an effect omitted from its `eff [...]` list.", "Add the missing effect to the function's `eff [...]` list.", false),
    check!("AX074", Effects, Warning, "Unused declared effect", "Declared effect in `eff [...]` is never used by function body.", "Remove unused effect from `eff [...]`.", false),
    check!("AX075", Effects, Error, "Conflicting effect declaration", "`pure` cannot be combined with IO, net, fs, proc, or clock effects.", "Keep either `[pure]` or only the concrete effects.", false),
    check!("AX076", Effects, Error, "Impure contract expression", "Contract (`pre`/`post`/`inv`) invokes a side-effecting function.", "Contracts must be strictly pure expressions.", false),
    check!("AX077", Effects, Error, "Impure match guard", "`match` guard expression invokes a side-effecting call.", "Keep match guards pure and deterministic.", false),
    check!("AX078", Effects, Error, "Impure loop condition", "Loop condition invokes an IO/network/clock/proc operation.", "Compute the condition outside or use a pure predicate.", false),
    check!("AX079", Effects, Error, "Unknown effect name", "Unrecognized effect name in `eff [...]`.", "Use canonical effects: `pure`, `io.read`, `io.write`, `net`, `proc`, `env`, `clock`, `rand`, `alloc`, `panic`.", false),
    check!("AX080", Effects, Warning, "IO public fn lacks Result", "Public function performs IO/net/proc without returning `Result<T, E>`.", "Return `Result<T, E>` so failures are handled explicitly.", false),

    // 9. Contracts, Invariants & Formal Guarantees (AX081-AX090)
    check!("AX081", Contracts, Error, "Constant-false precondition", "`pre false` makes function impossible to call safely.", "Fix the precondition predicate.", false),
    check!("AX082", Contracts, Error, "Constant-false postcondition", "`post false` guarantees contract violation on return.", "Fix the postcondition predicate.", false),
    check!("AX083", Contracts, Info, "Tautological contract", "`pre true`, `post true`, or `assert true` proves nothing.", "State a meaningful invariant or remove the trivial clause.", false),
    check!("AX084", Contracts, Error, "Invalid contract binding", "Contract references undefined variable or uses `ret` inside `pre`.", "Reference only parameters in `pre`; use `ret` only in `post`.", false),
    check!("AX085", Contracts, Warning, "Unguarded division parameter", "Function divides by a parameter without `pre p != 0` or zero check.", "Add `pre d != 0` or guard inside the function body.", false),
    check!("AX086", Contracts, Info, "Public fn missing contract", "Public function lacks both `pre` and `post` contract annotations.", "Document invariants with `pre`/`post` clauses.", false),
    check!("AX087", Contracts, Error, "Budget step limit exceeded", "Static loop bound exceeds declared `budget steps N`.", "Increase budget or tighten loop bounds.", false),
    check!("AX088", Contracts, Warning, "Unbounded recursion", "Direct recursion lacks a `budget` annotation or obvious base-case guard.", "Add `budget steps N` and an explicit base-case return.", false),
    check!("AX089", Contracts, Error, "Constant-false assert", "`assert false` always fails at runtime.", "Use explicit `return Err(...)` or document unreachable branch.", false),
    check!("AX090", Contracts, Info, "Postcondition omits `ret`", "Non-Unit function `post` clause never references `ret`.", "Constrain `ret` in `post` (e.g., `post ret >= 0`).", false),

    // 10. Control Flow, Errors & Reliability (AX091-AX100)
    check!("AX091", ControlFlow, Error, "Ignored Result value", "`Result<T, E>` call result is discarded without handling.", "Handle via `match`, `?`, or assign to a variable.", false),
    check!("AX092", ControlFlow, Warning, "Unreachable code", "Statement appears after `return`, `break`, or `continue`.", "Remove unreachable statement.", false),
    check!("AX093", ControlFlow, Error, "Non-exhaustive match", "`match` does not cover all variants of `bool`, `Option`, `Result`, or `enum`.", "Add missing match arms or an explicit fallback arm.", false),
    check!("AX094", ControlFlow, Error, "Duplicate match arm", "Same pattern appears more than once in a `match` expression.", "Remove or merge the duplicate arm.", false),
    check!("AX095", ControlFlow, Warning, "Potential infinite loop", "`while true` loop has no `break` or `return` statement.", "Add a termination condition or exit branch.", false),
    check!("AX096", ControlFlow, Error, "Mutated for-loop variable", "Loop index variable is manually assigned inside `for` body.", "Leave loop counter management to the `for` header.", false),
    check!("AX097", ControlFlow, Error, "Loop jump outside loop", "`break` or `continue` used outside any loop.", "Move inside a loop or replace with `return`.", false),
    check!("AX098", ControlFlow, Warning, "Trivial match expression", "`match` has zero arms or only a single wildcard `_` arm.", "Replace trivial match with direct expression or add arms.", false),
    check!("AX099", ControlFlow, Warning, "Excessive cyclomatic complexity", "Function cyclomatic complexity exceeds 12.", "Decompose function into smaller cohesive units.", false),
    check!("AX100", ControlFlow, Error, "Swallowed error", "`Err(...)` arm is empty and silently discards the error.", "Propagate, return, or handle the error explicitly.", false),

    // 11. Concurrency, Determinism & Resource Bounds (AX101-AX110)
    check!("AX101", Concurrency, Error, "Mutable capture in spawn", "Mutable binding captured inside `spawn` risks a data race.", "Pass owned immutable copy or message channel.", false),
    check!("AX102", Concurrency, Error, "Blocking IO in async/pure", "Blocking IO call invoked inside `async` or `pure` context.", "Use non-blocking async IO or move out of pure function.", false),
    check!("AX103", Concurrency, Warning, "Nondeterministic map iteration", "Iterating over unordered `HashMap` breaks determinism.", "Use `OrderedMap` or sort keys before iterating.", false),
    check!("AX104", Concurrency, Error, "Allocation in zero-alloc fn", "Heap/Vec allocation inside `budget alloc 0` function.", "Pre-allocate or use stack/caller arena storage.", false),
    check!("AX105", Concurrency, Warning, "Resource opened without close", "File/socket/lock handle opened without matching `close`.", "Close resource explicitly or scope it via `arena`/defer.", false),
    check!("AX106", Concurrency, Error, "Potential deadlock lock order", "Nested locks acquired in inconsistent order.", "Acquire locks in canonical alphabetical order.", false),
    check!("AX107", Concurrency, Warning, "Unbounded growth in loop", "`vec.push` inside a loop lacks a `budget` annotation.", "Add `budget alloc N` or pre-check capacity before pushing.", false),
    check!("AX108", Concurrency, Warning, "Busy-wait spin loop", "Empty `while` loop wastes CPU spinning on a condition.", "Use event/channel wait or yield with bounded backoff.", false),
    check!("AX109", Concurrency, Warning, "Magic sleep timeout", "Hardcoded numeric timeout passed to `sleep`.", "Extract timeout into a named `const` with units.", false),
    check!("AX110", Concurrency, Warning, "Network call missing timeout", "Outbound HTTP/network call omits explicit timeout argument.", "Pass a bounded timeout duration constant.", false),

    // 12. AI-Ergonomics & Hallucination Guards (AX111-AX120)
    check!("AX111", AiErgonomics, Error, "Duplicate declaration", "Two top-level items share the same name in this module.", "Rename or merge the duplicate declaration.", false),
    check!("AX112", AiErgonomics, Error, "Wildcard import forbidden", "`use mod.*;` hides symbols and induces AI hallucinations.", "Import only explicit symbols (`use mod.item;`).", false),
    check!("AX113", AiErgonomics, Warning, "Unused import", "Imported module or symbol is never referenced.", "Remove unused `use` statement.", true),
    check!("AX114", AiErgonomics, Warning, "Unused local variable", "Local binding is never read.", "Use the binding, remove it, or prefix name with `_`.", false),
    check!("AX115", AiErgonomics, Info, "Unused private function", "Private helper function is never called.", "Remove dead code or mark `pub` / call it from a test.", false),
    check!("AX116", AiErgonomics, Warning, "Variable shadowing", "Inner `let` shadows an existing binding in the same function.", "Use a distinct descriptive name to avoid confusion.", false),
    check!("AX117", AiErgonomics, Info, "Magic numeric literal", "Non-trivial numeric literal (> 10) appears outside `const` or `test`.", "Promote the value to a named `const`.", false),
    check!("AX118", AiErgonomics, Warning, "Function too long", "Function exceeds 60 lines (AI context budget).", "Split function into focused helper functions.", false),
    check!("AX119", AiErgonomics, Info, "Missing doc comment", "Public function lacks a `///` documentation comment.", "Add a concise `///` doc comment explaining purpose.", false),
    check!("AX120", AiErgonomics, Warning, "Duplicate branch body", "Identical bodies in `if`/`else` or `match` arms indicate likely bug.", "Differentiate branches or simplify the redundant condition.", false),
];

pub fn lookup_check(id: &str) -> Option<&'static CheckDef> {
    let needle = id.to_ascii_uppercase();
    CHECKS.iter().find(|c| c.id == needle)
}
