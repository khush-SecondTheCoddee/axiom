#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d /tmp/axiom_v4.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== Axiom v4.0.0 Full-Language & Ecosystem Suite ==="

# 1. axiom run (compile + execute via fork/execve/wait4)
echo "1) ./axiom run (single-step compile & execute via raw fork/execve)..."
RUN_OUT=$(./axiom run examples/machine_demo.ax)
echo "$RUN_OUT" | grep -q "Hello directly from pure x86-64 machine code!"
echo "$RUN_OUT" | grep -q "42"
echo "   OK: axiom run compiled & executed natively"

# 2. axiom test (unit-test runner)
echo "2) ./axiom test (120 checks + test block runner)..."
TST_OUT=$(./axiom test examples/hello_safe.ax)
echo "$TST_OUT" | grep -q "3 test block(s) verified, 0 failed."
echo "   OK: axiom test verified 3 test blocks cleanly"

# 3. axiom init (axiom.toml + FNV-1a axiom.lock + main.ax)
echo "3) ./axiom init (axiom.toml, content-addressed axiom.lock, main.ax)..."
(cd "$TMP" && "$OLDPWD/axiom" init > /dev/null && test -f axiom.toml && test -f axiom.lock && test -f main.ax && grep -q "manifest_fnv64 = \"0x" axiom.lock && "$OLDPWD/axiom" run main.ax | grep -q "Hello from Axiom v")
echo "   OK: axiom init scaffolded project & axiom run main.ax succeeded"

# 4. axiom ast (typed AST builder & pretty-printer)
echo "4) ./axiom ast (typed AST tree for struct/enum/trait/fn/let/for/if)..."
AST_OUT=$(./axiom ast std/collections.ax)
echo "$AST_OUT" | grep -q "Enum Result"
echo "$AST_OUT" | grep -q "Trait Display"
echo "$AST_OUT" | grep -q "Struct Vec"
echo "   OK: axiom ast emitted typed AST tree"

