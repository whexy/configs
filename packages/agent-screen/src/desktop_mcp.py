"""MCP server that lets an agent see and use its private screen: screenshots,
mouse, keyboard, windows, and starting programs.

The screen is created by the first tool that needs it, over one connection to
the agent-screens service that lasts as long as this process. The session's key
ties it to the shell commands of the same agent (shell-hook.sh).

Standard library only and small: every agent session runs one.

Adapted from desktop_mcp.py of T3OS; see LICENSE.t3os.
"""

import base64
import contextlib
import inspect
import json
import os
import re
import socket
import subprocess
import sys
import threading
import time
import uuid
from collections.abc import Callable
from pathlib import Path
from typing import Any, final

RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / "agent-screens"
BUTTONS = {"left": "1", "middle": "2", "right": "3"}
SCROLL = {"up": "4", "down": "5", "left": "6", "right": "7"}

INSTRUCTIONS = """You have a private screen (1440x900) for programs that need one: an Electron
app, a browser your user should see, any GUI. Drive web pages with agent-browser, which needs
the screen only for `--headed`. The first of these tools you call creates it, and it closes with
everything on it when your session ends.

- Before you start a GUI program from the shell, call screen_info and wait for its reply. The
  next shell command has DISPLAY set; if not, set it to the value in the reply. For a program
  that must outlive its shell command, use the launch tool.
- The bar at the bottom of a screenshot names the open windows. The one with a pink line has the
  keyboard. The clock shows whether the picture is fresh. Dotted gray alone means that no program
  is open.
- When a page asks for a login, ask your user to sign in on your screen, never in chat. Give them
  the address from screen_info.
- After a timeout, take a screenshot before you repeat a click: the first one may have worked."""

screen: dict[str, Any] = {}  # n, display, port, and the connection
lock = threading.Lock()  # tools run in parallel and share one screen
mouse_lock = threading.Lock()  # a click during a drag would release the button
notices: list[str] = []  # told to the agent once, with the next result


def session_key() -> str:
    """The key the agent's launcher made. Codex passes its MCP servers only a
    few variables, so read the agent's own environment."""
    if key := os.environ.get("AGENT_SCREEN_KEY"):
        return key
    with contextlib.suppress(OSError):
        for entry in Path(f"/proc/{os.getppid()}/environ").read_bytes().split(b"\0"):
            if entry.startswith(b"AGENT_SCREEN_KEY="):
                return entry.partition(b"=")[2].decode()
    return ""


# One Codex process serves many threads, each with an MCP server of its own, so
# its key is the thread's, which comes with every tool call.
session = {"key": session_key()}


@final
class Image:
    def __init__(self, data: bytes) -> None:
        self.data = data


def service(message: dict[str, object], *, again: bool = True) -> dict[str, Any]:
    """Sends one request on the session's connection. Call with `lock` held."""
    if "connection" not in screen:
        connection = socket.socket(socket.AF_UNIX)
        try:
            connection.connect(str(RUNTIME / "control.sock"))
        except OSError as error:
            connection.close()
            raise RuntimeError(
                f"no answer ({error}). See systemctl --user status agent-screens.socket"
            ) from None
        screen["connection"], screen["stream"] = connection, connection.makefile("rw")
    try:
        screen["stream"].write(json.dumps(message) + "\n")
        screen["stream"].flush()
        line = screen["stream"].readline()
        if not line:
            raise ConnectionError
    except OSError:
        drop()
        if message["op"] != "create" or not again:
            raise RuntimeError("your screen is gone. Call screen_info for a new one.") from None
        return service(message, again=False)
    reply = json.loads(line)
    if "error" in reply:
        raise RuntimeError(reply["error"])
    return reply


def drop() -> None:
    if "connection" in screen:
        with contextlib.suppress(OSError):
            screen["stream"].close()
        screen["connection"].close()
    screen.clear()


def alive() -> bool:
    """Whether the service still holds this connection and the X server runs."""
    try:
        if screen["connection"].recv(1, socket.MSG_PEEK | socket.MSG_DONTWAIT) == b"":
            return False
    except BlockingIOError:
        pass
    except OSError:
        return False
    with socket.socket(socket.AF_UNIX) as probe:
        probe.settimeout(2)
        try:
            probe.connect(f"/tmp/.X11-unix/X{screen['display'][1:]}")
        except OSError:
            return False
    return True


