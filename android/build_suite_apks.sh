#!/usr/bin/env bash
set -euo pipefail

# Builds all 16 suite APKs (15 apps + Axiom App Store) with:
#   - Shared modern OLED Dark / Clean Light design kit (dev.axiom.ui.AxiomUi)
#   - Upgraded squircle gradient launcher icons
#   - Zero-libc Axiom ARM64 ET_DYN engine + pure zero-libc AArch64 JNI trampoline
#   - Auto-generated assets/catalog.json inside ax_store.apk with exact SHA-256 & sizes
#
# Output: android/dist/<app>.apk + android/dist/store_catalog.json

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

if [ ! -f "$KEYSTORE" ]; then
  keytool -genkeypair -v \
    -keystore "$KEYSTORE" \
    -storepass android -keypass android \
    -alias axiomdebug -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Axiom, OU=Mobile, O=Axiom Lang, C=US" >/dev/null 2>&1
fi

LD_LLD="$WORK_DIR/ld.lld"
ln -sf "$LLD" "$LD_LLD"

python3 - "$ROOT" "$OUT_DIR" "$WORK_DIR" "$AAPT2" "$D8" "$ZIPALIGN" "$APKSIGNER" "$LD_LLD" "$CLANG" "$PLATFORM_JAR" "$KEYSTORE" << 'PY'
import hashlib, json, math, os, shutil, struct, subprocess, sys, zlib
from pathlib import Path

(root_s, out_s, work_s, aapt2, d8, zipalign, apksigner,
 ld_lld, clang, android_jar, keystore) = sys.argv[1:]
ROOT = Path(root_s)
OUT = Path(out_s)
WORK = Path(work_s)
UI_JAVA = ROOT / "android" / "suite_apps" / "common" / "AxiomUi.java"

