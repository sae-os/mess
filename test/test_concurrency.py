"""Pause one command inside Git after acquiring its operation lock."""
import os
import select
import subprocess
import sys
from workload import Fixture, snapshot

with Fixture(sys.argv[1], 1) as f:
    f.run("update")
    f.run("sync")
    wrapper = f.home / "git"
    wrapper.write_text(wrapper.read_text().replace("echo g", """
if [[ -n ${BARRIER:-} && "$*" != *--version* ]] && mkdir "$HOME/claimed" 2>/dev/null; then
    echo ready >"$HOME/ready"
    read -r reply <"$HOME/resume"
fi
echo g"""))
    for name in ("ready","resume"):
        os.mkfifo(f.home / name)
    ready = os.open(f.home / "ready", os.O_RDWR | os.O_NONBLOCK)
    resume = os.open(f.home / "resume", os.O_RDWR)
    try:
        for command in ("update","sync","status","init"):
            dest = str(f.home / "second")
            args = ("init", str(f.root), dest) if command=="init" else (command,)
            with subprocess.Popen([f.exe,*args], cwd=f.root, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, env=dict(f.env,BARRIER="1")) as p:
                try:
                    assert select.select([ready],[],[],15)[0], command
                    assert os.read(ready,64)==b"ready\n"
                    before = snapshot(f.root)
                    if command=="init":
                        f.run(*args, code=5)
                    else:
                        for writer in ("sync","update"):
                            f.run(writer, code=5, timeout=10)
                        for reader in [("status",),("sync","--dry-run")]:
                            f.run(*reader, code=0 if command=="status" else 5, timeout=10)
                    assert before == snapshot(f.root)
                finally:
                    os.write(resume,b"go\n")
                    try:
                        out, err = p.communicate(timeout=20)
                    except subprocess.TimeoutExpired:
                        p.kill()
                        raise
                assert p.returncode==0, (command,out,err)
            (f.home / "claimed").rmdir()
    finally:
        os.close(ready)
        os.close(resume)

# Block two real Git invocations. After cancellation neither worker may
# start the next project, even if an observation handler catches Sys.Break.
for command in ("status", "sync", "update"):
    with Fixture(sys.argv[1], 4) as f:
        f.run("update")
        f.run("sync")
        wrapper = f.home / "git"
        wrapper.write_text(wrapper.read_text().replace("echo g", """
if [[ "$*" == *" config --null"* || "$*" == *" ls-remote "* ]]; then
    echo "$PPID $$" >"$HOME/ready"
    read -r reply <"$HOME/resume"
fi
echo g"""))
        for name in ("ready", "resume"):
            os.mkfifo(f.home / name)
        ready = os.open(f.home / "ready", os.O_RDWR | os.O_NONBLOCK)
        resume = os.open(f.home / "resume", os.O_RDWR)
        with subprocess.Popen([f.exe, command, "--json", "-j", "2"], cwd=f.root,
                              env=f.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as p:
            try:
                ids = []
                while len(ids) < 4:
                    assert select.select([ready], [], [], 15)[0], command
                    ids.extend(os.read(ready, 4096).split())
                p.terminate()
                out, err = p.communicate(timeout=10)
                assert p.returncode == 4, (command, out, err)
                for pid in ids:
                    try:
                        os.kill(int(pid), 0)
                    except ProcessLookupError:
                        continue
                    raise AssertionError(("lingering process", command, pid))
            finally:
                os.write(resume, b"go\n"*16)
                if p.poll() is None:
                    p.kill()
                os.close(ready)
                os.close(resume)
