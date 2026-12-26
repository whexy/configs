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

**Your browser is not his.** The firefox-devtools and Playwright browsers run
headless on this host. He cannot see them. Use them only to check pages
yourself. Never write that you opened, showed, or displayed a page for him, or
that it is "open in Firefox". A preview reaches him only as a link he opens.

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
load it in a browser.

### Pick the browser tool

| Need                                                        | Tool                                       |
| ----------------------------------------------------------- | ------------------------------------------ |
| Load a page, click, read the DOM, console, network          | firefox-devtools MCP tools (work headless) |
| Scripted or high-resolution captures, many states, cropping | Playwright with a Nix-built Chromium       |

The T3 Code `preview_*` tools drive the T3 server's own headless browser. When
`preview_open` fails with "No preview automation host is available", the
browser may still be starting: call `preview_status`, then `preview_open` once
more, and fall back to firefox-devtools.

**firefox-devtools:**

- If every call fails with "Process ... unexpectedly closed with status 0",
  call `close_firefox_session`, then retry.
- `screenshot_page` returns the image inline. To save a file, `saveTo` must
  be `true` (writes to `~/.firefox-devtools-mcp/output/`), an absolute path
  inside that directory, or a path relative to the server's working directory.
- `take_snapshot` filters by relevance and can return an almost empty tree.
  Use `includeAll: true`, or read what you need with `evaluate_script`.
- Set the viewport with `set_viewport_size` before judging layout.

**Playwright:** on NixOS hosts, the browser a project's own Playwright downloads
(`npx playwright install chromium`) runs as it is, so its tests need no
`executablePath`. Skip `install-deps`, which needs apt. For a capture outside such
a project, use Chromium from nixpkgs with `playwright-core`:

```sh
export CHROMIUM=$(nix build nixpkgs#chromium --no-link --print-out-paths)/bin/chromium
```

```js
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
const page = await browser.newPage({
  viewport: { width: 1440, height: 860 },
  deviceScaleFactor: 2,
});
```

Make locators specific (role or text plus context): a generic text locator
often matches several elements and fails strict mode.

### Check properly

- **Blank is not success.** Check console errors (`list_console_messages`
  with `level: "error"`) and failed requests (`list_network_requests`),
  especially WebSockets.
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
server and browser you started (`systemctl --user stop preview-<port>`, or
`kill <PID>`), and delete scratch screenshots that aren't deliverables.