# catId: 1=Core, 2=Productivity, 3=Media, 4=System, 5=Security
# (lib, pkg_suf, title, catId, desc, perm_label, accent, glyph, perms_xml, app_attrs, extra_java, jni_map)
APPS = [
    ("ax_calendar", "calendar", "Axiom Calendar", 2,
     "Month grid, events, leap-year math & month export.", "None",
     (0x58, 0xa6, 0xff), "C", "", "", [], [
        ("nativeVersion", "ax_calendar_version", 0),
        ("nativeFeatureId", "ax_calendar_feature_id", 0),
        ("nativeDispatch", "ax_calendar_dispatch", 2),
        ("nativeScale", "ax_calendar_scale", 1),
        ("nativeIsLeap", "ax_cal_is_leap", 1),
        ("nativeDaysInMonth", "ax_cal_days_in_month", 2),
        ("nativeDow", "ax_cal_dow", 3),
    ]),
    ("ax_calls_mgr", "callsmgr", "Axiom Calls", 1,
     "Call log viewer, missed/in/out filters & billed mins.", "READ_CALL_LOG (optional)",
     (0x3f, 0xb9, 0x50), "C",
     '<uses-permission android:name="android.permission.READ_CALL_LOG" />', "", [], [
        ("nativeVersion", "ax_calls_mgr_version", 0),
        ("nativeFeatureId", "ax_calls_mgr_feature_id", 0),
        ("nativeDispatch", "ax_calls_mgr_dispatch", 2),
        ("nativeScale", "ax_calls_mgr_scale", 1),
        ("nativePriority", "ax_cm_priority", 2),
        ("nativeBilledMins", "ax_cm_billed_mins", 1),
    ]),
    ("ax_call_client", "callclient", "Axiom VoIP", 1,
     "DTMF dialer keypad, mic VU monitor & PCM telemetry.", "RECORD_AUDIO, INTERNET",
     (0x2e, 0xa0, 0x43), "V",
     '<uses-permission android:name="android.permission.RECORD_AUDIO" />\n    <uses-permission android:name="android.permission.INTERNET" />', "", [], [
        ("nativeVersion", "ax_call_client_version", 0),
        ("nativeFeatureId", "ax_call_client_feature_id", 0),
        ("nativeDispatch", "ax_call_client_dispatch", 2),
        ("nativeScale", "ax_call_client_scale", 1),
        ("nativeKbps", "ax_voip_kbps", 3),
        ("nativeFrameBytes", "ax_voip_frame_bytes", 3),
    ]),
    ("ax_browser", "browser", "Axiom Browser", 1,
     "Multi-tab WebView browser, TLS badge, Desktop UA & bookmarks.", "INTERNET",
     (0x38, 0xbd, 0xf8), "B",
     '<uses-permission android:name="android.permission.INTERNET" />',
     'android:usesCleartextTraffic="true"', [], [
        ("nativeVersion", "ax_browser_version", 0),
        ("nativeFeatureId", "ax_browser_feature_id", 0),
        ("nativeDispatch", "ax_browser_dispatch", 2),
        ("nativeScale", "ax_browser_scale", 1),
        ("nativeDefaultPort", "ax_br_default_port", 1),
        ("nativeIsTls", "ax_br_is_tls", 1),
        ("nativeHistStep", "ax_br_hist_step", 3),
    ]),
    ("ax_notes", "notes", "Axiom Notes", 2,
     "Offline notes with pinning, color tags, search & share.", "None",
     (0xf5, 0x9e, 0x0b), "N", "", "", [], [
        ("nativeVersion", "ax_notes_version", 0),
        ("nativeFeatureId", "ax_notes_feature_id", 0),
        ("nativeDispatch", "ax_notes_dispatch", 2),
        ("nativeScale", "ax_notes_scale", 1),
        ("nativeReadMins", "ax_notes_read_mins", 1),
        ("nativeDigest", "ax_notes_digest", 3),
    ]),
    ("ax_calc", "calc", "Axiom Calc", 2,
     "Scientific & ARM64 i64 calculator with memory & history.", "None",
     (0xa7, 0x8b, 0xfa), "=", "", "", [], [
        ("nativeVersion", "ax_calc_version", 0),
        ("nativeFeatureId", "ax_calc_feature_id", 0),
        ("nativeDispatch", "ax_calc_dispatch", 2),
        ("nativeScale", "ax_calc_scale", 1),
        ("nativeAdd", "ax_calc_add", 2),
        ("nativeSub", "ax_calc_sub", 2),
        ("nativeMul", "ax_calc_mul", 2),
        ("nativeDiv", "ax_calc_div", 2),
        ("nativeMod", "ax_calc_mod", 2),
        ("nativeSq", "ax_calc_sq", 1),
        ("nativeCube", "ax_calc_cube", 1),
        ("nativeAbs", "ax_calc_abs", 1),
    ]),
    ("ax_clock", "clock", "Axiom Clock", 2,
     "World clock, 10ms stopwatch, countdown timer & alarms.", "None",
     (0x60, 0xa5, 0xfa), "T", "", "", [], [
        ("nativeVersion", "ax_clock_version", 0),
        ("nativeFeatureId", "ax_clock_feature_id", 0),
        ("nativeDispatch", "ax_clock_dispatch", 2),
        ("nativeScale", "ax_clock_scale", 1),
        ("nativeWrapHour", "ax_clk_wrap_hour", 2),
        ("nativeMsSec", "ax_clk_ms_sec", 1),
        ("nativeSecMin", "ax_clk_sec_min", 1),
    ]),
    ("ax_tasks", "tasks", "Axiom Tasks", 2,
     "Todos with P1–P3 priorities, overdue weights & progress.", "None",
     (0x34, 0xd3, 0x99), "K", "", "", [], [
        ("nativeVersion", "ax_tasks_version", 0),
        ("nativeFeatureId", "ax_tasks_feature_id", 0),
        ("nativeDispatch", "ax_tasks_dispatch", 2),
        ("nativeScale", "ax_tasks_scale", 1),
        ("nativePct", "ax_tsk_pct", 2),
        ("nativeWeight", "ax_tsk_weight", 2),
    ]),
    ("ax_contacts", "contacts", "Axiom Contacts", 2,
     "Contacts CRUD, A–Z buckets, Call/SMS & .vcf export.", "READ_CONTACTS (optional)",
     (0xf4, 0x72, 0xb6), "P",
     '<uses-permission android:name="android.permission.READ_CONTACTS" />', "", [], [
        ("nativeVersion", "ax_contacts_version", 0),
        ("nativeFeatureId", "ax_contacts_feature_id", 0),
        ("nativeDispatch", "ax_contacts_dispatch", 2),
        ("nativeScale", "ax_contacts_scale", 1),
        ("nativeValidLen", "ax_cnt_valid_len", 1),
        ("nativeBucket", "ax_cnt_bucket", 1),
    ]),
    ("ax_messages", "messages", "Axiom Messages", 1,
     "SMS composer, quick replies & GSM-7/UCS-2 segment counter.", "None",
     (0x22, 0xd3, 0xee), "M", "", "", [], [
        ("nativeVersion", "ax_messages_version", 0),
        ("nativeFeatureId", "ax_messages_feature_id", 0),
        ("nativeDispatch", "ax_messages_dispatch", 2),
        ("nativeScale", "ax_messages_scale", 1),
        ("nativeSegments", "ax_msg_segments", 2),
        ("nativeRemaining", "ax_msg_remaining", 2),
    ]),
    ("ax_recorder", "recorder", "Axiom Recorder", 3,
     "AAC voice recorder (64k/96k/128k), VU meter & playback.", "RECORD_AUDIO",
     (0xf8, 0x71, 0x71), "R",
     '<uses-permission android:name="android.permission.RECORD_AUDIO" />', "", [], [
        ("nativeVersion", "ax_recorder_version", 0),
        ("nativeFeatureId", "ax_recorder_feature_id", 0),
        ("nativeDispatch", "ax_recorder_dispatch", 2),
        ("nativeScale", "ax_recorder_scale", 1),
        ("nativeBps", "ax_rec_bps", 3),
        ("nativeDurSec", "ax_rec_dur_sec", 2),
    ]),
    ("ax_gallery", "gallery", "Axiom Gallery", 3,
     "MediaStore grid, Photo Picker, column/sort toggles & share.", "READ_MEDIA_IMAGES (optional)",
     (0xc0, 0x84, 0xfc), "G",
     '<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />\n    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />', "", [], [
        ("nativeVersion", "ax_gallery_version", 0),
        ("nativeFeatureId", "ax_gallery_feature_id", 0),
        ("nativeDispatch", "ax_gallery_dispatch", 2),
        ("nativeScale", "ax_gallery_scale", 1),
        ("nativeFitW", "ax_gal_fit_w", 3),
        ("nativeFitH", "ax_gal_fit_h", 3),
        ("nativeGridCols", "ax_gal_grid_cols", 1),
    ]),
    ("ax_term", "term", "Axiom Term", 4,
     "Dual-shell /system/bin/sh terminal, zoom, copy & quick chips.", "None",
     (0x4a, 0xde, 0x80), ">", "", "", [], [
        ("nativeVersion", "ax_term_version", 0),
        ("nativeFeatureId", "ax_term_feature_id", 0),
        ("nativeDispatch", "ax_term_dispatch", 2),
        ("nativeScale", "ax_term_scale", 1),
        ("nativeWrapLines", "ax_trm_wrap_lines", 2),
        ("nativeHistIdx", "ax_trm_hist_idx", 3),
    ]),
    ("ax_vault", "vault", "Axiom Vault", 5,
     "AES-256-GCM encrypted secret vault & password generator.", "None",
     (0xfb, 0xbf, 0x24), "L", "", "", [], [
        ("nativeVersion", "ax_vault_version", 0),
        ("nativeFeatureId", "ax_vault_feature_id", 0),
        ("nativeDispatch", "ax_vault_dispatch", 2),
        ("nativeScale", "ax_vault_scale", 1),
        ("nativeStrength", "ax_vlt_strength", 2),
        ("nativeEq", "ax_vlt_eq", 2),
    ]),
    ("ax_qr", "qr", "Axiom QR", 4,
     "GF(256) Reed-Solomon QR generator (URL/Wi-Fi/SMS) & invert.", "None",
     (0x94, 0xa3, 0xb8), "Q", "", "", [], [
        ("nativeVersion", "ax_qr_version", 0),
        ("nativeFeatureId", "ax_qr_feature_id", 0),
        ("nativeDispatch", "ax_qr_dispatch", 2),
        ("nativeScale", "ax_qr_scale", 1),
        ("nativeVerForLen", "ax_qr_ver_for_len", 1),
        ("nativeModules", "ax_qr_modules", 1),
        ("nativeCapBytes", "ax_qr_cap_bytes", 1),
    ]),
    # Build ax_store LAST so catalog.json includes exact hashes/sizes of all other APKs!
    ("ax_store", "store", "Axiom Store", 4,
     "Official Axiom App Store, SHA-256 downloader & updater.", "INTERNET, REQUEST_INSTALL_PACKAGES",
     (0x3b, 0x82, 0xf6), "S",
     '<uses-permission android:name="android.permission.INTERNET" />\n    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />\n    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES" />',
     'android:usesCleartextTraffic="true"',
     ["ApkProvider.java"], [
        ("nativeVersion", "ax_store_version", 0),
        ("nativeFeatureId", "ax_store_feature_id", 0),
        ("nativeDispatch", "ax_store_dispatch", 2),
        ("nativeScale", "ax_store_scale", 1),
        ("nativeAction", "ax_str_action", 3),
        ("nativePct", "ax_str_pct", 2),
        ("nativeKb", "ax_str_kb", 1),
        ("nativeCatMatch", "ax_str_cat_match", 2),
        ("nativeTag", "ax_str_tag", 2),
    ]),
]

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

