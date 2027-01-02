/*
 * Axiom v8.0.0 Zero-Copy Android NDK / JNI Bridge
 *
 * Links directly with libaxfm.so (emitted by:
 *   ./axiom build examples/axfm_gui.ax --target arm64 --shared -o libaxfm.so)
 * and Android libjnigraphics.so (AndroidBitmap_lockPixels / unlockPixels).
 *
 * Zero stdout pipes, zero Java heap copies: Axiom writes dirty rects straight
 * into the ARGB_8888 Bitmap backing memory locked by libjnigraphics.
 *
 * Build with Android NDK clang:
 *   aarch64-linux-android28-clang -shared -fPIC ffi/ui_stub_android_jni.c \
 *       -LjniLibs/arm64-v8a -laxfm -ljnigraphics -landroid -llog -o libaxfm_jni.so
 */
#include "ui_bridge.h"

#ifdef __ANDROID__
#include <android/bitmap.h>
#include <android/log.h>
#include <android/native_window.h>
#include <jni.h>
#include <stdlib.h>
#include <string.h>

#define AX_LOG_TAG "AxiomFM"

/* --- Zero-Copy AndroidBitmap JNI Entrypoints for MainActivity.java --- */

JNIEXPORT jint JNICALL
Java_dev_axiom_fm_MainActivity_nativeInit(
    JNIEnv* env, jobject thiz, jint width, jint height, jstring root_path)
{
    (void)thiz;
    const char* root = ".";
    const char* utf = 0;
    if (root_path) {
        utf = (*env)->GetStringUTFChars(env, root_path, 0);
        if (utf) root = utf;
    }
    int rc = ax_fb_init((int)width, (int)height, root);
    __android_log_print(ANDROID_LOG_INFO, AX_LOG_TAG,
                        "ax_fb_init(%d, %d, %s) -> %d",
                        (int)width, (int)height, root, rc);
    if (utf) (*env)->ReleaseStringUTFChars(env, root_path, utf);
    return (jint)rc;
}

JNIEXPORT jint JNICALL
Java_dev_axiom_fm_MainActivity_nativeTouch(
    JNIEnv* env, jobject thiz, jint type, jint x, jint y)
{
    (void)env;
    (void)thiz;
    return (jint)ax_fb_touch((int)type, (int)x, (int)y);
}

JNIEXPORT jint JNICALL
Java_dev_axiom_fm_MainActivity_nativeRender(
    JNIEnv* env, jobject thiz, jobject bitmap)
{
    (void)thiz;
    if (!bitmap) return 0;

    AndroidBitmapInfo info;
    if (AndroidBitmap_getInfo(env, bitmap, &info) != ANDROID_BITMAP_RESULT_SUCCESS) {
        return -1;
    }
    if (info.format != ANDROID_BITMAP_FORMAT_RGBA_8888) {
        return -2;
    }

    void* pixels = 0;
    if (AndroidBitmap_lockPixels(env, bitmap, &pixels) != ANDROID_BITMAP_RESULT_SUCCESS) {
        return -3;
    }

    /* Zero-copy: Axiom draws dirty rects straight into Bitmap memory using info.stride */
    int drew = ax_fb_render(pixels, (int)info.stride);

    AndroidBitmap_unlockPixels(env, bitmap);
    return (jint)drew;
}

/* --- Legacy ANativeWindow Surface Bridge (std/ui_ffi.ax compatibility) --- */

typedef struct {
    ANativeWindow* window;
    int w, h;
} AxAndroidSurface;

static ANativeWindow* g_pending_window = 0;

void ax_android_attach_window(ANativeWindow* win) {
    g_pending_window = win;
}

int64_t ax_surface_open(int64_t title_ptr, int64_t width, int64_t height) {
    (void)title_ptr;
    AxAndroidSurface* s = (AxAndroidSurface*)malloc(sizeof(*s));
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
    free(s);
    return 0;
}
#else
int64_t ax_surface_open(int64_t t, int64_t w, int64_t h) { (void)t; (void)w; (void)h; return 0; }
int64_t ax_surface_poll(int64_t h, int64_t e) { (void)h; (void)e; return 0; }
int64_t ax_surface_present(int64_t h, int64_t p, int64_t w, int64_t ht, int64_t s) { (void)h;(void)p;(void)w;(void)ht;(void)s; return -1; }
int64_t ax_surface_close(int64_t h) { (void)h; return 0; }
int ax_fb_init(int w, int h, const char* root) { (void)w; (void)h; (void)root; return 0; }
int ax_fb_touch(int type, int x, int y) { (void)type; (void)x; (void)y; return 0; }
int ax_fb_render(void* pixels, int stride) { (void)pixels; (void)stride; return 0; }
#endif
