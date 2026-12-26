"""Drives the real plugin and picker in throwaway zsh shells over a pseudo-terminal. Fake history only."""
import faulthandler, fcntl, os, pty, re, select, shutil, signal, struct, subprocess, sys, tempfile, termios, time
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UP, DOWN, ESC, TAB, ENTER = b"\x1b[A", b"\x1b[B", b"\x1b", b"\t", b"\r"
OPENED, CLOSED = b"\x1b[?2026l", b"\x1b[?25h"
# Ctrl-X Ctrl-E writes the prompt's exact text and cursor to a file, and Ctrl-X Ctrl-B moves the cursor to column 3.
EXTRA = """
dump() { print -rN -- "$CURSOR" "$BUFFER" > $ZDOTDIR/dump.new && mv $ZDOTDIR/dump.new $ZDOTDIR/dump }
zle -N dump; bindkey '^X^E' dump
third() { CURSOR=3 }
zle -N third; bindkey '^X^B' third
list() { emulate -L zsh; print -rN -- "${(@v)history}" > $ZDOTDIR/list.new && mv $ZDOTDIR/list.new $ZDOTDIR/list }
zle -N list; bindkey '^X^L' list
"""


class Shell:
    def __init__(self, history=None, extra="", binary=None, config=None, env={}, size=(24, 80), home=None):
        # A given home belongs to another shell, which removes it.
        self.owns_home = home is None
        self.home = home or tempfile.mkdtemp(prefix="arfanhistory1-test.")
        with open(f"{ROOT}/demo/zshrc") as source, open(f"{self.home}/.zshrc", "w") as target:
            target.write(source.read() + EXTRA + extra)
        if home:
            pass
        elif history is None:
            with open(f"{self.home}/history", "w") as file:
                subprocess.run(["awk", "-v", f"now={int(time.time())}", "-f", f"{ROOT}/demo/history.awk", f"{ROOT}/demo/history"], stdout=file, check=True)
        else:
            with open(f"{self.home}/history", "w") as file:
                file.write(history)
        if config is not None:
            self.configure(config)
        base = dict(HOME=self.home, ZDOTDIR=self.home, TERM="xterm-256color", LANG="en_US.UTF-8", PATH="/usr/bin:/bin",
                   ARFANHISTORY1_PLUGIN=f"{ROOT}/shell/arfanhistory1.zsh")
        env = {**base, **env}
        if binary:
            env["ARFANHISTORY1_BIN"] = binary
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(self.home)
            os.execve("/bin/zsh", ["zsh", "-d", "-i"], env)
        self.resize(*size)
        self.wait(b"demo")
        self.settle()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        if self.pid:
            os.kill(self.pid, signal.SIGKILL)
            os.close(self.fd)
            os.waitpid(self.pid, 0)
        if self.owns_home:
            shutil.rmtree(self.home)

    def leave(self):
        """Exits the way a person does, so zsh saves its history."""
        self.send(b"\x15exit\r")
        end = time.time() + 5
        while os.waitpid(self.pid, os.WNOHANG)[0] == 0:
            assert time.time() < end, "the shell did not exit"
            if select.select([self.fd], [], [], 0.02)[0]:
                try:
                    os.read(self.fd, 65536)
                except OSError:
                    pass
        os.close(self.fd)
        self.pid = 0

    def run(self, command):
        self.send(command.encode() + b"\r")
        self.wait(b"demo")
        self.settle()

    def commands(self):
        """Every command in this shell's memory, oldest first."""
        self.send(b"\x18\x0c")
        path = f"{self.home}/list"
        end = time.time() + 5
        while not os.path.exists(path):
            assert time.time() < end, "no list"
            self.settle(0.02)
        with open(path, "rb") as file:
            found = file.read().decode().split("\0")[:-1]
        os.remove(path)
        return found[::-1]

    def file(self):
        with open(f"{self.home}/history", "rb") as file:
            return file.read()

    def delete(self, query=b""):
        """Filters, deletes the selected command, and returns the panel that reports it."""
        self.send(UP)
        self.wait(OPENED)
        self.send(b"\x15" + query)
        self.settle()
        self.send(b"\x04")
        self.frame("from history?")
        self.send(b"y")
        return rows(self.frame("deleted"))

    def frame(self, text):
        """The first complete frame whose last line holds the text."""
        seen, end = b"", time.time() + 8
        while time.time() < end:
            seen += self.wait(OPENED)
            if text in rows(seen[:seen.rindex(OPENED)])[-1]:
                return seen
        raise AssertionError(f"no {text!r}, got {rows(seen)}")

    def configure(self, text):
        os.makedirs(f"{self.home}/.config/arfanhistory1", exist_ok=True)
        with open(f"{self.home}/.config/arfanhistory1/config.yaml", "w") as file:
            file.write(text)

    def resize(self, rows, columns):
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))

    def send(self, data):
        os.write(self.fd, data)

    def wait(self, text, timeout=5):
        seen, end = b"", time.time() + timeout
        while text not in seen:
            if not select.select([self.fd], [], [], max(0, end - time.time()))[0]:
                raise AssertionError(f"timed out waiting for {text!r}, got {seen!r}")
            seen += self.read()
        return seen

    def read(self):
        found = os.read(self.fd, 65536)
        assert found, "the shell closed its terminal"
        return found

    def settle(self, quiet=0.15):
        seen = b""
        while select.select([self.fd], [], [], quiet)[0]:
            seen += self.read()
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
        self.send(b"\x18\x05")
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
        return next(int(pid) for pid, _, name in rows if int(pid) in family and name.endswith("arfanhistory1"))


