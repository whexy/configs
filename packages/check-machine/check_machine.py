"""Check whether a machine is ready for coding agents. It changes nothing.

  check-machine              check this machine
  check-machine HOST...      check machines over SSH, in parallel
  check-machine --json ...   the same, as JSON

It exits with 1 when a check fails and 2 when a host cannot be checked.
"""

# The file is also what runs on other hosts: it goes to `python3 -` there, so it
# is one file, uses the standard library alone, and needs no installed copy.
# What a host should have comes from the host's own /etc/check-machine.json.

import argparse
import contextlib
import getpass
import ipaddress
import json
import os
import platform
import pwd
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime
from pathlib import Path

OK, WARN, FAIL, UNKNOWN, SKIP = "ok", "WARN", "FAIL", "unknown", "skipped"
STATUSES = (OK, WARN, FAIL, UNKNOWN, SKIP)
DAY = 86400
WINDOW_DAYS = 30
CONFIG = Path("/etc/check-machine.json")
HOST_NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.@-]*")
SSH_LIMIT = 100
# A cached result older than this means the hourly timer no longer runs.
STALE_AFTER = 6 * 3600


class Unknown(Exception):
    """A check could not find out. The text says why."""


def clean(value: object, limit: int = 400, markup: str = "") -> str:
    """Text of the machine, safe to show an agent or a terminal.

    Names of units, processes and containers can hold anything, so only plain
    characters pass: no escape codes, no line breaks, no markup unless allowed.
    """
    text = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", str(value))
    allowed = re.escape(" .,:;/@%+=()~'_#&*$|-" + markup)
    text = re.sub(rf"[^A-Za-z0-9{allowed}]", "?", re.sub(r"\s+", " ", text)).strip()
    return text if len(text) <= limit else text[: limit - 3] + "..."


def result(
    status: str,
    detail: str = "",
    effect: str = "",
    fix: str = "",
    marks: list[str] | None = None,
) -> dict:
    """One check's outcome.

    `marks` names the single events or things behind it, so that a new one
    counts as news even while the status stays the same.
    """
    return {
        "status": status,
        "detail": detail,
        "effect": effect,
        "fix": fix,
        "marks": marks or [],
    }


# ---------------------------------------------------------------- commands

LIVE: set[subprocess.Popen] = set()


def kill_group(proc: subprocess.Popen) -> None:
    with contextlib.suppress(ProcessLookupError, PermissionError):
        os.killpg(proc.pid, signal.SIGKILL)


def run(cmd: list[str], limit: float = 10, stdin: str | None = None, **options) -> tuple:
    """(exit code, stdout, stderr). Raises Unknown when it cannot run or takes too long."""
    try:
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.DEVNULL if stdin is None else subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            encoding="utf-8",
            errors="replace",
            start_new_session=True,
            **options,
        )
    except OSError as error:
        raise Unknown(f"{Path(cmd[0]).name} does not start: {error.strerror}") from None
    LIVE.add(proc)
    try:
        out, err = proc.communicate(stdin, timeout=limit)
        return proc.returncode, out, err
    except subprocess.TimeoutExpired:
        raise Unknown(f"{Path(cmd[0]).name} gave no answer in {limit:g} s") from None
    finally:
        # Also what the command left running in the background.
        kill_group(proc)
        with contextlib.suppress(subprocess.TimeoutExpired):
            proc.wait(1)
        LIVE.discard(proc)


def lines_of(cmd: list[str], limit: float = 10) -> list[str]:
    code, out, _ = run(cmd, limit)
    if code != 0:
        raise Unknown(f"{Path(cmd[0]).name} failed with exit code {code}")
    return [line for line in out.splitlines() if line.strip()]


def journal(*args: str, limit: float = 30) -> list[dict]:
    """Entries of the system journal, with the time in seconds as `at`."""
    fields = "MESSAGE,_PID,SYSLOG_IDENTIFIER"
    code, out, err = run(
        ["journalctl", "--no-pager", "-o", "json", f"--output-fields={fields}", *args], limit
    )
    if re.search(r"not seeing messages|insufficient permissions", err):
        raise Unknown("this user may not read the system journal")
    # With --grep, no match is exit code 1 and silence.
    if code != 0 and err.strip():
        raise Unknown(f"journalctl failed with exit code {code}")
    entries = []
    for line in out.splitlines():
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        # journald gives a message that is not UTF-8 as a list of bytes.
        message = entry.get("MESSAGE") or ""
        if isinstance(message, list):
            message = bytes(message).decode(errors="replace")
        entry["MESSAGE"] = message
        entry["at"] = int(entry.get("__REALTIME_TIMESTAMP", 0)) / 1e6
        entries.append(entry)
    return entries


def boots() -> list[dict]:
    code, out, _ = run(["journalctl", "--no-pager", "--list-boots", "-o", "json"], 20)
    try:
        found = json.loads(out)
        assert code == 0 and found
        return sorted(found, key=lambda boot: boot["index"])
    except (ValueError, AssertionError, KeyError, TypeError):
        raise Unknown("the journal lists no boots") from None


def read(path: Path | str) -> str:
    try:
        return Path(path).read_text(errors="replace").strip()
    except OSError:
        return ""


def day(at: float) -> str:
    return datetime.fromtimestamp(at).strftime("%b %-d %H:%M")


