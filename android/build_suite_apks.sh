#!/usr/bin/env bash
set -euo pipefail

# Builds all 15 signed, zipaligned ARM64 (arm64-v8a) APKs for the Axiom Android Suite.
# Zero C runtime inside any app or JNI bridge: each APK bundles:
#   - lib/arm64-v8a/lib<app>_a64.so  (zero-libc Axiom ET_DYN engine, 0x10000 aligned)
#   - lib/arm64-v8a/lib<app>_jni.so  (pure AArch64 AAPCS64 JNI trampoline, 0x10000 aligned)
#
# Output: android/dist/<app>.apk

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${ANDROID_HOME:-/opt/android-sdk}"
BT="${ANDROID_BUILD_TOOLS:-$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -n1)}"
PLATFORM_JAR="${ANDROID_JAR:-$(ls -d "$SDK"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -n1)}"
AAPT2="$BT/aapt2"
D8="$BT/d8"
ZIPALIGN="$BT/zipalign"
APKSIGNER="$BT/apksigner"
LLD="$BT/lld-bin/lld"
CLANG="${CLANG:-$(command -v clang)}"
OUT_DIR="$ROOT/android/dist"
WORK_DIR="$(mktemp -d /tmp/axiom_apks.XXXXXX)"
KEYSTORE="${AXIOM_KEYSTORE:-$WORK_DIR/axiom-debug.keystore}"
trap 'rm -rf "$WORK_DIR"' EXIT

for tool in "$AAPT2" "$D8" "$ZIPALIGN" "$APKSIGNER" "$LLD" "$CLANG" "$PLATFORM_JAR" javac keytool python3 zip; do
  if [ ! -e "$tool" ] && ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: missing required tool: $tool" >&2
    exit 1
  fi
done

mkdir -p "$OUT_DIR"

# Generate signing keystore if caller didn't supply one
if [ ! -f "$KEYSTORE" ]; then
  keytool -genkeypair -v \
    -keystore "$KEYSTORE" \
    -storepass android -keypass android \
    -alias axiomdebug -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Axiom, OU=Mobile, O=Axiom Lang, C=US" >/dev/null 2>&1
fi

# Symlink lld -> ld.lld so generic lld driver invokes ELF linker mode
LD_LLD="$WORK_DIR/ld.lld"
ln -sf "$LLD" "$LD_LLD"

python3 - "$ROOT" "$OUT_DIR" "$WORK_DIR" "$AAPT2" "$D8" "$ZIPALIGN" "$APKSIGNER" "$LD_LLD" "$CLANG" "$PLATFORM_JAR" "$KEYSTORE" << 'PY'
import os, re, shutil, struct, subprocess, sys, zlib
from pathlib import Path

(root_s, out_s, work_s, aapt2, d8, zipalign, apksigner,
 ld_lld, clang, android_jar, keystore) = sys.argv[1:]
ROOT = Path(root_s)
OUT = Path(out_s)
WORK = Path(work_s)

# (lib_name, pkg_suffix, display_name, feature_name, feature_id, accent_rgb, glyph_letter)
APPS = [
    ("ax_calendar",    "calendar",   "Axiom Calendar",   "calendar_sync",    100, (0x58, 0xa6, 0xff), "C"),
    ("ax_calls_mgr",   "callsmgr",   "Axiom Calls",      "wa_notifications", 101, (0x3f, 0xb9, 0x50), "M"),
    ("ax_call_client", "callclient", "Axiom VoIP",       "audio_voip",       102, (0x2e, 0xa0, 0x43), "V"),
    ("ax_browser",     "browser",    "Axiom Browser",    "http_client",      103, (0x38, 0xbd, 0xf8), "B"),
    ("ax_notes",       "notes",      "Axiom Notes",      "local_vault",      200, (0xf5, 0x9e, 0x0b), "N"),
    ("ax_calc",        "calc",       "Axiom Calc",       "math_expr",        201, (0xa7, 0x8b, 0xfa), "="),
    ("ax_clock",       "clock",      "Axiom Clock",      "alarm_timer",      202, (0x60, 0xa5, 0xfa), "T"),
    ("ax_tasks",       "tasks",      "Axiom Tasks",      "task_store",       203, (0x34, 0xd3, 0x99), "K"),
    ("ax_contacts",    "contacts",   "Axiom Contacts",   "vcard_sync",       204, (0xf4, 0x72, 0xb6), "P"),
    ("ax_messages",    "messages",   "Axiom Messages",   "sms_bridge",       205, (0x22, 0xd3, 0xee), "S"),
    ("ax_recorder",    "recorder",   "Axiom Recorder",   "pcm_capture",      206, (0xf8, 0x71, 0x71), "R"),
    ("ax_gallery",     "gallery",    "Axiom Gallery",    "thumb_cache",      207, (0xc0, 0x84, 0xfc), "G"),
    ("ax_term",        "term",       "Axiom Term",       "pty_bridge",       208, (0x4a, 0xde, 0x80), ">"),
    ("ax_vault",       "vault",      "Axiom Vault",      "encrypted_kv",     209, (0xfb, 0xbf, 0x24), "L"),
    ("ax_qr",          "qr",         "Axiom QR",         "qr_decode",        210, (0x94, 0xa3, 0xb8), "Q"),
]

