"""Reads [ios-test ...] in the commit message and prints the jobs for .github/workflows/ios-tests.yml."""
import json, os, re, pathlib

here = pathlib.Path(__file__).parent.parent / "UITests"
tests = {f.name.removesuffix("UITests.swift"): re.findall(r"func (test\w+)", f.read_text()) for f in here.glob("*UITests.swift")}
for hand in ("Sweep", "Tour"): tests.pop(hand, None)  # by hand only: they take pictures

words = re.search(r"\[ios-test([^\]]*)\]", os.environ.get("MESSAGE", "")).group(1).split()
sizes = [w for w in words if w in ("small", "large")] or ["small", "large"]
light = "light" in words
picked = [w for w in words if w not in ("small", "large", "light", "dark", "build")]
for w in picked:
    c, _, t = w.replace("UITests", "").partition("/")
    if c not in tests or (t and t not in tests[c]):
        raise SystemExit(f"No test called {w!r}. Classes: {', '.join(sorted(tests))}")
only = {}
for w in picked or sorted(tests):
    c, _, t = w.replace("UITests", "").partition("/")
    only.setdefault(c, []).append(f"ChiliUITests/{c}UITests" + (f"/{t}" if t else ""))

jobs = []
if "build" not in words:
    for size in sizes:
        for c, o in only.items():
            src = (here / f"{c}UITests.swift").read_text()
            # A job has 90 minutes and a two-account test can take six, so a long class is shared between jobs.
            whole = f"ChiliUITests/{c}UITests"
            todo = [f"{whole}/{t}" for t in tests[c]] if whole in o else o
            parts = [todo[i::n] for n in [-(-len(todo) // 12)] for i in range(n)] if len(todo) > 12 else [o]
            for i, part in enumerate(parts):
                jobs.append({"name": f"{c} ({size})" if len(parts) == 1 else f"{c} {i + 1} of {len(parts)} ({size})", "device": size, "only": " ".join(part),
                             "server": "CHILI_API" in src or "CHILI_ASK_API" in src, "args": "-appearance 1" if light else ""})
print("matrix=" + json.dumps(jobs))
