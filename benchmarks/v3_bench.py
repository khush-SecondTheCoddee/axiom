#!/usr/bin/env python3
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

def main():
    os.makedirs("benchmarks", exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ax_v3_bench_") as td:
        results = {"version": "4.0.0", "compiler_bytes": os.path.getsize("./axiom"), "targets": {}}

        # 1. Cold-start (machine_demo.ax)
        demo_bin = os.path.join(td, "demo_x64")
        t0 = time.perf_counter()
        subprocess.run(["./axiom", "build", "examples/machine_demo.ax", "-o", demo_bin, "--codeinfo", os.path.join(td, "D.md")], check=True, stdout=subprocess.DEVNULL)
        build_ms = (time.perf_counter() - t0) * 1000.0
        cold = bench_cmd([demo_bin], runs=25)
        results["cold_start_x64"] = {"size_bytes": os.path.getsize(demo_bin), "build_ms": round(build_ms, 3), **cold}

        # 2. ARM64 & WASM sizes
        a64_bin = os.path.join(td, "demo_a64")
        subprocess.run(["./axiom", "build", "examples/machine_demo.ax", "-o", a64_bin, "--target", "arm64", "--codeinfo", os.path.join(td, "A.md")], check=True, stdout=subprocess.DEVNULL)
        wasm_bin = os.path.join(td, "demo.wasm")
        subprocess.run(["./axiom", "build", "examples/machine_demo.ax", "-o", wasm_bin, "--target", "wasm", "--codeinfo", os.path.join(td, "W.md")], check=True, stdout=subprocess.DEVNULL)
        results["targets"] = {
            "x86_64_elf64_bytes": os.path.getsize(demo_bin),
            "arm64_elf64_bytes": os.path.getsize(a64_bin),
            "wasi_wasm_bytes": os.path.getsize(wasm_bin),
        }

        # 3. Modular compute (20M loop, AVX2 + forced x86-64-v1 fallback)
        sum_bin = os.path.join(td, "bench_sum")
        t0 = time.perf_counter()
        subprocess.run(["./axiom", "build", "benchmarks/bench_sum.ax", "-o", sum_bin, "--codeinfo", os.path.join(td, "S.md")], check=True, stdout=subprocess.DEVNULL)
        sum_build_ms = (time.perf_counter() - t0) * 1000.0
        avx = bench_cmd([sum_bin], runs=11)
        data = bytearray(open(sum_bin, "rb").read())
        idx = data.find(b"\x0f\xa2")
        assert idx > 0
        data[idx:idx+2] = b"\x31\xc0"
        v1_bin = os.path.join(td, "bench_sum_v1")
        open(v1_bin, "wb").write(data)
        os.chmod(v1_bin, 0o755)
        v1 = bench_cmd([v1_bin], runs=7)
        results["mod_20m_avx2"] = {"size_bytes": os.path.getsize(sum_bin), "build_ms": round(sum_build_ms, 3), **avx}
        results["mod_20m_x86_64_v1_fallback"] = v1

        # 4. Linear sum O(1) folding (50M * 17)
        lin_ax = os.path.join(td, "lin50m.ax")
        open(lin_ax, "w").write("mod lin;\nfn main() -> i64 eff [io.write] {\n  let mut acc: i64 = 0;\n  for i in 1..50000001 {\n    acc = acc + i * 17;\n  }\n  print(acc);\n  return 0;\n}\n")
        lin_bin = os.path.join(td, "lin50m")
        subprocess.run(["./axiom", "build", lin_ax, "-o", lin_bin, "--codeinfo", os.path.join(td, "L.md")], check=True, stdout=subprocess.DEVNULL)
        results["linear_50m_o1"] = {"size_bytes": os.path.getsize(lin_bin), **bench_cmd([lin_bin], runs=21)}

        # 5. Constant folding + branchless const_time_eq sizes
        ct_ax = os.path.join(td, "ct.ax")
        open(ct_ax, "w").write('mod ct;\nfn main() -> i64 eff [io.write] {\n  print(const_time_eq("secret_token", "secret_token"));\n  return 0;\n}\n')
        ct_bin = os.path.join(td, "ct")
        subprocess.run(["./axiom", "build", ct_ax, "-o", ct_bin, "--codeinfo", os.path.join(td, "C.md")], check=True, stdout=subprocess.DEVNULL)
        results["const_time_eq_bytes"] = os.path.getsize(ct_bin)

    out_path = "benchmarks/v3_results.json"
    with open(out_path, "w") as f:
        json.dump(results, f, indent=2)
    print(json.dumps(results, indent=2))

if __name__ == "__main__":
    main()
