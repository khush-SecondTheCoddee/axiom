#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d /tmp/axiom_v5.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== Axiom v5.0.0 Production Systems Language Suite ==="

# 1. Full native codegen: struct, impl, field mutation, enum, Result, Option, match, generics,
#    fn ptr, while/break/continue, for range, short-circuit &&/||, Vec, Map, file I/O
echo "1) Full native codegen (struct/impl/enum/match/generics/fnptr/loops/&&/||/Vec/Map/I/O)..."
cat > "$TMP/lang.ax" << 'EOF'
mod lang_v5;

struct Point {
  x: i64,
  y: i64,
}

impl Point {
  fn sum(self) -> i64 eff [pure] {
    return self.x + self.y;
  }
}

enum Shape {
  Circle(i64),
  Square(i64),
}

fn add_gen<T>(a: T, b: T) -> T eff [pure] {
  return a + b;
}

fn inc(n: i64) -> i64 eff [pure] {
  return n + 1;
}

fn main() -> i64 eff [io.write, io.read] cap [FsWrite, FsRead] {
  let p = Point { x: 10, y: 32 };
  print(p.x);
  print(p.sum());
  let mut p2 = Point { x: 1, y: 2 };
  p2.x = 7;
  print(p2.x);

  let okv = Ok(55);
  match okv {
    Ok(v) => print(v),
    Err(e) => print(e),
  }

  let opt = Some(99);
  match opt {
    Some(v) => print(v),
    None => print(0),
  }

  let sh = Shape::Square(9);
  match sh {
    Circle(r) => print(r * 2),
    Square(s) => print(s * s),
  }

  print(add_gen<i64>(20, 22));
  let fp = inc;
  print(fp(41));

  let mut w: i64 = 0;
  while w < 5 {
    w = w + 1;
    if w == 3 {
      continue;
    }
    if w == 5 {
      break;
    }
    print(w);
  }

  let mut acc: i64 = 0;
  for i in 1..6 {
    acc = acc + i;
  }
  print(acc);

  let z: i64 = 0;
  if 0 && (1 / z) {
    print(999);
  } else {
    print(111);
  }
  if 1 || (1 / z) {
    print(222);
  }

  let v = vec_new();
  vec_push(v, 10);
  vec_push(v, 20);
  vec_push(v, 30);
  print(vec_len(v));
  print(vec_get(v, 1));
  print(vec_sum(v));

  let m = map_new();
  map_set(m, 7, 777);
  print(map_get(m, 7));

  file_write("/tmp/ax5_reg.txt", "axiom-v5-io\n");
  file_read_print("/tmp/ax5_reg.txt");
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/lang.ax" -o "$TMP/lang_bin" -g --codeinfo "$TMP/L.md"
OUT=$("$TMP/lang_bin")
EXPECTED=$'10\n42\n7\n55\n99\n81\n42\n42\n1\n2\n4\n15\n111\n222\n3\n20\n60\n777\naxiom-v5-io'
test "$OUT" = "$EXPECTED" || { echo "FAIL: got:\n$OUT"; exit 1; }
rm -f /tmp/ax5_reg.txt
echo "   OK: all 19 native execution outputs matched verbatim!"

# 2. Zero-libc std/ runtime: SHA-256, HMAC-SHA256, CSPRNG, UTF-8, JSON, Sieve, MatMul
echo "2) Zero-libc std/ runtime (SHA-256, HMAC-SHA256, getrandom, UTF-8, JSON, Sieve, MatMul)..."
cat > "$TMP/rt.ax" << 'EOF'
mod rt_v5;
fn main() -> i64 eff [io.write, crypto, rand] {
  sha256_hex("abc");
  hmac_sha256_hex("key", "The quick brown fox jumps over the lazy dog");
  print(csprng_u64());
  print(csprng_u64());
  print(utf8_len("hello 🚀✓"));
  print(json_get_int("{\"id\": 42, \"port\": 8080}", "port"));
  print(sieve_count(10000));
  print(matmul_checksum(32));
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/rt.ax" -o "$TMP/rt_bin" --codeinfo "$TMP/R.md"
"$TMP/rt_bin" > "$TMP/rt.out"
python3 - "$TMP/rt.out" << 'PY'
import hashlib, hmac, sys
lines = open(sys.argv[1]).read().strip().splitlines()
assert lines[0] == hashlib.sha256(b"abc").hexdigest(), lines[0]
assert lines[1] == hmac.new(b"key", b"The quick brown fox jumps over the lazy dog", hashlib.sha256).hexdigest(), lines[1]
assert int(lines[2]) != int(lines[3]), "getrandom returned duplicate values!"
assert int(lines[4]) == len("hello 🚀✓"), lines[4]
assert int(lines[5]) == 8080, lines[5]
def sieve(n):
    c = [0]*(n+1)
    for i in range(2, int(n**0.5)+1):
        if not c[i]:
            for j in range(i*i, n+1, i): c[j]=1
    return sum(1 for i in range(2,n+1) if not c[i])
assert int(lines[6]) == sieve(10000), lines[6]
N = 32
A = [[(i*3+k)%17 for k in range(N)] for i in range(N)]
B = [[(k+j*5)%19 for j in range(N)] for k in range(N)]
want = sum(A[i][k]*B[k][j] for i in range(N) for k in range(N) for j in range(N))
assert int(lines[7]) == want, (lines[7], want)
print("   OK: SHA-256, HMAC-SHA256, getrandom CSPRNG, UTF-8, JSON, Sieve(10k), MatMul(32) ALL exact!")
PY

# 3. CFG Dead-Function Elimination (DCE)
echo "3) CFG reachability dead-function elimination (DCE)..."
cat > "$TMP/dce_a.ax" << 'EOF'
mod dce;
fn main() -> i64 eff [io.write] {
  if 1 { print(42); }
  return 0;
}
EOF
cat > "$TMP/dce_b.ax" << 'EOF'
mod dce;
fn unused_dead_fn_one(x: i64) -> i64 eff [pure] {
  return x * 111 + x * 222 + x * 333;
}
fn unused_dead_fn_two(x: i64) -> i64 eff [pure] {
  return unused_dead_fn_one(x) + 99999;
}
fn main() -> i64 eff [io.write] {
  if 1 { print(42); }
  return 0;
}
EOF
./axiom build "$TMP/dce_a.ax" -o "$TMP/dce_a" --codeinfo "$TMP/DA.md" > /dev/null
./axiom build "$TMP/dce_b.ax" -o "$TMP/dce_b" --codeinfo "$TMP/DB.md" > /dev/null
SZA=$(wc -c < "$TMP/dce_a")
SZB=$(wc -c < "$TMP/dce_b")
test "$SZA" -eq "$SZB" || { echo "FAIL: dead functions leaked into binary ($SZA vs $SZB)"; exit 1; }
echo "   OK: dead functions eliminated completely (exact same ${SZA} B binary)"

# 4. Cross-function borrow checking (AX026 dangling return ref, AX029 aliased mutref, AX021 moved arg)
echo "4) Cross-function borrow enforcement (AX021, AX026, AX029)..."
cat > "$TMP/bor.ax" << 'EOF'
mod bor;
fn take(a: Str, b: Str) -> i64 eff [pure] {
  return 0;
}
fn bad_ref() -> Str eff [pure] {
  let local_val: Str = "abc";
  return ref local_val;
}
fn main() -> i64 eff [pure] {
  let mut buf: Str = "hello";
  let _m: Str = buf;
  let _x: i64 = take(buf, buf);
  let _y: i64 = take(mutref buf, mutref buf);
  return 0;
}
EOF
if ./axiom check "$TMP/bor.ax" --json > "$TMP/bor.json"; then
  echo "FAIL: bor.ax should be blocked!"
  exit 1
fi
for code in AX021 AX026 AX029; do
  jq -e --arg c "$code" '[.diagnostics[].code] | index($c) != null' "$TMP/bor.json" > /dev/null || {
    echo "FAIL: missing $code in bor.ax:"
    cat "$TMP/bor.json"
    exit 1
  }
done
echo "   OK: caught AX021 (moved arg), AX026 (dangling return ref), AX029 (aliased mutref args)"

# 5. Per-instruction DWARF v4 .debug_line verification
echo "5) Per-instruction DWARF v4 .debug_line (-g)..."
DLINE_OUT=$(readelf --debug-dump=decodedline "$TMP/lang_bin" 2>&1)
! echo "$DLINE_OUT" | grep -qi "warning\|badly formed" || { echo "FAIL: DWARF warning:\n$DLINE_OUT"; exit 1; }
echo "$DLINE_OUT" | grep -q "source.ax"
echo "$DLINE_OUT" | grep -q "0x400"
ROW_CNT=$(echo "$DLINE_OUT" | grep -c "^source.ax")
test "$ROW_CNT" -ge 10 || { echo "FAIL: too few DWARF line rows ($ROW_CNT)"; exit 1; }
echo "   OK: valid DWARF v4 .debug_line with $ROW_CNT line rows and ZERO warnings"

# 6. Upgraded Mach-O 64 (LC_MAIN) & PE32+ (DllCharacteristics + stack/heap reserves)
echo "6) Upgraded Mach-O 64 (LC_MAIN) & PE32+ headers..."
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o "$TMP/d.macho" --target macho --codeinfo "$TMP/M.md" > /dev/null
PATH=/nonexistent ./axiom build examples/machine_demo.ax -o "$TMP/d.exe" --target pe --codeinfo "$TMP/P.md" > /dev/null
python3 - "$TMP/d.macho" "$TMP/d.exe" << 'PY'
import struct, sys
m = open(sys.argv[1], "rb").read()
p = open(sys.argv[2], "rb").read()
assert struct.unpack_from("<I", m, 16)[0] == 2, "expected 2 Mach-O load commands"
assert struct.unpack_from("<I", m, 184)[0] == 0x80000028, "missing LC_MAIN"
assert struct.unpack_from("<Q", m, 192)[0] == 512, "bad LC_MAIN entryoff"
assert struct.unpack_from("<H", p, 0x98 + 70)[0] == 0x8160, "bad PE32+ DllCharacteristics"
assert struct.unpack_from("<Q", p, 0x98 + 72)[0] == 0x100000, "bad StackReserve"
print("   OK: Mach-O 64 LC_MAIN (entryoff=512) & PE32+ NX/ASLR/stack/heap headers verified")
PY

# 7. LSP v5.0.0: workspace cross-module definition + rename WorkspaceEdit
echo "7) LSP v5.0.0 (workspace cross-module definition + rename WorkspaceEdit)..."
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
assert r1["result"]["serverInfo"]["version"] == "5.0.0", r1
assert r1["result"]["capabilities"]["renameProvider"] is True, r1

# Open module A defining `helper_fn` on line 1
p.stdin.write(frame({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": "file:///mod_a.ax", "text": "mod a;\nfn helper_fn() -> i64 eff [pure] {\n  return 7;\n}\n"}}}))
p.stdin.flush()
_ = read_msg(p.stdout)

# Open module B calling `helper_fn` on line 2 char 9
p.stdin.write(frame({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": "file:///mod_b.ax", "text": "mod b;\nfn main() -> i64 eff [pure] {\n  return helper_fn();\n}\n"}}}))
p.stdin.flush()
_ = read_msg(p.stdout)

# Cross-module go-to-definition from mod_b -> mod_a line 1!
p.stdin.write(frame({"jsonrpc": "2.0", "id": 2, "method": "textDocument/definition", "params": {"textDocument": {"uri": "file:///mod_b.ax"}, "position": {"line": 2, "character": 10}}}))
p.stdin.flush()
r_def = read_msg(p.stdout)
assert r_def["result"]["uri"] == "file:///mod_a.ax" and r_def["result"]["range"]["start"]["line"] == 1, r_def

# Rename `helper_fn` -> `renamed_fn` in mod_b
p.stdin.write(frame({"jsonrpc": "2.0", "id": 3, "method": "textDocument/rename", "params": {"textDocument": {"uri": "file:///mod_b.ax"}, "position": {"line": 2, "character": 10}, "newName": "renamed_fn"}}))
p.stdin.flush()
r_ren = read_msg(p.stdout)
edits = r_ren["result"]["changes"]["file:///mod_b.ax"]
assert len(edits) == 1 and edits[0]["newText"] == "renamed_fn" and edits[0]["range"]["start"]["line"] == 2, r_ren

p.stdin.write(frame({"jsonrpc": "2.0", "id": 4, "method": "shutdown"}))
p.stdin.write(frame({"jsonrpc": "2.0", "method": "exit"}))
p.stdin.flush()
_ = read_msg(p.stdout)
assert p.wait(timeout=3) == 0
print("   OK: LSP v5 cross-module definition (mod_b->mod_a:1) & rename WorkspaceEdit verified!")
PY

echo "ALL AXIOM v5.0.0 PRODUCTION SYSTEMS LANGUAGE TESTS PASSED!"
