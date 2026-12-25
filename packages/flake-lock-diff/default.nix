{ pkgs }:
pkgs.writeShellApplication {
  name = "flake-lock-diff";
  # `nix` stays on the caller's PATH so evaluation uses the caller's store
  # and settings, such as the CI container's single-user store.
  text = ''
    exec ${pkgs.python3}/bin/python3 -I ${./flake_lock_diff.py} "$@"
  '';
  meta = {
    description = "Report package version changes between two flake.lock files";
    platforms = pkgs.lib.platforms.unix;
  };
}
