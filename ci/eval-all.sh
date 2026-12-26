#!/usr/bin/env bash
# Evaluate every configuration a host can switch to: each NixOS and Darwin
# system and each standalone home. Auto-upgrade switches hosts to any commit
# CI passes, so a configuration left out here could break unnoticed.
#
# Blueprint publishes standalone homes for every system, and the hosts do not
# say which one their machine is, so homes are evaluated for x86_64-linux.
#
# ci/eval-all.sh [KIND...] evaluates only those of darwin, nixos and home.
#
# Sourced, it only defines the scheduler and the configuration jobs, so
# ci/check.sh can run its own job beside them.
set -euo pipefail

# Each job reserves a weight, the peak memory in MiB its processes may reach,
# and starts only while the weights of the running jobs fit the budget, so
# their sum stays within it whatever order they finish in. Nix's heap is
# capped at what the weight leaves after the memory Nix holds outside it
# (measured at under 384 MiB plus an eighth of the heap), so a job that
# outgrows its weight fails with "out of memory" instead of the CI pod being
# killed.
job_names=()
job_weights=()
job_commands=()

# add_job NAME WEIGHT COMMAND...
add_job() {
  local name=$1 weight=$2
  shift 2
  job_names+=("$name")
  job_weights+=("$weight")
  job_commands+=("$(printf '%q ' "$@")")
}

# The cgroup this shell runs in: the CI pod's, or a systemd scope's.
own_cgroup() {
  local line
  while read -r line; do
    if [[ $line == 0::* ]]; then
      echo "/sys/fs/cgroup${line#0::}"
    fi
  done </proc/self/cgroup
}

# The tightest memory limit above this shell, or else the memory available,
# less what the shell, the nix clients and the page cache need beside the jobs.
memory_budget() {
  local dir limit best key value _
  while read -r key value _; do
    if [ "$key" = MemAvailable: ]; then
      best=$((value * 1024))
    fi
  done </proc/meminfo
  dir=$(own_cgroup)
  while [[ $dir == /sys/fs/cgroup* ]]; do
    limit=$(cat "$dir/memory.max" 2>/dev/null || echo max)
    if [ "$limit" != max ] && [ "$limit" -lt "$best" ]; then
      best=$limit
    fi
    dir=$(dirname "$dir")
  done
  echo $((best / 1048576 - 1024))
}

