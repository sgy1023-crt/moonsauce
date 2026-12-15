///|
fn present(data : BytesView) -> @moonsauce.Parsed raise {
  match @moonsauce.parse(data) {
    Present(parsed) => parsed
    Invalid(diagnostic) => fail("Unexpected diagnostic: \{diagnostic.code}")
    Absent => fail("Expected a record")
  }
}

///|
fn failure(
  operation : () -> Unit raise @moonsauce.SauceError,
  code : String,
) -> Unit raise {
  let result = Ok(operation()) catch { e => Err(e) }
  match result {
    Err(@moonsauce.Failure(diagnostic)) => assert_eq(diagnostic.code, code)
    Ok(_) => fail("Expected \{code}")
  }
}

///|
fn patch(bytes : Bytes, offset : Int32, replacement : Bytes) -> Bytes {
  Bytes::makei(bytes.length(), i => {
    if i >= offset && i - offset < replacement.length() {
      replacement[i - offset]
    } else {
      bytes[i]
    }
  })
}

///|
fn raw_header() -> Bytes {
  b"SAUCE00" +
  b"Title" +
  Bytes::make(30, b' ') +
  b"Writer" +
  Bytes::make(14, b' ') +
  b"Crew" +
  Bytes::make(16, b' ') +
  b"20261202" +
  b"\xef\xcd\xab\x89\x01\x02\x34\x12\xcd\xab\x01\x80\xff\xff\x01\x11" +
  b"VGA\x00" +
  Bytes::make(18, b'\x00')
}

///|
test "ACiD revision 5 header layout and unsigned little endian fields" {
  let bytes = raw_header()
  assert_eq(bytes.length(), 128)
  let header = @moonsauce.decode_header(bytes[:])
  assert_eq(header.to_bytes(), bytes)
  assert_eq(header.raw(Id).to_owned(), b"SAUCE")
  assert_eq(header.raw(Version).to_owned(), b"00")
  assert_eq(header.text(Title), "Title")
  assert_eq(header.text(Author), "Writer")
  assert_eq(header.text(Group), "Crew")
  assert_eq(header.text(Date), "20261202")
  assert_eq(header.number(FileSize), 0x89ABCDEFU)
  assert_eq(header.number(DataType), 1U)
  assert_eq(header.number(FileType), 2U)
  assert_eq(header.number(TInfo1), 0x1234U)
  assert_eq(header.number(TInfo2), 0xABCDU)
  assert_eq(header.number(TInfo3), 0x8001U)
  assert_eq(header.number(TInfo4), 65535U)
  assert_eq(header.number(Comments), 1U)
  assert_eq(header.number(TFlags), 17U)
  assert_eq(header.text(TInfoS), "VGA")
  assert_eq(
    header.with_number(FileSize, 0xFFFFFFFFU).raw(FileSize).to_owned(),
    b"\xff\xff\xff\xff",
  )
  assert_eq(
    header.with_number(TInfo2, 0xCAFEU).to_bytes(),
    patch(bytes, 98, b"\xfe\xca"),
  )
  failure(() => ignore(header.with_number(TFlags, 256U)), "number_out_of_range")
  failure(
    () => ignore(header.with_number(TInfo1, 65536U)),
    "number_out_of_range",
  )
  failure(() => ignore(header.number(Title)), "wrong_field_type")
  failure(() => ignore(header.with_raw(Title, b"x"[:])), "invalid_field_length")
  failure(
    () => ignore(@moonsauce.decode_header(bytes[:127])),
    "invalid_header_length",
  )
  let bad_id = patch(bytes, 0, b"SO")
  failure(() => ignore(@moonsauce.decode_header(bad_id[:])), "invalid_id")
}

///|
test "minimum canonical file and binary payload with original EOF bytes" {
  let empty = @moonsauce.Record::empty()
  let data = @moonsauce.attach(b""[:], empty)
  assert_eq(data.length(), 129)
  assert_eq(data[0], b'\x1a')
  assert_eq(present(data[:]).payload_end(), 0)
  assert_eq(@moonsauce.strip(data[:]).to_owned(), b"")
  let payload = b"\x80\x1b\x00\x1aX\x1a\x1a"
  let full = @moonsauce.attach(payload[:], empty)
  assert_eq(full[7], b'\x1a')
  assert_eq(@moonsauce.strip(full[:]).to_owned(), payload)
  assert_eq(present(full[:]).diagnostics()[0].code, "repeated_eof")
  assert_eq(@moonsauce.get_payload(payload[:]).to_owned(), payload)
  let bare = empty.header().to_bytes()
  failure(() => ignore(@moonsauce.strip(bare[:])), "missing_eof")
  assert_eq(@moonsauce.strip(bare[:], policy=Compatible).to_owned(), b"")
}

