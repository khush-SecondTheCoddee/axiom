/*
 * Axiom v8.0.0 Reference Bridge: Linux SDL2 (optional C toolkit bridge)
 * Link with:
 *   ./axiom build-obj app.ax -o app.o
 *   cc app.o ffi/ui_stub_linux_sdl.c -DAX_USE_SDL2 -lSDL2 -o app
 * Without -DAX_USE_SDL2, compiles cleanly as a headless mock bridge.
 */
#include "ui_bridge.h"
#include <stdlib.h>
#include <string.h>

#ifdef AX_USE_SDL2
#include <SDL2/SDL.h>
typedef struct {
    SDL_Window* win;
    SDL_Renderer* ren;
    SDL_Texture* tex;
    int w, h;
} AxSdlSurface;
#else
typedef struct {
    int w, h;
    int closed;
    uint32_t last_hash;
} AxSdlSurface;
#endif

int64_t ax_surface_open(int64_t title_ptr, int64_t width, int64_t height) {
    (void)title_ptr;
    AxSdlSurface* s = (AxSdlSurface*)calloc(1, sizeof(AxSdlSurface));
    if (!s) return 0;
    s->w = (int)(width > 0 ? width : 800);
    s->h = (int)(height > 0 ? height : 600);
#ifdef AX_USE_SDL2
    SDL_Init(SDL_INIT_VIDEO);
    s->win = SDL_CreateWindow(title_ptr ? (const char*)title_ptr : "Axiom",
                              SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
                              s->w, s->h, SDL_WINDOW_RESIZABLE);
    s->ren = SDL_CreateRenderer(s->win, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
    s->tex = SDL_CreateTexture(s->ren, SDL_PIXELFORMAT_ARGB8888,
                               SDL_TEXTUREACCESS_STREAMING, s->w, s->h);
#endif
    return (int64_t)(uintptr_t)s;
}

int64_t ax_surface_poll(int64_t handle, int64_t out_event_ptr) {
    AxSdlSurface* s = (AxSdlSurface*)(uintptr_t)handle;
    if (!s) return -1;
    AxUiEvent* ev = (AxUiEvent*)(uintptr_t)out_event_ptr;
    if (ev) memset(ev, 0, sizeof(*ev));
#ifdef AX_USE_SDL2
    SDL_Event e;
    if (SDL_PollEvent(&e) && ev) {
        if (e.type == SDL_QUIT) { ev->kind = AX_UI_EVENT_CLOSE; return 1; }
        if (e.type == SDL_MOUSEMOTION) {
            ev->kind = AX_UI_EVENT_POINTER_MOVE; ev->x = e.motion.x; ev->y = e.motion.y; return 1;
        }
        if (e.type == SDL_MOUSEBUTTONDOWN) {
            ev->kind = AX_UI_EVENT_POINTER_BTN; ev->x = e.button.x; ev->y = e.button.y; ev->code = e.button.button; return 1;
        }
        if (e.type == SDL_KEYDOWN) {
            ev->kind = AX_UI_EVENT_KEY_DOWN; ev->code = (int32_t)e.key.keysym.sym; return 1;
        }
    }
#endif
    return 0;
}

int64_t ax_surface_present(int64_t handle, int64_t argb_ptr, int64_t width, int64_t height, int64_t stride) {
    AxSdlSurface* s = (AxSdlSurface*)(uintptr_t)handle;
    if (!s || width <= 0 || height <= 0 || stride < width * 4) return -1;
#ifdef AX_USE_SDL2
    if (argb_ptr) {
        SDL_UpdateTexture(s->tex, NULL, (const void*)(uintptr_t)argb_ptr, (int)stride);
        SDL_RenderCopy(s->ren, s->tex, NULL, NULL);
        SDL_RenderPresent(s->ren);
    }
#else
    (void)argb_ptr;
    s->last_hash = (uint32_t)((width * 31) ^ (height * 17) ^ stride);
#endif
    return 0;
}

int64_t ax_surface_close(int64_t handle) {
    AxSdlSurface* s = (AxSdlSurface*)(uintptr_t)handle;
    if (!s) return -1;
#ifdef AX_USE_SDL2
    if (s->tex) SDL_DestroyTexture(s->tex);
    if (s->ren) SDL_DestroyRenderer(s->ren);
    if (s->win) SDL_DestroyWindow(s->win);
    SDL_Quit();
#endif
    free(s);
    return 0;
}
