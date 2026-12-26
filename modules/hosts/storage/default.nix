{ lib, ... }:
{
  options.dotfiles.storage = {
    tmpAging.enable = lib.mkEnableOption ''
      removing entries of /tmp that nothing has changed or read for 10 days,
      not counting reads of a directory's listing (NixOS only)'';
    homeSnapshots.enable = lib.mkEnableOption ''
      hourly read-only btrfs snapshots of /home in /home/.snapshots, kept for a
      day, and one a day for three days (NixOS only). Each holds the whole tree
      under its time, so a file comes back with `cp`. ~/.cache is left out once
      it is a subvolume, which it becomes when it does not exist yet. What was
      deleted keeps its disk space until its last snapshot goes'';
    diskHealth.enable = lib.mkEnableOption "SMART monitoring of every disk and a monthly scrub of btrfs filesystems (NixOS only)";
  };
}
