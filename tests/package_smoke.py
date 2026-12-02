"""Build and exercise the packable MoonSauce sources in an isolated workspace."""

import argparse
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile


def run(*command, cwd):
    result = subprocess.run(
        command, cwd=cwd, capture_output=True, encoding="utf-8", timeout=60
    )
    if result.returncode != 0:
        raise RuntimeError(
            f"{command!r} failed with code {result.returncode}\n"
            f"{result.stdout}\n{result.stderr}"
        )
    return result.stdout


def exercise_cli(module):
    run("moon", "build", "--target", "js", "--deny-warn", cwd=module)
    cli = module / "_build/js/debug/build/cmd/moonsauce/moonsauce.js"
    index = json.loads(run("node", cli, "scan", "examples/artpack", "--json", cwd=module))
    actual = [(Path(row["path"]).name, row["status"], row["record"]["title"]) for row in index["entries"]]
    expected = [
        ("beacon.ans", "valid", "Beacon"),
        ("compass.asc", "valid", "Compass"),
        ("field-notes.nfo", "valid", "Field Notes"),
    ]
    if actual != expected:
        raise ValueError(f"Unexpected packaged artpack index: {actual!r}")


def exercise_consumer(workspace, module):
    manifest = (module / "moon.mod").read_text(encoding="utf-8")
    package = re.search(r'^name\s*=\s*"([^"]+)"$', manifest, re.M)
    version = re.search(r'^version\s*=\s*"([^"]+)"$', manifest, re.M)
    if not package or not version:
        raise ValueError("Packaged manifest has no module name or version")
    name = package[1]
    import_name = json.dumps(f"{name}@{version[1]}")
    consumer = workspace / "consumer"
    consumer.mkdir()
    (workspace / "moon.work").write_text(
        'members = ["library", "consumer"]\n', encoding="utf-8"
    )
    (consumer / "moon.mod").write_text(
        f'name = "local/package_check"\nimport {{ {import_name} }}\n', encoding="utf-8"
    )
    (consumer / "moon.pkg").write_text(
        f'import {{ {json.dumps(name)} @sauce }}\npkgtype(kind: "executable")\n',
        encoding="utf-8",
    )
    (consumer / "main.mbt").write_text(
        r'''fn check_archive() -> Bool raise @sauce.SauceError {
  let payload = b"\x00art\x1a"
  let header = @sauce.Header::empty().with_text(Title, "Packaged")
  let record = @sauce.Record::empty().with_header(header)
  let data = @sauce.attach(payload[:], record)
  @sauce.strip(data[:]).equal_to_bytes(payload)
}

fn main {
  let matches = check_archive() catch {
    @sauce.Failure(error) => abort(error.message)
  }
  println(matches)
}
''',
        encoding="utf-8",
    )
    actual = run("moon", "run", "--target", "js", ".", cwd=consumer).strip()
    if actual != "true":
        raise ValueError(f"Packaged module failed round-trip from a consumer: {actual!r}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="archive produced by moon package")
    archive = parser.parse_args().archive.resolve(strict=True)
    with TemporaryDirectory(prefix="moonsauce-pkg-") as directory:
        workspace = Path(directory)
        module = workspace / "library"
        with ZipFile(archive) as source:
            required = {"LICENSE", "README.md", "moon.mod", "moon.pkg", "pkg.generated.mbti"}
            missing = required.difference(source.namelist())
            if missing:
                raise ValueError(f"Missing package members: {sorted(missing)}")
            source.extractall(module)
        exercise_cli(module)
        exercise_consumer(workspace, module)
    print("Package smoke passed: extracted CLI, three artpack fixtures, and external consumer.")


if __name__ == "__main__":
    main()
