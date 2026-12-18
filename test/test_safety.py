"""Filesystem safeguards across initialized and relocated workspaces."""
import json
import os
import sys
from workload import Fixture, snapshot

with Fixture(sys.argv[1], count=1) as f:
    f.run("update")
    f.run("sync")
    f.root = f.root.rename(f.home / ("space ; λ " + "x"*180))
    f.run("status", "--check")
    meta = f.root / ".mess"
    for name in ("config.sexp", "state.sexp", "pending.sexp", "operation.lock"):
        path = meta / name
        backup = f.home / name
        if path.exists():
            path.rename(backup)
        for kind in ("link", "directory", "fifo"):
            if kind == "link":
                path.symlink_to(backup)
            elif kind == "directory":
                path.mkdir()
            else:
                os.mkfifo(path)
            before = snapshot(f.root)
            f.run("status", code=2 if name == "config.sexp" else 3, timeout=10)
            assert snapshot(f.root) == before
            path.rmdir() if kind == "directory" else path.unlink()
        if backup.exists():
            backup.rename(path)
    if os.geteuid():
        meta.chmod(0o500)
        try:
            f.run("status", "--check")
        finally:
            meta.chmod(0o700)
        path = meta / "state.sexp"
        path.chmod(0)
        try:
            f.run("status", code=4)
        finally:
            path.chmod(0o600)
    marker = f.root / "src/p0/.git/mess.sexp"
    marker.write_text("corrupt")
    before = snapshot(f.root)
    report = json.loads(f.run("status", "--json"))
    assert report["projects"][0]["conditions"] == ["marker-mismatch"]
    f.run("sync", code=3)
    assert snapshot(f.root) == before

# A repository inserted between the distribution and its project is foreign.
with Fixture(sys.argv[1], 1) as f:
    f.run("update")
    f.run("sync")
    f.git(f.root / "src", "init", "-q")
    before = snapshot(f.root)
    f.run("sync", "--dry-run", code=3)
    report = json.loads(f.run("status", "--check", "--json", code=1))
    assert report["projects"][0]["conditions"] == ["unsafe-path"]
    assert snapshot(f.root) == before
