"""Inspect a real merge conflict with redirected Git environment settings."""
import json
import subprocess
import sys
from workload import Fixture, snapshot

with Fixture(sys.argv[1], 1) as f:
    f.run("update")
    f.run("sync")
    d = f.paths[0]
    original = f.git(d, "rev-parse", "HEAD")
    for name in ("first-side", "second-side"):
        f.git(d, "switch", "-qc", name, original)
        (d / "file").write_text(name)
        f.commit(d)
    merge = subprocess.run(["git", "-C", d, "merge", "first-side"], env=f.env,
                           capture_output=True, timeout=15)
    assert merge.returncode == 1
    (d / "extra").write_text("new")
    (d / "staged").touch()
    f.git(d, "add", "staged")
    f.env.update(GIT_DIR=str(f.remote / ".git"), GIT_WORK_TREE=str(f.remote),
                 GIT_INDEX_FILE=str(f.home / "redirected"),
                 GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="remote.origin.url",
                 GIT_CONFIG_VALUE_0="https://other.invalid/x")
    before = snapshot(f.root), snapshot(f.remote)
    f.calls.write_bytes(b"")
    row = json.loads(f.run("status", "--json"))["projects"][0]
    assert row["branch"] == "second-side"
    assert {"on-branch", "busy", "conflict", "staged", "untracked"} <= set(row["conditions"])
    assert b"t" not in f.calls.read_bytes()
    assert not (f.home / "redirected").exists()
    assert before == (snapshot(f.root), snapshot(f.remote))
