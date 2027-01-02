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

# 8. Security gate (120 rules) on all std/ui*.ax + std/fs.ax + examples/axfm_gui.ax & strict W^X execution
ALL_OK=1
for f in std/ui*.ax std/fs.ax examples/axfm_gui.ax; do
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
# Verify real Linux AArch64 syscalls: openat(56), close(57), getdents64(61), read(63), write(64), newfstatat(79), munmap(215), mmap(222), exit(93)
for op in (0xd2800708, 0xd2800728, 0xd28007a8, 0xd28007e8, 0xd2800808, 0xd28009e8, 0xd2801ae8, 0xd2801bc8, 0xd2800ba8, 0xd4000001):
    assert op in words, f"missing AArch64 opcode 0x{op:08x}"
print(f"OK:{len(b)}")
PY
)
LOAD_RWE=$(readelf -l "$TMP/axfm_gui" | grep -A1 "LOAD" | grep -c "R E" || true)
PIPE_OK=$(python3 - "$TMP/axfm_gui" << 'PY'
import subprocess, hashlib, struct, sys
# Default 480x800 compatibility + tap/hex/theme
r = subprocess.run([sys.argv[1]], input=b"T 100 240\nT 420 122\nT 360 28\nQ\n", capture_output=True, timeout=10)
assert r.returncode == 0 and len(r.stdout) == 4 * 1536000
frames = [r.stdout[i*1536000:(i+1)*1536000] for i in range(4)]
assert len(set(hashlib.sha256(f).hexdigest() for f in frames)) == 4
assert struct.unpack_from("<I", frames[0], (700*480+4)*4)[0] == 0xff0d1117
assert struct.unpack_from("<I", frames[3], (700*480+4)*4)[0] == 0xfff6f8fa
# Dynamic native resolution 1080x2400 + --root + drag M
r2 = subprocess.run([sys.argv[1], "--fb", "1080", "2400", "--root", "."], input=b"T 200 600\nM 200 400\nU\nQ\n", capture_output=True, timeout=15)
sz = 1080 * 2400 * 4
assert r2.returncode == 0 and len(r2.stdout) == 3 * sz
print("OK")
PY
)
if [ "$ALL_OK" = "1" ] && [ "$PIPE_OK" = "OK" ] && [[ "$A64_OK" == OK:* ]] && [ "$LOAD_RWE" -ge 1 ]; then
  ok "All 7 std/ui*.ax + std/fs.ax + axfm_gui.ax pass 120 checks, 480x800 & 1080x2400 live-FS + ARM64 ($A64_OK)"
else
  fail "Security gate / axfm_gui.ax check failed (ALL_OK=$ALL_OK, PIPE_OK=$PIPE_OK, A64_OK=$A64_OK, LOAD_RWE=$LOAD_RWE)"
fi

# 9. ARM64 ET_DYN shared library (--target arm64 --shared): W^X, 0x10000 align, .dynsym & SysV .hash
PATH=/nonexistent ./axiom build examples/axfm_gui.ax -o "$TMP/libaxfm.so" --target arm64 --shared --codeinfo "$TMP/so.md" > /dev/null
SO_OK=$(python3 - "$TMP/libaxfm.so" << 'PY'
import re, struct, subprocess, sys
path = sys.argv[1]
b = open(path, "rb").read()
hdr = subprocess.check_output(["readelf", "-h", path], text=True)
ph = subprocess.check_output(["readelf", "-lW", path], text=True)
ds = subprocess.check_output(["readelf", "--dyn-syms", path], text=True)
assert "DYN (Shared object file)" in hdr, "not ET_DYN"
assert "AArch64" in hdr, "not EM_AARCH64"
assert "RWE" not in ph, "forbidden RWE segment!"
assert re.search(r"LOAD\s+.*R E\s+0x10000", ph), f"missing 0x10000-aligned R E segment:\n{ph}"
assert re.search(r"LOAD\s+.*RW\s+0x10000", ph), f"missing 0x10000-aligned RW segment:\n{ph}"
for sym in ("ax_fb_init", "ax_fb_touch", "ax_fb_render"):
    assert sym in ds, f"missing exported symbol {sym}"
# Verify SysV .hash table resolves every exported symbol
def elf_hash(name):
    h = 0
    for ch in name.encode():
        h = ((h << 4) + ch) & 0xffffffff
        g = h & 0xf0000000
        if g: h ^= g >> 24
        h &= (~g) & 0xffffffff
    return h
nbucket, nchain = struct.unpack_from("<II", b, 0x400)
buckets = struct.unpack_from(f"<{nbucket}I", b, 0x408)
chains = struct.unpack_from(f"<{nchain}I", b, 0x408 + nbucket*4)
for sym in ("ax_fb_init", "ax_fb_touch", "ax_fb_render", "_start"):
    idx = buckets[elf_hash(sym) % nbucket]
    found = False
    while idx != 0:
        st_name = struct.unpack_from("<I", b, 0x200 + idx*24)[0]
        end = b.index(b"\0", 0x300 + st_name)
        if b[0x300 + st_name:end].decode() == sym:
            found = True
            break
        idx = chains[idx]
    assert found, f"SysV .hash lookup failed for {sym}"
print(f"OK:{len(b)}")
PY
)
if [[ "$SO_OK" == OK:* ]]; then
  ok "ARM64 ET_DYN libaxfm.so ($SO_OK, strict R E / RW W^X, 0x10000 align, ax_fb_* in .dynsym + SysV .hash)"
