# dotfiles-switch-derivation DRV COMMAND...: switch to the configuration CI
# evaluated as DRV, or run COMMAND, a full rebuild, when DRV cannot be fetched
# or built (README.md, "Evaluated by CI"). A plain function shared by the
# NixOS, Darwin and home modules.
{
  lib,
  pkgs,
  nixPackage,
  # The CI cache as this machine reaches it.
  cache ? lib.head (import ../../lib/ci-cache-settings.nix).extra-substituters,
  # Whether nix-daemon, which runs as root, can reach that cache. A tailnet
  # relay serves its own user only.
  daemonReachesCache ? true,
  # Shell code that activates $system.
  activate,
  runtimeInputs ? [ ],
}:
pkgs.writeShellApplication {
  name = "dotfiles-switch-derivation";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.curl
    pkgs.gnused
    nixPackage
  ]
  ++ runtimeInputs;
  text = ''
    drv=$1
    shift

    cache=${lib.escapeShellArg (lib.head (lib.splitString "?" cache))}
    rebuild() {
      echo "cannot use $drv from CI ($1); evaluating the configuration here" >&2
      shift
      exec "$@"
    }

    # Nix fetches a path only after the paths it refers to, so even a few .drv
    # files cost it dozens of round trips. This downloads them at once into a
    # cache in a directory, from which Nix takes and checks them. A file that
    # fails here is left to Nix. The system cleans up /tmp.
    fetched=$(mktemp -d /tmp/dotfiles-switch.XXXXXX)
    mkdir "$fetched/nar"
    echo "StoreDir: /nix/store" >"$fetched/nix-cache-info"
    # Downloads the files of the cache named on stdin.
    download() {
      local requests
      requests=$(while read -r file; do
        printf 'url = "%s"\noutput = "%s"\n' "$cache/$file" "$fetched/$file"
      done)
      [ -z "$requests" ] ||
        curl -fsS --max-time 5 --parallel --parallel-max 32 --config - <<<"$requests" || true
    }

    # An ordinary commit changes tens of .drv files. One that changes most of
    # them, such as a nixpkgs update, takes longer to fetch than to evaluate.
    check_count() {
      if [ "$1" -gt 1000 ]; then
        rebuild "over 1000 files to fetch" "''${@:2}"
      fi
    }
    ${
      if daemonReachesCache then
        ''
          # Asks only the cache CI uploads to; every other cache would answer
          # "missing" for each file first.
          missing=$(timeout 20 nix build --dry-run --option substituters "$cache" "$drv" 2>&1 |
            sed -nE 's|^ +/nix/store/([0-9a-z]{32})-.*|\1.narinfo|p') || true
          check_count "$(wc -w <<<"$missing")" "$@"
          printf '%s' "''${missing:+$missing$'\n'}" | download
          substituters="file://$fetched $cache"
        ''
      else
        ''
          # Follows the references from the .drv to the paths already here.
          paths=()
          if [ ! -e "$drv" ]; then
            paths=("$(basename "$drv")")
          fi
          count=0
          while [ ''${#paths[@]} -gt 0 ]; do
            count=$((count + ''${#paths[@]}))
            check_count "$count" "$@"
            infos=()
            for path in "''${paths[@]}"; do
              infos+=("''${path:0:32}.narinfo")
            done
            printf '%s\n' "''${infos[@]}" | download
            mapfile -t references < <(cd "$fetched" && sed -n 's/^References: //p' "''${infos[@]}" | tr ' ' '\n' | sort -u)
            paths=()
            for path in "''${references[@]}"; do
              if [ -n "$path" ] && [ ! -e "/nix/store/$path" ] && [ ! -e "$fetched/''${path:0:32}.narinfo" ]; then
                paths+=("$path")
              fi
            done
          done
          substituters="file://$fetched"
        ''
    }
    { cat "$fetched"/*.narinfo 2>/dev/null || true; } |
      sed -nE 's|^URL: (nar/[0-9a-z.]+)$|\1|p' | download

    if ! timeout 20 nix build --no-link --option substituters "$substituters" "$drv" ||
      ! system=$(nix build --no-link --print-out-paths "$drv^out"); then
      rebuild "it cannot be fetched or built" "$@"
    fi

    ${activate}
  '';
}