def span(seconds: float) -> str:
    for size, unit in ((DAY, "day"), (3600, "hour"), (60, "minute")):
        if seconds >= size:
            count = int(seconds // size)
            return f"{count} {unit}{'' if count == 1 else 's'}"
    return "less than a minute"


def size(value: float) -> str:
    return f"{value / 1e9:.0f} GB" if value >= 1e9 else f"{value / 1e6:.0f} MB"


# ------------------------------------------------------------------ checks


class Machine:
    def __init__(self) -> None:
        self.home = Path.home()
        self.user = getpass.getuser()
        self.scratch = Path(tempfile.mkdtemp(prefix="check-machine-"))
        try:
            self.config: dict = json.loads(CONFIG.read_text())
        except (OSError, ValueError):
            # What a host that is not configured yet shows by itself.
            status = Path("/var/lib/dotfiles-upgraded/status.json")
            self.config = {"updateStatus": str(status)} if status.exists() else {}
            with contextlib.suppress(OSError, ValueError, KeyError, TypeError):
                server = json.loads((self.home / ".t3/userdata/server-runtime.json").read_text())
                self.config["t3Port"] = int(server["port"])
        try:
            self.virt = run(["systemd-detect-virt"], 5)[1].strip() or "unknown"
        except Unknown:
            self.virt = "unknown"
        self.container = self.config.get("container", self.virt in ("lxc", "docker", "podman"))

    def expected(self, key: str):
        if key not in self.config:
            raise Unknown(f"{CONFIG} does not say what this host should have")
        return self.config[key]


# id: (title, seconds it may take, function)
CHECKS: dict[str, tuple[str, float, Callable[[Machine], dict]]] = {}


def check(name: str, title: str, limit: float = 20):
    def add(function: Callable[[Machine], dict]) -> Callable[[Machine], dict]:
        CHECKS[name] = (title, limit, function)
        return function

    return add


@check("disk", "disk space")
def check_disk(machine: Machine) -> dict:
    mounted = {line.split()[4] for line in read("/proc/self/mountinfo").splitlines()}
    missing = [path for path in machine.config.get("mounts", []) if path not in mounted]
    if missing:
        return result(
            FAIL,
            "not mounted: " + ", ".join(missing),
            "Programs write into the empty folder below it, on another disk.",
            "Read `systemctl status` of the mount unit, and tell the owner.",
            missing,
        )
    paths = ["/", "/boot", "/nix", "/home", str(machine.home), "/tmp", "/var/lib/docker"]
    paths += [str(machine.home / name) for name in (".t3", ".cache", "Developer", "personal")]
    paths += machine.config.get("mounts", [])
    # df in a process of its own: a dead network mount would hang this one.
    _, out, _ = run(
        ["df", "-B1", "--output=source,size,avail,ipcent,target"]
        + [path for path in dict.fromkeys(paths) if os.path.lexists(path)]
    )
    worst, details, marks, seen = OK, [], [], set()
    for line in out.splitlines()[1:]:
        source, total, free, inodes, target = line.split(None, 4)
        if source in seen or not total.isdigit() or int(total) == 0:
            continue
        seen.add(source)
        # Blocks kept for root count as used, since agents cannot fill them.
        used = 100 - 100 * int(free) / int(total)
        inode_use = int(inodes.rstrip("%")) if inodes.rstrip("%").isdigit() else 0
        status = OK
        if used >= 95 or inode_use >= 95:
            status = FAIL
        elif inode_use >= 85 or (used >= 85 and int(free) < 200e9):
            status = WARN
        if status != OK:
            marks.append(target)
        worst = max(worst, status, key=(OK, WARN, FAIL).index)
        text = f"{target} {used:.0f}% used, {size(int(free))} free"
        details.append(text + (f", {inode_use}% of inodes" if inode_use >= 85 else ""))
    if not details:
        raise Unknown("df lists no disk")
    return result(
        worst,
        "; ".join(details),
        "Builds, downloads and the T3 Code database fail once it is full.",
        "Find the largest folders: `du -xh -d2 ~/.t3/scratch ~/.cache /tmp | sort -h | tail -20`. "
        "Delete what you created; ask the owner about the rest.",
        marks,
    )


@check("memory", "memory kills", 40)
def check_memory(machine: Machine) -> dict:
    since = f"-{WINDOW_DAYS}d"
    host_kills: list[tuple[float, str]] = []
    limit_kills: list[tuple[float, str]] = []
    for entry in journal("-u", "earlyoom", "--since", since, "--grep", "sending SIG.* to process"):
        # The line ends with the command line, which can hold a secret.
        name = re.search(r'to process \d+ uid \d+ "([^"]*)"', entry["MESSAGE"])
        host_kills.append((entry["at"], name[1] if name else "a process"))
    if machine.container:
        # The kernel log is the server's, so only counters show kills here.
        counters = {}
        for file in ("memory.events", "memory.events.local"):
            values = dict(
                line.split() for line in read(f"/sys/fs/cgroup/{file}").splitlines() if line
            )
            if "oom_kill" not in values:
                raise Unknown("the container has no counter of memory kills")
            counters[file] = values
        whole = int(counters["memory.events.local"]["oom"])
        kills = int(counters["memory.events"]["oom_kill"])
        covered = f"since the container started {span(uptime())} ago"
        if whole:
            return result(
                WARN,
                f"the container reached its own memory limit {whole} times {covered}",
                "Processes die with exit code 137, whoever started them.",
                "Give builds a memory limit and fewer jobs.",
                [f"limit-{whole}"],
            )
        return result(OK, f"{kills} kills by the limit of one job or container, {covered}")
    for entry in journal(
        "_TRANSPORT=kernel", "--since", since, "--grep", "out of memory: killed process"
    ):
        name = re.search(r"Killed process \d+ \(([^)]*)\)", entry["MESSAGE"])
        kind = limit_kills if entry["MESSAGE"].startswith("Memory cgroup") else host_kills
        kind.append((entry["at"], name[1] if name else "a process"))
    host_kills.sort()
    note = f"{len(limit_kills)} kills by the limit of one job or container"
    if limit_kills:
        note += f", last {day(max(limit_kills)[0])} ({max(limit_kills)[1]})"
    if not host_kills:
        return result(OK, f"the machine did not run out; {note}, in {journal_span()}")
    recent = ", ".join(f"{name} on {day(at)}" for at, name in host_kills[-3:])
    return result(
        WARN,
        f"the machine ran out {len(host_kills)} times in {journal_span()}: {recent}; {note}",
        "The largest process is killed, whoever started it, with exit code 143 or 137.",
        "Check `free -h` before heavy work, and give each job a memory limit and fewer workers.",
        [f"{at:.0f}" for at, _ in host_kills],
    )


def journal_span() -> str:
    """How much of the window the journal covers."""
    days = (time.time() - boots()[0]["first_entry"] / 1e6) / DAY
    if days >= WINDOW_DAYS:
        return f"{WINDOW_DAYS} days"
    return f"the {days:.0f} days the journal covers"


@check("storage-stalls", "storage stalls", 40)
def check_stalls(machine: Machine) -> dict:
    if machine.container:
        return result(SKIP, "a container does not see the server's kernel log")
    stalls = []
    for entry in journal(
        "_TRANSPORT=kernel", "--since", f"-{WINDOW_DAYS}d", "--grep", "blocked for more than"
    ):
        found = re.search(r"task (.+?):\d+ blocked for more than (\d+) seconds", entry["MESSAGE"])
        if found:
            stalls.append((entry["at"], found[1], int(found[2])))
    if not stalls:
        return result(OK, f"none in {journal_span()}")
    days = sorted({datetime.fromtimestamp(at).strftime("%b %-d") for at, _, _ in stalls})
    _, name, seconds = max(stalls, key=lambda stall: stall[2])
    return result(
        WARN,
        f"tasks waited for the disk on {', '.join(days)}, the longest over {seconds} s ({name})",
        "Commands hang and cannot be killed until the disk answers.",
        "Look for what wrote at that time: `journalctl -k --since <time>`. "
        "Run heavy disk work alone, and tell the owner if it comes back.",
        days,
    )


@check("unclean-stops", "stops without a shutdown", 60)
def check_unclean(machine: Machine) -> dict:
    earliest = time.time() - WINDOW_DAYS * DAY
    past = [boot for boot in boots()[:-1] if boot["last_entry"] / 1e6 > earliest]
    unclean, same_kernel = [], 0
    for boot in past:
        end = boot["last_entry"] / 1e6
        tail = journal("-b", boot["boot_id"], "-n", "80", "_PID=1")
        tail += journal("-b", boot["boot_id"], "-n", "5", "SYSLOG_IDENTIFIER=systemd-journald")
        # Which of these is written last depends on when journald is stopped.
        orderly = r"Journal stopped|Shutting down|Reached target System|Unmounted /|Stopped target"
        if any(end - e["at"] < 120 and re.search(orderly, e["MESSAGE"]) for e in tail):
            continue
        unclean.append(end)
        if not machine.container:
            first = journal("-b", boot["boot_id"], "_TRANSPORT=kernel", "--grep", "^Linux version")
            same_kernel += any(
                f"Linux version {platform.release()} " in e["MESSAGE"] for e in first
            )
    crashes = []
    if not machine.container:
        crashes = saved_crashes()
    if not unclean and not crashes:
        return result(OK, f"none in {journal_span()}, {len(past)} orderly restarts")
    detail = f"{len(unclean)} in {journal_span()}"
    if unclean:
        detail += ": " + ", ".join(day(at) for at in unclean[-4:])
        detail += f"; {same_kernel} with the kernel that runs now"
    if crashes:
        detail += f"; a saved crash of the kernel that runs now: {crashes[-1]}"
    return result(
        FAIL if crashes else WARN,
        detail,
        "The machine crashed, froze or lost power, and everything that ran was lost.",
        "Read what came before: `journalctl -b -1 -e`. Tell the owner; do not change the kernel.",
        [f"{at:.0f}" for at in unclean] + crashes,
    )


def saved_crashes() -> list[str]:
    """Crashes of the running kernel that systemd-pstore saved at a later boot."""
    root = Path("/var/lib/systemd/pstore")
    if not root.exists():
        return []
    if not os.access(root, os.R_OK | os.X_OK):
        raise Unknown(f"this user may not read {root}")
    found = []
    for log in sorted(root.rglob("dmesg.txt")):
        text = read(log)
        if re.search(rf"ainted.* {re.escape(platform.release())} ", text):
            what = re.search(r"(BUG:|Oops:|Kernel panic).*", text)
            found.append(clean(what[0] if what else "unknown error", 90))
    return found


@check("watchdog", "watchdog")
def check_watchdog(machine: Machine) -> dict:
    if not machine.expected("watchdog"):
        return result(SKIP, "this host is not configured to have one")
    names = ("RuntimeWatchdogUSec", "WatchdogDevice", "WatchdogLastPingTimestamp")
    shown = dict(
        line.split("=", 1) for line in lines_of(["systemctl", "show", *[f"-p{n}" for n in names]])
    )
    problems = []
    if shown.get("RuntimeWatchdogUSec") in (None, "", "0", "infinity"):
        problems.append("systemd does not use it")
    elif not shown.get("WatchdogDevice") or not shown.get("WatchdogLastPingTimestamp"):
        problems.append("systemd found no watchdog device")
    if read("/proc/sys/kernel/panic") in ("", "0"):
        problems.append("the kernel does not restart after a panic")
    if problems:
        return result(
            FAIL,
            "; ".join(problems),
            "After a freeze or a crash the machine stays down until somebody restarts it.",
            "Tell the owner. The setting is dotfiles.power.hardwareWatchdog.enable.",
            problems,
        )
    return result(OK, f"restarts the machine {shown['RuntimeWatchdogUSec']} after a freeze")


@check("tailscale", "Tailscale")
def check_tailscale(machine: Machine) -> dict:
    if not machine.config.get("tailscale", True):
        return result(SKIP, "not configured on this host")
    code, out, _ = run(["tailscale", "status", "--json", "--peers=false"])
    lost = "Nobody reaches this machine over the tailnet: no SSH, no T3 Code, no announced updates."
    try:
        status = json.loads(out)
        state, me = status["BackendState"], status.get("Self") or {}
    except (ValueError, KeyError):
        return result(
            FAIL,
            f"tailscaled does not answer (exit code {code})",
            lost,
            "Read `systemctl status tailscaled`, and tell the owner.",
        )
    if state != "Running" or not me.get("Online"):
        what = f"the state is {state}" if state != "Running" else "it is offline"
        return result(FAIL, what, lost, "Tell the owner. A login needs them.")
    if not me.get("KeyExpiry"):
        return result(OK, "online, and its key does not expire")
    expires = datetime.fromisoformat(me["KeyExpiry"])
    left = (expires - datetime.now(UTC)).days
    detail = f"online, key expires in {left} days, on {expires:%Y-%m-%d}"
    if left >= 60:
        return result(OK, detail)
    return result(
        FAIL if left < 7 else WARN,
        detail,
        "After that day " + lost[0].lower() + lost[1:],
        "Ask the owner for a time to renew it. `sudo tailscale up --force-reauth` prints the "
        "command that keeps this machine's settings; run that, and give them the login URL.",
        [f"{expires:%Y-%m-%d}"],
    )


@check("clock", "clock")
def check_clock(machine: Machine) -> dict:
    shown = dict(line.split("=", 1) for line in lines_of(["timedatectl", "show"]) if "=" in line)
    state = shown.get("NTPSynchronized")
    if state == "yes":
        return result(OK, "synchronized" + (" by the server" if machine.container else ""))
    if state != "no":
        raise Unknown("timedatectl does not say whether the clock is synchronized")
    return result(
        WARN,
        "not synchronized",
        "Logins, certificates and builds that compare times can fail.",
        "Read `systemctl status systemd-timesyncd`.",
    )


@check("user-namespaces", "user namespaces")
def check_userns(machine: Machine) -> dict:
    code, _, _ = run(["unshare", "-Ur", "true"])
    if code == 0:
        return result(OK, "browser and bwrap sandboxes can start")
    if machine.container:
        return result(
            SKIP,
            "the server blocks them in this container; only known browser paths are let through",
        )
    return result(
        FAIL,
        "a user cannot create one",
        "The sandboxes of Chromium, Electron, Playwright and bwrap do not start.",
        "Tell the owner. Do not work around it with --no-sandbox.",
    )


# The function below is adapted from T3OS's t3os-doctor
# (https://github.com/pingdotgg/t3os), under this license:
#
# MIT License
#
# Copyright (c) 2026 T3 Tools Inc.
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
def browser_click(cmd: list[str], env: dict[str, str]) -> str:
    """Render two frames and click a button. Returns what went wrong, or nothing.

    Chrome's DevTools pipe is file descriptors 3 and 4 with NUL between
    messages, so no port opens.
    """
    launch = ["sh", "-c", 'exec "$@" 3<&0 4>&1 </dev/null >/dev/null 2>&1', "sh", *cmd]
    browser = subprocess.Popen(
        launch, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, start_new_session=True
    )
    LIVE.add(browser)
    assert browser.stdin and browser.stdout
    deadline = time.monotonic() + 25
    session: dict[str, str] = {}
    pending, number = b"", 0

    def call(method: str, **params) -> dict:
        nonlocal pending, number
        number += 1
        message = {"id": number, "method": method, "params": params, **session}
        browser.stdin.write(json.dumps(message).encode() + b"\0")
        browser.stdin.flush()
        while True:
            while b"\0" not in pending:
                left = deadline - time.monotonic()
                if left <= 0 or not select.select([browser.stdout], [], [], left)[0]:
                    raise TimeoutError(f"no answer to {method}")
                chunk = os.read(browser.stdout.fileno(), 65536)
                if not chunk:
                    raise BrokenPipeError
                pending += chunk
            line, _, pending = pending.partition(b"\0")
            reply = json.loads(line)
            if reply.get("id") == number:
                if "error" in reply:
                    raise RuntimeError(f"{method} failed")
                return reply["result"]

    page = """new Promise(resolve => {
        document.body.innerHTML = '<button style="width:120px;height:60px">Click</button>';
        document.querySelector('button').onclick = e => {
            if (e.isTrusted) document.title = 'clicked';
        };
        requestAnimationFrame(() => requestAnimationFrame(() => resolve(true)));
        setTimeout(() => resolve(false), 5000);
    })"""
    try:
        target = call("Target.createTarget", url="about:blank")["targetId"]
        session = {
            "sessionId": call("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
        }
        if not call("Runtime.evaluate", awaitPromise=True, expression=page)["result"].get("value"):
            return "it drew fewer than two frames in 5 s"
        for event in ("mousePressed", "mouseReleased"):
            call("Input.dispatchMouseEvent", type=event, x=50, y=30, button="left", clickCount=1)
        title = call("Runtime.evaluate", expression="document.title")["result"].get("value")
        return "" if title == "clicked" else "the button did not get the click"
    except BrokenPipeError:
        return "it exited at the start"
    except (OSError, RuntimeError, ValueError, KeyError) as error:
        return str(error) or type(error).__name__
    finally:
        kill_group(browser)
        browser.wait(timeout=5)
        LIVE.discard(browser)


@check("browser", "browser", 40)
def check_browser(machine: Machine) -> dict:
    tools = machine.home / ".t3/tools/chrome-headless-shell"
    found = sorted(tools.glob("*/*/chrome-headless-shell"), key=lambda p: p.stat().st_mtime)
    name = "T3 Code's browser"
    if found:
        program = str(found[-1])
    elif chromium := shutil.which("chromium"):
        name, program = "chromium", chromium
    else:
        return result(
            WARN if machine.config.get("t3Port") else SKIP,
            "no Chromium found",
            "Previews and page checks do not work.",
            "Restart of T3 Code or an update installs it; tell the owner if it stays away.",
        )
    # A home and profile of its own, so no profile of the user is opened.
    home = machine.scratch / "browser"
    home.mkdir()
    keep = ("PATH", "LD_LIBRARY_PATH", "FONTCONFIG_FILE", "LANG", "TZ")
    env = {key: os.environ[key] for key in keep if key in os.environ}
    env |= {"HOME": str(home), "TMPDIR": str(home)}
    flags = ["--no-first-run", "--disable-background-networking", "--password-store=basic"]
    if name == "chromium":
        flags.append("--headless=new")
    problem = browser_click(
        [program, *flags, "--remote-debugging-pipe", f"--user-data-dir={home}/profile"], env
    )
    if not problem:
        return result(OK, f"{name} drew a page and took a click, with its sandbox on")
    return result(
        FAIL,
        f"{name}: {problem}",
        "Previews and page checks do not work.",
        "Start it by hand to read its error, and look it up in the known problems.",
    )


TOOLS = {
    name: ["--version"]
    for name in [
        "git",
        "gh",
        "rg",
        "fd",
        "jq",
        "curl",
        "rsync",
        "bc",
        "sqlite3",
        "python3",
        "uv",
        "node",
        "pnpm",
        "bun",
        "cargo",
        "rustc",
        "gcc",
        "cc",
        "make",
        "docker",
    ]
} | {"go": ["version"], "ffmpeg": ["-version"], "magick": ["-version"], "tmux": ["-V"]}


@check("tools", "tools", 60)
def check_tools(machine: Machine) -> dict:
    # An old cargo proxy would otherwise download its toolchain.
    env = os.environ | {"RUSTUP_AUTO_INSTALL": "0", "COREPACK_ENABLE_NETWORK": "0"}
    folder = machine.scratch / "tools"
    folder.mkdir()
    tools = TOOLS | {agent: ["--version"] for agent in machine.config.get("agents", [])}

    def problem(item: tuple[str, list[str]]) -> str:
        name, args = item
        if not shutil.which(name):
            return f"{name} is missing"
        try:
            code, _, _ = run([name, *args], 25, env=env, cwd=folder)
        except Unknown as error:
            return str(error)
        return f"{name} exits with {code}" if code else ""

    with ThreadPoolExecutor(6) as pool:
        broken = [text for text in pool.map(problem, tools.items()) if text]
    if not broken:
        return result(OK, f"all {len(tools)} start")
    return result(
        WARN,
        "; ".join(broken),
        "Agents work around a missing tool, with a worse result.",
        "Use `nix shell nixpkgs#<package>` for now, and tell the owner which one is missing.",
        broken,
    )


HELLO = {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "initialize",
    "params": {
        "protocolVersion": "2025-06-18",
        "capabilities": {},
        "clientInfo": {"name": "check-machine", "version": "1"},
    },
}


def mcp_local(command: list[str]) -> str:
    """Start the server and list its tools, which opens no browser or device."""
    try:
        server = subprocess.Popen(
            command,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except OSError as error:
        return f"it does not start: {error.strerror}"
    LIVE.add(server)
    assert server.stdin and server.stdout
    deadline, pending = time.monotonic() + 25, b""

    def ask(message: dict) -> dict:
        nonlocal pending
        server.stdin.write(json.dumps(message).encode() + b"\n")
        server.stdin.flush()
        while True:
            line, found, rest = pending.partition(b"\n")
            if found:
                pending = rest
                with contextlib.suppress(ValueError):
                    reply = json.loads(line)
                    if isinstance(reply, dict) and reply.get("id") == message["id"]:
                        return reply
                continue
            left = deadline - time.monotonic()
            if left <= 0 or not select.select([server.stdout], [], [], left)[0]:
                raise TimeoutError
            chunk = os.read(server.stdout.fileno(), 65536)
            if not chunk:
                raise BrokenPipeError
            pending += chunk

    try:
        if "result" not in ask(HELLO):
            return "it refused the connection"
        server.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
        listed = ask({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
        return "" if listed.get("result", {}).get("tools") else "it offers no tools"
    except TimeoutError:
        return "no answer in 25 s"
    except OSError:
        return "it exited at the start"
    finally:
        kill_group(server)
        server.wait(timeout=5)
        LIVE.discard(server)


def mcp_remote(url: str) -> str:
    request = urllib.request.Request(
        url,
        json.dumps(HELLO).encode(),
        {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"},
    )
    try:
        with urllib.request.urlopen(request, timeout=15) as reply:
            # An event stream stays open, so read to the first answer only.
            for _ in range(50):
                line = reply.readline(65536)
                if b'"result"' in line:
                    return ""
                if not line:
                    break
        return "it did not answer as an MCP server"
    except urllib.error.HTTPError as error:
        return f"it answered with HTTP {error.code}"
    except (OSError, ValueError) as error:
        return f"no connection ({type(getattr(error, 'reason', error)).__name__})"


@check("mcp", "MCP servers", 40)
def check_mcp(machine: Machine) -> dict:
    servers = machine.expected("mcpServers")
    if not servers:
        return result(SKIP, "none configured")

    def problem(item: tuple[str, dict]) -> str:
        name, server = item
        url = server.get("url")
        text = mcp_remote(url) if url else mcp_local([server["command"], *server.get("args", [])])
        return f"{name}: {text}" if text else ""

    with ThreadPoolExecutor(max(4, len(servers))) as pool:
        broken = [text for text in pool.map(problem, servers.items()) if text]
    if not broken:
        return result(OK, "answering: " + ", ".join(servers))
    return result(
        WARN,
        "; ".join(broken),
        "Its tools are missing from new sessions.",
        "Start its command by hand to read the error. For a remote one, check its host first.",
        [text.split(":")[0] for text in broken],
    )


@check("t3code", "T3 Code")
def check_t3(machine: Machine) -> dict:
    port = machine.expected("t3Port")
    if not port:
        return result(SKIP, "no server on this host")
    url = f"http://127.0.0.1:{port}/.well-known/t3/environment"
    direct = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with direct.open(url, timeout=8) as reply:
            if json.loads(reply.read(1 << 20)).get("environmentId"):
                return result(OK, f"answers on port {port}")
        problem = "something else answers"
    except (OSError, ValueError, AttributeError):
        problem = "no answer"
    return result(
        FAIL,
        f"{problem} on port {port}",
        "Nobody can open or follow a thread on this machine.",
        "Read `systemctl --user status t3code` and its journal. It comes back within a minute "
        "after an update. Ask the owner before you restart it: that ends every agent's work.",
    )


@check("user-services", "user services")
def check_user_manager(machine: Machine) -> dict:
    code, out, _ = run(["systemctl", "--user", "is-system-running"])
    state = out.strip() or f"no answer, exit code {code}"
    problems = []
    if not Path("/var/lib/systemd/linger", machine.user).exists():
        problems.append("lingering is off")
    if state not in ("running", "degraded", "starting"):
        problems.append(f"the user manager is not running ({state})")
    if not problems:
        return result(OK, "the user manager runs, also with nobody logged in")
    return result(
        FAIL,
        "; ".join(problems),
        "T3 Code and background jobs stop when the last login ends.",
        f"`sudo loginctl enable-linger {machine.user}` until the next switch, and tell the owner.",
        problems,
    )


def units(manager: list[str], *properties: str, state: str = "") -> list[dict[str, str]]:
    listed = ["systemctl", *manager, "list-units", "--no-legend", "--plain", "--full"]
    names = [line.split()[0] for line in lines_of([*listed, *([state] if state else [])])]
    if not state:
        names = [name for name in names if name.endswith(".service")]
    if not names:
        return []
    shown = ["systemctl", *manager, "show", "-pId", "-pDescription"]
    _, out, _ = run([*shown, *[f"-p{name}" for name in properties], "--", *names])
    blocks = [block for block in out.split("\n\n") if block.strip()]
    return [dict(row.split("=", 1) for row in b.splitlines() if "=" in row) for b in blocks]


@check("old-jobs", "forgotten jobs")
def check_old_jobs(machine: Machine) -> dict:
    old = []
    for unit in units(["--user"], "Transient", "ActiveEnterTimestampMonotonic", "MemoryCurrent"):
        started = int(unit.get("ActiveEnterTimestampMonotonic") or 0) / 1e6
        age = time.monotonic() - started
        if unit.get("Transient") == "yes" and started and age > 3 * DAY:
            memory = unit.get("MemoryCurrent", "")
            used = f", {size(int(memory))}" if memory.isdigit() else ""
            old.append((unit["Id"], f"{unit['Id']} ({span(age)}{used})"))
    if not old:
        return result(OK, "no job or preview is older than 3 days")
    return result(
        WARN,
        ", ".join(text for _, text in old),
        "Forgotten jobs and previews keep memory and ports.",
        "Ask the owner whether each is still needed, then `systemctl --user stop <name>`.",
        [name for name, _ in old],
    )


@check("failed-units", "failed units")
def check_failed(machine: Machine) -> dict:
    failed = []
    for manager, label in (([], ""), (["--user"], " (user)")):
        failed += [unit["Id"] + label for unit in units(manager, state="--state=failed")]
    if not failed:
        return result(OK, "none")
    return result(
        WARN,
        ", ".join(failed),
        "What they do is not done.",
        "Read `systemctl status <name>`, with --user for user units. "
        "`reset-failed <name>` clears a job that nobody needs.",
        failed,
    )


@check("git-leftovers", "leftovers of git", 60)
def check_git(machine: Machine) -> dict:
    skip = ["node_modules", ".cache", ".venv", "target", ".direnv", ".cargo", ".rustup"]
    prune: list[str] = []
    for name in skip:
        prune += ["-name", name, "-o"]
    prune += ["-path", "*/objects/[0-9a-f][0-9a-f]"]
    # A fetch that still runs has a fresh one.
    wanted = ["-name", "tmp_pack_*", "-mtime", "+0", "-printf", "%s %h\n"]
    # The exit code also reports a folder that vanished during the search.
    _, out, _ = run(
        ["find", str(machine.home), "-xdev", "(", *prune, ")", "-prune", "-o", *wanted], 50
    )
    files = [line.split(" ", 1) for line in out.splitlines() if " " in line]
    total = sum(int(bytes_) for bytes_, _ in files)
    if total < 1e9:
        return result(OK, f"{size(total)} of unfinished downloads" if files else "none")
    folder = clean(max(files, key=lambda file: int(file[0]))[1].replace(str(machine.home), "~"))
    return result(
        WARN,
        f"{len(files)} unfinished downloads take {size(total)}, the largest in {folder}",
        "They use disk space, and nothing removes them.",
        f"If no git process runs there: `rm {folder}/tmp_pack_*`.",
        [folder],
    )


@check("ports", "open ports")
def check_ports(machine: Machine) -> dict:
    code, chain, _ = run(["sudo", "-n", "nft", "list", "chain", "inet", "nixos-fw", "input-allow"])
    if code != 0:
        if run(["sudo", "-n", "true"])[0] != 0:
            raise Unknown("reading the firewall needs sudo without a password")
        return result(
            FAIL,
            "the firewall is off",
            "Everyone on the networks of this machine reaches what an agent starts.",
            "Read `systemctl status nftables`, and tell the owner.",
        )
    _, opened, _ = run(["sudo", "-n", "nft", "list", "set", "inet", "nixos-fw", "temp-ports"])
    tcp: set[str] = set()
    for line in chain.splitlines():
        rule = re.match(r"\s*tcp dport (?:\{([^}]*)\}|(\S+)) accept", line)
        if rule:
            tcp |= {port.strip() for port in (rule[1] or rule[2]).split(",")}
    added = {f"{port}" for port in re.findall(r"tcp \. (\d+)", opened)}
    declared = machine.config.get("tcpPorts")
    if declared is not None:
        added |= tcp - {str(port) for port in declared}
    # With this chain, the firewall covers what containers publish too.
    guarded, _, _ = run(
        ["sudo", "-n", "nft", "list", "chain", "inet", "nixos-fw", "published-ports"]
    )
    published = [] if guarded == 0 else docker_ports()
    addresses = json.loads("\n".join(lines_of(["ip", "-j", "addr"])))
    public = any(
        ipaddress.ip_address(address["local"]).is_global
        for link in addresses
        for address in link.get("addr_info", [])
    )
    reach = "the internet" if public else "the local network"
    detail = f"{reach} reaches TCP {', '.join(sorted(tcp | added, key=port_order)) or 'nothing'}"
    if published:
        detail += "; container ports past the firewall: " + ", ".join(published)
    if added or (public and published):
        return result(
            WARN,
            detail,
            f"More of this machine is open to {reach} than its configuration says.",
            "Publish container ports on 127.0.0.1. `sudo nixos-firewall-tool reset` closes ports "
            "that were opened by hand. Ask the owner first if it is not your work.",
            sorted(added) + published,
        )
    return result(OK, detail)


def port_order(port: str) -> int:
    return int(re.match(r"\d*", port)[0] or 0)


def docker_ports() -> list[str]:
    """Ports that containers publish on every address.

    The Docker socket would start a stopped Docker, and with it each container
    that has a restart policy.
    """
    try:
        if not shutil.which("docker") or run(["systemctl", "is-active", "docker.service"])[0] != 0:
            return []
        rows = lines_of(["docker", "ps", "--format", "{{.Names}}\t{{.Ports}}"])
    except Unknown:
        return ["not known, Docker does not answer"]
    ports = set()
    for row in rows:
        name, _, text = row.partition("\t")
        found = re.findall(r"(?:0\.0\.0\.0|\[?::\]?):([\d-]+)->", text)
        ports |= {f"{port} ({name})" for port in found}
    return sorted(ports)


@check("updates", "updates")
def check_updates(machine: Machine) -> dict:
    path = machine.expected("updateStatus")
    if not path:
        return result(SKIP, "this host does not update itself")
    try:
        status = json.loads(Path(path).read_text())
        phase, tip = status["phase"], str(status.get("tipSha"))[:7]
        quiet = time.time() - datetime.fromisoformat(status["updatedAt"]).timestamp()
    except (OSError, ValueError, KeyError, TypeError):
        raise Unknown(f"{path} cannot be read") from None
    behind = "The machine stays on its old configuration, without later fixes."
    if phase == "switching":
        return result(OK, f"switching to {tip} now")
    if quiet > 900:
        return result(
            FAIL,
            f"the updater has been silent for {span(quiet)}",
            behind,
            "Read `systemctl status dotfiles-upgraded`, and tell the owner.",
        )
    problems = {
        "retrying": (WARN, "the switch to {} failed and is tried again"),
        "check-failed": (WARN, "GitHub does not answer about {}"),
        "ci-failed": (WARN, "CI rejected {}"),
        "ci-timed-out": (WARN, "CI gave no result for {}"),
        "switch-failed": (FAIL, "the switch to {} failed"),
    }
    if phase not in problems:
        return result(OK, {"up-to-date": "up to date", "awaiting-ci": "waiting for CI"}[phase])
    level, text = problems[phase]
    return result(
        level,
        text.format(tip),
        behind,
        "Read `journalctl -u dotfiles-upgraded -e`. The next commit on master is tried by itself.",
        [f"{phase}-{tip}"],
    )


def check_extra(command: list[str]) -> Callable[[Machine], dict]:
    """A check another module declares: a command that prints one result as JSON."""

    def function(_: Machine) -> dict:
        _, out, _ = run(command, 40)
        try:
            found = valid(json.loads(out))
        except ValueError:
            found = None
        if not found:
            raise Unknown("its command printed no result")
        return found

    return function


# --------------------------------------------------------------- the machine


def uptime() -> float:
    return float(read("/proc/uptime").split()[0])


def facts(machine: Machine) -> dict:
    """What the machine is, one value per line of the report."""
    system = dict(
        line.split("=", 1) for line in read("/etc/os-release").splitlines() if "=" in line
    )
    found = {"system": system.get("PRETTY_NAME", "unknown").strip('"')}

    commit = "unknown"
    with contextlib.suppress(OSError, ValueError, KeyError, TypeError):
        status = json.loads(Path(machine.config["updateStatus"]).read_text())
        commit = f"{status['lastSuccessSha'][:10]}, switched "
        switched = datetime.fromisoformat(status["lastSuccessAt"]).timestamp()
        commit += f"{day(switched)}, updater: {status['phase']}"
        activated = Path("/nix/var/nix/profiles/system").lstat().st_mtime
        if activated > switched + 120:
            commit = f"unknown: switched by hand on {day(activated)}, after {commit[:10]}"
    found["commit"] = commit

    dmi = Path("/sys/class/dmi/id")
    model = f"{read(dmi / 'sys_vendor')} {read(dmi / 'product_name')}".strip()
    kind = {"none": "physical machine", "unknown": "unknown kind"}.get(
        machine.virt, f"{machine.virt} {'container' if machine.container else 'virtual machine'}"
    )
    memory = {
        line.split(":")[0]: int(line.split()[1]) * 1024
        for line in read("/proc/meminfo").splitlines()
    }
    found["hardware"] = (
        f"{kind}, {'on ' if machine.virt != 'none' else ''}{model or 'unknown model'}, "
        f"{os.process_cpu_count()} CPUs, {size(memory['MemTotal'])} memory, "
        f"{size(memory['MemAvailable'])} free"
    )
    found["running"] = f"for {span(uptime())}, kernel {platform.release()}"

    if machine.container:
        found["restart"] = "not needed: the kernel is the server's"
    else:
        try:
            files = ("kernel", "kernel-modules")
            booted, current = (
                [str(Path(f"/run/{name}-system", file).readlink()) for file in files]
                for name in ("booted", "current")
            )
            version = re.search(r"linux-([\d.]+)", current[0])
            found["restart"] = (
                "not needed"
                if booted == current
                else f"pending: kernel {version[1] if version else 'unknown'} is installed; "
                "the owner decides when"
            )
        except OSError:
            found["restart"] = "unknown"
    return found


# --------------------------------------------------------------------- run


def valid(found: object) -> dict | None:
    """A result with its text cleaned, or None when it is not one."""
    if not isinstance(found, dict) or found.get("status") not in STATUSES:
        return None
    marks = found.get("marks")
    return result(
        found["status"],
        clean(found.get("detail", "")),
        clean(found.get("effect", "")),
        clean(found.get("fix", ""), markup="`<>"),
        [clean(mark, 100) for mark in marks] if isinstance(marks, list) else [],
    )


def examine() -> dict:
    """Run every check at once. None can stop, delay or hide another."""
    # A user service, cron and plain SSH may start without these.
    profile = f"/etc/profiles/per-user/{getpass.getuser()}/bin"
    path = os.environ.get("PATH", "").split(":")
    path += [profile, "/run/wrappers/bin", "/run/current-system/sw/bin", "/usr/bin", "/bin"]
    os.environ["PATH"] = ":".join(dict.fromkeys(filter(None, path)))
    os.environ.setdefault("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    os.environ["LC_ALL"] = "C.UTF-8"

    machine = Machine()
    checks = dict(CHECKS)
    for name, extra in machine.config.get("extraChecks", {}).items():
        checks[name] = (extra["title"], 45, check_extra(extra["command"]))
    results: dict[str, dict] = {}

    def one(name: str, function: Callable[[Machine], dict]) -> None:
        try:
            found = valid(function(machine)) or result(UNKNOWN, "the check gave no result")
            if found["status"] in (OK, SKIP, UNKNOWN):
                found |= {"effect": "", "fix": "", "marks": []}
        except Unknown as error:
            found = result(UNKNOWN, clean(error))
        except Exception as error:
            found = result(UNKNOWN, f"the check itself failed with {type(error).__name__}")
        results[name] = found

    start = time.monotonic()
    threads = {}
    for name, (_, _, function) in checks.items():
        threads[name] = threading.Thread(target=one, args=(name, function), daemon=True)
        threads[name].start()
    report = {}
    for name, (title, limit, _) in checks.items():
        threads[name].join(max(0, start + limit - time.monotonic()))
        late = result(UNKNOWN, f"no result in {limit:g} s")
        report[name] = {"title": title, **results.get(name, late)}
    try:
        about = {key: clean(value) for key, value in facts(machine).items()}
    except Exception as error:
        about = {"system": f"unknown ({type(error).__name__})"}
    shutil.rmtree(machine.scratch, ignore_errors=True)
    return {
        "host": clean(platform.node(), 60),
        "time": int(time.time()),
        "facts": about,
        "checks": report,
    }


def examine_over_ssh(host: str, source: str) -> dict:
    def lost(reason: str) -> dict:
        return {"host": host, "error": reason}

    ssh = ["ssh", "-T", "-oBatchMode=yes", "-oConnectTimeout=10", "--", host]
    try:
        code, out, err = run([*ssh, "python3 -I - --json"], SSH_LIMIT, source)
    except Unknown as error:
        return lost(str(error))
    try:
        # A login shell can print something before the report.
        report = json.loads(out[out.index('{"hosts"') :])["hosts"][0]
        checks = {}
        for name, found in report["checks"].items():
            good = valid(found) or result(UNKNOWN, "the host sent no result")
            checks[clean(name, 40)] = {"title": clean(found.get("title", name), 60), **good}
        return {
            "host": host,
            "time": int(report["time"]),
            "facts": {clean(k, 20): clean(v) for k, v in report["facts"].items()},
            "checks": checks,
        }
    except (ValueError, KeyError, IndexError, TypeError, AttributeError):
        last = err.strip().splitlines()[-1:] or [f"exit code {code}"]
        return lost(f"no report: {clean(last[0], 160)}")


# ------------------------------------------------------------------ output


def problems_of(report: dict) -> list[str]:
    return [n for n, found in report.get("checks", {}).items() if found["status"] in (WARN, FAIL)]


def show(report: dict, brief: bool) -> None:
    print(f"\n{report['host']}")
    if "error" in report:
        print(f"  {'unknown':8} {report['error']}")
        return
    for key, value in report["facts"].items():
        print(f"  {key:8} {value}")
    print()
    for name, found in report["checks"].items():
        if brief and found["status"] in (OK, SKIP):
            continue
        print(f"  {found['status']:8} {name:16} {found['detail']}")
        for key in ("effect", "fix"):
            if found[key]:
                print(f"  {'':8} {'':16} {key}: {found[key]}")
    if brief:
        good = sum(found["status"] in (OK, SKIP) for found in report["checks"].values())
        print(f"  {good} other checks found nothing wrong")


def show_next(reports: list[dict]) -> None:
    states = {found["status"] for r in reports for found in r.get("checks", {}).values()}
    if any("error" in report for report in reports):
        states.add(UNKNOWN)
    print()
    if states & {WARN, FAIL}:
        print(
            "Next: tell the owner what is wrong. A fix that deletes data, restarts something or "
            "changes the configuration needs their yes."
        )
        known = json.loads(read(CONFIG) or "{}").get("knownProblems")
        if known:
            print(f"Known problems and their fixes: {known}")
    elif UNKNOWN in states:
        print(
            "Next: nothing is known to be wrong, but the checks marked unknown could not find out."
        )
    else:
        print("Next: nothing to do.")


# ------------------------------------------------- the line at session start


def cache() -> Path:
    # Not $HOME: a session may run with another one, and would find no report.
    return Path(pwd.getpwuid(os.getuid()).pw_dir, ".cache/check-machine")


def load(name: str) -> dict:
    try:
        found = json.loads((cache() / name).read_text())
        return found if isinstance(found, dict) else {}
    except (OSError, ValueError):
        return {}


def store(name: str, content: dict) -> None:
    cache().mkdir(parents=True, exist_ok=True)
    part = cache() / f".{name}.{os.getpid()}"
    part.write_text(json.dumps(content))
    part.replace(cache() / name)


def save(report: dict) -> None:
    """Keep the report for the sessions, and forget what was told but is over.

    An unknown result says nothing about whether the problem is over.
    """
    store("report.json", report)
    told = load("told.json")
    over = [n for n in told if report["checks"].get(n, {}).get("status") in (OK, SKIP)]
    if over:
        store("told.json", {name: value for name, value in told.items() if name not in over})


def news(report: dict, told: dict) -> list[str]:
    """The problems that are new, worse, or have a new event since the owner was told."""
    found = []
    for name in problems_of(report):
        now, then = report["checks"][name], told.get(name)
        if (
            not isinstance(then, dict)
            or (now["status"] == FAIL and then.get("status") != FAIL)
            or set(now["marks"]) - set(then.get("marks", []))
        ):
            found.append(name)
    return found


def notice() -> str:
    report, told = load("report.json"), load("told.json")
    if time.time() - report.get("time", 0) > STALE_AFTER:
        # Shortly after a start the timer has yet to run.
        if uptime() < STALE_AFTER or "stale" in told:
            return ""
        what = "This machine is no longer checked: the user unit check-machine.timer does not run."
    else:
        new = news(report, told)
        if not new:
            return ""
        # Titles only: details hold names that any process can choose.
        titles = ", ".join(clean(report["checks"][name]["title"], 40) for name in new)
        what = f"This machine has new problems: {titles}."
    return (
        f"{what} Run `check-machine` for details, tell the owner in one line, then run "
        "`check-machine --told` and go on with your task. If you cannot run commands, ignore this."
    )


def remember_told() -> None:
    report = load("report.json")
    told = {
        name: {key: report["checks"][name][key] for key in ("status", "marks")}
        for name in problems_of(report)
    }
    if time.time() - report.get("time", 0) > STALE_AFTER:
        told["stale"] = {"status": WARN, "marks": []}
    store("told.json", told)


# -------------------------------------------------------------------- main


def main() -> int:
    about = argparse.RawDescriptionHelpFormatter
    parser = argparse.ArgumentParser("check-machine", description=__doc__, formatter_class=about)
    parser.add_argument("hosts", nargs="*", metavar="HOST", help="a host SSH knows")
    parser.add_argument("--json", action="store_true", help="print JSON")
    parser.add_argument(
        "--told", action="store_true", help="the owner knows; new sessions stay silent about it"
    )
    # For the timer and the harnesses' session hooks.
    parser.add_argument("--save", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--notice", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()

    if args.notice:
        # A session starts whatever is wrong here.
        with contextlib.suppress(Exception):
            line = notice()
            if line:
                print(line)
        return 0
    if args.told:
        remember_told()
        print("New sessions stay silent about these until something changes.")
        return 0
    if platform.system() != "Linux":
        parser.exit(2, "check-machine: only Linux hosts can be checked\n")
    if bad := [host for host in args.hosts if not HOST_NAME.fullmatch(host)]:
        parser.error(f"not a host name: {clean(bad[0], 60)}")

    if args.hosts:
        source = Path(__file__).read_text()

        def one(host: str) -> dict:
            here = host in ("local", platform.node())
            return examine() if here else examine_over_ssh(host, source)

        with ThreadPoolExecutor(len(args.hosts)) as pool:
            reports = list(pool.map(one, args.hosts))
    else:
        reports = [examine()]

    if args.save:
        save(reports[0])
    elif args.json:
        print(json.dumps({"hosts": reports}))
    else:
        for report in reports:
            show(report, brief=len(reports) > 1)
        show_next(reports)
    if any("error" in report for report in reports):
        return 2
    failed = any(f["status"] == FAIL for r in reports for f in r.get("checks", {}).values())
    return 1 if failed and not args.save else 0


if __name__ == "__main__":
    code = main()
    sys.stdout.flush()
    # What a check that took too long left behind. Not earlier: the reports of
    # other hosts may still be on their way.
    for proc in list(LIVE):
        kill_group(proc)
    # A thread stuck in a check must not keep the program alive.
    os._exit(code)
