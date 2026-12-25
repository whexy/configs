{ lib, ... }:
{
  options.dotfiles.boot = {
    assessment.enable = lib.mkEnableOption ''
      systemd-boot boot counting (NixOS only): a new generation is marked
      good only once the host is back on the internet (and the tailnet, with
      Tailscale on), and one that fails three boots in a row is skipped for
      the last good generation, which stays in the boot menu as
      `[last-good]` however many upgrades follow it. Pair it with the internet watchdog, whose
      reboots spend the tries'';

    bootvine.enable = lib.mkEnableOption "bootvine, a live tree of systemd jobs on the console during boot (from the initrd) and shutdown";
  };
}
