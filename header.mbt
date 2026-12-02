///|
let header_width : Int32 = 128

///|
let comment_width : Int32 = 64

///|
let max_comments : Int32 = 255

///|
let sauce_id : Bytes = b"SAUCE"

///|
let sauce_version : Bytes = b"00"

///|
#derive(Eq, Debug)
pub(all) enum Field {
  Id
  Version
  Title
  Author
  Group
  Date
  FileSize
  DataType
  FileType
  TInfo1
  TInfo2
  TInfo3
  TInfo4
  Comments
  TFlags
  TInfoS
}

///|
fn Field::layout(self : Field) -> (Int32, Int32) {
  match self {
    Id => (0, 5)
    Version => (5, 2)
    Title => (7, 35)
    Author => (42, 20)
    Group => (62, 20)
    Date => (82, 8)
    FileSize => (90, 4)
    DataType => (94, 1)
    FileType => (95, 1)
    TInfo1 => (96, 2)
    TInfo2 => (98, 2)
    TInfo3 => (100, 2)
    TInfo4 => (102, 2)
    Comments => (104, 1)
    TFlags => (105, 1)
    TInfoS => (106, 22)
  }
}

///|
fn Field::is_text(self : Field) -> Bool {
  match self {
    Id | Version | Title | Author | Group | Date | TInfoS => true
    _ => false
  }
}

///|
#derive(Eq, Debug)
pub struct Header {
  priv raw_bytes : Bytes
}

///|
pub fn Header::empty() -> Header {
  let (text_start, _) = Title.layout()
  let (size_start, _) = FileSize.layout()
  let raw_bytes = Bytes::makei(header_width, i => {
    if i < text_start {
      if i < sauce_id.length() {
        sauce_id[i]
      } else {
        sauce_version[i - sauce_id.length()]
      }
    } else if i < size_start {
      b' '
    } else {
      b'\x00'
    }
  })
  { raw_bytes, }
}

///|
/// Validate the fixed-width header independently of its file and comment block.
pub fn decode_header(data : BytesView) -> Header raise SauceError {
  guard data.length() == header_width else {
    raise problem(
      "invalid_header_length", "SAUCE header must contain exactly 128 bytes",
    )
  }
  let (version_start, version_width) = Version.layout()
  guard data[:version_start].equal_to_bytes(sauce_id) else {
    raise problem("invalid_id", "Expected SAUCE identifier", offset=0)
  }
  guard data[version_start:version_start + version_width].equal_to_bytes(
    sauce_version,
  ) else {
    raise problem(
      "unsupported_version",
      "Expected SAUCE version 00",
      offset=version_start,
    )
  }
  { raw_bytes: data.to_owned(), }
}

///|
pub fn Header::to_bytes(self : Header) -> Bytes {
  self.raw_bytes
}

///|
pub fn Header::raw(self : Header, field : Field) -> BytesView {
  let (offset, width) = field.layout()
  self.raw_bytes[offset:offset + width]
}

///|
fn Header::read_number(self : Header, field : Field) -> UInt32 {
  let mut value = 0U
  for i, byte in self.raw(field) {
    value = value | (byte.to_uint() << (8 * i))
  }
  value
}

///|
pub fn Header::number(self : Header, field : Field) -> UInt32 raise SauceError {
  guard !field.is_text() else {
    raise problem(
      "wrong_field_type", "Field does not contain an unsigned number",
    )
  }
  self.read_number(field)
}

///|
pub fn Header::text(
  self : Header,
  field : Field,
  encoding~ : Encoding = Cp437,
) -> String raise SauceError {
  guard field.is_text() else {
    raise problem("wrong_field_type", "Field does not contain text")
  }
  unpack_text(self.raw(field), field == TInfoS, encoding)
}

///|
fn Header::replace(self : Header, field : Field, bytes : BytesView) -> Header {
  let (offset, width) = field.layout()
  let raw_bytes = Bytes::makei(header_width, i => {
    if i >= offset && i < offset + width {
      bytes[i - offset]
    } else {
      self.raw_bytes[i]
    }
  })
  { raw_bytes, }
}

///|
/// Replace exactly one field. ID and version must retain their SAUCE00 values.
pub fn Header::with_raw(
  self : Header,
  field : Field,
  bytes : BytesView,
) -> Header raise SauceError {
  let (_, width) = field.layout()
  guard bytes.length() == width else {
    raise problem(
      "invalid_field_length",
      "Raw field must contain exactly \{width} bytes",
    )
  }
  match field {
    Id if !bytes.equal_to_bytes(sauce_id) =>
      raise problem("invalid_id", "Expected SAUCE identifier")
    Version if !bytes.equal_to_bytes(sauce_version) =>
      raise problem("unsupported_version", "Expected SAUCE version 00")
    _ => self.replace(field, bytes)
  }
}

///|
fn Header::set_number(self : Header, field : Field, value : UInt32) -> Header {
  let (_, width) = field.layout()
  let bytes = Bytes::makei(width, i => (value >> (8 * i)).to_byte())
  self.replace(field, bytes[:])
}

///|
pub fn Header::with_number(
  self : Header,
  field : Field,
  value : UInt32,
) -> Header raise SauceError {
  guard !field.is_text() else {
    raise problem(
      "wrong_field_type", "Field does not contain an unsigned number",
    )
  }
  let (_, width) = field.layout()
  if width < 4 && value >= 1U << (8 * width) {
    raise problem(
      "number_out_of_range",
      "Number exceeds the \{width}-byte unsigned field capacity",
    )
  }
  self.set_number(field, value)
}

///|
pub fn Header::with_text(
  self : Header,
  field : Field,
  text : String,
  encoding~ : Encoding = Cp437,
) -> Header raise SauceError {
  guard field.is_text() else {
    raise problem("wrong_field_type", "Field does not contain text")
  }
  let (_, width) = field.layout()
  let bytes = pack_text(text, width, field == TInfoS, encoding)
  if field == Date && !is_valid_date(bytes[:]) {
    raise problem(
      "invalid_date", "Date must be empty or a real Gregorian date in YYYYMMDD format",
    )
  }
  self.with_raw(field, bytes[:])
}

///|
fn decimal(data : BytesView) -> Int32 {
  let mut value = 0
  for byte in data {
    if byte < b'0' || byte > b'9' {
      return -1
    }
    value = value * 10 + byte.to_int() - b'0'.to_int()
  }
  value
}

///|
fn is_valid_date(data : BytesView) -> Bool {
  if data.equal_to_bytes(b"        ") {
    return true
  }
  let year = decimal(data[:4])
  let month = decimal(data[4:6])
  let day = decimal(data[6:])
  if year < 1 || month < 1 || month > 12 || day < 1 {
    return false
  }
  let days = match month {
    2 =>
      if year % 400 == 0 || (year % 4 == 0 && year % 100 != 0) {
        29
      } else {
        28
      }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
  day <= days
}
