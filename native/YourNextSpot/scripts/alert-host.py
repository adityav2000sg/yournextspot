"""Sends alerts to a simulator when AlertPhotoUITests asks, since a test can't do that from inside the iPhone.
   python3 native/YourNextSpot/scripts/alert-host.py <simulator id>     then run AlertPhotoUITests on that simulator.
/push?kind=good|slow|gone|odd&title=...&body=...   an alert about the demo's visit fv1, with that sort of photo
/alert?title=...&body=...&kind=...   any other alert: the rest of the query goes along as its data
/kept                                              how many pictures iOS holds for alerts, and whether a photo's link stayed behind"""
import json, os, pathlib, subprocess, sys, tempfile
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse

SIM, APP = sys.argv[1], "com.adityavaidya.chili"
PHOTO = {"good": "https://images.pexels.com/photos/29707927/pexels-photo-29707927.jpeg?w=1200",
         "gone": "https://images.pexels.com/photos/1/none.jpeg",
         "slow": "https://10.255.255.1/none.jpg",     # nobody answers there
         "odd": "https://example.com/"}               # answers, with a page instead of a picture

def push(kind, title, body):
    alert = {"kind": "visit", "visitId": "fv1", "userId": "f-mei", "photo": PHOTO[kind],
             "aps": {"alert": {"title": title, "body": body}, "thread-id": "friends", "sound": "default", "mutable-content": 1}}
    with tempfile.NamedTemporaryFile("w", suffix=".apns") as f:
        json.dump(alert, f); f.flush()
        r = subprocess.run(["xcrun", "simctl", "push", SIM, APP, f.name], capture_output=True, text=True)
    return {"sent": r.returncode == 0, "why": r.stderr.strip()}

def plain(q):
    alert = {**{k: v for k, v in q.items() if k not in ("title", "body")}, "aps": {"alert": {"title": q["title"], "body": q["body"]}, "sound": "default"}}
    with tempfile.NamedTemporaryFile("w", suffix=".apns") as f:
        json.dump(alert, f); f.flush()
        r = subprocess.run(["xcrun", "simctl", "push", SIM, APP, f.name], capture_output=True, text=True)
    return {"sent": r.returncode == 0, "why": r.stderr.strip()}

def kept():
    base = pathlib.Path(os.path.expanduser(f"~/Library/Developer/CoreSimulator/Devices/{SIM}/data/Library/UserNotifications"))
    files = [f for f in base.rglob("*") if f.is_file()]
    pictures = [f for f in files if f.read_bytes()[:3] == b"\xff\xd8\xff"]
    links = [f for f in files if f not in pictures and b"pexels.com" in f.read_bytes()]
    return {"pictures": len(pictures), "links": len(links), "files": [str(f.relative_to(base)) for f in files]}

class Host(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(url.query).items()}
        out = push(q["kind"], q["title"], q["body"]) if url.path == "/push" else plain(q) if url.path == "/alert" else kept()
        self.send_response(200); self.end_headers(); self.wfile.write(json.dumps(out).encode())
        print(url.path, q.get("kind", ""), out, flush=True)
    def log_message(self, *a): pass

HTTPServer(("127.0.0.1", 8123), Host).serve_forever()