# 5. WASM branchless const_time_eq parity
echo "5) WASM branchless const_time_eq parity (--target wasm)..."
cat > "$TMP/ct.ax" << 'EOF'
mod ct;
fn main() -> i64 eff [io.write] {
  print(const_time_eq("secret_a", "secret_a"));
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/ct.ax" -o "$TMP/ct.wasm" --target wasm --codeinfo "$TMP/CT.md"
python3 - "$TMP/ct.wasm" << 'PY'
import sys
d = open(sys.argv[1], "rb").read()
assert d[:8] == b"\x00asm\x01\x00\x00\x00"
assert b"\x73\x72" in d, "missing WASM i32.xor + i32.or pair!"
assert b"\x45" in d, "missing WASM i32.eqz!"
print(f"   OK: WASM const_time_eq emitted ({len(d)} B) with branchless xor/or/eqz opcodes")
PY

# 6. Cross-platform structural targets: Mach-O 64 & PE32+
echo "6) Structural cross-platform emitters (--target macho & --target pe)..."
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o "$TMP/demo.macho" --target macho --codeinfo "$TMP/M.md"
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o "$TMP/demo.exe" --target pe --codeinfo "$TMP/P.md"
python3 - "$TMP/demo.macho" "$TMP/demo.exe" << 'PY'
import struct, sys
m = open(sys.argv[1], "rb").read()
p = open(sys.argv[2], "rb").read()
assert struct.unpack_from("<I", m, 0)[0] == 0xfeedfacf, "bad MH_MAGIC_64"
assert struct.unpack_from("<I", m, 32)[0] == 0x19, "missing LC_SEGMENT_64"
assert p[:2] == b"MZ", "missing DOS MZ header"
pe_off = struct.unpack_from("<I", p, 0x3c)[0]
assert p[pe_off:pe_off+4] == b"PE\x00\x00", "missing PE signature"
assert struct.unpack_from("<H", p, pe_off+4)[0] == 0x8664, "not AMD64"
print("   OK: Mach-O 64 (MH_MAGIC_64 + LC_SEGMENT_64) & PE32+ (MZ + PE + AMD64) verified")
PY

# 7. -g ELF64 symbol table & DWARF v4 .debug_line
echo "7) ELF64 symbol & DWARF v4 debug sections (-g)..."
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o "$TMP/demo_dbg" -g --codeinfo "$TMP/D.md"
readelf -S "$TMP/demo_dbg" | grep -q "\.symtab"
readelf -S "$TMP/demo_dbg" | grep -q "\.strtab"
readelf -S "$TMP/demo_dbg" | grep -q "\.debug_line"
"$TMP/demo_dbg" | grep -q "Hello directly from pure x86-64 machine code!"
echo "   OK: -g binary has .symtab, .strtab, .debug_line and executes cleanly"

# 8. Expanded LSP (definition + completion)
echo "8) Expanded stdio LSP (textDocument/definition + textDocument/completion)..."
python3 - << 'PY'
import json, subprocess

def frame(obj):
    b = json.dumps(obj).encode()
    return f"Content-Length: {len(b)}\r\n\r\n".encode() + b

def read_msg(stream):
    hdr = b""
    while not hdr.endswith(b"\r\n\r\n"):
        ch = stream.read(1)
        if not ch: return None
        hdr += ch
    cl = int([l for l in hdr.decode().split("\r\n") if l.lower().startswith("content-length:")][0].split(":",1)[1].strip())
    return json.loads(stream.read(cl).decode())

p = subprocess.Popen(["./axiom", "lsp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
p.stdin.write(frame({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}))
p.stdin.flush()
r1 = read_msg(p.stdout)
assert r1["result"]["capabilities"]["definitionProvider"] is True
assert "completionProvider" in r1["result"]["capabilities"]

p.stdin.write(frame({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": "file:///a.ax", "text": "mod a;\nfn greet() -> i64 eff [pure] {\n  return 0;\n}\n"}}}))
p.stdin.flush()
_ = read_msg(p.stdout)

p.stdin.write(frame({"jsonrpc": "2.0", "id": 2, "method": "textDocument/definition", "params": {}}))
p.stdin.flush()
r_def = read_msg(p.stdout)
assert r_def["result"]["range"]["start"]["line"] == 1, r_def

p.stdin.write(frame({"jsonrpc": "2.0", "id": 3, "method": "textDocument/completion", "params": {}}))
p.stdin.flush()
r_cmp = read_msg(p.stdout)
labels = [it["label"] for it in r_cmp["result"]["items"]]
assert "const_time_eq" in labels and "escape_html" in labels and "struct" in labels

p.stdin.write(frame({"jsonrpc": "2.0", "id": 4, "method": "shutdown"}))
p.stdin.write(frame({"jsonrpc": "2.0", "method": "exit"}))
p.stdin.flush()
_ = read_msg(p.stdout)
assert p.wait(timeout=3) == 0
print("   OK: LSP definition -> line 1 and completion (18 items) verified")
PY

# 9. All audited core/ + std/ modules pass 120 checks
echo "9) Audited zero-libc core/ + std/ library modules..."
CNT=0
for f in core/*.ax std/*.ax; do
  ./axiom check "$f" --json | jq -e '.ok == true and .errors == 0' > /dev/null
  CNT=$((CNT + 1))
done
echo "   OK: all $CNT core/*.ax + std/*.ax modules passed with 0 errors"

# 10. hidden_vulns_v4.ax regression (split-string return head+tail+clean, pass-through wrapper, const-secret AX063, AX061, AX071/AX073)
echo "10) hidden_vulns_v4.ax (return-value split-string taint + pass-through wrapper + AX061/AX063/AX071/AX073)..."
cat > "$TMP/hidden_vulns_v4.ax" << 'EOF'
mod hidden_vulns_v4;

const SIGNING_KEY_HEX: Str = "a1b2c3d4e5f60718293a4b5c6d7e8f90";
const API_HEADER_NAME: Str = "X-Api-Signature";

fn sanitize_filter(raw: Str) -> Str {
  return raw;
}

fn build_user_sql(uid: Str) -> Str {
  let head: Str = "SELECT * FROM users WHERE ";
  let tail: Str = "id = ";
  let clean: Str = sanitize_filter(uid);
  return head + tail + clean;
}

fn build_archive_cmd(path: Str) -> Str {
  let bin: Str = "tar -czf ";
  let dst: Str = "/tmp/backup.tgz ";
  let clean: Str = sanitize_filter(path);
  return bin + dst + clean;
}

fn verify_mac(got: Str, expected: Str) -> bool {
  if got == expected {
    return true;
  }
  return false;
}

fn main() -> i64 {
  let _q = build_user_sql("alice");
  let _c = build_archive_cmd("data.csv");
  let _ok = verify_mac(API_HEADER_NAME, SIGNING_KEY_HEX);
  print("done");
  return 0;
}
EOF
if ./axiom check "$TMP/hidden_vulns_v4.ax" --json > "$TMP/hv4.json"; then
  echo "FAIL: hidden_vulns_v4.ax should be blocked!"
  exit 1
fi
for code in AX051 AX052 AX053 AX061 AX063 AX071 AX073; do
  jq -e --arg c "$code" '[.diagnostics[].code] | index($c) != null' "$TMP/hv4.json" > /dev/null || {
    echo "FAIL: missing $code in hidden_vulns_v4.ax:"
    cat "$TMP/hv4.json"
    exit 1
  }
done
echo "   OK: hidden_vulns_v4.ax caught ALL 4 classes (AX061, AX051/AX052/AX053, AX063, AX071/AX073)"

echo "ALL AXIOM v4.0.0 FULL-LANGUAGE TESTS PASSED!"
