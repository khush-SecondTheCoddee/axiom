.intel_syntax noprefix

.section .rodata

.global CHECKS_COUNT
CHECKS_COUNT:
    .quad 120

.global CHECK_STRIDE
CHECK_STRIDE:
    .quad 56

# Each entry: id(8), category(8), severity(8), title(8), desc(8), fix_hint(8), auto_fix(8)
.macro CHK num, id, cat, sev, title, desc, fix, af
.section .rodata
_cid_\num:   .asciz "\id"
_ccat_\num:  .asciz "\cat"
_csev_\num:  .asciz "\sev"
_ctit_\num:  .asciz "\title"
_cdsc_\num:  .asciz "\desc"
_cfix_\num:  .asciz "\fix"
.section .data.rel.ro
    .quad _cid_\num, _ccat_\num, _csev_\num, _ctit_\num, _cdsc_\num, _cfix_\num, \af
.endm

.section .data.rel.ro
.align 8
.global CHECKS_TABLE
CHECKS_TABLE:

# 1. Syntax, Grammar & Canonical Form (AX001-AX010)
CHK 1,   "AX001", "syntax", "warning", "Trailing whitespace", "Line contains trailing spaces or tabs.", "Remove trailing whitespace.", 1
CHK 2,   "AX002", "syntax", "warning", "Tab indentation", "Tab character used instead of 2-space indentation.", "Replace tab with two spaces.", 1
CHK 3,   "AX003", "syntax", "warning", "Line too long", "Line exceeds 100-character AI context limit.", "Wrap line cleanly.", 0
CHK 4,   "AX004", "syntax", "warning", "Ambiguous operator precedence", "Mixed bitwise/comparison operators without parens.", "Add explicit parentheses.", 0
CHK 5,   "AX005", "syntax", "warning", "Empty block body", "Control-flow block has no statements.", "Add logic or remove empty block.", 0
CHK 6,   "AX006", "syntax", "error",   "Redundant or bad semicolon", "Double semicolon ;; detected.", "Remove extra semicolon.", 1
CHK 7,   "AX007", "syntax", "warning", "Non-canonical casing", "Identifier violates snake_case/PascalCase/SCREAMING_SNAKE.", "Rename identifier canonically.", 0
CHK 8,   "AX008", "syntax", "warning", "Confusing identifier", "Non-ASCII char or ambiguous single-letter identifier.", "Use clear ASCII names.", 0
CHK 9,   "AX009", "syntax", "info",    "Redundant parentheses", "Unnecessary parentheses around return value.", "Remove outer parentheses.", 1
CHK 10,  "AX010", "syntax", "warning", "Excessive nesting depth", "Control-flow nesting exceeds depth 5.", "Flatten with early returns.", 0

# 2. Type Safety & Null Elimination (AX011-AX020)
CHK 11,  "AX011", "types", "error", "Undefined identifier", "Referenced variable is not declared.", "Declare variable before use.", 0
CHK 12,  "AX012", "types", "error", "Undefined function", "Called function does not exist.", "Define or import function.", 0
CHK 13,  "AX013", "types", "error", "Type mismatch", "Value type mismatches declared binding type.", "Match expected type.", 0
CHK 14,  "AX014", "types", "error", "Call signature mismatch", "Wrong argument count or type.", "Fix call arguments.", 0
CHK 15,  "AX015", "types", "error", "Return type mismatch", "Returned value mismatches declared return type.", "Return expected type.", 0
CHK 16,  "AX016", "types", "error", "Implicit numeric coercion", "Implicit float/int conversion forbidden.", "Use explicit cast<T>(x).", 0
CHK 17,  "AX017", "types", "error", "Non-boolean condition", "Condition in if/while must be bool.", "Use explicit boolean predicate.", 0
CHK 18,  "AX018", "types", "error", "Forbidden null literal", "null, nil, and undefined are forbidden.", "Use Option<T> (Some/None).", 0
CHK 19,  "AX019", "types", "error", "Unchecked unwrap", "Calling .unwrap() can panic at runtime.", "Use match or ? propagation.", 0
CHK 20,  "AX020", "types", "error", "Invalid binary operands", "Incompatible operand types in binary op.", "Align operand types.", 0

