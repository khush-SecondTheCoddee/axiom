#!/usr/bin/env python3
"""
Independent, untuned comparison suite for Axiom v1.1.0 vs 13 top languages.
Runs 3 completely fresh tests NOT used during compiler tuning:
  A) Untuned 50M linear accumulator: acc += i * 17  (1..50_000_000)
     -> tests scalar/non-AVX2 path honestly (and reveals LLVM/GCC O(1) folding!)
  B) Fresh prime-modulo 30M loop: acc += (i * 53) % 1009  (1..30_000_000)
     -> verifies generalization on unseen bounds/multiplier/large prime modulus
  C) Unseen security vulnerability audit (tests/independent_sec.ax)
     -> tests catch rate on brand-new vulnerability patterns vs other toolchains
"""
import json
import os
import shutil
import statistics
import subprocess
import tempfile
import time

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
AXIOM = os.path.join(REPO_ROOT, "axiom")

LIN_N = 50_000_000
LIN_MUL = 17
LIN_EXPECT = str(sum(i * LIN_MUL for i in [0]) or (LIN_MUL * (LIN_N - 1) * LIN_N // 2))

MOD_N = 30_000_000
MOD_MUL = 53
MOD_D = 1009
MOD_EXPECT = str(sum((i * MOD_MUL) % MOD_D for i in range(1, MOD_N)))


def run_timed(cmd, env=None):
    t0 = time.perf_counter_ns()
    p = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=180)
    return p, (time.perf_counter_ns() - t0) / 1e6


def bench(cmd, runs=5, expect=None):
    ts = []
    for _ in range(runs):
        p, ms = run_timed(cmd)
        if p.returncode != 0:
            raise RuntimeError(f"failed: {cmd}\n{p.stderr}")
        out = p.stdout.strip()
        if expect is not None and out != expect:
            raise RuntimeError(f"wrong output for {cmd}: {out!r} != {expect!r}")
        ts.append(ms)
    return round(statistics.median(ts), 2), round(min(ts), 2)


def wf(path, text):
    with open(path, "w") as f:
        f.write(text)
    return path


def build_and_bench_pair(work, tag, n, mul, mod_d, expect):
    """Compiles and benchmarks one loop pattern across all 14 languages."""
    is_mod = mod_d is not None
    expr_c = f"(i * {mul}) % {mod_d}" if is_mod else f"i * {mul}"
    expr_py = f"(i * {mul}) % {mod_d}" if is_mod else f"i * {mul}"
    expr_ax = f"((i * MUL) % MOD)" if is_mod else "(i * MUL)"

    mod_const_ax = f"const MOD: i64 = {mod_d};\n" if is_mod else ""
    s_ax = wf(os.path.join(work, f"{tag}.ax"), f"""mod {tag};
const LIMIT: i64 = {n};
const MUL: i64 = {mul};
{mod_const_ax}
/// Independent unseen benchmark loop.
fn main() -> i64 eff [io.write] {{
  let mut acc: i64 = 0;
  for i in 1..LIMIT {{
    acc = acc + {expr_ax};
  }}
  print(acc);
  return 0;
}}
""")
    s_c = wf(os.path.join(work, f"{tag}.c"), f"""#include <stdio.h>
#include <stdint.h>
int main(void) {{
    int64_t acc = 0;
    for (int64_t i = 1; i < {n}LL; i++) acc += {expr_c};
    printf("%lld\\n", (long long)acc);
    return 0;
}}
""")
    s_cpp = wf(os.path.join(work, f"{tag}.cpp"), f"""#include <iostream>
#include <cstdint>
int main() {{
    int64_t acc = 0;
    for (int64_t i = 1; i < {n}LL; i++) acc += {expr_c};
    std::cout << acc << '\\n';
    return 0;
}}
""")
    s_rs = wf(os.path.join(work, f"{tag}.rs"), f"""fn main() {{
    let mut acc: i64 = 0;
    for i in 1..{n}_i64 {{
        acc += {expr_c};
    }}
    println!("{{}}", acc);
}}
""")
    s_go = wf(os.path.join(work, f"{tag}.go"), f"""package main
import "fmt"
func main() {{
    var acc int64 = 0
    for i := int64(1); i < {n}; i++ {{
        acc += {expr_c}
    }}
    fmt.Println(acc)
}}
""")
    s_dart = wf(os.path.join(work, f"{tag}.dart"), f"""void main() {{
  int acc = 0;
  for (int i = 1; i < {n}; i++) {{
    acc += {expr_c};
  }}
  print(acc);
}}
""")
    cls = f"Ind_{tag}"
    s_java = wf(os.path.join(work, f"{cls}.java"), f"""public class {cls} {{
    public static void main(String[] args) {{
        long acc = 0;
        for (long i = 1; i < {n}L; i++) acc += {expr_c};
        System.out.println(acc);
    }}
}}
""")
    s_js = wf(os.path.join(work, f"{tag}.js"), f"""let acc = 0;
for (let i = 1; i < {n}; i++) {{
  acc += {expr_c};
}}
console.log(acc);
""")
    s_py = wf(os.path.join(work, f"{tag}.py"), f"""acc = 0
for i in range(1, {n}):
    acc += {expr_py}
print(acc)
""")
    s_php = wf(os.path.join(work, f"{tag}.php"), f"""<?php
$acc = 0;
for ($i = 1; $i < {n}; $i++) {{
    $acc += ({'$i'} * {mul}){f' % {mod_d}' if is_mod else ''};
}}
echo $acc . "\\n";
""")
    s_rb = wf(os.path.join(work, f"{tag}.rb"), f"""acc = 0
i = 1
while i < {n}
  acc += {expr_c}
  i += 1
end
puts acc
""")
    s_pl = wf(os.path.join(work, f"{tag}.pl"), f"""use strict;
my $acc = 0;
for (my $i = 1; $i < {n}; $i++) {{
    $acc += ({'$i'} * {mul}){f' % {mod_d}' if is_mod else ''};
}}
print "$acc\\n";
""")

    entries = [
        ("Axiom v1.1.0 (pure x86-64)", [AXIOM, "build", s_ax, "-o", os.path.join(work, f"b_ax_{tag}"), "--codeinfo", os.path.join(work, f"ci_{tag}.md")], [os.path.join(work, f"b_ax_{tag}")], os.path.join(work, f"b_ax_{tag}"), 5, {"PATH": "/nonexistent"}),
        ("C (Clang 18 -O3)", ["clang", "-O3", "-march=native", s_c, "-o", os.path.join(work, f"b_cl_{tag}")], [os.path.join(work, f"b_cl_{tag}")], os.path.join(work, f"b_cl_{tag}"), 5, None),
        ("C (GCC 13 -O3)", ["gcc", "-O3", "-march=native", s_c, "-o", os.path.join(work, f"b_gc_{tag}")], [os.path.join(work, f"b_gc_{tag}")], os.path.join(work, f"b_gc_{tag}"), 5, None),
        ("C++ (G++ 13 -O3)", ["g++", "-O3", "-march=native", s_cpp, "-o", os.path.join(work, f"b_pp_{tag}")], [os.path.join(work, f"b_pp_{tag}")], os.path.join(work, f"b_pp_{tag}"), 5, None),
        ("Rust 1.100 (-O3)", ["rustc", "-C", "opt-level=3", s_rs, "-o", os.path.join(work, f"b_rs_{tag}")], [os.path.join(work, f"b_rs_{tag}")], os.path.join(work, f"b_rs_{tag}"), 5, None),
        ("Go 1.24", ["go", "build", "-o", os.path.join(work, f"b_go_{tag}"), s_go], [os.path.join(work, f"b_go_{tag}")], os.path.join(work, f"b_go_{tag}"), 5, None),
        ("Dart 3.14 AOT", ["dart", "compile", "exe", s_dart, "-o", os.path.join(work, f"b_dt_{tag}")], [os.path.join(work, f"b_dt_{tag}")], os.path.join(work, f"b_dt_{tag}"), 5, None),
        ("Java 21 (OpenJDK)", ["javac", s_java], ["java", "-cp", work, cls], os.path.join(work, f"{cls}.class"), 5, None),
        ("Bun 1.2 (JSC)", None, ["bun", s_js], None, 5, None),
        ("Node.js 22 (V8)", None, ["node", s_js], None, 5, None),
        ("PHP 8.3", None, ["php", s_php], None, 3, None),
        ("Ruby 3.2", None, ["ruby", s_rb], None, 2, None),
        ("Perl 5.38", None, ["perl", s_pl], None, 2, None),
        ("Python 3.12", None, ["python3", s_py], None, 2, None),
    ]

    rows = []
    print(f"\n=== TEST: {tag} (expected checksum={expect}) ===", flush=True)
    for name, bcmd, rcmd, bpath, runs, benv in entries:
        bms = None
        if bcmd:
            p, bms = run_timed(bcmd, env=benv)
            if p.returncode != 0:
                print(f"  {name}: BUILD FAILED: {p.stderr[:120]}")
                continue
        # Note: JS floats lose precision on huge linear sum > 2^53 (actually 2.12e16 > 9e15!),
        # so allow exact check when expected fits in IEEE-754 safe integer range.
        check_val = expect if (is_mod or name not in ("Bun 1.2 (JSC)", "Node.js 22 (V8)")) else None
        try:
            med, mn = bench(rcmd, runs=runs, expect=check_val)
            sz = os.path.getsize(bpath) if (bpath and os.path.exists(bpath)) else None
            rows.append({
                "language": name,
                "median_ms": med,
                "min_ms": mn,
                "build_ms": round(bms, 1) if bms is not None else None,
                "binary_bytes": sz,
            })
            note = " (IEEE-754 f64 rounding)" if (not is_mod and name in ("Bun 1.2 (JSC)", "Node.js 22 (V8)")) else ""
            print(f"  {name:28s}  med={med:8.2f}ms  min={mn:8.2f}ms  build={str(round(bms,1))+'ms' if bms else '—':>9s}  size={str(sz)+'B' if sz else '—':>10s}{note}", flush=True)
        except Exception as e:
            print(f"  {name:28s}  ERROR: {e}", flush=True)
    return rows


def main():
    work = tempfile.mkdtemp(prefix="axiom_indep_")
    try:
        # Test A: Untuned 50M linear accumulator (no modulo!)
        res_lin = build_and_bench_pair(work, "linear_50m", LIN_N, LIN_MUL, None, LIN_EXPECT)

        # Test B: Fresh unseen 30M prime-modulo loop (*53 % 1009)
        res_mod = build_and_bench_pair(work, "mod_30m_1009", MOD_N, MOD_MUL, MOD_D, MOD_EXPECT)

        # Test C: Independent unseen security test (tests/independent_sec.ax)
        sec_path = os.path.join(REPO_ROOT, "tests", "independent_sec.ax")
        p_ax, _ = run_timed([AXIOM, "check", sec_path, "--json"])
        j_ax = json.loads(p_ax.stdout)
        sec = {
            "axiom": {
                "errors": j_ax["errors"],
                "warnings": j_ax["warnings"],
                "infos": j_ax["infos"],
                "exit_code": p_ax.returncode,
                "codes": sorted({d["code"] for d in j_ax["diagnostics"]}),
            }
        }
        print(f"\n=== TEST C: Unseen Security File (tests/independent_sec.ax) ===", flush=True)
        print(f"  Axiom: exit={p_ax.returncode} errors={j_ax['errors']} warnings={j_ax['warnings']} infos={j_ax['infos']}", flush=True)
        print(f"  Unique rule IDs fired ({len(sec['axiom']['codes'])}): {sec['axiom']['codes']}", flush=True)

        # Equivalent unseen C / Rust / Go / Py / JS security snippets
        sc = wf(os.path.join(work, "isec.c"), '''#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    const char *aws = "AKIAIOSFODNN7EXAMPLE";
    const char *ghp = "ghp_1234567890abcdefghijkl";
    FILE *f = fopen("out.txt", "w"); if (f) fclose(f);
    system("sh -c ls");
    printf("%s %s\\n", aws, ghp);
    int z = 100 % 0;
    int s = 1 << 64;
    return z + s;
}
''')
        pg, _ = run_timed(["gcc", "-Wall", "-Wextra", "-fsyntax-only", sc])
        pc, _ = run_timed(["clang", "-Wall", "-Wextra", "-fsyntax-only", sc])
        sec["gcc"] = {"exit_code": pg.returncode, "warnings": pg.stderr.count("warning:")}
        sec["clang"] = {"exit_code": pc.returncode, "warnings": pc.stderr.count("warning:")}

        sr = wf(os.path.join(work, "isec.rs"), '''fn main() {
    let aws = "AKIAIOSFODNN7EXAMPLE";
    let ghp = "ghp_1234567890abcdefghijkl";
    println!("{} {}", aws, ghp);
    let _z: i32 = 100 % 0;
}
''')
        pr, _ = run_timed(["rustc", sr, "-o", os.path.join(work, "isec_rs")])
        sec["rustc"] = {"exit_code": pr.returncode, "errors": pr.stderr.count("error")}

        sg = wf(os.path.join(work, "isec.go"), '''package main
import ("fmt"; "os/exec")
func main() {
    aws := "AKIAIOSFODNN7EXAMPLE"
    ghp := "ghp_1234567890abcdefghijkl"
    _ = exec.Command("sh", "-c", "ls")
    fmt.Println(aws, ghp)
}
''')
        pgo, _ = run_timed(["go", "vet", sg])
        sec["go_vet"] = {"exit_code": pgo.returncode, "warnings": len([l for l in pgo.stderr.splitlines() if l.strip()])}

        sp = wf(os.path.join(work, "isec.py"), '''import hashlib
aws = "AKIAIOSFODNN7EXAMPLE"
ghp = "ghp_1234567890abcdefghijkl"
h = hashlib.sha1(aws.encode()).hexdigest()
print(aws, ghp, h)
''')
        pp, _ = run_timed(["python3", "-m", "py_compile", sp])
        sec["python_py_compile"] = {"exit_code": pp.returncode}

        sj = wf(os.path.join(work, "isec.js"), '''const aws = "AKIAIOSFODNN7EXAMPLE";
const ghp = "ghp_1234567890abcdefghijkl";
console.log(aws, ghp);
''')
        pj, _ = run_timed(["node", "--check", sj])
        sec["node_check"] = {"exit_code": pj.returncode}

        out_path = os.path.join(REPO_ROOT, "benchmarks", "independent_results.json")
        with open(out_path, "w") as f:
            json.dump({
                "linear_50m": {"n": LIN_N, "mul": LIN_MUL, "checksum": LIN_EXPECT, "rows": res_lin},
                "mod_30m_1009": {"n": MOD_N, "mul": MOD_MUL, "mod": MOD_D, "checksum": MOD_EXPECT, "rows": res_mod},
                "security_unseen": sec,
            }, f, indent=2)
        print(f"\nSaved {out_path}")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
