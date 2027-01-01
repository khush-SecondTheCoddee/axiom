/*
 * Axiom v8.0.0 Reference Bridge: Windows Win32 (GDI / Direct3D swapchain hook)
 * Compile on Windows (MinGW / MSVC):
 *   cc app.obj ffi/ui_stub_win32.c -lgdi32 -luser32 -o app.exe
 */
#include "ui_bridge.h"

#ifdef _WIN32
#include <windows.h>

typedef struct {
    HWND hwnd;
    int w, h;
    int closed;
} AxWin32Surface;

static LRESULT CALLBACK ax_wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_CLOSE || msg == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int64_t ax_surface_open(int64_t title_ptr, int64_t width, int64_t height) {
    (void)title_ptr;
    WNDCLASSW wc = {0};
    wc.lpfnWndProc = ax_wnd_proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.lpszClassName = L"AxiomWindow";
    RegisterClassW(&wc);
    AxWin32Surface* s = (AxWin32Surface*)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(*s));
    if (!s) return 0;
    s->w = (int)width;
    s->h = (int)height;
    s->hwnd = CreateWindowExW(0, L"AxiomWindow", L"Axiom", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                              CW_USEDEFAULT, CW_USEDEFAULT, s->w, s->h, NULL, NULL, wc.hInstance, NULL);
    return (int64_t)(uintptr_t)s;
}

int64_t ax_surface_poll(int64_t handle, int64_t out_event_ptr) {
    AxWin32Surface* s = (AxWin32Surface*)(uintptr_t)handle;
    AxUiEvent* ev = (AxUiEvent*)(uintptr_t)out_event_ptr;
    MSG msg;
    if (!s) return -1;
    if (PeekMessageW(&msg, s->hwnd, 0, 0, PM_REMOVE)) {
        if (msg.message == WM_QUIT && ev) { ev->kind = AX_UI_EVENT_CLOSE; return 1; }
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return 0;
}

int64_t ax_surface_present(int64_t handle, int64_t argb_ptr, int64_t width, int64_t height, int64_t stride) {
    (void)stride;
    AxWin32Surface* s = (AxWin32Surface*)(uintptr_t)handle;
    if (!s || !argb_ptr) return -1;
    HDC hdc = GetDC(s->hwnd);
    BITMAPINFO bmi = {0};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = (LONG)width;
    bmi.bmiHeader.biHeight = -(LONG)height; /* top-down ARGB8888 */
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    StretchDIBits(hdc, 0, 0, (int)width, (int)height, 0, 0, (int)width, (int)height,
                  (const void*)(uintptr_t)argb_ptr, &bmi, DIB_RGB_COLORS, SRCCOPY);
    ReleaseDC(s->hwnd, hdc);
    return 0;
}

int64_t ax_surface_close(int64_t handle) {
    AxWin32Surface* s = (AxWin32Surface*)(uintptr_t)handle;
    if (!s) return -1;
    if (s->hwnd) DestroyWindow(s->hwnd);
    HeapFree(GetProcessHeap(), 0, s);
    return 0;
}
#else
int64_t ax_surface_open(int64_t t, int64_t w, int64_t h) { (void)t; (void)w; (void)h; return 0; }
int64_t ax_surface_poll(int64_t h, int64_t e) { (void)h; (void)e; return 0; }
int64_t ax_surface_present(int64_t h, int64_t p, int64_t w, int64_t ht, int64_t s) { (void)h;(void)p;(void)w;(void)ht;(void)s; return -1; }
int64_t ax_surface_close(int64_t h) { (void)h; return 0; }
#endif