# 3. Memory Safety, Ownership & Lifetimes (AX021-AX030)
CHK 21,  "AX021", "memory", "error", "Use after move", "Owned value read after being moved.", "Borrow with ref instead.", 0
CHK 22,  "AX022", "memory", "error", "Double move", "Owned value moved more than once.", "Pass by ref or clone.", 0
CHK 23,  "AX023", "memory", "error", "Write to immutable binding", "Binding declared without mut was reassigned.", "Declare with let mut.", 1
CHK 24,  "AX024", "memory", "error", "Borrow conflict", "Mutable borrow overlaps immutable borrow.", "Separate borrow lifetimes.", 0
CHK 25,  "AX025", "memory", "error", "Multiple mutable borrows", "Two exclusive mutable borrows active.", "Keep single mutref at a time.", 0
CHK 26,  "AX026", "memory", "error", "Dangling local reference", "Returning ref to local stack variable.", "Return owned value instead.", 0
CHK 27,  "AX027", "memory", "error", "Unjustified unsafe block", "unsafe block lacks #[audit_unsafe].", "Use safe code or audit tag.", 0
CHK 28,  "AX028", "memory", "error", "Arena escape", "Arena-allocated value escapes arena scope.", "Copy/own value outside arena.", 0
CHK 29,  "AX029", "memory", "error", "Aliased mutable arguments", "Same binding passed mutref twice.", "Pass distinct bindings.", 0
CHK 30,  "AX030", "memory", "error", "Uninitialized variable", "Variable declared without initializer.", "Initialize before reading.", 0

# 4. Bounds, Arithmetic & Numeric Safety (AX031-AX040)
CHK 31,  "AX031", "numerics", "error",   "Division or modulo by zero", "Literal division or modulo by 0.", "Guard divisor != 0.", 0
CHK 32,  "AX032", "numerics", "error",   "Constant integer overflow", "Literal math overflows 64-bit signed int.", "Use smaller operands.", 0
CHK 33,  "AX033", "numerics", "error",   "Invalid bit shift", "Shift count negative or >= 64.", "Keep shift within 0..64.", 0
CHK 34,  "AX034", "numerics", "error",   "Array index out of bounds", "Static array index negative or >= len.", "Keep index in bounds.", 0
CHK 35,  "AX035", "numerics", "warning", "Signed to unsigned cast", "Casting signed int to unsigned may wrap.", "Check value >= 0 first.", 0
CHK 36,  "AX036", "numerics", "error",   "Floating-point equality", "Direct == or != on float literals/vars.", "Use approx_eq(a, b, eps).", 0
CHK 37,  "AX037", "numerics", "info",    "Integer division truncation", "Integer division truncates remainder.", "Cast to f64 if fractional.", 0
CHK 38,  "AX038", "numerics", "warning", "Unchecked float division", "Float division lacks finite guard.", "Check is_finite and != 0.0.", 0
CHK 39,  "AX039", "numerics", "error",   "Negative allocation size", "Allocation capacity is negative.", "Use non-negative size.", 0
CHK 40,  "AX040", "numerics", "warning", "Bitwise op on signed int", "Bitwise ops on signed ints risk sign bugs.", "Use unsigned u8-u64.", 0

