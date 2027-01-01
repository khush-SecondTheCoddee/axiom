#!/usr/bin/env bash
set -euo pipefail

PASS=0
FAIL=0
TMP=$(mktemp -d /tmp/axiom_v8.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

ok()   { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1"; FAIL=$((FAIL + 1)); }

echo "=== Axiom v8.0.0 Universal Zero-Libc GUI, AXUI v1 & FFI Bridge Suite ==="

# 1. Wayland LE wire test
cat > "$TMP/wl.ax" << 'EOF'
mod wl_test;
fn main() -> i64 eff [io.write] {
  print(ui_wayland_wire_test());
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/wl.ax" -o "$TMP/wl" --codeinfo "$TMP/wl.md" > /dev/null
if [ "$("$TMP/wl")" = "1" ]; then
  ok "Wayland LE wire framing (get_registry, shm::create_pool, xdg_wm_base::pong + clock_gettime)"
else
  fail "Wayland wire test failed"
fi

# 2. X11 LE wire test
cat > "$TMP/x11.ax" << 'EOF'
mod x11_test;
fn main() -> i64 eff [io.write] {
  print(ui_x11_wire_test());
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/x11.ax" -o "$TMP/x11" --codeinfo "$TMP/x11.md" > /dev/null
if [ "$("$TMP/x11")" = "1" ]; then
  ok "X11 LE wire framing (handshake, PutImage ZPixmap, MapWindow)"
else
  fail "X11 wire test failed"
fi

# 3. AXUI v1 loopback AF_UNIX socketpair test
cat > "$TMP/axui.ax" << 'EOF'
mod axui_test;
fn main() -> i64 eff [io.write, net] cap [Net] {
  print(ui_axui_loopback_test());
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/axui.ax" -o "$TMP/axui" --codeinfo "$TMP/axui.md" > /dev/null
if [ "$("$TMP/axui")" = "5" ]; then
  ok "AXUI v1 protocol round-trip over AF_UNIX socketpair (5/5 opcodes, seq 1..5, zero loss)"
else
  fail "AXUI v1 loopback test failed"
fi

# 4. Offscreen ARGB8888 Canvas + Clip + Alpha + 8x16 Bitmap Font + FNV-1a hash
cat > "$TMP/cv.ax" << 'EOF'
mod cv_test;
fn main() -> i64 eff [io.write] {
  print(ui_canvas_scene_test());
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/cv.ax" -o "$TMP/cv" --codeinfo "$TMP/cv.md" > /dev/null
if [ "$("$TMP/cv")" = "1" ]; then
  ok "ARGB8888 mmap Canvas (clip bounds, 50/50 alpha blend, 8x16 glyph, non-zero FNV-1a hash)"
else
  fail "Canvas renderer test failed"
fi

# 5. memfd_create(319) + ftruncate(77) + SCM_RIGHTS sendmsg(46)/recvmsg(47) + clock_gettime(228)
cat > "$TMP/shm.ax" << 'EOF'
mod shm_test;
fn main() -> i64 eff [io.write] {
  print(ui_memfd_shm_test());
  return 0;
}
EOF
PATH=/nonexistent ./axiom build "$TMP/shm.ax" -o "$TMP/shm" --codeinfo "$TMP/shm.md" > /dev/null
if [ "$("$TMP/shm")" = "1" ]; then
  ok "Raw Linux UI syscalls (memfd_create, ftruncate, SCM_RIGHTS sendmsg/recvmsg, clock_gettime)"
else
  fail "SHM / SCM_RIGHTS test failed"
fi

# 6. extern "C" UI bridge test (axiom build-obj -> ET_REL + 5-arg ax_surface_present via gcc)
cat > "$TMP/ui_host.c" << 'EOF'
#include <stdio.h>
#include "ffi/ui_bridge.h"

int64_t ax_surface_open(int64_t title_ptr, int64_t w, int64_t h) {
  (void)title_ptr;
  return (w == 800 && h == 600) ? 77 : 0;
}
int64_t ax_surface_poll(int64_t handle, int64_t ev_ptr) {
  (void)ev_ptr;
  return (handle == 77) ? 1 : -1;
}
int64_t ax_surface_present(int64_t handle, int64_t argb_ptr, int64_t w, int64_t h, int64_t stride) {
  (void)argb_ptr;
  if (handle == 77 && w == 800 && h == 600 && stride == 3200) return 10;
  return -1;
}
int64_t ax_surface_close(int64_t handle) {
  if (handle == 77) { printf("UI_FFI_OK\n"); return 0; }
  return 1;
}
EOF
cat > "$TMP/ffi_ui_test.ax" << 'EOF'
mod ffi_ui_test;
extern "C" fn ax_surface_open(title_ptr: i64, w: i64, h: i64) -> i64;
extern "C" fn ax_surface_poll(handle: i64, out_ev: i64) -> i64;
extern "C" fn ax_surface_present(handle: i64, argb_ptr: i64, w: i64, h: i64, stride: i64) -> i64;
extern "C" fn ax_surface_close(handle: i64) -> i64;
fn main() -> i64 eff [pure] {
  let h: i64 = ax_surface_open(0, 800, 600);
  let p: i64 = ax_surface_poll(h, 0);
  let r: i64 = ax_surface_present(h, 0, 800, 600, 3200);
  ax_surface_close(h);
  return 0;
}
EOF
./axiom build-obj "$TMP/ffi_ui_test.ax" -o "$TMP/ffi_ui_test.o"
readelf -h "$TMP/ffi_ui_test.o" | grep -q "REL (Relocatable file)"
readelf -r "$TMP/ffi_ui_test.o" | grep -q "R_X86_64_PLT32"
gcc -I. "$TMP/ffi_ui_test.o" "$TMP/ui_host.c" -o "$TMP/ffi_ui_bin" -no-pie
FFI_OUT=$("$TMP/ffi_ui_bin")
if [ "$FFI_OUT" = "UI_FFI_OK" ]; then
  ok "extern \"C\" UI bridge (ET_REL + 5-arg ax_surface_present linked with ffi/ui_bridge.h -> UI_FFI_OK)"
else
  fail "extern C UI bridge returned: $FFI_OUT"
fi

# 7. Reference C stubs compile cleanly (syntax check on Linux)
if gcc -Iffi -fsyntax-only ffi/ui_stub_linux_sdl.c ffi/ui_stub_win32.c ffi/ui_stub_android_jni.c; then
  ok "Reference C platform stubs (SDL2/mock, Win32, Android JNI) pass gcc -fsyntax-only"
else
  fail "Reference C stubs syntax check failed"
fi

# 8. Security gate (120 rules) on all std/ui*.ax + examples/axfm_gui.ax & strict W^X execution
ALL_OK=1
for f in std/ui*.ax examples/axfm_gui.ax; do
  if ! ./axiom check "$f" --json | jq -e '.ok == true and .errors == 0' > /dev/null; then
    echo "    SECURITY GATE FAIL on $f"
    ALL_OK=0
  fi
done
PATH=/nonexistent ./axiom build examples/axfm_gui.ax -o "$TMP/axfm_gui" --codeinfo "$TMP/axfm.md" > /dev/null
PATH=/nonexistent ./axiom build examples/axfm_gui.ax -o "$TMP/axfm_a64" --target arm64 --codeinfo "$TMP/axfm_a64.md" > /dev/null
file "$TMP/axfm_a64" | grep -q "ARM aarch64"
A64_OK=$(python3 - "$TMP/axfm_a64" << 'PY'
import struct, sys
b = open(sys.argv[1], "rb").read()
assert len(b) > 4096, f"ARM64 binary too small: {len(b)} bytes (expected >4KB)"
assert struct.unpack_from("<H", b, 18)[0] == 183, "not EM_AARCH64"
assert struct.unpack_from("<I", b, 68)[0] == 5, "PT_LOAD not strict R E (W^X)"
words = set(struct.unpack_from("<I", b, i)[0] for i in range(0x78, len(b) - 3, 4))
for op in (0xd28007e8, 0xd2800808, 0xd2801ae8, 0xd2801bc8, 0xd2800ba8, 0xd4000001):
    assert op in words, f"missing AArch64 opcode 0x{op:08x}"
print(f"OK:{len(b)}")
PY
)
LOAD_RWE=$(readelf -l "$TMP/axfm_gui" | grep -A1 "LOAD" | grep -c "R E" || true)
PIPE_OK=$(python3 - "$TMP/axfm_gui" << 'PY'
import subprocess, hashlib, struct, sys
r = subprocess.run([sys.argv[1]], input=b"T 100 240\nT 420 122\nT 360 28\nQ\n", capture_output=True, timeout=10)
assert r.returncode == 0 and len(r.stdout) == 4 * 1536000
frames = [r.stdout[i*1536000:(i+1)*1536000] for i in range(4)]
assert len(set(hashlib.sha256(f).hexdigest() for f in frames)) == 4
assert struct.unpack_from("<I", frames[0], (700*480+4)*4)[0] == 0xff0d1117
assert struct.unpack_from("<I", frames[3], (700*480+4)*4)[0] == 0xfff6f8fa
print("OK")
PY
)
if [ "$ALL_OK" = "1" ] && [ "$PIPE_OK" = "OK" ] && [[ "$A64_OK" == OK:* ]] && [ "$LOAD_RWE" -ge 1 ]; then
  ok "All 7 std/ui*.ax + axfm_gui.ax pass 120 checks, 4x1536000B pipe + touch + ARM64 ($A64_OK, real syscalls) + W^X"
else
  fail "Security gate / axfm_gui.ax check failed (ALL_OK=$ALL_OK, PIPE_OK=$PIPE_OK, A64_OK=$A64_OK, LOAD_RWE=$LOAD_RWE)"
fi

echo "=== v8.0.0 Summary: $PASS passed, $FAIL failed ==="
test "$FAIL" -eq 0