def write_icon_png(path: Path, accent, glyph: str, size: int = 192):
    # Modern squircle gradient icon with subtle glowing accent border
    pat = FONT[glyph]
    scale = 14
    gw, gh = 5 * scale, 7 * scale
    ox, oy = (size - gw) // 2, (size - gh) // 2
    half = size / 2.0
    rad = size * 0.44
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            # Superellipse (squircle) distance
            nx = abs(x + 0.5 - half) / rad
            ny = abs(y + 0.5 - half) / rad
            d = (nx ** 4 + ny ** 4) ** 0.25
            if d > 1.0:
                row.extend((0, 0, 0, 0))
                continue
            t = (x + y) / (2.0 * size)
            r = int(0x09 + (0x16 - 0x09) * t)
            g = int(0x0d + (0x1e - 0x0d) * t)
            b = int(0x16 + (0x32 - 0x16) * t)
            # Soft accent glow near top-left
            glow = max(0.0, 1.0 - math.hypot(x - size * 0.25, y - size * 0.22) / (size * 0.72)) * 0.25
            r = min(255, int(r + accent[0] * glow))
            g = min(255, int(g + accent[1] * glow))
            b = min(255, int(b + accent[2] * glow))
            if d > 0.90:
                r = min(255, int(r * 0.35 + accent[0] * 0.65))
                g = min(255, int(g * 0.35 + accent[1] * 0.65))
                b = min(255, int(b * 0.35 + accent[2] * 0.65))
            if ox <= x < ox + gw and oy <= y < oy + gh and pat[(y - oy) // scale][(x - ox) // scale] == "1":
                r, g, b = accent
            a = 255 if d < 0.97 else int(max(0, min(255, (1.0 - d) / 0.03 * 255)))
            row.extend((r, g, b, a))
        rows.append(bytes(row))
    def chunk(t, d):
        c = t + d
        return struct.pack(">I", len(d)) + c + struct.pack(">I", zlib.crc32(c) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b""))

