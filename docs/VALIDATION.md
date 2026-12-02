# Validation record

Run on 2026-12-02 in Windows x64. The official latest Windows download was checksum-verified and installed in a separate temporary toolchain directory. The project used Moon `0.1.20261126` (`ccd306a`), `moonc v1.0.0-rc1+3c0520448` and Moonrun `0.1.20261126`, all dated 2026-11-26. Host tools were Node.js `24.22.1`, Python `3.13.5` and Rust `1.93.1`.

| Check | Result |
| --- | --- |
| `moon fmt`, `moon fmt --check`, `moon info` | Exit 0. Public interfaces generated. |
| `moon test --target TARGET --deny-warn` | Native 10/10, JS 10/10, Wasm-GC 10/10 and Wasm 10/10. Each run was capped at 60 seconds. |
| `moon check --target TARGET --deny-warn` | Exit 0 on each of the four targets. |
| `moon build --target TARGET --deny-warn` | Exit 0 on each of the four targets. The JS build includes the Node CLI. |
| `moon run --target js examples/library` | Printed `Hello grid` and `Payload preserved: true`. |
| CLI smoke | Passed round trips, exact bytes, strict/compatible behavior, directory index, terminal escaping, exclusive publication and concurrent writers. |
| Differential suite | 8/8 verification groups passed using icy_sauce 0.4.0, sauce 1.4 and an independent ACiD layout check. |
| Artpack JSON index | Verified the three original fixtures, their titles and their first comment summaries. |
| Local dependency | A separate MoonBit consumer imported the checked-out module via `moon.work` and read a 128-byte header. |
| `moon package` and `moon package --list` | Exit 0. Local archive includes the library, CLI, license, examples, tests and docs. The command reports an empty repository URL, which will be filled after the public remote is selected. |

## Interoperability evidence

For the canonical sample, Rust and MoonSauce wrote byte-identical payload, EOF, two comment lines and headers. Both read all the compared fields. Python independently checked the fixed fields and comment count, then generated a no-comment sample that MoonSauce read. Strict strip of all three samples restored the original 319 bytes. Unknown DataType 253, FileType 254 and TInfo3 `0xABCD` survived an edit with only the 20-byte Author field changed.

| Boundary sample | MoonSauce | icy_sauce 0.4.0 | Python sauce 1.4 |
| --- | --- | --- | --- |
| Missing EOF with matching FileSize | Strict rejects, compatible preserves the payload | Reads 2 comments | Version 00 and count 2 |
| Wrong COMNT marker | Invalid signature | Reads the header and clears count to 0 | Version 00 and count 2 |
| Header declares 255 inaccessible comment lines | Truncated block | Invalid comment block | Version 00 and count 255 |
| Version 01 | Unsupported version | Unsupported version | Reports version 01 and count 2 |

The four failed strict removals produced no output and left their sources intact. [Reproduction commands](TESTING.md)

## Independent code review and fixes

The review compared all offsets and integer widths to ACiD Revision 5 and checked the whole high CP437 mapping independently. It identified a second EOF-backed COMNT candidate inside the declared block and a nested SAUCE header concealed by consecutive EOF bytes. Both fixtures initially failed the new regressions. After the fixes, the competing COMNT returns a diagnostic while literal COMNT text still parses, and the nested header is detected across the adjacent EOF run. The fixed-seed suite also exercises corrupt comment signatures within file bounds and incorrect FileSize values. The complete backend and oracle checks above ran after these changes.

During CLI verification, file ordering and diagnostic offset JSON were corrected. The smoke suite now checks path order and numeric/null offset representation. The publication test races two writers and verifies that one succeeds and one receives an I/O error without modifying the input.

## Submission verification

The submission candidate was rechecked using the same MoonBit RC1 on Windows x64 (Node.js 24.22.1) and a clean Ubuntu 26.04 checkout in WSL (Node.js 22.17.0). On both platforms Native, Wasm-GC and Wasm passed 10 tests each. JS passed 13, including three CLI option-parsing regressions. Formatting and interface generation succeeded, and all four targets passed checks and builds.

The CLI smoke ran on both platforms. The input-read tests drive controlled short reads and catch concurrent growth, truncation and a same-length rewrite before output creation. Reads use the initial length and compare observable file metadata after reading. This detects those changes within the host filesystem's timestamp resolution. The package smoke independently extracted the distribution, built its CLI, checked all three sample index entries and imported the source from a separate consumer. The 8 differential groups were also rerun on Windows.

GitHub Actions runs the core, CLI, archive and oracle checks for Ubuntu and Windows. macOS, the minimum Node.js version itself and the LLVM backend were outside the local verification. Mooncakes publication is a separate operation.
