///|
test "a following flag never becomes a missing option value" {
  for
    (field, flag) in [
      ("--title", "--json"),
      ("--comment", "--compatible"),
      ("--tinfo1", "--json"),
      ("--author", "-h"),
    ] {
    let args = ["set", "input", "output", field, flag]
    let result = try {
      ignore(parse_args(args[:]))
      None
    } catch {
      Usage(message) => Some(message)
      Io(_, message) => fail("Unexpected I/O error: \{message}")
    }
    assert_eq(result, Some("missing value for \{field}"))
  }
}

///|
test "attached values preserve flag-shaped text, empty strings, and equals signs" {
  let args = [
    "set", "input", "output", "--title=--json", "--group=", "--data-type=1", "--comment=key=value",
    "--comment", "second", "--json",
  ]
  guard parse_args(args[:]) is Some(request) else {
    fail("Expected set invocation")
  }
  assert_true(request.json)
  assert_eq(request.text_changes, [(Title, "--json"), (Group, "")])
  assert_eq(request.number_changes, [(DataType, 1U)])
  assert_eq(request.comments, Some(["key=value", "second"]))
}

///|
test "switches reject an attached value" {
  let args = ["inspect", "input", "--json=false"]
  let result = try {
    ignore(parse_args(args[:]))
    false
  } catch {
    Usage(_) => true
    Io(_, message) => fail("Unexpected I/O error: \{message}")
  }
  assert_true(result)
}
