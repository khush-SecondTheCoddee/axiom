use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, exit};

use axiom::analyze_source;
use axiom::checks::{lookup_check, Severity, CHECKS};
use axiom::codegen::{BuildProfile, Codegen};
use axiom::fixer::{apply_fixes, format_source};
use axiom::human::generate_codeinfo_md;
use axiom::json::json_str;
use axiom::native::NativeCompiler;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Backend {
    Native, // Default: direct pure-Rust x86-64 static ELF64 machine code (zero external tools!)
    C,      // Optional: C11 backend via clang/gcc -O3
}

impl Backend {
    fn label(self) -> &'static str {
        match self {
            Backend::Native => "Standalone x86-64 ELF64 machine code (zero external tools, zero libc)",
            Backend::C => "C11 optimizing backend (clang/gcc -O3 -march=native)",
        }
    }
    fn short(self) -> &'static str {
        match self {
            Backend::Native => "native",
            Backend::C => "c",
        }
    }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        print_usage();
        exit(1);
    }

    match args[1].as_str() {
        "check" => cmd_check(&args[2..]),
        "fix" => cmd_fix(&args[2..]),
        "fmt" => cmd_fmt(&args[2..]),
        "build" => cmd_build(&args[2..]),
        "run" => cmd_run(&args[2..]),
        "test" => cmd_test(&args[2..]),
        "doc" | "human" | "translate" => cmd_doc(&args[2..]),
        "checks" => cmd_checks(&args[2..]),
        "explain" => cmd_explain(&args[2..]),
        "ast" => cmd_ast(&args[2..]),
        "--version" | "-V" | "version" => {
            println!("axiom 0.2.0 (native x86-64 ELF64 + {} checks + auto CODEINFO.md)", CHECKS.len());
        }
        "help" | "--help" | "-h" => print_usage(),
        other => {
            eprintln!("Unknown command `{}`. Run `axiom help` for usage.", other);
            exit(1);
        }
    }
}

fn print_usage() {
    println!(
        "Axiom v0.2.0 — Standalone Machine-Code, AI-Native, Capability-Secure Language\n\
         Default backend: direct x86-64 ELF64 machine code (zero external compiler/libc needed)\n\
         Auto-generates CODEINFO.md in normal human English for every build/run/doc.\n\
         \n\
         USAGE:\n\
         \x20 axiom build <file.ax> [-o out] [--profile safe|fast] [--backend native|c] [--codeinfo path]\n\
         \x20 axiom run <file.ax> [--profile safe|fast] [--backend native|c] [--codeinfo path]\n\
         \x20 axiom test <file.ax> [--profile safe|fast] [--backend native|c]\n\
         \x20 axiom doc <file.ax> [-o CODEINFO.md]              Generate plain-English CODEINFO.md\n\
         \x20 axiom check <file.ax> [--json] [--strict] [--doc] Run all {} checks\n\
         \x20 axiom fix <file.ax> [--write] [--json]            Auto-apply machine fixes\n\
         \x20 axiom fmt <file.ax> [--write]                     Canonical 2-space formatter\n\
         \x20 axiom checks [--json] [--category <cat>]          List all {} enforced checks\n\
         \x20 axiom explain <AXxxx> [--json]                    Explain a specific check rule\n\
         \x20 axiom ast <file.ax>                               Dump parsed module summary\n\
         \x20 axiom --version                                   Print compiler version",
        CHECKS.len(),
        CHECKS.len()
    );
}

fn read_file(path: &str) -> String {
    fs::read_to_string(path).unwrap_or_else(|e| {
        eprintln!("Failed to read `{}`: {}", path, e);
        exit(1);
    })
}

fn default_codeinfo_path(source_path: &str) -> String {
    let p = Path::new(source_path);
    match p.parent() {
        Some(dir) if !dir.as_os_str().is_empty() => dir.join("CODEINFO.md").to_string_lossy().to_string(),
        _ => "CODEINFO.md".to_string(),
    }
}