else
  fail "ARM64 ET_DYN check failed: $SO_OK"
fi

# 10. Custom user shared libraries (examples/custom_lib.ax -> x86-64 live ctypes + ARM64 ET_DYN)
./axiom check examples/custom_lib.ax --json | jq -e '.ok == true and .errors == 0' > /dev/null
PATH=/nonexistent ./axiom build examples/custom_lib.ax --shared -o "$TMP/libcustom.so" --codeinfo "$TMP/cl_x64.md" > /dev/null
PATH=/nonexistent ./axiom build examples/custom_lib.ax --target arm64 --shared -o "$TMP/libcustom_a64.so" --codeinfo "$TMP/cl_a64.md" > /dev/null
CUST_OK=$(python3 - "$TMP/libcustom.so" "$TMP/libcustom_a64.so" << 'PY'
import ctypes, re, subprocess, sys
x64_path, a64_path = sys.argv[1], sys.argv[2]
# Verify ARM64 custom library headers & exports
hdr = subprocess.check_output(["readelf", "-h", a64_path], text=True)
ph  = subprocess.check_output(["readelf", "-lW", a64_path], text=True)
ds  = subprocess.check_output(["readelf", "--dyn-syms", a64_path], text=True)
assert "DYN (Shared object file)" in hdr and "AArch64" in hdr
assert "RWE" not in ph
assert re.search(r"LOAD\s+.*R E\s+0x10000", ph)
assert re.search(r"LOAD\s+.*RW\s+0x10000", ph)
for s in ("ax_add", "ax_mul_add", "ax_scaled_sq", "ax_max2", "ax_mix"):
    assert s in ds, f"missing {s} in ARM64 custom .so"
# Live dlopen() + call every function in x86-64 custom library via ctypes!
lib = ctypes.CDLL(x64_path)
for nm in ("ax_add", "ax_mul_add", "ax_scaled_sq", "ax_max2", "ax_mix"):
    getattr(lib, nm).restype = ctypes.c_int64
lib.ax_add.argtypes = [ctypes.c_int64, ctypes.c_int64]
lib.ax_mul_add.argtypes = [ctypes.c_int64, ctypes.c_int64, ctypes.c_int64]
lib.ax_scaled_sq.argtypes = [ctypes.c_int64]
lib.ax_max2.argtypes = [ctypes.c_int64, ctypes.c_int64]
lib.ax_mix.argtypes = [ctypes.c_int64, ctypes.c_int64, ctypes.c_int64]
assert lib.ax_add(19, 23) == 42
assert lib.ax_mul_add(6, 7, 100) == 142
assert lib.ax_scaled_sq(9) == 810
assert lib.ax_max2(12, 55) == 55
assert lib.ax_max2(99, 17) == 99
assert lib.ax_mix(10, 20, 5) == ((10 + 20) * 5) % 97
print("OK")
PY
)
if [ "$CUST_OK" = "OK" ]; then
  ok "Custom user shared libs (examples/custom_lib.ax -> x86-64 live ctypes 6/6 calls + ARM64 ET_DYN 5 exports)"
else
  fail "Custom user shared library check failed: $CUST_OK"
fi

