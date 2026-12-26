# Primary system user.
{ lib, ... }:
{
  options.dotfiles.user = {
    # Only has an effect on NixOS; launchd agents already run for the logged-in
    # macOS user.
    linger = lib.mkEnableOption "the primary user's systemd user services running without a login session";

    raiseOpenFiles.enable = lib.mkEnableOption "a soft open-files limit of 65536 for the primary user's logins and user services (NixOS)";
  };
}
