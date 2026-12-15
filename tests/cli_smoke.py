"""Exercise the built MoonSauce CLI and its file publication guarantees."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


def run_cli(artifact: Path, *args, code=0, output_json=False, env=None):
    command = ["node", artifact, *args]
    result = subprocess.run(command, capture_output=True, encoding="utf-8", timeout=5, env=env)
    assert result.returncode == code, (command, result.returncode, result.stdout, result.stderr)
    return json.loads(result.stdout) if output_json else result.stdout


def check_input_reads(artifact, directory, art, payload):
    source = directory / "input-snapshot.raw"
    output = directory / "snapshot-output.raw"
    preload = directory / "control-reads.cjs"
    preload.write_text(
        """const fs = require('node:fs');
const path = process.env.MOONSAUCE_TEST_INPUT;
const action = process.env.MOONSAUCE_TEST_READ_ACTION;
const open = fs.openSync;
const stat = fs.fstatSync;
const read = fs.readSync;
let inputFd;
let initialSize;
let calls = 0;

fs.openSync = (file, ...args) => {
  const fd = open(file, ...args);
  if (file === path && inputFd === undefined) inputFd = fd;
  return fd;
};
// Run actual filesystem mutations at a fixed point immediately after fstat.
fs.fstatSync = (fd, ...args) => {
  const snapshot = stat(fd, ...args);
  if (fd === inputFd && initialSize === undefined) {
    initialSize = Number(snapshot.size);
    if (action === 'grow') fs.appendFileSync(path, 'extended');
    if (action === 'truncate') fs.truncateSync(path, 2);
  }
  return snapshot;
};
fs.readSync = (fd, buffer, offset, length, position) => {
  if (fd !== inputFd) return read(fd, buffer, offset, length, position);
  if (typeof position !== 'number' || position + length > initialSize) {
    throw new Error('read exceeds original file size');
  }
  const count = read(fd, buffer, offset, Math.min(length, 17), position);
  calls++;
  if (action === 'rewrite' && calls === 1) {
    // Write in both the portion already read and the remaining portion.
    const writer = open(path, 'r+');
    try {
      fs.writeSync(writer, Buffer.from([0xfe]), 0, 1, 0);
      fs.writeSync(writer, Buffer.from([0xff]), 0, 1, 31);
      fs.futimesSync(writer, 1000000000, 1000000000);
    } finally {
      fs.closeSync(writer);
    }
  }
  return count;
};
process.on('exit', () => {
  if (calls === 0 || (action !== 'truncate' && calls <= 1)) {
    process.stderr.write('controlled read did not exercise the expected path\\n');
    process.exitCode = 99;
  }
});
""",
        encoding="utf-8",
    )
    env = {**os.environ, "MOONSAUCE_TEST_INPUT": str(source)}
    env["NODE_OPTIONS"] = f'{env.get("NODE_OPTIONS", "")} --require="{preload.as_posix()}"'.strip()

    original = art.read_bytes()
    for action in ("grow", "truncate", "rewrite"):
        source.write_bytes(original)
        env["MOONSAUCE_TEST_READ_ACTION"] = action
        report = run_cli(artifact, "strip", source, output, "--json", code=2, output_json=True, env=env)
        assert report["status"] == "io_error", report
        assert report["diagnostics"][0]["message"].startswith("input changed while reading"), report
        assert not output.exists()
        changed = source.read_bytes()
        if action == "grow":
            assert changed == original + b"extended"
        elif action == "truncate":
            assert changed == original[:2]
        else:
            assert len(changed) == len(original) and changed[0] == 0xFE and changed[31] == 0xFF

    source.write_bytes(original)
    env["MOONSAUCE_TEST_READ_ACTION"] = "short-read"
    run_cli(artifact, "strip", source, output, env=env)
    assert output.read_bytes() == payload

    empty = directory / "empty.raw"
    empty_with_metadata = directory / "empty-with-metadata.raw"
    empty_restored = directory / "empty-restored.raw"
    empty.touch()
    run_cli(artifact, "set", empty, empty_with_metadata, "--title", "Empty artwork")
    run_cli(artifact, "strip", empty_with_metadata, empty_restored)
    assert empty_restored.read_bytes() == b""
    report = run_cli(artifact, "inspect", directory, "--json", code=2, output_json=True)
    assert report["status"] == "io_error"


def check_publication(artifact, directory, plain, art):
    alias = directory / "alias.raw"
    os.link(art, alias)
    for existing in (plain, art, alias):
        snapshot = existing.read_bytes()
        failure = run_cli(
            artifact, "set", art, existing, "--title", "Would overwrite", "--json",
            code=2, output_json=True,
        )
        assert failure["diagnostics"][0]["message"] == "destination already exists", failure
        assert existing.read_bytes() == snapshot

    race = directory / "race.raw"
    first_cmd = ["node", artifact, "set", plain, race, "--title", "First"]
    second_cmd = ["node", artifact, "set", plain, race, "--title", "Second"]
    with (
        subprocess.Popen(first_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as first,
        subprocess.Popen(second_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as second,
    ):
        first.communicate(timeout=5)
        second.communicate(timeout=5)
    assert sorted((first.returncode, second.returncode)) == [0, 2], (first.returncode, second.returncode)
    result = run_cli(artifact, "inspect", race, "--json", output_json=True)
    assert result["record"]["title"] in {"First", "Second"}
    assert not list(directory.glob(".moonsauce-*"))


def check_boundary_and_errors(artifact, directory, art, payload):
    failure_path = directory / "failure.raw"
    for flags, code in (
        (("--title", "\u6c49"), 3),
        (("--tinfo4", "65536"), 3),
        (("--tinfo4", "4294967296"), 2),
        (("--clear-comments", "--comment", "x"), 2),
    ):
        run_cli(artifact, "set", art, failure_path, *flags, code=code)
        assert not failure_path.exists()

    # Construct a historical file where FileSize proves the boundary without an EOF.
    no_eof = directory / "no-eof.raw"
    source = art.read_bytes()
    historical_payload = payload[:-1]
    legacy = bytearray(historical_payload + source[len(payload) + 1:])
    legacy[-38:-34] = len(historical_payload).to_bytes(4, "little")
    no_eof.write_bytes(legacy)
    report = run_cli(artifact, "verify", no_eof, "--json", code=3, output_json=True)
    assert report["status"] == "invalid", report
    run_cli(artifact, "verify", no_eof, "--compatible")
    run_cli(artifact, "strip", no_eof, failure_path, code=3)
    assert not failure_path.exists()
    run_cli(artifact, "strip", no_eof, failure_path, "--compatible")
    assert failure_path.read_bytes() == historical_payload


def check_legacy_lengths(artifact, directory, art):
    # Some historical writers counted the final Ctrl-Z in FileSize.
    payload = b"\x00Archive\x1a"
    trailer = art.read_bytes()[-128:]
    for count in (0, 2):
        header = bytearray(trailer)
        header[90:94] = len(payload).to_bytes(4, "little")
        header[104] = count
        comments = b"COMNT" + b"note".ljust(64) * count if count else b""
        original = payload + comments + header
        source = directory / f"legacy-{count}.raw"
        target = directory / f"legacy-{count}.out"
        source.write_bytes(original)
        report = run_cli(artifact, "inspect", source, "--json", code=3, output_json=True)
        assert report["record"]["comment_count"] == count
        assert report["diagnostics"][0]["code"] == "file_size_mismatch"
        for flags in ([], ["--compatible"]):
            run_cli(artifact, "strip", source, target, *flags, code=3)
            run_cli(artifact, "set", source, target, "--author", "A", *flags, code=3)
            assert not target.exists()
        run_cli(artifact, "strip", source, target, "--keep-eof", "--compatible", code=2)
        run_cli(artifact, "strip", source, target, "--keep-eof")
        assert target.read_bytes() == payload and source.read_bytes() == original


def check_scan_policy(artifact, directory, art):
    folder = directory / "legacy-scan"
    folder.mkdir()
    source = folder / "no-eof.ans"
    header = bytearray(art.read_bytes()[-128:])
    header[90:94] = (3).to_bytes(4, "little")
    header[104] = 0
    source.write_bytes(b"art" + header)
    verified = run_cli(artifact, "verify", source, "--json", code=3, output_json=True)
    index = run_cli(artifact, "scan", folder, "--json", code=3, output_json=True)
    assert index["entries"] == [verified]
    assert verified["record"]["file_size"] == 3
    assert verified["diagnostics"][0]["code"] == "missing_eof"
    run_cli(artifact, "verify", source, "--compatible")


def check_scan(artifact, directory, art, edited, plain):
    control = directory / "e-\u009b.nfo"
    control.write_bytes(art.read_bytes())
    human = run_cli(artifact, "inspect", control)
    assert "\u009b" not in human and "\\u009b" in human, repr(human)
    report = run_cli(artifact, "inspect", control, "--json", output_json=True)
    assert report["path"] == str(control)

    report = run_cli(artifact, "scan", directory, "--json", output_json=True)
    entries = report["entries"]
    assert [Path(entry["path"]).name for entry in entries] == [art.name, edited.name, control.name, plain.name]
    assert entries[0]["record"]["comment_summary"] == "One"
    assert entries[-1]["record"] is None and entries[-1]["status"] == "absent"

    nested = directory / "nested"
    nested.mkdir()
    (nested / "ignored.nfo").write_bytes(art.read_bytes())
    broken = directory / "c-broken.nfo"
    record = bytearray(art.read_bytes())
    record[-123:-121] = b"01"
    broken.write_bytes(record)
    report = run_cli(artifact, "scan", directory, "--json", code=3, output_json=True)
    entries = report["entries"]
    assert len(entries) == 5 and entries[2]["status"] == "invalid", report
    assert entries[2]["diagnostics"][0]["offset"] == len(record) - 123


def check_posix_symlink_paths(artifact, directory, plain):
    if os.name != "posix":
        return
    lexical = directory / "lexical"
    physical = directory / "physical"
    lexical.mkdir()
    physical.mkdir()
    nested = physical / "nested"
    nested.mkdir()
    alias = lexical / "alias"
    alias.symlink_to(nested, target_is_directory=True)
    requested = alias / ".."

    run_cli(artifact, "set", plain, lexical / "catalog.ans", "--title", "Lexical")
    run_cli(artifact, "set", plain, physical / "catalog.ans", "--title", "Physical")
    report = run_cli(artifact, "scan", requested, "--json", output_json=True)
    assert [entry["path"] for entry in report["entries"]] == [str(physical / "catalog.ans")], report

    output = requested / "new.ans"
    run_cli(artifact, "set", plain, output, "--title", "Moved")
    installed = physical / "new.ans"
    assert installed.is_file() and not (lexical / "new.ans").exists()
    report = run_cli(artifact, "inspect", installed, "--json", output_json=True)
    assert report["record"]["title"] == "Moved"
    original = installed.read_bytes()
    run_cli(artifact, "set", plain, output, "--title", "Must not replace", code=2)
    assert installed.read_bytes() == original


def check_posix_filename_bytes(artifact, directory, plain):
    if os.name != "posix":
        return
    catalog = directory / "legacy-names"
    catalog.mkdir()
    visible = catalog / "\ufffd.ans"
    run_cli(artifact, "set", plain, visible, "--title", "Unicode name")
    report = run_cli(artifact, "scan", catalog, "--json", output_json=True)
    assert [entry["path"] for entry in report["entries"]] == [str(visible)], report

    staged = directory / "byte-name.ans"
    run_cli(artifact, "set", plain, staged, "--title", "Byte name")
    raw_filename = os.path.join(os.fsencode(catalog), b"\xff.ans")
    os.rename(os.fsencode(staged), raw_filename)
    report = run_cli(artifact, "scan", catalog, "--json", code=2, output_json=True)
    assert report["status"] == "io_error", report
    assert "not valid UTF-8" in report["diagnostics"][0]["message"], report
    assert "ff2e616e73" in report["diagnostics"][0]["message"], report


def check_posix_resolved_directory_bytes(artifact, directory, plain):
    if os.name != "posix":
        return
    unicode_directory = directory / "\ufffd"
    unicode_directory.mkdir()
    raw_directory = os.path.join(os.fsencode(directory), b"\xff")
    os.mkdir(raw_directory)
    alias = directory / "directory-alias"
    os.symlink(raw_directory, os.fsencode(alias), target_is_directory=True)

    report = run_cli(artifact, "scan", alias, "--json", code=2, output_json=True)
    assert "not valid UTF-8" in report["diagnostics"][0]["message"], report
    report = run_cli(artifact, "set", plain, alias / "new.ans", "--json", code=2, output_json=True)
    assert "not valid UTF-8" in report["diagnostics"][0]["message"], report
    assert not list(unicode_directory.iterdir())
    assert not os.listdir(raw_directory)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifact", type=Path, help="compiled moonsauce.js")
    artifact = parser.parse_args().artifact.resolve(strict=True)
    assert "MoonSauce" in run_cli(artifact, "--help")
    with tempfile.TemporaryDirectory(prefix="moonsauce-smoke-") as workspace:
        directory = Path(workspace).resolve()
        plain = directory / "z-plain.txt"
        payload = bytes(range(256)) + b"ART\x1a"
        plain.write_bytes(payload)
        for action in ("inspect", "verify"):
            report = run_cli(artifact, action, plain, "--json", code=1, output_json=True)
            assert report["status"] == "absent"

        art = directory / "a-metadata.ANS"
        edited = directory / "b-edited.ansi"
        stripped = directory / "stripped.raw"
        title = "Caf\u00e9 \u2593"
        run_cli(
            artifact, "set", plain, art, "--title", title, "--author", "Initial",
            "--group", "Group", "--date", "20261202", "--data-type", "1",
            "--file-type", "1", "--tinfo1", "80", "--tinfo2", "25", "--tinfo3",
            "4660", "--tinfo4", "65535", "--tflags", "13", "--tinfos", "IBM VGA",
            "--comment", "One", "--comment", "Two",
        )
        report = run_cli(artifact, "inspect", art, "--json", output_json=True)
        record = report["record"]
        assert report["status"] == "valid"
        assert record["title"] == title and record["comments"] == ["One", "Two"], report
        assert record["file_size"] == len(payload) and record["tinfo3"] == 4660 and record["tinfo4"] == 65535
        assert report["diagnostics"][0]["offset"] == len(payload)
        run_cli(artifact, "verify", art)
        before = art.read_bytes()
        assert before[:len(payload)] == payload and before[len(payload)] == 0x1A
        assert before[-121:-121 + len(title)] == title.encode("cp437")

        run_cli(artifact, "set", art, edited, "--author", "After")
        updated = edited.read_bytes()
        assert updated[:-86] == before[:-86] and updated[-66:] == before[-66:] and updated != before
        run_cli(artifact, "strip", edited, stripped)
        assert stripped.read_bytes() == payload and art.read_bytes() == before and plain.read_bytes() == payload
        cleared = directory / "cleared.raw"
        run_cli(artifact, "set", art, cleared, "--clear-comments")
        record = run_cli(artifact, "inspect", cleared, "--json", output_json=True)["record"]
        assert record["comments"] == [] and record["comment_summary"] is None

        check_input_reads(artifact, directory, art, payload)
        check_publication(artifact, directory, plain, art)
        check_boundary_and_errors(artifact, directory, art, payload)
        check_scan_policy(artifact, directory, art)
        check_legacy_lengths(artifact, directory, art)
        check_scan(artifact, directory, art, edited, plain)
        check_posix_symlink_paths(artifact, directory, plain)
        check_posix_filename_bytes(artifact, directory, plain)
        check_posix_resolved_directory_bytes(artifact, directory, plain)
    print("CLI smoke passed: round trips, exact bytes, boundaries, directory index, terminal escaping, input reads, publication.")


if __name__ == "__main__":
    main()
