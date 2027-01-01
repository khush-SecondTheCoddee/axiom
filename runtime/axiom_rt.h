#ifndef AXIOM_RT_H
#define AXIOM_RT_H

#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif

#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <time.h>

typedef struct { int64_t _cap_zero_size; } AxCap;

typedef struct {
    bool is_ok;
    int64_t val;
    const char* err;
} AxResult;

typedef struct {
    bool is_some;
    int64_t val;
} AxOption;

/* Zero-GC region-based arena allocator: O(1) bump alloc, O(1) reset */
typedef struct {
    uint8_t* buf;
    size_t cap;
    size_t used;
} AxArena;

static inline AxArena ax_arena_new(size_t cap) {
    AxArena a;
    a.buf = (uint8_t*)malloc(cap > 0 ? cap : 65536);
    if (!a.buf) { fprintf(stderr, "AXIOM PANIC: arena OOM\n"); exit(101); }
    a.cap = cap > 0 ? cap : 65536;
    a.used = 0;
    return a;
}

static inline void* ax_arena_alloc(AxArena* a, size_t size) {
    size_t aligned = (size + 7u) & ~7u;
    if (a->used + aligned > a->cap) {
        fprintf(stderr, "AXIOM PANIC: arena budget exceeded\n");
        exit(102);
    }
    void* ptr = a->buf + a->used;
    a->used += aligned;
    return ptr;
}

static inline void ax_arena_free(AxArena* a) {
    free(a->buf);
    a->buf = NULL;
    a->cap = 0;
    a->used = 0;
}

/* Overflow-safe integer arithmetic (active in safe profile, elided in fast profile) */
#ifdef AXIOM_SAFE
static inline int64_t ax_add_i64(int64_t a, int64_t b) {
    int64_t r;
    if (__builtin_add_overflow(a, b, &r)) { fprintf(stderr, "AXIOM PANIC: i64 add overflow\n"); exit(103); }
    return r;
}
static inline int64_t ax_sub_i64(int64_t a, int64_t b) {
    int64_t r;
    if (__builtin_sub_overflow(a, b, &r)) { fprintf(stderr, "AXIOM PANIC: i64 sub overflow\n"); exit(104); }
    return r;
}
static inline int64_t ax_mul_i64(int64_t a, int64_t b) {
    int64_t r;
    if (__builtin_mul_overflow(a, b, &r)) { fprintf(stderr, "AXIOM PANIC: i64 mul overflow\n"); exit(105); }
    return r;
}
static inline int64_t ax_div_i64(int64_t a, int64_t b) {
    if (b == 0) { fprintf(stderr, "AXIOM PANIC: division by zero\n"); exit(106); }
    if (a == INT64_MIN && b == -1) { fprintf(stderr, "AXIOM PANIC: i64 div overflow\n"); exit(107); }
    return a / b;
}
static inline int64_t ax_rem_i64(int64_t a, int64_t b) {
    if (b == 0) { fprintf(stderr, "AXIOM PANIC: modulo by zero\n"); exit(106); }
    return a % b;
}
static inline size_t ax_bounds_check(int64_t idx, int64_t len) {
    if (idx < 0 || idx >= len) { fprintf(stderr, "AXIOM PANIC: index %lld out of bounds [0, %lld)\n", (long long)idx, (long long)len); exit(108); }
    return (size_t)idx;
}
#else
#define ax_add_i64(a, b) ((a) + (b))
#define ax_sub_i64(a, b) ((a) - (b))
#define ax_mul_i64(a, b) ((a) * (b))
#define ax_div_i64(a, b) ((a) / (b))
#define ax_rem_i64(a, b) ((a) % (b))
#define ax_bounds_check(idx, len) ((size_t)(idx))
#endif

static inline void ax_assert(bool cond, const char* msg, int line) {
    if (!cond) {
        fprintf(stderr, "AXIOM ASSERT FAILED (line %d): %s\n", line, msg);
        exit(109);
    }
}

static inline void ax_pre(bool cond, const char* fn, int line) {
    if (!cond) {
        fprintf(stderr, "AXIOM CONTRACT VIOLATION: precondition failed in `%s` (line %d)\n", fn, line);
        exit(110);
    }
}

