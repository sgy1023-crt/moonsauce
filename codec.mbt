///|
/// CP437 uses the standard text mapping for ASCII control bytes.
#derive(Eq, Debug)
pub(all) enum Encoding {
  Cp437
  Ascii
}

///|
let cp437_high : String = "ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■ "

///|
/// Decode every byte, including trailing spaces and control characters.
pub fn decode_text(
  data : BytesView,
  encoding~ : Encoding = Cp437,
) -> String raise SauceError {
  let text = StringBuilder(capacity=data.length())
  for i, byte in data {
    let value = byte.to_int()
    if value < 128 {
      text.write_char(byte.to_char())
    } else if encoding == Cp437 {
      text.write_char(
        cp437_high.code_unit_at(value - 128).to_int().unsafe_to_char(),
      )
    } else {
      raise problem("non_ascii_byte", "Byte is outside ASCII", offset=i)
    }
  }
  text.to_string()
}

///|
fn encode_char(
  character : Char,
  encoding : Encoding,
  offset : Int32,
) -> Byte raise SauceError {
  let value = character.to_int()
  if value < 128 {
    return value.to_byte()
  }
  if encoding == Cp437 {
    for i = 0; i < 128; i = i + 1 {
      if cp437_high.code_unit_at(i).to_int() == value {
        return (128 + i).to_byte()
      }
    }
  }
  raise problem(
    "unencodable_character",
    "Character is outside the requested encoding",
    offset~,
  )
}

///|
/// Encode text without padding. Unrepresentable characters raise an error.
pub fn encode_text(
  text : String,
  encoding~ : Encoding = Cp437,
) -> Bytes raise SauceError {
  let bytes : Array[Byte] = []
  for character in text {
    bytes.push(encode_char(character, encoding, bytes.length()))
  }
  Bytes::from_array(bytes[:])
}

///|
fn is_text_control(byte : Byte) -> Bool {
  byte < b' ' || byte == b'\x7f'
}

///|
fn pack_text(
  text : String,
  width : Int32,
  terminated : Bool,
  encoding : Encoding,
) -> Bytes raise SauceError {
  let capacity = if terminated { width - 1 } else { width }
  let padding = if terminated { b'\x00' } else { b' ' }
  let bytes = FixedArray::make(width, padding)
  let mut index = 0
  for character in text {
    guard index < capacity else {
      raise problem(
        "field_too_long",
        "Text exceeds the \{capacity}-byte field capacity",
      )
    }
    let byte = encode_char(character, encoding, index)
    if is_text_control(byte) {
      raise problem(
        "control_character",
        "Metadata text must be plain text",
        offset=index,
      )
    }
    bytes[index] = byte
    index += 1
  }
  Bytes::from_array(bytes[:])
}

///|
fn unpack_text(
  data : BytesView,
  terminated : Bool,
  encoding : Encoding,
) -> String raise SauceError {
  let mut end = data.find(b"\x00"[:]).unwrap_or(data.length())
  if !terminated {
    while end > 0 && data[end - 1] == b' ' {
      end -= 1
    }
  }
  decode_text(data[:end], encoding~)
}

///|
pub fn encode_comment(
  text : String,
  encoding~ : Encoding = Cp437,
) -> Bytes raise SauceError {
  pack_text(text, comment_width, false, encoding)
}

///|
pub fn decode_comment(
  data : BytesView,
  encoding~ : Encoding = Cp437,
) -> String raise SauceError {
  guard data.length() == comment_width else {
    raise problem(
      "invalid_field_length", "Comment must contain exactly 64 bytes",
    )
  }
  unpack_text(data, false, encoding)
}