# Simple 5x7 pixel font for crisp generated launcher icons
FONT = {
    "C": ["01110","10001","10000","10000","10000","10001","01110"],
    "M": ["10001","11011","10101","10101","10001","10001","10001"],
    "V": ["10001","10001","10001","10001","10001","01010","00100"],
    "B": ["11110","10001","10001","11110","10001","10001","11110"],
    "N": ["10001","11001","10101","10011","10001","10001","10001"],
    "=": ["00000","11111","00000","00000","11111","00000","00000"],
    "T": ["11111","00100","00100","00100","00100","00100","00100"],
    "K": ["10001","10010","10100","11000","10100","10010","10001"],
    "P": ["11110","10001","10001","11110","10000","10000","10000"],
    "S": ["01111","10000","10000","01110","00001","00001","11110"],
    "R": ["11110","10001","10001","11110","10100","10010","10001"],
    "G": ["01110","10001","10000","10111","10001","10001","01110"],
    ">": ["10000","01000","00100","00010","00100","01000","10000"],
    "L": ["10000","10000","10000","10000","10000","10000","11111"],
    "Q": ["01110","10001","10001","10001","10101","10010","01101"],
}

def write_icon_png(path: Path, accent, glyph: str, size: int = 144):
    bg = (0x0d, 0x11, 0x17)
    card = (0x16, 0x1b, 0x22)
    rows = []
    pat = FONT[glyph]
    scale = 12
    gw, gh = 5 * scale, 7 * scale
    ox, oy = (size - gw) // 2, (size - gh) // 2
    for y in range(size):
        row = bytearray([0])  # filter type 0
        for x in range(size):
            # Rounded square border
            in_box = 10 <= x < size - 10 and 10 <= y < size - 10
            on_border = in_box and (x < 16 or x >= size - 16 or y < 16 or y >= size - 16)
            px = bg
            if on_border:
                px = accent
            elif in_box:
                px = card
            if ox <= x < ox + gw and oy <= y < oy + gh:
                gx = (x - ox) // scale
                gy = (y - oy) // scale
                if pat[gy][gx] == "1":
                    px = accent
            row.extend(px)
            row.append(0xff)
        rows.append(bytes(row))
    raw = b"".join(rows)
    def chunk(ctype: bytes, data: bytes) -> bytes:
        c = ctype + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)

def run(cmd, cwd=None):
    r = subprocess.run(cmd, cwd=str(cwd) if cwd else None, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"FAILED ({r.returncode}): {' '.join(map(str, cmd))}\nSTDOUT:\n{r.stdout}\nSTDERR:\n{r.stderr}")
    return r.stdout

