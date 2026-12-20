{ lib, ... }:
{
  options.dotfiles.storage = {
    diskHealth.enable = lib.mkEnableOption "SMART monitoring of every disk and a monthly scrub of btrfs filesystems (NixOS only)";
  };
}