fn write_codeinfo(
    program: &axiom::ast::Program,
    diags: &[axiom::diag::Diagnostic],
    source_path: &str,
    binary_path: Option<&str>,
    profile: BuildProfile,
    backend: Backend,
    out_path: &str,
) -> bool {
    let md = generate_codeinfo_md(
        program,
        diags,
        source_path,
        binary_path,
        if profile == BuildProfile::Fast { "fast" } else { "safe" },
        backend.label(),
    );
    match fs::write(out_path, md) {
        Ok(()) => true,
        Err(e) => {
            eprintln!("Warning: failed to write `{}`: {}", out_path, e);
            false
        }
    }
}

fn cmd_doc(args: &[String]) {
    let mut file = None;
    let mut out = None;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "-o" | "--codeinfo" => {
                if i + 1 < args.len() {
                    out = Some(args[i + 1].clone());
                    i += 1;
                }
            }
            s if !s.starts_with('-') => file = Some(s.to_string()),
            _ => {}
        }
        i += 1;
    }
    let path = file.unwrap_or_else(|| {
        eprintln!("Usage: axiom doc <file.ax> [-o CODEINFO.md]");
        exit(1);
    });
    let out_path = out.unwrap_or_else(|| default_codeinfo_path(&path));
    let src = read_file(&path);
    let res = analyze_source(&src, &path);
    if write_codeinfo(&res.program, &res.diags, &path, None, BuildProfile::Safe, Backend::Native, &out_path) {
        println!("Generated plain-English human review: `{}`", out_path);
    } else {
        exit(1);
    }
}

fn cmd_check(args: &[String]) {
    let mut file = None;
    let mut as_json = false;
    let mut strict = false;
    let mut gen_doc = false;
    for a in args {
        match a.as_str() {
            "--json" => as_json = true,
            "--strict" => strict = true,
            "--doc" | "--codeinfo" => gen_doc = true,
            _ if !a.starts_with('-') => file = Some(a.clone()),
            _ => {}
        }
    }
    let path = file.unwrap_or_else(|| {
        eprintln!("Usage: axiom check <file.ax> [--json] [--strict] [--doc]");
        exit(1);
    });
    let src = read_file(&path);
    let res = analyze_source(&src, &path);

    let errors = res.diags.iter().filter(|d| d.severity == Severity::Error).count();
    let warnings = res.diags.iter().filter(|d| d.severity == Severity::Warning).count();
    let infos = res.diags.iter().filter(|d| d.severity == Severity::Info).count();
    let ok = if strict { errors == 0 && warnings == 0 } else { errors == 0 };

    if gen_doc {
        let out_md = default_codeinfo_path(&path);
        let _ = write_codeinfo(&res.program, &res.diags, &path, None, BuildProfile::Safe, Backend::Native, &out_md);
    }

    if as_json {
        let items: Vec<String> = res.diags.iter().map(|d| d.to_json()).collect();
        println!(
            "{{\"ok\":{},\"file\":{},\"checks_run\":{},\"errors\":{},\"warnings\":{},\"infos\":{},\"diagnostics\":[{}]}}",
            ok,
            json_str(&path),
            CHECKS.len(),
            errors,
            warnings,
            infos,
            items.join(",")
        );
    } else {
        for d in &res.diags {
            print!("{}", d.format_human(&src));
        }
        println!(
            "\nAxiom check: {} checks executed -> {} error(s), {} warning(s), {} info(s).",
            CHECKS.len(),
            errors,
            warnings,
            infos
        );
    }

    if !ok {
        exit(1);
    }
}

