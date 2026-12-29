# Build targets

Pass a short name or an LLVM triple to `--target` on `blood build`, `blood run` or `blood profile`.
The compiler reads every target from `TARGET_PROFILES` in
[`compiler/codegen/target_profile.blood`](../compiler/codegen/target_profile.blood).

## Supported targets

| Short name | Canonical LLVM triple | Outputs (`--emit`) | Status |
| --- | --- | --- | --- |
| `macos-arm64` | `aarch64-apple-darwin` | `exe`, `cdylib`, `staticlib`, `dylib`, `ir` | Tested in CI (macOS 15.0 floor); release binary |
| `macos-x64` | `x86_64-apple-darwin` | `exe`, `cdylib`, `dylib`, `ir` | Cross-compile only (15.0 floor; no `staticlib`, no CI) |
| `linux-x64` | `x86_64-unknown-linux-gnu` | `exe`, `cdylib`, `staticlib`, `dylib`, `ir` | Tested in CI (Ubuntu 24.04); release binary |
| `linux-arm64` | `aarch64-unknown-linux-gnu` | `exe`, `cdylib`, `staticlib`, `dylib`, `ir` | Release CI (cross-built, QEMU-smoked) |
| *(triple only)* | `x86_64-unknown-linux-musl` | `exe`, `staticlib`, `ir` | Cross-compile (needs `musl-dev` or `BLOOD_MUSL_SYSROOT`) |
| *(triple only)* | `aarch64-unknown-linux-musl` | `exe`, `staticlib`, `ir` | Cross-compile (needs `musl-dev` or `BLOOD_MUSL_SYSROOT`) |
| `windows-x64` | `x86_64-pc-windows-msvc` | `exe`, `cdylib`, `dylib`, `ir` | Experimental; tested in CI (`windows.yml`) |
| `windows-arm64` | `aarch64-pc-windows-msvc` | `exe`, `cdylib`, `dylib`, `ir` | Experimental, cross-compile only (ABI checks only) |
| `wasm32-unknown` | `wasm32-unknown-unknown` | `exe`, `cdylib`, `ir` | Tested in CI (`ui-preview`); needs `wasm-ld` |
| `wasm32-wasi` | `wasm32-wasip1` | `exe`, `cdylib`, `ir` | Cross-compile (no syscalls linked); needs `wasm-ld` |
| `ios-arm64` | `arm64-apple-ios17.4` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `ios-sim-arm64` | `arm64-apple-ios17.4-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `maccatalyst-arm64` | `arm64-apple-ios17.4-macabi` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `tvos-arm64` | `arm64-apple-tvos17.4` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `tvos-sim-arm64` | `arm64-apple-tvos17.4-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `visionos-arm64` | `arm64-apple-xros1.1` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `visionos-sim-arm64` | `arm64-apple-xros1.1-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `watchos-arm64` | `arm64-apple-watchos26.0` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK; 26.0+ only) |
| `watchos-sim-arm64` | `arm64-apple-watchos10.4-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `android-arm64` | `aarch64-unknown-linux-android28` | `exe`, `cdylib`, `dylib`, `ir` | Cross-compile (Android NDK API 28+, no `staticlib`) |
| `esp32c3` | `riscv32-esp32c3-none-elf` | `staticlib`, `ir` | Cross-compile (ESP-IDF / FreeRTOS RV32IMC; needs Espressif `clang` via `BLOOD_CC`) |
| `esp32p4` | `riscv32-esp32p4-none-elf` | `staticlib`, `ir` | Cross-compile (ESP-IDF / FreeRTOS RV32IMAFC; needs Espressif `clang` via `BLOOD_CC`) |
| `esp32s3` | `xtensa-esp32s3-none-elf` | `staticlib`, `ir` | Cross-compile (ESP-IDF / FreeRTOS Xtensa LX7; needs Espressif `clang` via `BLOOD_CC`) |

## Other accepted spellings

