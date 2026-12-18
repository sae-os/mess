import json
from pathlib import Path
import subprocess
import sys
import tempfile

binary = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    manifest = root / "manifest.sexp"
    manifest.write_bytes(Path("../examples/manifest.sexp").read_bytes())
    lock = root / "manifest.lock"

    def run(*args, status=0):
        result = subprocess.run([binary, "list", *args], cwd=root,
                                env={"PATH": ""}, capture_output=True, text=True)
        assert result.returncode == status, result
        if "--json" in args:
            assert not result.stderr
            doc = json.loads(result.stdout)
            assert doc["success"] == (status == 0)
            if status:
                assert doc["errors"] and not doc["projects"]
        return result.stdout

    run("--locked", "--json", status=1)
    assert all(p["commit"] is None for p in json.loads(run("--json"))["projects"])
    lock.write_bytes(Path("../examples/manifest.lock").read_bytes())
    before = {f: f.read_bytes() for f in root.iterdir()}
    output = run("--json", "--locked")
    assert output == Path("../examples/list-locked.json").read_text()
    assert output == run("--locked", "--manifest", manifest, "--json")
    assert [p["commit"] for p in json.loads(output)["projects"]] == [c*40 for c in "cba"]
    assert "c"*40 in run("--locked")
    assert "system" in run()
    run("--json", "--json", status=2)
    run("--locked", "--locked", status=2)
    assert before == {f: f.read_bytes() for f in root.iterdir()}
    lock.write_text(lock.read_text().replace("SaeOS", "Other"))
    run("--locked", "--json", status=1)
    lock.write_text("(")
    run("--locked", "--json", status=2)