def test_select_then_edit_then_run():
    with Shell("echo old\ntouch EXECUTED\n") as shell:
        assert b"touch EXECUTED" in shell.open()
        shell.close(TAB)
        shell.expect("touch EXECUTED")
        time.sleep(0.2)
        assert not os.path.exists(f"{shell.home}/EXECUTED"), "picking ran the command"
        shell.send(b"2\r")
        shell.wait(b"demo")
        shell.settle()
        assert os.listdir(shell.home).count("EXECUTED2") == 1, "the edited command did not run"
        shell.open()
        shell.close(TAB)
        shell.expect("touch EXECUTED2")


def test_enter_runs():
    multiline = "for n in 1 2; do\\\n  echo \"$n  line\" >> ran\\\ndone\n"
    history = "read answer; echo \"got $answer\" >> ran\n" + multiline + "echo 'a  \"b\" $HOME' >> ran\necho other\n"
    wrapper = "accept-line-wrapper() { echo wrapped >> $ZDOTDIR/wrapped; zle .accept-line }\nzle -N accept-line accept-line-wrapper\n"
    with Shell(history, extra=wrapper) as shell:
        def ran():
            with open(f"{shell.home}/ran") as file:
                return file.read()

        before = shell.commands()
        normal = termios.tcgetattr(shell.fd)
        # What was typed is only the filter. It isn't run, and doesn't come back.
        shell.send(b"echo a")
        shell.open()
        shell.send(ENTER)
        shell.wait(CLOSED)
        shell.settle()
        assert ran() == "a  \"b\" $HOME\n", ran()
        shell.expect("")
        # It joins the history like any typed line, and other widgets see it.
        assert shell.commands() == before + [before[-2]]
        with open(f"{shell.home}/wrapped") as file:
            assert file.read() == "wrapped\n"

        shell.send(b"for n")
        shell.open()
        shell.send(ENTER)
        shell.wait(CLOSED)
        shell.settle()
        assert ran().endswith("$HOME\n1  line\n2  line\n"), ran()

        # The command gets a normal terminal, and keys typed ahead go to it.
        shell.send(b"read")
        shell.open()
        shell.send(ENTER + b"typed\r")
        shell.wait(CLOSED)
        shell.settle()
        assert ran().endswith("got typed\n"), ran()
        shell.expect("")
        assert termios.tcgetattr(shell.fd) == normal


def test_tab_edits_multiline():
    with Shell("for n in 1 2; do\\\n  echo $n >> ran\\\ndone\necho other\n") as shell:
        shell.send(b"for")
        shell.open()
        shell.close(TAB)
        text = "for n in 1 2; do\n  echo $n >> ran\ndone"
        shell.expect(text)
        assert not os.path.exists(f"{shell.home}/ran"), "Tab ran the command"


def test_enter_and_tab_with_nothing_to_pick():
    for key in (TAB, ENTER):
        with Shell("echo a >> ran\n") as shell:
            shell.send(b"echo typed >> ran")
            assert "no matches" in "".join(rows(shell.open()))
            shell.send(key)
            assert CLOSED not in shell.settle(), "closed with nothing selected"
            shell.close(ESC)
            shell.expect("echo typed >> ran")
            assert not os.path.exists(f"{shell.home}/ran"), "something ran"


