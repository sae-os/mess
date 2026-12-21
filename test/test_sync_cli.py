"""Local SSH transport fixture for the complete sync lifecycle."""
import json
import select
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

mess = Path(sys.argv[1]).resolve()
tmp = tempfile.TemporaryDirectory()
root = Path(tmp.name).resolve()
os.chdir(root)
os.environ.update(HOME=str(root), XDG_CONFIG_HOME=str(root),
                  GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null",
                  GIT_AUTHOR_NAME="Fixture", GIT_AUTHOR_EMAIL="t@example.org",
                  GIT_COMMITTER_NAME="Fixture", GIT_COMMITTER_EMAIL="t@example.org",
                  GIT_SSH_COMMAND='bash "$HOME/ssh"')
(root / "ssh").write_text("""set -eu
if [[ "$1" == -G ]]; then exit 0; fi
case "${!#}" in
 "git-upload-pack '/p'") repo=p ;;
 "git-upload-pack '/c'") repo=c ;;
 "git-upload-pack '/u'") repo=u ;;
 *) exit 30 ;;
esac
echo "$repo" >> "$HOME/log"
if test -f "$HOME/pause"; then
    echo $$ >"$HOME/$repo.running"
    while test -f "$HOME/pause"; do sleep .02; done
fi
test ! -e "$HOME/fail-$repo" || exit 20
exec git upload-pack "$HOME/$repo"
""")


def git(repo, *args):
    return subprocess.check_output(["git", "-C", repo, *args], text=True).strip()


def commit(repo, name):
    git(repo, "add", "-A")
    git(repo, "commit", "-qm", name)
    return git(repo, "rev-parse", "HEAD")


def run(*args, code=0):
    p = subprocess.run([mess, *args], capture_output=True, text=True, timeout=30)
    assert p.returncode == code, (args, p)
    if "--json" in args:
        obj = json.loads(p.stdout)
        assert obj["success"] == (code == 0)
        return obj
    return p.stdout


def sync(*args, code=0):
    return run("sync", "--json", *args, code=code)


def snapshot():
    return {p: (p.stat().st_ino, p.stat().st_mtime_ns, p.read_bytes())
            for p in Path(".").rglob("*") if p.is_file()}


for name in ("p", "c", "u", "dist"):
    Path(name).mkdir()
    git(name, "init", "-q", "-b", "main")
    (Path(name) / "file").write_text(name)
    commit(name, "base")
(root / "p/.gitignore").write_text("/tools/child/\n/build/\n")
first = commit("p", "holes")
os.chdir("dist")
manifest = Path("manifest.sexp")
src = """(workspace (format 1) (name "Fixture")
(project "child" (parent "parent") (path "src/tools/child") (remote "ssh://test@host/c") (branch "main"))
(project "parent" (path "src") (remote "ssh://test@host/p") (branch "main"))
(project "util" (path "util") (remote "ssh://test@host/u") (branch "main")))
"""
src = src.replace('(name "Fixture")', '(name "Fixture") (profile "tools" (projects "child"))')
manifest.write_text(src)
Path(".gitignore").write_text("/src/\n/util/\n")
commit(".", "fixture")
run("init")
sync(code=1)
run("update")
git(".", "clone", "-q", "--no-local", ".", "../baseline")
Path("../baseline/manifest.lock").write_bytes(Path("manifest.lock").read_bytes())
os.chdir("../baseline")
dist_oid = commit(".", "baseline")
fork_oid = git("../u","rev-parse","HEAD")
Path("../overlay").write_text(f'(overrides (format 1)(project "child"(remote "ssh://test@host/u")(commit "{fork_oid}")))')
run("init","--commit",dist_oid,"--overrides","../overlay",str(Path.cwd()),"../prepared")
os.chdir("../prepared")
sync()
sync()
run("status","--check")
assert git("src/tools/child","rev-parse","HEAD")==fork_oid
assert not git(".","status","--porcelain")
run("update","--dry-run",code=3)
original = manifest.read_bytes()
manifest.write_text(src.replace("main", "other"))
run("status",code=2)
manifest.write_bytes(original)
Path(".mess/overrides.sexp").unlink()
sync(code=2)
os.chdir("../dist")
log = root / "log"
log.write_text("")
for args in [("-j", "0"), ("--jobs", "65"), ("bogus",), ("child", "child")]:
    sync(*args, code=2)
for args in [("--profile",), ("--profile","unknown"), ("--profile","tools","util"),
             ("--profile","tools","--profile","full")]:
    sync(*args, code=2)
    run("status", *args, code=2)
