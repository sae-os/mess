"""Terminate only a test process at exact publication boundaries."""
import sys
from pathlib import Path
from workload import Fixture, snapshot


def interrupt(f, dest, phase, *args):
    f.env.update(LD_PRELOAD=str(Path(sys.argv[2]).resolve()),
                 TEST_DEST=str(dest), TEST_PHASE=phase)
    try:
        f.run(*args, code=4 if phase == "full" else 91)
    finally:
        for name in ("LD_PRELOAD", "TEST_DEST", "TEST_PHASE"):
            del f.env[name]


with Fixture(sys.argv[1], 1) as f:
    for phase in ("before", "after"):
        dest = f.home / phase
        interrupt(f, dest, phase, "init", str(f.root), str(dest))
        assert dest.exists() == (phase == "after")
        if dest.exists():
            assert (dest / ".mess/config.sexp").is_file()
    f.run("update")
    lock = f.root / "manifest.lock"
    old = lock.read_bytes()
    f.change("changed")
    interrupt(f, f.root, "full", "update")
    assert lock.read_bytes() == old and not list(f.root.glob(".mess-write-*"))
    for phase in ("before", "after"):
        interrupt(f, lock, phase, "update")
        assert (lock.read_bytes() == old) == (phase == "before")
        f.run("validate", "--locked")

cases = [("pending.sexp", "before"), ("pending.sexp", "after"),
         ("state.sexp", "before"), ("state.sexp", "after"), ("pending.sexp", "clear")]
for advance in (False, True):
    for name, phase in cases + ([] if advance else [("clone","before"), ("clone","after")]):
        with Fixture(sys.argv[1], 1) as f:
            f.run("update")
            if advance:
                f.run("sync")
                f.change("advance")
                f.run("update")
            meta = f.root / ".mess"
            dest = f.paths[0] if name == "clone" else meta / name
            interrupt(f, dest, phase, "sync", "-j", "1")
            before = snapshot(f.root)
            f.run("status")
            assert snapshot(f.root) == before
            if (meta / "pending.sexp").exists():
                f.run("update", code=3)
            f.run("sync")
            assert not (meta / "pending.sexp").exists()
            f.run("status", "--check")
            before = snapshot(f.root)
            f.run("sync", "--offline")
            assert before == snapshot(f.root)
