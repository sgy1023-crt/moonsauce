use icy_sauce::{SauceDataType, SauceDate, SauceError, SauceRecord, SauceRecordBuilder};
use std::{env, error::Error, fs, path::Path};

fn write_fixture(input: &Path, output: &Path) -> Result<(), Box<dyn Error>> {
    let mut payload = fs::read(input)?;
    let record = SauceRecordBuilder::default()
        .title(b"R\x82tro Grid"[..].into())?
        .author("Aster".into())?
        .group("Grid Lab".into())?
        .date(SauceDate::new(2024, 2, 29))
        .file_size(u32::try_from(payload.len())?)
        .data_type(SauceDataType::Character)
        .file_type(1)
        .t_info1(258)
        .t_info2(77)
        .t_info3(0)
        .t_info4(0)
        .t_flags(13)
        .t_info_s("IBM VGA".into())?
        .add_comment("Made for the oracle".into())?
        .add_comment(b"Frame \xdb"[..].into())?
        .build();
    record.write(&mut payload)?;
    fs::write(output, payload)?;
    Ok(())
}

fn print_hex(key: &str, value: &[u8]) {
    print!("{key}=");
    for byte in value {
        print!("{byte:02x}");
    }
    println!();
}

fn inspect(input: &Path) -> Result<(), Box<dyn Error>> {
    let data = fs::read(input)?;
    let record = match SauceRecord::from_bytes(&data) {
        Ok(Some(record)) => record,
        Ok(None) => {
            println!("status=absent");
            return Ok(());
        }
        Err(SauceError::UnsupportedSauceVersion(_)) => {
            println!("status=unsupported_version");
            return Ok(());
        }
        Err(SauceError::InvalidCommentBlock) => {
            println!("status=invalid_comment_block");
            return Ok(());
        }
        Err(err) => return Err(err.into()),
    };

    println!("status=valid");
    let header = record.header();
    print_hex("title", &header.title);
    print_hex("author", &header.author);
    print_hex("group", &header.group);
    print_hex("tinfos", &header.t_info_s);
    let date = record.date();
    println!("date={:04}{:02}{:02}", date.year, date.month, date.day);
    println!("file_size={}", header.file_size);
    println!("data_type={}", u8::from(header.data_type));
    println!("file_type={}", header.file_type);
    println!("tinfo1={}", header.t_info1);
    println!("tinfo2={}", header.t_info2);
    println!("tinfo3={}", header.t_info3);
    println!("tinfo4={}", header.t_info4);
    println!("tflags={}", header.t_flags);
    println!("comment_count={}", header.comments);
    for line in record.comments() {
        print_hex("comment", line);
    }
    Ok(())
}

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    match args.as_slice() {
        [action, input, output] if action == "write" => {
            write_fixture(Path::new(input), Path::new(output))
        }
        [action, input] if action == "inspect" => inspect(Path::new(input)),
        _ => Err("usage: moonsauce-icy-oracle (write INPUT OUTPUT | inspect INPUT)".into()),
    }
}
