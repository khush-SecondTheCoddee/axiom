# Compatible Devices & Platforms — Axiom v8.2.0

Axiom compiles directly to **zero-libc standalone machine code** across Linux `x86_64`, Linux `arm64`/`aarch64`, **Android `arm64-v8a` (API 26+, 17 signed APKs)**, macOS Mach-O 64, Windows PE32+, and WASI WebAssembly `.wasm`.

- **x86-64 Fast Path (8-lane AVX2 256-bit SIMD)** with Intel-official runtime `CPUID` + `OSXSAVE` + `XGETBV` check and automatic **baseline `x86-64-v1` fallback** (`cmovge`, zero `SIGILL`)
- **Native ARM64 (`aarch64`)** (`--target arm64` `ET_EXEC`, `--target arm64 --shared` `ET_DYN` with `0x10000` page alignment, **and** standalone host-side compiler `asm_arm64/axiom_arm64.s`) — **verified natively on `ubuntu-24.04-arm` silicon (zero QEMU)**
- **Android 8.0+ / API 26+ (`arm64-v8a`)** — all 17 signed APKs (`axfm.apk` + `ax_store.apk` + 15 apps) are **`0x10000` (64 KB) page-aligned**, ready for both 4 KB and Android 15/16 **16 KB page-size** kernels
- **Windows native PE32+ (`--target pe`)** — `DllCharacteristics=0x8160` (NX/ASLR/High-Entropy), **executed natively on `windows-latest`**
- **macOS Mach-O 64 (`--target macho`)** — `MH_MAGIC_64` + `LC_MAIN`, **verified natively with `otool` on `macos-latest`**
- **WebAssembly WASI MVP (`--target wasm`)** — standalone `.wasm` (`\0asm` v1, `wasi_snapshot_preview1.fd_write`, `175 B` on `machine_demo.ax`)

---

## 1. Platform Support Matrix

| Device / Environment | Architecture | OS / Kernel | Emission / Path | CI Status (`83cb445`) |
| --- | --- | --- | --- | --- |
| Modern Intel/AMD desktops, laptops & servers (AVX2) | `x86_64` | Linux 64-bit (`>= 2.6.32`) | Static ELF64 / `ET_DYN` `.so` (**AVX2 SIMD + `O(1)` sums**) | **Natively executed** (`linux-x64`) |
| Older Intel/AMD CPUs (pre-2013, no AVX2) | `x86_64` (v1/v2) | Linux 64-bit (`>= 2.6.32`) | Auto runtime fallback (`cmovge` scalar) | Verified via forced fallback patch |
| Cloud Linux VMs, Docker `FROM scratch`, Alpine/musl, Crostini, WSL2, Steam Deck | `x86_64` | Linux kernel | Static ELF64 (zero libc, ignores musl vs glibc) | Supported |
| **Linux ARM64** (AWS Graviton, Raspberry Pi 4/5, Ampere Altra, Termux ARM64) | `aarch64` | Linux 64-bit | Static `ET_EXEC`, `ET_DYN` `.so` (`--shared`), & native `axiom-arm64` host compiler | **Natively executed, zero QEMU** (`linux-arm64-native`) |
| **Android smartphones & tablets** (Android 8.0–16, incl. 16 KB page devices) | `arm64-v8a` | Android API 26–34+ | 17 signed APKs (`lib*_a64.so` `0x10000` aligned + JNI bridges) | **16/16 APK JNI bridges executed natively** (`android-jni-arm64-native`) |
| **Windows 10/11 (x64)** | `x86_64` | Windows PE32+ | `--target pe` (`demo.exe`, NX/ASLR/High-Entropy) | **Natively executed** (`windows-native`) |
| **macOS (Intel / Apple Silicon via Rosetta)** | `x86_64` | macOS Mach-O 64 | `--target macho` (`MH_MAGIC_64` + `LC_MAIN`) | **Header verified via `otool`** (`macos-native`) |
| **WebAssembly / WASI runtimes** (Wasmtime, Wasmer, Wazero) | `wasm32` | WASI Preview 1 | `--target wasm` (`175 B` minimal, `const_time_eq`, v6 structs/enums) | **Structurally verified** (`linux-x64`) |
| Apple Silicon Macs (native Linux VM: Docker/OrbStack/UTM) | `aarch64` | Linux ARM64 | `--target arm64` / `axiom-arm64` | Supported via ARM64 Linux ABI |

---

## 2. Not Yet Supported

| Platform / Architecture | Reason | Status |
| --- | --- | --- |
| **Android 32-bit (`armeabi-v7a`) / x86 emulators** | APKs ship `arm64-v8a` native libraries only | Not planned |
| **RISC-V (`riscv64`)** | Emits `x86_64`, `arm64`, `wasm32` only | Planned post-`v8.2.0` |
| **32-bit x86 (`i386` / `i686`)** | Uses 64-bit registers & ELF64 | Not planned |
| **Microcontrollers (AVR, Cortex-M, ESP32)** | Requires bare-metal target emitters | Not planned |

---

## 3. Build-Time vs. Run-Time Requirements

| Action | Required Tools | Size / Footprint |
| --- | --- | --- |
| **Build `./axiom` from source (`make`)** | Linux `x86_64` + GNU `as` + GNU `ld` (`binutils`) | `< 1 MB` disk, `< 16 MB` RAM |
| **Build native `axiom-arm64` (`asm_arm64/axiom_arm64.s`)** | Linux `aarch64` + GNU `as` + GNU `ld` | Static zero-libc ARM64 binary |
| **Run `./axiom` (`check`, `doc`, `build`, `fmt`, `lsp`, `new-lib`, `add`)** | **None** (zero libc; verified with `PATH=/nonexistent`) | `320,360 B` static binary |
| **Run compiled x86-64 / ARM64 programs** | **None** (standalone static ELF64) | `~304–1,293 B` CLI, `67,328 B` `ET_DYN` `.so` |
| **Install Android APKs** | Any `arm64-v8a` Android 8.0+ (API 26+) device | `115 KB` (`axfm.apk`) – `337 KB` (`ax_store.apk`); `5.02 MB` total suite |
| **Rebuild Android APKs (`android/build_*.sh`)** | Android SDK (`aapt2`, `d8`, `zipalign`, `apksigner`, `lld`), `clang`, `javac`, `python3`, `zip`; NDK only for `axfm.apk` | Produces 17 signed APKs + `store_catalog.json` |

---

## 4. Quick Compatibility Check

Run on any Linux host to see the execution path Axiom selects automatically:

```bash
uname -sm && (uname -m | grep -q aarch64 && echo "Axiom target: --target arm64 (native ARM64 ELF64)" || (grep -m1 -qw avx2 /proc/cpuinfo && echo "Axiom path: AVX2 8-lane SIMD (FAST)" || echo "Axiom path: x86-64-v1 cmovge fallback (COMPATIBLE)"))
```

> Full APK catalog & install notes: [android/README.md](android/README.md) · CI verification: [CI Run #53244069053](https://github.com/khush-SecondTheCoddee/axiom/actions/runs/53244069053).