# 11. User extensibility: new-lib, new-feature, security-gated add (vendor/ + FNV-1a lock), use resolution
EXT_DIR="$TMP/ext_ws"
mkdir -p "$EXT_DIR"
AXIOM_ABS="$(pwd)/axiom"
EXT_OK=$(
  cd "$EXT_DIR"
  "$AXIOM_ABS" init > /dev/null
  "$AXIOM_ABS" new-lib audio_dsp > /dev/null
  "$AXIOM_ABS" new-feature sensors > /dev/null
  "$AXIOM_ABS" check audio_dsp/lib.ax --json | jq -e '.ok == true and .errors == 0' > /dev/null
  "$AXIOM_ABS" check features/sensors.ax --json | jq -e '.ok == true and .errors == 0' > /dev/null
  "$AXIOM_ABS" add audio_dsp audio_dsp/lib.ax > /dev/null
  test -f vendor/audio_dsp.ax
  grep -q 'audio_dsp = { path = "vendor/audio_dsp.ax" }' axiom.toml
  grep -q 'fnv64 = "0x' axiom.lock
  # Security gate must refuse unsafe dependency
  printf 'mod evil;\nfn main() -> i64 { eval("bad"); return 0; }\n' > evil.ax
  if "$AXIOM_ABS" add evil_dep evil.ax > /dev/null 2>&1; then
    echo "FAIL_EVIL_ALLOWED"; exit 0
  fi
  test ! -f vendor/evil_dep.ax
  # Verify use resolution pulls from vendor/ and features/
  cat > app.ax << 'EOF'
mod app;
use audio_dsp;
use sensors;
fn main() -> i64 eff [pure] {
  return audio_dsp_add(sensors_enabled(), audio_dsp_version());
}
EOF
  "$AXIOM_ABS" check app.ax --json | jq -e '.ok == true and .errors == 0' > /dev/null
  # Compile scaffolded custom library to .so and call via ctypes
  PATH=/nonexistent "$AXIOM_ABS" build audio_dsp/lib.ax --shared -o libaudio_dsp.so --codeinfo ad.md > /dev/null
  python3 - << 'PY'
import ctypes
lib = ctypes.CDLL("./libaudio_dsp.so")
lib.audio_dsp_version.restype = ctypes.c_int64
lib.audio_dsp_add.argtypes = [ctypes.c_int64, ctypes.c_int64]
lib.audio_dsp_add.restype = ctypes.c_int64
lib.audio_dsp_transform.argtypes = [ctypes.c_int64]
lib.audio_dsp_transform.restype = ctypes.c_int64
assert lib.audio_dsp_version() == 1
assert lib.audio_dsp_add(20, 22) == 42
assert lib.audio_dsp_transform(5) == 11
print("OK")
PY
)
if [ "$EXT_OK" = "OK" ]; then
  ok "User extensibility (new-lib, new-feature, security-gated add/vendor/lock, use resolution, live .so)"
else
  fail "User extensibility check failed: $EXT_OK"
fi