lock_bytes = Path("manifest.lock").read_bytes()
manifest.write_text(src.replace('(name "Fixture")','(name "Fixture") (default-profile "tools")'))
assert sync("--dry-run")["selection"] == "partial"
assert len(run("status", "--json")["projects"]) == 2
assert len(sync("--dry-run","--profile","full")["projects"]) == 3
assert len(sync("--dry-run","util")["projects"]) == 1
manifest.write_text(src)
before = snapshot()
assert run("status", "--help") == "Usage: mess status [--jobs N | -j N] [--check] [--json] [--profile NAME | PROJECT ...]\n"
for args in [("child","child"),("unknown",),("--check","--check")]:
    run("status", *args, code=2)
assert run("status","--json","unknown",code=2)["errors"]
report = run("status","--json")
assert report["attention"] == 3 and report["lockfile"] == "valid"
assert report["projects"][0]["conditions"] == ["missing"]
assert "3 projects, 3 require attention" in run("status")
assert "parent*" in run("status","--check","child",code=1)
plan = sync("--dry-run", "child")
assert sync("--dry-run","--profile","tools") == plan
assert [p["id"] for p in plan["projects"]] == ["child", "parent"]
assert plan["projects"][1]["implicit"]
assert snapshot() == before and not log.read_text()
assert len(sync("--offline", code=4)["errors"]) == 3
Path("src").mkdir()
sync(code=3)
Path("src").rmdir()
assert not log.read_text()
(root / "fail-c").touch()
sync("-j", "1", code=4)
assert not Path("src").exists()
(root / "fail-c").unlink()
log.write_text("")
(root / "p/file").write_text("later")
second = commit("../p", "later")
# A paused transport must not delay progress until the final report.
pause = root / "pause"
pause.touch()
proc = subprocess.Popen([mess, "sync", "--profile", "tools", "-j", "2", "-v"],
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE)
try:
    progress = b""
    while progress.count(b"Cloning ") < 2:
        assert select.select([proc.stderr], [], [], 10)[0], progress
        chunk = os.read(proc.stderr.fileno(), 4096)
        assert chunk, progress
        progress += chunk
    assert proc.poll() is None and b"Inspecting" in progress
    assert b"Cloning parent" in progress and b"Cloning child" in progress
finally:
    pause.unlink()
    stdout, stderr = proc.communicate(timeout=30)
    for marker in root.glob("*.running"):
        marker.unlink()
assert proc.returncode == 0 and b"2 cloned" in stdout
assert b"Verifying" in stderr and b"Applying" in stderr
run("status","--profile","tools","--check")
assert Path("manifest.lock").read_bytes() == lock_bytes
assert sorted(log.read_text().split()) == ["c", "p"]
assert git("src", "rev-parse", "HEAD") == first
assert git("src", "rev-parse", "--is-shallow-repository") == "false"
assert git("src", "branch", "--show-current") == ""
assert not Path("util").exists()
child = Path("src/tools/child")
original_child = git(child, "rev-parse", "HEAD")
before = snapshot()
assert "2 projects, 0 require attention" in run("status","child","--check")
report=run("status","--json","--check","child")
assert report["synchronized"] and report["projects"][1]["implicit"]
assert report["projects"][0]["head"] == original_child
assert snapshot()==before
# Exercise the contributor workflow without changing the remote fixture.
lock_path = Path("manifest.lock")
saved = lock_path.read_bytes()
lock_path.write_text("(")
assert run("status", "--json", code=2)["projects"][0]["head"] == original_child
lock_path.write_bytes(saved)
manifest.write_text(src.replace('branch "main"', 'branch "next"', 1))
stale = run("status", "--json")
assert stale["lockfile"] == "stale" and stale["projects"][0]["locked"] is None
manifest.write_text(src)
git("src", "switch", "-qc", "contributor")
Path("src/file").write_text("local change")
commit("src", "local")
assert run("status", "--json", "parent")["projects"][0]["ahead"] == 1
lock_path.write_bytes(saved.replace(first.encode(), second.encode()))
row = run("status", "--json", "parent")["projects"][0]
assert row["relation"] == "diverged" and row["ahead"] == row["behind"] == 1
lock_path.write_bytes(saved.replace(first.encode(), b"a"*40))
assert run("status", "--json", "parent")["projects"][0]["relation"] == "unknown"
lock_path.write_bytes(saved)
git("src", "switch", "-q", "--detach", first)
run("update", "parent")
git(child, "switch", "-qc", "dev")
check=subprocess.run([mess,"status","child","--check","--json"],capture_output=True,text=True)
assert check.returncode==1 and not check.stderr
r=json.loads(check.stdout)
assert r["success"] and not r["synchronized"]
assert r["projects"][0]["conditions"]==["on-branch"]
assert r["projects"][1]["relation"]=="behind"