def test_unexpected_replies_change_nothing():
    # Whatever stands in for the picker, only an action and a known number count.
    for reply in ("run 99", "run 1; touch ran", "touch ran", "run", "1", "edit 1 2", "exec 1", "run 1\\nrun 1", ""):
        with Shell("touch ran\n") as shell:
            path = f"{shell.home}/fake"
            with open(path, "w") as file:
                file.write(f"#!/bin/sh\ncat >/dev/null\nprintf '{reply}\\n'\n")
            os.chmod(path, 0o755)
            shell.run(f"ARFANHISTORY1_BIN={path}")
            shell.send(b"typed" + UP)
            shell.settle()
            shell.expect("typed")
            assert not os.path.exists(f"{shell.home}/ran"), reply


def test_navigation_and_both_arrow_encodings():
    for up in (UP, b"\x1bOA"):
        with Shell("echo one\necho two\necho three\n") as shell:
            shell.open(up)
            shell.send(up + up + DOWN)
            shell.close(TAB)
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
        shell.close(TAB)
        shell.expect("git switch main")


def test_no_matches():
    with Shell() as shell:
        shell.send(b"zzz")
        assert b"no matches" in shell.open()
        shell.send(TAB + ENTER)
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
            shell.close(TAB)
            shell.expect(want)


def test_multiline():
    with Shell() as shell:
        shell.send(b"for n in")
        shell.open()
        shell.close(TAB)
        text = 'for n in 1 2 3; do\n  echo "line $n"\ndone'
        shell.expect(text)
        # Up now moves inside the command instead of opening the picker.
        shell.send(UP)
        assert OPENED not in shell.settle()
        cursor, same = shell.prompt()
        assert same == text and cursor < len(text)


def test_typing_ahead():
    with Shell("echo hello\n") as shell:
        shell.send(UP + TAB + b" world")
        shell.wait(CLOSED)
        shell.settle()
        shell.expect("echo hello world")


def test_paste_does_not_pick():
    with Shell() as shell:
        shell.open()
        shell.send(b"\x1b[200~git\nswitch\x1b[201~")
        frame = shell.settle()
        assert CLOSED not in frame and b"1/" in frame
        shell.close(TAB)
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
        for end in (ESC, TAB, ENTER, signal.SIGTERM, signal.SIGKILL):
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
    with Shell("echo vi\n", extra="bindkey -v; bindkey -M viins '^X^E' dump\n") as shell:
        shell.open()
        shell.close(TAB)
        shell.expect("echo vi")


def lines(frame):
    """The last frame's lines as plain text."""
    frame = frame.decode().split("\x1b[J")[-1].split("\x1b8")[0]
    return [re.sub(r"\x1b\[[0-9;]*m", "", line) for line in frame.split("\r\x1b[1B")]


def rows(frame):
    """The header, the list and the filter line, without the preview."""
    found = lines(frame)
    while found[-1] == "" or found[-1].startswith(" │"):
        found.pop()
    return found


def preview(frame):
    found = lines(frame)
    return found[len(rows(frame)):]


def table(frame):
    """Command to (number, age) for every row on screen."""
    found = (re.fullmatch(r"[▌ ] *(\d+) +(\S+)  (.*?) *", line) for line in rows(frame)[1:-1])
    return {row[3]: (int(row[1]), row[2]) for row in found if row}


def test_ages_real_and_unknown():
    now = int(time.time())
    history = f"echo plain\n: {now - 7300}:0;echo hours\n: 0:0;echo zero\n: {now - 3 * 86400 - 60}:4;echo days\necho plain two\n"
    with Shell(history) as shell:
        # A second later, so zsh's load time could not pass for a fresh command.
        time.sleep(1.1)
        shell.send(b"echo live\r")
        shell.wait(b"demo")
        shell.settle()
        shown = table(shell.open())
        assert [number for number, _ in shown.values()] == [6, 5, 4, 3, 2, 1], shown
        ages = {command: age for command, (_, age) in shown.items()}
        assert re.fullmatch(r"[0-3]s", ages.pop("echo live")), "a command from this shell has a real time"
        assert ages == {"echo plain": "--", "echo hours": "2h", "echo zero": "--", "echo days": "3d", "echo plain two": "--"}, ages