run_jobs() {
  local budget=${EVAL_MEMORY:-$(memory_budget)} cpus used=0 i pid failed=0 peak
  local -A running=()
  local pending=("${!job_names[@]}") rest
  if ! [[ $budget =~ ^[0-9]+$ ]]; then
    echo "No memory budget: '$budget'" >&2
    return 1
  fi
  cpus=$(nproc)
  echo "Running ${#pending[@]} jobs in $budget MiB"
  # The cgroup's own peak counts the page cache, which unpacking the inputs
  # fills; what the weights bound is the processes' anonymous memory.
  sample_anon "$(own_cgroup)/memory.stat" "$eval_log/anon" &
  local sampler=$!
  while [ ${#pending[@]} -gt 0 ] || [ ${#running[@]} -gt 0 ]; do
    rest=()
    for i in "${pending[@]}"; do
      if [ ${#running[@]} -eq 0 ] ||
        { [ $((used + job_weights[i])) -le "$budget" ] && [ ${#running[@]} -lt "$cpus" ]; }; then
        if [ "${job_weights[i]}" -gt "$budget" ]; then
          echo "warning: ${job_names[i]} reserves ${job_weights[i]} MiB, more than the budget; running it alone" >&2
        fi
        (
          export GC_MAXIMUM_HEAP_SIZE="$(((job_weights[i] - 384) * 8 / 9))M"
          eval "${job_commands[i]}"
        ) &
        running[$!]=$i
        used=$((used + job_weights[i]))
      else
        rest+=("$i")
      fi
    done
    pending=("${rest[@]}")
    if [ ${#running[@]} -gt 0 ]; then
      wait -n -p pid "${!running[@]}" || failed=$((failed + 1))
      used=$((used - job_weights[running[$pid]]))
      unset "running[$pid]"
    fi
  done
  kill "$sampler" 2>/dev/null || true
  if [ -s "$eval_log/anon" ]; then
    echo "Peak memory of the jobs: $(($(cat "$eval_log/anon") / 1048576)) MiB"
  fi
  return "$failed"
}

# sample_anon STAT OUT: the most anonymous memory STAT reports, written to OUT
# each second.
sample_anon() {
  local key value most=0
  [ -r "$1" ] || return 0
  while :; do
    while read -r key value; do
      if [ "$key" = anon ] && [ "$value" -gt "$most" ]; then
        most=$value
        echo "$most" >"$2"
      fi
    done <"$1"
    sleep 1
  done
}

eval_log=$(mktemp -d)
trap 'rm -rf "$eval_log"' EXIT

# evaluate ROOT SUFFIX NAME...: the derivation of ROOT.NAME.SUFFIX for each
# NAME, in one process. Read-only unless evaluate_writes is set, so Nix writes
# no .drv files that nothing here uses.
evaluate() {
  local root=$1 suffix=$2 names out name status=0 mode=(--read-only)
  if [ -n "${evaluate_writes:-}" ]; then
    mode=()
  fi
  shift 2
  names=$(printf '"%s" ' "$@")
  out="$eval_log/$root.$1"
  if nix eval --accept-flake-config "${mode[@]}" --no-eval-cache --raw --show-trace ".#$root" --apply \
    "cs: builtins.concatStringsSep \"\\n\" (map (n: \"OK   $root.\\\"\${n}\\\".$suffix \${cs.\${n}.$suffix.drvPath}\") [ $names ])" \
    >"$out.ok" 2>"$out.err"; then
    cat "$out.ok"
    echo
  elif [ $# -gt 1 ]; then
    # Find which of them fail. One at a time they take far longer, so a
    # weight they outgrew together is worth fixing even when each passes.
    if grep -q 'out of memory' "$out.err"; then
      echo "warning: $root $* outgrew their weight in ci/eval-all.sh together; evaluating them one by one" >&2
    fi
    for name in "$@"; do
      evaluate "$root" "$suffix" "$name" || status=1
    done
    return "$status"
  else
    cat "$out.err" >&2
    if grep -q 'out of memory' "$out.err"; then
      echo "FAIL $root.\"$1\".$suffix: it outgrew its weight in ci/eval-all.sh"
    else
      echo "FAIL $root.\"$1\".$suffix"
    fi
    return 1
  fi
}

names() {
  nix eval --raw ".#$1" --apply 'c: builtins.concatStringsSep " " (builtins.attrNames c)'
}

# Peak memory of each evaluation in MiB, about a fifth above what was
# measured. Darwin hosts read every other home for their Rex host list, so
# they evaluate in one process, which shares that work; three of them peaked
# at 7010 MiB.
nixos_weight=2304
home_weight=1792
darwin_weight=5632
darwin_extra_weight=1408

# The command that evaluates the Darwin systems; ci/check.sh also shares them.
darwin_job=evaluate

# add_config_jobs [KIND...]: the jobs for darwin, nixos and home
# configurations, all three by default.
add_config_jobs() {
  local kinds=("$@") list name darwin=()
  if [ ${#kinds[@]} -eq 0 ]; then
    kinds=(darwin nixos home)
  fi

  if [[ " ${kinds[*]} " == *" darwin "* ]]; then
    list=$(names darwinConfigurations)
    read -ra darwin <<<"$list"
    if [ ${#darwin[@]} -gt 0 ]; then
      add_job darwin $((darwin_weight + (${#darwin[@]} - 1) * darwin_extra_weight)) \
        "$darwin_job" darwinConfigurations system "${darwin[@]}"
    fi
  fi

  if [[ " ${kinds[*]} " == *" nixos "* ]]; then
    list=$(names nixosConfigurations)
    for name in $list; do
      add_job "$name" "$nixos_weight" evaluate nixosConfigurations config.system.build.toplevel "$name"
    done
  fi

  if [[ " ${kinds[*]} " == *" home "* ]]; then
    list=$(names legacyPackages.x86_64-linux.homeConfigurations)
    for name in $list; do
      add_job "$name" "$home_weight" evaluate legacyPackages.x86_64-linux.homeConfigurations activationPackage "$name"
    done
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  for kind in "$@"; do
    case $kind in
    darwin | nixos | home) ;;
    *)
      echo "Unknown kind '$kind': expected darwin, nixos or home" >&2
      exit 2
      ;;
    esac
  done
  add_config_jobs "$@"
  if run_jobs; then
    echo "OK - every ${*:-configuration} evaluates"
  else
    echo "Some configurations do not evaluate" >&2
    exit 1
  fi
fi