fn cmd_fix(args: &[String]) {
    let mut file = None;
    let mut write = false;
    let mut as_json = false;
    for a in args {
        match a.as_str() {
            "--write" | "-w" => write = true,
            "--json" => as_json = true,
            _ if !a.starts_with('-') => file = Some(a.clone()),
            _ => {}
        }
    }
    let path = file.unwrap_or_else(|| {
        eprintln!("Usage: axiom fix <file.ax> [--write] [--json]");
        exit(1);
    });
    let src = read_file(&path);
    let res = analyze_source(&src, &path);
    let (fixed, applied) = apply_fixes(&src, &res.diags);
    if write && applied > 0 {
        fs::write(&path, &fixed).unwrap_or_else(|e| {
            eprintln!("Failed to write `{}`: {}", path, e);
            exit(1);
        });
    }
    if as_json {
        println!(
            "{{\"file\":{},\"applied\":{},\"wrote\":{}}}",
            json_str(&path),
            applied,
            write && applied > 0
        );
    } else if write {
        println!("Applied {} automatic fix(es) to `{}`.", applied, path);
    } else {
        print!("{}", fixed);
        eprintln!("\n(dry-run: {} fix(es) available; pass --write to save)", applied);
    }
}

fn cmd_fmt(args: &[String]) {
    let mut file = None;
    let mut write = false;
    for a in args {
        match a.as_str() {
            "--write" | "-w" => write = true,
            _ if !a.starts_with('-') => file = Some(a.clone()),
            _ => {}
        }
    }
    let path = file.unwrap_or_else(|| {
        eprintln!("Usage: axiom fmt <file.ax> [--write]");
        exit(1);
    });
    let src = read_file(&path);
    let formatted = format_source(&src);
    if write {
        fs::write(&path, &formatted).unwrap_or_else(|e| {
            eprintln!("Failed to write `{}`: {}", path, e);
            exit(1);
        });
        println!("Formatted `{}`.", path);
    } else {
        print!("{}", formatted);
    }
}

fn find_runtime_dir() -> PathBuf {
    if let Ok(exe) = env::current_exe() {
        if let Some(dir) = exe.parent() {
            for candidate in [
                dir.join("runtime"),
                dir.join("../../runtime"),
            ] {
                if candidate.join("axiom_rt.h").exists() {
                    return candidate;
                }
            }
        }
    }
    if let Ok(cwd) = env::current_dir() {
        let candidate = cwd.join("runtime");
        if candidate.join("axiom_rt.h").exists() {
            return candidate;
        }
    }
    PathBuf::from("runtime")
}

fn find_cc() -> &'static str {
    if Command::new("clang").arg("--version").output().is_ok() {
        "clang"
    } else {
        "gcc"
    }
}