///|
test "keeping EOF accepts only matching lengths and preserves every preceding byte" {
  let art = b"abc\x1a"
  let canonical = @moonsauce.attach(art[:], @moonsauce.Record::empty())
  let retained = art + b"\x1a"
  assert_eq(@moonsauce.strip_keep_eof(canonical[:]).to_owned(), retained)
  let counted = patch(canonical, 95, b"\x05")
  assert_eq(@moonsauce.strip_keep_eof(counted[:]).to_owned(), retained)
  failure(
    () => ignore(@moonsauce.strip(counted[:], policy=Compatible)),
    "file_size_mismatch",
  )
  let zero = patch(canonical, 95, b"\x00")
  failure(
    () => ignore(@moonsauce.strip_keep_eof(zero[:])),
    "unspecified_file_size",
  )
  let bad = patch(canonical, 95, b"\x06")
  failure(() => ignore(@moonsauce.strip_keep_eof(bad[:])), "file_size_mismatch")
  let missing = b"abcd" + canonical[5:].to_owned()
  failure(() => ignore(@moonsauce.strip_keep_eof(missing[:])), "missing_eof")
  let unknown = patch(canonical, 10, b"01")
  failure(
    () => ignore(@moonsauce.strip_keep_eof(unknown[:])),
    "unsupported_version",
  )
}

///|
test "a counted EOF may itself be part of an inner header" {
  let inner = @moonsauce.attach(b"art"[:], @moonsauce.Record::empty())
  let header = @moonsauce.Record::empty().header().with_number(FileSize, 132U)
  let double = patch(inner, 131, b"\x1a") + header.to_bytes()
  failure(() => ignore(@moonsauce.strip_keep_eof(double[:])), "nested_record")
}

///|
test "comment rows are fixed width, bounded, replaceable and owned" {
  let one = @moonsauce.encode_comment("first")
  let two = @moonsauce.encode_comment("second")
  let source = [one]
  let record = @moonsauce.Record::empty().with_comments(source)
  source[0] = two
  let copy = record.comments()
  copy[0] = two
  assert_eq(record.comments(), [one])
  let encoded = @moonsauce.encode(record)
  assert_eq(
    encoded[:69].to_owned(),
    b"COMNT" + b"first" + Bytes::make(59, b' '),
  )
  let large = record.with_comments(Array::make(255, two))
  let attached = @moonsauce.attach(b"art"[:], large)
  let parsed = present(attached[:])
  assert_eq(parsed.record().comments().length(), 255)
  assert_eq(parsed.record().comments()[254], two)
  assert_eq(parsed.record().header().number(Comments), 255U)
  let reduced = @moonsauce.update(attached[:], large.with_comments([two, one]))
  assert_eq(present(reduced[:]).record().comments(), [two, one])
  let removed = @moonsauce.update(reduced[:], record.with_comments([]))
  assert_eq(present(removed[:]).record().header().number(Comments), 0U)
  assert_eq(@moonsauce.strip(removed[:]).to_owned(), b"art")
  failure(
    () => ignore(large.with_comments(Array::make(256, one))),
    "too_many_comments",
  )
  failure(() => ignore(large.with_comments([b"short"])), "invalid_field_length")
}

