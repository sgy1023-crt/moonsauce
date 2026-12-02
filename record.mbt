///|
let comment_id : Bytes = b"COMNT"

///|
let eof_marker : Byte = b'\x1a'

///|
fn comment_block_size(count : Int32) -> Int32 {
  if count == 0 {
    0
  } else {
    comment_id.length() + count * comment_width
  }
}

///|
#derive(Eq, Debug)
pub struct Record {
  priv header_value : Header
  priv lines : Array[Bytes]
}

///|
pub fn Record::empty() -> Record {
  { header_value: Header::empty(), lines: [], }
}

///|
pub fn Record::header(self : Record) -> Header {
  self.header_value
}

///|
/// Return a copy of the comment list. Each immutable line has exactly 64 bytes.
pub fn Record::comments(self : Record) -> Array[Bytes] {
  self.lines.copy()
}

///|
/// Replace the header while deriving its Comments byte from the existing lines.
pub fn Record::with_header(self : Record, header : Header) -> Record {
  {
    ..self,
    header_value: header.set_number(
      Comments,
      self.lines.length().reinterpret_as_uint(),
    ),
  }
}

///|
pub fn Record::with_comments(
  self : Record,
  lines : Array[Bytes],
) -> Record raise SauceError {
  guard lines.length() <= max_comments else {
    raise problem(
      "too_many_comments", "SAUCE supports at most 255 comment lines",
    )
  }
  for i, line in lines {
    if line.length() != comment_width {
      raise problem(
        "invalid_field_length",
        "Comment line must contain exactly 64 bytes",
        offset=i,
      )
    }
  }
  {
    header_value: self.header_value.set_number(
      Comments,
      lines.length().reinterpret_as_uint(),
    ),
    lines: lines.copy(),
  }
}

///|
/// Serialize COMNT (when present) and the exact 128-byte header.
pub fn encode(record : Record) -> Bytes {
  let count = record.lines.length()
  if count == 0 {
    return record.header_value.to_bytes()
  }
  let block_size = comment_block_size(count)
  Bytes::makei(block_size + header_width, i => {
    if i < comment_id.length() {
      comment_id[i]
    } else if i < block_size {
      let line_offset = i - comment_id.length()
      record.lines[line_offset / comment_width][line_offset % comment_width]
    } else {
      record.header_value.raw_bytes[i - block_size]
    }
  })
}
