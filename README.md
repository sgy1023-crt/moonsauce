# MoonSauce

[简体中文](README.zh-CN.md)

MoonSauce is a MoonBit library and command-line tool for reading and editing SAUCE00 metadata in ANSI, ASCII and other art files. An artpack curator can index titles, authors, groups and notes, correct a credit, and recover the original artwork byte for byte when the trailer boundary is confirmed.

SAUCE stores a 128-byte record and optional COMNT lines at the end of a file. MoonSauce covers every header field, all 255 possible comment lines, CP437 and ASCII, typed diagnostics and raw field access. It preserves the artwork bytes and unedited metadata, including unknown type values. ANSI sanitizers such as ansi-guard and terminal parsers such as Ghostty operate on terminal streams. MoonSauce works on file trailers. [Research and ecosystem comparison](docs/RESEARCH.md)

## Install the library

In your MoonBit project, add the [Mooncakes package](https://mooncakes.io/docs/sgy1023-crt/moonsauce@0.1.1).

```sh
moon add sgy1023-crt/moonsauce@0.1.1
```

Add `"sgy1023-crt/moonsauce" @sauce` to the `import` block in your package's `moon.pkg`. The [library example](examples/library/main.mbt) uses this alias.

## Run from source

Use the [MoonBit toolchain](https://www.moonbitlang.com/download) with the 1.0 release candidate or newer, and Node.js 20.10 or later. Check your compiler with `moon version --all`. From a fresh checkout:

```sh
git clone https://github.com/sgy1023-crt/moonsauce.git
cd moonsauce
moon build --target js --deny-warn
node _build/js/debug/build/cmd/moonsauce/moonsauce.js --help
moon run --target js examples/library
```

For local development, include both checkout paths as members of a [MoonBit workspace](https://docs.moonbitlang.com/en/latest/toolchain/moon/workspace.html). Declare `"sgy1023-crt/moonsauce@0.1.1"` in the consumer's `moon.mod` import block and use the package import above. The workspace resolves the module from source.

## CLI

The following paths under `examples/artpack` are bundled examples. `updated.ans` and `payload.ans` must be new paths.

```sh
node _build/js/debug/build/cmd/moonsauce/moonsauce.js inspect examples/artpack/beacon.ans --json
node _build/js/debug/build/cmd/moonsauce/moonsauce.js verify examples/artpack/beacon.ans
node _build/js/debug/build/cmd/moonsauce/moonsauce.js set examples/artpack/beacon.ans updated.ans --title "Harbor Beacon" --comment "Catalogued"
node _build/js/debug/build/cmd/moonsauce/moonsauce.js strip updated.ans payload.ans
node _build/js/debug/build/cmd/moonsauce/moonsauce.js scan examples/artpack --json
```

`set` also attaches metadata to a plain input. Pass `--comment` repeatedly to replace the block or `--clear-comments` to clear it. Use `--help` for numeric and text switches. `scan` indexes recognized regular files in one directory and returns the fields, comment summary and per-file diagnostics. Pass `--json` to any command for structured reports after argument parsing.

A scan applies the same strict boundary policy as `verify`. Use `inspect` to read available fields and diagnostics even when removal fails. For legacy files whose FileSize counts the final Ctrl-Z, use `strip INPUT OUTPUT --keep-eof` or `strip_keep_eof` to retain every byte before the metadata, including that Ctrl-Z. This extraction option requires a matching length and cannot be combined with `--compatible`.

Supply UTF-8 paths. On POSIX the OS resolves directory symlinks before parent components. A scan fails with an I/O error and the offending bytes in hex if a regular filename or resolved directory cannot be represented in UTF-8.

Exit codes are `0` for success, `1` for absent metadata on a single-file inspect/verify/strip, `2` for usage or I/O errors, and `3` for an invalid trailer, unsafe boundary or rejected edit. A scan reports all candidates and returns `2` for any unreadable file or `3` for any invalid trailer. Absent entries are included in successful scans.

`set` and `strip` require a new path. The CLI fully writes a staging file and publishes it via an exclusive hard link in the output directory. The destination filesystem must support hard links. The CLI reads one whole input file at a time.

## Library API

```moonbit
let payload = b"+-----+\n| art |\n+-----+\n"
let header = @sauce.Header::empty().with_text(Title, "Beacon")
let record = @sauce.Record::empty().with_header(header)
let annotated = @sauce.attach(payload[:], record)
let restored = @sauce.strip(annotated[:])
assert_true(restored.equal_to_bytes(payload))
```

See the [runnable MoonBit example](examples/library/main.mbt) and [public interface](pkg.generated.mbti). `parse` distinguishes absent, invalid and readable records. `validate` gives structured byte offsets and severities. `Header::raw`, `Header::text`, `Header::number` and their edit methods expose the complete record. `encode` serializes the header and comment block. `attach`, `update`, `get_payload` and `strip` work on byte views. `encode_text` and `decode_text` handle explicit encodings.

Strict mode confirms the EOF separator with FileSize. The compatible option also accepts a missing separator when FileSize matches the metadata start exactly. Both modes reject ambiguity, including stale lengths, unspecified non-empty payload lengths and competing trailers. A structurally readable legacy record can still be inspected. [Format and compatibility](docs/FORMAT.md)

## Tests and license

The core was tested on Native, JS, Wasm-GC and Wasm. The CLI was tested with Node.js on Windows and Ubuntu (WSL). Run `moon test --target js --deny-warn` for the core suite and see the [test guide](docs/TESTING.md) and [validation record](docs/VALIDATION.md) for other targets, CLI and differential verification.

[Apache-2.0](LICENSE). [References and test dependencies](THIRD_PARTY.md).
