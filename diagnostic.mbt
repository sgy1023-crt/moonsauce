///|
#derive(Eq, Debug)
pub(all) enum Severity {
  Error
  Warning
  Compatibility
}

///|
#derive(Eq, Debug)
pub struct Diagnostic {
  severity : Severity
  code : String
  message : String
  offset : Int32?
}

///|
#derive(Debug)
pub suberror SauceError {
  Failure(Diagnostic)
}

///|
fn issue(
  severity : Severity,
  code : String,
  message : String,
  offset? : Int32,
) -> Diagnostic {
  { severity, code, message, offset, }
}

///|
fn problem(code : String, message : String, offset? : Int32) -> SauceError {
  Failure(issue(Error, code, message, offset?))
}
