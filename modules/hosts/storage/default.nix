{ lib, ... }:
{
  options.dotfiles.storage = {
    tmpAging.enable = lib.mkEnableOption ''
      removing entries of /tmp that nothing has changed or read for 10 days,
      not counting reads of a directory's listing (NixOS only)'';
    diskHealth.enable = lib.mkEnableOption "SMART monitoring of every disk and a monthly scrub of btrfs filesystems (NixOS only)";
  };
}