def run(cmd, cwd=None):
    r = subprocess.run(cmd, cwd=str(cwd) if cwd else None, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"FAILED ({r.returncode}): {' '.join(map(str, cmd))}\nSTDOUT:\n{r.stdout}\nSTDERR:\n{r.stderr}")
    return r.stdout

def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

catalog = [{
    "id": "axfm",
    "package": "dev.axiom.fm",
    "name": "Axiom FM",
    "catId": 1,
    "desc": "Zero-copy 60/90/120 Hz live-FS file manager with hex dump & dark/light theme.",
    "versionCode": 1,
    "versionName": "8.0.0",
    "bytes": (OUT / "axfm.apk").stat().st_size if (OUT / "axfm.apk").is_file() else 115389,
    "sha256": sha256_file(OUT / "axfm.apk") if (OUT / "axfm.apk").is_file() else "",
    "apk": "axfm.apk",
    "glyph": "F",
    "perms": "MANAGE_EXTERNAL_STORAGE (optional)",
    "accent": "#58a6ff",
}]

for idx, (lib, pkg_suf, title, cat_id, desc, perm_label, accent, glyph, perms_xml, app_attrs, extra_java, jni_map) in enumerate(APPS, start=1):
    pkg = f"dev.axiom.{pkg_suf}"
    hex_acc = f"#{accent[0]:02x}{accent[1]:02x}{accent[2]:02x}"
    so_src = ROOT / "apps" / "dist" / f"lib{lib}_a64.so"
    java_src = ROOT / "android" / "suite_apps" / lib / "MainActivity.java"
    assert so_src.is_file(), f"Missing {so_src}"
    assert java_src.is_file(), f"Missing {java_src}"

    app_dir = WORK / lib
    res_dir = app_dir / "res"
    val_dir = res_dir / "values"
    ico_dir = res_dir / "mipmap-xxhdpi"
    src_dir = app_dir / "src" / "dev" / "axiom" / pkg_suf
    ui_dir  = app_dir / "src" / "dev" / "axiom" / "ui"
    cls_dir = app_dir / "classes"
    dex_dir = app_dir / "dex"
    lib_dir = app_dir / "lib" / "arm64-v8a"
    assets_dir = app_dir / "assets"
    for d in (val_dir, ico_dir, src_dir, ui_dir, cls_dir, dex_dir, lib_dir, assets_dir):
        d.mkdir(parents=True, exist_ok=True)

    # For ax_store, write full catalog.json into assets/
    provider_xml = ""
    if lib == "ax_store":
        # Add self placeholder before dumping
        self_entry = {
            "id": lib, "package": pkg, "name": title, "catId": cat_id, "desc": desc,
            "versionCode": 3, "versionName": "8.2.0", "bytes": 307900, "sha256": "",
            "apk": f"{lib}.apk", "glyph": glyph, "perms": perm_label, "accent": hex_acc,
        }
        (assets_dir / "catalog.json").write_text(json.dumps(catalog + [self_entry], indent=2))
        provider_xml = """
        <provider
            android:name=".ApkProvider"
            android:authorities="dev.axiom.store.apks"
            android:exported="false"
            android:grantUriPermissions="true" />"""

    write_icon_png(ico_dir / "ic_launcher.png", accent, glyph)
    (val_dir / "strings.xml").write_text(f'<resources>\n    <string name="app_name">{title}</string>\n</resources>\n')
    extra_perm = f"\n    {perms_xml}\n" if perms_xml else ""
    extra_attr = f"\n        {app_attrs}" if app_attrs else ""
    manifest = app_dir / "AndroidManifest.xml"
    manifest.write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="{pkg}"
    android:versionCode="3"
    android:versionName="8.2.0">

    <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34" />{extra_perm}

    <application
        android:allowBackup="false"
        android:extractNativeLibs="true"
        android:icon="@mipmap/ic_launcher"
        android:label="@string/app_name"
        android:theme="@android:style/Theme.Material.NoActionBar"{extra_attr}>{provider_xml}
        <activity
            android:name=".MainActivity"
            android:configChanges="orientation|screenSize|keyboardHidden"
            android:exported="true"
            android:windowSoftInputMode="adjustResize">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
