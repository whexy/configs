# shellcheck shell=bash
# Sourced by the lanes that commit to master as the GitHub App.

bot_identity() {
  git config user.name "whexy-bot[bot]"
  git config user.email "315421218+whexy-bot[bot]@users.noreply.github.com"
}

# The Nix store the pipeline keeps between runs (ci/check.sh), if mounted.
warm=/ci-store

# fetch_tool NAME: print the store path of one of this flake's packages, once
# it is in the Pod's store. The warm store already holds what evaluating it
# takes, which the Pod's empty store would download first.
fetch_tool() {
  local out
  if [ -d "$warm" ] &&
    out=$(nix eval --store "$warm" --accept-flake-config --raw ".#$1.outPath") &&
    nix build --store "$warm" --no-link "$out" &&
    nix copy --no-check-sigs --from "$warm" "$out"; then
    echo "$out"
  else
    nix build --accept-flake-config --no-link --print-out-paths ".#$1"
  fi
}

# Print a token of the GitHub App.
app_token() {
  local tool
  tool=$(fetch_tool github-app-token) && "$tool/bin/github-app-token"
}

# The origin URL from before push_master put the App's token into it. A lane
# calls restore_origin from its EXIT trap, so the token leaves the
# workspace's git config, which later steps share, however the lane ends.
ci_origin_url=
restore_origin() {
  if [ -n "$ci_origin_url" ]; then
    git remote set-url origin "$ci_origin_url"
  fi
}

# Ends the lane once every push failed; a lane may redefine it.
push_failed() {
  exit 1
}

# push_master ATTEMPTS [COMMAND...]: push HEAD to master as the GitHub App, up
# to ATTEMPTS times, waiting 10 s, 20 s, ... between them. COMMAND, if given,
# runs before each attempt, outside any condition, so a failure in it ends
# the lane under set -e.
push_master() {
  local attempts=$1 attempt=1 token
  shift
  token=$(app_token)
  ci_origin_url=$(git remote get-url origin)
  git remote set-url origin "https://x-access-token:$token@github.com/whexy/dotfiles.git"
  while :; do
    if [ $# -gt 0 ]; then
      "$@"
    fi
    if git push origin HEAD:master; then
      return 0
    fi
    if [ "$attempt" -ge "$attempts" ]; then
      push_failed "$attempts"
    fi
    sleep $((attempt * 10))
    attempt=$((attempt + 1))
  done
}