fn compile_file(
    path: &str,
    out_path: &str,
    profile: BuildProfile,
    backend: Backend,
    test_mode: bool,
    emit_c: bool,
    allow_errors: bool,
    codeinfo_path: Option<&str>,
) -> (bool, usize, usize, usize, Option<String>) {
    let src = read_file(path);
    let res = analyze_source(&src, path);
    let errors = res.diags.iter().filter(|d| d.severity == Severity::Error).count();
    let warnings = res.diags.iter().filter(|d| d.severity == Severity::Warning).count();

    // Always generate CODEINFO.md so humans can review what code was checked/built!
    let written_md = if let Some(md_path) = codeinfo_path {
        if write_codeinfo(&res.program, &res.diags, path, Some(out_path), profile, backend, md_path) {
            Some(md_path.to_string())
        } else {
            None
        }
    } else {
        None
    };

    if errors > 0 && !allow_errors {
        for d in res.diags.iter().filter(|d| d.severity == Severity::Error) {
            eprint!("{}", d.format_human(&src));
        }
        eprintln!(
            "Compilation aborted: {} error(s) found across {} checks.",
            errors,
            CHECKS.len()
        );
        if let Some(md) = &written_md {
            eprintln!("Human-readable safety report written to `{}`.", md);
        }
        return (false, errors, warnings, 0, written_md);
    }

    if backend == Backend::Native && !emit_c {
        let mut nc = NativeCompiler::new(profile, test_mode);
        let elf = match nc.compile_to_elf(&res.program) {
            Ok(b) => b,
            Err(e) => {
                eprintln!("Native x86-64 backend failed: {}", e);
                return (false, errors + 1, warnings, 0, written_md);
            }
        };
        if let Err(e) = NativeCompiler::write_executable(&elf, out_path) {
            eprintln!("{}", e);
            return (false, errors + 1, warnings, 0, written_md);
        }
        return (true, errors, warnings, elf.len(), written_md);
    }

    // Optional C11 backend
    let mut cg = Codegen::new(profile, test_mode);
    let c_code = cg.generate(&res.program);
    let c_path = format!("{}.c", out_path);
    fs::write(&c_path, &c_code).unwrap_or_else(|e| {
        eprintln!("Failed to write generated C `{}`: {}", c_path, e);
        exit(1);
    });

    if emit_c {
        println!("Emitted C11 IR: `{}`", c_path);
        return (true, errors, warnings, c_code.len(), written_md);
    }

    let cc = find_cc();
    let rt_dir = find_runtime_dir();
    let mut cmd = Command::new(cc);
    cmd.arg("-std=c11")
        .arg("-O3")
        .arg("-march=native")
        .arg(format!("-I{}", rt_dir.display()))
        .arg(&c_path)
        .arg("-o")
        .arg(out_path)
        .arg("-lm")
        .arg("-Wno-unused-variable")
        .arg("-Wno-unused-function")
        .arg("-Wno-unused-parameter");

    if profile == BuildProfile::Fast {
        cmd.arg("-flto");
    }

    let output = cmd.output().unwrap_or_else(|e| {
        eprintln!("Failed to invoke C compiler `{}`: {}", cc, e);
        exit(1);
    });
    let _ = fs::remove_file(&c_path);

    if !output.status.success() {
        eprintln!("Optional C backend `{}` failed:\n{}", cc, String::from_utf8_lossy(&output.stderr));
        return (false, errors + 1, warnings, 0, written_md);
    }
    let size = fs::metadata(out_path).map(|m| m.len() as usize).unwrap_or(0);
    (true, errors, warnings, size, written_md)
}

fn cmd_build(args: &[String]) {
    let mut file = None;
    let mut out = None;
    let mut profile = BuildProfile::Safe;
    let mut backend = Backend::Native;
    let mut emit_c = false;
    let mut as_json = false;
    let mut allow_errors = false;
    let mut codeinfo: Option<String> = None;
    let mut no_codeinfo = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "-o" => {
                if i + 1 < args.len() { out = Some(args[i + 1].clone()); i += 1; }
            }
            "--profile" => {
                if i + 1 < args.len() {
                    profile = if args[i + 1] == "fast" { BuildProfile::Fast } else { BuildProfile::Safe };
                    i += 1;
                }
            }
            "--backend" => {
                if i + 1 < args.len() {
                    backend = if args[i + 1] == "c" { Backend::C } else { Backend::Native };
                    i += 1;
                }
            }
            "--codeinfo" => {
                if i + 1 < args.len() { codeinfo = Some(args[i + 1].clone()); i += 1; }
            }
            "--no-codeinfo" => no_codeinfo = true,
            "--emit-c" => { emit_c = true; backend = Backend::C; }
            "--json" => as_json = true,
            "--allow-errors" => allow_errors = true,
            s if !s.starts_with('-') => file = Some(s.to_string()),
            _ => {}
        }
        i += 1;
    }

    let path = file.unwrap_or_else(|| {
        eprintln!("Usage: axiom build <file.ax> [-o out] [--profile safe|fast] [--backend native|c] [--codeinfo path]");
        exit(1);
    });
    let default_out = Path::new(&path)
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("axiom_out")
        .to_string();
    let out_path = out.unwrap_or(default_out);
    let md_path = if no_codeinfo {
        None
    } else {
        Some(codeinfo.unwrap_or_else(|| default_codeinfo_path(&path)))
    };

    let (ok, errors, warnings, size, written_md) = compile_file(
        &path,
        &out_path,
        profile,
        backend,
        false,
        emit_c,
        allow_errors,
        md_path.as_deref(),
    );

    if as_json {
        let md_json = written_md.as_deref().map(json_str).unwrap_or_else(|| "null".to_string());
        println!(
            "{{\"ok\":{},\"output\":{},\"codeinfo\":{},\"bytes\":{},\"backend\":{},\"profile\":{},\"errors\":{},\"warnings\":{}}}",
            ok,
            json_str(&out_path),
            md_json,
            size,
            json_str(backend.short()),
            json_str(if profile == BuildProfile::Fast { "fast" } else { "safe" }),
            errors,
            warnings
        );
    } else if ok && !emit_c {
        println!(
            "Built standalone binary `{}` ({} bytes, backend: {}, profile: {}, {} warning(s)).",
            out_path,
            size,
            backend.short(),
            if profile == BuildProfile::Fast { "fast" } else { "safe" },
            warnings
        );
        if let Some(md) = &written_md {
            println!("Generated human-readable review: `{}`", md);
        }
    }
    if !ok {
        exit(1);
    }
}

