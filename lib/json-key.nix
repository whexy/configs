# Sets one key of a JSON document its application also writes, and keeps the
# rest. Returns the script's package.
{
  pkgs,
  name,
  document,
  key,
  value,
  mode,
}:
let
  inherit (pkgs) lib;
  jq = lib.getExe pkgs.jq;
  json = lib.escapeShellArg (builtins.toJSON value);
in
pkgs.writeShellScriptBin name ''
  set -eo pipefail
  document=${lib.escapeShellArg document}
  if ${jq} -e --argjson value ${json} '.${key} == $value' "$document" >/dev/null 2>&1; then
    exit 0
  fi
  if [ ! -e "$document" ]; then
    after=$(${jq} -n --argjson value ${json} '{${key}: $value}')
  # -s reads a blank file as no document instead of printing nothing.
  elif ! after=$(${jq} -s --argjson value ${json} '(.[0] // {}) | .${key} = $value' "$document"); then
    echo "${name}: could not update $document; leaving it unchanged" >&2
    exit 0
  fi
  mkdir -p "$(dirname "$document")"
  temporary=$(mktemp "$document.XXXXXX")
  printf '%s\n' "$after" >"$temporary"
  chmod ${mode} "$temporary"
  mv "$temporary" "$document"
''
