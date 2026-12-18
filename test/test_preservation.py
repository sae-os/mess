"""End-to-end no-write contract including ignored files and Git metadata."""
import sys
from workload import Fixture, snapshot

with Fixture(sys.argv[1], nested=True) as f:
    f.run("update")
    f.run("sync")
    (f.paths[1] / "file").write_bytes(b"unstaged\x00")
    (f.paths[0] / "local ; $(example)").write_text("untracked")
    before = snapshot(f.root)
    f.calls.write_bytes(b"")
    for args in [("list",), ("validate", "--locked"), ("status", "--json"),
                 ("sync", "--dry-run"), ("status", "p1")]:
        f.run(*args)
        assert before == snapshot(f.root), args
    assert b"t" not in f.calls.read_bytes()
