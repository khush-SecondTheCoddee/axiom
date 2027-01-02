# Axiom Android App Suite (`arm64-v8a`, 17 Signed APKs)

All **17 Android APKs** target `arm64-v8a` (API 26–34+), are v1+v2+v3 debug-signed, zipaligned, and ship **`0x10000` (64 KB) page-aligned** native libraries (compatible with both 4 KB and Android 15/16 16 KB page-size kernels).

- **Total suite size:** `5,267,384 B` (~5.02 MB across all 17 APKs)
- **Download prebuilt APKs:** GitHub Actions artifact **`axiom-android-apks`** on [CI Run #53244069053](https://github.com/khush-SecondTheCoddee/axiom/actions/runs/53244069053) (includes `store_catalog.json` + `SHA256SUMS.txt`).
- **Native ARM64 verification:** Every suite APK's bundled `lib<app>_a64.so` and `lib<app>_jni.so` are extracted and executed directly on `ubuntu-24.04-arm` silicon in CI job `android-jni-arm64-native` (**16/16 passing**).

---

## 1. Shared Design System (`AxiomUi`) & Icons
- [suite_apps/common/AxiomUi.java](suite_apps/common/AxiomUi.java): shared **OLED Dark / Clean Light** theme system with persisted user toggle, safe `WindowInsets` handling, `RippleDrawable` buttons, elevated cards, and pill tab/filter chips.
- [build_suite_apks.sh](build_suite_apks.sh) generates crisp 192×192 squircle gradient launcher PNG icons for all 16 suite apps (`build_axfm_apk.sh` generates a 144×144 launcher icon for `axfm.apk`).

---

## 2. Complete 17-APK Inventory

| APK | Package | Version | Size | Permissions | Core Highlights |
| --- | --- | --- | ---: | --- | --- |
| `axfm.apk` | `dev.axiom.fm` | `8.0.0` (1) | 115,389 B | `MANAGE_EXTERNAL_STORAGE` (opt.) | Zero-copy 60/90/120 Hz live-FS file manager (`AndroidBitmap_lockPixels` + `libaxfm.so`), hex dump, dark/light theme |
| `ax_store.apk` | `dev.axiom.store` | `8.2.0` (3) | 336,650 B | `INTERNET`, `REQUEST_INSTALL_PACKAGES` | **Axiom App Store**: offline `assets/catalog.json`, `QUERY_ALL_PACKAGES` status (`Open`/`Update`/`Get`), search/categories, optional remote URL refresh, SHA-256-verified download + `ApkProvider.java` install |
| `ax_calendar.apk` | `dev.axiom.calendar` | `8.2.0` (3) | 324,303 B | None | Month grid, events, Sakamoto weekday & leap-year math, Export Month |
| `ax_calls_mgr.apk` | `dev.axiom.callsmgr` | `8.2.0` (3) | 320,209 B | `READ_CALL_LOG` (opt.) | Call log viewer, missed/in/out filters, summary stats & billed mins |
| `ax_call_client.apk` | `dev.axiom.callclient` | `8.2.0` (3) | 320,213 B | `RECORD_AUDIO`, `INTERNET` | DTMF dialer keypad + tone synthesis, mic VU monitor, PCM telemetry |
| `ax_browser.apk` | `dev.axiom.browser` | `8.2.0` (3) | 320,205 B | `INTERNET` | Multi-tab WebView browser, TLS badge, Desktop UA, Share, Clear Cache, bookmarks |
| `ax_notes.apk` | `dev.axiom.notes` | `8.2.0` (3) | 320,201 B | None | Offline notes with pin, 5 color tags, search, Copy/Share & reading time |
| `ax_calc.apk` | `dev.axiom.calc` | `8.2.0` (3) | 320,199 B | None | Scientific keys + ARM64 `i64` ops, memory (`MC`/`MR`/`M+`), Copy & history |
| `ax_clock.apk` | `dev.axiom.clock` | `8.2.0` (3) | 320,201 B | None | Pill tabs: world cities, 10 ms stopwatch, countdown timer & alarms |
| `ax_tasks.apk` | `dev.axiom.tasks` | `8.2.0` (3) | 320,201 B | None | Todos with P1–P3 priorities, overdue weight badge & completion bar |
| `ax_contacts.apk` | `dev.axiom.contacts` | `8.2.0` (3) | 320,207 B | `READ_CONTACTS` (opt.) | Contacts CRUD, A–Z buckets, Call/SMS actions & `.vcf` export |
| `ax_messages.apk` | `dev.axiom.messages` | `8.2.0` (3) | 320,207 B | None | SMS composer, quick replies, Copy & GSM-7/UCS-2 segment counter |
| `ax_recorder.apk` | `dev.axiom.recorder` | `8.2.0` (3) | 320,207 B | `RECORD_AUDIO` | AAC voice recorder (64k/96k/128k quality), VU meter, rename & playback |
| `ax_gallery.apk` | `dev.axiom.gallery` | `8.2.0` (3) | 324,301 B | `READ_MEDIA_IMAGES` (opt.) | MediaStore grid, Photo Picker, column/sort toggles & share |
| `ax_term.apk` | `dev.axiom.term` | `8.2.0` (3) | 320,199 B | None | Dual-shell `/system/bin/sh` tabs, A-/A+ zoom, Copy & quick chips |
| `ax_vault.apk` | `dev.axiom.vault` | `8.2.0` (3) | 320,201 B | None | AES-256-GCM + PBKDF2 secret vault, 20-char CSPRNG generator & search |
| `ax_qr.apk` | `dev.axiom.qr` | `8.2.0` (3) | 324,291 B | None | Pure GF(256) Reed-Solomon QR generator (URL/Wi-Fi/SMS templates, Invert) *(generation-only; no camera scanner)* |

---

## 3. Axiom App Store (`ax_store.apk`) & Catalog Format
- Bundles `assets/catalog.json` offline (exact copy of `android/dist/store_catalog.json`).
- Each entry specifies `id`, `package`, `name`, `catId` (`1`=Core, `2`=Productivity, `3`=Media, `4`=System, `5`=Security), `desc`, `versionCode`, `versionName`, `bytes`, `sha256`, `apk`, `glyph`, `perms`, and `accent` (plus optional `url` when hosting remotely).
- **Remote OTA updates:** Enter an HTTPS URL serving an updated `catalog.json` inside **Repo / URL**. When downloading an APK, `ax_store` computes the downloaded file's **SHA-256** digest and aborts before launch if it does not match the catalog entry.
- Installs use the zero-dependency `FileProvider` replacement [suite_apps/ax_store/ApkProvider.java](suite_apps/ax_store/ApkProvider.java).

---

## 4. Building Locally

```bash
# 1. Build ./axiom compiler
make clean && make

# 2. Rebuild all 16 ARM64 ET_DYN engine libraries (optional; already in apps/dist/)
./apps/build_all.sh

# 3. Build Axiom FM (requires Android SDK + NDK for libaxfm_jni.so)
./android/build_axfm_apk.sh

# 4. Build all 16 suite APKs + android/dist/store_catalog.json (requires Android SDK + clang + lld)
./android/build_suite_apks.sh

# 5. Verify checksums
(cd android/dist && sha256sum -c SHA256SUMS.txt)
```

> Override the signing keystore with `AXIOM_KEYSTORE=/path/to/release.jks`. Local outputs live in `android/dist/` (gitignored).

---

## 5. Architecture Notes
- **`axfm.apk`:** Zero-libc `libaxfm.so` + NDK-compiled `libaxfm_jni.so` ([../ffi/ui_stub_android_jni.c](../ffi/ui_stub_android_jni.c)) using `AndroidBitmap_lockPixels` / `libjnigraphics.so` driven by `Choreographer` VSync ([src/dev/axiom/fm/MainActivity.java](src/dev/axiom/fm/MainActivity.java)).
- **16 suite APKs:** Each bundles a zero-libc `lib<app>_a64.so` built from `apps/<app>/lib.ax` plus a tiny zero-libc AArch64 JNI trampoline `lib<app>_jni.so` linked with `lld -z max-page-size=65536`. See [../apps/README.md](../apps/README.md) for exported domain functions.