# 5. Capability-Based Security & Sandboxing (AX041-AX050)
CHK 41,  "AX041", "capabilities", "error",   "Missing FsRead capability", "fs.read/open called without cap FsRead.", "Add cap FsRead param.", 0
CHK 42,  "AX042", "capabilities", "error",   "Missing FsWrite capability", "fs.write/delete called without cap FsWrite.", "Add cap FsWrite param.", 0
CHK 43,  "AX043", "capabilities", "error",   "Missing Net capability", "Network call without cap Net.", "Add cap Net param.", 0
CHK 44,  "AX044", "capabilities", "error",   "Missing Proc capability", "Process exec without cap Proc.", "Add cap Proc param.", 0
CHK 45,  "AX045", "capabilities", "error",   "Missing Env capability", "env.get called without cap Env.", "Add cap Env param.", 0
CHK 46,  "AX046", "capabilities", "error",   "Missing Clock capability", "clock read without cap Clock.", "Add cap Clock param.", 0
CHK 47,  "AX047", "capabilities", "error",   "Missing Rand capability", "rand call without cap Rand.", "Add cap Rand param.", 0
CHK 48,  "AX048", "capabilities", "error",   "Overly broad capability", "cap All / cap Root violates least privilege.", "Request narrow caps.", 0
CHK 49,  "AX049", "capabilities", "warning", "Unused capability token", "Declared cap parameter is unused.", "Remove unused cap.", 0
CHK 50,  "AX050", "capabilities", "error",   "Global mutable state", "static mut breaks sandboxing.", "Pass state explicitly.", 0

# 6. Taint Tracking & Injection Defense (AX051-AX060)
CHK 51,  "AX051", "taint", "error",   "SQL injection risk", "Untrusted input flows into sql.query/exec.", "Use sanitize_sql or bind.", 0
CHK 52,  "AX052", "taint", "error",   "Command injection risk", "Untrusted input flows into proc.exec/shell.", "Use sanitize_cmd or argv.", 0
CHK 53,  "AX053", "taint", "error",   "Path traversal risk", "Untrusted input flows into fs.read/write.", "Use sanitize_path.", 0
CHK 54,  "AX054", "taint", "error",   "XSS / HTML injection risk", "Untrusted input flows into http.html/raw.", "Use escape_html.", 0
CHK 55,  "AX055", "taint", "error",   "SSRF risk", "Untrusted URL flows into net.get/fetch.", "Use sanitize_url allowlist.", 0
CHK 56,  "AX056", "taint", "warning", "Log injection risk", "Untrusted input flows into log sink.", "Use sanitize_log.", 0
CHK 57,  "AX057", "taint", "error",   "Dynamic eval forbidden", "eval/exec_code enables arbitrary code exec.", "Use structured dispatch.", 0
CHK 58,  "AX058", "taint", "error",   "SQL string concatenation", "SQL query built via string + concat.", "Use parameterized queries.", 0
CHK 59,  "AX059", "taint", "error",   "Shell string concatenation", "Shell cmd built via string + concat.", "Pass argv array.", 0
CHK 60,  "AX060", "taint", "error",   "ReDoS regex pattern", "Nested quantifier regex risks catastrophic backtrack.", "Simplify regex pattern.", 0

# 7. Secrets, Cryptography & Auth Security (AX061-AX070)
CHK 61,  "AX061", "secrets", "error",   "Hardcoded secret literal", "API key, token, or password hardcoded.", "Load via cap Env.", 0
CHK 62,  "AX062", "secrets", "error",   "Secret leakage", "Secret<T> passed to print or log sink.", "Redact before output.", 0
CHK 63,  "AX063", "secrets", "error",   "Non-constant-time compare", "Secret compared with == / != timing leak.", "Use crypto.const_eq.", 0
CHK 64,  "AX064", "secrets", "error",   "Weak hash algorithm", "md5/sha1/crc32 are cryptographically broken.", "Use sha256 or argon2id.", 0
CHK 65,  "AX065", "secrets", "error",   "Weak cipher or mode", "des/rc4/aes_ecb are insecure.", "Use aes_gcm or chacha20.", 0
CHK 66,  "AX066", "secrets", "error",   "Insecure RNG in crypto", "rand.fast used in token/key context.", "Use crypto.rand_bytes.", 0
CHK 67,  "AX067", "secrets", "error",   "Disabled TLS verification", "tls_verify: false disables cert checks.", "Enable TLS verification.", 0
CHK 68,  "AX068", "secrets", "warning", "Overly permissive CORS", "Wildcard * origin configured.", "Use explicit allowlist.", 0
CHK 69,  "AX069", "secrets", "error",   "Weak signing key", "Hardcoded JWT/HMAC key too short.", "Use 32+ byte secret.", 0
CHK 70,  "AX070", "secrets", "error",   "World-writable permission", "Mode 0o777/0o666 exposes file.", "Use 0o600 or 0o644.", 0