# 12. Folder double-tap regression (--fb 1080 2400 --root /tmp/test_dir): valid, empty & unreadable dirs, NO SIGSEGV
DT_OK=$(python3 - "$TMP/axfm_gui" << 'PY'
import os, shutil, stat, subprocess, sys, tempfile
bin_path = sys.argv[1]
base = tempfile.mkdtemp(prefix="axfm_dt_")
sz = 1080 * 2400 * 4
unreadable = None
try:
    # Deterministically test each dir type as row 0 (scale=3: list_y=408, row_h=144 -> row 0 y=480, BACK x=348 y=84)
    # (a) Valid non-empty subdir
    r_valid = os.path.join(base, "r_valid")
    sub = os.path.join(r_valid, "sub")
    os.makedirs(sub)
    open(os.path.join(sub, "hello.txt"), "w").write("hello from subdir\n")
    p1 = subprocess.run([bin_path, "--fb", "1080", "2400", "--root", r_valid],
                        input=b"T 200 480\nT 200 480\nT 348 84\nQ\n",
                        capture_output=True, timeout=30)
    assert p1.returncode == 0, f"valid subdir double-tap crashed: rc={p1.returncode}"
    assert len(p1.stdout) == 4 * sz, f"valid subdir frame bytes={len(p1.stdout)}, want {4*sz}"

    # (b) Empty subdir
    r_empty = os.path.join(base, "r_empty")
    os.makedirs(os.path.join(r_empty, "empty_dir"))
    p2 = subprocess.run([bin_path, "--fb", "1080", "2400", "--root", r_empty],
                        input=b"T 200 480\nT 200 480\nT 348 84\nQ\n",
                        capture_output=True, timeout=30)
    assert p2.returncode == 0, f"empty subdir double-tap crashed: rc={p2.returncode}"
    assert len(p2.stdout) == 4 * sz, f"empty subdir frame bytes={len(p2.stdout)}, want {4*sz}"

    # (c) Unreadable subdir (chmod 000) — must NOT SIGSEGV (exit 139) and must roll back cleanly
    r_unr = os.path.join(base, "r_unr")
    unreadable = os.path.join(r_unr, "no_perm")
    os.makedirs(unreadable)
    os.chmod(unreadable, 0)
    p3 = subprocess.run([bin_path, "--fb", "1080", "2400", "--root", r_unr],
                        input=b"T 200 480\nT 200 480\nT 348 84\nQ\n",
                        capture_output=True, timeout=30)
    assert p3.returncode == 0, f"unreadable subdir double-tap crashed: rc={p3.returncode}"
    assert len(p3.stdout) == 4 * sz, f"unreadable subdir frame bytes={len(p3.stdout)}, want {4*sz}"

    # (d) Combined single-root check (/tmp/test_dir style with all three entries)
    r_all = os.path.join(base, "r_all")
    os.makedirs(os.path.join(r_all, "valid", "nested"))
    os.makedirs(os.path.join(r_all, "empty"))
    p4 = subprocess.run([bin_path, "--fb", "1080", "2400", "--root", r_all],
                        input=b"T 200 480\nT 200 480\nT 348 84\nT 200 624\nT 200 624\nT 348 84\nQ\n",
                        capture_output=True, timeout=30)
    assert p4.returncode == 0, f"combined root double-tap crashed: rc={p4.returncode}"
    assert len(p4.stdout) == 7 * sz, f"combined frame bytes={len(p4.stdout)}, want {7*sz}"
    print("OK")
finally:
    if unreadable and os.path.exists(unreadable):
        os.chmod(unreadable, stat.S_IRWXU)
    shutil.rmtree(base, ignore_errors=True)
PY
)
if [ "$DT_OK" = "OK" ]; then
  ok "Folder double-tap regression at 1080x2400 (valid, empty, chmod-000 unreadable dir -> exit 0, exact frame bytes)"
else
  fail "Folder double-tap regression failed: $DT_OK"
fi

# 13. 16-app Android ARM64 ET_DYN suite (apps/, including Axiom Store)
SUITE_OK=$(python3 - << 'PY'
import json, re, subprocess
from pathlib import Path
apps_dir = Path("apps")
suite = [
    "ax_calendar", "ax_calls_mgr", "ax_call_client", "ax_browser",
    "ax_notes", "ax_calc", "ax_clock", "ax_tasks", "ax_contacts",
    "ax_messages", "ax_recorder", "ax_gallery", "ax_term", "ax_vault", "ax_qr", "ax_store",
]
for app in suite:
    lib_ax = apps_dir / app / "lib.ax"
    so = apps_dir / "dist" / f"lib{app}_a64.so"
    doc = apps_dir / app / "CODEINFO.md"
    assert lib_ax.is_file() and doc.is_file() and so.is_file(), f"missing artifact for {app}"
    chk = json.loads(subprocess.check_output(["./axiom", "check", str(lib_ax), "--strict", "--json"], text=True))
    assert chk.get("ok") is True and chk.get("errors") == 0 and chk.get("warnings", 0) == 0, f"{app}: {chk}"
    hdr = subprocess.check_output(["readelf", "-h", str(so)], text=True)
    ph = subprocess.check_output(["readelf", "-lW", str(so)], text=True)
    ds = subprocess.check_output(["readelf", "-W", "--dyn-syms", str(so)], text=True)
    assert "DYN (Shared object file)" in hdr and "AArch64" in hdr
    assert "RWE" not in ph
    assert re.search(r"LOAD\s+.*R E\s+0x10000", ph) and re.search(r"LOAD\s+.*RW\s+0x10000", ph)
    for suf in ("version", "feature_id", "dispatch", "scale"):
        assert f"{app}_{suf}" in ds, f"missing {app}_{suf} in {so}"
print("OK")
PY
)
if [ "$SUITE_OK" = "OK" ]; then
  ok "Android ARM64 ET_DYN suite (16/16 apps incl. ax_store: strict 0e/0w, CODEINFO.md, W^X 0x10000, wide .dynsym)"
else
  fail "Android ARM64 ET_DYN suite failed: $SUITE_OK"
fi

echo "=== v8.0.0 Summary: $PASS passed, $FAIL failed ==="
test "$FAIL" -eq 0
