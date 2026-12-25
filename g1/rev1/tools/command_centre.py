#!/usr/bin/env python3
"""A very small command centre, to try the glasses' data link.

  command_centre.py [--port 8080] [--dir DIR] [--listen 127.0.0.1] [--say TEXT]

POST /report  text from the wearer       POST /photo  a JPEG picture
GET /         a page with everything received, and a box to send an order.
An order waits here and goes back as the answer to the next contact.

No login and no encryption: for tests on one computer only."""
import argparse, html, http.server, pathlib, threading, time, urllib.parse

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=8080)
ap.add_argument("--dir", type=pathlib.Path, default=pathlib.Path("command-centre"))
ap.add_argument("--listen", default="127.0.0.1")
ap.add_argument("--say", action="append", default=[], help="an order to send with the next answer; may be repeated")
opt = ap.parse_args()
opt.dir.mkdir(parents=True, exist_ok=True)
lock, events, orders = threading.Lock(), [], list(opt.say)
MAX = 4 << 20

class Handler(http.server.BaseHTTPRequestHandler):
    timeout = 60

    def reply(self, code, body, kind="text/plain; charset=utf-8", **head):
        body = body if isinstance(body, bytes) else body.encode()
        self.send_response(code)
        for k, v in {"Content-Type": kind, "Content-Length": len(body), "X-Content-Type-Options": "nosniff", **head}.items():
            self.send_header(k, str(v))
        self.end_headers(); self.wfile.write(body)

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        if not 0 < n <= MAX:
            return self.reply(413, "empty or too large")
        body = self.rfile.read(n)
        if len(body) != n:
            return
        now = time.strftime("%H:%M:%S")
        with lock:
            if self.path == "/order":
                orders.append(urllib.parse.parse_qs(body.decode("utf-8", "replace")).get("text", [""])[0][:100])
                return self.reply(303, "", Location="/")
            if self.path == "/report":
                events.append((now, "report", body.decode("utf-8", "replace")))
            elif self.path == "/photo" and body[:3] == b"\xff\xd8\xff":
                name = f"photo{sum(e[1] == 'photo' for e in events) + 1:03d}.jpg"
                (opt.dir / name).write_bytes(body); events.append((now, "photo", name))
            else:
                return self.reply(404, "unknown")
            print(now, *events[-1][1:], flush=True)
            self.reply(200, orders.pop(0) if orders else "received.")

    def do_GET(self):
        name = self.path.lstrip("/")
        with lock:
            if name in [e[2] for e in events if e[1] == "photo"]:
                return self.reply(200, (opt.dir / name).read_bytes(), "image/jpeg")
            if name:
                return self.reply(404, "unknown")
            rows = "".join(f"<li>{t} " + (f"<br><img src='/{v}' width=640>" if k == "photo" else html.escape(v)) for t, k, v in reversed(events))
        self.reply(200, "<!doctype html><title>Command centre</title><body style='font-family:sans-serif;max-width:42em;margin:2em auto'>"
                   "<h1>Command centre</h1><form method=post action=/order><input name=text maxlength=100 size=50 required> "
                   f"<button>Send with the next answer</button></form><ul>{rows or '<li>Nothing received yet.'}</ul>", "text/html; charset=utf-8")

    def log_message(self, *a):
        pass

print(f"command centre on http://{opt.listen}:{opt.port}", flush=True)
http.server.ThreadingHTTPServer((opt.listen, opt.port), Handler).serve_forever()
