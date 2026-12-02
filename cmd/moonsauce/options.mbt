///|
priv suberror CliError {
  Usage(String)
  Io(String, String)
}

///|
#derive(Eq)
priv enum Action {
  Inspect
  Verify
  Set
  Strip
  Scan
}

///|
priv struct FieldOption {
  option : String
  key : String
  field : @sauce.Field
}

///|
let text_options : Array[FieldOption] = [
  { option: "--title", key: "title", field: Title, },
  { option: "--author", key: "author", field: Author, },
  { option: "--group", key: "group", field: Group, },
  { option: "--date", key: "date", field: Date, },
  { option: "--tinfos", key: "tinfos", field: TInfoS, },
]

///|
let number_options : Array[FieldOption] = [
  { option: "--data-type", key: "data_type", field: DataType, },
  { option: "--file-type", key: "file_type", field: FileType, },
  { option: "--tinfo1", key: "tinfo1", field: TInfo1, },
  { option: "--tinfo2", key: "tinfo2", field: TInfo2, },
  { option: "--tinfo3", key: "tinfo3", field: TInfo3, },
  { option: "--tinfo4", key: "tinfo4", field: TInfo4, },
  { option: "--tflags", key: "tflags", field: TFlags, },
]

///|
priv struct Invocation {
  action : Action
  input : String
  output : String?
  json : Bool
  policy : @sauce.BoundaryPolicy
  text_changes : Array[(@sauce.Field, String)]
  number_changes : Array[(@sauce.Field, UInt32)]
  comments : Array[String]?
}

///|
fn required_path(
  args : ArrayView[String],
  index : Int32,
) -> String raise CliError {
  guard index < args.length() else {
    raise Usage("missing file or directory path")
  }
  let path = args[index]
  guard path != "" && !path.has_prefix("--") else {
    raise Usage("expected a path before the options")
  }
  path
}

///|
fn option_value(
  args : ArrayView[String],
  index : Int32,
) -> String raise CliError {
  guard index + 1 < args.length() else {
    raise Usage("missing value for \{args[index]}")
  }
  args[index + 1]
}

///|
fn parse_uint(value : String, option : String) -> UInt32 raise CliError {
  let message = "\{option} expects an unsigned decimal integer (0 to 4294967295)"
  guard value != "" else { raise Usage(message) }
  let mut result = 0UL
  for character in value {
    guard character.is_ascii_digit() else { raise Usage(message) }
    result = result * 10UL + (character.to_int() - '0'.to_int()).to_uint64()
    guard result <= 0xFFFFFFFFUL else { raise Usage(message) }
  }
  result.to_uint()
}

///|
fn field_option(options : Array[FieldOption], option : String) -> @sauce.Field? {
  for item in options {
    if item.option == option {
      return Some(item.field)
    }
  }
  None
}

///|
fn parse_args(args : ArrayView[String]) -> Invocation? raise CliError {
  match args {
    [] | ["--help"] | ["-h"] => return None
    _ => ()
  }
  let action = match args[0] {
    "inspect" => Inspect
    "verify" => Verify
    "set" => Set
    "strip" => Strip
    "scan" => Scan
    command => raise Usage("unknown command \{command}")
  }
  if args.length() == 2 && (args[1] == "--help" || args[1] == "-h") {
    return None
  }
  let input = required_path(args, 1)
  let output = if action == Set || action == Strip {
    Some(required_path(args, 2))
  } else {
    None
  }
  let seen = Map([])
  let text_changes = []
  let number_changes = []
  let comments = []
  let mut index = if output is Some(_) { 3 } else { 2 }
  while index < args.length() {
    let option = args[index]
    if option != "--comment" && seen.contains(option) {
      raise Usage("duplicate option \{option}")
    }
    seen[option] = ()
    match option {
      "--json" => ()
      "--compatible" if action == Verify || action == Set || action == Strip =>
        ()
      "--clear-comments" if action == Set => ()
      "--comment" if action == Set => {
        comments.push(option_value(args, index))
        index += 1
      }
      _ if action == Set => {
        match
          (
            field_option(text_options, option),
            field_option(number_options, option),
          ) {
          (Some(field), _) =>
            text_changes.push((field, option_value(args, index)))
          (_, Some(field)) => {
            let value = parse_uint(option_value(args, index), option)
            number_changes.push((field, value))
          }
          _ => raise Usage("unknown option \{option}")
        }
        index += 1
      }
      _ => raise Usage("unknown option \{option}")
    }
    index += 1
  }
  if seen.contains("--clear-comments") && seen.contains("--comment") {
    raise Usage("--clear-comments and --comment are mutually exclusive")
  }
  Some({
    action,
    input,
    output,
    json: seen.contains("--json"),
    policy: if seen.contains("--compatible") {
      Compatible
    } else {
      Strict
    },
    text_changes,
    number_changes,
    comments: if seen.contains("--comment") || seen.contains("--clear-comments") {
      Some(comments)
    } else {
      None
    },
  })
}
