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
    nixPackage
  ]
  ++ runtimeInputs;
  text = ''
    drv=$1
    shift

    # Asks only the cache CI uploads to; every other cache would answer
    # "missing" for each file first. An ordinary commit takes seconds. One
    # that changes most derivations, such as a nixpkgs update, takes longer
    # to fetch than to evaluate, so it is left to the full rebuild.
    if ! timeout 20 nix build --no-link \
      --option substituters ${lib.escapeShellArg cache} "$drv" ||
      ! system=$(nix build --no-link --print-out-paths "$drv^out"); then
      echo "cannot use $drv from CI; evaluating the configuration here" >&2
      exec "$@"
    fi

    ${activate}
  '';
}
