///|
let usage : String =
  #|MoonSauce — SAUCE00 metadata for ANSI and ASCII artwork
  #|
  #|  moonsauce inspect FILE [--json]
  #|  moonsauce verify FILE [--compatible] [--json]
  #|  moonsauce set INPUT OUTPUT [--compatible] [--json] [FIELD OPTIONS]
  #|  moonsauce strip INPUT OUTPUT [--compatible | --keep-eof] [--json]
  #|  moonsauce scan DIRECTORY [--json]
  #|
  #|Text fields: --title, --author, --group, --date (YYYYMMDD), --tinfos
  #|Numeric fields: --data-type, --file-type, --tinfo1 through --tinfo4, --tflags
  #|Repeat --comment TEXT to replace the comment block, or use --clear-comments.
  #|Use strip --keep-eof to retain the final 0x1A when FileSize includes it.
  #|Use --title=TEXT or --comment=TEXT when a literal value starts with --.
  #|Set and strip require a new output path. Scan visits regular files in DIRECTORY.
  #|Exit codes: 0 success, 1 absent metadata, 2 usage or I/O error, 3 invalid metadata or edit.

///|
priv enum Status {
  Valid
  Absent
  Invalid
  Unreadable
}

///|
priv struct Report {
  path : String
  status : Status
  record : @sauce.Record?
  diagnostics : Array[@sauce.Diagnostic]
  io_message : String?
}

///|
fn status_name(status : Status) -> String {
  match status {
    Valid => "valid"
    Absent => "absent"
    Invalid => "invalid"
    Unreadable => "io_error"
  }
}

///|
fn status_code(status : Status) -> Int32 {
  match status {
    Valid => 0
    Absent => 1
    Unreadable => 2
    Invalid => 3
  }
}

///|
fn severity_name(severity : @sauce.Severity) -> String {
  match severity {
    Error => "error"
    Warning => "warning"
    Compatibility => "compatibility"
  }
}

///|
fn escape_controls(value : String, plain : Bool) -> String {
  let result = StringBuilder()
  for character in value {
    let code = character.to_int()
    if (plain && code < 0x20) ||
      (code >= 0x7F && code <= 0x9F) ||
      code == 0x061C ||
      (code >= 0x200E && code <= 0x200F) ||
      (code >= 0x2028 && code <= 0x202E) ||
      (code >= 0x2066 && code <= 0x2069) {
      let digits = code.to_string(radix=16)
      result.write_string("\\u")
      result.write_view("0000"[:4 - digits.length()])
      result.write_string(digits)
    } else {
      result.write_char(character)
    }
  }
  result.to_string()
}

///|
fn escape_display(value : String) -> String {
  escape_controls(value, true)
}

///|
fn print_json(value : Json) -> Unit {
  println(escape_controls(value.stringify(), false))
}

///|
fn diagnostic_json(diagnostic : @sauce.Diagnostic) -> Json {
  {
    "code": Json::string(diagnostic.code),
    "severity": Json::string(severity_name(diagnostic.severity)),
    "message": Json::string(diagnostic.message),
    "offset": match diagnostic.offset {
      Some(offset) => Json(offset)
      None => Json::null()
    },
  }
}

///|
fn record_fields(
  record : @sauce.Record,
) -> Map[String, Json] raise @sauce.SauceError {
  let header = record.header()
  let fields = Map([])
  fields["id"] = Json::string(header.text(Id))
  fields["version"] = Json::string(header.text(Version))
  for option in text_options {
    fields[option.key] = Json::string(header.text(option.field))
  }
  fields["file_size"] = Json(header.number(FileSize))
  for option in number_options {
    fields[option.key] = Json(header.number(option.field))
  }
  fields["comment_count"] = Json(header.number(Comments))
  let comments = record.comments().map(line => @sauce.decode_comment(line[:]))
  fields["comments"] = Json(comments)
  fields["comment_summary"] = if comments.is_empty() {
    Json::null()
  } else {
    Json::string(comments[0])
  }
  fields
}

///|
fn report_json(report : Report) -> Json raise @sauce.SauceError {
  let diagnostics = report.diagnostics.map(diagnostic_json)
  if report.io_message is Some(message) {
    diagnostics.push({
      "code": "io_error",
      "severity": "error",
      "message": Json::string(message),
      "offset": Json::null(),
    })
  }
  {
    "path": Json::string(report.path),
    "status": Json::string(status_name(report.status)),
    "record": match report.record {
      Some(record) => Json::object(record_fields(record))
      None => Json::null()
    },
    "diagnostics": Json::array(diagnostics),
  }
}

///|
fn print_report(
  report : Report,
  json : Bool,
  show_record : Bool,
) -> Unit raise @sauce.SauceError {
  if json {
    print_json(report_json(report))
    return
  }
  let summary = escape_display("\{report.path}: \{status_name(report.status)}")
  if report.io_message is Some(message) {
    stderr(summary + ": " + escape_display(message))
    return
  }
  println(summary)
  if show_record && report.record is Some(record) {
    for key, value in record_fields(record) {
      println("  \{key}: \{escape_controls(value.stringify(), false)}")
    }
  }
  for diagnostic in report.diagnostics {
    let position = match diagnostic.offset {
      Some(offset) => " at byte \{offset}"
      None => ""
    }
    let label = "\{severity_name(diagnostic.severity)} [\{diagnostic.code}]\{position}"
    println(escape_display("  \{label}: \{diagnostic.message}"))
  }
}

