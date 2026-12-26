#!/usr/bin/env bash
# Check HEAD's tree: build every check but the host closures, and evaluate
# every host and standalone home without building it (ci/eval-all.sh), side
# by side within the pod's memory. Building the closures, as `nix flake check`
# would, is too heavy for one CI pod.
#
# ci/check.sh [PART...] checks only those of checks, darwin, nixos and home,
# all four by default; the push pipeline splits them across two Pods, which
# doubles the memory they run in. A tree that passes is recorded in the CI
# cache, for the parts it passed, so it is not checked again.
set -euo pipefail
here=$(dirname "${BASH_SOURCE[0]}")

parts=("$@")
if [ ${#parts[@]} -eq 0 ]; then
  parts=(checks darwin nixos home)
fi
has() {
  [[ " ${parts[*]} " == *" $1 "* ]]
}

# On a push, the inputs the announce step needs, so it evaluates nothing.
record_rollout() {
  local rollout upgraded
  if has checks && [ "${CI_PIPELINE_EVENT:-}" = push ]; then
    rollout=$(nix eval --read-only --raw .#lib.rollout --apply 'r: r.topic + " " + builtins.concatStringsSep "," r.mldsaPublicKeys')
    upgraded=$(nix eval --read-only --raw .#dotfiles-upgraded.outPath)
    printf '%s %s\n' "$rollout" "$upgraded" >"$(git rev-parse --git-dir)/ci-rollout"
  fi
}

marker() {
  nix eval --raw --expr "builtins.toFile \"dotfiles-ci-passed\" \"$1\""
}
tree=$(git rev-parse 'HEAD^{tree}')
full=$(marker "$tree")
passed=$full
if [ $# -gt 0 ]; then
  passed=$(marker "$tree ${parts[*]}")
fi
for recorded in $(printf '%s\n' "$full" "$passed" | sort -u); do
  if nix path-info --store "$CI_CACHE_ENDPOINT/nix" "$recorded" >/dev/null 2>&1; then
    echo "OK - tree $tree already passed"
    record_rollout
    exit 0
  fi
done

# The craft input is private, so Nix fetches it as the GitHub App. The token
# is scoped to that repository: it expires within the hour, and an expired
# token fails every fetch under its scope. Hosts need none, since they
# substitute the input from the CI cache this lane archives it to. Nothing
# above reaches that input, so a run that ends there skips building the tool.
if [ -n "${GITHUB_APP_PRIVATE_KEY:-}" ]; then
  craft_token=$(nix run --accept-flake-config .#github-app-token)
  export NIX_CONFIG="${NIX_CONFIG:-}
access-tokens = github.com/whexy/craft=$craft_token"
  unset craft_token
fi

# shellcheck source=ci/eval-all.sh
. "$here/eval-all.sh"

# The inputs' store paths, which follow from flake.lock without fetching;
# the last path is the flake's own.
archived=$(nix flake archive --dry-run --json .)
own=${archived##*\"path\":\"}
inputs=$(grep -oE '"/nix/store/[^"]+"' <<<"$archived" | tr -d '"' | grep -vxF "${own%%\"*}" | sort -u) || true

keyfile=$(mktemp)
trap 'rm -rf "$eval_log" "$keyfile"' EXIT
printf '%s' "$NIX_CACHE_SIGNING_KEY" | tr -d '[:space:]' >"$keyfile"
store="s3://nix?endpoint=$CI_CACHE_ENDPOINT&compression=zstd&multipart-upload=true&secret-key=$keyfile"

# A check whose output a cache already holds passed when that output was
# built, so only the others are built, and no cached output is downloaded. A check is
# skipped only on a cache's word, so a query that fails builds more. run_jobs
# runs this in a condition, where errexit is off, so each evaluation returns
# its own failure.
build_checks() {
  local system lines caches drv out path rest=() build=()
  local -A cached=()
  system=$(nix eval --raw --impure --expr builtins.currentSystem) || return 1
  # shellcheck disable=SC2016
  lines=$(nix eval --accept-flake-config --no-eval-cache --raw ".#checks.$system" --apply 'cs: builtins.concatStringsSep "\n"
    (map (n: "${cs.${n}.drvPath} ${cs.${n}.outPath}")
      (builtins.filter (n: builtins.match "(nixos|darwin)-.*" n == null) (builtins.attrNames cs)))') || return 1
  # Derivation paths name no flake, so the flake's substituters come along
  # explicitly; t3code-fork's output is in the fork's Cachix.
  caches=$(nix eval --raw --file flake.nix nixConfig --apply 'c: "extra-substituters = "
    + toString c.extra-substituters + "\nextra-trusted-public-keys = " + toString c.extra-trusted-public-keys') || return 1
  NIX_CONFIG="${NIX_CONFIG:-}
$caches"
  export NIX_CONFIG
  # One query per path: given several, `nix path-info` prints nothing as soon
  # as one of them is missing. `echo` writes a line at once, while nix writes
  # the newline apart, which parallel queries would interleave.
  # shellcheck disable=SC2016
  while read -r path; do
    cached[$path]=1
  done < <(cut -d' ' -f2 <<<"$lines" | xargs -P 16 -I{} sh -c \
    'nix path-info --option substitute false --store "$CI_CACHE_ENDPOINT/nix" "$1" >/dev/null 2>&1 && echo "$1"' _ {})
  while read -r drv out; do
    [ -n "${cached[$out]:-}" ] || rest+=("$drv^*")
  done <<<"$lines"
  if [ ${#rest[@]} -gt 0 ]; then
    while read -r path; do
      cached[$path]=1
    done < <(nix build --dry-run "${rest[@]}" 2>&1 | grep -oE '^ +/nix/store/[^ ]+$' | tr -d ' ')
  fi
  while read -r drv out; do
    [ -n "${cached[$out]:-}" ] || build+=("$drv^*")
  done <<<"$lines"
  echo "Checks: $(wc -l <<<"$lines") in total, ${#build[@]} to build"
  if [ ${#build[@]} -gt 0 ]; then
    # The update lane builds packages before it checks, so what builds here
    # is mostly linters and wrappers; four cores keep a larger build near the
    # job's weight, which nothing caps.
    nix build --no-link -L --cores 4 "${build[@]}"
  fi
}

# Upload the .drv files of the configurations just evaluated, so their hosts
# build them without evaluating (packages/dotfiles-upgraded/README.md), and
# record "name drv" lines for the announce step. A host evaluates for itself
# what is not listed there, so a failed upload fails nothing. The closures
# overlap almost entirely, hence one upload for them all.
share_derivations() {
  local label name drv list=() lines=
  while read -r _ label drv; do
    # label is ROOT."NAME".SUFFIX
    name=${label#*\"}
    lines+="${name%%\"*} $drv"$'\n'
    list+=("$drv")
  done < <(grep -h '^OK ' "$eval_log"/*.ok | sort -u)
  [ ${#list[@]} -gt 0 ] || return 0
  if timeout 120 nix copy --quiet --derivation --to "$store" "${list[@]}"; then
    printf '%s' "$lines" >"$(git rev-parse --git-dir)/ci-derivations.${parts[0]}"
  else
    echo "Could not upload the derivations; the hosts will evaluate them"
  fi
}
evaluate_writes=
if [ "${CI_PIPELINE_EVENT:-}" = push ]; then
  evaluate_writes=1
fi

archive=
if has checks; then
  # nix-ci uploads only what it builds, so every Pod would otherwise fetch
  # the flake inputs from GitHub and cache.nixos.org again. Archiving fetches
  # every input first, so it runs only for one the cache lacks.
  # shellcheck disable=SC2086
  if [ -z "$inputs" ] || ! known=$(nix path-info --json --json-format 1 --option substitute false \
    --store "$CI_CACHE_ENDPOINT/nix" $inputs 2>/dev/null) || [[ $known == *'-source":null'* ]]; then
    { timeout 300 nix flake archive --accept-flake-config --to "$store" || echo "Could not upload the flake inputs"; } &
    archive=$!
  fi
  add_job checks 2816 build_checks
fi
add_config_jobs "${parts[@]}"
# Evaluation fetches an input only when it reaches it, and the inputs of
# inputs after those, so NixOS hosts would wait on one after another. Listing
# the hosts has fetched the inputs everything starts from; the rest are
# substituted at once beside the jobs, which wait only for one still on its
# way. One no cache has is left to the evaluation to fetch.
prefetch=
if [ -n "$inputs" ]; then
  # shellcheck disable=SC2086
  nix build --no-link --keep-going $inputs &
  prefetch=$!
fi
if ! run_jobs; then
  echo "Checks or configurations failed" >&2
  exit 1
fi
if [ -n "$prefetch" ]; then
  wait "$prefetch" || true
fi
if [ -n "$archive" ]; then
  wait "$archive"
fi
if [ -n "$evaluate_writes" ]; then
  share_derivations
fi
record_rollout
nix copy --to "$store" "$passed" || echo "Could not record that tree $tree passed"
