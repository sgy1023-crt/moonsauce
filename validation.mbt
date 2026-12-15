///|
fn check_text(
  out : Array[Diagnostic],
  raw : BytesView,
  label : String,
  offset : Int32,
  terminated : Bool,
  encoding : Encoding,
) -> Unit {
  let zero = raw.find(b"\x00"[:])
  let end = zero.unwrap_or(raw.length())
  match zero {
    Some(index) if terminated =>
      if raw[index + 1:].iter().any(byte => byte != b'\x00') {
        out.push(
          issue(
            Warning,
            "tinfos_padding",
            "TInfoS contains nonzero bytes after its terminator",
            offset=offset + index + 1,
          ),
        )
      }
    None if terminated =>
      out.push(
        issue(
          Warning,
          "tinfos_missing_terminator",
          "TInfoS has no NUL terminator",
          offset~,
        ),
      )
    Some(index) =>
      out.push(
        issue(
          Compatibility,
          "legacy_nul_padding",
          "\{label} contains a legacy NUL terminator",
          offset=offset + index,
        ),
      )
    _ => ()
  }
  for i, byte in raw[:end] {
    if is_text_control(byte) {
      out.push(
        issue(
          Warning,
          "control_character",
          "\{label} contains a control character",
          offset=offset + i,
        ),
      )
      break
    }
  }
  if encoding == Ascii {
    for i, byte in raw[:end] {
      if byte >= b'\x80' {
        out.push(
          issue(
            Warning,
            "non_ascii_byte",
            "\{label} contains a byte outside ASCII",
            offset=offset + i,
          ),
        )
        break
      }
    }
  }
}

///|
fn check_type(header : Header, start : Int32, out : Array[Diagnostic]) -> Unit {
  let data_type = header.read_number(DataType)
  let file_type = header.read_number(FileType)
  let (data_at, _) = DataType.layout()
  let (file_at, _) = FileType.layout()
  let max_file_type = match data_type {
    0U | 6U | 8U => 0U
    1U => 8U
    2U => 13U
    3U => 3U
    4U => 24U
    5U => 255U
    7U => 9U
    _ => {
      out.push(
        issue(
          Compatibility,
          "unknown_data_type",
          "Unregistered SAUCE DataType \{data_type}",
          offset=start + data_at,
        ),
      )
      return
    }
  }
  if file_type > max_file_type {
    out.push(
      issue(
        Compatibility,
        "unknown_file_type",
        "Unregistered SAUCE FileType \{file_type} for DataType \{data_type}",
        offset=start + file_at,
      ),
    )
  }
  if data_type == 5U && file_type == 0U {
    out.push(
      issue(
        Warning,
        "binary_text_width_unspecified",
        "BinaryText FileType encodes half the character width",
        offset=start + file_at,
      ),
    )
  }
  if data_type == 5U || (data_type == 1U && file_type <= 2U) {
    let flags = header.read_number(TFlags)
    if (flags & 0xE0U) != 0U ||
      (flags & 0x06U) == 0x06U ||
      (flags & 0x18U) == 0x18U {
      let (flags_at, _) = TFlags.layout()
      out.push(
        issue(
          Warning,
          "reserved_ansi_flags",
          "ANSI flags use reserved bits or combinations",
          offset=start + flags_at,
        ),
      )
    }
  }
}

///|
/// Diagnose file-relative format issues while keeping the raw header available.
pub fn Parsed::diagnostics(
  self : Parsed,
  encoding~ : Encoding = Cp437,
) -> Array[Diagnostic] {
  let out = []
  match self.boundary {
    Confirmed(_, Some(diagnostic))
    | Legacy(_, diagnostic)
    | IncludesEof(diagnostic)
    | Unsafe(diagnostic) => out.push(diagnostic)
    Confirmed(_, None) => ()
  }
  let header = self.value.header_value
  let start = self.header_start
  for
    (field, label) in [
      (Title, "Title"),
      (Author, "Author"),
      (Group, "Group"),
      (TInfoS, "TInfoS"),
    ] {
    let (offset, _) = field.layout()
    check_text(
      out,
      header.raw(field),
      label,
      start + offset,
      field == TInfoS,
      encoding,
    )
  }
  if !is_valid_date(header.raw(Date)) {
    let (offset, _) = Date.layout()
    out.push(
      issue(
        Warning,
        "invalid_date",
        "Date is neither blank nor a Gregorian YYYYMMDD date",
        offset=start + offset,
      ),
    )
  }
  check_type(header, start, out)
  for i, line in self.value.lines {
    let offset = self.metadata_offset + comment_id.length() + i * comment_width
    check_text(out, line[:], "Comment \{i + 1}", offset, false, encoding)
  }
  out
}

///|
/// A plain file has no format diagnostics. Use parse to distinguish absence.
pub fn validate(
  data : BytesView,
  encoding~ : Encoding = Cp437,
) -> Array[Diagnostic] {
  match parse(data) {
    Absent => []
    Invalid(diagnostic) => [diagnostic]
    Present(parsed) => parsed.diagnostics(encoding~)
  }
}