def test_columns_stay_without_times():
    # Loaded late and by hand, with a slow startup file: still no invented times.
    with Shell("echo one\necho two\n", extra="sleep 1.2\n") as shell:
        frame = shell.open()
        assert table(frame) == {"echo one": (2, "--"), "echo two": (1, "--")}, rows(frame)
        # Columns and command parts are colored even when no time is known.
        for color in (b"\x1b[0;2m 2", b"\x1b[0;32mecho"):
            assert color in frame, frame


def test_command_right_after_startup():
    # Within the same second as the first prompt, where only the event number tells it from a loaded command.
    with Shell("echo one\necho two\n") as shell:
        shell.send(b"echo live\r")
        shell.wait(b"demo")
        shell.settle()
        shown = table(shell.open())
        assert re.fullmatch(r"\ds", shown["echo live"][1]) and shown["echo two"] == (2, "--"), shown


def test_sourced_late():
    with Shell("echo one\necho two\n", extra="unset _arfanhistory1_started _arfanhistory1_loaded\n") as shell:
        time.sleep(1.1)
        shell.send(b'source "$ARFANHISTORY1_PLUGIN"\r')
        shell.wait(b"demo")
        shell.settle()
        assert table(shell.open())["echo one"] == (3, "--")


def test_color_fallback():
    for env, wanted, unwanted in (
        ({}, b"\x1b[0;7;34m", b"38;5;"),
        ({"TERM": "xterm"}, b"\x1b[0;7;34m", b"38;5;"),
        ({"NO_COLOR": "1"}, b"\x1b[0;7m", b"38;5;"),
        ({"TERM": "dumb"}, b"\x1b[0;7m", b"38;5;"),
    ):
        with Shell(env=env) as shell:
            frame = shell.open()
            assert wanted in frame and unwanted not in frame, (env, frame)
            shell.close(TAB)
            shell.expect("sw_vers")


def test_config():
    many = "".join(f"echo {n}\n" for n in range(40))
    with Shell(many, config="height: 5\nselected-color: 90\n") as shell:
        frame = shell.open()
        assert len(rows(frame)) == 7 and b"\x1b[0;7;38;5;90m" in frame
        shell.close(ESC)
        # Changes apply the next time it opens, and a mistake is shown without breaking the picker.
        shell.configure("height: lots\ncolor: never\n")
        frame = shell.open()
        assert len(rows(frame)) == 17 and b"38;5;" not in frame
        assert "config: line 1: height must be 1 to 100" in rows(frame)[-1]
        shell.close(TAB)
        shell.expect("echo 39")
    with tempfile.NamedTemporaryFile("w", suffix=".yaml") as file:
        file.write("height: 2\n")
        file.flush()
        with Shell(many, env={"ARFANHISTORY1_CONFIG": file.name}) as shell:
            assert len(rows(shell.open())) == 4
        done = subprocess.run([f"{ROOT}/build/arfanhistory1", "--check-config"], env={"ARFANHISTORY1_CONFIG": file.name}, stdout=subprocess.PIPE, text=True)
        assert done.returncode == 0 and done.stdout == f"{file.name}\nok\n"


def test_shell_options():
    """The plugin runs inside other people's setups, so it must work with zsh's defaults and with unusual options."""
    for setup in ("", "setopt interactive_comments", "unsetopt interactive_comments",
                  "setopt ksh_arrays sh_word_split no_unset extended_glob err_return no_clobber pipe_fail",
                  "alias print='echo aliased' fc='echo aliased' stty='echo aliased'"):
        with Shell("echo one\necho two\n", extra=setup + "\n") as shell:
            frame = shell.open()
            assert b"error" not in frame and b"unmatched" not in frame, (setup, frame)
            shell.send(UP)
            shell.close(TAB)
            shell.expect("echo one")


def test_config_created_once():
    with open(f"{ROOT}/data/config.sample.yaml") as file:
        sample = file.read()
    with Shell() as shell:
        folder = f"{shell.home}/.config/arfanhistory1"
        assert not os.path.exists(folder), "created before the picker opened"
        assert "config" not in rows(shell.open())[-1]
        with open(f"{folder}/config.yaml") as file:
            assert file.read() == sample
        assert os.listdir(folder) == ["config.yaml"]
        shell.close(ESC)
        shell.configure("height: 2\n")
        assert len(rows(shell.open())) == 4
        with open(f"{folder}/config.yaml") as file:
            assert file.read() == "height: 2\n", "the user's settings were overwritten"


