#!/usr/bin/env python3
"""Sample service for the DR reference setup.

It uses the Python standard library only, so an instance without internet access can run
it. Replace it with your application.

  /healthz  the process is up (load balancer and DNS health checks use this)
  /readyz   the process is up and the database port answers
"""

import json
import os
import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REGION = os.environ["APP_REGION"]
ROLE = os.environ["APP_ROLE"]
DB_HOST = os.environ["DB_HOST"]
DB_PORT = int(os.environ.get("DB_PORT", "5432"))
PORT = int(os.environ.get("APP_PORT", "8080"))


def database_answers() -> bool:
    try:
        with socket.create_connection((DB_HOST, DB_PORT), timeout=2):
            return True
    except OSError:
        return False


class Handler(BaseHTTPRequestHandler):
    def _send(self, status: int, body: dict) -> None:
        payload = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self) -> None:  # noqa: N802
        if self.path == "/healthz":
            self._send(200, {"status": "ok", "region": REGION, "role": ROLE})
        elif self.path == "/readyz":
            ok = database_answers()
            self._send(200 if ok else 503, {"database": ok, "region": REGION, "role": ROLE})
        else:
            self._send(404, {"error": "not found"})

    def log_message(self, fmt: str, *args: object) -> None:
        print(fmt % args, flush=True)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
