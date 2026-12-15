# SAUCE00 format and compatibility

A canonical file is the original payload, one `0x1A` separator, an optional `COMNT` block, and the 128-byte header. If the comment count is nonzero, COMNT is followed by that many 64-byte lines. Offsets below are from the start of the header. Numbers use little endian. The wire version is `00` for all the ACiD v00 revisions. [ACiD Revision 5](https://www.acid.org/info/sauce/sauce.htm)

| Bytes | Field | Representation |
| --- | --- | --- |
| 0–4 | ID | `SAUCE` |
| 5–6 | Version | `00` |
| 7–41 | Title | 35-byte Character |
| 42–61 | Author | 20-byte Character |
| 62–81 | Group | 20-byte Character |
| 82–89 | Date | 8-byte Character, blank or Gregorian YYYYMMDD on text edits |
| 90–93 | FileSize | UInt32, payload byte count, 0 can mean unspecified |
| 94 | DataType | UInt8 |
| 95 | FileType | UInt8 |
| 96–97 | TInfo1 | UInt16 |
| 98–99 | TInfo2 | UInt16 |
| 100–101 | TInfo3 | UInt16 |
| 102–103 | TInfo4 | UInt16 |
| 104 | Comments | UInt8, 0–255 |
| 105 | TFlags | UInt8 |
| 106–127 | TInfoS | 22-byte NUL-terminated string with zero padding |

Character edits use CP437 and space padding. TInfoS allows 21 encoded bytes plus its NUL terminator and uses zero padding. A decoded historical Character field stops at its first NUL and removes trailing ASCII spaces. TInfoS keeps spaces before its terminator. Raw access and an unedited write keep all bytes, including bytes after historical NULs. The generic codec preserves the ASCII control range for bijective byte-level reads and writes. Fixed-field text editors reject controls, overflow and unrepresentable characters. ASCII mode is opt-in. Metadata from a different OEM encoding can be inspected as raw bytes.

DataType defines how FileType and the TInfo fields are interpreted. For Character ASCII/ANSI, TInfo1 and TInfo2 describe character dimensions and TFlags/TInfoS can describe display preferences/font. Bitmap types can report pixel dimensions and depth. BinaryText uses FileType for half the character width. XBin can report dimensions. Other types may assign different meanings to the same fields, such as a sample rate in Audio. The library exposes the original values, diagnoses unknown registered type combinations and selected ANSI flags, and leaves interpretation to applications. [File type table](https://www.acid.org/info/sauce/sauce.htm#FileType)

For registered type combinations, `nonzero_unused_field` warns once per unused TInfo1–4, TFlags or TInfoS field at its first nonzero byte. Unknown combinations retain their compatibility diagnostics. Warnings never zero or rewrite fields.

Revision 5 permits an unspecified FileSize. The rules below describe MoonSauce's additional evidence requirements for safely removing or updating a trailer. A readable record may still have an unsafe boundary. `inspect` shows its fields and diagnostics. `scan` uses the same strict decisions as `verify`.

| Boundary at the declared trailer | Strict | Compatible |
| --- | --- | --- |
| EOF and FileSize match | Remove the separator and trailer. Preserve all preceding bytes, including preceding EOF bytes. | Same |
| Missing EOF and FileSize matches the metadata start | Reject with `missing_eof`. | Remove only the trailer. Update adds the canonical separator. |
| Canonical empty payload, with EOF and FileSize 0 | Accept. | Same |
| FileSize 0 and inferred nonempty payload | Reject with `unspecified_file_size`. | Same |
| Size mismatch, including FileSize pointing past the apparent separator | Reject with `file_size_mismatch`. | Same |
| Conflicting COMNT, invalid version, insufficient data for declared comments, or a touching second header | Reject. | Same |

Auto-detection checks the exact final 128-byte slot for the complete `SAUCE` identifier. A shorter input or a different ID in that slot is classified as plain data. When parsing a caller-supplied, explicitly selected header, `decode_header` reports invalid lengths and IDs. Once the signature matches, unknown versions and damaged comment envelopes are differentiated from absence. Format warnings, such as historical padding or unknown types, allow access to the underlying record.

If a legacy payload ends with `0x1A` and has no dedicated separator, a FileSize pointing beyond that byte could also indicate a stale size on a marked file. Both policies refuse the ambiguity. For extraction only, `strip_keep_eof` (CLI `strip INPUT OUTPUT --keep-eof`) returns the bytes up to the start of COMNT or the header, including the final 0x1A. It requires this byte to be present and FileSize to equal the length with or without it. A missing marker, other size discrepancy, conflicting block or nested trailer still fails. This option does not decide whether the last byte belongs to the artwork.

With a corroborated EOF and length, an aligned COMNT in the payload cannot override the declared boundary. Competing markers inside the declared block remain suspect. Nested detection checks a complete 128-byte slot beginning with SAUCE and two decimal version digits at the payload end and across trailing Ctrl-Z bytes. A confirmed outer separator is excluded from that slot.

SAUCE carries no checksum or authentication. Boundary evidence is structural. If raw file data deliberately imitates a canonical trailer in all relevant fields, an automatic reader cannot distinguish that imitation from metadata.
