# Axiom Android App Suite Engines (16 × ARM64 `ET_DYN`)

**16 zero-libc, strict W^X (`R E` / `RW`), `0x10000`-aligned ARM64 shared libraries**
scaffolded with Axiom's extension system (`new-lib`, `new-feature`, `add`, `--strict`, `doc`, `--target arm64 --shared`).

- Shared vendored helper: `vendor/ax_common.ax` (locked via 64-bit FNV-1a in `axiom.lock`)
- Reproducible rebuild of all 16 engines (`check --strict`, `doc`, `--target arm64 --shared`): `./apps/build_all.sh`
- APK packaging, `AxiomUi` theme, icons & **Axiom App Store**: see [../android/README.md](../android/README.md) and [../android/build_suite_apks.sh](../android/build_suite_apks.sh)
- Every library exports `<lib>_version`, `<lib>_feature_id`, `<lib>_dispatch`, `<lib>_scale`, plus real domain-math functions (`APP_VERSION = 2` for the 15 apps, `APP_VERSION = 3` for `ax_store`).

| App Library | Feature Plugin | ID | Ver | Key Domain Exports (`lib.ax`) | Output `.so` (67,328 B each) |
| --- | --- | ---: | ---: | --- | --- |
| `ax_calendar` | `calendar_sync` | 100 | 2 | leap year, days in month, Sakamoto weekday | `dist/libax_calendar_a64.so` |
| `ax_calls_mgr` | `wa_notifications` | 101 | 2 | call priority, billed minutes | `dist/libax_calls_mgr_a64.so` |
| `ax_call_client` | `audio_voip` | 102 | 2 | PCM kbps, audio frame bytes | `dist/libax_call_client_a64.so` |
| `ax_browser` | `http_client` | 103 | 2 | default port, TLS flag, history step | `dist/libax_browser_a64.so` |
| `ax_notes` | `local_vault` | 200 | 2 | reading time minutes, note digest | `dist/libax_notes_a64.so` |
| `ax_calc` | `math_expr` | 201 | 2 | add, sub, mul, safe div/mod, sq, cube, abs | `dist/libax_calc_a64.so` |
| `ax_clock` | `alarm_timer` | 202 | 2 | hour wrap, ms→sec, sec→min | `dist/libax_clock_a64.so` |
| `ax_tasks` | `task_store` | 203 | 2 | completion %, priority/overdue weight | `dist/libax_tasks_a64.so` |
| `ax_contacts` | `vcard_sync` | 204 | 2 | phone length check, A–Z bucket | `dist/libax_contacts_a64.so` |
| `ax_messages` | `sms_bridge` | 205 | 2 | GSM-7/UCS-2 segments, remaining chars | `dist/libax_messages_a64.so` |
| `ax_recorder` | `pcm_capture` | 206 | 2 | bytes/sec, duration seconds | `dist/libax_recorder_a64.so` |
| `ax_gallery` | `thumb_cache` | 207 | 2 | aspect-fit width/height, grid columns | `dist/libax_gallery_a64.so` |
| `ax_term` | `pty_bridge` | 208 | 2 | wrapped line count, history index | `dist/libax_term_a64.so` |
| `ax_vault` | `encrypted_kv` | 209 | 2 | password strength score, constant eq | `dist/libax_vault_a64.so` |
| `ax_qr` | `qr_decode` | 210 | 2 | `ax_qr_ver_for_len`, modules, byte capacity | `dist/libax_qr_a64.so` |
| `ax_store` | `app_store` | 211 | 3 | `ax_str_action`, `pct`, `kb`, `cat_match`, `tag` | `dist/libax_store_a64.so` |

*(Verified in [tests/v8_regression.sh](../tests/v8_regression.sh) check #13: 16/16 pass `--strict` with 0 errors / 0 warnings, W^X `R E`/`RW`, `0x10000` alignment, and wide `.dynsym` exports; all 16 JNI bridges are executed natively on ARM64 in CI job `android-jni-arm64-native`.)*

*(Note: `axfm.apk` uses its own live-FS zero-copy engine `libaxfm.so` built from [../examples/axfm_gui.ax](../examples/axfm_gui.ax) via [../android/build_axfm_apk.sh](../android/build_axfm_apk.sh).)*