def test_config_folder_not_writable():
    with Shell() as shell:
        os.mkdir(f"{shell.home}/.config", 0o555)
        for _ in range(2):
            frame = rows(shell.open())
            assert "config: can't create it: Permission denied" in frame[-1], frame[-1]
            assert len(frame) == 17, "the defaults were not used"
            shell.close(TAB)
            shell.expect("sw_vers")
            shell.send(b"\x15")
        assert os.listdir(f"{shell.home}/.config") == []


def test_config_named_but_missing():
    with Shell(env={"ARFANHISTORY1_CONFIG": "/tmp/arfanhistory1-none/config.yaml"}) as shell:
        assert "config: file not found" in rows(shell.open())[-1]
        assert not os.path.exists("/tmp/arfanhistory1-none"), "created a file the user named"


def test_delete_everywhere():
    now = int(time.time())
    keep = [f": {now - 900}:4;old one\n", "plain two\n", f": {now - 800}:0;multi \\\n  line\n", ": 1:0;echo doomed twin\n",
            "\\: colon\n", "ends in slash\\ \n", "echo caf\xe9 \U0001f389\n", "echo $(doomed) `x` *'\"\n", "[a]*?(b)\n"]
    doomed = ["echo doomed\n", f": {now - 850}:2;echo doomed\n"]
    history = keep[0] + doomed[0] + "".join(keep[1:4]) + doomed[1] + "".join(keep[4:])
    with Shell(history, extra="SAVEHIST=1000\n") as shell:
        before = shell.commands()
        shell.send(b"typed")
        # Anything but y keeps it.
        for answer in (b"n", ESC, TAB, ENTER, UP, b"\x04", b"\x1b[200~y\x1b[201~"):
            shell.open()
            shell.send(b"\x15echo doomed" + UP)
            shell.settle()
            shell.send(b"\x04")
            frame = shell.frame("from history?")
            assert "delete all 2 copies from history?  y delete" in rows(frame)[-1] and b"\x1b[0;7;31m" in frame, rows(frame)[-1]
            assert preview(frame)[0] == " │ echo doomed"
            shell.settle()
            shell.send(answer)
            assert rows(shell.wait(OPENED))[-1].startswith(" / echo doomed"), answer
            shell.settle()
            shell.close(ESC)
            shell.expect("typed")
        assert shell.file().decode() == history and shell.commands() == before

        shell.open()
        shell.send(b"\x15echo doomed" + UP + b"\x04")
        shell.frame("from history?")
        shell.send(b"y")
        frame = rows(shell.frame("deleted"))
        assert frame[-1] == " deleted from this shell (2) and the history file (2)", frame[-1]
        assert "echo doomed" not in table(b"\x1b[J" + "\r\x1b[1B".join(frame).encode()), frame
        shell.send(b"\x15")
        shown = table(shell.wait(OPENED))
        assert shown["old one"][1] == "15m" and shown["plain two"][1] == "--", "times changed"
        shell.settle()
        shell.close(ESC)
        shell.expect("typed")
        assert shell.file().decode() == "".join(keep), "other entries changed"
        after = [command for command in before if command != "echo doomed"]
        assert shell.commands() == after
        # Native history keys still work on the new list.
        shell.send(b"\x15\x10")
        shell.settle()
        shell.expect(after[-1])
        shell.run("\x15echo later")
        shell.leave()
        with Shell(home=shell.home) as fresh:
            assert fresh.commands() == after + ["echo later", "exit"], fresh.commands()


def delete_in_mode(setup):
    with Shell("echo a\necho b\necho doomed\necho c\n", extra=f"SAVEHIST=1000\n{setup}\n") as shell:
        for command in ("echo live1", "echo doomed", "echo secret1", "echo live2"):
            shell.run(command)
        told = shell.delete(b"echo doomed")[-1]
        copies = 1 if "all_dups" in setup else 2
        assert told.startswith(f" deleted from this shell ({copies})") and "keeps" not in told, (setup, told)
        assert table_of(shell, b"\x15live1")["echo live1"][1][-1] == "s", (setup, "a live command lost its time")
        shell.close(ESC)
        wanted = ["echo a", "echo b", "echo c", "echo live1", "echo secret1", "echo live2"]
        assert shell.commands() == wanted, (setup, shell.commands())
        shell.run("echo live3")
        shell.leave()
        with Shell(home=shell.home) as fresh:
            saved = [c for c in wanted if not (c == "echo secret1" and "IGNORE" in setup)]
            assert fresh.commands() == saved + ["echo live3", "exit"], (setup, fresh.commands())


