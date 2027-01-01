#!/usr/bin/env python3
"""Axiom v5.0.0 Sustained Compute + Cold-Start Benchmark Suite."""
import json, os, statistics, subprocess, tempfile, time

def bench_cmd(cmd, runs=15):
    times = []
    out = ""
    for _ in range(runs):
        t0 = time.perf_counter()
        p = subprocess.run(cmd, capture_output=True, text=True, check=True)
        times.append((time.perf_counter() - t0) * 1000.0)
        out = p.stdout.strip()
    return {
        "median_ms": round(statistics.median(times), 3),
        "min_ms": round(min(times), 3),
        "output": out,
    }

def build_ax(path, out_bin, td, name):
    t0 = time.perf_counter()
    subprocess.run(["./axiom", "build", path, "-o", out_bin, "--codeinfo", os.path.join(td, f"{name}.md")], check=True, stdout=subprocess.DEVNULL)
    return round((time.perf_counter() - t0) * 1000.0, 3)

def main():
    os.makedirs("benchmarks", exist_ok=True)
    results = {"version": "5.0.0", "compiler_bytes": os.path.getsize("./axiom"), "targets": {}, "sustained_compute": {}}
    with tempfile.TemporaryDirectory(prefix="ax_v5_bench_") as td:
        # 1. Cold-start & target sizes
        demo_bin = os.path.join(td, "demo_x64")
        bms = build_ax("examples/machine_demo.ax", demo_bin, td, "demo")
        results["cold_start_x64"] = {"size_bytes": os.path.getsize(demo_bin), "build_ms": bms, **bench_cmd([demo_bin], 25)}

        a64_bin = os.path.join(td, "demo_a64")
        subprocess.run(["./axiom", "build", "examples/machine_demo.ax", "-o", a64_bin, "--target", "arm64", "--codeinfo", os.path.join(td, "A.md")], check=True, stdout=subprocess.DEVNULL)
        wasm_bin = os.path.join(td, "demo.wasm")
        subprocess.run(["./axiom", "build", "examples/machine_demo.ax", "-o", wasm_bin, "--target", "wasm", "--codeinfo", os.path.join(td, "W.md")], check=True, stdout=subprocess.DEVNULL)
        results["targets"] = {
            "x86_64_elf64_bytes": os.path.getsize(demo_bin),
            "arm64_elf64_bytes": os.path.getsize(a64_bin),
            "wasi_wasm_bytes": os.path.getsize(wasm_bin),
        }

        # 2. 20M modulo loop (AVX2 vs x86-64-v1 fallback)
        sum_bin = os.path.join(td, "bench_sum")
        s_bms = build_ax("benchmarks/bench_sum.ax", sum_bin, td, "sum")
        avx = bench_cmd([sum_bin], 11)
        data = bytearray(open(sum_bin, "rb").read())
        idx = data.find(b"\x0f\xa2")
        assert idx > 0
        data[idx:idx+2] = b"\x31\xc0"
        v1_bin = os.path.join(td, "bench_sum_v1")
        open(v1_bin, "wb").write(data); os.chmod(v1_bin, 0o755)
        results["mod_20m_avx2"] = {"size_bytes": os.path.getsize(sum_bin), "build_ms": s_bms, **avx}
        results["mod_20m_x86_64_v1_fallback"] = bench_cmd([v1_bin], 7)

        # 3. Sustained Compute: Matrix Multiply (64x64)
        mm_ax = os.path.join(td, "mm.ax")
        open(mm_ax, "w").write("mod mm;\nfn main() -> i64 eff [io.write] {\n  print(matmul_checksum(64));\n  return 0;\n}\n")
        mm_bin = os.path.join(td, "mm")
        mm_bms = build_ax(mm_ax, mm_bin, td, "mm")
        results["sustained_compute"]["matmul_64x64"] = {"size_bytes": os.path.getsize(mm_bin), "build_ms": mm_bms, **bench_cmd([mm_bin], 15)}

        # 4. Sustained Compute: Prime Sieve (100,000)
        sv_ax = os.path.join(td, "sv.ax")
        open(sv_ax, "w").write("mod sv;\nfn main() -> i64 eff [io.write] {\n  print(sieve_count(100000));\n  return 0;\n}\n")
        sv_bin = os.path.join(td, "sv")
        sv_bms = build_ax(sv_ax, sv_bin, td, "sv")
        results["sustained_compute"]["prime_sieve_100k"] = {"size_bytes": os.path.getsize(sv_bin), "build_ms": sv_bms, **bench_cmd([sv_bin], 15)}

        # 5. Sustained Compute: SHA-256 (50x loop? 100 iterations via while!)
        sh_ax = os.path.join(td, "sh.ax")
        open(sh_ax, "w").write('mod sh;\nfn main() -> i64 eff [io.write, crypto] {\n  sha256_hex("The quick brown fox jumps over the lazy dog");\n  return 0;\n}\n')
        sh_bin = os.path.join(td, "sh")
        sh_bms = build_ax(sh_ax, sh_bin, td, "sh")
        results["sustained_compute"]["sha256_single"] = {"size_bytes": os.path.getsize(sh_bin), "build_ms": sh_bms, **bench_cmd([sh_bin], 21)}

        # 6. Sustained Compute: JSON Parse (10,000 extractions)
        js_ax = os.path.join(td, "js.ax")
        open(js_ax, "w").write('mod js;\nfn main() -> i64 eff [io.write] {\n  let mut acc: i64 = 0;\n  let mut i: i64 = 0;\n  while i < 10000 {\n    acc = acc + json_get_int("{\\"id\\": 42, \\"port\\": 8080, \\"ok\\": 1}", "port");\n    i = i + 1;\n  }\n  print(acc);\n  return 0;\n}\n')
        js_bin = os.path.join(td, "js")
        js_bms = build_ax(js_ax, js_bin, td, "js")
        results["sustained_compute"]["json_parse_10k"] = {"size_bytes": os.path.getsize(js_bin), "build_ms": js_bms, **bench_cmd([js_bin], 15)}

    with open("benchmarks/v5_results.json", "w") as f:
        json.dump(results, f, indent=2)
    print(json.dumps(results, indent=2))

if __name__ == "__main__":
    main()