///|
test "CP437 all byte values round trip and fixed-field policies" {
  let all = Bytes::makei(256, i => i.to_byte())
  assert_eq(@moonsauce.encode_text(@moonsauce.decode_text(all[:])), all)
  assert_eq(@moonsauce.decode_text(b"\x82\xb3\xdb\xea\xff"[:]), "é│█Ω ")
  assert_eq(@moonsauce.encode_text("ABC ", encoding=Ascii), b"ABC ")
  failure(
    () => ignore(@moonsauce.decode_text(b"\x80"[:], encoding=Ascii)),
    "non_ascii_byte",
  )
  failure(
    () => ignore(@moonsauce.encode_text("é", encoding=Ascii)),
    "unencodable_character",
  )
  failure(() => ignore(@moonsauce.encode_text("月")), "unencodable_character")
  let header = @moonsauce.Header::empty()
    .with_text(Title, "  café  ")
    .with_text(TInfoS, "VGA ")
  assert_eq(header.text(Title), "  café")
  assert_eq(header.raw(Title)[5], b'\x82')
  assert_eq(header.text(TInfoS), "VGA ")
  assert_eq(header.raw(TInfoS)[4], b'\x00')
  assert_eq(header.raw(TInfoS)[21], b'\x00')
  failure(
    () => ignore(header.with_text(TInfoS, "abcdefghijklmnopqrstuv")),
    "field_too_long",
  )
  failure(
    () => ignore(header.with_text(Author, "abcdefghijklmnopqrstu")),
    "field_too_long",
  )
  failure(
    () => ignore(header.with_text(Title, "escape\u001b")),
    "control_character",
  )
  failure(
    () => ignore(@moonsauce.encode_comment("\u0000")),
    "control_character",
  )
  failure(() => ignore(header.with_text(Date, "19000229")), "invalid_date")
  assert_eq(header.with_text(Date, "20000229").text(Date), "20000229")
  assert_eq(header.with_text(Date, "").raw(Date).to_owned(), b"        ")
}

///|
test "exact slot detection and malformed comment envelopes" {
  assert_true(@moonsauce.parse(b"SAUCE00"[:]) is Absent)
  let false_magic = b"SAUCE00" + Bytes::make(128, b'x')
  assert_true(@moonsauce.parse(false_magic[:]) is Absent)
  let record = @moonsauce.Record::empty().with_comments([
    @moonsauce.encode_comment("hello"),
  ])
  let bytes = @moonsauce.attach(b"art"[:], record)
  let version = patch(bytes, bytes.length() - 123, b"01")
  let magic = patch(bytes, bytes.length() - 128, b"BR")
  let corrupt = patch(bytes, 4, b"X")
  let no_count = patch(bytes, bytes.length() - 24, b"\x00")
  let too_many = patch(bytes, bytes.length() - 24, b"\xff")
  let truncated = bytes[:11].to_owned() + bytes[12:].to_owned()
  assert_true(@moonsauce.parse(magic[:]) is Absent)
  assert_eq(@moonsauce.validate(version[:])[0].code, "unsupported_version")
  assert_eq(
    @moonsauce.validate(version[:])[0].offset,
    Some(bytes.length() - 123),
  )
  assert_eq(
    @moonsauce.validate(corrupt[:])[0].code,
    "invalid_comment_signature",
  )
  assert_eq(@moonsauce.validate(no_count[:])[0].code, "comment_count_mismatch")
  assert_eq(@moonsauce.validate(too_many[:])[0].code, "truncated_comments")
  assert_eq(@moonsauce.validate(truncated[:])[0].code, "comment_count_mismatch")
  failure(
    () => ignore(@moonsauce.update(corrupt[:], record)),
    "invalid_comment_signature",
  )
  failure(
    () => ignore(@moonsauce.attach(version[:], record)),
    "unsupported_version",
  )
}

///|
test "strict and compatible boundary handling" {
  let payload = b"abc"
  let empty = @moonsauce.Record::empty()
  let bytes = @moonsauce.attach(payload[:], empty)
  let no_eof = payload + bytes[4:].to_owned()
  failure(() => ignore(@moonsauce.strip(no_eof[:])), "missing_eof")
  assert_eq(@moonsauce.strip(no_eof[:], policy=Compatible).to_owned(), payload)
  assert_eq(@moonsauce.update(no_eof[:], empty, policy=Compatible), bytes)
  let size_offset = bytes.length() - 38
  let wrong = patch(bytes, size_offset, b"\x04")
  let zero = patch(bytes, size_offset, b"\x00")
  let huge = patch(bytes, size_offset, b"\xff\xff\xff\xff")
  for input in [wrong, huge] {
    failure(() => ignore(@moonsauce.strip(input[:])), "file_size_mismatch")
    failure(
      () => ignore(@moonsauce.strip(input[:], policy=Compatible)),
      "file_size_mismatch",
    )
    failure(
      () => ignore(@moonsauce.update(input[:], empty)),
      "file_size_mismatch",
    )
  }
  failure(() => ignore(@moonsauce.strip(zero[:])), "unspecified_file_size")
  failure(
    () => ignore(@moonsauce.strip(zero[:], policy=Compatible)),
    "unspecified_file_size",
  )
  let nested_header = empty
    .header()
    .with_number(FileSize, bytes.length().reinterpret_as_uint())
  let nested = bytes + b"\x1a" + nested_header.to_bytes()
  failure(() => ignore(@moonsauce.strip(nested[:])), "nested_record")
  failure(() => ignore(@moonsauce.attach(bytes[:], empty)), "already_has_sauce")
  failure(() => ignore(@moonsauce.strip(payload[:])), "no_sauce")
}