# 8. Effect System & Purity (AX071-AX080)
CHK 71,  "AX071", "effects", "warning", "Missing effect annotation", "Function lacks explicit eff [...].", "Add eff [pure] or effects.", 1
CHK 72,  "AX072", "effects", "error",   "Pure calls impure", "eff [pure] function performs side effect.", "Remove effect or update eff.", 0
CHK 73,  "AX073", "effects", "error",   "Undeclared effect", "Body uses effect omitted from eff [...].", "Declare used effect.", 0
CHK 74,  "AX074", "effects", "warning", "Unused declared effect", "Effect in eff [...] never exercised.", "Remove unused effect.", 0
CHK 75,  "AX075", "effects", "error",   "Conflicting effects", "pure combined with IO/net/proc/clock.", "Remove pure or side effects.", 0
CHK 76,  "AX076", "effects", "error",   "Impure contract expr", "Side effect inside pre/post/inv.", "Keep contracts pure.", 0
CHK 77,  "AX077", "effects", "error",   "Impure match guard", "Side effect inside match guard.", "Keep guards pure.", 0
CHK 78,  "AX078", "effects", "error",   "Impure loop condition", "Side effect inside while condition.", "Move call out of cond.", 0
CHK 79,  "AX079", "effects", "error",   "Unknown effect name", "Unrecognized name in eff [...].", "Use canonical effect names.", 0
CHK 80,  "AX080", "effects", "warning", "IO pub fn lacks Result", "Public IO fn should return Result<T, E>.", "Wrap return in Result.", 0

# 9. Contracts, Invariants & Formal Guarantees (AX081-AX090)
CHK 81,  "AX081", "contracts", "error",   "Constant-false precondition", "pre false makes fn uncallable.", "Fix precondition.", 0
CHK 82,  "AX082", "contracts", "error",   "Constant-false postcondition", "post false always fails.", "Fix postcondition.", 0
CHK 83,  "AX083", "contracts", "info",    "Tautological contract", "pre true / assert true proves nothing.", "Write meaningful predicate.", 0
CHK 84,  "AX084", "contracts", "error",   "Invalid contract binding", "ret referenced inside pre clause.", "Use ret only in post.", 0
CHK 85,  "AX085", "contracts", "warning", "Unguarded division param", "Division without pre d != 0 guard.", "Add pre d != 0.", 0
CHK 86,  "AX086", "contracts", "info",    "Pub fn missing contract", "Public fn lacks pre/post annotations.", "Add pre or post clause.", 0
CHK 87,  "AX087", "contracts", "error",   "Budget step limit exceeded", "Loop bound exceeds budget steps.", "Increase budget or tighten loop.", 0
CHK 88,  "AX088", "contracts", "warning", "Unbounded recursion", "Recursion lacks budget or base guard.", "Add base case or budget.", 0
CHK 89,  "AX089", "contracts", "error",   "Constant-false assert", "assert false always fails at runtime.", "Return Err instead.", 0
CHK 90,  "AX090", "contracts", "info",    "Postcondition omits ret", "post clause never constrains ret.", "Reference ret in post.", 0