fn cmd_run(args: &[String]) {
    let mut file = None;
    let mut profile = BuildProfile::Safe;
    let mut backend = Backend::Native;
    let mut codeinfo: Option<String> = None;
    let mut no_codeinfo = false;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--profile" => {
                if i + 1 < args.len() {
                    profile = if args[i + 1] == "fast" { BuildProfile::Fast } else { BuildProfile::Safe };
                    i += 1;
                }
            }
            "--backend" => {
                if i + 1 < args.len() {
                    backend = if args[i + 1] == "c" { Backend::C } else { Backend::Native };
                    i += 1;
                }
            }
            "--codeinfo" => {
                if i + 1 < args.len() { codeinfo = Some(args[i + 1].clone()); i += 1; }
            }
            "--no-codeinfo" => no_codeinfo = true,
            s if !s.starts_with('-') => file = Some(s.to_string()),
            _ => {}
        }
        i += 1;
    }
    let path = file.unwrap_or_else(|| {
        eprintln!("Usage: axiom run <file.ax> [--profile safe|fast] [--backend native|c]");
        exit(1);
    });
    let md_path = if no_codeinfo {
        None
    } else {
        Some(codeinfo.unwrap_or_else(|| default_codeinfo_path(&path)))
    };
    let bin = format!("/tmp/axiom_run_{}", std::process::id());
    let (ok, _, _, _, _) = compile_file(&path, &bin, profile, backend, false, false, false, md_path.as_deref());
    if !ok {
        exit(1);
    }
    let status = Command::new(&bin).status().unwrap_or_else(|e| {
        eprintln!("Failed to execute `{}`: {}", bin, e);
        exit(1);
    });
    let _ = fs::remove_file(&bin);
    exit(status.code().unwrap_or(1));
}

fn cmd_test(args: &[String]) {
    let mut file = None;
    let mut profile = BuildProfile::Safe;
    let mut backend = Backend::Native;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--profile" => {
                if i + 1 < args.len() {
                    profile = if args[i + 1] == "fast" { BuildProfile::Fast } else { BuildProfile::Safe };
                    i += 1;
                }
            }
            "--backend" => {
                if i + 1 < args.len() {
                    backend = if args[i + 1] == "c" { Backend::C } else { Backend::Native };
                    i += 1;
                }
            }
            s if !s.starts_with('-') => file = Some(s.to_string()),
            _ => {}
        }
        i += 1;
    }
    let path = file.unwrap_or_else(|| {
        eprintln!("Usage: axiom test <file.ax> [--profile safe|fast] [--backend native|c]");
        exit(1);
    });
    let bin = format!("/tmp/axiom_test_{}", std::process::id());
    let (ok, _, _, _, _) = compile_file(&path, &bin, profile, backend, true, false, false, None);
    if !ok {
        exit(1);
    }
    let status = Command::new(&bin).status().unwrap_or_else(|e| {
        eprintln!("Failed to execute test binary: {}", e);
        exit(1);
    });
    let _ = fs::remove_file(&bin);
    exit(status.code().unwrap_or(1));
}