(root / "c/file").write_text("other")
commit("../c", "new")
run("update", "child")
log.write_text("")
before = snapshot()
sync(code=3)
assert before == snapshot() and not log.read_text()
assert git("src", "rev-parse", "HEAD") == first
assert not Path("util").exists()
git(child, "switch", "--detach", "-q")
sync("parent", "--offline")
assert git("src", "rev-parse", "HEAD") == second
assert git(child, "rev-parse", "HEAD") == original_child
sync("--offline", code=4)
sync()
assert git(child, "rev-parse", "HEAD") != original_child
log.write_text("")
before = snapshot()
def captured(*args, code=0):
    result = subprocess.run([mess, "sync", *args], capture_output=True,
                            text=True, timeout=30)
    assert result.returncode == code, result
    return result


plain = captured()
assert "Inspecting 3 projects" in plain.stderr and "\x1b" not in plain.stderr
for flag in ("-v", "--verbose"):
    verbose = captured(flag, "-j", "1")
    assert verbose.stdout == plain.stdout
    assert "s] Inspecting child" in verbose.stderr and "3/3 done" in verbose.stderr
for flag in ("-q", "--quiet"):
    quiet = captured(flag)
    assert quiet.stdout == "All 3 projects are already synchronized.\n"
    assert not quiet.stderr
assert "error[E700]" in captured("-q", "missing", code=2).stderr
captured("-v", "--quiet", code=2)
for flag in ("-v", "-q"):
    machine = captured("--json", flag)
    assert not machine.stderr and json.loads(machine.stdout) == sync()
assert run("sync").endswith("All 3 projects are already synchronized.\n")
sync("--offline")
assert before == snapshot() and not log.read_text()
assert Path(".mess/state.sexp").stat().st_mode & 0o777 == 0o600
assert not git(".", "status", "--porcelain").replace("?? manifest.lock", "")
git("util", "remote", "add", "fork", "https://example.org/fork")
git("util", "switch", "-qc", "local")
assert sync()["projects"][2]["result"] == "preserved"
git("util", "switch", "-q", "--detach")
(root / "u/file").write_text("new")
commit("../u", "new")
run("update", "util")
for file in ["util/new", "util/file", "util/.git/MERGE_HEAD"]:
    f = Path(file)
    f.write_text("edits")
    before = snapshot()
    sync(code=3)
    assert before == snapshot()
    if file.endswith("/file"):
        git("util", "add", "file")
        sync(code=3)
        git("util", "restore", "--staged", "--worktree", "file")
    else:
        f.unlink()
git("util", "commit", "--allow-empty", "-qm", "detached")
saved = git("util", "rev-parse", "HEAD")
sync(code=3)
assert git("util", "rev-parse", "HEAD") == saved
git("util", "branch", "save")
git("util", "checkout", "-q", "--detach", "HEAD^")
sync()
git("util", "remote", "set-url", "origin", "https://host/other")
sync(code=3)
git("util", "remote", "set-url", "origin", "ssh://test@host/u")
marker = Path("util/.git/mess.sexp")
saved = marker.read_bytes()
marker.unlink()
sync(code=3)
marker.write_bytes(saved)
Path("src/build").mkdir()
Path("src/build/out").write_text("keep")
(root / "p/build").mkdir()
(root / "p/build/out").write_text("replace")
git("../p", "add", "-f", "build/out")
commit("../p", "ignored conflict")
run("update", "parent")
sync(code=3)
assert Path("src/build/out").read_text() == "keep"
git("../p", "rm", "-q", "build/out")
(root / "p/tools/child").mkdir(parents=True)
(root / "p/tools/child/bad").touch()
git("../p", "add", "-f", "tools/child/bad")
commit("../p", "child collision")
run("update", "parent")
sync("parent", code=3)
assert git("src", "rev-parse", "HEAD") == second
# Verify ignore rule changes, symlinks and removed nested projects.
git("../p", "rm", "-qr", "tools")
(root / "p/.gitignore").write_text("/build/\n")
commit("../p", "remove child ignore")
run("update", "parent")
sync("parent", code=3)
assert git("src", "rev-parse", "HEAD") == second
(root / "p/.gitignore").write_text("/tools/child/\n/build/\n")
(root / "p/tools").symlink_to("../u")
commit("../p", "symlink ancestor")
run("update", "parent")
sync("parent", code=3)
assert git("src", "rev-parse", "HEAD") == second
(root / "p/tools").unlink()
commit("../p", "restore parent")
run("update", "parent")
sync("parent")
prior_child = git(child, "rev-parse", "HEAD")
without_child = "\n".join(line for line in src.splitlines() if not line.startswith('(project "child"'))
without_child = without_child.replace('(profile "tools" (projects "child"))', "")
manifest.write_text(without_child)
run("update")
assert any("orphan" in w for w in run("status","--json")["conditions"])
assert sync()["projects"][0]["action"] == "orphan"
assert git(child, "rev-parse", "HEAD") == prior_child
(root / "p/tools/child").mkdir(parents=True)
(root / "p/tools/child/file").write_text("orphan conflict")
git("../p", "add", "-f", "tools")
commit("../p", "would claim orphan")
run("update", "parent")
sync("parent", code=3)
assert git(child, "rev-parse", "HEAD") == prior_child

