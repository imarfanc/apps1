"""Observe cross-port requests directly rather than mistaking CORS errors for blocking."""
import os
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from threading import Event, Thread

received = Event()


class Probe(BaseHTTPRequestHandler):
    def do_GET(self):
        received.set()
        self.send_response(204)
        self.end_headers()


with HTTPServer(('127.0.0.1', 0), Probe) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    env = dict(os.environ, ARFAN_UI_TEST='1', TEST_LISTENER_PORT=str(server.server_port))
    result = subprocess.run([sys.argv[1]], env=env, timeout=30)
    server.shutdown()
    if received.is_set():
        sys.exit('Unexpected library request to the second listener')
    sys.exit(result.returncode)
