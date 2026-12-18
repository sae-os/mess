import json
import random
import subprocess
import sys
from workload import Fixture

seed, iterations = map(int, sys.argv[2:])
rng = random.Random(seed)
with Fixture(sys.argv[1],1) as f:
    for i in range(min(iterations, 200)):
        cmd = rng.choice(["sync","update","status","validate"])
        flag = "--invalid-" + str(rng.randrange(100000))
        args = [f.exe, cmd, "--json", flag]
        if cmd=="validate":
            args.insert(2,"--locked")
        p = subprocess.run(args, cwd=f.root, env=f.env, capture_output=True, timeout=10)
        try:
            assert p.returncode==2 and not json.loads(p.stdout)["success"]
        except Exception:
            print("cli", seed, i, args, p.stderr)
            raise
