///|
#derive(Debug)
pub(all) enum Detection {
  Absent
  Invalid(Diagnostic)
  Present(Parsed)
}

///|
#derive(Eq, Debug)
pub(all) enum BoundaryPolicy {
  Strict
  Compatible
}

///|
#derive(Debug)
priv enum Boundary {
  Confirmed(Int32, Diagnostic?)
  Legacy(Int32, Diagnostic)
  IncludesEof(Diagnostic)
  Unsafe(Diagnostic)
}

///|
#derive(Debug)
pub struct Parsed {
  priv value : Record
  priv boundary : Boundary
  priv header_start : Int32
  priv metadata_offset : Int32
}

///|
pub fn Parsed::record(self : Parsed) -> Record {
  self.value
}

///|
/// Byte offset of COMNT or, when no comments are declared, the header.
pub fn Parsed::metadata_start(self : Parsed) -> Int32 {
  self.metadata_offset
}

///|
pub fn Parsed::payload_end(
  self : Parsed,
  policy~ : BoundaryPolicy = Strict,
) -> Int32 raise SauceError {
  match self.boundary {
    Confirmed(end, _) => end
    Legacy(end, _) if policy == Compatible => end
    Legacy(_, diagnostic) | IncludesEof(diagnostic) | Unsafe(diagnostic) =>
      raise Failure(diagnostic)
  }
}

///|
fn has_id_at(data : BytesView, end : Int32) -> Bool {
  let start = end - header_width
  start >= 0 && data[start:start + sauce_id.length()].equal_to_bytes(sauce_id)
}

///|
/// Detect the exact EOF-relative SAUCE slot and keep structurally readable legacy records.
pub fn parse(data : BytesView) -> Detection {
  let header_start = data.length() - header_width
  if !has_id_at(data, data.length()) {
    return Absent
  }
  let header = decode_header(data[header_start:]) catch {
    Failure(diagnostic) => {
      let offset = header_start + diagnostic.offset.unwrap_or(0)
      return Invalid({ ..diagnostic, offset: Some(offset), })
    }
  }
  let count = header.read_number(Comments).reinterpret_as_int()
  let metadata_offset = header_start - comment_block_size(count)
  if metadata_offset < 0 {
    return Invalid(
      issue(
        Error,
        "truncated_comments",
        "Declared comment block extends before the start of the input",
        offset=header_start,
      ),
    )
  }
  let size = header.read_number(FileSize)
  if has_conflicting_comments(data, header_start, metadata_offset, size) {
    return Invalid(
      issue(
        Error,
        "comment_count_mismatch",
        "Another COMNT boundary conflicts with the declared comment count",
        offset=metadata_offset,
      ),
    )
  }
  if count > 0 &&
    !data[metadata_offset:metadata_offset + comment_id.length()].equal_to_bytes(
      comment_id,
    ) {
    return Invalid(
      issue(
        Error,
        "invalid_comment_signature",
        "Expected COMNT at the declared comment block start",
        offset=metadata_offset,
      ),
    )
  }
  let lines = Array::makei(count, i => {
    let start = metadata_offset + comment_id.length() + i * comment_width
    data[start:start + comment_width].to_owned()
  })
  let boundary = resolve_boundary(data, metadata_offset, size)
  Present({
    value: { header_value: header, lines, },
    boundary,
    header_start,
    metadata_offset,
  })
}

///|
fn supports_comment_start(
  data : BytesView,
  start : Int32,
  header_start : Int32,
  size : UInt32,
) -> Bool {
  if start < 0 || header_start - start < comment_id.length() {
    return false
  }
  data[start:start + comment_id.length()].equal_to_bytes(comment_id) &&
  (
    (start > 0 && data[start - 1] == eof_marker) ||
    (size != 0U && size == start.reinterpret_as_uint())
  )
}

///|
/// Look only within the maximum v00 comment window and at a corroborating FileSize.
fn has_conflicting_comments(
  data : BytesView,
  header_start : Int32,
  expected : Int32,
  size : UInt32,
) -> Bool {
  if size > 0U && size <= header_start.reinterpret_as_uint() {
    let start = size.reinterpret_as_int()
    for candidate in [start, start + 1] {
      if candidate != expected &&
        supports_comment_start(data, candidate, header_start, size) {
        return true
      }
    }
  }
  // A matching EOF and FileSize place earlier COMNT text inside the artwork.
  // A second start inside the declared comment block still conflicts.
  let confirmed = expected > 0 &&
    data[expected - 1] == eof_marker &&
    size == (expected - 1).reinterpret_as_uint()
  for count = 1; count <= max_comments; count = count + 1 {
    let start = header_start - comment_block_size(count)
    if start < 0 || (confirmed && start <= expected) {
      break
    }
    // Require boundary evidence so literal COMNT text in a line stays legal.
    if start != expected &&
      supports_comment_start(data, start, header_start, size) {
      return true
    }
  }
  false
}

