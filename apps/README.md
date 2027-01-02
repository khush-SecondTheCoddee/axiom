# Axiom Android App Suite (ARM64 `ET_DYN`)

15 zero-libc, strict W^X (`R E` / `RW`), `0x10000`-aligned ARM64 shared libraries
scaffolded with Axiom's extension system (`new-lib`, `new-feature`, `add`, `--strict`, `doc`).

- Shared vendored helper: `vendor/ax_common.ax` (locked via FNV-1a in `axiom.lock`)
- Reproducible rebuild: `./apps/build_all.sh`

| App Library | Feature Plugin | ID | Output `.so` | Size |
|---|---|---:|---|---:|
| `ax_calendar` | `calendar_sync` | 100 | `dist/libax_calendar_a64.so` | 67,328 B |
| `ax_calls_mgr` | `wa_notifications` | 101 | `dist/libax_calls_mgr_a64.so` | 67,328 B |
| `ax_call_client` | `audio_voip` | 102 | `dist/libax_call_client_a64.so` | 67,328 B |
| `ax_browser` | `http_client` | 103 | `dist/libax_browser_a64.so` | 67,328 B |
| `ax_notes` | `local_vault` | 200 | `dist/libax_notes_a64.so` | 67,328 B |
| `ax_calc` | `math_expr` | 201 | `dist/libax_calc_a64.so` | 67,328 B |
| `ax_clock` | `alarm_timer` | 202 | `dist/libax_clock_a64.so` | 67,328 B |
| `ax_tasks` | `task_store` | 203 | `dist/libax_tasks_a64.so` | 67,328 B |
| `ax_contacts` | `vcard_sync` | 204 | `dist/libax_contacts_a64.so` | 67,328 B |
| `ax_messages` | `sms_bridge` | 205 | `dist/libax_messages_a64.so` | 67,328 B |
| `ax_recorder` | `pcm_capture` | 206 | `dist/libax_recorder_a64.so` | 67,328 B |
| `ax_gallery` | `thumb_cache` | 207 | `dist/libax_gallery_a64.so` | 67,328 B |
| `ax_term` | `pty_bridge` | 208 | `dist/libax_term_a64.so` | 67,328 B |
| `ax_vault` | `encrypted_kv` | 209 | `dist/libax_vault_a64.so` | 67,328 B |
| `ax_qr` | `qr_decode` | 210 | `dist/libax_qr_a64.so` | 67,328 B |
