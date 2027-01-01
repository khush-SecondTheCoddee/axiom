import time

LIMIT = 20_000_000

def compute_sum(limit: int) -> int:
    acc = 0
    for i in range(1, limit):
        acc += (i * 31) % 97
    return acc

def fib_rec(n: int) -> int:
    if n <= 1:
        return n
    return fib_rec(n - 1) + fib_rec(n - 2)

t0 = time.perf_counter_ns()
s = compute_sum(LIMIT)
t1 = time.perf_counter_ns()
f = fib_rec(35)  # 35 keeps Python runtime practical; scaled note in report
t2 = time.perf_counter_ns()
print(s)
print(t1 - t0)
print(f)
print(t2 - t1)
