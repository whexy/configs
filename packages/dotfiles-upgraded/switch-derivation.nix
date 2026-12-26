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

    # Asks only the cache CI uploads to; every other cache would answer
    # "missing" for each file first.
    missing=$(timeout 20 nix build --dry-run --option substituters "$cache" "$drv" 2>&1 |
      sed -nE 's|^ +/nix/store/([0-9a-z]{32})-.*|\1|p') || true
    count=$(wc -w <<<"$missing")
    # An ordinary commit changes tens of .drv files. One that changes most of
    # them, such as a nixpkgs update, takes longer to fetch than to evaluate.
    if [ "$count" -gt 1000 ]; then
      rebuild "$count files to fetch" "$@"
    fi

    # Nix fetches a path only after the paths it refers to, so even a few .drv
    # files cost it dozens of round trips. This downloads them at once into a
    # cache in a directory, from which Nix takes and checks them. A file that
    # fails here is left to Nix. The system cleans up /tmp.
    fetched=$(mktemp -d /tmp/dotfiles-switch.XXXXXX)
    if [ "$count" -gt 0 ]; then
      mkdir "$fetched/nar"
      echo "StoreDir: /nix/store" >"$fetched/nix-cache-info"
      for path in $missing; do
        printf 'url = "%s"\noutput = "%s"\n' "$cache/$path.narinfo" "$fetched/$path.narinfo"
      done | curl -fsS --max-time 5 --parallel --parallel-max 32 --config - || true
      sed -nE 's|^URL: (nar/[0-9a-z.]+)$|\1|p' "$fetched"/*.narinfo | while read -r path; do
        printf 'url = "%s"\noutput = "%s"\n' "$cache/$path" "$fetched/$path"
      done | curl -fsS --max-time 5 --parallel --parallel-max 32 --config - || true
    fi

    if ! timeout 20 nix build --no-link --option substituters "file://$fetched $cache" "$drv" ||
      ! system=$(nix build --no-link --print-out-paths "$drv^out"); then
      rebuild "it cannot be fetched or built" "$@"
    fi

    ${activate}
  '';
}
