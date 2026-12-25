# Unicorn for REA's pwntools profile; see packages/rea-pyelftools.
{ pkgs }:
pkgs.unicorn.overrideAttrs (
  finalAttrs: old: {
    version = "2.1.2";
    src = pkgs.fetchFromGitHub {
      owner = "unicorn-engine";
      repo = "unicorn";
      tag = finalAttrs.version;
      hash = "sha256-qA84xBztyWmt/rUExhhZMkQzvDPx0UE9MAIPG/Su3iE=";
    };
    passthru = old.passthru or { } // {
      # Moves only with the profile of a new REA release.
      updater = null;
    };
  }
)