""")

    asm_lines = [".text", ".align 2"]
    for jname, axname, nargs in jni_map:
        sym = f"Java_dev_axiom_{pkg_suf}_MainActivity_{jname}"
        asm_lines += [f".global {sym}", f".type {sym}, %function", f"{sym}:"]
        for i in range(nargs):
            asm_lines.append(f"    mov x{i}, x{i+2}")
        asm_lines.append(f"    b {axname}")
    jni_s = app_dir / "jni.s"
    jni_s.write_text("\n".join(asm_lines) + "\n")

    jni_o = app_dir / "jni.o"
    lib_dst = lib_dir / f"lib{lib}_a64.so"
    jni_so = lib_dir / f"lib{lib}_jni.so"
    shutil.copy2(so_src, lib_dst)
    os.chmod(lib_dst, 0o755)
    run([clang, "-target", "aarch64-linux-android28", "-c", str(jni_s), "-o", str(jni_o)])
    run([ld_lld, "-shared", "-z", "max-page-size=65536", "-soname", f"lib{lib}_jni.so",
         "-o", str(jni_so), str(jni_o), str(lib_dst)])
    assert "RWE" not in run(["readelf", "-lW", str(jni_so)])
    assert f"lib{lib}_a64.so" in run(["readelf", "-dW", str(jni_so)])

    shutil.copy2(UI_JAVA, ui_dir / "AxiomUi.java")
    shutil.copy2(java_src, src_dir / "MainActivity.java")
    for ej in extra_java:
        shutil.copy2(ROOT / "android" / "suite_apps" / lib / ej, src_dir / ej)

    res_zip = app_dir / "res.zip"
    unsigned_apk = app_dir / "unsigned.apk"
    aligned_apk = app_dir / "aligned.apk"
    final_apk = OUT / f"{lib}.apk"
    run([aapt2, "compile", "--dir", str(res_dir), "-o", str(res_zip)])
    link_cmd = [aapt2, "link", "-I", android_jar, "--manifest", str(manifest),
                "--java", str(app_dir / "src"), "-o", str(unsigned_apk)]
    if lib == "ax_store":
        link_cmd += ["-A", str(assets_dir)]
    link_cmd.append(str(res_zip))
    run(link_cmd)

    java_files = [str(p) for p in (app_dir / "src").rglob("*.java")]
    run(["javac", "--release", "11", "-classpath", android_jar, "-d", str(cls_dir)] + java_files)
    class_files = [str(p) for p in cls_dir.rglob("*.class")]
    run([d8, "--lib", android_jar, "--min-api", "26", "--output", str(dex_dir)] + class_files)

    shutil.copy2(dex_dir / "classes.dex", app_dir / "classes.dex")
    run(["zip", "-q", "-u", str(unsigned_apk), "classes.dex"], cwd=app_dir)
    run(["zip", "-q", "-u", "-0", "-r", str(unsigned_apk), "lib"], cwd=app_dir)
    run([zipalign, "-p", "-f", "4", str(unsigned_apk), str(aligned_apk)])
    run([apksigner, "sign",
         "--ks", keystore, "--ks-pass", "pass:android",
         "--key-pass", "pass:android", "--ks-key-alias", "axiomdebug",
         "--out", str(final_apk), str(aligned_apk)])
    run([apksigner, "verify", "--verbose", str(final_apk)])
    badging = run([aapt2, "dump", "badging", str(final_apk)])
    assert f"name='{pkg}'" in badging and "arm64-v8a" in badging

    sz = final_apk.stat().st_size
    sha = sha256_file(final_apk)
    catalog.append({
        "id": lib, "package": pkg, "name": title, "catId": cat_id, "desc": desc,
        "versionCode": 3, "versionName": "8.2.0", "bytes": sz, "sha256": sha,
        "apk": f"{lib}.apk", "glyph": glyph, "perms": perm_label, "accent": hex_acc,
    })
    print(f"[{idx:02d}/16] PASS {final_apk.name:19s} | {len(jni_map):2d} JNI | {sz:7,d} B | {pkg}")

(OUT / "store_catalog.json").write_text(json.dumps(catalog, indent=2) + "\n")
print(f"\nALL 16/16 SUITE APKs (+ Axiom Store catalog.json) BUILT, ALIGNED, SIGNED & VERIFIED!")
PY
