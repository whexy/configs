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
#
# Where the pipeline mounts a volume at $warm, the evaluation runs in a Nix
# store kept there, in one parallel process. Without it, or when that fails,
# each configuration is evaluated in the Pod's empty store, several times
# slower. Losing the volume costs one slow run.
set -euo pipefail
here=$(dirname "${BASH_SOURCE[0]}")

warm=/ci-store
at=()
if [ -d "$warm" ]; then
  at=(--store "$warm")
fi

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
    if [ -n "${warm_rollout:-}" ]; then
      echo "$warm_rollout" >"$(git rev-parse --git-dir)/ci-rollout"
      return
    fi
    rollout=$(nix eval "${at[@]}" --read-only --raw .#lib.rollout --apply 'r: r.topic + " " + builtins.concatStringsSep "," r.mldsaPublicKeys')
    upgraded=$(nix eval "${at[@]}" --read-only --raw .#dotfiles-upgraded.outPath)
    printf '%s %s\n' "$rollout" "$upgraded" >"$(git rev-parse --git-dir)/ci-rollout"
  fi
}

marker() {
  nix eval --raw --expr "builtins.toFile \"dotfiles-ci-passed\" \"$1\""
}
tree=$(git rev-parse 'HEAD^{tree}')
# What share_derivations uploaded for a tree. The update and pin lanes check a
# tree before they push it, and the push then checks nothing.
shared=$warm/shared-derivations
full=$(marker "$tree")
passed=$full
if [ $# -gt 0 ]; then
  passed=$(marker "$tree ${parts[*]}")
fi
for recorded in $(printf '%s\n' "$full" "$passed" | sort -u); do
  if nix path-info --store "$CI_CACHE_ENDPOINT/nix" "$recorded" >/dev/null 2>&1; then
    echo "OK - tree $tree already passed"
    record_rollout
    if [ "${CI_PIPELINE_EVENT:-}" = push ]; then
      cat "$shared/$tree".* >"$(git rev-parse --git-dir)/ci-derivations.${parts[0]}" 2>/dev/null ||
        echo "No derivations on record; the hosts will evaluate them"
    fi
    exit 0
  fi
done

# The craft input is private, so Nix fetches it as the GitHub App. The token
# is scoped to that repository: it expires within the hour, and an expired
# token fails every fetch under its scope. Hosts need none, since they
# substitute the input from the CI cache this lane archives it to. Building
# the tool takes a while, so only a run that may fetch an input calls this.
craft_access() {
  local craft_token
  if [ -n "${GITHUB_APP_PRIVATE_KEY:-}" ]; then
    craft_token=$(nix run --accept-flake-config .#github-app-token)
    export NIX_CONFIG="${NIX_CONFIG:-}
access-tokens = github.com/whexy/craft=$craft_token"
  fi
}

# shellcheck source=ci/eval-all.sh
. "$here/eval-all.sh"

# The inputs' store paths, which follow from flake.lock without fetching;
# the last path is the flake's own.
archived=$(nix flake archive --dry-run --json .)
own=${archived##*\"path\":\"}
inputs=$(grep -oE '"/nix/store/[^"]+"' <<<"$archived" | tr -d '"' | grep -vxF "${own%%\"*}" | sort -u) || true

keyfile=$(mktemp)
trap 'rm -rf "$eval_log" "$keyfile"' EXIT
store="s3://nix?endpoint=$CI_CACHE_ENDPOINT&compression=zstd&multipart-upload=true&secret-key=$keyfile"

# Determinate Nix, whose evaluator uses several cores. It only evaluates: the
# stock Nix builds, uploads and signs, and the hosts run that one too. To
# update it, take the path from
#   nix build --print-out-paths github:DeterminateSystems/nix-src/v<version>
# (x86_64-linux), and compare its result for ci/evaluate.nix with stock Nix's.
determinate=/nix/store/sklkhjpizsl93x3jfg387carf70fcqkw-determinate-nix-3.26.0

# evaluate_warm PART...: evaluate PARTs in the warm store. It leaves the "OK"
# lines of the configurations in $eval_log/warm, as evaluate does in
# $eval_log, and the lines build_checks takes in $check_lines.
check_lines=
evaluate_warm() {
  local input missing=() out="$eval_log/warm/$1" ref parts_nix
  mkdir -p "$eval_log/warm"
  nix build --no-link \
    --option extra-substituters "$warm https://install.determinate.systems" \
    --option extra-trusted-public-keys cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM= \
    "$determinate" || return 1
  if [ ! -e "$warm$determinate" ]; then
    nix copy --no-check-sigs --to "$warm" "$determinate" || return 1
  fi

  for input in $inputs; do
    [ -e "$warm$input" ] || missing+=("$input")
  done
  if [ ${#missing[@]} -gt 0 ] || [ -z "$inputs" ]; then
    echo "Fetching ${#missing[@]} flake inputs"
    if [ -z "$inputs" ] || ! nix build --store "$warm" --no-link "${missing[@]}"; then
      craft_access
      nix flake archive --store "$warm" --accept-flake-config . || return 1
    fi
  fi

  ref="git+file://$PWD?shallow=1&rev=$(git rev-parse HEAD)"
  parts_nix=$(printf '"%s" ' "$@")
  # The keys stay out of its environment.
  env -u AWS_ACCESS_KEY_ID -u AWS_SECRET_ACCESS_KEY -u NIX_CACHE_SIGNING_KEY \
    -u GITHUB_APP_ID -u GITHUB_APP_INSTALLATION_ID -u GITHUB_APP_PRIVATE_KEY \
    GC_MAXIMUM_HEAP_SIZE=10G DETSYS_IDS_TELEMETRY=disabled \
    "$determinate/bin/nix" eval --store "$warm" --json --no-eval-cache \
    --extra-experimental-features parallel-eval --eval-cores 12 \
    --expr "($(cat "$here/evaluate.nix")) { ref = \"$ref\"; parts = [ $parts_nix ]; }" \
    >"$out.json" || return 1

  nix eval --impure --raw --expr "with builtins; let c = (fromJSON (readFile $out.json)).configurations; in
    concatStringsSep \"\" (concatMap (kind: map (name: \"OK   \${kind}.\\\"\${name}\\\" \${c.\${kind}.\${name}}\n\")
      (attrNames c.\${kind})) (attrNames c))" >"$out.ok" || return 1
  cat "$out.ok"
  if [[ " $* " == *" checks "* ]]; then
    check_lines=$(nix eval --impure --raw --expr "with builtins;
      concatStringsSep \"\n\" (attrValues (fromJSON (readFile $out.json)).checks)") || return 1
    warm_rollout=$(nix eval --impure --raw --expr "(builtins.fromJSON (builtins.readFile $out.json)).rollout") || return 1
  fi
}

# Building needs a check's .drv closure in the Pod's own store, thousands of
# files that hardly differ between commits. So what the last run copied is
# copied beside the evaluation, and build_checks adds the difference.
last_copied=$warm/last-copied-checks
seeding=
seed_derivations() {
  local drvs
  mapfile -t drvs <"$last_copied" || return 0
  [ ${#drvs[@]} -gt 0 ] || return 0
  nix copy --quiet --derivation --no-check-sigs --from "$warm" "${drvs[@]}" ||
    echo "Could not copy the last run's derivations"
}

# A check whose output a cache already holds passed when that output was
# built, so only the others are built, and no cached output is downloaded. A check is
# skipped only on a cache's word, so a query that fails builds more. run_jobs
# runs this in a condition, where errexit is off, so each evaluation returns
# its own failure.
build_checks() {
  local system lines caches drv out path rest=() build=()
  local -A cached=()
  lines=$check_lines
  if [ -z "$lines" ]; then
    system=$(nix eval --raw --impure --expr builtins.currentSystem) || return 1
    # shellcheck disable=SC2016
    lines=$(nix eval --accept-flake-config --no-eval-cache --raw ".#checks.$system" --apply 'cs: builtins.concatStringsSep "\n"
      (map (n: "${cs.${n}.drvPath} ${cs.${n}.outPath}")
        (builtins.filter (n: builtins.match "(nixos|darwin)-.*" n == null) (builtins.attrNames cs)))') || return 1
  fi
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
    if [ -n "$check_lines" ]; then
      [ -z "$seeding" ] || wait "$seeding" || true
      nix copy --derivation --no-check-sigs --from "$warm" "${rest[@]%^*}" || return 1
      printf '%s\n' "${rest[@]%^*}" >"$last_copied" || true
    fi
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
  done < <(grep -h '^OK ' "$eval_log${evaluated:+/warm}"/*.ok | sort -u)
  [ ${#list[@]} -gt 0 ] || return 0
  if timeout 120 nix copy "${at[@]}" --quiet --derivation --to "$store" "${list[@]}"; then
    printf '%s' "$lines" >"$(git rev-parse --git-dir)/ci-derivations.${parts[0]}"
    if [ -n "$evaluated" ]; then
      mkdir -p "$shared" && printf '%s' "$lines" >"$shared/$tree.${parts[0]}" || true
    fi
  else
    echo "Could not upload the derivations; the hosts will evaluate them"
  fi
}
evaluate_writes=
if [ "${CI_PIPELINE_EVENT:-}" = push ]; then
  evaluate_writes=1
fi

# nix-ci uploads only what it builds, so every Pod would otherwise fetch the
# flake inputs from GitHub and cache.nixos.org again. Archiving fetches every
# input first, so it runs only for one the cache lacks.
archive_inputs() {
  local known
  # shellcheck disable=SC2086
  if [ -z "$inputs" ] || ! known=$(nix path-info --json --json-format 1 --option substitute false \
    --store "$CI_CACHE_ENDPOINT/nix" $inputs 2>/dev/null) || [[ $known == *'-source":null'* ]]; then
    timeout 300 nix flake archive "${at[@]}" --accept-flake-config --to "$store" || echo "Could not upload the flake inputs"
  fi
}

# The NixOS hosts take about half of a Pod's memory, and so does the rest, so
# a run that has both evaluates them in turn.
warm_rollout=
evaluated=
if [ -d "$warm" ]; then
  evaluated=1
  # Kept there too, Nix's cache remembers which paths the CI cache holds, so
  # Nix need not ask about every .drv file it is about to upload. The CI cache
  # drops a path 48 hours after its upload; a host that misses one evaluates
  # for itself.
  export XDG_CACHE_HOME=$warm/cache
  nix_config=${NIX_CONFIG:-}
  export NIX_CONFIG="$nix_config
narinfo-cache-positive-ttl = 43200
narinfo-cache-negative-ttl = 0"
  others=()
  for part in "${parts[@]}"; do
    [ "$part" = nixos ] || others+=("$part")
  done
  if has checks && [ -s "$last_copied" ]; then
    seed_derivations &
    seeding=$!
  fi
  if has nixos; then
    evaluate_warm nixos || evaluated=
  fi
  if [ -n "$evaluated" ] && [ ${#others[@]} -gt 0 ]; then
    evaluate_warm "${others[@]}" || evaluated=
  fi
  if [ -z "$evaluated" ]; then
    echo "The warm evaluation failed; evaluating one by one in the Pod's store"
    # A damaged volume must not break this run too.
    check_lines=
    at=()
    unset XDG_CACHE_HOME
    export NIX_CONFIG=$nix_config
  fi
fi
printf '%s' "$NIX_CACHE_SIGNING_KEY" | tr -d '[:space:]' >"$keyfile"

if [ -n "$evaluated" ]; then
  share_derivations &
  background=($!)
  if has checks; then
    archive_inputs &
    background+=($!)
    if ! build_checks; then
      echo "Checks failed" >&2
      exit 1
    fi
  fi
  wait "${background[@]}"
else
  craft_access
  archive=
  if has checks; then
    archive_inputs &
    archive=$!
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
fi
record_rollout
nix copy --to "$store" "$passed" || echo "Could not record that tree $tree passed"
