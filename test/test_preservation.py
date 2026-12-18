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

    for fmt in [(), ("--json",)]:
        assert f.run("status", "-j", "1", *fmt) == f.run("status", "--jobs", "8", *fmt)
    for args in [("-j","0"),("--jobs","65"),("-j","1","--jobs","1"),("-j","+1"),("-j",)]:
        f.run("status", *args, "--json", code=2)
    assert snapshot(f.root)==before

    def plan(jobs):
        import json
        value=json.loads(f.run("sync","--dry-run","--json","-j",jobs))
        assert value.pop("jobs")==int(jobs)
        return value
    assert plan("1")==plan("8")
    assert not any("ignore rule" in c for p in plan("2")["projects"] for c in p["conditions"])
    (f.root / ".gitignore").write_text("")
    assert any("ignore rule" in c for p in plan("2")["projects"] for c in p["conditions"])
