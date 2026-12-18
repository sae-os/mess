"""Isolated, offline distribution with tiny Git repositories."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def snapshot(root):
    result = {}
    for p in root.rglob("*"):
        st = p.lstat()
        data = (os.readlink(p) if p.is_symlink() else
                hashlib.sha256(p.read_bytes()).digest() if p.is_file() else None)
        result[p.relative_to(root)] = st.st_mode, st.st_ino, st.st_mtime_ns, data
    return result


class Fixture:
    def __init__(self, exe, count=2, nested=False):
        self.exe = str(Path(exe).resolve())
        self.tmp = tempfile.TemporaryDirectory()
        self.home = h = Path(self.tmp.name).resolve()
        self.root = h / "dist λ"
        self.remote = h / "remote"
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(HOME=str(h), XDG_CONFIG_HOME=str(h), GIT_CONFIG_NOSYSTEM="1",
                        GIT_SSH_COMMAND='bash "$HOME/transport"', GIT_TERMINAL_PROMPT="0",
                        GIT_AUTHOR_NAME="Test", GIT_COMMITTER_NAME="Test",
                        GIT_AUTHOR_EMAIL="a@example.org", GIT_COMMITTER_EMAIL="a@example.org")
        self.calls = h / "calls"
        self.calls.touch()
        (h / "transport").write_text("""set -eu
[[ "$1" != -G ]] || exit 0
echo t >> "$HOME/calls"
exec git upload-pack "$HOME/remote"
""")
        wrapper = h / "git"
        wrapper.write_text("#!" + shutil.which("bash") + '\necho g >> "$HOME/calls"\nexec "$REAL_GIT" "$@"\n')
        wrapper.chmod(0o700)
        self.env.update(REAL_GIT=shutil.which("git"), PATH=str(h)+":"+os.environ["PATH"])
        for repo in [self.remote, self.root]:
            repo.mkdir()
            self.git(repo, "init", "-q", "-b", "main")
        (self.remote / ".gitignore").write_text("/child/\n")
        self.change("first")
        self.change("second")
        self.paths = []
        lines = ['(workspace (format 1) (name "Fixture")']
        for i in range(count):
            child = nested and i % 2
            path = f"src/p{i-1}/child" if child else f"src/p{i}"
            self.paths.append(self.root / path)
            parent = f'(parent "p{i-1}")' if child else ""
            lines.append(f'(project "p{i}" {parent} (path "{path}") '
                         f'(remote "ssh://test@fixture.invalid/p{i}") (branch "main"))')
        (self.root / "manifest.sexp").write_text("\n".join(lines)+")\n")
        (self.root / ".gitignore").write_text("/src/\n")
        self.commit(self.root)
        self.run("init")

    def git(self, repo, *args):
        return subprocess.check_output(["git", "-C", repo, *args], env=self.env, text=True).strip()

    def commit(self, repo):
        self.git(repo, "add", "-A")
        self.git(repo, "commit", "-qm", "fixture")

    def change(self, content):
        (self.remote / "file").write_text(content)
        self.commit(self.remote)

    def run(self, *args, code=0, timeout=120, **kwargs):
        p = subprocess.run([self.exe, *args], cwd=self.root, env=self.env,
                           capture_output=True, timeout=timeout, **kwargs)
        assert p.returncode == code, (args, p.returncode, p.stderr[:500], p.stdout[:500])
        return p.stdout

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.tmp.cleanup()
