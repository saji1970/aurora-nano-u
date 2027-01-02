#!/usr/bin/env python3
"""The glasses' display, microphone and speaker in the browser: http://127.0.0.1:18474/

Aurora OS in the emulator connects to this program. It passes sound and pictures between Aurora OS and
the page, on this computer only, and sends the folder "apps" over. It understands nothing of what is said:
listening and speaking happen inside Aurora OS.   talk.py [--port 18474] [--apps apps]"""
import argparse, base64, hashlib, http.server, json, pathlib, socket, struct, threading, time
ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=18474)
ap.add_argument("--web", type=int, default=18475)
ap.add_argument("--apps", type=pathlib.Path, default=pathlib.Path("apps"))
opt = ap.parse_args()
here = pathlib.Path(__file__).resolve().parent
OWN = {f"http://127.0.0.1:{opt.web}", f"http://localhost:{opt.web}"}
glasses, page, picture, answer = None, None, b"", b""
lock = threading.Lock()

def to_glasses(kind, data=b""):
    with lock:
        if glasses:
            try: glasses.sendall(kind + struct.pack("<I", len(data)) + data)
            except OSError: pass
def frame(data, op=2):
    n = len(data); head = bytes([0x80 | op]) + (bytes([n]) if n < 126 else b"\x7e" + struct.pack(">H", n) if n < 65536 else b"\x7f" + struct.pack(">Q", n))
    return head + data
page_lock = threading.Lock()
def to_page(data):
    with page_lock:
        if page:
            try: page.sendall(frame(data))
            except OSError: pass
def exactly(s, n):
    b = bytearray()
    while len(b) < n:
        d = s.recv(min(n - len(b), 1 << 16))
        if not d: raise EOFError
        b += d
    return bytes(b)
def send_apps():
    for f in sorted(opt.apps.glob("*/*")):
        if f.is_file() and not f.name.startswith(".") and f.stat().st_size < 900_000:
            to_glasses(b"I", f"{f.parent.name}/{f.name}".encode() + b"\0" + f.read_bytes())
    to_glasses(b"L")

def listen():
    global glasses, picture, answer
    srv = socket.create_server(("127.0.0.1", opt.port))
    while True:
        s, _ = srv.accept(); s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); glasses = s
        print("the glasses are connected", flush=True); send_apps(); to_page(b"C1")
        if page is None: to_glasses(b"Q")
        try:
            while True:
                h = exactly(s, 5); data = exactly(s, struct.unpack("<I", h[1:])[0]); k = h[:1]
                if k == b"F": picture = data
                if k == b"R": answer = data
                if k == b"D" and page is None: to_glasses(b"Q")        # nobody listens
                to_page(k + data)
        except (EOFError, OSError): pass
        with lock: glasses = None
        s.close(); to_page(b"C0")

class Web(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        global page
        if self.headers.get("Host") not in {u[7:] for u in OWN}: return self.send_error(403)
        if self.path == "/":
            b = (here / "talk.html").read_bytes()
            self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Content-Length", str(len(b))); self.send_header("Cache-Control", "no-store"); self.end_headers(); self.wfile.write(b); return
        if self.path != "/wire" or self.headers.get("Origin") not in OWN: return self.send_error(403)   # no other web page may listen in
        key = base64.b64encode(hashlib.sha1((self.headers["Sec-WebSocket-Key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        self.send_response(101); self.send_header("Upgrade", "websocket"); self.send_header("Connection", "Upgrade"); self.send_header("Sec-WebSocket-Accept", key); self.end_headers(); self.wfile.flush()
        s = self.connection; s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        with page_lock: old, page = page, s
        if old:
            try: old.shutdown(socket.SHUT_RDWR)
            except OSError: pass
        to_page(b"C1" if glasses else b"C0")
        if picture: to_page(b"F" + picture)
        if answer: to_page(b"R" + answer)                # what Aurora said last, if the page opens later
        try:
            while True:
                a, n = exactly(s, 2); op, n = a & 15, n & 127
                if n == 126: n = struct.unpack(">H", exactly(s, 2))[0]
                elif n == 127: n = struct.unpack(">Q", exactly(s, 8))[0]
                if n > 1 << 20: break
                m = exactly(s, 4); d = exactly(s, n); d = bytes(x ^ y for x, y in zip(d, m * (n // 4 + 1)))
                if op == 8: break
                if op == 2 and d:
                    if d[:1] == b"R": send_apps()
                    elif d[:1] in b"AMETQ": to_glasses(d[:1], d[1:])
        except (EOFError, OSError, ValueError): pass
        with page_lock:
            if page is s: page = None
        if page is None: to_glasses(b"M", b"0"); to_glasses(b"Q")
        self.close_connection = True

threading.Thread(target=listen, daemon=True).start()
print(f"talk to Aurora on http://127.0.0.1:{opt.web}", flush=True)
http.server.ThreadingHTTPServer(("127.0.0.1", opt.web), Web).serve_forever()
