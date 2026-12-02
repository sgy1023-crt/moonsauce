"""Run published test-only SAUCE readers/writers against the MoonSauce CLI."""

import argparse
from importlib.metadata import version
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

import sauce


HEADER_SIZE = 128
COMMENT_WIDTH = 64
PAYLOAD = b"\x1b[31m#\x82\x00\x1a\r\n" * 29
FIELDS = {
    "title": "Rétro Grid",
    "author": "Aster",
    "group": "Grid Lab",
    "date": "20240229",
    "file_size": len(PAYLOAD),
    "data_type": 1,
    "file_type": 1,
    "tinfo1": 258,
    "tinfo2": 77,
    "tinfo3": 0,
    "tinfo4": 0,
    "tflags": 13,
    "tinfos": "IBM VGA",
    "comments": ["Made for the oracle", "Frame █"],
}


def equal(actual, expected, context):
    if actual != expected:
        raise AssertionError(f"{context}: expected {expected!r}, got {actual!r}")


def run(command, expected_exit=0):
    result = subprocess.run(
        command, capture_output=True, encoding="utf-8", timeout=60
    )
    if expected_exit is not None and result.returncode != expected_exit:
        raise AssertionError(
            f"{command!r} exited with {result.returncode}:\n"
            f"{result.stdout}\n{result.stderr}"
        )
    return result


def moon_read(cli, path):
    return json.loads(run([*cli, "inspect", path, "--json"], None).stdout)


def moon_write(cli, source, destination, fields):
    options = []
    for key, value in fields.items():
        if key == "comments":
            for line in value:
                options.extend(["--comment", line])
        elif key != "file_size":
            options.extend([f"--{key.replace('_', '-')}", str(value)])
    run([*cli, "set", source, destination, *options])


def rust_read(oracle, path):
    record = {"comments": []}
    output = run([oracle, "inspect", path]).stdout
    for line in output.splitlines():
        key, value = line.split("=", 1)
        if key == "comment":
            record["comments"].append(bytes.fromhex(value).decode("cp437"))
        elif key in {"title", "author", "group", "tinfos"}:
            record[key] = bytes.fromhex(value).decode("cp437")
        elif key in {"date", "status"}:
            record[key] = value
        else:
            record[key] = int(value)
    return record


def python_read(data):
    legacy = sauce.SAUCE(data=data)
    record = {
        "title": legacy.title.encode("latin-1").decode("cp437"),
        "author": legacy.author.encode("latin-1").decode("cp437"),
        "group": legacy.group.encode("latin-1").decode("cp437"),
        "date": legacy.date,
        "file_size": legacy.filesize,
        "data_type": legacy.datatype,
        "file_type": legacy.filetype,
        "tinfo1": legacy.tinfo1,
        "tinfo2": legacy.tinfo2,
        "tinfo3": legacy.tinfo3,
        "tinfo4": legacy.tinfo4,
        "tflags": legacy.flags,
        "tinfos": legacy.filler.rstrip(b"\0").decode("cp437"),
    }
    return legacy, record


def python_write(path):
    # Seed an empty header so the published writer knows the payload boundary.
    default_header = sauce.SAUCE(data=PAYLOAD).sauce()
    legacy = sauce.SAUCE(data=PAYLOAD + b"\x1a" + default_header)
    legacy.title = b"Independent header".ljust(35)
    legacy.author = b"Aster".ljust(20)
    legacy.group = b"Grid Lab".ljust(20)
    legacy.date = FIELDS["date"]
    legacy.filesize = len(PAYLOAD)
    legacy.datatype = 1
    legacy.filetype = 1
    legacy.tinfo1 = 80
    legacy.tinfo2 = 25
    with path.open("wb") as handle:
        legacy.write(handle)


def check_fields(record, expected, context):
    equal({key: record[key] for key in expected}, expected, context)


