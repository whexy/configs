# rex-ai-quota

A Rex block that shows Claude and Codex plan quotas: a bar per quota window,
its reset countdown, and a pace marker. A Lua block plugin draws it; no shell
or PTY runs behind it. The Rex module (`modules/home/terminal/rex.nix`)
declares the plugin on every home with a Rex server, and `shift+cmd+a` runs
the `ai_quota` action, which opens the dashboard beside the focused pane or
closes it. A server without the plugin refuses the block, and the action says
so.

The data and its rules match the status bars: the ai-quota API and provider
colors come from `ai-quota-popup`, and `model.lua` follows its `summary.jq`
(coding windows only, the account with the most headroom, warning at 50% left,
critical at 20%).

The fill is the quota left. The `│` marker is where the fill would be if the
quota were spent evenly across the window, so fill short of it means the
window runs dry before it resets.

## Layout

- `plugin/init.lua` declares the block type; `plugin/action.lua` the action.
- `plugin/lib/aiquota/source.lua` fetches the report, the only I/O.
- `plugin/lib/aiquota/model.lua` builds the view model. Pure Lua.
- `plugin/lib/aiquota/render/tui.lua` draws it in a terminal frame.
- `logos.lua` is generated at build time by `gen-logos.py`.

`tests.lua` runs in the build. Locally, from this folder:

    nix shell nixpkgs#lua5_1 -c lua tests.lua ../ai-quota-popup/fixture.json

To try a change without switching, link `plugin` as `~/.config/rex/ai-quota`
(with `logos.lua` from a build) and run `rex config reload`.

## Rex Lua block API (server 1.1.0-preview.4, API revision 69)

Undocumented upstream. Everything here comes from probing a running server
and reading error messages; re-check it after each Rex upgrade. The
`rex.block_type` and frame sections were last checked on 1.1.0-preview.2.
Showing a
plugin block needs Rex for Mac 1.0.2-preview.1 or later; 1.0.1 shows the
pane as unsupported and never asks the plugin to draw.

### Declaring a plugin

In the server's init.lua (on Linux, `~/.config/rex/init.lua`):

    rex.plugin{ name = "ai-quota", module = "ai-quota" }

- `module` resolves next to init.lua: `NAME.lua`, then `NAME/init.lua`.
  A symlinked folder works.
- Other members: `command` (argv list, for a plugin that is an external
  program instead of Lua), `env` (string map), `settings` (any table; the
  plugin reads it as `rex.settings`).
- The server runs each Lua plugin as its own process
  (`rex __internal lua-plugin --root DIR --file FILE`). `rex config reload`
  restarts it when its files changed and keeps its blocks. `rex config check`
  reports mistakes in the entry.
- `rex.log` output goes to the server log with `plugin=NAME`. On NixOS with
  the login server, that is the system journal (`journalctl | grep plugin=`).
- `require` searches only the config folder (`package.path` is
  `<config>/?.lua;<config>/?/init.lua`). The chunk name is relative to that
  folder (`ai-quota/init.lua`), so a plugin finds its own folder by joining
  the two; see `plugin/init.lua`.

### Globals in a plugin

`rex`: action, after, bind, bindings, block, block_type, call, client, every,
exec, fs, invoke, json, layout, lock, log, mode, modes, on, profile, server,
servers, session, settings, sleep, text, time, time_left, tui, unbind. Plain
`io` works too.

- `rex.exec{argv}` runs a program and waits: `{ ok, code, stdout, stderr }`.
  A string instead of a table is an error.
- `rex.exec.start{argv}` returns a handle with `:wait()` (same result),
  `:kill()` and `.pid`. `:wait()` suspends only the calling callback; it
  cannot be called inside `pcall`, a metamethod or an iterator.
- `rex.time.now()` (float epoch seconds), `rex.time.monotonic()`,
  `rex.time.parse(iso)`, `rex.time.format(t)`.
- `rex.fs`: exists, home_dir, list, mkdir, read, realpath, remove, script_dir,
  stat, symlink, write.
- `rex.text.width`, `rex.text.pad(text, cells)`, `rex.text.truncate(text,
cells)` (no ellipsis), `rex.text.truncate_left`, `rex.text.wrap`, all
  counting terminal cells.
- `rex.every` / `rex.after` make plugin-wide timers that outlive blocks.
  Use the block's own `block:every` / `block:after` instead.

### rex.block_type

    rex.block_type{
      name = "com.whexy.ai-quota.dashboard",  -- required; creator is the prefix
      title = "AI quota",                     -- required
      description = "…",                      -- string
      create = function(block) … end,
      draw = function(block, frame) … end,
      close = function(block) … end,
      keys = { r = function(block) … end },
      on = {}, methods = {}, events = {}, options = {},
    }

- Only callable while the file loads. Unknown fields warn and are ignored.
- The creator is the name minus its last label (`com.whexy.ai-quota`); each
  block type is one flavor of it. `rex block new FLAVOR '{}'` makes one.
- `block` has `id`, `options`, `state` (saved as JSON with the block),
  `cache` (in memory), and methods `redraw`, `set_title`, `close`, `every`,
  `after`. Call them with a colon.
- `draw` runs when a client shows the block and after `block:redraw()`. It
  cannot wait. Timer and key callbacks can.

### rex.tui and the frame

`rex.tui` has three constructors:

- `rex.tui.style{ fg, bg, bold, italic, underline, dim, reverse,
strikethrough, link }`. Colors are names, 0–255, or `"#rrggbb"`;
  `underline` is `true` or `"single"`, `"double"`, `"curly"`, `"dotted"`,
  `"dashed"`. Calling a style on text makes a span: `style("text")`.
- `rex.tui.field{ text }`: a text input.
- `rex.tui.text_view{ text, wrap, line_numbers }`.

`draw` receives a frame (`rex.tui.frame (WxH)`) with `width`, `height` and:

- `frame:print(x, y, ...)`: strings, numbers or spans, 1-based. Escape
  sequences are not passed through (ESC becomes U+FFFD).
- `frame:print_right(y, ...)`, `frame:fill(style?)`, `frame:apply(style)`.
- `frame:cut_top(n)`, `cut_bottom`, `cut_left`, `cut_right`: return two
  frames in screen order (`top, rest` but `rest, bottom`).
- `frame:row(i)`: a one-row frame.
- `frame:list{ items, row = function(item, index) … end, columns = { width |
"auto" | { width } }, selected_style, … }` returns a list with `:scroll`,
  `:at` and `height`.
- `frame:hints{ { key = "r", label = "refresh" } }`.
- `frame:field(field)`, `frame:text_view(view)`.

There is no image call. The changelog mentions images, and the server's
screen layer has kitty-graphics support, but nothing in this release exposes
it to Lua. Pictures can still be shown by the built-in file viewer block
(`com.superlogical.viewer.file`).