def current() -> dict[str, Any]:
    """The session's screen, created if there is none."""
    with lock:
        lost = "display" in screen and not alive()
        if lost:
            drop()
        if "display" not in screen:
            agent = Path(f"/proc/{os.getppid()}/comm").read_text().strip()
            agent = agent.removeprefix(".").removesuffix("-wrapped")
            label = f"{agent} in {Path.cwd().name or '/'}"
            screen.update(service({"op": "create", "key": session["key"], "label": label}))
            if lost:
                new = f"This is a new screen, DISPLAY={screen['display']}."
                notices.append(f"Your old screen and its programs are gone. {new}")
        return dict(screen)


def told(text: str = "ok") -> str:
    with lock:
        extra = notices[:]
        notices.clear()
    return "\n".join(filter(None, [text, *extra]))


def run(name: str, *args: str, timeout: float = 30) -> bytes:
    """Runs one of this server's own programs on the screen. PATH stays the
    agent's, because the programs it launches get it."""
    environment = {**os.environ, "DISPLAY": current()["display"]}
    command = [str(Path(os.environ["AGENT_SCREEN_TOOLS"]) / name), *args]
    done = subprocess.run(command, env=environment, capture_output=True, timeout=timeout)
    if done.returncode != 0:
        raise RuntimeError(done.stderr.decode(errors="replace").strip() or f"{name} failed")
    return done.stdout


def spawn(argv: list[str]) -> str:
    """Starts a program on the screen as a unit, in the agent's folder and with
    its PATH. Returns the unit's name."""
    n = current()["n"]
    unit = f"agent-screen-{n}-{uuid.uuid4().hex[:8]}.service"
    message = {"op": "run", "argv": argv, "cwd": str(Path.cwd()), "unit": unit}
    with lock:
        service({**message, "path": os.environ.get("PATH")})
    return unit


def app_windows() -> list[str]:
    """The program windows, without the bar, as "id x y width height title"."""
    rows = []
    for window in re.findall(r"0x[0-9a-f]+", run("xprop", "-root", "_NET_CLIENT_LIST").decode()):
        with contextlib.suppress(RuntimeError):  # closed meanwhile
            if b"_DOCK" in run("xprop", "-id", window, "_NET_WM_WINDOW_TYPE"):
                continue
            title = run("xdotool", "getwindowname", window).decode().strip()
            shape = run("xdotool", "getwindowgeometry", "--shell", window).decode()
            g = dict(line.split("=", 1) for line in shape.split())
            rows.append(f"{window} {g['X']} {g['Y']} {g['WIDTH']} {g['HEIGHT']} {title}")
    return rows


Tool = Callable[..., Any]
TOOLS: dict[str, tuple[Tool, dict[str, Any]]] = {}


def tool(function: Tool) -> Tool:
    """Registers a tool. Its docstring is the description and its typed
    parameters are the input schema."""
    types = {int: "integer", float: "number", str: "string"}
    parameters = inspect.signature(function).parameters.values()
    name = function.__name__
    TOOLS[name] = (
        function,
        {
            "name": name,
            "description": inspect.cleandoc(function.__doc__ or ""),
            "inputSchema": {
                "type": "object",
                "properties": {p.name: {"type": types[p.annotation]} for p in parameters},
                "required": [p.name for p in parameters if p.default is inspect.Parameter.empty],
            },
        },
    )
    return function


@tool
def screen_info() -> str:
    """Get your screen's DISPLAY, and the address where your user can watch and
    take over. Call this before you start a GUI program from the shell."""
    s = current()
    host = os.environ.get("AGENT_SCREEN_HOST") or os.uname().nodename
    return told(
        inspect.cleandoc(f"""DISPLAY={s["display"]}
        Your user can watch and take over at vnc://{host}:{s["port"]} from their own devices on
        the tailnet. `agent-screen password`, run in their own terminal, shows the password.""")
    )


@tool
def screenshot(path: str = "") -> Any:
    """Take a screenshot of the whole screen, 1440x900. The other tools use its
    pixel coordinates. With path, also save the PNG there, for example to show
    it to your user."""
    data = run("import", "-window", "root", "png:-")
    if path:
        Path(path).expanduser().write_bytes(data)
    hint = "" if app_windows() else "No program is open on this screen."
    note = told(hint)
    return [Image(data), note] if note else Image(data)


def mouse(x: int, y: int, *args: str) -> str:
    with mouse_lock:
        run("xdotool", "mousemove", str(x), str(y), *args)
    return told()


@tool
def click(x: int, y: int, button: str = "left", count: int = 1) -> str:
    """Click at (x, y). button: left, middle or right. count: 2 for a double
    click."""
    return mouse(x, y, "click", "--repeat", str(count), BUTTONS[button])


