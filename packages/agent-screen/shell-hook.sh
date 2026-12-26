# shellcheck shell=bash
# Runs before every shell command of an agent: once the session has a screen,
# GUI programs find it through DISPLAY. Builtins only, for speed. A DISPLAY that
# is already set stays, and one that a command removed on purpose stays removed.
if [[ -n ${AGENT_SCREEN_KEY:-} && -z ${DISPLAY:-} ]]; then
  _screen_key=$AGENT_SCREEN_KEY
  [[ $_screen_key != codex ]] || _screen_key=${CODEX_THREAD_ID:-}
  _screen_file=${XDG_RUNTIME_DIR:-/run/user/$UID}/agent-screens/by-key/$_screen_key
  if [[ $_screen_key =~ ^[A-Za-z0-9-]{8,64}$ && -r $_screen_file ]] &&
    read -r _screen <"$_screen_file" && [[ ${AGENT_SCREEN_SEEN:-} != "$_screen" ]]; then
    export DISPLAY=$_screen AGENT_SCREEN_SEEN=$_screen
  fi
  unset _screen_key _screen_file _screen
fi
