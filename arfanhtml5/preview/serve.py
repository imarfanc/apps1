"""Terminal controls for the local ArfanHtml5 preview."""
import errno
import http.client
import os
import select
import shutil
import signal
import subprocess
import sys
import termios
import tty
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

HOST = '127.0.0.1'
NAME = 'ArfanHtml5 preview'
try:
    PORT = int(os.getenv('PORT') or '8055')
    if not 1 <= PORT <= 65535:
        raise ValueError
except ValueError:
    sys.exit('PORT must be a number from 1 to 65535.')
URL = f'http://{HOST}:{PORT}/'


class Preview(SimpleHTTPRequestHandler):
    def __init__(self, *args):
        super().__init__(*args, directory=sys.argv[1])

    def end_headers(self):
        self.send_header('X-Preview', NAME)
        super().end_headers()

    def log_request(self, code='-', size='-'):
        if isinstance(code, int) and code >= 400:
            super().log_request(code, size)


def running():
    conn = http.client.HTTPConnection(HOST, PORT, timeout=1)
    try:
        conn.request('HEAD', '/')
        return conn.getresponse().getheader('X-Preview') == NAME
    except (OSError, http.client.HTTPException):
        return False
    finally:
        conn.close()


def paint(text, style):
    if not sys.stdout.isatty() or 'NO_COLOR' in os.environ or os.getenv('TERM') == 'dumb':
        return text
    return f'\033[{style}m{text}\033[0m'


def banner(already=False):
    width = shutil.get_terminal_size().columns
    status = '● Already running' if already else '● Running'
    gap = '    ' if len(NAME + status) + 6 <= width else '\n  '
    print('\n  ' + paint(NAME, '1') + gap + paint(status, '1;32'))
    print('  ' + paint(URL, '1;36'))
    if already:
        print('  Use the existing preview. No second server started.')
    elif sys.stdin.isatty():
        print()
        line = '  '
        for key, label in [('b', 'Chrome'), ('a', 'Ardia'), ('c', 'Copy link'), ('x', 'Stop')]:
            cell = f'[{key}] {label}'
            if len(line) + len(cell) > width and line.strip():
                print(line.rstrip())
                line = '  '
            line += cell + '   '
        print(line.rstrip())
    else:
        print('  Ctrl-C to stop')
    print(flush=True)


def serve(server):
    if not sys.stdin.isatty():
        banner()
        server.serve_forever()
        return
    fd = sys.stdin.fileno()
    original = termios.tcgetattr(fd)
    try:
        tty.setcbreak(fd)
        banner()
        while True:
            ready, _, _ = select.select([fd, server], [], [])
            if server in ready:
                server.handle_request()
            if fd not in ready:
                continue
            key = os.read(fd, 1).lower()
            if key in (b'x', b''):
                return
            if key not in (b'a', b'b', b'c'):
                continue
            try:
                if key == b'c':
                    subprocess.run(['/usr/bin/pbcopy'], input=URL, text=True, check=True, timeout=5)
                    print('  ✓ Link copied')
                else:
                    app = 'Ardia' if key == b'a' else 'Google Chrome'
                    subprocess.run(['/usr/bin/open', '-a', app, URL], check=True, timeout=5, capture_output=True)
                    print('  ✓ Opened in ' + app)
            except (OSError, subprocess.SubprocessError):
                print('  Could not copy link.' if key == b'c' else '  Could not open ' + app + '.')
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, original)


if __name__ == '__main__':
    if len(sys.argv) != 2 or not os.path.isfile(os.path.join(sys.argv[1], 'index.html')):
        sys.exit('Start the preview with ./preview/preview.sh from the project directory.')
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    try:
        server = ThreadingHTTPServer((HOST, PORT), Preview)
    except OSError as error:
        if error.errno != errno.EADDRINUSE:
            sys.exit(f'Could not start preview: {error.strerror}')
        if running():
            banner(already=True)
            sys.exit(0)
        alternate = 8056 if PORT == 8055 else 8055
        sys.exit(f'Port {PORT} is in use by another app. Try: PORT={alternate} ./preview/preview.sh (from the project directory)')
    with server:
        try:
            serve(server)
        except KeyboardInterrupt:
            pass
    print('\n  ○ ' + NAME + ' stopped')
