use std::collections::HashSet;
use axiom::analyze_source;
use axiom::checks::CHECKS;
use axiom::fixer::{apply_fixes, format_source};

fn has_code(src: &str, code: &str) -> bool {
    let res = analyze_source(src, "test.ax");
    res.diags.iter().any(|d| d.code == code)
}

fn assert_check(src: &str, code: &str) {
    let res = analyze_source(src, "test.ax");
    let found: Vec<&str> = res.diags.iter().map(|d| d.code).collect();
    assert!(
        found.contains(&code),
        "Expected check {} to fire.\nGot: {:?}\nSource:\n{}",
        code, found, src
    );
}

#[test]
fn registry_has_all_120_unique_sequential_checks() {
    assert_eq!(CHECKS.len(), 120, "Must have exactly 120 checks");
    let mut ids = HashSet::new();
    for i in 1..=120 {
        let expected = format!("AX{:03}", i);
        assert!(
            CHECKS.iter().any(|c| c.id == expected),
            "Missing check ID {}", expected
        );
        ids.insert(expected);
    }
    assert_eq!(ids.len(), 120);
    for c in CHECKS {
        assert!(!c.title.is_empty());
        assert!(!c.description.is_empty());
        assert!(!c.fix_hint.is_empty());
    }
}

#[test]
fn verify_all_120_checks_actually_trigger() {
    let cases: &[(&str, &str)] = &[
        // Cat 1: Syntax (AX001-AX010)
        ("AX001", "fn f() -> i64 eff [pure] { return 1; }   \n"),
        ("AX002", "fn f() -> i64 eff [pure] {\n\treturn 1;\n}\n"),
        ("AX003", "fn f() -> Str eff [pure] { return \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"; }\n"),
        ("AX004", "fn f(a: u64, b: u64, c: u64) -> bool eff [pure] { return a & b == c; }\n"),
        ("AX005", "fn f(x: bool) eff [pure] { if x {} }\n"),
        ("AX006", "fn f() -> i64 eff [pure] { return 1;; }\n"),
        ("AX007", "fn BadName() -> i64 eff [pure] { return 1; }\n"),
        ("AX008", "fn f() -> i64 eff [pure] { let l: i64 = 1; return l; }\n"),
        ("AX009", "fn f() -> i64 eff [pure] { return (1); }\n"),
        ("AX010", "fn f(x: bool) eff [pure] { if x { if x { if x { if x { if x { if x { assert x; } } } } } } }\n"),

        // Cat 2: Types (AX011-AX020)
        ("AX011", "fn f() -> i64 eff [pure] { return missing_var; }\n"),
        ("AX012", "fn f() -> i64 eff [pure] { return no_such_fn(); }\n"),
        ("AX013", "fn f() -> i64 eff [pure] { let x: i64 = \"hi\"; return 0; }\n"),
        ("AX014", "fn g(a: i64) -> i64 eff [pure] { return a; }\nfn f() -> i64 eff [pure] { return g(1, 2); }\n"),
        ("AX015", "fn f() -> i64 eff [pure] { return \"bad\"; }\n"),
        ("AX016", "fn f() -> i64 eff [pure] { let x: i64 = 3.14; return x; }\n"),
        ("AX017", "fn f() eff [pure] { if 42 { assert true; } }\n"),
        ("AX018", "fn f() -> i64 eff [pure] { let x: i64 = null; return x; }\n"),
        ("AX019", "fn f(x: Option<i64>) -> i64 eff [pure] { return x.unwrap(); }\n"),
        ("AX020", "fn f() -> i64 eff [pure] { return 1 + 2.0; }\n"),

        // Cat 3: Memory & Ownership (AX021-AX030)
        ("AX021", "fn f(s: Str) -> Str eff [pure] { let a: Str = s; let b: Str = s; return b; }\n"),
        ("AX022", "fn f(s: Str) -> Str eff [pure] { let a: Str = s; let b: Str = s; let c: Str = s; return c; }\n"),
        ("AX023", "fn f() -> i64 eff [pure] { let x: i64 = 1; x = 2; return x; }\n"),
        ("AX024", "fn f() eff [pure] { let mut x: i64 = 1; let r1 = ref x; let r2 = mutref x; }\n"),
        ("AX025", "fn f() eff [pure] { let mut x: i64 = 1; let r1 = mutref x; let r2 = mutref x; }\n"),
        ("AX026", "fn f() -> ref i64 eff [pure] { let x: i64 = 1; return ref x; }\n"),
        ("AX027", "fn f() eff [pure] { unsafe { assert true; } }\n"),
        ("AX028", "fn f() -> i64 eff [pure] { arena { let p = alloc.bytes(8); return p; } }\n"),
        ("AX029", "fn g(a: mutref i64, b: mutref i64) eff [pure] {}\nfn f() eff [pure] { let mut x: i64 = 1; g(mutref x, mutref x); }\n"),
        ("AX030", "fn f() -> i64 eff [pure] { let x: i64; return x; }\n"),

        // Cat 4: Bounds & Numerics (AX031-AX040)
        ("AX031", "fn f(a: i64) -> i64 eff [pure] { return a / 0; }\n"),
        ("AX032", "fn f() -> i64 eff [pure] { return 9000000000000000000 * 10; }\n"),
        ("AX033", "fn f(x: u64) -> u64 eff [pure] { return x << 64; }\n"),
        ("AX034", "fn f() -> i64 eff [pure] { let a = [1, 2]; return a[5]; }\n"),
        ("AX035", "fn f(x: i64) -> u64 eff [pure] { return cast<u64>(x); }\n"),
        ("AX036", "fn f(a: f64, b: f64) -> bool eff [pure] { return a == b; }\n"),
        ("AX037", "fn f(a: i64, b: i64) -> i64 eff [pure] pre b != 0 { return a / b; }\n"),
        ("AX038", "fn f(a: f64, b: f64) -> f64 eff [pure] { return a / b; }\n"),
        ("AX039", "fn f() eff [alloc] { let _v = vec.with_cap(-5); }\n"),
        ("AX040", "fn f(a: i64, b: i64) -> i64 eff [pure] { return a & b; }\n"),

        // Cat 5: Capabilities (AX041-AX050)
        ("AX041", "fn f() -> Result<Str, Err> eff [io.read] { return fs.read(\"a.txt\"); }\n"),
        ("AX042", "fn f() eff [io.write] { fs.write(\"a.txt\", \"hi\"); }\n"),
        ("AX043", "fn f() -> Result<Str, Err> eff [net] { return net.get(\"https://x\", 5); }\n"),
        ("AX044", "fn f() eff [proc] { proc.exec(\"ls\"); }\n"),
        ("AX045", "fn f() -> Result<Str, Err> eff [env] { return env.get(\"HOME\"); }\n"),
        ("AX046", "fn f() eff [clock] { let _t = clock.now(); }\n"),
        ("AX047", "fn f() eff [rand] { let _r = rand.next(); }\n"),
        ("AX048", "fn f(a: cap All) eff [pure] {}\n"),
        ("AX049", "fn f(fs: cap FsRead) eff [pure] {}\n"),
        ("AX050", "static mut G: i64 = 0;\n"),

        // Cat 6: Taint & Injection (AX051-AX060)
        ("AX051", "fn f(u: Tainted<Str>) -> Result<Str, Err> eff [io.read] { return sql.query(u); }\n"),
        ("AX052", "fn f(u: Tainted<Str>, p: cap Proc) eff [proc] { proc.exec(u); }\n"),
        ("AX053", "fn f(u: Tainted<Str>, fs: cap FsRead) -> Result<Str, Err> eff [io.read] { return fs.read(u); }\n"),
        ("AX054", "fn f(u: Tainted<Str>) eff [io.write] { http.html(u); }\n"),
        ("AX055", "fn f(u: Tainted<Str>, n: cap Net) -> Result<Str, Err> eff [net] { return net.get(u, 5); }\n"),
        ("AX056", "fn f(u: Tainted<Str>) eff [io.write] { log.info(u); }\n"),
        ("AX057", "fn f() eff [pure] { let _x = eval(\"1+1\"); }\n"),
        ("AX058", "fn f(u: Str) -> Str eff [pure] { return \"SELECT * FROM t WHERE id=\" + u; }\n"),
        ("AX059", "fn f(u: Str) -> Str eff [pure] { return \"sh -c \" + u; }\n"),
        ("AX060", "fn f() -> Str eff [pure] { return \"(a+)+\"; }\n"),

        // Cat 7: Secrets & Crypto (AX061-AX070)
        ("AX061", "fn f() -> Str eff [pure] { let api_key: Str = \"sk-1234567890abcdef\"; return api_key; }\n"),
        ("AX062", "fn f(s: Secret<Str>) eff [io.write] { print(s); }\n"),
        ("AX063", "fn f(a: Secret<Str>, b: Secret<Str>) -> bool eff [pure] { return a == b; }\n"),
        ("AX064", "fn f(x: Str) -> Str eff [pure] { return crypto.md5(x); }\n"),
        ("AX065", "fn f(x: Str) -> Str eff [pure] { return rc4(x); }\n"),
        ("AX066", "fn make_token(r: cap Rand) eff [rand] { let _t = rand.fast(); }\n"),
        ("AX067", "fn f() -> bool eff [pure] { let tls_verify: bool = false; return tls_verify; }\n"),
        ("AX068", "fn f() -> Str eff [pure] { let cors_origin: Str = \"*\"; return cors_origin; }\n"),
        ("AX069", "fn f() -> Str eff [pure] { let jwt_secret: Str = \"short\"; return jwt_secret; }\n"),
        ("AX070", "fn chmod_file() -> i64 eff [pure] { return 0o777; }\n"),

        // Cat 8: Effects & Purity (AX071-AX080)
        ("AX071", "fn f() -> i64 { return 1; }\n"),
        ("AX072", "fn f() eff [pure] { print(1); }\n"),
        ("AX073", "fn f() eff [alloc] { print(1); }\n"),
        ("AX074", "fn f() -> i64 eff [io.write] { return 1; }\n"),
        ("AX075", "fn f() -> i64 eff [pure, io.write] { print(1); return 1; }\n"),
        ("AX076", "fn f(x: i64) -> i64 eff [pure] pre print(x) == 0 { return x; }\n"),
        ("AX077", "fn f(x: i64) eff [io.write] { match x { 1 if print(1) == 0 => { assert true; }, _ => { assert true; } } }\n"),
        ("AX078", "fn f() eff [io.write] { while print(1) == 0 { break; } }\n"),
        ("AX079", "fn f() -> i64 eff [teleport] { return 1; }\n"),
        ("AX080", "/// Prints.\npub fn show(x: i64) eff [io.write] pre x >= 0 { print(x); }\n"),

        // Cat 9: Contracts (AX081-AX090)
        ("AX081", "fn f(x: i64) -> i64 eff [pure] pre false { return x; }\n"),
        ("AX082", "fn f(x: i64) -> i64 eff [pure] post false { return x; }\n"),
        ("AX083", "fn f(x: i64) -> i64 eff [pure] pre true { return x; }\n"),
        ("AX084", "fn f(x: i64) -> i64 eff [pure] pre ret > 0 { return x; }\n"),
        ("AX085", "fn f(a: i64, b: i64) -> i64 eff [pure] { return a / b; }\n"),
        ("AX086", "/// Adds one.\npub fn inc(x: i64) -> i64 eff [pure] { return x + 1; }\n"),
        ("AX087", "fn f() eff [pure] budget steps 5 { for i in 0..10 { assert i >= 0; } }\n"),
        ("AX088", "fn f(n: i64) -> i64 eff [pure] { return f(n - 1); }\n"),
        ("AX089", "fn f() eff [pure] { assert false; }\n"),
        ("AX090", "fn f(x: i64) -> i64 eff [pure] post x > 0 { return x; }\n"),

        // Cat 10: Control Flow & Errors (AX091-AX100)
        ("AX091", "fn g() -> Result<i64, Str> eff [pure] { return Ok(1); }\nfn f() eff [pure] { g(); }\n"),
        ("AX092", "fn f() -> i64 eff [pure] { return 1; let _x: i64 = 2; }\n"),
        ("AX093", "fn f(b: bool) eff [pure] { match b { true => { assert b; } } }\n"),
        ("AX094", "fn f(b: bool) eff [pure] { match b { true => { assert true; }, true => { assert b; }, false => { assert !b; } } }\n"),
        ("AX095", "fn f() eff [pure] { while true { assert true; } }\n"),
        ("AX096", "fn f() eff [pure] { for i in 0..3 { i = 1; } }\n"),
        ("AX097", "fn f() eff [pure] { break; }\n"),
        ("AX098", "fn f(x: i64) eff [pure] { match x { _ => { assert x == x; } } }\n"),
        ("AX099", "fn f(a: bool) eff [pure] { if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } if a { assert a; } }\n"),
        ("AX100", "fn f(r: Result<i64, Str>) eff [pure] { match r { Ok(v) => { assert v >= 0; }, Err(_e) => {} } }\n"),

        // Cat 11: Concurrency & Resource Bounds (AX101-AX110)
        ("AX101", "fn f(s: Str) eff [pure] { let mut buf: Str = s; spawn { let _t: Str = buf; } }\n"),
        ("AX102", "async fn f(fs: cap FsRead) -> Result<Str, Err> eff [io.read] { return fs.read(\"x\"); }\n"),
        ("AX103", "fn f(m: HashMap<Str, i64>) eff [pure] { for k in m { assert true; } }\n"),
        ("AX104", "fn f() eff [alloc] budget alloc 0 { let _v = vec.with_cap(4); }\n"),
        ("AX105", "fn f(fs: cap FsRead) eff [io.read] { let _h = fs.open(\"x\"); }\n"),
        ("AX106", "fn f() eff [pure] { mutex_b.lock(); mutex_a.lock(); }\n"),
        ("AX107", "fn f() eff [pure] { for i in 0..3 { vec.push(i); } }\n"),
        ("AX108", "fn f(c: bool) eff [pure] { while c {} }\n"),
        ("AX109", "fn f() eff [pure] { sleep(5000); }\n"),
        ("AX110", "fn f(n: cap Net) -> Result<Str, Err> eff [net] { return net.get(\"https://ok\"); }\n"),

        // Cat 12: AI-Ergonomics (AX111-AX120)
        ("AX111", "fn dup() -> i64 eff [pure] { return 1; }\nfn dup() -> i64 eff [pure] { return 2; }\n"),
        ("AX112", "use std.*;\n"),
        ("AX113", "use std.unused_mod;\n"),
        ("AX114", "fn f() eff [pure] { let unused_x: i64 = 1; }\n"),
        ("AX115", "fn dead_helper() -> i64 eff [pure] { return 1; }\n"),
        ("AX116", "fn f() -> i64 eff [pure] { let x: i64 = 1; let x: i64 = 2; return x; }\n"),
        ("AX117", "fn f() -> i64 eff [pure] { return 42; }\n"),
        ("AX118", &{
            let mut s = String::from("fn huge() -> i64 eff [pure] {\n");
            for _ in 0..62 { s.push_str("  assert true;\n"); }
            s.push_str("  return 1;\n}\n");
            Box::leak(s.into_boxed_str())
        }),
        ("AX119", "pub fn nodoc(x: i64) -> i64 eff [pure] pre x >= 0 { return x; }\n"),
        ("AX120", "fn f(c: bool) -> i64 eff [pure] { if c { return 1; } else { return 1; } }\n"),
    ];

    assert_eq!(cases.len(), 120, "Must test all 120 checks");
    let mut tested = HashSet::new();
    for (code, src) in cases {
        assert_check(src, code);
        tested.insert(*code);
    }
    assert_eq!(tested.len(), 120, "All 120 unique check IDs verified live!");
}

#[test]
fn auto_fixer_and_formatter_work() {
    let messy = "fn f() -> i64 {  \n\treturn 1;;\n}\n";
    let res = analyze_source(messy, "messy.ax");
    let (fixed, applied) = apply_fixes(messy, &res.diags);
    assert!(applied >= 3, "Expected at least 3 auto-fixes, got {}", applied);
    assert!(!fixed.contains(";;"));
    assert!(!fixed.contains('\t'));
    assert!(fixed.contains("eff [pure]"));

    let unfmt = "fn f() -> i64 eff [pure] {\nlet x: i64 = 1;\nreturn x;\n}";
    let fmt = format_source(unfmt);
    assert_eq!(fmt, "fn f() -> i64 eff [pure] {\n  let x: i64 = 1;\n  return x;\n}\n");
    assert!(!has_code(&fmt, "AX001"));
    assert!(!has_code(&fmt, "AX002"));
}