///|
fn inspect_file(
  path : String,
  policy : @sauce.BoundaryPolicy?,
) -> Report raise CliError {
  let content = read_file(path)
  match @sauce.parse(content[:]) {
    @sauce.Absent =>
      { path, status: Absent, record: None, diagnostics: [], io_message: None, }
    @sauce.Invalid(diagnostic) =>
      {
        path,
        status: Invalid,
        record: None,
        diagnostics: [diagnostic],
        io_message: None,
      }
    @sauce.Present(parsed) => {
      let diagnostics = parsed.diagnostics()
      let mut status = Valid
      for diagnostic in diagnostics {
        if diagnostic.severity is @sauce.Error {
          status = Invalid
        }
      }
      if policy is Some(policy) {
        ignore(parsed.payload_end(policy~)) catch {
          @sauce.Failure(diagnostic) => {
            status = Invalid
            if !diagnostics.any(item => {
                item.code == diagnostic.code && item.offset == diagnostic.offset
              }) {
              diagnostics.push(diagnostic)
            }
          }
        }
      }
      {
        path,
        status,
        record: Some(parsed.record()),
        diagnostics,
        io_message: None,
      }
    }
  }
}

///|
fn apply_edits(
  record : @sauce.Record,
  request : Invocation,
) -> @sauce.Record raise @sauce.SauceError {
  let mut header = record.header()
  for change in request.text_changes {
    let (field, value) = change
    header = header.with_text(field, value)
  }
  for change in request.number_changes {
    let (field, value) = change
    header = header.with_number(field, value)
  }
  let edited = record.with_header(header)
  if request.comments is Some(comments) {
    edited.with_comments(
      comments.map(comment => @sauce.encode_comment(comment)),
    )
  } else {
    edited
  }
}

///|
fn art_file(path : String) -> Bool {
  let lowercase = path.to_lower()
  let extensions = [
    ".ans", ".ansi", ".asc", ".ascii", ".nfo", ".diz", ".txt", ".bin", ".xb", ".xbin",
    ".idf", ".tnd", ".avt", ".adf", ".pcb", ".rip",
  ]
  extensions.any(extension => lowercase.has_suffix(extension))
}

///|
fn scan_directory(path : String, json : Bool) -> Int32 raise {
  let paths = Array::from_fixed_array(list_files(path))
  paths.sort_by((left, right) => left.lexical_compare(right))
  let entries = []
  let mut invalid = false
  let mut unreadable = false
  for file in paths {
    if !art_file(file) {
      continue
    }
    let report = inspect_file(file, Some(Strict)) catch {
      Io(_, message) =>
        {
          path: file,
          status: Unreadable,
          record: None,
          diagnostics: [],
          io_message: Some(message),
        }
      error => raise error
    }
    if report.status is Invalid {
      invalid = true
    }
    if report.status is Unreadable {
      unreadable = true
    }
    if json {
      entries.push(report_json(report))
    } else {
      print_report(report, false, true)
    }
  }
  if json {
    print_json({
      "directory": Json::string(path),
      "entries": Json::array(entries),
    })
  }
  if unreadable {
    2
  } else if invalid {
    3
  } else {
    0
  }
}

///|
fn mutate_file(request : Invocation) -> Int32 raise {
  guard request.output is Some(output) else {
    raise Usage("missing output path")
  }
  let input = read_file(request.input)
  let result = match @sauce.parse(input[:]) {
    @sauce.Invalid(diagnostic) => {
      let report = {
        path: request.input,
        status: Invalid,
        record: None,
        diagnostics: [diagnostic],
        io_message: None,
      }
      print_report(report, request.json, false)
      return 3
    }
    @sauce.Absent if request.action == Strip => {
      let report = {
        path: request.input,
        status: Absent,
        record: None,
        diagnostics: [],
        io_message: None,
      }
      print_report(report, request.json, false)
      return 1
    }
    @sauce.Absent =>
      @sauce.attach(input[:], apply_edits(@sauce.Record::empty(), request))[:]
    @sauce.Present(_) if request.keep_eof => @sauce.strip_keep_eof(input[:])
    @sauce.Present(_) if request.action == Strip =>
      @sauce.strip(input[:], policy=request.policy)
    @sauce.Present(parsed) =>
      @sauce.update(
        input[:],
        apply_edits(parsed.record(), request),
        policy=request.policy,
      )[:]
  }
  write_new_file(output, result)
  if request.json {
    print_json({
      "status": "written",
      "input": Json::string(request.input),
      "output": Json::string(output),
      "bytes_written": Json(result.length()),
    })
  } else {
    println(escape_display("Wrote \{result.length()} bytes to \{output}"))
  }
  0
}

///|
fn execute(request : Invocation) -> Int32 raise {
  match request.action {
    Inspect | Verify => {
      let policy = if request.action == Verify {
        Some(request.policy)
      } else {
        None
      }
      let report = inspect_file(request.input, policy)
      print_report(report, request.json, request.action == Inspect)
      status_code(report.status)
    }
    Set | Strip => mutate_file(request)
    Scan => scan_directory(request.input, request.json)
  }
}

///|
fn main {
  let arguments = @env.args()
  let args = arguments[2:]
  let code = try {
    match parse_args(args) {
      None => {
        println(usage)
        0
      }
      Some(request) =>
        execute(request) catch {
          Io(path, message) => {
            let report = {
              path,
              status: Unreadable,
              record: None,
              diagnostics: [],
              io_message: Some(message),
            }
            print_report(report, request.json, false)
            2
          }
          @sauce.Failure(diagnostic) => {
            let report = {
              path: request.input,
              status: Invalid,
              record: None,
              diagnostics: [diagnostic],
              io_message: None,
            }
            print_report(report, request.json, false)
            3
          }
          error => raise error
        }
    }
  } catch {
    Usage(message) => {
      stderr(escape_display(message))
      stderr(usage)
      2
    }
    error => {
      stderr(escape_display(error.to_string()))
      2
    }
  }
  set_exit_code(code)
}