def check_spec_bytes(data):
    trailer_size = 1 + 5 + len(FIELDS["comments"]) * COMMENT_WIDTH + HEADER_SIZE
    equal(data[:-trailer_size], PAYLOAD, "ACiD rev. 5 payload boundary")
    equal(data[-trailer_size : -trailer_size + 6], b"\x1aCOMNT", "EOF and COMNT")
    layout = "<5s2s35s20s20s8sIBB4HBB22s"
    equal(struct.calcsize(layout), HEADER_SIZE, "ACiD rev. 5 header width")
    header = struct.unpack(layout, data[-HEADER_SIZE:])
    equal(
        header,
        (
            b"SAUCE", b"00", b"R\x82tro Grid".ljust(35), b"Aster".ljust(20),
            b"Grid Lab".ljust(20), b"20240229", len(PAYLOAD),
            1, 1, 258, 77, 0, 0, 2, 13, b"IBM VGA".ljust(22, b"\0"),
        ),
        "ACiD rev. 5 complete serialized header",
    )
    comment_bytes = b"".join(
        line.encode("cp437").ljust(COMMENT_WIDTH) for line in FIELDS["comments"]
    )
    equal(
        data[-HEADER_SIZE - len(comment_bytes) : -HEADER_SIZE],
        comment_bytes,
        "ACiD rev. 5 comment width and padding",
    )


def check_boundary_cases(cli, oracle, directory, canonical):
    header = canonical[-HEADER_SIZE:]
    comment_start = len(PAYLOAD) + 1
    no_eof = canonical[:len(PAYLOAD)] + canonical[comment_start:]
    bad_comnt = canonical[:comment_start] + b"XMNT!" + canonical[comment_start + 5:]
    truncated = b"\x1a" + header[:104] + b"\xff" + header[105:]
    wrong_version = canonical[:-HEADER_SIZE] + header[:5] + b"01" + header[7:]
    cases = [
        ("missing-eof", no_eof, "missing_eof", "valid", 2, "00", 2),
        ("bad-comnt", bad_comnt, "invalid_comment_signature", "valid", 0, "00", 2),
        ("truncated", truncated, "truncated_comments", "invalid_comment_block", None, "00", 255),
        ("version", wrong_version, "unsupported_version", "unsupported_version", None, "01", 2),
    ]
    for name, data, code, rust_status, rust_count, py_version, py_count in cases:
        path = directory / f"{name}.ans"
        path.write_bytes(data)
        inspection = moon_read(cli, path)
        codes = {item["code"] for item in inspection["diagnostics"]}
        equal(code in codes, True, f"{name}: MoonSauce diagnostic ({codes})")
        legacy = sauce.SAUCE(data=data)
        equal(
            (legacy.version, legacy.comments), (py_version, py_count), f"{name}: Python"
        )
        rust = rust_read(oracle, path)
        equal(
            (rust["status"], rust.get("comment_count")),
            (rust_status, rust_count),
            f"{name}: Rust",
        )
        destination = directory / f"{name}.stripped"
        result = run([*cli, "strip", path, destination], None)
        equal(result.returncode != 0, True, f"{name}: MoonSauce strict strip")
        equal(destination.exists(), False, f"{name}: no partial output")
        equal(path.read_bytes(), data, f"{name}: source bytes")
        if name == "missing-eof":
            run([*cli, "strip", path, destination, "--compatible"])
            equal(destination.read_bytes(), PAYLOAD, "compatible strip uses FileSize")
        print(
            f"PASS boundary {name}: MoonSauce={code}, Rust={rust_status}/{rust_count}, "
            f"Python={py_version}/{py_count}"
        )