///|
test "editing keeps historical raw fields and original payload" {
  let payload = b"\x1aSAUCE\xff\x00\x1b\n"
  let raw = patch(
    patch(raw_header(), 42, b"nom\x00legacy"),
    106,
    b"\xff\x00\xaa",
  )
  let header = @moonsauce.decode_header(raw[:])
    .with_number(DataType, 222U)
    .with_number(FileType, 239U)
  let raw_comment = b"note\x00\x81" + Bytes::make(58, b'\x03')
  let record = @moonsauce.Record::empty()
    .with_header(header)
    .with_comments([raw_comment])
  let data = @moonsauce.attach(payload[:], record)
  let before = Bytes::makei(data.length(), i => data[i])
  let parsed = present(data[:])
  assert_eq(parsed.record().header().text(Author), "nom")
  assert_eq(parsed.record().header().number(FileType), 239U)
  assert_eq(
    parsed.record().header().raw(TInfoS).to_owned(),
    header.raw(TInfoS).to_owned(),
  )
  assert_true(
    parsed.diagnostics().iter().any(d => d.code == "unknown_data_type"),
  )
  assert_true(
    parsed.diagnostics().iter().any(d => d.code == "legacy_nul_padding"),
  )
  assert_true(
    parsed
    .diagnostics(encoding=Ascii)
    .iter()
    .any(d => d.code == "non_ascii_byte"),
  )
  let edited = parsed.record().header().with_text(Title, "New title")
  let result = @moonsauce.update(data[:], parsed.record().with_header(edited))
  assert_eq(data, before)
  assert_eq(
    result,
    patch(data, data.length() - 121, edited.raw(Title).to_owned()),
  )
  assert_eq(
    @moonsauce.encode(parsed.record()),
    data[parsed.metadata_start():].to_owned(),
  )
  assert_eq(@moonsauce.get_payload(result[:]).to_owned(), payload)
  let known = parsed.record().with_header(edited.with_number(DataType, 1U))
  let diagnosed = @moonsauce.update(result[:], known)
  assert_true(
    @moonsauce.validate(diagnosed[:])
    .iter()
    .any(d => d.code == "unknown_file_type"),
  )
}

///|
test "fixed seed property and malformed inputs" {
  let state = Ref(0x7E57CAFEU)
  let next = () => {
    state.val = state.val * 1664525U + 1013904223U
    state.val
  }
  for iteration = 0; iteration < 512; iteration = iteration + 1 {
    let length = (next() >> 22).reinterpret_as_int()
    let payload = Bytes::makei(length, _ => (next() >> 24).to_byte())
    assert_true(@moonsauce.parse(payload[:]) is Absent)
    let comment_count = (next() >> 30).reinterpret_as_int()
    let comments = Array::makei(comment_count, i => {
      @moonsauce.encode_comment("entry \{i}")
    })
    let header = @moonsauce.Header::empty()
      .with_number(TFlags, next() >> 24)
      .with_number(TInfo4, next() >> 16)
    let record = @moonsauce.Record::empty()
      .with_header(header)
      .with_comments(comments)
    let encoded = @moonsauce.attach(payload[:], record)
    let decoded = present(encoded[:])
    assert_eq(decoded.record().comments(), comments)
    assert_eq(decoded.record().header().number(TInfo4), header.number(TInfo4))
    assert_eq(@moonsauce.strip(encoded[:]).to_owned(), payload)
    assert_eq(@moonsauce.update(encoded[:], decoded.record()), encoded)
    if comment_count != 0 {
      let bad_signature = patch(encoded, length + 1, b"XMNT!")
      assert_eq(
        @moonsauce.validate(bad_signature[:])[0].code,
        "invalid_comment_signature",
      )
      failure(
        () => ignore(@moonsauce.strip(bad_signature[:])),
        "invalid_comment_signature",
      )
    }
    let shifted_size = patch(
      encoded,
      encoded.length() - 38,
      b"\xff\xff\xff\xff",
    )
    failure(
      () => ignore(@moonsauce.update(shifted_size[:], record)),
      "file_size_mismatch",
    )
    let invalid = patch(encoded, encoded.length() - 123, b"99")
    assert_eq(@moonsauce.validate(invalid[:])[0].code, "unsupported_version")
    let fuzz = b"SAUCE00" + Bytes::makei(121, _ => (next() >> 24).to_byte())
    let status = @moonsauce.parse(fuzz[:])
    if fuzz[104] != b'\x00' {
      assert_true(status is Invalid(_))
      assert_eq(@moonsauce.validate(fuzz[:])[0].code, "truncated_comments")
    } else {
      assert_true(status is Present(_))
    }
  }
}