@tool
def move(x: int, y: int) -> str:
    """Move the mouse to (x, y) without a click, for example to open a hover
    menu."""
    return mouse(x, y)


@tool
def drag(x1: int, y1: int, x2: int, y2: int) -> str:
    """Drag with the left button from (x1, y1) to (x2, y2)."""
    # The first motion only starts the drag; the second one moves the window.
    middle = (str((x1 + x2) // 2), str((y1 + y2) // 2))
    pause = ("sleep", "0.02")
    return mouse(
        x1,
        y1,
        *("mousedown", "1", *pause, "mousemove", *middle, *pause),
        *("mousemove", str(x2), str(y2), *pause, "mouseup", "1"),
    )


@tool
def scroll(x: int, y: int, direction: str = "down", amount: int = 3) -> str:
    """Scroll at (x, y). direction: up, down, left or right. amount: wheel
    steps."""
    return mouse(x, y, "click", "--repeat", str(amount), SCROLL[direction])


@tool
def type_text(text: str) -> str:
    """Type text into the window that has the keyboard."""
    run("xdotool", "type", "--delay", "12", "--", text, timeout=30 + len(text) / 30)
    return told()


@tool
def key(keys: str) -> str:
    """Press keys, in xdotool's names: "Return", "ctrl+l", "alt+Tab". Several,
    in order: "ctrl+a BackSpace"."""
    run("xdotool", "key", "--", *keys.split())
    return told()


@tool
def windows() -> str:
    """List the open windows: id, x, y, width, height, title."""
    return told("\n".join(app_windows()) or "no windows")


@tool
def open_url(url: str) -> str:
    """Open a URL in a plain Google Chrome on your screen, in a profile that is
    new for this session. Only for a site that refuses `agent-browser --headed`,
    which is otherwise the browser to use."""
    spawn(["agent-screen-browser", url])
    return told("Opening. Wait for the page, then take a screenshot.")


@tool
def launch(command: str) -> str:
    """Start a GUI program on your screen with a bash command, in your working
    directory. It keeps running after this call."""
    unit = spawn([os.environ["AGENT_SCREEN_BASH"], "-c", command])
    return told(f"started. Its output: journalctl --user -u {unit}")


@tool
def wait(seconds: float = 1.0) -> str:
    """Wait, 30 seconds at most, while a page or a program loads."""
    time.sleep(min(seconds, 30))
    return told()


output_lock = threading.Lock()


def send(message: dict[str, Any]) -> None:
    with output_lock:
        sys.stdout.write(json.dumps(message) + "\n")
        sys.stdout.flush()


def content(result: Any) -> list[dict[str, str]]:
    return [
        {"type": "image", "data": base64.b64encode(i.data).decode(), "mimeType": "image/png"}
        if isinstance(i, Image)
        else {"type": "text", "text": str(i)}
        for i in (result if isinstance(result, list) else [result])
    ]


def call(identifier: object, params: dict[str, Any]) -> None:
    thread = (params.get("_meta") or {}).get("threadId")
    if thread and session["key"] in ("", "codex"):
        session["key"] = str(thread)
    result: dict[str, Any]
    try:
        function = TOOLS[params["name"]][0]
        result = {"content": content(function(**(params.get("arguments") or {})))}
    except Exception as error:  # the agent reads it as the tool's result
        text = f"{type(error).__name__}: {error}"
        result = {"content": [{"type": "text", "text": text}], "isError": True}
    send({"jsonrpc": "2.0", "id": identifier, "result": result})


def main() -> None:
    for line in sys.stdin:
        try:
            message = json.loads(line)
        except ValueError:
            continue
        identifier, method = message.get("id"), message.get("method")
        params = message.get("params") or {}
        if identifier is None or method is None:
            continue
        reply: dict[str, Any] = {"jsonrpc": "2.0", "id": identifier}
        match method:
            case "tools/call":
                # In a thread: a wait must not hold up a screenshot.
                threading.Thread(target=call, args=(identifier, params), daemon=True).start()
                continue
            case "initialize":
                reply["result"] = {
                    "protocolVersion": params.get("protocolVersion", "2025-06-18"),
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "desktop", "version": "1"},
                    "instructions": INSTRUCTIONS,
                }
            case "tools/list":
                reply["result"] = {"tools": [schema for _, schema in TOOLS.values()]}
            case "ping":
                reply["result"] = {}
            case _:
                reply["error"] = {"code": -32601, "message": f"no method {method}"}
        send(reply)


if __name__ == "__main__":
    main()