def check_unknown_update(cli, oracle, directory, source):
    unknown = directory / "unknown.ans"
    updated = directory / "updated.ans"
    unknown_fields = {**FIELDS, "data_type": 253, "file_type": 254, "tinfo3": 0xABCD}
    moon_write(cli, source, unknown, unknown_fields)
    run([*cli, "set", unknown, updated, "--author", "Lumen"])
    updated_fields = {**unknown_fields, "author": "Lumen"}
    check_fields(
        rust_read(oracle, updated), updated_fields, "unknown fields after update (Rust)"
    )
    _, python = python_read(updated.read_bytes())
    check_fields(
        python,
        {key: updated_fields[key] for key in python},
        "unknown fields after update (Python)",
    )
    before, after = unknown.read_bytes(), updated.read_bytes()
    author_start = len(before) - HEADER_SIZE + 42
    equal(before[:author_start], after[:author_start], "only Author changed, leading bytes")
    author_end = author_start + 20
    equal(before[author_end:], after[author_end:], "only Author changed, trailing bytes")
    print("PASS update: unknown type and extension fields retained, only Author bytes changed")


def exercise(cli, oracle, directory):
    source = directory / "art.ans"
    source.write_bytes(PAYLOAD)
    rust_written = directory / "rust.ans"
    run([oracle, "write", source, rust_written])
    parsed = moon_read(cli, rust_written)
    equal(parsed["status"], "valid", "Rust → MoonSauce status")
    check_fields(parsed["record"], FIELDS, "Rust → MoonSauce fields")
    check_spec_bytes(rust_written.read_bytes())
    print("PASS Rust -> MoonSauce: all fields, CP437, two comments and payload")

    moon_written = directory / "moon.ans"
    moon_write(cli, source, moon_written, FIELDS)
    canonical = moon_written.read_bytes()
    check_spec_bytes(canonical)
    equal(canonical, rust_written.read_bytes(), "canonical Rust and MoonSauce serialization")
    parsed = rust_read(oracle, moon_written)
    equal(parsed["status"], "valid", "MoonSauce → Rust status")
    equal(parsed["comment_count"], 2, "MoonSauce → Rust comment count")
    check_fields(parsed, FIELDS, "MoonSauce → Rust fields")
    legacy, python = python_read(canonical)
    check_fields(python, {key: FIELDS[key] for key in python}, "MoonSauce → Python fields")
    equal(legacy.comments, 2, "MoonSauce → Python comment count")
    equal(legacy.version, "00", "MoonSauce → Python version")
    equal(legacy.title, "R\x82tro Grid", "Python's native text codec is Latin-1")
    equal(legacy.data, canonical[:-HEADER_SIZE], "Python treats COMNT as part of data")
    print("PASS MoonSauce -> Rust and Python: canonical bytes, fixed fields and comment count")

    python_written = directory / "python.ans"
    python_write(python_written)
    parsed = moon_read(cli, python_written)
    equal(parsed["status"], "valid", "Python → MoonSauce status")
    check_fields(
        parsed["record"],
        {
            **FIELDS,
            "title": "Independent header",
            "tinfo1": 80,
            "tinfo2": 25,
            "tflags": 0,
            "tinfos": "",
            "comments": [],
        },
        "Python → MoonSauce fields",
    )
    for fixture in (rust_written, moon_written, python_written):
        stripped = fixture.with_suffix(".stripped")
        run([*cli, "strip", fixture, stripped])
        equal(stripped.read_bytes(), PAYLOAD, f"{fixture.name}: strict strip")
    equal(source.read_bytes(), PAYLOAD, "original source payload")
    print("PASS Python -> MoonSauce: no-comment header and all three strict strips")

    check_unknown_update(cli, oracle, directory, source)
    check_boundary_cases(cli, oracle, directory, canonical)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path, help="compiled MoonSauce JS entry point")
    parser.add_argument("oracle", type=Path, help="built moonsauce-icy-oracle executable")
    args = parser.parse_args()
    equal(version("sauce"), "1.4", "installed Python oracle version")
    with tempfile.TemporaryDirectory(prefix="moonsauce-diff-") as directory:
        exercise(
            ["node", args.cli.resolve(strict=True)],
            args.oracle.resolve(strict=True),
            Path(directory),
        )
    print(
        f"Differential verification passed "
        f"(Python {sys.version.split()[0]}, sauce 1.4, icy_sauce 0.4.0)."
    )


if __name__ == "__main__":
    main()