# 10. Control Flow, Errors & Reliability (AX091-AX100)
CHK 91,  "AX091", "control-flow", "error",   "Ignored Result value", "Result return discarded unhandled.", "Match or propagate with ?.", 0
CHK 92,  "AX092", "control-flow", "warning", "Unreachable code", "Statement after return/break/continue.", "Remove dead statement.", 0
CHK 93,  "AX093", "control-flow", "error",   "Non-exhaustive match", "match omits variants or wildcard.", "Cover all cases.", 0
CHK 94,  "AX094", "control-flow", "error",   "Duplicate match arm", "Duplicate pattern in match.", "Remove duplicate arm.", 0
CHK 95,  "AX095", "control-flow", "warning", "Potential infinite loop", "while true lacks break or return.", "Add exit condition.", 0
CHK 96,  "AX096", "control-flow", "error",   "Mutated for-loop var", "Loop counter mutated inside body.", "Remove counter write.", 0
CHK 97,  "AX097", "control-flow", "error",   "Jump outside loop", "break/continue outside loop.", "Move inside loop.", 0
CHK 98,  "AX098", "control-flow", "warning", "Trivial match expr", "Empty or wildcard-only match.", "Simplify expression.", 0
CHK 99,  "AX099", "control-flow", "warning", "High cyclomatic complexity", "Complexity exceeds 12 branches.", "Split function.", 0
CHK 100, "AX100", "control-flow", "error",   "Swallowed error", "Empty Err(_) => {} discards error.", "Handle or propagate Err.", 0

# 11. Concurrency, Determinism & Resource Bounds (AX101-AX110)
CHK 101, "AX101", "concurrency", "error",   "Mutable capture in spawn", "Data race risk in spawn task.", "Pass immutable copy.", 0
CHK 102, "AX102", "concurrency", "error",   "Blocking IO in async/pure", "Blocking call inside async or pure.", "Use non-blocking IO.", 0
CHK 103, "AX103", "concurrency", "warning", "Nondeterministic map iter", "HashMap iteration order unstable.", "Use OrderedMap.", 0
CHK 104, "AX104", "concurrency", "error",   "Alloc in zero-alloc fn", "Heap alloc inside budget alloc 0.", "Use stack or arena.", 0
CHK 105, "AX105", "concurrency", "warning", "Unclosed resource", "open() without matching close().", "Close handle explicitly.", 0
CHK 106, "AX106", "concurrency", "error",   "Deadlock lock order", "Locks acquired out of canonical order.", "Acquire alphabetically.", 0
CHK 107, "AX107", "concurrency", "warning", "Unbounded loop growth", "vec.push in loop without budget.", "Add budget alloc.", 0
CHK 108, "AX108", "concurrency", "warning", "Busy-wait spin loop", "Empty while body spins CPU.", "Wait on channel/event.", 0
CHK 109, "AX109", "concurrency", "warning", "Magic sleep timeout", "Hardcoded numeric sleep literal.", "Name a const timeout.", 0
CHK 110, "AX110", "concurrency", "warning", "Net call missing timeout", "Outbound HTTP/net lacks timeout.", "Pass explicit timeout.", 0

# 12. AI-Ergonomics & Hallucination Guards (AX111-AX120)
CHK 111, "AX111", "ai-ergonomics", "error",   "Duplicate declaration", "Same fn/type declared twice.", "Rename or merge.", 0
CHK 112, "AX112", "ai-ergonomics", "error",   "Wildcard import forbidden", "use mod.*; induces hallucinations.", "Import explicit symbols.", 0
CHK 113, "AX113", "ai-ergonomics", "warning", "Unused import", "Imported module never referenced.", "Remove unused use.", 1
CHK 114, "AX114", "ai-ergonomics", "warning", "Unused local variable", "Local binding never read.", "Remove or prefix with _.", 0
CHK 115, "AX115", "ai-ergonomics", "info",    "Unused private function", "Private fn never called.", "Remove or call in test.", 0
CHK 116, "AX116", "ai-ergonomics", "warning", "Variable shadowing", "Inner let shadows outer binding.", "Use distinct name.", 0
CHK 117, "AX117", "ai-ergonomics", "info",    "Magic numeric literal", "Non-trivial literal outside const.", "Promote to named const.", 0
CHK 118, "AX118", "ai-ergonomics", "warning", "Function too long", "Function exceeds 60 lines.", "Extract helper fn.", 0
CHK 119, "AX119", "ai-ergonomics", "info",    "Missing doc comment", "pub fn lacks /// comment.", "Add /// doc comment.", 0
CHK 120, "AX120", "ai-ergonomics", "warning", "Duplicate branch body", "Identical if/else branches.", "Fix copy-paste bug.", 0