def each(name, check, setups):
    """One test per setup, so that they run side by side."""
    for index, setup in enumerate(setups):
        globals()[f"test_{name}_{index + 1}"] = lambda setup=setup: check(setup)


each("delete_saving_mode", delete_in_mode, (
    "", "setopt extended_history", "setopt inc_append_history", "setopt inc_append_history_time", "setopt share_history",
    "unsetopt append_history", "setopt hist_ignore_all_dups extended_history", "setopt hist_fcntl_lock",
    "HISTORY_IGNORE='echo secret*'", "setopt ksh_arrays sh_word_split extended_glob no_unset"))


def table_of(shell, keys):
    shell.send(keys)
    return table(shell.wait(OPENED) + shell.settle())


def delete_with_another_shell(setup):
    extra = f"SAVEHIST=1000\n{setup}\n"
    with Shell("echo a\necho doomed\necho b\n", extra=extra) as one, Shell(home=one.home, extra=extra) as two:
        two.run("echo from two")
        one.run("echo from one")
        assert "deleted from this shell (1) and the history file (1)" in one.delete(b"doomed")[-1]
        one.settle()
        one.close(ESC)
        two.run("echo two again")
        one.run("echo one again")
        two.leave()
        one.leave()
        with Shell(home=one.home) as fresh:
            found = fresh.commands()
            assert "echo doomed" not in found, (setup, found)
            for command in ("echo a", "echo b", "echo from one", "echo from two", "echo one again", "echo two again"):
                assert found.count(command) == 1, (setup, command, found)


each("delete_two_shells", delete_with_another_shell, ("setopt share_history", "setopt inc_append_history", ""))


def test_delete_failures_change_nothing():
    history = "echo a\necho doomed\n"
    with Shell(history, extra="SAVEHIST=1000\n") as shell:
        os.symlink("/pid-1/host-elsewhere", f"{shell.home}/history.LOCK")
        assert shell.delete()[-1] == " not deleted: the history file is busy"
        assert os.path.islink(f"{shell.home}/history.LOCK"), "someone else's lock was removed"
        os.remove(f"{shell.home}/history.LOCK")
        shell.settle()
        shell.close(ESC)
        shell.prompt()
        os.chmod(shell.home, 0o555)
        try:
            assert shell.delete()[-1] == " not deleted: the history file can't be changed"
            shell.settle()
            shell.close(ESC)
        finally:
            os.chmod(shell.home, 0o755)
        assert shell.commands() == ["echo a", "echo doomed"] and shell.file().decode() == history
        # The failed attempts must not have marked unsaved commands as saved.
        shell.run("echo unsaved")
        os.symlink("/pid-1/host-elsewhere", f"{shell.home}/history.LOCK")
        assert "busy" in shell.delete(b"doomed")[-1]
        os.remove(f"{shell.home}/history.LOCK")
        shell.settle()
        shell.close(ESC)
        shell.leave()
        with Shell(home=shell.home) as fresh:
            assert fresh.commands() == ["echo a", "echo doomed", "echo unsaved", "exit"], fresh.commands()


