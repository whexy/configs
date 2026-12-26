---
name: agent-browser
description: Your own browser, the agent-browser CLI - load a page, click, fill, read the DOM, console and network, take screenshots. Use to see or debug a page you wrote, and for browser tasks on sites that need none of Wenxuan's logins. Not for errands in his accounts.
---

# agent-browser

A Google Chrome of your own, headless unless you ask for a window. Wenxuan
cannot see the headless one, so never write that you showed him a page in it.

Before your first command, read the guide that matches the installed version:

```sh
agent-browser skills get core
```

What differs here from that guide:

- **Session:** already set to your own, so leave out `--session`. Subagents
  share yours: give each one that browses at the same time `--session <name>`.
- **Install:** Nix installs the CLI and Chrome. Never run
  `agent-browser install`, `upgrade` or `npx agent-browser`.
- **Screenshots:** take them whenever you judge how a page looks, and Read the
  PNG. Set the size first: `agent-browser set viewport 1440 860 2` (the last
  number is the pixel density). The first `screenshot --full` after a launch can
  come out as repeated tiles: take it again.
- **Logins:** it holds none. Do not import them from another browser.

Check a page:

```sh
agent-browser open http://localhost:5173/
agent-browser snapshot -i
agent-browser errors && agent-browser console
agent-browser network requests
agent-browser set media dark
agent-browser screenshot /tmp/page.png
agent-browser close
```

Always `close` when you are done. A headless one also closes after 20 idle
minutes; one with a window does not.

## With a window

When Wenxuan should watch, take over or sign in, open it on your private
screen, on machines that have the `desktop` tools:

1. Call `screen_info` and wait for its reply. Give him the address in it.
2. `agent-browser --headed open <url>`. If a headless one is open, close it
   first.
3. Keep using `agent-browser` for every step. Use the `desktop` tools only for
   what lies outside the page, such as a system dialog.

A project's own Playwright tests keep using Playwright. Do not write new
Playwright scripts for a check that this CLI can do.
