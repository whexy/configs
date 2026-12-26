# rea-live: REA's tools that keep state between calls, without its MCP server
# in every session. The first call starts a server for this agent session.
# An hour without a call ends it, and with it an open binary or debugger.
case "${1:-}" in
"")
  echo "usage: rea-live TOOL [key=value ...] [--args JSON]"
  echo "       rea-live help TOOL     its arguments"
  echo "       rea-live list          all tools"
  exit 2
  ;;
esac

# Sessions must not share an open binary, so each has its own configuration,
# which is what mcporter tells servers apart by.
session=${T3CODE_THREAD_ID:-${CLAUDE_CODE_SESSION_ID:-${CODEX_THREAD_ID:-$PWD}}}
dir=${XDG_CACHE_HOME:-$HOME/.cache}/rea-live/$(printf %s "$session" | sha256sum | cut -c1-16)
mkdir -p "$dir"
# The daemon has the environment of whoever called it first, so the screen
# has to come from here.
jq -n --arg rea "$REA_LIVE_SERVER" --arg display "${DISPLAY:-}" '{
  mcpServers: {rea: {
    command: $rea, args: ["mcp"], env: {DISPLAY: $display},
    lifecycle: {mode: "keep-alive", idleTimeoutMs: 3600000}
  }}, imports: []
}' >"$dir/new.$$"
mv "$dir/new.$$" "$dir/mcporter.json"

run() { exec mcporter --config "$dir/mcporter.json" "$@"; }
case "$1" in
list) run list rea --brief ;;
help) run list "rea.${2:?which tool?}" --schema ;;
*)
  tool=${1//-/_}
  shift
  # Ghidra needs minutes for a large binary; mcporter gives up after one.
  run call "rea.$tool" "$@" --timeout 1800000
  ;;
esac
