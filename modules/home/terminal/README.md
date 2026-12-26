# Terminal

Ghostty, tmux and Rex. Only Rex needs more than its options say.

Home Manager supplies the Rex skill wherever `dotfiles.terminal.rex.local`
is true. Leave “Integrate with available agents” off in the app. The skill
reads its guide from the installed CLI and works without session hooks.

Those homes also get `~/.config/rex/init.lua`, which declares the
[AI quota block](../../../packages/rex-ai-quota/README.md) and binds
`shift+cmd+a` to it. The Mac app takes keys and actions from its own server's
file, but each session's server creates the block, so every server declares
the plugin. Activation runs `rex config reload` so a running server picks up
the change. A server older than the installed Rex can reject the file, and
then runs without it until it restarts; the switch prints the error and both
versions.

## Rex remote access

Rex clients reach a host at `https://<MagicDNS name>:7297`, the port they try
for a bare host name (`dotfiles.terminal.rex.tailnet`). Rex for iOS still
asks for an account, so add a host there as `<user>@<MagicDNS name>`.

Rex has no authentication of its own. Who gets a shell, as the primary user,
depends on the server behind the route:

| Host              | Server                                                              | Who gets a shell                                                                     |
| ----------------- | ------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Mac (`gui` cap)   | the Rex app's server, behind Tailscale Serve on its Unix socket     | every device the tailnet ACL lets reach the Mac on 7297                              |
| NixOS (`dev` cap) | Rex's login server                                                  | only the `whexy@github` login                                                        |
| WSL               | the personal server on `127.0.0.1:7297`, served by the Windows node | every device the ACL lets reach `whexygamemaster` on 7297, and every Windows process |
| nas               | root's personal server, behind Tailscale Serve                      | only the `whexy@github` login, as root                                               |
| mars, venus       | the personal server on its own tsnet node, `<host>-rex`, port 443   | every caller the tailnet policy lets reach `tag:tailnet-relay` on 443                |

On mars and venus clients add `https://<host>-rex.at-basking.ts.net`. That
node joins with the [tailnet relay](../tailnet-relay/README.md)'s OAuth client
secret, so it carries the relay's tag. A switch never restarts a running
personal server, since a restart ends every session; it takes a new Rex at its
next start.

There is no public tunnel: without authentication in Rex, one would give
anyone a shell.

### The Macs' host list

Every Mac with the app declares the other homes as Rex hosts in
`~/.config/rex/init.lua`, labelled with their host names, from each home's
`dotfiles.terminal.rex.route`. That is the tailnet route above by default, or
an `ssh://` alias a standalone home sets itself (nas). b3srv0 has no
route on purpose, so no Mac's Rex knows it.

A host added by hand in the app wins over a declared one with the same label
until it is removed in the app.

### T3 Code

T3 Code's "Open in Rex" runs `rex` on the T3 host to create the session, and
the Mac's app opens it from its host list. So every home that runs the
[T3 server](../t3code/README.md) needs a Rex server of its own
(`dotfiles.terminal.rex.local`): the T3 server turns on the personal server
on Linux homes without Rex's login server.
