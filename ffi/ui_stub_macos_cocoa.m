/*
 * Axiom v8.0.0 Reference Bridge: macOS AppKit / Cocoa (+ Metal CAMetalLayer hook)
 * Compile on macOS:
 *   clang app.o ffi/ui_stub_macos_cocoa.m -framework Cocoa -framework CoreGraphics -o app
 */
#include "ui_bridge.h"

#ifdef __APPLE__
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>

typedef struct {
    void* window;
    int w, h;
} AxCocoaSurface;

int64_t ax_surface_open(int64_t title_ptr, int64_t width, int64_t height) {
    [NSApplication sharedApplication];
    AxCocoaSurface* s = (AxCocoaSurface*)calloc(1, sizeof(AxCocoaSurface));
    if (!s) return 0;
    s->w = (int)width;
    s->h = (int)height;
    NSRect rect = NSMakeRect(0, 0, s->w, s->h);
    NSWindow* win = [[NSWindow alloc]
        initWithContentRect:rect
        styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable)
        backing:NSBackingStoreBuffered
        defer:NO];
    NSString* title = title_ptr ? [NSString stringWithUTF8String:(const char*)title_ptr] : @"Axiom";
    [win setTitle:title];
    [win makeKeyAndOrderFront:nil];
    s->window = (__bridge_retained void*)win;
    return (int64_t)(uintptr_t)s;
}

int64_t ax_surface_poll(int64_t handle, int64_t out_event_ptr) {
    (void)handle;
    AxUiEvent* ev = (AxUiEvent*)(uintptr_t)out_event_ptr;
    NSEvent* e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES];
    if (!e) return 0;
    if (ev && e.type == NSEventTypeLeftMouseDown) {
        ev->kind = AX_UI_EVENT_POINTER_BTN;
        ev->x = (int32_t)e.locationInWindow.x;
        ev->y = (int32_t)e.locationInWindow.y;
        return 1;
    }
    [NSApp sendEvent:e];
    return 0;
}

int64_t ax_surface_present(int64_t handle, int64_t argb_ptr, int64_t width, int64_t height, int64_t stride) {
    AxCocoaSurface* s = (AxCocoaSurface*)(uintptr_t)handle;
    if (!s || !argb_ptr) return -1;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate((void*)(uintptr_t)argb_ptr, (size_t)width, (size_t)height,
        8, (size_t)stride, cs, kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    NSWindow* win = (__bridge NSWindow*)s->window;
    win.contentView.wantsLayer = YES;
    win.contentView.layer.contents = (__bridge id)img;
    CGImageRelease(img);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    return 0;
}

int64_t ax_surface_close(int64_t handle) {
    AxCocoaSurface* s = (AxCocoaSurface*)(uintptr_t)handle;
    if (!s) return -1;
    NSWindow* win = (__bridge_transfer NSWindow*)s->window;
    [win close];
    free(s);
    return 0;
}
#else
int64_t ax_surface_open(int64_t t, int64_t w, int64_t h) { (void)t; (void)w; (void)h; return 0; }
int64_t ax_surface_poll(int64_t h, int64_t e) { (void)h; (void)e; return 0; }
int64_t ax_surface_present(int64_t h, int64_t p, int64_t w, int64_t ht, int64_t s) { (void)h;(void)p;(void)w;(void)ht;(void)s; return -1; }
int64_t ax_surface_close(int64_t h) { (void)h; return 0; }
#endif
