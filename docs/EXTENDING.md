# Extending Axiom — Custom Libraries, Dependencies & Features

Whenever a feature does not exist in Axiom core, you can build it yourself with **zero external runtime** in four ways—and every custom module goes through the same 120-rule security gate (`AX001`–`AX120`) and `CODEINFO.md` audit.

---

## 1. Create a Custom Reusable Library (`new-lib` + `--shared`)

Scaffold a standalone library package:

```bash
./axiom new-lib my_math
```

This creates:
- `my_math/lib.ax` — exported `pub fn` API (`my_math_version`, `my_math_add`, `my_math_transform`)
- `my_math/axiom.toml` — package manifest (`[package]`, `[dependencies]`, `[features]`)
- `my_math/axiom.lock` — content-addressed FNV-1a 64-bit lockfile

Compile it to a zero-libc, strict W^X (`R E` / `RW`), `0x10000`-aligned `ET_DYN` shared library (`.so`) callable from **C, Python (`ctypes`), Android JNI, Node, or Rust**:

```bash
# Linux x86-64 shared library
./axiom build my_math/lib.ax --shared -o libmy_math.so

# Android / Linux ARM64 shared library
./axiom build my_math/lib.ax --target arm64 --shared -o libmy_math_a64.so
```

See [`examples/custom_lib.ax`](../examples/custom_lib.ax) for a full working example.

---

## 2. Add & Vendor a Dependency (`add`)

Add any local or user-made `.ax` library as a pinned, offline dependency:

```bash
./axiom add my_math my_math/lib.ax
```

What Axiom does automatically:
1. Runs all **120 static & security checks** on the dependency—**refuses unsafe code** before vendoring.
2. Copies it into `vendor/my_math.ax` (offline reproducible vendor cache).
3. Pins its **64-bit FNV-1a content hash** in `axiom.lock`.
4. Registers `my_math = { path = "vendor/my_math.ax" }` in `axiom.toml` under `[dependencies]`.

Then import it from any `.ax` file:

```ax
use my_math;
```

Axiom's module resolver (`asm/modules.s`) searches in order:
1. `<dir>/<name>.ax` (local module)
2. `vendor/<name>.ax` (vendored dependency)
3. `features/<name>.ax` (custom feature plugin)
4. `std/<name>.ax` / `core/<name>.ax` (standard library)

---

## 3. Create a Custom Feature Plugin (`new-feature`)

Need a capability or subsystem Axiom doesn't ship yet (audio, Bluetooth, SQLite, GPIO, custom protocol, etc.)?

```bash
./axiom new-feature audio
```

This creates `features/audio.ax` with `eff [...]`, `sanitize_path` (`AX053`), and `pub fn` plugin hooks. Import it anywhere with:

```ax
use audio;
```

---

## 4. Bridge Any Native OS / C / Rust / GPU Library (`extern "C"`)

For existing native libraries (Vulkan, Metal, D3D, SQLite, OpenSSL, Android NDK, SDL2, CoreAudio, Win32):

```bash
# Emit ELF64 ET_REL object with standard PLT32 relocations
./axiom build-obj my_app.ax -o my_app.o

# Link directly with your C/Rust/Zig/Android NDK bridge
gcc my_app.o my_bridge.c -lsqlite3 -o my_app
```

See [`ffi/ui_bridge.h`](../ffi/ui_bridge.h) and `ffi/ui_stub_*.c` for reference bridges across Linux, macOS, Windows, and Android JNI (`AndroidBitmap_lockPixels` / `libjnigraphics.so`).
