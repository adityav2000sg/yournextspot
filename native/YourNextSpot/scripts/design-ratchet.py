#!/usr/bin/env python3
"""Fails if design-exceptions.json allows more than it did where this branch left claude/pro-month or native-app: typing a higher
number in by hand is the one way round design-check.py."""
import json, subprocess, sys

PATH = "native/YourNextSpot/scripts/design-exceptions.json"


def git(*a):
    r = subprocess.run(["git", *a], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


now, worse = json.loads(git("show", f"HEAD:{PATH}") or "{}"), []
for branch in ("origin/native-app", "origin/claude/pro-month", "HEAD~1"):
    base = git("merge-base", "HEAD", branch) if branch != "HEAD~1" else git("rev-parse", branch)
    then = git("show", f"{base}:{PATH}") if base else ""
    if not then: continue
    then = json.loads(then)
    worse += [f"{f}: {r} went from {then.get(f, {}).get(r, 0)} to {k}" for f, c in now.items() for r, k in c.items() if k > then.get(f, {}).get(r, 0)]
for w in sorted(set(worse)): print("✗", w)
print("✗ exceptions can only shrink" if worse else f"✓ {sum(sum(c.values()) for c in now.values())} exceptions, none added")
sys.exit(bool(worse))
