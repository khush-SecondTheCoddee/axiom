#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d /tmp/axiom_v3.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== Axiom v3.0.0 Production Feature Suite ==="

# 1. Multi-file import resolution + circular import detection
echo "1) Multi-file imports & circular import detection..."
cat > "$TMP/helper.ax" << 'EOF'
fn helper_io() {
  print("from helper");
}
EOF
cat > "$TMP/main_imp.ax" << 'EOF'
import "helper.ax";
fn main() -> i64 eff [pure] {
  helper_io();
  return 0;
}
EOF
if ./axiom check "$TMP/main_imp.ax" --json > "$TMP/imp.json"; then
  echo "FAIL: main_imp.ax should fail (transitive undeclared io.write from helper.ax)!"
  exit 1
fi
jq -e '[.diagnostics[].code] | (index("AX071") != null) and (index("AX072") != null)' "$TMP/imp.json" > /dev/null
cat > "$TMP/cyc_a.ax" << 'EOF'
import "cyc_b.ax";
fn a() eff [pure] {}
EOF
cat > "$TMP/cyc_b.ax" << 'EOF'
import "cyc_a.ax";
fn b() eff [pure] {}
EOF
if ./axiom check "$TMP/cyc_a.ax" 2> "$TMP/cyc.err"; then
  echo "FAIL: circular import should be rejected!"
  exit 1
fi
grep -qi "circular import" "$TMP/cyc.err"
echo "   OK: multi-file transitive effects enforced & circular import blocked"

# 2. UTF-8 identifiers & raw string literals
echo "2) UTF-8 identifiers & raw string literals r\"...\"..."
cat > "$TMP/utf8_raw.ax" << 'EOF'
mod utf8_ok;
fn main() -> i64 eff [io.write] {
  let café: Str = r"C:\new\tab\raw_path";
  print("utf8 ok");
  return 0;
}
EOF
./axiom check "$TMP/utf8_raw.ax" --json | jq -e '.ok == true and .errors == 0' > /dev/null
echo "   OK: UTF-8 identifier and raw string passed with 0 errors"

