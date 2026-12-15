# Testing

Install MoonBit and Node.js. From the repository root:

```sh
moon fmt --check
moon check --target js --deny-warn
moon test --target js --deny-warn
moon test --target native --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon info
moon build --target js --deny-warn
moon run --target js examples/library
python tests/cli_smoke.py _build/js/debug/build/cmd/moonsauce/moonsauce.js
```

`moonsauce_test.mbt` builds a complete header from independently chosen bytes, checks every numeric and text slot, tests DOS/CP437 conventions and exercises 0, 1, multiple and 255 comment lines. The fixed seed `0x7E57CAFE` feeds 512 iterations of valid binary payloads, invalid versions, count underflow, corrupt in-range comment signatures and inconsistent lengths. Tests compare actual byte slices, including unchanged output outside an edited field. They separately reproduce competing COMNT boundaries and nested records behind multiple EOF bytes.

The CLI smoke suite uses temporary paths. It compares strict scan and verify reports and checks EOF-inclusive extraction with and without comments. On POSIX it also exercises symlink parent traversal and invalid filename bytes alongside a genuine U+FFFD. `validation_test.mbt` checks unused-field diagnostics and byte preservation across type families. It checks human and JSON reports, new file creation, overwrite refusal and directory indexing. A stable executable path is required when running the Python scripts.

## Package smoke

```sh
moon package
python tests/package_smoke.py _build/publish/sgy1023-crt-moonsauce-0.1.1.zip
```

The smoke test extracts the archive into a temporary directory, builds the included CLI, and indexes the included artpack. It then imports the extracted module into a separate MoonBit workspace member and checks a binary attach/strip round trip. This checks that the archive has the files a consumer needs without reusing the working tree or its build outputs.

## Differential checks

Use Python 3 and Rust/Cargo, then run:

```sh
python -m pip install --only-binary=:all: -r tests/requirements-oracles.txt
cargo build --locked --manifest-path tests/icy-oracle/Cargo.toml --target-dir _build/oracles-rust
python tests/differential.py _build/js/debug/build/cmd/moonsauce/moonsauce.js _build/oracles-rust/debug/moonsauce-icy-oracle.exe
```

Omit the `.exe` suffix on Unix. On Windows, Cargo needs the compiler and linker for the installed Rust target. The test-only Rust adapter pins icy_sauce to 0.4.0. The Python adapter uses tehmaze's sauce 1.4 and Python's standard CP437 codec. An independent Python `struct` format checks the complete serialized layout against ACiD Revision 5.

The harness generates its fixtures in a temporary directory. It compares Rust and MoonSauce output, verifies both read directions, cross-checks Python header reads and writes, compares payload bytes and checks behavior on missing EOF, invalid COMNT, truncated comments and unsupported versions. See VALIDATION.md for the observed differences.
