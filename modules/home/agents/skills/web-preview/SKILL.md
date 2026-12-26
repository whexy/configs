---
name: web-preview
description: Serve a web UI on localhost and hand Wenxuan a link he can click in T3 Code. Use only when Wenxuan asks for a preview, a link, or a URL to open; not for checking your own UI work.
---

# Web Previews

You almost always run on a different machine from the one Wenxuan is sitting
at. T3 Code bridges that: when he clicks a `localhost` link in your reply, its
desktop and mobile apps carry the connection to this host's loopback. So
**serve on loopback, verify it yourself, then hand him the
`http://localhost:<port>` link.** This works on every host that runs T3 Code,
with or without Tailscale.

**Your browser is not his.** `agent-browser` runs headless on this host, where
he cannot see it. Never write that you opened, showed, or displayed a page for
him. A preview reaches him only as a link he opens.

## 1. Serve on localhost

Start the server on `127.0.0.1` at a free high port (check with `ss -ltnp`, or
`lsof -nP -iTCP -sTCP:LISTEN` on a Mac). Never open a browser: pass `--no-open`
or equivalent. On Linux, run it as its own unit, so it survives a T3 Code
restart:

```sh
systemd-run --user --collect --unit=preview-<port> -d -E PATH \
  -p MemoryMax=4G -p MemorySwapMax=1G -p RuntimeMaxSec=3d -- <server command>
```

On a Mac, run it in the background and keep its PID.

- Do not bind `0.0.0.0` or a tailnet address, and do not add a Tailscale Serve
  route, a public host or a tunnel.
- Never use port 3773, T3 Code's own: its tunnel refuses that port.
- The page keeps a `localhost` origin, so host allowlists and WebSockets need
  no extra setup. The port in his browser can differ when yours is taken on
  his machine: use relative URLs, not a hard-coded `localhost:<port>`.
- A page that calls a second port, such as a separate API server, breaks when
  only the first is forwarded. Proxy the API through the page's own server.

For Typst:

```sh
tinymist preview --no-open --data-plane-host 127.0.0.1:<port> \
  --control-plane-host 127.0.0.1:0 <file>.typ
```

`--control-plane-host 127.0.0.1:0` lets several previews run at once.

## 2. Verify it yourself

```sh
curl -sS -o /dev/null -w '%{http_code}\n' "http://localhost:<port>/"
```

A 200 is not enough when the page renders through JavaScript or a WebSocket:
load it with `agent-browser` (read its skill first).

### Check properly

- **Blank is not success.** Check `agent-browser errors`, `console` and
  `network requests`, especially WebSockets.
- **Cover the states the change touches:** narrow and wide viewports, light
  and dark if the app has both, empty and long content.
- **Look at your own screenshot** (Read the PNG) before reporting. Report
  anything you could not check as unverified.

## 3. Publishable screenshots

For images that go into a README, docs, or anywhere public, read
[screenshots.md](screenshots.md).

## 4. Hand it over

Give him one Markdown link he can click, plus what to look at:

```
[Preview](http://localhost:5173/runs/42) (the new summary bar is at the top)
```

Write it in your reply, not in a code block, where it is not clickable. Say
which process serves it and leave it running until he is done.

If the link does not open for him, ask which client he uses. T3 Code in an
ordinary web browser has no tunnel for links that open in the system browser;
the desktop and mobile apps do.

## 5. Clean up

When he is done or the task ends, unless he asked to keep it: stop every
server you started (`systemctl --user stop preview-<port>`, or `kill <PID>`),
run `agent-browser close`, and delete scratch screenshots that aren't deliverables.
