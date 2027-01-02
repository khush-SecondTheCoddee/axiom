#ifndef AXIOM_UI_BRIDGE_H
#define AXIOM_UI_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Unified C ABI event kinds for Axiom std/ui_ffi.ax (axiom build-obj ET_REL) */
typedef enum AxUiEventKind {
    AX_UI_EVENT_NONE          = 0,
    AX_UI_EVENT_POINTER_MOVE  = 1,
    AX_UI_EVENT_POINTER_BTN   = 2,
    AX_UI_EVENT_POINTER_SCROLL= 3,
    AX_UI_EVENT_KEY_DOWN      = 4,
    AX_UI_EVENT_KEY_UP        = 5,
    AX_UI_EVENT_RESIZE        = 6,
    AX_UI_EVENT_CLOSE         = 7
} AxUiEventKind;

typedef struct AxUiEvent {
    int32_t kind;
    int32_t x;
    int32_t y;
    int32_t code;       /* button id, keysym/unicode scalar, or scroll delta */
    uint32_t mods;      /* bit0=shift, bit1=ctrl, bit2=alt, bit3=super */
    int32_t width;      /* populated on AX_UI_EVENT_RESIZE */
    int32_t height;
    int32_t reserved;
} AxUiEvent;

/*
 * Stable Axiom v8.0.0 C ABI surface bridge.
 * Axiom code compiled with `./axiom build-obj app.ax -o app.o` calls these
 * functions via `extern "C"` R_X86_64_PLT32 relocations.
 */
int64_t ax_surface_open(int64_t title_ptr, int64_t width, int64_t height);
int64_t ax_surface_poll(int64_t handle, int64_t out_event_ptr);
int64_t ax_surface_present(int64_t handle, int64_t argb_ptr, int64_t width, int64_t height, int64_t stride);
int64_t ax_surface_close(int64_t handle);

/*
 * Zero-copy Axiom FM shared-library ABI (libaxfm.so, built via:
 *   ./axiom build examples/axfm_gui.ax --target arm64 --shared -o libaxfm.so)
 *   - ax_fb_init(w, h, root):  initialize resolution, DPI scale, live directory root
 *   - ax_fb_touch(type, x, y): 0=down/tap, 1=move/drag, 2=up, 3=back, 4=refr, 5=theme, 6=hex
 *                              returns 1 if EXIT tapped, 0 otherwise
 *   - ax_fb_render(pixels, stride_bytes): write dirty rects directly into caller ARGB8888 buffer;
 *                              returns 1 if pixels updated, 0 if static frame (0 pixels redrawn)
 */
int ax_fb_init(int width, int height, const char* root_path);
int ax_fb_touch(int type, int x, int y);
int ax_fb_render(void* pixels, int stride_bytes);

#ifdef __cplusplus
}
#endif

#endif /* AXIOM_UI_BRIDGE_H */
