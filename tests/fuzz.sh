#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d /tmp/axiom_fuzz.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== Axiom v5.0.0 Fuzzer (1,000+ randomized/corrupted inputs incl. struct/enum/match/generics/imports) ==="

python3 - "$TMP" << 'PY'
import os, random, subprocess, sys

tmp = sys.argv[1]
rng = random.Random(20270500)
axiom = os.path.abspath("./axiom")

# Create a small importable target for multi-file fuzzing
with open(os.path.join(tmp, "fuzz_helper.ax"), "w") as f:
    f.write("mod fuzz_helper;\npub fn noop() -> i64 eff [pure] { return 0; }\n")

seeds = [
    b"",
    b"\x00" * 64,
    b"(" * 4000,
    b"{" * 2000 + b"}" * 2000,
    b"/*" * 500,
    b"// " + b"A" * 5000,
    b'let x = "' + b"\\" * 200,
    b'let x = r"' + b"\\n\\t\\\"" * 50,
    b'let \xc3\xa9\xf0\x9f\x9a\x80 = "\xe2\x9c\x93";\n',
    b'fn main() eff [pure] { let a = 1 / 0; }\n',
    b'@allow(AX999, "bad")\nfn f() {}\n',
    b'@allow(\n',
    b'import "' + b"../" * 200 + b'x.ax";\n',
    b'import "fuzz_helper.ax";\nfn main() -> i64 eff [pure] { return noop(); }\n',
    b'use ;\nuse .\nuse ::\n',
    b'struct S { a: i64, b: i64 }\nimpl S { fn f(self) -> i64 eff [pure] { return self.a; } }\n',
    b'struct { { { { } } } }',
    b'enum E { A(i64), B(Str), C }',
    b'enum {{{{',
    b'match x { Ok(v) => v, Err(e) => e, _ => 0 }',
    b'match { { { => => =>',
    b'fn gen<T>(a: T, b: T) -> T eff [pure] { return a + b; }',
    b'fn gen<<<<<>>>>>(',
    b'fn main() -> i64 eff [pure] { while true { break; continue; } return 0; }',
    b'fn main() -> i64 eff [pure] { loop { break; } return 0; }',
    b'fn main() -> i64 eff [pure] { if 1 && 0 || 1 { return 1; } return 0; }',
    b'fn main() -> i64 eff [pure] { return ref x; }',
    b'let a = const_time_eq("a");\n',
    b'print(const_time_eq("", ""));\n',
    b'sha256_hex("");\nhmac_sha256_hex("k", "m");\n',
    b'json_get_int("{", "k");\n',
    b'const X = 1 / 0;\nconst Y = 1 % 0;\n',
    b';;;;;;;;;;;;\n',
    b'/* unterminated block comment',
    b'"unterminated string',
    b'r"unterminated raw string',
    b'// axiom-ignore: AX061\n',
    b'// axiom-ignore: AX999 reason: nope\n',
    b'fn a() { fn b() { fn c() { ' + b'let x = 1; ' * 80,
]

toks = [
    b"fn", b"struct", b"enum", b"impl", b"trait", b"match", b"let", b"mut", b"const",
    b"for", b"in", b"while", b"loop", b"break", b"continue", b"if", b"else", b"return",
    b"ref", b"mutref", b"import", b"use", b"eff", b"cap", b"pure", b"@allow",
    b"Ok", b"Err", b"Some", b"None", b"Result", b"Option", b"<T>", b"=>", b"->", b"::",
    b"&&", b"||", b"==", b"!=", b"<=", b">=", b"<", b">", b"+", b"-", b"*", b"/", b"%",
    b"(", b")", b"{", b"}", b"[", b"]", b";", b":", b",", b".", b"=", b'"', b'r"',
    b"//", b"/*", b"*/", b"\\", b"\n", b"AX061", b"123", b"0", b"\xc3\xa9", b"\xff",
    b"sha256_hex", b"vec_new", b"map_new", b"utf8_len", b"fuzz_helper.ax",
]

TOTAL = 1000
crashes = 0
invocations = 0
for i in range(TOTAL):
    if i < len(seeds):
        data = seeds[i]
    elif i % 3 == 0:
        data = b" ".join(rng.choice(toks) for _ in range(rng.randint(1, 80)))
    elif i % 3 == 1:
        data = bytes(rng.getrandbits(8) for _ in range(rng.randint(1, 384)))
    else:
        # Structured mutation of a valid v5 template
        base = rng.choice(seeds[13:30])
        b = bytearray(base)
        for _ in range(rng.randint(1, 8)):
            if not b: break
            idx = rng.randrange(len(b))
            b[idx] = rng.getrandbits(8)
        data = bytes(b)
    path = os.path.join(tmp, f"fuzz_{i}.ax")
    with open(path, "wb") as f:
        f.write(data)
    cmds = ([axiom, "check", path, "--json"], [axiom, "fmt", path])
    if i % 5 == 0:
        cmds = cmds + ([axiom, "ast", path],)
    for cmd in cmds:
        invocations += 1
        res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
        if res.returncode < 0 or res.returncode in (134, 136, 139):
            print(f"CRASH on input {i} cmd={cmd}: rc={res.returncode}")
            crashes += 1

if crashes > 0:
    print(f"FAIL: {crashes} crashes detected!")
    sys.exit(1)
print(f"OK: {TOTAL}/{TOTAL} fuzz inputs ({invocations} compiler invocations) handled with ZERO crashes!")
PY
