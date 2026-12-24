"""Davanti a un server WebDAV, imita un cloud lento: ogni richiesta aspetta e la banda è condivisa.

    cloud-lento.py PORTA PORTA_DEL_SERVER [ATTESA_S] [BYTE_AL_SECONDO] [RICHIESTE_AL_SECONDO]

Oltre il limite di richieste (con una scorta iniziale di 60) risponde 429, come fanno molti servizi.
"""
import http.client
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT, TARGET = int(sys.argv[1]), int(sys.argv[2])
WAIT = float(sys.argv[3]) if len(sys.argv) > 3 else 0.35
RATE = float(sys.argv[4]) if len(sys.argv) > 4 else 700_000
QUOTA = float(sys.argv[5]) if len(sys.argv) > 5 else 3
lock, free_at, tokens = threading.Lock(), [0.0], [60.0, time.monotonic()]


def allowed() -> bool:
    with lock:
        now = time.monotonic()
        tokens[0], tokens[1] = min(60.0, tokens[0] + (now - tokens[1]) * QUOTA), now
        if tokens[0] < 1:
            return False
        tokens[0] -= 1
        return True


def bandwidth(n: int) -> None:
    with lock:
        free_at[0] = max(free_at[0], time.monotonic()) + n / RATE
        end = free_at[0]
    time.sleep(max(0.0, end - time.monotonic()))


class Proxy(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def forward(self):
        time.sleep(WAIT)
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if not allowed():
            self.send_response(429)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        c = http.client.HTTPConnection("127.0.0.1", TARGET, timeout=60)
        c.request(self.command, self.path, body, {k: v for k, v in self.headers.items() if k.lower() not in ("host", "connection")})
        r = c.getresponse()
        self.send_response(r.status)
        size = r.getheader("Content-Length")
        for k, v in r.getheaders():
            if k.lower() not in ("connection", "transfer-encoding", "date", "server"):
                self.send_header(k, v)
        if size is None:
            self.send_header("Connection", "close")
            self.close_connection = True
        self.end_headers()
        while self.command != "HEAD" and (data := r.read(16384)):
            bandwidth(len(data))
            self.wfile.write(data)
        c.close()

    do_GET = do_HEAD = do_PUT = do_DELETE = do_PROPFIND = do_MKCOL = do_MOVE = do_OPTIONS = forward

    def log_message(self, fmt, *args):
        sys.stderr.write(f"{time.time():.2f} {fmt % args}\n")


ThreadingHTTPServer(("127.0.0.1", PORT), Proxy).serve_forever()
