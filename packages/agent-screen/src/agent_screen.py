"""Agent screens: a private X display for each agent session, with its own
pointer, keyboard, window manager and browser profile.

  agent-screen list       the live screens: address, display and owner
  agent-screen password   the VNC password, on a terminal only
  agent-screen hold       create a screen and keep it until Enter
  agent-screen check      open and close a screen, for check-machine
  agent-screen menu       the desktop's menu, for openbox
  agent-screen serve      the service; systemd starts it when it is needed

The desktop tools of a session hold one connection to the service, and the
screen lives as long as that connection. The service keeps systemd's socket and
exits when no screen is left, so an update never closes a live screen and the
next session gets the new version.

Adapted from t3os-space of T3OS; see LICENSE.t3os.
"""

import contextlib
import json
import os
import re
import shutil
import signal
import socket
import socketserver
import struct
import subprocess
import sys
import threading
import time
from html import escape
from pathlib import Path
from typing import Any, final, override

RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / "agent-screens"
SOCKET = RUNTIME / "control.sock"
BY_KEY = RUNTIME / "by-key"
PASSWORD = RUNTIME / "vnc-password"
PROFILES = Path.home() / ".cache/agent-screens"
X_SOCKETS = Path("/tmp/.X11-unix")
SUDO = "/run/wrappers/bin/sudo"
MAX = 40
IDLE_SECONDS = 15


def display(n: int) -> str:
    # Above the numbers xvfb-run and other X servers take.
    return f":{200 + n}"


def port(n: int) -> int:
    return 5910 + n


def x_socket(n: int) -> Path:
    return X_SOCKETS / f"X{200 + n}"


def program(name: str) -> str:
    """The absolute path: a unit does not get this process's PATH."""
    path = shutil.which(name)
    if path is None:
        raise RuntimeError(f"{name} is not installed")
    return path


def answers(path: Path) -> bool:
    """Whether a server listens there. A killed X server leaves its file."""
    with socket.socket(socket.AF_UNIX) as probe:
        probe.settimeout(2)
        try:
            probe.connect(str(path))
        except OSError:
            return False
    return True


def served_ports() -> set[int]:
    """The ports of screens that the tailnet reaches."""
    try:
        status = subprocess.run(
            ["tailscale", "serve", "status", "--json"], capture_output=True, text=True, timeout=5
        ).stdout
    except (FileNotFoundError, subprocess.TimeoutExpired):
        return set()
    ports = map(int, json.loads(status or "{}").get("TCP", {}))
    return {p for p in ports if port(1) <= p <= port(MAX)}


def tailscale_serve(*args: str) -> str:
    """Changes what the tailnet reaches, and returns the error if it could not."""
    # A screen works without anyone watching, so Tailscale must not hold it up.
    # While any entry on the machine serves a Unix socket, as Rex's does,
    # tailscaled takes changes from root alone.
    try:
        done = subprocess.run(
            [SUDO, "-n", program("tailscale"), "serve", *args],
            capture_output=True,
            text=True,
            timeout=5,
        )
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        return str(error)
    return done.stderr.strip() if done.returncode else ""


def start_unit(
    n: int,
    argv: list[str],
    *,
    cwd: str | None = None,
    unit: str | None = None,
    path: str | None = None,
    restart: bool = False,
) -> None:
    """Starts argv on screen n's display, inside its slice."""
    subprocess.run(
        [
            "systemd-run",
            "--user",
            "--quiet",
            "--collect",
            "--expand-environment=no",
            f"--slice=agent-screen-{n}.slice",
            "--property=OOMScoreAdjust=400",
            f"--setenv=DISPLAY={display(n)}",
            *(["--property=Restart=on-failure", "--property=RestartSec=1"] if restart else []),
            *([f"--setenv=PATH={path}"] if path else []),
            *([f"--working-directory={cwd}"] if cwd else []),
            *([f"--unit={unit}"] if unit else []),
            "--",
            *argv,
        ],
        check=True,
        capture_output=True,
        text=True,
    )


def render_node() -> list[str]:
    """Xvnc's option for rendering on the GPU. NVIDIA's own driver cannot share
    its buffers with Xvnc, so such a card is left out."""
    for node in sorted(Path("/dev/dri").glob("renderD*")):
        driver = Path(f"/sys/class/drm/{node.name}/device/driver").resolve().name
        if driver != "nvidia" and os.access(node, os.R_OK | os.W_OK):
            return ["-rendernode", str(node)]
    return []


