"""CLI equivalence and deterministic Git budgets. No timing assertions."""
import json
import sys
from workload import Fixture, snapshot

with Fixture(sys.argv[1], 5) as f:
    path = f.root / "manifest.sexp"
    path.write_text(path.read_text().replace("invalid/p1", "invalid/p0"))
    for jobs in (1, 8):
        f.calls.write_bytes(b"")
        response = f.run("update", "--dry-run", "--json", "-j", str(jobs))
        assert f.calls.read_bytes().count(b"t") == 4
        if jobs == 1:
            expected = response
        else:
            assert response == expected
    f.run("update", "-j", "4")
    f.run("sync", "-j", "2")
    before = snapshot(f.root)
    for command, budget in [(["status"], 22), (["sync"], 25),
                            (["sync","--dry-run"], 25),
                            (["sync","--offline"], 25)]:
        for jobs in (1, 8):
            f.calls.write_bytes(b"")
            report = json.loads(f.run(*command, "--jobs", str(jobs), "--json"))
            calls = f.calls.read_bytes()
            assert calls.count(b"g") <= budget, (command, calls)
            assert b"t" not in calls
            assert len(report["projects"]) == 5 and report["success"]
            if command[0]=="sync":
                assert report.pop("jobs")==jobs
                assert all(p["action"]=="keep" for p in report["projects"])
            else:
                assert report["synchronized"]
            if jobs == 1:
                expected = report
            else:
                assert report == expected
            assert snapshot(f.root) == before

    # Exercise literal branch names that resemble porcelain markers.
    f.git(f.paths[0], "switch", "-qc", "(detached)")
    f.git(f.paths[0], "update-ref", "refs/tags/(detached)", "HEAD")
    first = json.loads(f.run("status", "--json"))["projects"][0]
    assert first["branch"] == "(detached)" and "on-branch" in first["conditions"]
