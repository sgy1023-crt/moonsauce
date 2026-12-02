"""Exercise the built MoonSauce CLI and its file publication guarantees."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


def run_cli(artifact: Path, *args, code=0, output_json=False):
    command = ["node", artifact, *args]
    result = subprocess.run(command, capture_output=True, encoding="utf-8", timeout=5)
    assert result.returncode == code, (command, result.returncode, result.stdout, result.stderr)
    return json.loads(result.stdout) if output_json else result.stdout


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

        check_publication(artifact, directory, plain, art)
        check_boundary_and_errors(artifact, directory, art, payload)
        check_scan(artifact, directory, art, edited, plain)
    print("CLI smoke passed: round trips, exact bytes, boundaries, directory index, terminal escaping, publication.")


if __name__ == "__main__":
    main()
