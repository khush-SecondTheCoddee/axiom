#include <stdio.h>
#include <stdint.h>
#include <time.h>

static int64_t clock_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

static int64_t compute_sum(int64_t limit) {
    int64_t acc = 0;
    for (int64_t i = 1; i < limit; i++) {
        acc += (i * 31) % 97;
    }
    return acc;
}

static int64_t fib_rec(int64_t n) {
    if (n <= 1) return n;
    return fib_rec(n - 1) + fib_rec(n - 2);
}

int main(void) {
    int64_t t0 = clock_ns();
    int64_t s = compute_sum(20000000);
    int64_t t1 = clock_ns();
    int64_t f = fib_rec(38);
    int64_t t2 = clock_ns();
    printf("%lld\n%lld\n%lld\n%lld\n", (long long)s, (long long)(t1 - t0), (long long)f, (long long)(t2 - t1));
    return 0;
}
