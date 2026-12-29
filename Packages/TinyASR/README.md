# TinyASR for Apple Silicon

This Swift package contains the static C API built from
[upstream TinyASR](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84).
It contains no models. The app downloads the English pack and Silero VAD only on request.
The [Apache 2.0 license](../MorseKit/Sources/MorseShell/Resources/TinyASR-LICENSE.txt)
and [Silero MIT notice](../MorseKit/Sources/MorseShell/Resources/Silero-LICENSE.txt) ship with Morse.

To rebuild on an Apple Silicon Mac, run `bash rebuild.sh /path/to/tinyasr` in this
directory with an upstream Git checkout containing the pinned revision. The script
uses only that revision's source and headers. The checked-in library was built with
Rust 1.100.0 and the macOS linker. No Rust tools are needed to build Morse.
After updating the runtime or model pins, run
`MORSE_E2E=1 just test --filter EndToEndTests/tinyASR` from the repo root.

The app and one of its other libraries both link Rust. The rebuild keeps the C API
public and marks the Rust unwind personality as weak so the linker can share it.
To verify a rebuild, compare the two `macos-arm64/libTinyASR.a` files with `cmp`
using the same toolchain (Rust 1.100.0, Apple ld 27200).