for idx, (lib, pkg_suf, title, feat, fid, accent, glyph) in enumerate(APPS, start=1):
    pkg = f"dev.axiom.{pkg_suf}"
    hex_accent = f"#{accent[0]:02x}{accent[1]:02x}{accent[2]:02x}"
    so_src = ROOT / "apps" / "dist" / f"lib{lib}_a64.so"
    assert so_src.is_file(), f"Missing {so_src} (run ./apps/build_all.sh first)"

    app_dir = WORK / lib
    res_dir = app_dir / "res"
    val_dir = res_dir / "values"
    ico_dir = res_dir / "mipmap-xxhdpi"
    src_dir = app_dir / "src" / "dev" / "axiom" / pkg_suf
    cls_dir = app_dir / "classes"
    dex_dir = app_dir / "dex"
    lib_dir = app_dir / "lib" / "arm64-v8a"
    for d in (val_dir, ico_dir, src_dir, cls_dir, dex_dir, lib_dir):
        d.mkdir(parents=True, exist_ok=True)

    # 1. Generate launcher icon + resources + manifest
    write_icon_png(ico_dir / "ic_launcher.png", accent, glyph)
    (val_dir / "strings.xml").write_text(
        f'<resources>\n    <string name="app_name">{title}</string>\n</resources>\n'
    )
    manifest = app_dir / "AndroidManifest.xml"
    manifest.write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="{pkg}"
    android:versionCode="1"
    android:versionName="8.0.0">

    <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34" />

    <application
        android:allowBackup="false"
        android:extractNativeLibs="true"
        android:icon="@mipmap/ic_launcher"
        android:label="@string/app_name"
        android:theme="@android:style/Theme.Material.NoActionBar">
        <activity
            android:name=".MainActivity"
            android:configChanges="orientation|screenSize|keyboardHidden"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
""")

    # 2. Native zero-libc AArch64 JNI trampoline calling Axiom ET_DYN engine directly
    #    JNI passes (JNIEnv*, jobject, jlong arg0, jlong arg1) in (x0, x1, x2, x3)
    #    Axiom ABI expects scalar args in (x0, x1) and returns i64 in x0.
    jni_s = app_dir / "jni.s"
    jni_s.write_text(f""".text
.align 2

.global Java_dev_axiom_{pkg_suf}_MainActivity_nativeVersion
.type Java_dev_axiom_{pkg_suf}_MainActivity_nativeVersion, %function
Java_dev_axiom_{pkg_suf}_MainActivity_nativeVersion:
    b {lib}_version

.global Java_dev_axiom_{pkg_suf}_MainActivity_nativeFeatureId
.type Java_dev_axiom_{pkg_suf}_MainActivity_nativeFeatureId, %function
Java_dev_axiom_{pkg_suf}_MainActivity_nativeFeatureId:
    b {lib}_feature_id

.global Java_dev_axiom_{pkg_suf}_MainActivity_nativeDispatch
.type Java_dev_axiom_{pkg_suf}_MainActivity_nativeDispatch, %function
Java_dev_axiom_{pkg_suf}_MainActivity_nativeDispatch:
    mov x0, x2
    mov x1, x3
    b {lib}_dispatch

.global Java_dev_axiom_{pkg_suf}_MainActivity_nativeScale
.type Java_dev_axiom_{pkg_suf}_MainActivity_nativeScale, %function
Java_dev_axiom_{pkg_suf}_MainActivity_nativeScale:
    mov x0, x2
    b {lib}_scale
""")
    jni_o = app_dir / "jni.o"
    lib_dst = lib_dir / f"lib{lib}_a64.so"
    jni_so = lib_dir / f"lib{lib}_jni.so"
    shutil.copy2(so_src, lib_dst)
    os.chmod(lib_dst, 0o755)
    run([clang, "-target", "aarch64-linux-android28", "-c", str(jni_s), "-o", str(jni_o)])
    run([ld_lld, "-shared", "-z", "max-page-size=65536", "-soname", f"lib{lib}_jni.so",
         "-o", str(jni_so), str(jni_o), str(lib_dst)])
    # Ensure strict W^X and DT_NEEDED points cleanly to bare soname
    ph = run(["readelf", "-lW", str(jni_so)])
    assert "RWE" not in ph, f"RWE segment in {jni_so}"
    dyn = run(["readelf", "-dW", str(jni_so)])
    assert f"lib{lib}_a64.so" in dyn, f"Missing DT_NEEDED lib{lib}_a64.so in {jni_so}:\n{dyn}"

    # 3. Clean native Android Activity wired to the real Axiom ARM64 engine
    (src_dir / "MainActivity.java").write_text(f"""package {pkg};

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

public final class MainActivity extends Activity {{
    private static boolean nativeReady = false;
    private static String nativeError = "";

    static {{
        try {{
            System.loadLibrary("{lib}_a64");
            System.loadLibrary("{lib}_jni");
            nativeReady = true;
        }} catch (Throwable t) {{
            nativeReady = false;
            nativeError = t.getClass().getSimpleName() + ": " + t.getMessage();
        }}
    }}

