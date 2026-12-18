"""Exercise lock updates with real Git objects and no network."""
import json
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
                  GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1",
                  GIT_AUTHOR_NAME="test", GIT_AUTHOR_EMAIL="t@example.org",
                  GIT_COMMITTER_NAME="test", GIT_COMMITTER_EMAIL="t@example.org",
                  GIT_SSH_COMMAND='bash "$HOME/ssh"')
(root / "ssh").write_text("""set -eu
if [[ "$1" == -G ]]; then exit 0; fi
case "${!#}" in
  "git-upload-pack '/a'") repo=a ;;
  "git-upload-pack '/b'") repo=b ;;
  *) exit 29 ;;
esac
echo "$repo" >>"$HOME/log"
if test -f "$HOME/pause"; then
  touch "$HOME/ready"
  while test -f "$HOME/pause"; do sleep .02; done
fi
exec git upload-pack "$HOME/$repo"
""")


def git(repo, *args):
    return subprocess.check_output(["git", "-C", repo, *args], text=True).strip()


def cli(*args, code=0, offline=False):
    env = dict(os.environ)
    if offline:
        env["PATH"] = "/missing"
    p = subprocess.run([mess, *args], capture_output=True, text=True, env=env, timeout=20)
    assert p.returncode == code, (args, p)
    if "--json" in args:
        obj = json.loads(p.stdout)
        assert obj["success"] == (code == 0)
        return obj
    if code:
        assert not p.stdout and p.stderr
    return p.stdout


for repo in ("a", "b", "dist"):
    Path(repo).mkdir()
    git(repo, "init", "-q", "-b", "main")
    git(repo, "commit", "--allow-empty", "-qm", "base")
git("b", "tag", "v1")
initial = git("a", "rev-parse", "HEAD")
os.chdir("dist")
manifest = Path("manifest.sexp")
lock = Path("manifest.lock")
source = """(workspace (format 1) (name "ÉOS")
(project "libc" (path "libc") (remote "ssh://test@fixture.invalid/b") (tag "v1"))
(project "kernel" (path "kernel") (remote "ssh://test@fixture.invalid/a") (branch "main")))
"""
manifest.write_text(source)
cli("update", code=2)
cli("validate", "--locked", "--json", code=1, offline=True)
cli("init")
cli("update", "kernel", code=2)
assert cli("update", "--dry-run", "--json")["changed"] and not lock.exists()
out = cli("update", "--json")
assert out["written"] and [p["id"] for p in out["projects"]] == ["kernel", "libc"]
assert not Path("libc").exists() and not Path("kernel").exists()
assert cli("validate", "--locked", "--json", offline=True) == {
    "schema": 1, "command": "validate", "workspace": "ÉOS", "locked": True,
    "success": True, "projects": 2, "pins": 2, "errors": []}
baseline = lock.read_bytes()
for args in [("--jobs","0"),("-j","65"),("-j","2","--jobs","2")]:
    cli("update",*args,"--json",code=2)
assert cli("update","--dry-run","--json","-j","1")==cli("update","--jobs","4","--json","--dry-run")
assert not cli("update","-j","8","--json")["written"]
assert lock.read_bytes()==baseline
git("../a", "commit", "--allow-empty", "-qm", "next")
next_id = git("../a", "rev-parse", "HEAD")
assert cli("validate", "--locked", offline=True) == (
    "Manifest valid. 2 projects.\nLockfile valid. 2 pinned revisions.\n")
assert cli("update", "--dry-run", "--json")["projects"][0] == {
    "id": "kernel", "state": "updated", "previous": initial, "resolved": next_id}
