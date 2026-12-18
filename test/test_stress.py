"""Exercise repeated publication and protection in a nested distribution."""
import json
import sys
from workload import Fixture, snapshot

with Fixture(sys.argv[1], 100, nested=True) as f:
    f.run("update")
    f.run("sync", "-j", "8", timeout=900)
    f.run("status", "--check")
    f.change("third")
    f.run("update")
    last = f.paths[-1] / "file"
    last.write_text("local edit")
    before = snapshot(f.root)
    f.run("sync", code=3, timeout=600)
    after = snapshot(f.root)
    # Git may have populated the object database, but no work tree can move.
    def protected(tree):
        return {k:v for k,v in tree.items() if ".git" not in k.parts or k.name=="HEAD"}
    assert protected(before)==protected(after)
    last.write_text("second")
    f.run("sync", "-j", "4", timeout=900)
    f.run("status", "--check")
    before = snapshot(f.root)
    f.calls.write_bytes(b"")
    for jobs in (1,4,8):
        report=json.loads(f.run("sync","--offline","--json","-j",str(jobs),timeout=600))
        assert len(report["projects"])==100
        assert all(p["action"]=="keep" for p in report["projects"])
        assert before==snapshot(f.root)
    assert b"t" not in f.calls.read_bytes()
