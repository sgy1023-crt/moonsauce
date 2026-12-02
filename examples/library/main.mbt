///|
fn demonstrate() -> Unit raise @sauce.SauceError {
  let art = b"+-------+\n| hello |\n+-------+\n"
  let header = @sauce.Header::empty()
    .with_text(Title, "Hello grid")
    .with_number(DataType, 1U)
  let metadata = @sauce.Record::empty()
    .with_header(header)
    .with_comments([@sauce.encode_comment("An original demo")])
  let archived = @sauce.attach(art[:], metadata)
  match @sauce.parse(archived[:]) {
    Present(parsed) => println(parsed.record().header().text(Title))
    Invalid(diagnostic) => abort(diagnostic.message)
    Absent => abort("Missing metadata after attach")
  }
  println("Payload preserved: \{@sauce.strip(archived[:]).equal_to_bytes(art)}")
}

///|
fn main {
  demonstrate() catch {
    @sauce.Failure(diagnostic) => abort(diagnostic.message)
  }
}
