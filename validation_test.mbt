///|
fn file_with_extensions(
  data_type : UInt32,
  file_type : UInt32,
) -> Bytes raise @moonsauce.SauceError {
  let header = @moonsauce.Header::empty()
    .with_number(DataType, data_type)
    .with_number(FileType, file_type)
    .with_number(TInfo1, 257U)
    .with_number(TInfo2, 77U)
    .with_number(TInfo3, 16U)
    .with_number(TInfo4, 9U)
    .with_number(TFlags, 1U)
    .with_text(TInfoS, "IBM VGA")
  let record = @moonsauce.Record::empty().with_header(header)
  @moonsauce.attach(b"art"[:], record)
}

///|
test "Revision 5 detects only unused extension fields in registered formats" {
  let cases : Array[(UInt32, UInt32, Array[Int32])] = [
    (0U, 0U, [96, 98, 100, 102, 105, 106]), // None
    (1U, 0U, [100, 102]), // ASCII
    (1U, 1U, [100, 102]), // ANSi
    (1U, 2U, [100, 102]), // ANSiMation
    (1U, 3U, [102, 105, 106]), // RIP
    (1U, 4U, [100, 102, 105, 106]), // PCBoard
    (1U, 5U, [100, 102, 105, 106]), // Avatar
    (1U, 6U, [96, 98, 100, 102, 105, 106]), // HTML
    (1U, 7U, [96, 98, 100, 102, 105, 106]), // Source
    (1U, 8U, [100, 102, 105, 106]), // TundraDraw
    (2U, 13U, [102, 105, 106]), // AVI
    (3U, 3U, [96, 98, 100, 102, 105, 106]), // 3DS
    (4U, 15U, [96, 98, 100, 102, 105, 106]), // WAV
    (4U, 16U, [98, 100, 102, 105, 106]), // SMP8
    (4U, 19U, [98, 100, 102, 105, 106]), // SMP16S
    (4U, 20U, [96, 98, 100, 102, 105, 106]), // PATCH8
    (5U, 255U, [96, 98, 100, 102]), // BinaryText width
    (6U, 0U, [100, 102, 105, 106]), // XBin
    (7U, 9U, [96, 98, 100, 102, 105, 106]), // SQZ
    (8U, 0U, [96, 98, 100, 102, 105, 106]), // Executable
  ]
  for case in cases {
    let (data_type, file_type, field_offsets) = case
    let data = file_with_extensions(data_type, file_type)
    let diagnostics = @moonsauce.validate(data[:])
    assert_eq(
      diagnostics.map(d => (d.code, d.severity, d.offset)),
      field_offsets.map(offset => {
        ("nonzero_unused_field", @moonsauce.Warning, Some(4 + offset))
      }),
    )
  }
}

///|
test "unused field offsets point at the first nonzero byte after comments" {
  let header = @moonsauce.Header::empty()
    .with_number(DataType, 1U)
    .with_number(FileType, 1U)
    .with_number(TFlags, 255U)
    .with_number(TInfo4, 256U)
  let record = @moonsauce.Record::empty()
    .with_header(header)
    .with_comments([@moonsauce.encode_comment("note")])
  let data = @moonsauce.attach(b"art"[:], record)
  let header_start = data.length() - 128
  assert_eq(@moonsauce.validate(data[:]).map(d => (d.code, d.offset)), [
    ("reserved_ansi_flags", Some(header_start + 105)),
    ("nonzero_unused_field", Some(header_start + 103)),
  ])
}

///|
test "unused fields diagnose nonzero padding without rewriting metadata" {
  let raw_tinfos = b"\x00\x80" + Bytes::make(20, b'\x00')
  let header = @moonsauce.Header::empty().with_raw(TInfoS, raw_tinfos[:])
  let record = @moonsauce.Record::empty().with_header(header)
  let data = @moonsauce.attach(b"art"[:], record)
  let diagnostics = @moonsauce.validate(data[:])
  assert_eq(diagnostics.map(d => (d.code, d.severity, d.offset)), [
    ("tinfos_padding", @moonsauce.Warning, Some(111)),
    ("nonzero_unused_field", @moonsauce.Warning, Some(111)),
  ])
  match @moonsauce.parse(data[:]) {
    Present(parsed) => {
      assert_eq(parsed.record().header().raw(TInfoS).to_owned(), raw_tinfos)
      assert_eq(@moonsauce.update(data[:], parsed.record()), data)
    }
    _ => fail("Expected readable data with preserved extension bytes")
  }
}

///|
test "TInfoS padding points to the first dirty byte after intervening NULs" {
  let raw = b"X\x00\x00\x00dY" + Bytes::make(16, b'\x00')
  let header = @moonsauce.Header::empty()
    .with_number(DataType, 1U)
    .with_raw(TInfoS, raw[:])
  let data = @moonsauce.attach(
    b"P"[:],
    @moonsauce.Record::empty().with_header(header),
  )
  assert_eq(@moonsauce.validate(data[:]).map(d => (d.code, d.offset)), [
    ("tinfos_padding", Some(112)),
  ])
}

///|
test "unknown type combinations keep their compatibility diagnostics" {
  let unknown_type = file_with_extensions(253U, 255U)
  let unknown_subtype = file_with_extensions(1U, 255U)
  assert_eq(@moonsauce.validate(unknown_type[:]).map(d => d.code), [
    "unknown_data_type",
  ])
  assert_eq(@moonsauce.validate(unknown_subtype[:]).map(d => d.code), [
    "unknown_file_type",
  ])
}
