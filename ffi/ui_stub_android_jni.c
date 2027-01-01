/*
 * Axiom v8.0.0 Reference Bridge: Android NDK / JNI (ANativeWindow + Vulkan hook)
 * Build with Android NDK clang:
 *   aarch64-linux-android28-clang -shared app.o ffi/ui_stub_android_jni.c -landroid -llog -o libaxiom_app.so
 */
#include "ui_bridge.h"

#ifdef __ANDROID__
#include <android/native_window.h>
#include <string.h>

typedef struct {
    ANativeWindow* window;
    int w, h;
} AxAndroidSurface;

/* Supplied by JNI onSurfaceCreated -> ANativeWindow_fromSurface() */
static ANativeWindow* g_pending_window = 0;

void ax_android_attach_window(ANativeWindow* win) {
    g_pending_window = win;
}

int64_t ax_surface_open(int64_t title_ptr, int64_t width, int64_t height) {
    (void)title_ptr;
    AxAndroidSurface* s = (AxAndroidSurface*)__builtin_malloc(sizeof(*s));
    if (!s) return 0;
    s->window = g_pending_window;
    s->w = (int)width;
    s->h = (int)height;
    if (s->window) {
        ANativeWindow_setBuffersGeometry(s->window, s->w, s->h, WINDOW_FORMAT_RGBA_8888);
    }
    return (int64_t)(uintptr_t)s;
}

int64_t ax_surface_poll(int64_t handle, int64_t out_event_ptr) {
    (void)handle;
    (void)out_event_ptr;
    /* Forward motion/key events from AInputQueue_getEvent() */
    return 0;
}

int64_t ax_surface_present(int64_t handle, int64_t argb_ptr, int64_t width, int64_t height, int64_t stride) {
    AxAndroidSurface* s = (AxAndroidSurface*)(uintptr_t)handle;
    if (!s || !s->window || !argb_ptr) return -1;
    ANativeWindow_Buffer buf;
    if (ANativeWindow_lock(s->window, &buf, 0) != 0) return -1;
    const uint8_t* src = (const uint8_t*)(uintptr_t)argb_ptr;
    uint8_t* dst = (uint8_t*)buf.bits;
    int rows = (int)(height < buf.height ? height : buf.height);
    int copy_bytes = (int)(width * 4 < buf.stride * 4 ? width * 4 : buf.stride * 4);
    for (int y = 0; y < rows; ++y) {
        memcpy(dst + y * buf.stride * 4, src + y * stride, (size_t)copy_bytes);
    }
    ANativeWindow_unlockAndPost(s->window);
    return 0;
}

int64_t ax_surface_close(int64_t handle) {
    AxAndroidSurface* s = (AxAndroidSurface*)(uintptr_t)handle;
    if (!s) return -1;
    __builtin_free(s);
    return 0;
}
#else
int64_t ax_surface_open(int64_t t, int64_t w, int64_t h) { (void)t; (void)w; (void)h; return 0; }
int64_t ax_surface_poll(int64_t h, int64_t e) { (void)h; (void)e; return 0; }
int64_t ax_surface_present(int64_t h, int64_t p, int64_t w, int64_t ht, int64_t s) { (void)h;(void)p;(void)w;(void)ht;(void)s; return -1; }
int64_t ax_surface_close(int64_t h) { (void)h; return 0; }
#endif
