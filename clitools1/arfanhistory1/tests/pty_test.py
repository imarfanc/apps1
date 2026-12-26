"""Drives the real plugin and picker in throwaway zsh shells over a pseudo-terminal. Fake history only."""
import fcntl, os, pty, select, shutil, signal, struct, subprocess, sys, tempfile, termios, time
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UP, DOWN, ESC, ENTER = b"\x1b[A", b"\x1b[B", b"\x1b", b"\r"
OPENED, CLOSED = b"\x1b[?2026l", b"\x1b[?25h"
# Ctrl-X Ctrl-D writes the prompt's exact text and cursor to a file, and Ctrl-X Ctrl-B moves the cursor to column 3.
EXTRA = """
dump() { print -rN -- "$CURSOR" "$BUFFER" > $ZDOTDIR/dump.new && mv $ZDOTDIR/dump.new $ZDOTDIR/dump }
zle -N dump; bindkey '^X^D' dump
third() { CURSOR=3 }
zle -N third; bindkey '^X^B' third
"""


class Shell:
    def __init__(self, history=None, extra="", binary=None):
        self.home = tempfile.mkdtemp(prefix="arfanhistory-test.")
        with open(f"{ROOT}/demo/zshrc") as source, open(f"{self.home}/.zshrc", "w") as target:
            target.write(source.read() + EXTRA + extra)
        if history is None:
            shutil.copy(f"{ROOT}/demo/history", f"{self.home}/history")
        else:
            with open(f"{self.home}/history", "w") as file:
                file.write(history)
        env = dict(HOME=self.home, ZDOTDIR=self.home, TERM="xterm-256color", LANG="en_US.UTF-8", PATH="/usr/bin:/bin",
                   ARFANHISTORY_PLUGIN=f"{ROOT}/shell/arfanhistory.zsh")
        if binary:
            env["ARFANHISTORY_BIN"] = binary
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(self.home)
            os.execve("/bin/zsh", ["zsh", "-d", "-i"], env)
        self.resize(24, 80)
        self.wait(b"demo")
        self.settle()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        os.kill(self.pid, signal.SIGKILL)
        os.close(self.fd)
        os.waitpid(self.pid, 0)
        shutil.rmtree(self.home)

    def resize(self, rows, columns):
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))

    def send(self, data):
        os.write(self.fd, data)

    def wait(self, text, timeout=5):
        seen, end = b"", time.time() + timeout
        while text not in seen:
            if not select.select([self.fd], [], [], max(0, end - time.time()))[0]:
                raise AssertionError(f"timed out waiting for {text!r}, got {seen!r}")
            seen += os.read(self.fd, 65536)
        return seen

    def settle(self, quiet=0.15):
        seen = b""
        while select.select([self.fd], [], [], quiet)[0]:
            seen += os.read(self.fd, 65536)
        return seen

    def open(self, key=UP):
        self.send(key)
        return self.wait(OPENED)

    def close(self, key):
        self.send(key)
        self.wait(CLOSED)
        self.settle()

    def prompt(self):
        """The cursor and text at the prompt."""
        path = f"{self.home}/dump"
        if os.path.exists(path):
            os.remove(path)
        self.send(b"\x18\x04")
        end = time.time() + 5
        while not os.path.exists(path):
            assert time.time() < end, "the prompt did not respond"
            self.settle(0.02)
        with open(path, "rb") as file:
            cursor, text = file.read().split(b"\0")[:2]
        return int(cursor), text.decode()

    def expect(self, text, cursor=None):
        actual = self.prompt()
        wanted = (len(text) if cursor is None else cursor, text)
        assert actual == wanted, f"prompt is {actual!r}, wanted {wanted!r}"

    def picker(self):
        """Process ID of the picker started by this shell."""
        rows = [line.split(None, 2) for line in subprocess.check_output(["ps", "-axo", "pid=,ppid=,comm="], text=True).splitlines()]
        family = {self.pid}
        for _ in range(4):
            family |= {int(pid) for pid, parent, _ in rows if int(parent) in family}
        return next(int(pid) for pid, _, name in rows if int(pid) in family and name.endswith("arfanhistory"))


def test_select_then_edit_then_run():
    with Shell("echo old\ntouch EXECUTED\n") as shell:
        assert b"touch EXECUTED" in shell.open()
        shell.close(ENTER)
        shell.expect("touch EXECUTED")
        time.sleep(0.2)
        assert not os.path.exists(f"{shell.home}/EXECUTED"), "picking ran the command"
        shell.send(b"2\r")
        shell.wait(b"demo")
        shell.settle()
        assert os.listdir(shell.home).count("EXECUTED2") == 1, "the edited command did not run"
        shell.open()
        shell.close(ENTER)
        shell.expect("touch EXECUTED2")


def test_navigation_and_both_arrow_encodings():
    for up in (UP, b"\x1bOA"):
        with Shell("echo one\necho two\necho three\n") as shell:
            shell.open(up)
            shell.send(up + up + DOWN)
            shell.close(ENTER)
            shell.expect("echo two")


def test_typed_text_filters_and_cancel_restores_it():
    for cancel in (ESC, b"\x03", b"\x07"):
        with Shell() as shell:
            shell.send(b"git s\x18\x02")
            shell.settle()
            assert b"3/" in shell.open()
            shell.send(b"witch" + UP + b"\x15other")
            shell.settle()
            shell.close(cancel)
            shell.expect("git s", 3)