static inline void ax_post(bool cond, const char* fn, int line) {
    if (!cond) {
        fprintf(stderr, "AXIOM CONTRACT VIOLATION: postcondition failed in `%s` (line %d)\n", fn, line);
        exit(111);
    }
}

/* Constant-time byte comparison to eliminate timing side channels */
static inline bool ax_const_eq(const char* a, const char* b) {
    if (!a || !b) return false;
    size_t la = strlen(a);
    size_t lb = strlen(b);
    size_t n = la < lb ? la : lb;
    unsigned char diff = (unsigned char)(la ^ lb);
    for (size_t i = 0; i < n; i++) {
        diff |= (unsigned char)(a[i] ^ b[i]);
    }
    return diff == 0;
}

static inline bool ax_approx_eq(double a, double b, double eps) {
    return fabs(a - b) <= eps;
}

static inline int64_t ax_abs_i64(int64_t x) { return x < 0 ? -x : x; }
static inline int64_t ax_min_i64(int64_t a, int64_t b) { return a < b ? a : b; }
static inline int64_t ax_max_i64(int64_t a, int64_t b) { return a > b ? a : b; }

static inline int64_t ax_str_len(const char* s) { return s ? (int64_t)strlen(s) : 0; }

/* Builtin sanitizers */
static inline const char* ax_sanitize_log(const char* s) {
    if (!s) return "";
    size_t n = strlen(s);
    char* out = (char*)malloc(n + 1);
    for (size_t i = 0; i < n; i++) {
        out[i] = (s[i] == '\n' || s[i] == '\r') ? ' ' : s[i];
    }
    out[n] = '\0';
    return out;
}

static inline const char* ax_escape_html(const char* s) {
    if (!s) return "";
    size_t n = strlen(s);
    char* out = (char*)malloc(n * 6 + 1);
    size_t j = 0;
    for (size_t i = 0; i < n; i++) {
        switch (s[i]) {
            case '<': memcpy(out + j, "&lt;", 4); j += 4; break;
            case '>': memcpy(out + j, "&gt;", 4); j += 4; break;
            case '&': memcpy(out + j, "&amp;", 5); j += 5; break;
            case '"': memcpy(out + j, "&quot;", 6); j += 6; break;
            default: out[j++] = s[i]; break;
        }
    }
    out[j] = '\0';
    return out;
}

static inline const char* ax_sanitize_sql(const char* s) {
    if (!s) return "";
    size_t n = strlen(s);
    char* out = (char*)malloc(n * 2 + 1);
    size_t j = 0;
    for (size_t i = 0; i < n; i++) {
        if (s[i] == '\'') { out[j++] = '\''; out[j++] = '\''; }
        else if (s[i] != ';' && s[i] != '\0') { out[j++] = s[i]; }
    }
    out[j] = '\0';
    return out;
}

static inline const char* ax_sanitize_path(const char* s) {
    if (!s) return "";
    if (strstr(s, "..") != NULL) {
        fprintf(stderr, "AXIOM SECURITY: path traversal blocked\n");
        exit(120);
    }
    return s;
}

static inline const char* ax_sanitize_cmd(const char* s) {
    if (!s) return "";
    size_t n = strlen(s);
    for (size_t i = 0; i < n; i++) {
        char c = s[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.')) {
            fprintf(stderr, "AXIOM SECURITY: unsafe command character blocked\n");
            exit(121);
        }
    }
    return s;
}

static inline const char* ax_sanitize_url(const char* s) {
    if (!s) return "";
    if (strncmp(s, "https://", 8) != 0) {
        fprintf(stderr, "AXIOM SECURITY: non-HTTPS URL blocked\n");
        exit(122);
    }
    return s;
}

static inline void ax_print_i64(int64_t x) { printf("%lld\n", (long long)x); }
static inline void ax_print_f64(double x) { printf("%.6f\n", x); }
static inline void ax_print_str(const char* s) { printf("%s\n", s ? s : ""); }
static inline void ax_print_bool(bool b) { printf("%s\n", b ? "true" : "false"); }

static inline int64_t ax_clock_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

#endif
