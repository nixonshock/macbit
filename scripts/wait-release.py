#!/usr/bin/env python3
"""Wait for a GitHub release asset, re-running the job when the macOS runner
preempts it (a preempted job reports the RUN as failure while its only job is
'cancelled' — that is not a broken build). Prints the asset URL on success."""

import json
import os
import re
import subprocess
import sys
import time

TAG = sys.argv[1] if len(sys.argv) > 1 else "v0.9.0"
RUN = sys.argv[2] if len(sys.argv) > 2 else "47377422024"
REPO = "nixonshock/macbit"

token = re.search(
    r'https://[^:\s]+:([^@\s]+)@github\.com',
    open(os.path.expanduser("~/.git-credentials")).read(),
).group(1)


def api(path, method="GET"):
    out = subprocess.run(
        ["curl", "-s", "-m", "25", "-X", method,
         "-H", f"Authorization: token {token}",
         "-H", "Accept: application/vnd.github+json",
         f"https://api.github.com{path}"],
        capture_output=True, text=True).stdout
    try:
        return json.loads(out)
    except Exception:
        return {}


def release_assets():
    rel = api(f"/repos/{REPO}/releases/tags/{TAG}")
    return rel.get("assets") if isinstance(rel, dict) else None


deadline = time.time() + 60 * 60
retries = 0
while time.time() < deadline:
    assets = release_assets()
    if assets:
        for a in assets:
            print(f"{a['name']} {a['size']} {a['browser_download_url']}", flush=True)
        sys.exit(0)

    run = api(f"/repos/{REPO}/actions/runs/{RUN}")
    status, conclusion = run.get("status"), run.get("conclusion")
    if conclusion:
        jobs = api(f"/repos/{REPO}/actions/runs/{RUN}/jobs").get("jobs", [])
        conclusions = {j.get("conclusion") for j in jobs}
        if conclusions and conclusions <= {"cancelled"} and retries < 6:
            retries += 1
            print(f"{time.strftime('%H:%M:%S')} preempted — rerun {retries}", flush=True)
            api(f"/repos/{REPO}/actions/runs/{RUN}/rerun", "POST")
            time.sleep(20)
            continue
        print(f"{time.strftime('%H:%M:%S')} RUN {conclusion}", flush=True)
        for j in jobs:
            print(f"  job {j['name']} -> {j['conclusion']}", flush=True)
            logs = subprocess.run(
                ["curl", "-sL", "-H", f"Authorization: token {token}",
                 f"https://api.github.com/repos/{REPO}/actions/jobs/{j['id']}/logs"],
                capture_output=True, text=True).stdout
            for line in logs.splitlines():
                if "error:" in line:
                    print("   ", line, flush=True)
        sys.exit(1)

    print(f"{time.strftime('%H:%M:%S')} run={status} assets=0 attempt={run.get('run_attempt')}", flush=True)
    time.sleep(20)

print("timed out", flush=True)
sys.exit(2)