def test_delete_edge_cases():
    # A shell that never saves, and a command that was never saved.
    with Shell("echo a\necho b\n", extra="SAVEHIST=0\n") as shell:
        shell.run("echo live")
        assert shell.delete()[-1] == " deleted from this shell (1). it was not in the history file"
        assert shell.file() == b"echo a\necho b\n"
    with Shell("echo a\necho b\n", extra="unset HISTFILE; fc -R $ZDOTDIR/history\n") as shell:
        assert shell.delete()[-1] == " deleted from this shell (1). no history file is in use"
    # zsh can't empty its list, so say so.
    with Shell("echo only\n", extra="SAVEHIST=1000\n") as shell:
        assert "but this shell keeps it until it closes" in shell.delete()[-1]
        assert shell.file() == b""
    # A command zsh keeps only until the next one.
    with Shell("echo a\necho b\n", extra="SAVEHIST=1000\nsetopt hist_ignore_space\n") as shell:
        shell.run(" echo lingering")
        told = shell.delete(b"echo a")[-1]
        assert "deleted from this shell (1) and" in told, told
        shell.settle()
        shell.close(ESC)
        assert "echo b" in shell.commands() and "echo a" not in shell.commands()
    # A history file reached through a link, with its own permissions.
    with Shell("echo a\necho b\n", extra="SAVEHIST=1000\n") as shell:
        os.rename(f"{shell.home}/history", f"{shell.home}/real")
        os.chmod(f"{shell.home}/real", 0o640)
        os.symlink("real", f"{shell.home}/history")
        shell.delete()
        assert os.path.islink(f"{shell.home}/history") and shell.file() == b"echo a\n"
        assert os.stat(f"{shell.home}/real").st_mode & 0o777 == 0o640
        assert not [name for name in os.listdir(shell.home) if name.startswith(("real.", "history."))], os.listdir(shell.home)


def test_window_closed_while_open():
    with Shell("echo a\n", extra="SAVEHIST=1000\n") as shell:
        shell.run("echo live")
        shell.open()
        os.close(shell.fd)
        os.waitpid(shell.pid, 0)
        shell.pid = 0
        time.sleep(0.5)
        assert shell.file().count(b"echo live") == 1, shell.file()


def test_delete_keeps_place():
    with Shell("".join(f"echo {n}\n" for n in range(9))) as shell:
        shell.send(b"echo")
        shell.open()
        shell.send(UP * 3 + b"\x04")
        shell.frame("from history?")
        shell.send(b"y")
        frame = rows(shell.frame("deleted"))
        assert "echo 5" not in "".join(frame) and len(table(b"\x1b[J" + "\r\x1b[1B".join(frame).encode())) == 8, frame
        shell.settle()
        shell.close(ESC)
        shell.expect("echo")


def test_old_names_still_work():
    # The path in people's startup files.
    with Shell("echo a\necho b\n", env={"ARFANHISTORY1_PLUGIN": f"{ROOT}/shell/arfanhistory.zsh"}) as shell:
        shell.open()
        shell.close(TAB)
        shell.expect("echo b")
    # A shell that loaded the plugin before the rename, now with the new program behind it.
    old = f'ARFANHISTORY_BIN={ROOT}/build/arfanhistory\nbindkey -r "^[[A"\nunset ARFANHISTORY1_BIN _arfanhistory1_started\nsource {ROOT}/tests/fixtures/plugin-arfanhistory.zsh\n'
    with Shell("echo a\necho b\n", extra=old) as shell:
        shell.run("echo live")
        assert rows(shell.open())[0].startswith(" arfanhistory1 ")
        shell.send(b"\x04")
        assert "to delete, load the new plugin first: exec zsh" in rows(shell.wait(OPENED))[-1]
        shell.close(ENTER)
        shell.expect("echo live")
        shell.run(f"\x15source {ROOT}/shell/arfanhistory.zsh")
        shown = table(shell.open())
        assert shown["echo b"][1] == "--" and shown["echo live"][1][-1] == "s", shown
        shell.close(ESC)
        assert "deleted" in shell.delete(b"echo a")[-1]


def test_config_moves_to_the_new_name():
    with open(f"{ROOT}/tests/fixtures/config-arfanhistory.yaml") as file:
        untouched = file.read()
    with open(f"{ROOT}/data/config.sample.yaml") as file:
        sample = file.read()
    for old, new, count in (("height: 3\n# mine\n", "height: 3\n# mine\n", 5), (untouched, sample, 17)):
        with Shell() as shell:
            os.makedirs(f"{shell.home}/.config/arfanhistory")
            path = f"{shell.home}/.config/arfanhistory/config.yaml"
            with open(path, "w") as file:
                file.write(old)
            assert len(rows(shell.open())) == count
            with open(f"{shell.home}/.config/arfanhistory1/config.yaml") as file:
                assert file.read() == new
            with open(path) as file:
                assert file.read() == old, "the old config changed"
            shell.close(ESC)
            # From here on only the new one counts.
            shell.configure("height: 2\n")
            assert len(rows(shell.open())) == 4
    # Where the new folder can't be made, the old settings still apply.
    with Shell() as shell:
        os.makedirs(f"{shell.home}/.config/arfanhistory")
        with open(f"{shell.home}/.config/arfanhistory/config.yaml", "w") as file:
            file.write("height: 3\n")
        os.chmod(f"{shell.home}/.config", 0o555)
        frame = rows(shell.open())
        os.chmod(f"{shell.home}/.config", 0o755)
        assert len(frame) == 5 and "can't create it" in frame[-1], frame