///|
test "two EOF-supported COMNT starts are ambiguous" {
  let record = @moonsauce.Record::empty()
  let header = record
    .header()
    .with_number(FileSize, 3U)
    .with_number(Comments, 2U)
  let data = b"abc\x1aCOMNT" +
    Bytes::make(58, b'A') +
    b"\x1aCOMNT" +
    Bytes::make(64, b'B') +
    header.to_bytes()
  assert_eq(@moonsauce.validate(data[:])[0].code, "comment_count_mismatch")
  failure(() => ignore(@moonsauce.strip(data[:])), "comment_count_mismatch")
  failure(
    () => ignore(@moonsauce.strip(data[:], policy=Compatible)),
    "comment_count_mismatch",
  )
  let literal = patch(data, 67, b"A")
  assert_eq(@moonsauce.strip(literal[:]).to_owned(), b"abc")
}

///|
test "nested records remain ambiguous across repeated EOF separators" {
  let record = @moonsauce.Record::empty()
  let inner = @moonsauce.attach(b"art"[:], record)
  let outer = record
    .header()
    .with_number(FileSize, (inner.length() + 1).reinterpret_as_uint())
  let data = inner + b"\x1a\x1a" + outer.to_bytes()
  failure(() => ignore(@moonsauce.strip(data[:])), "nested_record")
}

///|
test "the outer separator cannot complete a nested record in ordinary text" {
  let text = b"SAUCEPAN" + Bytes::make(119, b' ')
  let empty = @moonsauce.Record::empty()
  for payload in [text, b"prefix" + text, b"SAUCE00" + Bytes::make(120, b'x')] {
    let tagged = @moonsauce.attach(payload[:], empty)
    assert_eq(@moonsauce.strip(tagged[:]).to_owned(), payload)
    assert_eq(@moonsauce.update(tagged[:], empty), tagged)
  }
}

///|
test "a word beginning with SAUCE is not a nested header" {
  let payload = b"prefix\nSAUCEPAN" + Bytes::make(120, b' ')
  let header = @moonsauce.Header::empty().with_number(
    FileSize,
    payload.length().reinterpret_as_uint(),
  )
  let tagged = payload + b"\x1a" + header.to_bytes()
  assert_eq(@moonsauce.strip(tagged[:]).to_owned(), payload)
  let versioned = patch(tagged, 12, b"01")
  failure(() => ignore(@moonsauce.strip(versioned[:])), "nested_record")
}

///|
test "a comment marker inside a size-confirmed payload stays in the payload" {
  let plain = @moonsauce.Record::empty()
  let annotated = plain.with_comments([
    @moonsauce.encode_comment("real comment"),
  ])
  for (record, padding) in [(plain, 63), (annotated, 58)] {
    let payload = b"prefix\x1aCOMNT" + Bytes::make(padding, b'x')
    let tagged = @moonsauce.attach(payload[:], record)
    let parsed = present(tagged[:])
    assert_eq(parsed.record().comments(), record.comments())
    assert_eq(@moonsauce.strip(tagged[:]).to_owned(), payload)
    assert_eq(
      @moonsauce.strip(tagged[:], policy=Compatible).to_owned(),
      payload,
    )
    assert_eq(@moonsauce.update(tagged[:], parsed.record()), tagged)
  }
}