# Interrupted advancement after the checkout and before the state write.
# Kill the coordinator through a controlled git shim just after checkout.
(root / "u/file").write_text("recovery")
target = commit("../u", "recover")
run("update", "util")
real_git = subprocess.check_output(["bash", "-c", "command -v git"], text=True).strip()
shim = root / "shim"
shim.mkdir()
fake = shim / "git"
fake.write_text("#!" + subprocess.check_output(
    ["bash", "-c", "command -v bash"], text=True).strip() + """
set -eu
for arg in "$@"; do
  if test "$arg" = checkout; then
    "$REAL_GIT" "$@"
    kill -TERM "$PPID"
    exit 0
  fi
done
exec "$REAL_GIT" "$@"
""")
fake.chmod(0o700)
saved_path = os.environ["PATH"]
os.environ.update(PATH=str(shim)+":"+saved_path, REAL_GIT=real_git)
sync("util", code=4)
os.environ["PATH"] = saved_path
assert git("util", "rev-parse", "HEAD") == target
pending = Path(".mess/pending.sexp")
assert pending.exists()
assert "pending util" in run("status","--check",code=1)
pending_bytes = pending.read_bytes()
run("update", "util", code=3)
Path("util/local").touch()
sync("util", code=3)
Path("util/local").unlink()
sync("util", "--offline")
assert not pending.exists()
pending.write_bytes(pending_bytes)
sync("util", "--offline")
assert not pending.exists()

# A second distribution exercises bounded preparation and cancellation.
os.chdir(root)
Path("race").mkdir()
os.chdir("race")
git(".", "init", "-q", "-b", "main")
manifest.write_text(src.replace('(parent "parent") ', '').replace('src/tools/child', 'child'))
commit(".", "race")
run("init")
run("update")
pause = root / "pause"
lock = Path("manifest.lock")
original = lock.read_bytes()
for case in ["cancel", "edit", "destination"]:
    pause.touch()
    proc = subprocess.Popen([mess, "sync", "-j", "2", "--json"], stdout=subprocess.PIPE, text=True)
    try:
        for _ in range(500):
            active = list(root.glob("*.running"))
            if len(active) >= 2:
                break
            time.sleep(.02)
        else:
            raise AssertionError("two concurrent workers never started")
        assert len(active) == 2
        sync(code=5)
        sync("--dry-run", code=5)
        run("status", code=5)
        run("update", code=5)
        if case == "cancel":
            proc.terminate()
        else:
            if case == "edit":
                lock.write_bytes(original + b"; edit")
            else:
                Path("src").mkdir()
                Path("src/local").write_text("mine")
            pause.unlink()
        result = json.loads(proc.communicate(timeout=20)[0])
        assert not result["success"], result
        assert proc.returncode == (4 if case == "cancel" else 3), result
        assert not Path("child").exists() and not Path("util").exists()
        assert not list(Path(".mess").glob(".mess-init-*"))
        if case == "edit":
            assert lock.read_bytes() == original + b"; edit"
            lock.write_bytes(original)
        elif case == "destination":
            assert Path("src/local").read_text() == "mine"
    finally:
        pause.unlink(missing_ok=True)
        for f in root.glob("*.running"):
            f.unlink()
        if proc.poll() is None:
            proc.kill()
            proc.wait()
os.chdir("/")
tmp.cleanup()