def test_preview():
    with Shell() as shell:
        shell.send(b"line")
        shell.open()
        shell.send(b"\x15for n")
        assert preview(shell.wait(OPENED) + shell.settle()) == [" │ for n in 1 2 3; do", ' │   echo "line $n"', " │ done", ""]
        shell.send(b"\x15long narrow")
        frame = preview(shell.wait(OPENED) + shell.settle())
        assert frame[0].startswith(' │ echo "a long command') and frame[1].endswith('line"') and frame[2:] == ["", ""], frame
        # Shorter windows give up the preview before the list.
        for height, wanted in ((13, 3), (10, 0), (24, 4)):
            shell.resize(height, 80)
            assert len(preview(shell.wait(OPENED))) == wanted, height
        shell.close(ESC)
        shell.expect("line")
        shell.configure("preview: 2\n")
        shell.open()
        shell.send(b"\x15for n")
        assert preview(shell.wait(OPENED) + shell.settle()) == [" │ for n in 1 2 3; do", " │ … 2 more lines"]
        shell.close(ESC)
        shell.configure("preview: 0\n")
        assert preview(shell.open()) == []


def test_header_matches_version():
    version = subprocess.check_output([f"{ROOT}/build/arfanhistory1", "--version"], text=True).strip()
    with Shell() as shell:
        assert re.fullmatch(r"arfanhistory1 \d+\.\d+\.\d+", version) and rows(shell.open())[0] == " " + version
        for columns, wanted in ((20, version), (16, "arfanhistory1"), (9, "arfanhi…"), (80, version)):
            shell.resize(24, columns)
            assert rows(shell.wait(OPENED))[0] == " " + wanted, columns


def test_height_follows_the_window():
    many = "".join(f"echo {n}\n" for n in range(60))
    with Shell(many, config="height: 30\n") as shell:
        assert len(rows(shell.open())) == 17
        for height, wanted in ((12, 7), (50, 32), (5, 2), (24, 17)):
            shell.resize(height, 70)
            assert len(rows(shell.wait(OPENED))) == wanted, height
        shell.send(UP * 25)
        shell.settle()
        shell.resize(10, 50)
        frame = rows(shell.wait(OPENED))
        assert any(line.startswith("▌") and "echo 34" in line for line in frame), "the selected row left the panel"
        shell.close(TAB)
        shell.expect("echo 34")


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
        start = time.time()
        told = shell.delete(b"number 777 ")[-1]
        deleting = time.time() - start - 0.3
        assert "deleted from this shell (1) and the history file (1)" in told, told
        assert shell.file().count(b"\n") == 49999
        print(f"  50,000 commands: opens in {opening * 1000:.0f} ms, filters 13 keystrokes in {filtering * 1000:.0f} ms")
        print(f"  50,000 commands: deletes in {deleting * 1000:.0f} ms")
        assert opening < 0.5 and filtering < 0.2 and deleting < 3


def run(name):
    """Each test gets its own process, so its shells can't affect another test, and a stuck one can't hold up the rest."""
    try:
        return name, subprocess.run([sys.executable, __file__, name], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=40)
    except subprocess.TimeoutExpired as stuck:
        return name, subprocess.CompletedProcess(name, 1, (stuck.stdout or b"").decode() + "  timed out\n")


def report(result):
    name, done = result
    print(done.stdout, end="")
    print(f"  {'FAILED' if done.returncode else 'ok'}  {name[5:].replace('_', ' ')}", flush=True)
    return done.returncode == 0


if len(sys.argv) > 1:
    faulthandler.dump_traceback_later(35)
    globals()[sys.argv[1]]()
else:
    names = [name for name in globals() if name.startswith("test_")]
    # The timing test runs alone, after the others, so their load can't skew it.
    names.remove("test_large_history")
    with ThreadPoolExecutor(min(6, os.cpu_count() or 2)) as pool:
        passed = [report(result) for result in pool.map(run, names)]
    passed.append(report(run("test_large_history")))
    sys.exit(0 if all(passed) else 1)
