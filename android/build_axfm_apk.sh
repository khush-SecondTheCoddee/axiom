#!/usr/bin/env bash
set -euo pipefail

# Builds signed, zipaligned AxiomFM.apk (dev.axiom.fm) with:
#   - lib/arm64-v8a/libaxfm.so     (zero-libc Axiom ET_DYN engine, 0x10000 aligned)
#   - lib/arm64-v8a/libaxfm_jni.so (NDK-compiled AndroidBitmap zero-copy JNI bridge)
#
# Requires Android SDK (build-tools, platforms) + Android NDK (ANDROID_NDK_HOME / ANDROID_NDK_LATEST_HOME).
# Output: android/dist/axfm.apk

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${ANDROID_HOME:-/opt/android-sdk}"
NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_LATEST_HOME:-$(ls -d "$SDK"/ndk/* 2>/dev/null | sort -V | tail -n1 || true)}}"
BT="${ANDROID_BUILD_TOOLS:-$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -n1)}"
PLATFORM_JAR="${ANDROID_JAR:-$(ls -d "$SDK"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -n1)}"
AAPT2="$BT/aapt2"
D8="$BT/d8"
ZIPALIGN="$BT/zipalign"
APKSIGNER="$BT/apksigner"
NDK_CLANG="${NDK}/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android28-clang"
OUT_DIR="$ROOT/android/dist"
WORK_DIR="$(mktemp -d /tmp/axiom_fm_apk.XXXXXX)"
KEYSTORE="${AXIOM_KEYSTORE:-$WORK_DIR/axiom-debug.keystore}"
trap 'rm -rf "$WORK_DIR"' EXIT

if [ -z "$NDK" ] || [ ! -x "$NDK_CLANG" ]; then
  echo "ERROR: Android NDK compiler not found ($NDK_CLANG). Set ANDROID_NDK_HOME." >&2
  exit 1
fi

mkdir -p "$OUT_DIR" "$WORK_DIR/lib/arm64-v8a" "$WORK_DIR/classes" "$WORK_DIR/dex" "$WORK_DIR/src"

if [ ! -f "$KEYSTORE" ]; then
  keytool -genkeypair -v \
    -keystore "$KEYSTORE" \
    -storepass android -keypass android \
    -alias axiomdebug -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Axiom, OU=Mobile, O=Axiom Lang, C=US" >/dev/null 2>&1
fi

# 1. Build zero-libc ARM64 ET_DYN libaxfm.so
LIBAXFM="$WORK_DIR/lib/arm64-v8a/libaxfm.so"
PATH=/nonexistent "$ROOT/axiom" build "$ROOT/examples/axfm_gui.ax" --target arm64 --shared -o "$LIBAXFM" >/dev/null
chmod 755 "$LIBAXFM"

# 2. Build NDK zero-copy JNI bridge libaxfm_jni.so
"$NDK_CLANG" -shared -fPIC -O2 \
  -I"$ROOT/ffi" \
  -Wl,-z,max-page-size=65536 \
  "$ROOT/ffi/ui_stub_android_jni.c" \
  -L"$WORK_DIR/lib/arm64-v8a" -laxfm \
  -ljnigraphics -landroid -llog \
  -o "$WORK_DIR/lib/arm64-v8a/libaxfm_jni.so"

# 3. Copy resources + manifest + launcher icon (uses generated PNG so launcher shows icon)
cp -r "$ROOT/android/res" "$WORK_DIR/res"
mkdir -p "$WORK_DIR/res/mipmap-xxhdpi"
python3 - "$WORK_DIR/res/mipmap-xxhdpi/ic_launcher.png" << 'PY'
import struct, sys, zlib
size = 144
bg, card, accent = (0x0d, 0x11, 0x17), (0x16, 0x1b, 0x22), (0x58, 0xa6, 0xff)
pat = ["11111","10000","10000","11110","10000","10000","10000"]
scale = 12
gw, gh = 5 * scale, 7 * scale
ox, oy = (size - gw) // 2, (size - gh) // 2
rows = []
for y in range(size):
    row = bytearray([0])
    for x in range(size):
        in_box = 10 <= x < size - 10 and 10 <= y < size - 10
        border = in_box and (x < 16 or x >= size - 16 or y < 16 or y >= size - 16)
        px = accent if border else (card if in_box else bg)
        if ox <= x < ox + gw and oy <= y < oy + gh:
            if pat[(y - oy) // scale][(x - ox) // scale] == "1":
                px = accent
        row.extend(px); row.append(0xff)
    rows.append(bytes(row))
def chunk(t, d):
    c = t + d
    return struct.pack(">I", len(d)) + c + struct.pack(">I", zlib.crc32(c) & 0xffffffff)
ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b""))
PY

python3 - "$ROOT/android/AndroidManifest.xml" "$WORK_DIR/AndroidManifest.xml" << 'PY'
import sys
txt = open(sys.argv[1]).read()
txt = txt.replace(
    'package="dev.axiom.fm">',
    'package="dev.axiom.fm"\n    android:versionCode="1"\n    android:versionName="8.0.0">\n\n    <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34" />',
)
txt = txt.replace(
    'android:label="@string/app_name"',
    'android:icon="@mipmap/ic_launcher"\n        android:label="@string/app_name"',
)
open(sys.argv[2], "w").write(txt)
PY

cp -r "$ROOT/android/src/." "$WORK_DIR/src/"

# 4. aapt2 compile & link
"$AAPT2" compile --dir "$WORK_DIR/res" -o "$WORK_DIR/res.zip"
"$AAPT2" link -I "$PLATFORM_JAR" --manifest "$WORK_DIR/AndroidManifest.xml" \
  --java "$WORK_DIR/src" -o "$WORK_DIR/unsigned.apk" "$WORK_DIR/res.zip"

# 5. javac -> d8
mapfile -t JAVA_FILES < <(find "$WORK_DIR/src" -name '*.java')
javac --release 11 -classpath "$PLATFORM_JAR" -d "$WORK_DIR/classes" "${JAVA_FILES[@]}"
mapfile -t CLASS_FILES < <(find "$WORK_DIR/classes" -name '*.class')
"$D8" --lib "$PLATFORM_JAR" --min-api 26 --output "$WORK_DIR/dex" "${CLASS_FILES[@]}"

# 6. Pack classes.dex + uncompressed arm64-v8a .so libs
cp "$WORK_DIR/dex/classes.dex" "$WORK_DIR/classes.dex"
(cd "$WORK_DIR" && zip -q -u unsigned.apk classes.dex && zip -q -u -0 -r unsigned.apk lib)

# 7. Align & sign
FINAL_APK="$OUT_DIR/axfm.apk"
"$ZIPALIGN" -p -f 4 "$WORK_DIR/unsigned.apk" "$WORK_DIR/aligned.apk"
"$APKSIGNER" sign \
  --ks "$KEYSTORE" --ks-pass pass:android \
  --key-pass pass:android --ks-key-alias axiomdebug \
  --out "$FINAL_APK" "$WORK_DIR/aligned.apk"

# 8. Verify
"$APKSIGNER" verify --verbose "$FINAL_APK" >/dev/null
"$AAPT2" dump badging "$FINAL_APK" | grep -q "name='dev.axiom.fm'"
"$AAPT2" dump badging "$FINAL_APK" | grep -q "arm64-v8a"
echo "[PASS] axfm.apk | dev.axiom.fm | $(stat -c%s "$FINAL_APK") B | NDK libaxfm_jni.so + zero-libc libaxfm.so verified"
