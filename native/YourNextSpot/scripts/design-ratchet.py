#!/usr/bin/env python3
"""Fails if design-exceptions.json allows more than it did where this branch left claude/pro-month or native-app: typing a higher
number in by hand is the one way round design-check.py. When design-check.py itself has learned to see more, the older code is counted
again by today's rules, so a sharper check isn't mistaken for a new fault."""
import io, json, pathlib, subprocess, sys, tarfile, tempfile

APP = "native/YourNextSpot"
CHECK = f"{APP}/scripts/design-check.py"
PATH = f"{APP}/scripts/design-exceptions.json"


def git(*a):
    r = subprocess.run(["git", *a], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def recount(commit):
    """What `commit` had, by today's rules."""
    with tempfile.TemporaryDirectory() as d:
        tar = subprocess.run(["git", "archive", commit, f"{APP}/Sources"], capture_output=True, check=True).stdout
        tarfile.open(fileobj=io.BytesIO(tar)).extractall(d, filter="data")
        script = pathlib.Path(d) / CHECK
        script.parent.mkdir(exist_ok=True); script.write_text(git("show", f"HEAD:{CHECK}") + "\n")
        subprocess.run([sys.executable, str(script), "--lower"], capture_output=True)
        return json.loads((pathlib.Path(d) / PATH).read_text())


now, worse = json.loads(git("show", f"HEAD:{PATH}") or "{}"), []
for branch in ("origin/native-app", "origin/claude/pro-month", "HEAD~1"):
    base = git("merge-base", "HEAD", branch) if branch != "HEAD~1" else git("rev-parse", branch)
    then = git("show", f"{base}:{PATH}") if base else ""
    if not then: continue
    then = json.loads(then) if git("show", f"{base}:{CHECK}") == git("show", f"HEAD:{CHECK}") else recount(base)
    worse += [f"{f}: {r} went from {then.get(f, {}).get(r, 0)} to {k}" for f, c in now.items() for r, k in c.items() if k > then.get(f, {}).get(r, 0)]
for w in sorted(set(worse)): print("✗", w)
print("✗ exceptions can only shrink" if worse else f"✓ {sum(sum(c.values()) for c in now.values())} exceptions, none added")
sys.exit(bool(worse))
