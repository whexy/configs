{ lib, ... }:
{
  options.dotfiles.boot = {
    assessment = {
      enable = lib.mkEnableOption ''
        systemd-boot boot counting (NixOS only): a new generation is marked
        good only once the host is back on the internet (and the tailnet,
        with Tailscale on), and one that fails `tries` boots in a row is
        skipped for the last good generation. Pair it with the internet
        watchdog, whose reboots spend the tries'';
      tries = lib.mkOption {
        type = lib.types.ints.positive;
        default = 3;
        description = "Boots a new generation gets to come online before it is considered bad.";
      };
    };

    bootvine.enable = lib.mkEnableOption "bootvine, a live tree of systemd jobs on the console during boot (from the initrd) and shutdown";
  };
}
