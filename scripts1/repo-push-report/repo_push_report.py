#!/usr/bin/env python3
"""Write an HTML list of the workspace's Git repos and which ones need a push.

Each repo's upstream branch is fetched first. Nothing is pushed or merged.

From the apps1 folder:

    scripts1/repo-push-report/repo_push_report.py [workspace] [-o report.html]

The workspace defaults to the GitHub folder that holds apps1. Each run adds a
new report, reports/repo_push_report-YYYYMMDD-HHMMSS.html, beside this script.
With -o, the report goes to that path and replaces any file already there.

"Needs a push" compares the current branch with its upstream:
    yes      it has commits the upstream lacks
    no       the fetch worked and it has none (being behind is still "no")
    unknown  the fetch failed, HEAD is detached, there is no upstream, or
             Git could not read the repo
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from html import escape
from itertools import count
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import threading

HERE = Path(__file__).resolve().parent
WORKSPACE = HERE.parents[2]  # GitHub/apps1/scripts1/repo-push-report
REPORTS = HERE / "reports"
FETCH_TIMEOUT = 120
ORDER = ("yes", "unknown", "no")

# Never wait for a password, and ignore any repo the caller's shell points at.
ENV = {key: value for key, value in os.environ.items()
       if key not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR")}
ENV.update(LC_ALL="C", GIT_TERMINAL_PROMPT="0", GIT_OPTIONAL_LOCKS="0",
           GCM_INTERACTIVE="never", SSH_ASKPASS_REQUIRE="never")

fetch_locks = {}
fetch_locks_guard = threading.Lock()


class GitError(Exception):
    pass


def git(repo, *args, timeout=30):
    # The ceiling stops a broken nested repo from being read as its parent.
    env = {**ENV, "GIT_CEILING_DIRECTORIES": str(repo.parent)}
    process = subprocess.Popen(
        ["git", "-C", str(repo), *args], env=env, text=True, errors="replace",
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        start_new_session=True,
    )
    try:
        out, err = process.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.communicate()
        raise GitError(f"timed out after {timeout} seconds")
    if process.returncode:
        message = " ".join(err.split()) or f"git exited with {process.returncode}"
        raise GitError(re.sub(r"://[^/\s@]+@", "://", message))
    return out.rstrip("\n")


def find_repos(root):
    """Find repos at any depth, including nested, linked and bare ones."""
    def warn(error):
        print(f"  Could not search {error.filename}: {error.strerror}", file=sys.stderr)

    for folder, dirs, files in os.walk(root, onerror=warn):
        folder = Path(folder)
        if ".git" in dirs:
            yield folder
        elif ".git" in files:
            # Worktrees and submodules use a .git file. Tools also leave empty
            # ones behind to stop Git searching upward, and those are not repos.
            if (folder / ".git").read_bytes().startswith(b"gitdir:"):
                yield folder
        elif "HEAD" in files and "objects" in dirs and "refs" in dirs:
            yield folder
            dirs.clear()
        dirs[:] = [name for name in dirs if name != ".git"]


def fetch(repo, remote, ref):
    # Worktrees share refs, so fetching two at once could fail on a lock.
    common = os.path.realpath(os.path.join(repo, git(repo, "rev-parse", "--git-common-dir")))
    with fetch_locks_guard:
        lock = fetch_locks.setdefault(common, threading.Lock())
    with lock:
        # Naming the branch makes the fetch fail if it was deleted on the remote.
        git(repo, "fetch", "--quiet", "--no-tags", "--no-recurse-submodules",
            "--no-auto-maintenance", "--no-write-fetch-head", remote, ref,
            timeout=FETCH_TIMEOUT)


def check(repo):
    """Return (branch, upstream, needs a push, details)."""
    branch = upstream = ""
    try:
        git(repo, "rev-parse", "--git-dir")
        try:
            head = git(repo, "symbolic-ref", "--quiet", "HEAD")
        except GitError:
            return "", "", "unknown", "Detached HEAD"
        branch = head[len("refs/heads/"):] if head.startswith("refs/heads/") else head
        fields = git(repo, "for-each-ref",
                     "--format=%(refname)%09%(upstream)%09%(upstream:short)"
                     "%09%(upstream:remotename)%09%(upstream:remoteref)", head)
        rows = [line.split("\t") for line in fields.splitlines()]
        row = next((row for row in rows if row[0] == head), None)
        if row is None:
            return branch, "", "unknown", "No commits yet"
        _, tracking, upstream, remote, ref = row
        if not tracking:
            return branch, "", "unknown", "No upstream"
        if remote == ".":
            return branch, upstream, "unknown", "Upstream is a local branch, not a remote one"
        try:
            fetch(repo, remote, ref)
        except GitError as error:
            return branch, upstream, "unknown", f"Fetch failed: {error}"
        counts = git(repo, "rev-list", "--left-right", "--count", f"{head}...{tracking}", "--")
        ahead, behind = map(int, counts.split())
    except GitError as error:
        return branch, upstream, "unknown", f"Git error: {error}"
    details = [f"{count} {word}" for count, word in ((ahead, "ahead"), (behind, "behind")) if count]
    return branch, upstream, "yes" if ahead else "no", ", ".join(details) or "Up to date"


def render(root, rows, checked):
    counts = ", ".join(f"{sum(row[3] == state for row in rows)} {state}" for state in ORDER)
    lines = [
        "<!DOCTYPE html>", '<html lang="en">', "<head>", '<meta charset="utf-8">',
        "<title>Git repos that need a push</title>", "</head>", "<body>",
        "<h1>Git repos that need a push</h1>",
        f"<p>{len(rows)} repos in {escape(str(root))}. Needs a push: {counts}.</p>",
        f"<p>Checked {escape(checked)}. Only the current branch is compared with its "
        "upstream. Uncommitted changes are not counted.</p>",
        "<table>", "<thead>",
        '<tr><th scope="col">Repo</th><th scope="col">Needs a push</th>'
        '<th scope="col">Branch</th><th scope="col">Upstream</th>'
        '<th scope="col">Details</th></tr>',
        "</thead>", "<tbody>",
    ]
    for name, branch, upstream, state, details in rows:
        cells = "".join(f"<td>{escape(cell)}</td>" for cell in (state, branch, upstream, details))
        lines.append(f'<tr><th scope="row">{escape(name)}</th>{cells}</tr>')
    lines += ["</tbody>", "</table>", "</body>", "</html>", ""]
    return "\n".join(lines)


def save_new(page, now):
    """Save under a timestamped name, numbering it if that name is taken."""
    REPORTS.mkdir(exist_ok=True)
    stem = f"repo_push_report-{now:%Y%m%d-%H%M%S}"
    for number in count(1):
        path = REPORTS / (f"{stem}.html" if number == 1 else f"{stem}-{number}.html")
        try:
            # "x" fails if the file exists, even when two runs finish together.
            with path.open("x", encoding="utf-8", errors="replace") as file:
                file.write(page)
            return path
        except FileExistsError:
            continue


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("workspace", nargs="?", type=Path, default=WORKSPACE,
                        help="folder to search (default: %(default)s)")
    parser.add_argument("-o", "--output", type=Path,
                        help="write to this path instead of a new file in reports/")
    args = parser.parse_args()
    root = args.workspace.resolve()
    if not root.is_dir():
        parser.error(f"not a folder: {root}")

    repos = list(find_repos(root))
    print(f"  Checking {len(repos)} repos in {root}", file=sys.stderr)
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(check, repos))
    rows = [(str(repo.relative_to(root)), *result) for repo, result in zip(repos, results)]
    rows.sort(key=lambda row: (ORDER.index(row[3]), row[0].lower()))

    now = datetime.now().astimezone()
    page = render(root, rows, now.strftime("%Y-%m-%d %H:%M:%S %Z"))
    if args.output:
        output = args.output.resolve()
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(page, encoding="utf-8", errors="replace")
    else:
        output = save_new(page, now)
    print(output)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
