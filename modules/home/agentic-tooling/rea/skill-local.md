## On this machine

REA is installed with its engines, but its MCP server is not registered, so
that other sessions do not load its tools. This is intended: do not run
`rea setup` or register it. Run its tools from the shell instead:

- One-shot analysis: `rea <command>`. `rea --help` lists the commands,
  `rea <command> --help` the arguments.
- Tools that this skill names but `rea` lacks, and steps that build on each
  other (an open binary, a debugger, Frida, retained Evidence):
  `rea-live <tool> key=value ...`, or `--args '<json>'`. For example
  `rea-live open_binary path=/abs/app`, then
  `rea-live procedure_pseudo_code procedure=main`. `rea-live list` lists
  the tools, `rea-live help <tool>` its arguments.

`rea-live` keeps one server for your session. It ends an hour after the last
call, and unsaved state with it. Pass absolute paths. When a call fails with
only an error code, check its arguments with `rea-live help <tool>`.
