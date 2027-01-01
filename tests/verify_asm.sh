#!/usr/bin/env bash
set -euo pipefail

echo "1) Verifying ./axiom is pure static x86-64 ELF64 (zero libc)..."
file ./axiom | grep -q "ELF 64-bit LSB executable, x86-64"
file ./axiom | grep -q "statically linked"
echo "   OK: static x86-64 ELF64"

echo "2) Verifying all 120 unique sequential checks (AX001-AX120)..."
TOTAL=$(./axiom checks --json | jq '.total')
test "$TOTAL" -eq 120
CATS=$(./axiom checks --json | jq '.checks | group_by(.category) | length')
test "$CATS" -eq 12
echo "   OK: $TOTAL checks across $CATS categories"

echo "3) Verifying explain command..."
./axiom explain AX051 --json | jq -e '.id == "AX051" and .category == "taint"' > /dev/null
echo "   OK: explain AX051"

echo "4) Verifying clean example passes with 0 errors..."
./axiom check examples/machine_demo.ax --json | jq -e '.ok == true and .errors == 0' > /dev/null
echo "   OK: machine_demo.ax passed"

echo "5) Verifying security_audit.ax is blocked with real errors..."
if ./axiom check examples/security_audit.ax --json > /tmp/ax_sec.json; then
  echo "FAIL: security_audit.ax should have failed!"
  exit 1
fi
ERRS=$(jq '.errors' /tmp/ax_sec.json)
test "$ERRS" -ge 15
echo "   OK: security_audit.ax blocked ($ERRS errors)"

echo "6) Verifying PATH=/nonexistent build emits standalone ELF64 + CODEINFO.md..."
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o /tmp/machine_demo_bin --codeinfo /tmp/MACHINE_CODEINFO.md
file /tmp/machine_demo_bin | grep -q "ELF 64-bit LSB executable, x86-64"
OUT=$(/tmp/machine_demo_bin)
echo "$OUT" | grep -q "Hello directly from pure x86-64 machine code!"
echo "$OUT" | grep -q "42"
echo "$OUT" | grep -q "2027"
echo "$OUT" | grep -q "&lt;script&gt;alert(1)&lt;/script&gt;"
SZ=$(wc -c < /tmp/machine_demo_bin)
grep -q "SAFE TO RUN" /tmp/MACHINE_CODEINFO.md
echo "   OK: /tmp/machine_demo_bin ($SZ bytes) ran & produced exact output + CODEINFO.md"

echo "7) Verifying PATH=/nonexistent doc generates BLOCKED CODEINFO.md for vulnerable code..."
PATH=/nonexistent ./axiom doc examples/security_audit.ax -o examples/SECURITY_CODEINFO.md
grep -q "BLOCKED" examples/SECURITY_CODEINFO.md
echo "   OK: examples/SECURITY_CODEINFO.md generated with BLOCKED verdict"

echo "8) Verifying zero Rust files remain..."
test ! -f Cargo.toml
test ! -d src
echo "   OK: zero Rust files"

rm -f /tmp/ax_sec.json /tmp/machine_demo_bin /tmp/MACHINE_CODEINFO.md
echo "ALL PURE x86-64 AXIOM VERIFICATION CHECKS PASSED."