    private native long nativeVersion();
    private native long nativeFeatureId();
    private native long nativeDispatch(long op, long arg);
    private native long nativeScale(long width);

    private long currentVal = 41L;
    private TextView valueView;
    private TextView logView;

    private GradientDrawable cardBg(int fill, int stroke, int radiusPx) {{
        GradientDrawable d = new GradientDrawable();
        d.setColor(fill);
        d.setCornerRadius(radiusPx);
        d.setStroke(2, stroke);
        return d;
    }}

    private int dp(int v) {{
        float dens = getResources().getDisplayMetrics().density;
        return Math.round(v * dens);
    }}

    private Button makeBtn(String label, int accent, final long op) {{
        Button b = new Button(this);
        b.setText(label);
        b.setAllCaps(false);
        b.setTextColor(Color.WHITE);
        b.setTextSize(15f);
        b.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        b.setBackground(cardBg(0xff262c36, accent, dp(10)));
        b.setPadding(dp(12), dp(10), dp(12), dp(10));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        lp.setMargins(dp(4), 0, dp(4), 0);
        b.setLayoutParams(lp);
        b.setOnClickListener(new View.OnClickListener() {{
            @Override
            public void onClick(View v) {{
                if (!nativeReady) return;
                if (op == 0L) {{
                    currentVal = 41L;
                }} else {{
                    currentVal = nativeDispatch(op, currentVal);
                }}
                valueView.setText("Result: " + currentVal);
                String opName = op == 1L ? "dispatch(1, +1)" : (op == 2L ? "dispatch(2, x2)" : "reset");
                logView.setText("Last native call: " + opName + " -> " + currentVal);
            }}
        }});
        return b;
    }}

