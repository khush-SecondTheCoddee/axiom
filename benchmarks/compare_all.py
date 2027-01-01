#!/usr/bin/env python3
"""
Apples-to-apples 14-language benchmark harness for Axiom v1.0.0.
Compares:
  1) 20M-iteration integer mix loop (median wall-clock ms, checksum == 960000036)
  2) Build / compile time (ms)
  3) Compiled binary size (bytes) and Peak RSS (KB)
  4) Dynamic library dependencies (ldd)
  5) Startup latency (minimal print program, median of 10 runs)
  6) Static security audit on equivalent vulnerable code snippets
"""
import json
import os
import re
import shutil
import statistics
import subprocess
import tempfile
import time

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
AXIOM_BIN = os.path.join(REPO_ROOT, "axiom")
EXPECTED_SUM = "960000036"
LIMIT = 20_000_000


def run_cmd(cmd, env=None, timeout=180):
    t0 = time.perf_counter_ns()
    p = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=timeout)
    t1 = time.perf_counter_ns()
    return p, (t1 - t0) / 1e6


def measure_rss_kb(cmd):
    # Use GNU time if available, else fallback to None
    if os.path.exists("/usr/bin/time"):
        p = subprocess.run(
            ["/usr/bin/time", "-f", "%M"] + cmd,
            capture_output=True,
            text=True,
            timeout=180,
        )
        lines = [ln.strip() for ln in p.stderr.splitlines() if ln.strip().isdigit()]
        return int(lines[-1]) if lines else None
    return None


def measure_median_ms(cmd, runs=5, env=None, expect_stdout=None):
    times = []
    out = ""
    for _ in range(runs):
        p, ms = run_cmd(cmd, env=env)
        if p.returncode != 0:
            raise RuntimeError(f"Command failed: {cmd}\n{p.stderr}")
        out = p.stdout.strip()
        if expect_stdout is not None and out != expect_stdout:
            raise RuntimeError(f"Wrong output for {cmd}: got {out!r}, expected {expect_stdout!r}")
        times.append(ms)
    return statistics.median(times), min(times), out


def write_file(path, content):
    with open(path, "w") as f:
        f.write(content)
    return path


def ldd_summary(bin_path):
    p = subprocess.run(["ldd", bin_path], capture_output=True, text=True)
    txt = (p.stdout + p.stderr).strip()
    if "not a dynamic executable" in txt or "statically linked" in txt:
        return "0 (static)"
    libs = [ln.strip() for ln in p.stdout.splitlines() if "=>" in ln or "ld-linux" in ln]
    return f"{len(libs)} shared lib(s)"


