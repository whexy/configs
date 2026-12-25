# Primary system user.
{ lib, ... }:
{
  # Only has an effect on NixOS; launchd agents already run for the logged-in
  # macOS user.
  options.dotfiles.user.linger = lib.mkEnableOption "the primary user's systemd user services running without a login session";
}