///|
fn has_touching_record(payload : BytesView) -> Bool {
  let (version_offset, width) = Version.layout()
  for end = payload.length(); end >= header_width; end = end - 1 {
    if has_id_at(payload, end) {
      // Even an unsupported numeric version may mark a real inner trailer.
      let version = end - header_width + version_offset
      if decimal(payload[version:version + width]) >= 0 {
        return true
      }
    }
    if payload[end - 1] != eof_marker {
      break
    }
  }
  false
}

///|
fn resolve_boundary(data : BytesView, start : Int32, size : UInt32) -> Boundary {
  let marked = start > 0 && data[start - 1] == eof_marker
  let end = if marked { start - 1 } else { start }
  if size == 0U && end != 0 {
    return Unsafe(
      issue(
        Error,
        "unspecified_file_size",
        "FileSize is zero and the non-empty payload boundary cannot be confirmed",
        offset=end,
      ),
    )
  }
  let includes_eof = marked && size == start.reinterpret_as_uint()
  if !includes_eof && size != end.reinterpret_as_uint() {
    return Unsafe(
      issue(
        Error,
        "file_size_mismatch",
        "FileSize does not confirm the payload boundary",
        offset=end,
      ),
    )
  }
  // A counted 0x1A can be the last byte of an inner header.
  let payload_limit = if includes_eof { start } else { end }
  if has_touching_record(data[:payload_limit]) {
    return Unsafe(
      issue(
        Error,
        "nested_record",
        "Another SAUCE record touches the payload boundary",
        offset=end,
      ),
    )
  }
  if includes_eof {
    return IncludesEof(
      issue(
        Error,
        "file_size_mismatch",
        "FileSize includes the final 0x1A. Only extraction preserving this byte is safe",
        offset=end,
      ),
    )
  }
  if !marked {
    return Legacy(
      end,
      issue(
        Compatibility,
        "missing_eof",
        "EOF separator is missing, but FileSize matches the metadata boundary",
        offset=end,
      ),
    )
  }
  let diagnostic = if end > 0 && data[end - 1] == eof_marker {
    Some(
      issue(
        Compatibility,
        "repeated_eof",
        "FileSize identifies the last EOF as the separator and prior EOF bytes as payload",
        offset=end,
      ),
    )
  } else {
    None
  }
  Confirmed(end, diagnostic)
}

///|
fn require_record(data : BytesView) -> Parsed raise SauceError {
  match parse(data) {
    Absent =>
      raise problem(
        "no_sauce", "No SAUCE record occupies the final 128-byte slot",
      )
    Invalid(diagnostic) => raise Failure(diagnostic)
    Present(parsed) => parsed
  }
}

///|
/// Return a zero-copy view of the confirmed payload. Plain inputs are returned as-is.
pub fn get_payload(
  data : BytesView,
  policy~ : BoundaryPolicy = Strict,
) -> BytesView raise SauceError {
  match parse(data) {
    Absent => data
    Invalid(diagnostic) => raise Failure(diagnostic)
    Present(parsed) => data[:parsed.payload_end(policy~)]
  }
}

///|
/// Remove one confirmed metadata trailer, including its confirmed EOF separator.
pub fn strip(
  data : BytesView,
  policy~ : BoundaryPolicy = Strict,
) -> BytesView raise SauceError {
  let parsed = require_record(data)
  data[:parsed.payload_end(policy~)]
}

///|
/// Extract all bytes before COMNT or the header, retaining the final 0x1A.
/// FileSize must match the length with or without that byte.
pub fn strip_keep_eof(data : BytesView) -> BytesView raise SauceError {
  let parsed = require_record(data)
  match parsed.boundary {
    Confirmed(_, _) | IncludesEof(_) => data[:parsed.metadata_start()]
    Legacy(_, diagnostic) | Unsafe(diagnostic) => raise Failure(diagnostic)
  }
}

///|
fn write_file(payload : BytesView, record : Record) -> Bytes raise SauceError {
  let end = payload.length()
  let header = record.header_value.set_number(
    FileSize,
    end.reinterpret_as_uint(),
  )
  let trailer = encode(record.with_header(header))
  guard end <= 2147483647 - 1 - trailer.length() else {
    raise problem(
      "file_too_large", "SAUCE output exceeds the maximum contiguous byte length",
    )
  }
  let output = Bytes::makei(end + 1 + trailer.length(), i => {
    if i < end {
      payload[i]
    } else if i == end {
      eof_marker
    } else {
      trailer[i - end - 1]
    }
  })
  // Raw fields and arbitrary payloads can themselves resemble a second trailer.
  let written = require_record(output[:])
  ignore(written.payload_end())
  output
}

///|
/// Append canonical metadata to a file without a SAUCE record.
pub fn attach(data : BytesView, record : Record) -> Bytes raise SauceError {
  match parse(data) {
    Absent => write_file(data, record)
    Invalid(diagnostic) => raise Failure(diagnostic)
    Present(_) =>
      raise problem(
        "already_has_sauce", "Use update to replace existing SAUCE metadata",
      )
  }
}

///|
/// Replace existing metadata, preserving exactly the confirmed payload.
pub fn update(
  data : BytesView,
  record : Record,
  policy~ : BoundaryPolicy = Strict,
) -> Bytes raise SauceError {
  write_file(strip(data, policy~), record)
}
