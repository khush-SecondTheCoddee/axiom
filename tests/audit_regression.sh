#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d /tmp/axiom_audit.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== Axiom v2.0.0 Audit Regression Suite ==="

# 1. Comment immunity (// and /* */ and ///)
echo "1) Comment immunity (zero false positives in comments)..."
cat > "$TMP/comments.ax" << 'EOF'
mod comments_ok;
// eval("x"); 1 / 0; null; md5("a"); let api_key = "sk-live-1234567890abcdef";
/* Multi-line comment:
   sql.query(user_input);
   proc.exec("rm -rf /");
   1 / 0;
*/
/// Doc comment mentioning eval("y") and 1 / 0 and password = "secret"
fn main() -> i64 eff [io.write] {
  print("comments clean");
  return 0;
}
EOF
./axiom check "$TMP/comments.ax" --json > "$TMP/comments.json"
jq -e '.ok == true and .errors == 0 and .warnings == 0' "$TMP/comments.json" > /dev/null
echo "   OK: comments produced 0 errors, 0 warnings"

# 2. Upgraded secret detection (names, prefixes, entropy, alias leak, non-const-time eq)
echo "2) Upgraded secret detection & propagation (AX061, AX062, AX063)..."
cat > "$TMP/secrets.ax" << 'EOF'
mod secrets_bad;
fn main() -> i64 eff [io.write] {
  let my_jwt: Str = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcDEF123";
  let db_password: Str = "supersecretvalue";
  let salt: Str = "randomsalt123";
  let rand_blob: Str = "aB3$kL9!pQ2@zX7#mN5%wR";
  let copied = db_password;
  print(copied);
  if copied == "guess" {
    return 1;
  }
  return 0;
}
EOF
if ./axiom check "$TMP/secrets.ax" --json > "$TMP/secrets.json"; then
  echo "FAIL: secrets.ax should have been blocked!"
  exit 1
fi
jq -e '[.diagnostics[].code] | (index("AX061") != null) and (index("AX062") != null) and (index("AX063") != null)' "$TMP/secrets.json" > /dev/null
echo "   OK: caught AX061 (hardcoded/JWT/entropy), AX062 (aliased leak), AX063 (non-const-time eq)"

# 3. Dataflow taint tracking across aliases & helper functions + sanitizer clearing
echo "3) Dataflow taint tracking & sanitizer clearing (AX051, AX052, AX054)..."
cat > "$TMP/taint.ax" << 'EOF'
mod taint_test;
fn forward(v: Str) -> Str eff [pure] {
  return v;
}
fn main(user_input: Tainted<Str>) -> i64 eff [io.write, proc.exec, sql.read, net.http] {
  let a = user_input;
  let b = a;
  proc.exec(b);
  let c = forward(b);
  sql.query(c);
  let clean = escape_html(user_input);
  http.html(clean);
  return 0;
}
EOF
if ./axiom check "$TMP/taint.ax" --json > "$TMP/taint.json"; then
  echo "FAIL: taint.ax should have been blocked!"
  exit 1
fi
jq -e '[.diagnostics[].code] | (index("AX051") != null) and (index("AX052") != null) and (index("AX054") == null)' "$TMP/taint.json" > /dev/null
echo "   OK: caught AX051 (via helper), AX052 (via alias), and cleared AX054 via escape_html"

# 4. Enforced declared vs actual effects & transitive call graph
echo "4) Enforced effect system & call-graph propagation (AX071, AX072, AX073)..."
cat > "$TMP/effects.ax" << 'EOF'
mod effects_bad;
fn leaky() {
  print("oops");
}
fn bad_pure() eff [pure] {
  leaky();
}
fn main() -> i64 eff [pure] {
  bad_pure();
  return 0;
}
EOF
if ./axiom check "$TMP/effects.ax" --json > "$TMP/effects.json"; then
  echo "FAIL: effects.ax should have been blocked!"
  exit 1
fi
jq -e '[.diagnostics[].code] | (index("AX071") != null) and (index("AX072") != null) and (index("AX073") != null)' "$TMP/effects.json" > /dev/null
echo "   OK: caught AX071 (missing eff), AX073 (undeclared io.write), AX072 (transitive pure violation)"

# 5. Ownership, moves, borrows, mutability, uninit, shadowing, for-var mutation
echo "5) Ownership, borrows, mutability, uninit, shadowing (AX021-AX025, AX030, AX096, AX116)..."
cat > "$TMP/own.ax" << 'EOF'
mod own_bad;
fn consume(x: Str) eff [pure] {
}
fn main() -> i64 eff [pure] {
  let imm: i64 = 1;
  imm = 2;
  let imm: i64 = 3;
  let owned: Str = "hi";
  let moved_to = owned;
  let moved_2 = owned;
  consume(owned);
  let mut buf: Str = "a";
  let r1 = ref buf;
  let mr1 = mutref buf;
  let mr2 = mutref buf;
  let uninit: i64;
  let _u = uninit;
  for i in 0..5 {
    i = 9;
  }
  return 0;
}
EOF
if ./axiom check "$TMP/own.ax" --json > "$TMP/own.json"; then
  echo "FAIL: own.ax should have been blocked!"
  exit 1
