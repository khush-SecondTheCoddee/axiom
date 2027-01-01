#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d /tmp/axiom_fuzz.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== Axiom v3.0.0 Fuzzer (200 corrupted, random, deeply nested, UTF-8 & raw-string inputs) ==="

python3 - "$TMP" << 'PY'
import os, random, string, subprocess, sys

tmp = sys.argv[1]
rng = random.Random(20270101)
axiom = os.path.abspath("./axiom")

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
    b'use ;\nuse .\nuse ::\n',
    b'let a = const_time_eq("a");\n',
    b'print(const_time_eq("", ""));\n',
    b'const X = 1 / 0;\nconst Y = 1 % 0;\n',
    b';;;;;;;;;;;;\n',
    b'/* unterminated block comment',
    b'"unterminated string',
    b'r"unterminated raw string',
    b'// axiom-ignore: AX061\n',
    b'// axiom-ignore: AX999 reason: nope\n',
    b'fn a() { fn b() { fn c() { ' + b'let x = 1; ' * 80,
]

crashes = 0
for i in range(200):
    if i < len(seeds):
        data = seeds[i]
    else:
        n = rng.randint(1, 512)
        if i % 3 == 0:
            # Token soup
            toks = [b"fn", b"let", b"mut", b"const", b"for", b"in", b"if", b"ref", b"mutref",
                    b"import", b"use", b"eff", b"pure", b"@allow", b"(", b")", b"{", b"}",
                    b"[", b"]", b";", b":", b",", b".", b"+", b"-", b"*", b"/", b"%",
                    b"==", b"!=", b"=", b'"', b'r"', b"//", b"/*", b"*/", b"\\", b"\n",
                    b"AX061", b"123", b"0", b"\xc3\xa9", b"\xff"]
            data = b" ".join(rng.choice(toks) for _ in range(rng.randint(1, 60)))
        else:
            data = bytes(rng.getrandbits(8) for _ in range(n))
    path = os.path.join(tmp, f"fuzz_{i}.ax")
    with open(path, "wb") as f:
        f.write(data)
    for cmd in ([axiom, "check", path, "--json"], [axiom, "fmt", path]):
        res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
        if res.returncode < 0 or res.returncode in (134, 136, 139):
            print(f"CRASH on input {i} cmd={cmd}: rc={res.returncode}")
            crashes += 1

if crashes > 0:
    print(f"FAIL: {crashes} crashes detected!")
    sys.exit(1)
print("OK: 200/200 fuzz inputs (400 compiler invocations) handled with ZERO crashes!")
PY