assert lock.read_bytes() == baseline
log = root / "log"
log.write_text("")
git(".", "init", "-q", "kernel")
Path("kernel/local").write_text("local edits")
os.chdir("kernel")
assert cli("update", "kernel", "--json")["projects"][1]["state"] == "preserved"
assert Path("local").read_text() == "local edits"
os.chdir("..")
assert log.read_text().splitlines() == ["a"]
assert next_id in lock.read_text()
st = lock.stat()
assert not cli("update", "--json")["written"]
assert (st.st_ino, st.st_mtime_ns) == (lock.stat().st_ino, lock.stat().st_mtime_ns)
git("../b", "commit", "--allow-empty", "-qm", "move")
git("../b", "tag", "-f", "v1")
moved = git("../b", "rev-parse", "HEAD")
old = lock.read_bytes()
assert cli("update", "--json", code=3)["projects"][1]["state"] == "blocked"
assert cli("update", "-j","2","--json",code=3)["projects"][1]["state"]=="blocked"
cli("update", "--accept-moved-tag", "libc="+initial, code=3)
assert lock.read_bytes() == old
cli("update", "libc", "--accept-moved-tag", "libc="+moved)
assert moved in lock.read_text()
cli("update", "--accept-moved-tag", "libc="+moved, code=2)
old = lock.read_bytes()
manifest.write_text(source.replace("main", "missing"))
assert cli("validate", "--locked", "--json", code=1)["errors"][0]["line"] == 3
cli("update", "--json", code=4)
assert lock.read_bytes() == old
manifest.write_text(source)
cli("update", "libc", "libc", code=2)
cli("update", "nope", code=2)
cli("update", code=4, offline=True)
lock.write_text("(broken)")
cli("update", code=2)
assert lock.read_text() == "(broken)"
lock.unlink()
lock.symlink_to(manifest)
cli("update", code=3)
lock.unlink()
lock.write_bytes(old)

for action in ("interrupt", "manifest", "lock"):
    (root / "pause").touch()
    p = subprocess.Popen([mess, "update", "--json"], stdout=subprocess.PIPE, text=True)
    try:
        for _ in range(500):
            if (root / "ready").exists():
                break
            time.sleep(.01)
        else:
            raise AssertionError("resolver never started")
        cli("update", code=5)
        if action == "interrupt":
            p.terminate()
        elif action == "manifest":
            manifest.write_text(source+";edited")
        else:
            lock.write_bytes(old+b";edited")
        if action != "interrupt":
            (root / "pause").unlink()
        result = json.loads(p.communicate(timeout=15)[0])
        assert not result["success"] and p.returncode == (4 if action == "interrupt" else 3)
        assert lock.read_bytes() == (old+b";edited" if action == "lock" else old)
    finally:
        if p.poll() is None:
            p.kill()
            p.wait()
        for flag in ("pause", "ready"):
            (root / flag).unlink(missing_ok=True)
        manifest.write_text(source)
        lock.write_bytes(old)
    assert not list(Path(".mess").glob(".mess-init-*"))
    assert not list(Path(".").glob(".mess-write-*"))
# Simulate a tag changing after advertisement, before the fetch.
real_git = subprocess.check_output(["bash", "-c", "command -v git"], text=True).strip()
shim = root / "shim"
shim.mkdir()
fake = shim / "git"
fake.write_text("#!" + subprocess.check_output(
    ["bash", "-c", "command -v bash"], text=True).strip() + """
set -eu
for arg in "$@"; do
    if [[ "$arg" == ls-remote && "$MODE" == invalid ]]; then
        echo 'invalid response'
        exit 0
    fi
    if [[ "$arg" == fetch && "$MODE" == race ]]; then
        "$REAL_GIT" -C "$HOME/b" tag -f v1 HEAD^ >/dev/null
    fi
done
exec "$REAL_GIT" "$@"
""")
fake.chmod(0o700)
saved = os.environ["PATH"]
os.environ.update(PATH=str(shim)+":"+saved, REAL_GIT=real_git, MODE="invalid")
assert cli("update", "--json", code=4)["errors"][0]["code"] == "E620"
os.environ["MODE"] = "race"
assert cli("update", "libc", "--json", code=4)["errors"][0]["code"] == "E622"
os.environ["PATH"] = saved
git("../b", "tag", "-f", "v1", moved)
assert lock.read_bytes() == old

# Dry runs still resolve remote changes but do not need a writable root.
git("../a", "commit", "--allow-empty", "-qm", "third")
if os.geteuid() != 0:
    os.chmod(".", 0o500)
    try:
        cli("update", "--dry-run")
        cli("update", code=4)
        assert lock.read_bytes() == old
    finally:
        os.chmod(".", 0o700)

manifest.write_text(source.replace("ssh://test@fixture.invalid/b", "ssh://test@fixture.invalid/c"))
cli("update", "kernel", code=2)
cli("update", "-j","2",code=4)
cli("update", code=4)
assert lock.read_bytes() == old
manifest.write_text(source.replace("kernel", "next"))
assert [c["state"] for c in cli("update", "--json")["projects"]] == [
    "removed", "unchanged", "new"]
cli("validate", "--locked", offline=True)
assert Path("kernel/local").read_text() == "local edits"
os.chdir("/")
tmp.cleanup()
