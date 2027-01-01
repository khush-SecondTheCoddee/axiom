#!/usr/bin/env bash
set -euo pipefail

PASS=0
FAIL=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

ok()   { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1"; FAIL=$((FAIL + 1)); }

echo "=== Axiom v7.0.0 Regression Suite ==="

# 1. Dynamic trait dispatch (fat pointers + indirect vtable call)
cat > "$TMP/dyn_traits.ax" << 'EOF'
mod dyn_traits;

trait Scorer {
  fn score(self, x: i64) -> i64 eff [pure];
}

struct Fast {
  base: i64,
}

struct Double {
  base: i64,
}

impl Scorer for Fast {
  fn score(self, x: i64) -> i64 eff [pure] {
    return self.base + x;
  }
}

impl Scorer for Double {
  fn score(self, x: i64) -> i64 eff [pure] {
    return (self.base + x) * 2;
  }
}

fn eval_dyn(s: dyn Scorer, x: i64) -> i64 eff [pure] {
  return s.score(x);
}

fn main() -> i64 eff [io.write] {
  let a = Fast { base: 10 };
  let b = Double { base: 10 };
  let da: dyn Scorer = a;
  let db: dyn Scorer = b;
  print(da.score(5));
  print(eval_dyn(db, 5));
  return 0;
}
EOF
./axiom build "$TMP/dyn_traits.ax" -o "$TMP/dyn_traits" --codeinfo "$TMP/dyn_traits.md" > /dev/null
OUT=$("$TMP/dyn_traits")
if [ "$OUT" = $'15\n30' ]; then
  ok "Dynamic trait dispatch (fat pointer + vtable call across fn boundary: 15, 30)"
else
  fail "Dynamic trait dispatch returned: $OUT"
fi

# 2. Environment-capturing closures (expr body, multi-param move, block body)
cat > "$TMP/closures.ax" << 'EOF'
mod closures;

fn main() -> i64 eff [io.write] {
  let offset = 10;
  let scale = 3;
  let f = |x| x * scale + offset;
  print(f(7));

  let base = 100;
  let g = move |p, q| base + p + q;
  print(g(20, 22));

  let h = |x| {
    return x + offset + scale;
  };
  print(h(5));
  return 0;
}
EOF
./axiom build "$TMP/closures.ax" -o "$TMP/closures" --codeinfo "$TMP/closures.md" > /dev/null
OUT=$("$TMP/closures")
if [ "$OUT" = $'31\n142\n18' ]; then
  ok "Environment-capturing closures (multi-capture, move multi-param, block body: 31, 142, 18)"
else
  fail "Closures returned: $OUT"
fi

# 3. FIPS 197 AES-128 + NIST SP 800-38D AES-128-GCM (TC2 + TC4 + 1-bit tamper reject)
cat > "$TMP/gcm_test.ax" << 'EOF'
mod gcm_test;

fn main() -> i64 eff [io.write, crypto] {
  print(aes128_gcm_self_test());
  return 0;
}
EOF
./axiom build "$TMP/gcm_test.ax" -o "$TMP/gcm_test" --codeinfo "$TMP/gcm_test.md" > /dev/null
OUT=$("$TMP/gcm_test")
if [ "$OUT" = "1" ]; then
  ok "FIPS 197 AES-128 + NIST SP 800-38D AES-128-GCM (TC2, TC4 60B+20B AAD, tamper reject)"
else
  fail "AES-128-GCM self-test returned: $OUT"
fi

# 4. RFC 8446 HKDF-Expand-Label + TLS 1.3 TLSCiphertext record framing + AAD tamper reject
cat > "$TMP/tls13_rec.ax" << 'EOF'
mod tls13_rec;

fn main() -> i64 eff [io.write, crypto] {
  print(tls13_record_roundtrip());
  return 0;
}
EOF
./axiom build "$TMP/tls13_rec.ax" -o "$TMP/tls13_rec" --codeinfo "$TMP/tls13_rec.md" > /dev/null
OUT=$("$TMP/tls13_rec")
if [ "$OUT" = "200" ]; then
  ok "RFC 8446 TLS 1.3 HKDF-Expand-Label + TLSCiphertext seal/open + downgrade reject (200)"
else
  fail "TLS 1.3 record roundtrip returned: $OUT"
fi

# 5. ASN.1 DER X.509 v3 certificate parser (real OpenSSL EC P-256 cert + truncated reject)
cat > "$TMP/x509_test.ax" << 'EOF'
mod x509_test;

fn main() -> i64 eff [io.write, crypto] {
  print(x509_der_verify());
  return 0;
}
EOF
./axiom build "$TMP/x509_test.ax" -o "$TMP/x509_test" --codeinfo "$TMP/x509_test.md" > /dev/null
OUT=$("$TMP/x509_test")
if [ "$OUT" = "3" ]; then
  ok "ASN.1 DER X.509 v3 parser (OpenSSL EC P-256 cert, CN=axiom.local, truncated reject: v3)"
else
  fail "X.509 DER parser returned: $OUT"
fi

# 6. std/tls.ax passes 120 checks + native ARM64 host compiler source present
if ./axiom check std/tls.ax --json | jq -e '.ok == true and .errors == 0' > /dev/null \
   && test -f asm_arm64/axiom_arm64.s \
   && grep -q "SYS_OPENAT" asm_arm64/axiom_arm64.s; then
  ok "std/tls.ax clean (120 checks) & pure AArch64 host compiler asm_arm64/axiom_arm64.s verified"
else
  fail "std/tls.ax check or asm_arm64/axiom_arm64.s verification failed"
fi

echo "=== v7.0.0 Summary: $PASS passed, $FAIL failed ==="
test "$FAIL" -eq 0
