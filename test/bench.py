"""Benchmark fresh and incremental operations. Emit one JSON record per sample."""
import json
import os
import platform
import resource
import statistics
import subprocess
import sys
import time
from pathlib import Path
from workload import Fixture

exe, size, out = sys.argv[1:]
size = int(size)
if size not in (10, 100, 1000):
    sys.exit("PROJECTS must be 10, 100 or 1000")
dest = Path(out)
dest.mkdir(parents=True, exist_ok=True)
samples = []
host = dict(arch=platform.machine(), kernel=platform.release(), cpus=os.cpu_count(),
            git=subprocess.check_output(["git", "--version"], text=True).strip(),
            python=platform.python_version(), mess=subprocess.check_output([exe,"--version"],text=True).strip())


def measure(label, *args):
    f.calls.write_bytes(b"")
    start = time.monotonic()
    p = subprocess.Popen([f.exe, *args], cwd=f.root, env=f.env,
                         stdout=subprocess.DEVNULL)
    try:
        _, status, usage = os.wait4(p.pid, 0)
    except BaseException:
        p.kill()
        p.wait()
        raise
    elapsed = time.monotonic() - start
    p.returncode = os.waitstatus_to_exitcode(status)
    assert p.returncode == 0, (label, p.returncode)
    calls = f.calls.read_bytes()
    record = dict(host, projects=size, layout=layout, jobs=jobs, repeat=rep,
                  scenario=label, seconds=elapsed, cpu=usage.ru_utime+usage.ru_stime,
                  rss_kib=usage.ru_maxrss, git_calls=calls.count(b"g"),
                  transport=calls.count(b"t"), disk_kib=int(subprocess.check_output(
                      ["du","-sk",f.root]).split()[0]))
    samples.append(record)
    log.write(json.dumps(record)+"\n")
    log.flush()
    print(layout, jobs, rep, label, round(elapsed,3), flush=True)


with (dest/f"{size}.jsonl").open("w") as log:
    for layout in ["flat", "nested"]:
        for jobs in [1,4,8]:
            for rep in range(3):
                with Fixture(exe, size, layout=="nested") as f:
                    if jobs==1:
                        measure("validate","validate")
                        measure("update","update")
                        measure("locked","validate","--locked")
                        measure("unchanged","update")
                    else:
                        f.run("update", timeout=1800)
                    def sync(label,*args):
                        measure(label, "sync", "-j", str(jobs), *args)
                    sync("initial")
                    sync("repeat")
                    sync("offline","--offline")
                    sync("select",f"p{size-1}")
                    if jobs==1:
                        measure("clean","status")
                        measure("json","status","--json")
                        (f.paths[-1]/"file").write_text("modified")
                        measure("dirty","status")
summary=[]
for key in sorted({(s["layout"],s["jobs"],s["scenario"]) for s in samples}):
    rows=[s for s in samples if (s["layout"],s["jobs"],s["scenario"])==key]
    item=dict(layout=key[0],jobs=key[1],scenario=key[2])
    for metric in ["seconds","cpu","rss_kib","disk_kib","git_calls","transport"]:
        xs=[r[metric] for r in rows]
        item[metric]=[min(xs),statistics.median(xs),max(xs)]
    summary.append(item)
(dest/f"{size}-summary.json").write_text(json.dumps(summary,indent=2)+"\n")