def process_stat(pid: int) -> tuple[int, str]:
    """pid's parent and start time."""
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    return int(fields[1]), fields[19]


def ancestors(pid: int) -> set[int]:
    found: set[int] = set()
    with contextlib.suppress(OSError):
        while pid > 1 and pid not in found:
            found.add(pid)
            pid = process_stat(pid)[0]
    return found


def ticks() -> int:
    """Now, on the clock of the start times in /proc."""
    return int(time.clock_gettime(time.CLOCK_BOOTTIME) * os.sysconf("SC_CLK_TCK"))


def on_display(n: int, key: str, spare: set[int], since: int) -> dict[int, str]:
    """This user's processes on screen n that its slice does not hold, which are
    those the agent started from its own shell: pid -> start time.

    A shell loop that keeps restarting such a program is included too, found as
    a parent that carries the session's key. `spare` is the agent and what
    started it. What is older than `since`, when the screen was made, belongs to
    an agent that lost an earlier screen of this number."""
    want = {f"DISPLAY={display(n)}".encode(), f"DISPLAY={display(n)}.0".encode()}
    mark = {f"AGENT_SCREEN_KEY={key}".encode(), f"CODEX_THREAD_ID={key}".encode()} if key else set()
    environments: dict[int, set[bytes]] = {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit() or int(entry.name) == os.getpid():
            continue
        with contextlib.suppress(OSError):  # gone, or not readable
            if entry.stat().st_uid == os.getuid():
                environments[int(entry.name)] = set((entry / "environ").read_bytes().split(b"\0"))
    found: dict[int, str] = {}
    for pid, environment in environments.items():
        if want.isdisjoint(environment) or pid in spare:
            continue
        with contextlib.suppress(OSError):
            if f"/agent-screen-{n}.slice/" in Path(f"/proc/{pid}/cgroup").read_text():
                continue
            parent, started = process_stat(pid)
            if int(started) < since:
                continue
            found[pid] = started
            while parent not in spare and not mark.isdisjoint(environments.get(parent, set())):
                grandparent, found[parent] = process_stat(parent)
                parent = grandparent
    return found


def signal_if_same(pid: int, started: str, sig: int) -> None:
    """Signals pid only while it is the process that started at `started`. The
    pidfd pins the process, so a reused number never gets the signal."""
    with contextlib.suppress(OSError):
        fd = os.pidfd_open(pid)
        try:
            if process_stat(pid)[1] == started:
                signal.pidfd_send_signal(fd, sig)
        finally:
            os.close(fd)


def sweep(n: int, key: str, spare: set[int], since: int) -> None:
    """Stops what the agent's shell started on screen n, before its number can
    go to another session. Asks for 3 seconds, then kills."""
    deadline = time.monotonic() + 3
    asked: dict[int, str] = {}
    while running := on_display(n, key, spare, since):
        for pid, started in running.items():
            if asked.get(pid) != started:
                signal_if_same(pid, started, signal.SIGTERM)
        asked |= running
        if time.monotonic() > deadline:
            for _ in range(2):
                for pid, started in on_display(n, key, spare, since).items():
                    signal_if_same(pid, started, signal.SIGKILL)
                time.sleep(0.1)
            return
        time.sleep(0.1)


def clean(n: int) -> None:
    """Removes everything of screen n but what the agent's shell started."""
    subprocess.run(["systemctl", "--user", "stop", f"agent-screen-{n}.slice"], capture_output=True)
    if port(n) in served_ports():
        tailscale_serve(f"--tcp={port(n)}", "off")
    shutil.rmtree(PROFILES / str(n), ignore_errors=True)
    x_socket(n).unlink(missing_ok=True)


@final
class Screens:
    def __init__(self) -> None:
        self.live: dict[int, str] = {}  # n -> label
        self.keys: dict[int, str] = {}  # n -> session key
        self.since: dict[int, int] = {}  # n -> when it was made
        self.lock = threading.Lock()

    def create(self, label: str, key: str, spare: set[int]) -> int:
        with self.lock:
            n = next(
                (n for n in range(1, MAX + 1) if n not in self.live and not x_socket(n).exists()),
                None,
            )
            if n is None:
                raise RuntimeError(f"all {MAX} screens are in use")
            self.live[n] = label
            self.since[n] = ticks()
        try:
            self.start(n, label, key)
        except BaseException:
            self.destroy(n, spare)
            raise
        return n

    def start(self, n: int, label: str, key: str) -> None:
        if not PASSWORD.exists():
            raise RuntimeError(
                "the VNC password is missing; see journalctl --user -u agent-screens"
            )
        server = f"agent-screen-{n}-x.service"
        start_unit(
            n,
            [
                program("Xvnc"),
                display(n),
                *("-geometry", "1440x900", "-depth", "24", "-localhost", "-AlwaysShared"),
                *("-rfbport", str(port(n)), "-SecurityTypes", "VncAuth"),
                *("-PasswordFile", str(PASSWORD)),
                *("-desktop", f"{os.uname().nodename} {n}: {label}"),
                *render_node(),
            ],
            unit=server,
        )
        deadline = time.monotonic() + 15
        while not answers(x_socket(n)):
            if time.monotonic() > deadline:
                raise RuntimeError(f"the X server did not start; see journalctl --user -u {server}")
            time.sleep(0.05)
        look = os.environ["AGENT_SCREEN_LOOK"]
        path = os.environ["PATH"]  # for the menu's programs
        openbox = [program("openbox"), "--config-file", f"{look}/openbox.xml"]
        start_unit(n, openbox, path=path, restart=True)
        start_unit(n, [f"{look}/panel"], path=path, restart=True)
        if error := tailscale_serve("--bg", f"--tcp={port(n)}", f"tcp://localhost:{port(n)}"):
            print(f"nobody can watch screen {n}: {error}", file=sys.stderr, flush=True)
        if re.fullmatch(r"[A-Za-z0-9-]{8,64}", key):
            self.keys[n] = key
            BY_KEY.mkdir(mode=0o700, exist_ok=True)
            fresh = BY_KEY / f".{key}"
            fresh.write_text(display(n) + "\n")
            fresh.replace(BY_KEY / key)

    def destroy(self, n: int, spare: set[int]) -> None:
        key = self.keys.pop(n, "")
        # A newer screen of the same session keeps the file.
        if key and key not in self.keys.values():
            (BY_KEY / key).unlink(missing_ok=True)
        sweep(n, key, spare, self.since[n])
        clean(n)
        with self.lock:
            self.live.pop(n, None)


SCREENS = Screens()


@final
class Session(socketserver.StreamRequestHandler):
    """One connection per agent session. Its screen goes with the connection."""

    @override
    def handle(self) -> None:
        n: int | None = None
        credentials = self.request.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
        spare = ancestors(struct.unpack("3i", credentials)[0])
        try:
            for line in self.rfile:
                try:
                    message = json.loads(line)
                    match message["op"]:
                        case "create" if n is None:
                            n = SCREENS.create(
                                message.get("label", "agent"), message.get("key", ""), spare
                            )
                            reply = {"n": n, "display": display(n), "port": port(n)}
                        case "run" if n is not None:
                            start_unit(
                                n,
                                message["argv"],
                                cwd=message.get("cwd"),
                                unit=message.get("unit"),
                                path=message.get("path"),
                            )
                            reply = {"ok": True}
                        case "list":
                            reply = {"screens": sorted(SCREENS.live.items())}
                        case op:
                            reply = {"error": f"bad request {op}"}
                except subprocess.CalledProcessError as error:
                    reply = {"error": error.stderr.strip() or str(error)}
                except Exception as error:  # the caller gets it, and the session goes on
                    reply = {"error": str(error)}
                self.wfile.write((json.dumps(reply) + "\n").encode())
        except ConnectionError:
            pass
        finally:
            if n is not None:
                SCREENS.destroy(n, spare)


@final
class Service(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True

    def __init__(self) -> None:
        super().__init__(str(SOCKET), Session, bind_and_activate=False)
        self.socket.close()
        self.socket = socket.socket(fileno=3)  # systemd's
        self.sessions = 0
        self.count = threading.Lock()
        self.idle_since = time.monotonic()

    @override
    def process_request(self, request: Any, client_address: Any) -> None:
        with self.count:
            self.sessions += 1
        super().process_request(request, client_address)

    @override
    def process_request_thread(self, request: Any, client_address: Any) -> None:
        try:
            super().process_request_thread(request, client_address)
        finally:
            with self.count:
                self.sessions -= 1
                self.idle_since = time.monotonic()

    @override
    def service_actions(self) -> None:
        # In the thread that accepts, so no session can start in between. A
        # connection still waiting in the socket starts the service again.
        with self.count:
            if self.sessions == 0 and time.monotonic() - self.idle_since > IDLE_SECONDS:
                sys.exit(0)


def write_password() -> None:
    source = Path(os.environ["AGENT_SCREEN_PASSWORD_FILE"])
    try:
        plain = source.read_bytes().strip()
    except OSError as error:
        print(f"no VNC password: {error}", file=sys.stderr, flush=True)
        return
    hidden = subprocess.run(["vncpasswd", "-f"], input=plain, capture_output=True, check=True)
    PASSWORD.touch(mode=0o600)
    PASSWORD.write_bytes(hidden.stdout)


def remove_leftovers() -> None:
    """Clears the screens of a service that was killed: nobody holds them.

    Their agents may live on, so nothing that their shells started is stopped.
    A program that was on such a screen ends with its X server."""
    left: set[int] = set()
    for path in BY_KEY.glob("*"):
        if found := re.fullmatch(r":2(\d\d)", path.read_text().strip()):
            left.add(int(found[1]))
        path.unlink()
    units = subprocess.run(
        ["systemctl", "--user", "list-units", "--plain", "--no-legend", "agent-screen-*.slice"],
        capture_output=True,
        text=True,
    ).stdout
    left |= {int(n) for n in re.findall(r"agent-screen-(\d+)\.slice", units)}
    left |= {p - port(0) for p in served_ports()}
    for n in left:
        clean(n)


def serve() -> None:
    write_password()
    remove_leftovers()
    Service().serve_forever()


def connect() -> socket.socket:
    connection = socket.socket(socket.AF_UNIX)
    connection.connect(str(SOCKET))
    return connection


def request(connection: socket.socket, message: dict[str, object]) -> dict[str, Any]:
    connection.sendall((json.dumps(message) + "\n").encode())
    return json.loads(connection.makefile().readline())


def live() -> list[tuple[int, str]]:
    with connect() as connection:
        return request(connection, {"op": "list"})["screens"]


def address(n: int) -> str:
    return f"vnc://{os.environ.get('AGENT_SCREEN_HOST') or os.uname().nodename}:{port(n)}"


def menu() -> str:
    def item(label: str, *argv: str) -> str:
        command = escape(" ".join(argv))
        action = f'<action name="Execute"><command>{command}</command></action>'
        return f'<item label="{escape(label)}">{action}</item>'

    try:
        screens = [
            item(
                f"{n}  {label}",
                program("vncviewer"),
                "-ViewOnly",
                *("-PasswordFile", str(PASSWORD), f"localhost::{port(n)}"),
            )
            for n, label in live()
            if display(n) != os.environ.get("DISPLAY")
        ]
    except OSError:
        screens = []
    return "\n".join(
        [
            "<openbox_pipe_menu>",
            item("Browser", "agent-screen-browser"),
            item("Terminal", program("xterm")),
            '<separator label="Watch another screen"/>',
            *(screens or ['<item label="None right now"/>']),
            "</openbox_pipe_menu>",
        ]
    )


def check() -> dict[str, str]:
    watchable = False
    try:
        with connect() as connection:
            connection.settimeout(30)
            reply = request(connection, {"op": "create", "label": "health check"})
            watchable = reply.get("port") in served_ports()
        problem = reply.get("error", "")
    except (OSError, ValueError) as error:
        problem = f"the service does not answer ({error})"
    if not problem and not watchable:
        return {
            "status": "WARN",
            "detail": "a new screen opened, but its port is not open to the tailnet",
            "effect": "The owner cannot watch or take over an agent's screen.",
            "fix": "Read `journalctl --user -u agent-screens -n 50` and `tailscale serve status`.",
        }
    if not problem:
        return {"status": "ok", "detail": "a new screen opened, and the tailnet reaches it"}
    return {
        "status": "FAIL",
        "detail": problem,
        "effect": "Agents cannot see or use graphical programs.",
        "fix": "Read `journalctl --user -u agent-screens -n 50`, and tell the owner.",
    }


def main() -> None:
    match sys.argv[1:]:
        case ["serve"]:
            serve()
        case ["list"]:
            for n, label in live():
                print(f"{address(n)}\t{display(n)}\t{label}")
        case ["password"]:
            if not sys.stdout.isatty():
                sys.exit("Run this in your own terminal: the password is not for agents or logs.")
            print(Path(os.environ["AGENT_SCREEN_PASSWORD_FILE"]).read_text().strip())
        case ["hold"]:
            with connect() as connection:
                print(request(connection, {"op": "create", "label": "manual"}))
                input("Press Enter to close the screen. ")
        case ["check"]:
            print(json.dumps(check()))
        case ["menu"]:
            print(menu())
        case _:
            sys.exit((__doc__ or "").split("\n\n")[1])


if __name__ == "__main__":
    main()
