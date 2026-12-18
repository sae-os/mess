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