def test_live_filter():
    with Shell() as shell:
        shell.open()
        shell.send(b"SWI main")
        assert b"1/" in shell.settle()
        shell.close(ENTER)
        shell.expect("git switch main")


def test_no_matches():
    with Shell() as shell:
        shell.send(b"zzz")
        assert b"no matches" in shell.open()
        shell.send(ENTER)
        shell.settle()
        shell.close(ESC)
        shell.expect("zzz")


def test_exact_text():
    commands = ['echo \'a "b" $HOME `date` !x\'', "echo café 日本語 🎉", "printf '\x1b[31m\\n'", "echo back\\\\slash  two spaces"]
    for command in commands:
        with Shell("echo other\n" + command + "\n") as shell:
            shell.settle()
            shell.send(b"print -rN -- \"$history[2]\" > want\r")
            shell.wait(b"demo")
            shell.settle()
            with open(f"{shell.home}/want", "rb") as file:
                want = file.read().split(b"\0")[0].decode()
            frame = shell.open(UP)
            assert b"\x1b[31m" not in frame, "history reached the terminal unescaped"
            shell.send(UP)
            shell.close(ENTER)
            shell.expect(want)


def test_multiline():
    with Shell() as shell:
        shell.send(b"for n in")
        shell.open()
        shell.close(ENTER)
        text = 'for n in 1 2 3; do\n  echo "line $n"\ndone'
        shell.expect(text)
        # Up now moves inside the command instead of opening the picker.
        shell.send(UP)
        assert OPENED not in shell.settle()
        cursor, same = shell.prompt()
        assert same == text and cursor < len(text)


def test_typing_ahead():
    with Shell("echo hello\n") as shell:
        shell.send(UP + ENTER + b" world")
        shell.wait(CLOSED)
        shell.settle()
        shell.expect("echo hello world")


def test_paste_does_not_pick():
    with Shell() as shell:
        shell.open()
        shell.send(b"\x1b[200~git\nswitch\x1b[201~")
        frame = shell.settle()
        assert CLOSED not in frame and b"1/" in frame
        shell.close(ENTER)
        shell.expect("git switch main")


def test_resize():
    with Shell() as shell:
        shell.send(b"echo")
        shell.open()
        for rows, columns in ((24, 30), (6, 12), (3, 5), (40, 120)):
            shell.resize(rows, columns)
            shell.wait(OPENED)
        shell.close(ESC)
        shell.expect("echo")


def test_terminal_restored():
    with Shell() as shell:
        before = termios.tcgetattr(shell.fd)
        for end in (ESC, ENTER, signal.SIGTERM, signal.SIGKILL):
            shell.send(b"\x15echo")
            shell.settle()
            shell.open()
            assert termios.tcgetattr(shell.fd) != before, "the picker did not take over the keyboard"
            if isinstance(end, bytes):
                shell.close(end)
            else:
                os.kill(shell.picker(), end)
                shell.wait(CLOSED)
                shell.settle()
                shell.expect("echo")
            assert termios.tcgetattr(shell.fd) == before, f"terminal settings differ after {end!r}"
        shell.send(b"\x15echo still-$((40 + 2))\r")
        shell.wait(b"still-42")


def test_native_fallback():
    with Shell("echo native\n", binary="/nonexistent") as shell:
        shell.send(UP)
        assert OPENED not in shell.settle()
        shell.expect("echo native")


def test_empty_history():
    with Shell("") as shell:
        shell.send(b"abc" + UP)
        shell.settle()
        shell.expect("abc")


def test_vi_insert_mode():
    with Shell("echo vi\n", extra="bindkey -v; bindkey -M viins '^X^D' dump\n") as shell:
        shell.open()
        shell.close(ENTER)
        shell.expect("echo vi")


def test_large_history():
    with Shell("".join(f"command number {n} --with some --typical arguments\n" for n in range(50000))) as shell:
        times = []
        for _ in range(5):
            start = time.time()
            shell.open()
            times.append(time.time() - start)
            shell.close(ESC)
        shell.open()
        start = time.time()
        shell.send(b"number 49999 ")
        shell.wait(b" 1/50000")
        filtering = time.time() - start
        shell.close(ESC)
        opening = sorted(times)[2]
        print(f"  50,000 commands: opens in {opening * 1000:.0f} ms, filters 13 keystrokes in {filtering * 1000:.0f} ms")
        assert opening < 0.5 and filtering < 0.2


def run(name):
    """Each test gets its own process, so its shells can't affect another test."""
    return name, subprocess.run([sys.executable, __file__, name], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def report(result):
    name, done = result
    print(done.stdout, end="")
    print(f"  {'FAILED' if done.returncode else 'ok'}  {name[5:].replace('_', ' ')}", flush=True)
    return done.returncode == 0


if len(sys.argv) > 1:
    globals()[sys.argv[1]]()
else:
    names = [name for name in globals() if name.startswith("test_")]
    # The timing test runs alone, after the others, so their load can't skew it.
    names.remove("test_large_history")
    with ThreadPoolExecutor(min(6, os.cpu_count() or 2)) as pool:
        passed = [report(result) for result in pool.map(run, names)]
    passed.append(report(run("test_large_history")))
    sys.exit(0 if all(passed) else 1)