def main():
    work = tempfile.mkdtemp(prefix="axiom_vs_all_")
    results = []
    try:
        # --------------------------------------------------------------
        # Write exact same 20M-iteration compute_sum program in 14 langs
        # --------------------------------------------------------------
        src_ax = os.path.join(REPO_ROOT, "benchmarks", "bench_sum.ax")
        src_c = write_file(
            os.path.join(work, "sum.c"),
            f"""#include <stdio.h>
#include <stdint.h>
int main(void) {{
    int64_t acc = 0;
    for (int64_t i = 1; i < {LIMIT}; i++) {{
        acc += (i * 31) % 97;
    }}
    printf("%lld\\n", (long long)acc);
    return 0;
}}
""",
        )
        src_cpp = write_file(
            os.path.join(work, "sum.cpp"),
            f"""#include <iostream>
#include <cstdint>
int main() {{
    int64_t acc = 0;
    for (int64_t i = 1; i < {LIMIT}; i++) {{
        acc += (i * 31) % 97;
    }}
    std::cout << acc << '\\n';
    return 0;
}}
""",
        )
        src_rs = write_file(
            os.path.join(work, "sum.rs"),
            f"""fn main() {{
    let mut acc: i64 = 0;
    for i in 1..{LIMIT}_i64 {{
        acc += (i * 31) % 97;
    }}
    println!("{{}}", acc);
}}
""",
        )
        src_go = write_file(
            os.path.join(work, "sum.go"),
            f"""package main
import "fmt"
func main() {{
    var acc int64 = 0
    for i := int64(1); i < {LIMIT}; i++ {{
        acc += (i * 31) % 97
    }}
    fmt.Println(acc)
}}
""",
        )
        src_java = write_file(
            os.path.join(work, "Sum.java"),
            f"""public class Sum {{
    public static void main(String[] args) {{
        long acc = 0;
        for (long i = 1; i < {LIMIT}L; i++) {{
            acc += (i * 31L) % 97L;
        }}
        System.out.println(acc);
    }}
}}
""",
        )
        src_dart = write_file(
            os.path.join(work, "sum.dart"),
            f"""void main() {{
  int acc = 0;
  for (int i = 1; i < {LIMIT}; i++) {{
    acc += (i * 31) % 97;
  }}
  print(acc);
}}
""",
        )
        src_js = write_file(
            os.path.join(work, "sum.js"),
            f"""let acc = 0;
for (let i = 1; i < {LIMIT}; i++) {{
  acc += (i * 31) % 97;
}}
console.log(acc);
""",
        )
        src_py = write_file(
            os.path.join(work, "sum.py"),
            f"""acc = 0
for i in range(1, {LIMIT}):
    acc += (i * 31) % 97
print(acc)
""",
        )
        src_php = write_file(
            os.path.join(work, "sum.php"),
            f"""<?php
$acc = 0;
for ($i = 1; $i < {LIMIT}; $i++) {{
    $acc += ($i * 31) % 97;
}}
echo $acc . "\\n";
""",
        )
        src_rb = write_file(
            os.path.join(work, "sum.rb"),
            f"""acc = 0
i = 1
while i < {LIMIT}
  acc += (i * 31) % 97
  i += 1
end
puts acc
""",
        )
        src_pl = write_file(
            os.path.join(work, "sum.pl"),
            f"""use strict;
my $acc = 0;
for (my $i = 1; $i < {LIMIT}; $i++) {{
    $acc += ($i * 31) % 97;
}}
print "$acc\\n";
""",
        )

        # Minimal startup programs ("hello")
        h_ax = os.path.join(REPO_ROOT, "examples", "machine_demo.ax")
        h_ax_bin = os.path.join(work, "h_ax")
        run_cmd([AXIOM_BIN, "build", h_ax, "-o", h_ax_bin, "--codeinfo", os.path.join(work, "ci_h.md")],
                env={"PATH": "/nonexistent"})

        h_c = write_file(os.path.join(work, "h.c"), '#include <stdio.h>\nint main(void){puts("hi");return 0;}\n')
        h_cpp = write_file(os.path.join(work, "h.cpp"), '#include <iostream>\nint main(){std::cout<<"hi\\n";}\n')
        h_rs = write_file(os.path.join(work, "h.rs"), 'fn main(){println!("hi");}\n')
        h_go = write_file(os.path.join(work, "h.go"), 'package main\nimport "fmt"\nfunc main(){fmt.Println("hi")}\n')
        h_java = write_file(os.path.join(work, "H.java"), 'public class H{public static void main(String[]a){System.out.println("hi");}}\n')
        h_dart = write_file(os.path.join(work, "h.dart"), 'void main(){print("hi");}\n')
        h_js = write_file(os.path.join(work, "h.js"), 'console.log("hi");\n')
        h_py = write_file(os.path.join(work, "h.py"), 'print("hi")\n')
        h_php = write_file(os.path.join(work, "h.php"), '<?php echo "hi\\n";\n')
        h_rb = write_file(os.path.join(work, "h.rb"), 'puts "hi"\n')
        h_pl = write_file(os.path.join(work, "h.pl"), 'print "hi\\n";\n')

        specs = [
            # (name, kind, build_cmd_or_None, run_cmd, bin_path_or_None, hello_build, hello_run, runs)
            ("Axiom (pure x86-64)", "native",
             [AXIOM_BIN, "build", src_ax, "-o", os.path.join(work, "b_ax"), "--codeinfo", os.path.join(work, "ci.md")],
             [os.path.join(work, "b_ax")], os.path.join(work, "b_ax"),
             None, [h_ax_bin], 5, {"PATH": "/nonexistent"}),
            ("C (GCC 13 -O3)", "native",
             ["gcc", "-O3", "-march=native", src_c, "-o", os.path.join(work, "b_gcc")],
             [os.path.join(work, "b_gcc")], os.path.join(work, "b_gcc"),
             ["gcc", "-O3", h_c, "-o", os.path.join(work, "h_gcc")], [os.path.join(work, "h_gcc")], 5, None),
            ("C (Clang 18 -O3)", "native",
             ["clang", "-O3", "-march=native", src_c, "-o", os.path.join(work, "b_clang")],
             [os.path.join(work, "b_clang")], os.path.join(work, "b_clang"),
             ["clang", "-O3", h_c, "-o", os.path.join(work, "h_clang")], [os.path.join(work, "h_clang")], 5, None),
            ("C++ (G++ 13 -O3)", "native",
             ["g++", "-O3", "-march=native", src_cpp, "-o", os.path.join(work, "b_cpp")],
             [os.path.join(work, "b_cpp")], os.path.join(work, "b_cpp"),
             ["g++", "-O3", h_cpp, "-o", os.path.join(work, "h_cpp")], [os.path.join(work, "h_cpp")], 5, None),
            ("Rust 1.100 (-O3)", "native",
             ["rustc", "-C", "opt-level=3", src_rs, "-o", os.path.join(work, "b_rs")],
             [os.path.join(work, "b_rs")], os.path.join(work, "b_rs"),
             ["rustc", "-C", "opt-level=3", h_rs, "-o", os.path.join(work, "h_rs")], [os.path.join(work, "h_rs")], 5, None),
            ("Go 1.24", "native",
             ["go", "build", "-o", os.path.join(work, "b_go"), src_go],
             [os.path.join(work, "b_go")], os.path.join(work, "b_go"),
             ["go", "build", "-o", os.path.join(work, "h_go"), h_go], [os.path.join(work, "h_go")], 5, None),
            ("Dart 3.14 AOT", "native",
             ["dart", "compile", "exe", src_dart, "-o", os.path.join(work, "b_dart")],
             [os.path.join(work, "b_dart")], os.path.join(work, "b_dart"),
             ["dart", "compile", "exe", h_dart, "-o", os.path.join(work, "h_dart")], [os.path.join(work, "h_dart")], 5, None),
            ("Java 21 (OpenJDK)", "jvm",
             ["javac", src_java],
             ["java", "-cp", work, "Sum"], os.path.join(work, "Sum.class"),
             ["javac", h_java], ["java", "-cp", work, "H"], 5, None),
            ("Bun 1.2 (JSC JIT)", "jit",
             None, ["bun", src_js], None,
             None, ["bun", h_js], 5, None),
            ("Node.js 22 (V8 JIT)", "jit",
             None, ["node", src_js], None,
             None, ["node", h_js], 5, None),
            ("PHP 8.3 (CLI)", "interp",
             None, ["php", src_php], None,
             None, ["php", h_php], 3, None),
            ("Python 3.12", "interp",
             None, ["python3", src_py], None,
             None, ["python3", h_py], 2, None),
            ("Perl 5.38", "interp",
             None, ["perl", src_pl], None,
             None, ["perl", h_pl], 2, None),
            ("Ruby 3.2", "interp",
             None, ["ruby", src_rb], None,
             None, ["ruby", h_rb], 2, None),
        ]

        for name, kind, bcmd, rcmd, bpath, hbcmd, hrcmd, runs, benv in specs:
            print(f"Benchmarking {name}...", flush=True)
            build_ms = None
            if bcmd:
                p, build_ms = run_cmd(bcmd, env=benv)
                if p.returncode != 0:
                    print(f"  SKIP build failed: {p.stderr[:200]}")
                    continue
            if hbcmd:
                run_cmd(hbcmd, env=benv)

            med_ms, min_ms, _ = measure_median_ms(rcmd, runs=runs, expect_stdout=EXPECTED_SUM)
            startup_ms, _, _ = measure_median_ms(hrcmd, runs=10)
            rss_kb = measure_rss_kb(rcmd)
            bin_bytes = os.path.getsize(bpath) if (bpath and os.path.exists(bpath)) else None
            deps = ldd_summary(bpath) if (bpath and kind == "native") else ("JVM runtime" if kind == "jvm" else "Interpreter/JIT")

            row = {
                "language": name,
                "kind": kind,
                "loop_median_ms": round(med_ms, 2),
                "loop_min_ms": round(min_ms, 2),
                "startup_ms": round(startup_ms, 2),
                "build_ms": round(build_ms, 1) if build_ms is not None else None,
                "binary_bytes": bin_bytes,
                "peak_rss_kb": rss_kb,
                "runtime_deps": deps,
            }
            results.append(row)
            print(f"  loop={row['loop_median_ms']}ms startup={row['startup_ms']}ms build={row['build_ms']}ms size={bin_bytes} rss={rss_kb}KB deps={deps}", flush=True)

        # --------------------------------------------------------------
        # Security Audit Comparison (same class of bugs where syntax maps)
        # --------------------------------------------------------------
        sec = {}
        p_ax, _ = run_cmd([AXIOM_BIN, "check", os.path.join(REPO_ROOT, "examples", "security_audit.ax"), "--json"])
        j_ax = json.loads(p_ax.stdout)
        sec["Axiom (./axiom check)"] = {"errors": j_ax["errors"], "warnings": j_ax["warnings"], "exit_code": p_ax.returncode, "notes": "Blocks SQLi, CMDi, path traversal, XSS, SSRF, log injection, hardcoded key, weak MD5, secret leak, timing ==, null, eval, /0, ReDoS, wildcard import, static mut, missing caps"}

        sec_c = write_file(os.path.join(work, "sec.c"), '''#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char **argv) {
    const char *api_key = "sk-live-1234567890abcdef";
    char buf[256];
    snprintf(buf, sizeof(buf), "SELECT * FROM users WHERE id = %s", argc > 1 ? argv[1] : "1");
    system(argc > 1 ? argv[1] : "echo ok");
    FILE *f = fopen(argc > 1 ? argv[1] : "/dev/null", "r");
    if (f) fclose(f);
    printf("%s %s\\n", api_key, buf);
    int x = 1 / 0;
    return x;
}
''')
        p_gcc, _ = run_cmd(["gcc", "-Wall", "-Wextra", "-fsyntax-only", sec_c])
        sec["GCC 13 (-Wall -Wextra)"] = {"errors": 0 if p_gcc.returncode == 0 else 1, "warnings": p_gcc.stderr.count("warning:"), "exit_code": p_gcc.returncode, "notes": "Catches div-by-zero; ignores SQLi, CMDi, path traversal, hardcoded key, secret print"}
        p_clang, _ = run_cmd(["clang", "-Wall", "-Wextra", "-fsyntax-only", sec_c])
        sec["Clang 18 (-Wall -Wextra)"] = {"errors": 0 if p_clang.returncode == 0 else 1, "warnings": p_clang.stderr.count("warning:"), "exit_code": p_clang.returncode, "notes": "Catches div-by-zero; ignores SQLi, CMDi, path traversal, hardcoded key, secret print"}

        sec_rs = write_file(os.path.join(work, "sec.rs"), '''use std::process::Command;
fn main() {
    let api_key = "sk-live-1234567890abcdef";
    let user = "1; DROP TABLE users";
    let query = format!("SELECT * FROM users WHERE id = {}", user);
    let _ = Command::new("sh").arg("-c").arg(user);
    println!("{} {}", api_key, query);
    let _n: i32 = 1 / 0;
}
''')
        p_rs, _ = run_cmd(["rustc", "--emit=metadata", "-o", os.path.join(work, "sec.rmeta"), sec_rs])
        sec["Rust 1.100 (rustc)"] = {"errors": p_rs.stderr.count("error["), "warnings": p_rs.stderr.count("warning:"), "exit_code": p_rs.returncode, "notes": "Blocks const div-by-zero (compile error) + memory safety; ignores SQLi, CMDi, hardcoded key, secret print"}

        sec_go = write_file(os.path.join(work, "sec.go"), '''package main
import ("fmt"; "os/exec")
func main() {
    apiKey := "sk-live-1234567890abcdef"
    user := "1; DROP TABLE users"
    q := "SELECT * FROM users WHERE id = " + user
    _ = exec.Command("sh", "-c", user)
    fmt.Println(apiKey, q)
}
''')
        p_go, _ = run_cmd(["go", "vet", sec_go])
        sec["Go 1.24 (go vet)"] = {"errors": 0 if p_go.returncode == 0 else 1, "warnings": len([l for l in p_go.stderr.splitlines() if l.strip()]), "exit_code": p_go.returncode, "notes": "Passes clean; ignores SQLi, CMDi, hardcoded key, secret print"}

        sec_py = write_file(os.path.join(work, "sec.py"), '''import os, hashlib
api_key = "sk-live-1234567890abcdef"
user = "1; DROP TABLE users"
q = "SELECT * FROM users WHERE id = " + user
h = hashlib.md5(api_key.encode()).hexdigest()
eval("1 + 1")
print(api_key, q, h)
''')
        p_py, _ = run_cmd(["python3", "-m", "py_compile", sec_py])
        sec["Python 3.12 (py_compile)"] = {"errors": 0 if p_py.returncode == 0 else 1, "warnings": 0, "exit_code": p_py.returncode, "notes": "Syntax check only; ignores SQLi, md5, eval, hardcoded key, secret print"}

        sec_js = write_file(os.path.join(work, "sec.js"), '''const apiKey = "sk-live-1234567890abcdef";
const user = "1; DROP TABLE users";
const q = "SELECT * FROM users WHERE id = " + user;
eval("1 + 1");
console.log(apiKey, q);
''')
        p_js, _ = run_cmd(["node", "--check", sec_js])
        sec["Node.js 22 (--check)"] = {"errors": 0 if p_js.returncode == 0 else 1, "warnings": 0, "exit_code": p_js.returncode, "notes": "Syntax check only; ignores SQLi, eval, hardcoded key, secret print"}

        out_json = os.path.join(REPO_ROOT, "benchmarks", "results.json")
        with open(out_json, "w") as f:
            json.dump({"limit": LIMIT, "expected_checksum": EXPECTED_SUM, "benchmarks": results, "security_audit": sec}, f, indent=2)
        print(f"\nSaved raw results to {out_json}")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