- **WebAssembly aliases:** `wasm32` maps to `wasm32-unknown-unknown`; `wasi` and `wasip1` map to `wasm32-wasip1`.
- **ESP-IDF aliases:** `esp32c3`, `esp32p4`, and `esp32s3` accept their canonical triples and emit static libraries linked into an ESP-IDF project.
- **Linux triples:** Vendor tokens from `clang -dumpmachine`, `amd64`, and `arm64` are accepted.
- **Apple triples:** Omitted or newer versions normalize to the floor (macOS 15.0 / `darwin24`); lower `macos`/`macosx`, `darwin<N>` and Apple app versions are refused. Override macOS with `MACOSX_DEPLOYMENT_TARGET` ([defaults](blood-defaults.md#macos-version)). `arm64_32`, `arm64e` and 32-bit Apple targets are unsupported.
- **Android triples:** `android` defaults to API 28; `android<N>` is accepted for `N >= 28`. Set `ANDROID_NDK_HOME`, `ANDROID_HOME` or `BLOOD_CC` when linking.

## Notes

- `staticlib` works for arm64 Apple, Linux ELF (glibc/musl), and ESP-IDF (`esp32c3`, `esp32p4`, `esp32s3`) targets.
- Linux glibc cross-builds: if Clang lacks a sysroot, set `BLOOD_CC` to a wrapper named `clang` or `<triple>-clang` (no `.sh` suffix) passing `--target=<triple> --sysroot=<dir>` (optional `-B<gcc-dir>`).
- Linux musl isolates `c_sources` via `-nostdlibinc -isystem` (`musl-dev`, native musl, or `BLOOD_MUSL_SYSROOT`); `--emit ir` is host-free.
- Apple app targets (iOS, Mac Catalyst, tvOS, visionOS, watchOS) emit only `staticlib` and `ir`.
- `dylib` (`--emit dylib`) is a hot-reload image paired with a native `--export-rt` host built by the same Blood version.
- WebAssembly links (`exe`, `cdylib`; not `ir`) need `wasm32` Clang and `wasm-ld`; on macOS, `brew install llvm lld` or set `BLOOD_CC`/`BLOOD_WASM_LD`. Stripped release links pass `--strip-all --compress-relocations`.
- **ESP-IDF / RISC-V notes:**
  - Set `BLOOD_CC` to Espressif's `clang` (`esp-clang`, e.g. from `idf_tools.py` or a Nix derivation) and pass `--emit staticlib --target esp32p4` (or `esp32c3` / `esp32s3`).
  - Default `--target esp32p4` targets `rv32imafc_zicsr_zifencei` (`ilp32f`), which runs on every ESP32-P4 silicon revision (rev 1.3 and rev 3.x). For ESP32-P4 **rev 3.x only**, set `BLOOD_CPU=esp32p4` (or `esp32p4eco4`) to enable bitmanip (`Zba`/`Zbb`/`Zbs`/`Zbc`), code-density (`Zcb`/`Zcmt`), and Espressif loop extensions (`Xesploop`). Do not flash `BLOOD_CPU=esp32p4` binaries onto rev 1.3 silicon.
  - Use `--release --opt 2` (speed/size balance) or `--release --opt s` / `--opt z` (flash-constrained; automatically enables `-msave-restore` on RV32). `--lto thin` runs a single relocatable prelink object with `-relocation-model=static` and `--wrap=` allocator shims.
  - Embedded RV32 targets omit frame pointers (`"frame-pointer"="none"`), use a compact custom `__blood_setjmp`/`__blood_longjmp` (56 B on `esp32c3`, 112 B on `esp32p4` saving `fs0..fs11` lazily via `mstatus.FS` so integer-only FreeRTOS tasks avoid FPU traps and SMP core pinning), narrow proven 32-bit loop/index values from `i64` to `i32`, and prune wide SIMD/SWAR paths when `std.os.rtos()` is true.
  - For raw C structs and MMIO registers without C FFI bounce wrappers, use `@inline(always)` `std.ffi.Ptr` / `MutPtr` (`read`, `write`, `byte_add`, `read_volatile_u8`/`u16`/`u32`, `write_volatile_u8`/`u16`/`u32`; `u64` volatile accesses are refused on 32-bit RV32/Xtensa).
  - Configure FreeRTOS worker task count and stack sizes via `blood_tasks_config`, and build reproducible compilers + sealed `std-esp` sysroots with `nix build .#blood-esp` and `nix flake check`.
- See [`guide/ffi.md`](guide/ffi.md) for C library, Apple SDK and WebAssembly details, and [`windows-bootstrap.md`](windows-bootstrap.md) for Windows builds.