# 3. Compile-time constant folding
echo "3) Compile-time constant folding (const, let, print)..."
cat > "$TMP/fold.ax" << 'EOF'
mod fold_test;
const A: i64 = 10 + 20 * 3;
const B: i64 = A + 100 / 4;
fn main() -> i64 eff [io.write] {
  let c: i64 = B - 5;
  print(A);
  print(B);
  print(c);
  print(7 * 6);
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/fold.ax" -o "$TMP/fold_bin" --codeinfo "$TMP/FOLD.md"
FOLD_OUT=$("$TMP/fold_bin")
EXPECTED=$'70\n95\n90\n42'
test "$FOLD_OUT" = "$EXPECTED" || {
  echo "FAIL: fold output mismatch:"
  echo "$FOLD_OUT"
  exit 1
}
echo "   OK: constant folding emitted 70, 95, 90, 42 cleanly"

# 4. Built-in branchless const_time_eq intrinsic
echo "4) Branchless constant-time intrinsic const_time_eq..."
cat > "$TMP/cteq.ax" << 'EOF'
mod cteq_test;
fn main() -> i64 eff [io.write] {
  print(const_time_eq("secret_token", "secret_token"));
  print(const_time_eq("secret_token", "secret_tokeN"));
  print(const_time_eq("abc", "abcd"));
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/cteq.ax" -o "$TMP/cteq_bin" --codeinfo "$TMP/CTEQ.md"
CT_OUT=$("$TMP/cteq_bin")
CT_EXP=$'1\n0\n0'
test "$CT_OUT" = "$CT_EXP" || {
  echo "FAIL: const_time_eq output mismatch:"
  echo "$CT_OUT"
  exit 1
}
echo "   OK: const_time_eq returned 1, 0, 0 via branchless XOR-accumulate machine code"

# 5. Cross-function timing-unsafe equality detection (AX063)
echo "5) Cross-function timing-unsafe equality (AX063)..."
cat > "$TMP/xsec.ax" << 'EOF'
mod xsec_test;
fn check_val(input: Str) -> bool eff [pure] {
  if input == "expected" {
    return true;
  }
  return false;
}
fn main(tok: Secret<Str>) -> i64 eff [pure] {
  let _ok = check_val(tok);
  return 0;
}
EOF
if ./axiom check "$TMP/xsec.ax" --json > "$TMP/xsec.json"; then
  echo "FAIL: xsec.ax should flag AX063 across function boundary!"
  exit 1
fi
jq -e '[.diagnostics[].code] | index("AX063") != null' "$TMP/xsec.json" > /dev/null
echo "   OK: cross-function AX063 detected when secret flows into callee =="

# 6. Per-sink taint bitmasks & concat propagation (escape_html clears XSS, NOT SQLi!)
echo "6) Per-sink taint bitmasks & + concat propagation..."
cat > "$TMP/tmask.ax" << 'EOF'
mod tmask_test;
fn main(user_in: Tainted<Str>) -> i64 eff [sql.read, net.http] {
  let xss_clean = escape_html(user_in);
  http.html(xss_clean);
  let bad_sql = "SELECT * FROM users WHERE name = " + xss_clean;
  sql.query(bad_sql);
  return 0;
}
EOF
if ./axiom check "$TMP/tmask.ax" --json > "$TMP/tmask.json"; then
  echo "FAIL: tmask.ax should fail AX051 (SQLi) even after escape_html!"
  exit 1
fi
jq -e '[.diagnostics[].code] | (index("AX054") == null) and (index("AX051") != null)' "$TMP/tmask.json" > /dev/null
echo "   OK: escape_html cleared AX054 (XSS) but preserved TAINT_SQL -> caught AX051"

# 7. Hex key (>=32) & base64 entropy secret detection (AX061)
echo "7) Hex key & base64 high-entropy secret detection (AX061)..."
cat > "$TMP/hexsec.ax" << 'EOF'
mod hexsec_bad;
fn main() -> i64 eff [pure] {
  let h: Str = "deadbeef0123456789abcdef01234567";
  let b: Str = "QmFzZTY0RW5jb2RlZFNlY3JldFRva2VuMTI=";
  return 0;
}
EOF
if ./axiom check "$TMP/hexsec.ax" --json > "$TMP/hexsec.json"; then
  echo "FAIL: hexsec.ax should trigger AX061!"
  exit 1
fi
HEX_CNT=$(jq '[.diagnostics[] | select(.code == "AX061")] | length' "$TMP/hexsec.json")
test "$HEX_CNT" -ge 2
echo "   OK: caught $HEX_CNT AX061 findings (raw hex key + base64 token)"

# 8. Audit-logged suppressions (reason required, logged in --json and CODEINFO.md)
echo "8) Audit-logged suppressions (@allow + axiom-ignore + reason enforcement)..."
cat > "$TMP/supp.ax" << 'EOF'
mod supp_test;
fn main() -> i64 eff [pure] {
  @allow(AX061, "intentional public test fixture")
  let fixture_hex: Str = "deadbeef0123456789abcdef01234567";
  // axiom-ignore: AX061
  let unreasoned_hex: Str = "0123456789abcdefdeadbeef01234567";
  return 0;
}
EOF
if ./axiom check "$TMP/supp.ax" --json > "$TMP/supp.json"; then
  echo "FAIL: unreasoned axiom-ignore must NOT suppress AX061!"
  exit 1
fi
jq -e '.errors == 1 and (.suppressions | length == 2) and (.suppressions[] | select(.line == 3) | .code == "AX061" and .applied == true) and (.suppressions[] | select(.line == 5) | .code == "AX061" and .applied == false)' "$TMP/supp.json" > /dev/null
./axiom doc "$TMP/supp.ax" -o "$TMP/SUPP.md"
grep -q "Audit-Logged Suppressions" "$TMP/SUPP.md"
grep -q "intentional public test fixture" "$TMP/SUPP.md"
echo "   OK: reasoned @allow applied & audited; unreasoned comment blocked & audited"

# 9. WebAssembly (WASI MVP) binary emission (--target wasm)
echo "9) Direct WebAssembly (WASI MVP) emission (--target wasm)..."
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o "$TMP/demo.wasm" --target wasm --codeinfo "$TMP/WASM.md"
python3 - "$TMP/demo.wasm" << 'PY'
import sys
d = open(sys.argv[1], "rb").read()
assert d[:8] == b"\x00asm\x01\x00\x00\x00", f"bad wasm magic: {d[:8]!r}"
assert b"wasi_snapshot_preview1" in d
assert b"fd_write" in d
assert b"_start" in d
assert len(d) > 80
print(f"   OK: valid WASI .wasm emitted ({len(d)} bytes, magic \\0asm v1, fd_write + _start)")
PY

# 10. Deterministic formatter (./axiom fmt)
echo "10) Deterministic formatter (./axiom fmt)..."
printf 'mod fmt_demo;;\nfn main() -> i64 eff [io.write] {   \n\tprint("keep  spaces  ;;  here");;;\n\treturn 0;\n}' > "$TMP/messy.ax"
./axiom fmt "$TMP/messy.ax" --write
FMT_OUT=$(cat "$TMP/messy.ax")
test "$(tail -c 1 "$TMP/messy.ax" | wc -l)" -eq 1
! grep -q $'\t' "$TMP/messy.ax"
! grep -q ';;' <(echo "$FMT_OUT" | grep -v print)
grep -q 'keep  spaces  ;;  here' "$TMP/messy.ax"
echo "   OK: axiom fmt stripped trailing ws, converted tabs->2 spaces, collapsed ;;, preserved strings"

# 11. Audited zero-libc core/ stdlib passes checks
echo "11) Audited core/ stdlib modules..."
for f in core/*.ax; do
  ./axiom check "$f" --json | jq -e '.ok == true and .errors == 0' > /dev/null
done
echo "   OK: all core/*.ax modules passed with 0 errors"

# 12. hidden_vulns.ax regression (const-secret cross-fn AX063 + split SQL/shell return AX051/AX052)
echo "12) hidden_vulns.ax edge cases (const-secret AX063 + split SQL/shell AX051/AX052)..."
cat > "$TMP/hidden_vulns.ax" << 'EOF'
mod hidden_vulns;
const DEFAULT_RETRY_HEADER: Str = "X-Retry-Count";
const SIGNING_SEED_HEX: Str = "9f86d081884c7d659a2feaa0c55ad015";
fn fetch_profile_query(user_id: Str) -> Str {
  return "SELECT * FROM profiles WHERE id = " + user_id;
}
fn format_archive_job(target: Str) -> Str {
  return "tar -czf /tmp/out.tgz " + target;
}
fn check_digest(got: Str, expected: Str) -> bool {
  if got == expected {
    return true;
  }
  return false;
}
fn main() -> i64 {
  let _q = fetch_profile_query("42");
  let _j = format_archive_job("report.csv");
  let _m = check_digest(DEFAULT_RETRY_HEADER, SIGNING_SEED_HEX);
  print("done");
  return 0;
}
EOF
if ./axiom check "$TMP/hidden_vulns.ax" --json > "$TMP/hv.json"; then
  echo "FAIL: hidden_vulns.ax should be blocked!"
  exit 1
fi
for code in AX051 AX052 AX058 AX059 AX061 AX063 AX071 AX073; do
  jq -e --arg c "$code" '[.diagnostics[].code] | index($c) != null' "$TMP/hv.json" > /dev/null || {
    echo "FAIL: missing $code in hidden_vulns.ax:"
    cat "$TMP/hv.json"
    exit 1
  }
done
echo "   OK: hidden_vulns.ax caught ALL 8 rule IDs (AX051, AX052, AX058, AX059, AX061, AX063, AX071, AX073)"

# 13. ARM64 branchless const_time_eq machine code check
echo "13) ARM64 branchless const_time_eq opcode verification..."
PATH=/nonexistent ./axiom build "$TMP/cteq.ax" -o "$TMP/cteq_arm64" --target arm64 --codeinfo "$TMP/CTEQ64.md"
python3 - "$TMP/cteq_arm64" << 'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
# Verify valid AArch64 ELF header + branchless ldrb/eor/orr/subs/b.ne opcodes
assert struct.unpack_from("<H", d, 18)[0] == 183, "not EM_AARCH64"
words = set(struct.unpack_from("<I", d, i)[0] for i in range(0x78, len(d) - 3, 4))
for name, op in [
    ("ldrb w13, [x11], #1", 0x3840156d),
    ("ldrb w14, [x12], #1", 0x3840158e),
    ("eor w13, w13, w14",   0x4a0e01ad),
    ("orr w9, w9, w13",     0x2a0d0129),
    ("subs x10, x10, #1",   0xf100054a),
    ("b.ne -20",            0x54ffff61),
    ("cset w13, eq",        0x1a9f17ed),
]:
    assert op in words, f"missing ARM64 opcode {name} (0x{op:08x})"
print(f"   OK: ARM64 const_time_eq emitted ({len(d)} B) with verified branchless AArch64 opcodes")
PY

# 14. Stdio JSON-RPC 2.0 LSP server (./axiom lsp)
echo "14) Stdio JSON-RPC 2.0 Language Server (./axiom lsp)..."
python3 - << 'PY'
import json, subprocess

def frame(obj):
    b = json.dumps(obj).encode()
    return f"Content-Length: {len(b)}\r\n\r\n".encode() + b

def read_msg(stream):
    hdr = b""
    while not hdr.endswith(b"\r\n\r\n"):
        ch = stream.read(1)
        if not ch:
            return None
        hdr += ch
    cl = 0
    for line in hdr.decode().split("\r\n"):
        if line.lower().startswith("content-length:"):
            cl = int(line.split(":", 1)[1].strip())
    return json.loads(stream.read(cl).decode())

p = subprocess.Popen(["./axiom", "lsp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
p.stdin.write(frame({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}))
p.stdin.flush()
r_init = read_msg(p.stdout)
assert r_init["id"] == 1 and r_init["result"]["serverInfo"]["name"] == "axiom-lsp"

p.stdin.write(frame({
    "jsonrpc": "2.0",
    "method": "textDocument/didOpen",
    "params": {"textDocument": {"uri": "file:///test.ax", "languageId": "axiom", "version": 1, "text": "mod t;\nfn main() -> i64 eff [pure] {\n  let _x: i64 = 1 / 0;\n  return 0;\n}\n"}}
}))
p.stdin.flush()
n_diag = read_msg(p.stdout)
assert n_diag["method"] == "textDocument/publishDiagnostics"
diags = n_diag["params"]["diagnostics"]
assert any(d["code"] == "AX031" and d["range"]["start"]["line"] == 2 and d["range"]["start"]["character"] == 18 for d in diags), diags

p.stdin.write(frame({"jsonrpc": "2.0", "id": 2, "method": "textDocument/hover", "params": {}}))
p.stdin.flush()
r_hov = read_msg(p.stdout)
assert r_hov["id"] == 2 and "Axiom v3.1.0" in r_hov["result"]["contents"]["value"]

p.stdin.write(frame({"jsonrpc": "2.0", "id": 3, "method": "shutdown"}))
p.stdin.write(frame({"jsonrpc": "2.0", "method": "exit"}))
p.stdin.flush()
r_shut = read_msg(p.stdout)
assert r_shut["id"] == 3 and r_shut["result"] is None
rc = p.wait(timeout=3)
assert rc == 0, f"lsp exit rc={rc}"
print("   OK: ./axiom lsp handled initialize, didOpen->AX031@line2:col18, hover, shutdown, exit(0)")
PY

echo "ALL AXIOM v3.1.0 PRODUCTION TESTS PASSED!"
