#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AXIOM="$ROOT/axiom"
APPS="$ROOT/apps"
mkdir -p "$APPS/dist"
cd "$APPS"
"$AXIOM" check "ax_calendar/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_calendar/lib.ax" -o "ax_calendar/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_calendar/lib.ax" --target arm64 --shared -o "dist/libax_calendar_a64.so" > /dev/null
"$AXIOM" check "ax_calls_mgr/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_calls_mgr/lib.ax" -o "ax_calls_mgr/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_calls_mgr/lib.ax" --target arm64 --shared -o "dist/libax_calls_mgr_a64.so" > /dev/null
"$AXIOM" check "ax_call_client/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_call_client/lib.ax" -o "ax_call_client/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_call_client/lib.ax" --target arm64 --shared -o "dist/libax_call_client_a64.so" > /dev/null
"$AXIOM" check "ax_browser/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_browser/lib.ax" -o "ax_browser/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_browser/lib.ax" --target arm64 --shared -o "dist/libax_browser_a64.so" > /dev/null
"$AXIOM" check "ax_notes/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_notes/lib.ax" -o "ax_notes/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_notes/lib.ax" --target arm64 --shared -o "dist/libax_notes_a64.so" > /dev/null
"$AXIOM" check "ax_calc/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_calc/lib.ax" -o "ax_calc/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_calc/lib.ax" --target arm64 --shared -o "dist/libax_calc_a64.so" > /dev/null
"$AXIOM" check "ax_clock/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_clock/lib.ax" -o "ax_clock/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_clock/lib.ax" --target arm64 --shared -o "dist/libax_clock_a64.so" > /dev/null
"$AXIOM" check "ax_tasks/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_tasks/lib.ax" -o "ax_tasks/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_tasks/lib.ax" --target arm64 --shared -o "dist/libax_tasks_a64.so" > /dev/null
"$AXIOM" check "ax_contacts/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_contacts/lib.ax" -o "ax_contacts/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_contacts/lib.ax" --target arm64 --shared -o "dist/libax_contacts_a64.so" > /dev/null
"$AXIOM" check "ax_messages/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_messages/lib.ax" -o "ax_messages/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_messages/lib.ax" --target arm64 --shared -o "dist/libax_messages_a64.so" > /dev/null
"$AXIOM" check "ax_recorder/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_recorder/lib.ax" -o "ax_recorder/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_recorder/lib.ax" --target arm64 --shared -o "dist/libax_recorder_a64.so" > /dev/null
"$AXIOM" check "ax_gallery/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_gallery/lib.ax" -o "ax_gallery/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_gallery/lib.ax" --target arm64 --shared -o "dist/libax_gallery_a64.so" > /dev/null
"$AXIOM" check "ax_term/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_term/lib.ax" -o "ax_term/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_term/lib.ax" --target arm64 --shared -o "dist/libax_term_a64.so" > /dev/null
"$AXIOM" check "ax_vault/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_vault/lib.ax" -o "ax_vault/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_vault/lib.ax" --target arm64 --shared -o "dist/libax_vault_a64.so" > /dev/null
"$AXIOM" check "ax_qr/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_qr/lib.ax" -o "ax_qr/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_qr/lib.ax" --target arm64 --shared -o "dist/libax_qr_a64.so" > /dev/null
"$AXIOM" check "ax_store/lib.ax" --strict --json > /dev/null
"$AXIOM" doc "ax_store/lib.ax" -o "ax_store/CODEINFO.md" > /dev/null
PATH=/nonexistent "$AXIOM" build "ax_store/lib.ax" --target arm64 --shared -o "dist/libax_store_a64.so" > /dev/null
echo "Built & verified all 16 ARM64 ET_DYN libraries in apps/dist/"