fn cmd_checks(args: &[String]) {
    let mut as_json = false;
    let mut category: Option<String> = None;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--json" => as_json = true,
            "--category" => {
                if i + 1 < args.len() {
                    category = Some(args[i + 1].to_ascii_lowercase());
                    i += 1;
                }
            }
            _ => {}
        }
        i += 1;
    }

    let filtered: Vec<_> = CHECKS
        .iter()
        .filter(|c| match &category {
            Some(cat) => c.category.as_str() == cat.as_str(),
            None => true,
        })
        .collect();

    if as_json {
        let arr: Vec<String> = filtered.iter().map(|c| c.to_json()).collect();
        println!("{{\"total\":{},\"checks\":[{}]}}", filtered.len(), arr.join(","));
    } else {
        println!("Axiom Static & Security Check Registry ({} checks):\n", filtered.len());
        let mut last_cat = None;
        for c in &filtered {
            if last_cat != Some(c.category) {
                println!("\n[{}] {}", c.category.as_str(), c.category.label());
                last_cat = Some(c.category);
            }
            let fix_tag = if c.auto_fixable { " [auto-fix]" } else { "" };
            println!("  {}  {:7}  {}{}", c.id, c.severity.as_str(), c.title, fix_tag);
        }
    }
}

fn cmd_explain(args: &[String]) {
    let mut code = None;
    let mut as_json = false;
    for a in args {
        if a == "--json" {
            as_json = true;
        } else if !a.starts_with('-') {
            code = Some(a.clone());
        }
    }
    let id = code.unwrap_or_else(|| {
        eprintln!("Usage: axiom explain <AXxxx> [--json]");
        exit(1);
    });
    match lookup_check(&id) {
        Some(c) if as_json => println!("{}", c.to_json()),
        Some(c) => {
            println!("{} — {} ({})", c.id, c.title, c.severity.as_str());
            println!("Category:     {} ({})", c.category.as_str(), c.category.label());
            println!("Description:  {}", c.description);
            println!("Fix hint:     {}", c.fix_hint);
            println!("Auto-fixable: {}", c.auto_fixable);
        }
        None => {
            eprintln!("Unknown check ID `{}`. Run `axiom checks` to list all 120 checks.", id);
            exit(1);
        }
    }
}

fn cmd_ast(args: &[String]) {
    let path = args.first().cloned().unwrap_or_else(|| {
        eprintln!("Usage: axiom ast <file.ax>");
        exit(1);
    });
    let src = read_file(&path);
    let res = analyze_source(&src, &path);
    println!(
        "module: {:?}\nimports: {}\nitems: {}",
        res.program.mod_name,
        res.program.imports.len(),
        res.program.items.len()
    );
    for item in &res.program.items {
        match item {
            axiom::ast::Item::Fn(f) => {
                let effs: Vec<_> = f
                    .effects
                    .as_ref()
                    .map(|v| v.iter().map(|(s, _)| s.as_str()).collect())
                    .unwrap_or_default();
                println!(
                    "  fn {}({} params) -> {} eff [{}] pre({}) post({})",
                    f.name,
                    f.params.len(),
                    f.ret_ty.display(),
                    effs.join(", "),
                    f.pre.len(),
                    f.post.len()
                );
            }
            axiom::ast::Item::Struct(s) => println!("  struct {} ({} fields)", s.name, s.fields.len()),
            axiom::ast::Item::Enum(e) => println!("  enum {} ({} variants)", e.name, e.variants.len()),
            axiom::ast::Item::Const(c) => println!("  const {}: {}", c.name, c.ty.display()),
            axiom::ast::Item::Static(s) => println!("  static{} {}: {}", if s.is_mut { " mut" } else { "" }, s.name, s.ty.display()),
            axiom::ast::Item::TypeAlias(t) => println!("  type {} = {}", t.name, t.target.display()),
            axiom::ast::Item::ExternFn(ef) => println!("  extern fn {}", ef.name),
            axiom::ast::Item::Test(t) => println!("  test \"{}\"", t.name),
        }
    }
}