fi
for code in AX021 AX022 AX023 AX024 AX025 AX030 AX096 AX116; do
  jq -e --arg c "$code" '[.diagnostics[].code] | index($c) != null' "$TMP/own.json" > /dev/null || {
    echo "FAIL: missing $code in own.json:"
    cat "$TMP/own.json"
    exit 1
  }
done
echo "   OK: caught AX021, AX022, AX023, AX024, AX025, AX030, AX096, AX116"

# 6. Exact column numbers (col > 1) in JSON diagnostics
echo "6) Exact line:col diagnostics..."
cat > "$TMP/col.ax" << 'EOF'
mod col_test;
fn main() -> i64 eff [pure] {
  let _x: i64 = 1 / 0;
  return 0;
}
EOF
if ./axiom check "$TMP/col.ax" --json > "$TMP/col.json"; then
  echo "FAIL: col.ax should fail!"
  exit 1
fi
jq -e '.diagnostics[] | select(.code == "AX031") | .col > 1' "$TMP/col.json" > /dev/null || {
  echo "FAIL: expected col > 1 for AX031:"
  cat "$TMP/col.json"
  exit 1
}
COL=$(jq -r '.diagnostics[] | select(.code == "AX031") | .col' "$TMP/col.json")
echo "   OK: AX031 reported exact column $COL (> 1)"

# 7. Accurate CODEINFO.md reflecting actual observed behavior + Functions + Call Graph
echo "7) Accurate CODEINFO.md (actual observed effects, Functions table, Call Graph)..."
./axiom doc "$TMP/effects.ax" -o "$TMP/EFFECTS_CODEINFO.md"
grep -q "io.write" "$TMP/EFFECTS_CODEINFO.md"
grep -q "OBSERVED" "$TMP/EFFECTS_CODEINFO.md"
grep -q "Call Graph" "$TMP/EFFECTS_CODEINFO.md"
grep -q "leaky" "$TMP/EFFECTS_CODEINFO.md"
echo "   OK: CODEINFO.md reflects actual observed behavior, Functions table, and Call Graph"

# 8. Hardened escape_html (single quote -> &#39;)
echo "8) Hardened escape_html (escapes single quotes too)..."
cat > "$TMP/esc.ax" << 'EOF'
mod esc_test;
fn main() -> i64 eff [io.write] {
  let out: Sanitized<Str> = escape_html("'<script>&\"'");
  print(out);
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/esc.ax" -o "$TMP/esc_bin" --codeinfo "$TMP/ESC.md"
ESC_OUT=$("$TMP/esc_bin")
test "$ESC_OUT" = "&#39;&lt;script&gt;&amp;&quot;&#39;" || {
  echo "FAIL: expected &#39;&lt;script&gt;&amp;&quot;&#39; got: $ESC_OUT"
  exit 1
}
echo "   OK: escape_html output = $ESC_OUT"

# 9. ARM64 (aarch64) ELF64 emission
echo "9) ARM64 (aarch64) static ELF64 emission..."
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o "$TMP/demo_arm64" --target arm64 --codeinfo "$TMP/A64.md"
file "$TMP/demo_arm64" | grep -q "ELF 64-bit LSB executable, ARM aarch64"
readelf -h "$TMP/demo_arm64" | grep -q "Machine:.*AArch64"
readelf -h "$TMP/demo_arm64" | grep -q "Type:.*EXEC"
readelf -l "$TMP/demo_arm64" | grep -q "LOAD"
A64_SZ=$(wc -c < "$TMP/demo_arm64")
echo "   OK: valid ARM64 ELF64 emitted ($A64_SZ bytes, structurally verified via file/readelf)"

# 10. Runtime CPUID AVX2 -> x86-64-v1 fallback verification
echo "10) Runtime CPUID AVX2 -> x86-64-v1 fallback (forced eax=0)..."
./axiom build benchmarks/bench_sum.ax -o "$TMP/bench_sum_avx2" --codeinfo "$TMP/SUM.md"
AVX_OUT=$("$TMP/bench_sum_avx2")
test "$AVX_OUT" = "960000036"
python3 - << PY
data = bytearray(open("$TMP/bench_sum_avx2", "rb").read())
# Patch cpuid_avx2_detect return path: xor eax,eax; ret (31 c0 c3) at entry of cpuid probe (0f a2)
idx = data.find(b"\x0f\xa2")
assert idx > 0, "CPUID instruction not found in binary"
# Overwrite cpuid (0f a2) with xor eax,eax; xor ebx,ebx; xor ecx,ecx; xor edx,edx -> wait, safe 2-byte xor eax,eax at cpuid:
data[idx:idx+2] = b"\x31\xc0"
open("$TMP/bench_sum_v1", "wb").write(data)
PY
chmod +x "$TMP/bench_sum_v1"
V1_OUT=$("$TMP/bench_sum_v1")
test "$V1_OUT" = "960000036" || {
  echo "FAIL: fallback returned $V1_OUT instead of 960000036"
  exit 1
}
echo "   OK: AVX2 ($AVX_OUT) and forced x86-64-v1 fallback ($V1_OUT) match exactly"

echo "ALL AUDIT REGRESSION & v2.0.0 CHECKS PASSED!"
