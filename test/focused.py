"""Alternating comparisons on disposable flat workspaces. Never runs in CI."""
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import time
from workload import Fixture

# Record operation names only. Arguments may contain repository URLs.
SHIM = r'''
args=("$@")
while [[ $1 == -C || $1 == -c ]]; do shift 2; done
op=$1
phase=inspection
if [[ -f "$DIST/.mess/pending.sexp" ]]; then phase=publication
elif [[ "$*" == *".mess-init-"* ]]; then phase=preparation
fi
start=$EPOCHREALTIME
"$REAL_GIT" "${args[@]}"
rc=$?
printf '%s %s %s %s\n' "$op" "$phase" "$start" "$EPOCHREALTIME" >> "$HOME/times"
exit "$rc"
'''


def measure(f, *args):
    trace = f.home / "times"
    trace.write_text("")
    f.calls.write_bytes(b"")
    start = time.monotonic()
    with subprocess.Popen([f.exe, *args], cwd=f.root, env=f.env,
                          stdout=subprocess.DEVNULL) as p:
        _, status, usage = os.wait4(p.pid, 0)
        p.returncode = os.waitstatus_to_exitcode(status)
        if p.returncode:
            raise RuntimeError((args, p.returncode))
    elapsed = time.monotonic() - start
    operations = {}
    first_publish = None
    for line in trace.read_text().splitlines():
        op, phase, a, b = line.split()
        item = operations.setdefault(op, dict(count=0, seconds=0))
        item["count"] += 1
        item["seconds"] += float(b)-float(a)
        if phase == "publication":
            first_publish = min(first_publish or float(a), float(a))
    return dict(seconds=elapsed, cpu=usage.ru_utime+usage.ru_stime,
                rss_kib=usage.ru_maxrss, operations=operations,
                calls=sum(v["count"] for v in operations.values()),
                transport=f.calls.read_bytes().count(b"t"),
                publication_tail_s=time.time()-first_publish if first_publish else None)


def main():
    mode, exe, n = sys.argv[1:]
    n = int(n)
    if n not in (10,100,1000):
        sys.exit("PROJECTS must be 10, 100 or 1000")
    builds = [("optimized", exe)]
    if mode == "compare":
        base = os.environ.get("BASELINE", "")
        if not Path(base).is_file():
            sys.exit("Set BASELINE to the previous mess executable")
        builds.insert(0, ("baseline",base))
    dest = Path("_build/benchmarks")
    dest.mkdir(parents=True, exist_ok=True)
    values = {}
    with (dest/f"{mode}-{n}.jsonl").open("w") as log:
        for rep in range(3 if mode=="compare" else 1):
            for build, binary in builds[::1 if rep%2==0 else -1]:
                with Fixture(binary,n) as f:
                    shim = f.home/"git"
                    shim.write_text(shim.read_text().splitlines()[0]+"\n"+SHIM)
                    f.env["DIST"] = str(f.root)
                    for label, args in [
                        ("update",["update"]), ("initial",["sync"]),
                        ("repeat",["sync"]), ("offline",["sync","--offline"]),
                        ("select",["sync",f"p{n-1}"]), ("clean",["status"]),
                        ("dirty",["status"])]:
                        if label=="dirty":
                            (f.paths[-1]/"file").write_text("dirty")
                        row=measure(f,*args)
                        row.update(build=build, repeat=rep, scenario=label, projects=n)
                        log.write(json.dumps(row)+"\n")
                        log.flush()
                        values.setdefault((build,label),[]).append(row["seconds"])
                        print(n,build,rep,label,round(row["seconds"],3),row["calls"],flush=True)
    for key, xs in values.items():
        print(*key, "median", statistics.median(xs), "range", min(xs), max(xs))


if __name__ == "__main__":
    main()