    @Override
    protected void onCreate(Bundle savedInstanceState) {{
        super.onCreate(savedInstanceState);
        int accent = Color.parseColor("{hex_accent}");

        DisplayMetrics dm = new DisplayMetrics();
        getWindowManager().getDefaultDisplay().getRealMetrics(dm);
        int w = dm.widthPixels > 0 ? dm.widthPixels : 480;
        int h = dm.heightPixels > 0 ? dm.heightPixels : 800;

        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(0xff0d1117);
        scroll.setFillViewport(true);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(20), dp(36), dp(20), dp(24));
        scroll.addView(root);

        TextView badge = new TextView(this);
        badge.setText("AXIOM v8.0.0  •  ZERO-LIBC ARM64 ET_DYN");
        badge.setTextColor(accent);
        badge.setTextSize(12f);
        badge.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        root.addView(badge);

        TextView heading = new TextView(this);
        heading.setText("{title}");
        heading.setTextColor(0xffe6edf3);
        heading.setTextSize(28f);
        heading.setTypeface(Typeface.SANS_SERIF, Typeface.BOLD);
        heading.setPadding(0, dp(6), 0, dp(4));
        root.addView(heading);

        TextView sub = new TextView(this);
        sub.setText("{pkg}  •  feature: {feat}");
        sub.setTextColor(0xff8b949e);
        sub.setTextSize(13f);
        sub.setTypeface(Typeface.MONOSPACE);
        sub.setPadding(0, 0, 0, dp(18));
        root.addView(sub);

        LinearLayout info = new LinearLayout(this);
        info.setOrientation(LinearLayout.VERTICAL);
        info.setBackground(cardBg(0xff161b22, 0xff30363d, dp(14)));
        info.setPadding(dp(16), dp(14), dp(16), dp(14));
        TextView infoTxt = new TextView(this);
        infoTxt.setTypeface(Typeface.MONOSPACE);
        infoTxt.setTextSize(13.5f);
        if (nativeReady) {{
            long ver = nativeVersion();
            long fid = nativeFeatureId();
            long sc = nativeScale(w);
            infoTxt.setTextColor(0xff3fb950);
            infoTxt.setText(
                "STATUS      : LIVE (native arm64-v8a)\\n" +
                "ENGINE      : lib{lib}_a64.so\\n" +
                "JNI BRIDGE  : lib{lib}_jni.so (zero-libc)\\n" +
                "ABI VERSION : " + ver + "\\n" +
                "FEATURE ID  : " + fid + "\\n" +
                "DISPLAY     : " + w + "x" + h + " (scale=" + sc + "x)"
            );
        }} else {{
            infoTxt.setTextColor(0xfff85149);
            infoTxt.setText("NATIVE LOAD FAILED\\n" + nativeError);
        }}
        info.addView(infoTxt);
        root.addView(info);

        LinearLayout ctrl = new LinearLayout(this);
        ctrl.setOrientation(LinearLayout.VERTICAL);
        ctrl.setBackground(cardBg(0xff161b22, 0xff30363d, dp(14)));
        ctrl.setPadding(dp(16), dp(16), dp(16), dp(16));
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        clp.setMargins(0, dp(16), 0, 0);
        ctrl.setLayoutParams(clp);

        TextView ctrlTitle = new TextView(this);
        ctrlTitle.setText("NATIVE ENGINE DISPATCH");
        ctrlTitle.setTextColor(accent);
        ctrlTitle.setTextSize(12f);
        ctrlTitle.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        ctrl.addView(ctrlTitle);

        valueView = new TextView(this);
        valueView.setText("Result: " + currentVal);
        valueView.setTextColor(0xffe6edf3);
        valueView.setTextSize(26f);
        valueView.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        valueView.setGravity(Gravity.CENTER_HORIZONTAL);
        valueView.setPadding(0, dp(14), 0, dp(14));
        ctrl.addView(valueView);

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.addView(makeBtn("+1", accent, 1L));
        row.addView(makeBtn("x2", accent, 2L));
        row.addView(makeBtn("Reset", 0xff30363d, 0L));
        ctrl.addView(row);

        logView = new TextView(this);
        logView.setText(nativeReady ? "Ready — tap +1 or x2 to invoke {lib}_dispatch()." : "Native libs unavailable on this CPU.");
        logView.setTextColor(0xff8b949e);
        logView.setTextSize(12f);
        logView.setTypeface(Typeface.MONOSPACE);
        logView.setPadding(0, dp(12), 0, 0);
        ctrl.addView(logView);

        root.addView(ctrl);
        setContentView(scroll);
    }}
}}
""")

    # 4. aapt2 compile & link
    res_zip = app_dir / "res.zip"
    unsigned_apk = app_dir / "unsigned.apk"
    aligned_apk = app_dir / "aligned.apk"
    final_apk = OUT / f"{lib}.apk"
    run([aapt2, "compile", "--dir", str(res_dir), "-o", str(res_zip)])
    run([aapt2, "link", "-I", android_jar, "--manifest", str(manifest),
         "--java", str(app_dir / "src"), "-o", str(unsigned_apk), str(res_zip)])

    # 5. javac -> d8 (classes.dex)
    java_files = [str(p) for p in (app_dir / "src").rglob("*.java")]
    run(["javac", "--release", "11", "-classpath", android_jar, "-d", str(cls_dir)] + java_files)
    class_files = [str(p) for p in cls_dir.rglob("*.class")]
    run([d8, "--lib", android_jar, "--min-api", "26", "--output", str(dex_dir)] + class_files)

    # 6. Package classes.dex + uncompressed arm64-v8a .so libs into APK
    shutil.copy2(dex_dir / "classes.dex", app_dir / "classes.dex")
    run(["zip", "-q", "-u", str(unsigned_apk), "classes.dex"], cwd=app_dir)
    run(["zip", "-q", "-u", "-0", "-r", str(unsigned_apk), "lib"], cwd=app_dir)

    # 7. zipalign (page-align .so entries) & apksigner (v1+v2+v3)
    run([zipalign, "-p", "-f", "4", str(unsigned_apk), str(aligned_apk)])
    run([apksigner, "sign",
         "--ks", keystore, "--ks-pass", "pass:android",
         "--key-pass", "pass:android", "--ks-key-alias", "axiomdebug",
         "--out", str(final_apk), str(aligned_apk)])

    # 8. Verify signature, manifest badging, and bundled native libs
    run([apksigner, "verify", "--verbose", str(final_apk)])
    badging = run([aapt2, "dump", "badging", str(final_apk)])
    assert f"name='{pkg}'" in badging, f"badging missing {pkg}"
    assert "arm64-v8a" in badging, f"badging missing arm64-v8a for {lib}"
    print(f"[{idx:02d}/15] PASS {final_apk.name:20s} | {pkg:22s} | {final_apk.stat().st_size:7,d} B | signed + arm64-v8a verified")

print(f"\nALL {len(APPS)}/15 SUITE APKs BUILT, ALIGNED, SIGNED & VERIFIED in {OUT}/")
PY
