{ lib, ... }:
{
  options.dotfiles.network = {
    internetWatchdog = {
      enable = lib.mkEnableOption ''
        rebooting the host after it has had no internet for `timeout` (NixOS
        only), for unattended machines whose network stack can wedge
      '';
      timeout = lib.mkOption {
        type = lib.types.ints.positive;
        default = 20;
        description = ''
          Minutes without a successful probe before rebooting. The count
          starts when the watchdog starts, so each boot gets the full grace
          period and a lasting outage reboots at most once per `timeout`.
        '';
      };
      targets = lib.mkOption {
        type = lib.types.nonEmptyListOf lib.types.str;
        default = [
          "1.1.1.1"
          "8.8.8.8"
          "9.9.9.9"
        ];
        description = ''
          Addresses pinged each minute; any one answering counts as online.
          IP literals, so a broken resolver alone does not trigger a reboot.
        '';
      };
      maxTimeout = lib.mkOption {
        type = lib.types.ints.positive;
        default = 240;
        description = ''
          Longest wait, in minutes, before rebooting. From the second reboot
          in a row that never got back online, each wait doubles up to this,
          so a lasting upstream outage is retried less and less often but
          never given up on.
        '';
      };
      linkReset = {
        enable = lib.mkEnableOption ''
          resetting `interface` while the host is offline, well before the
          reboot: bounce the link, then rebind its driver, then remove and
          rescan its PCI device, repeating while offline. It runs as its own
          service, so a reset that hangs in the driver cannot hold off the
          reboot
        '';
        interface = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "enp0s31f6";
          description = ''
            Kernel name of the uplink to reset. A rebind or rescan re-adds the
            device, so it must get this name back (a .link file matching its
            PCI path) along with any MAC address the network expects.
          '';
        };
        after = lib.mkOption {
          type = lib.types.ints.positive;
          default = 2;
          description = ''
            Minutes without a successful probe before the first reset. Later
            steps follow 90 seconds apart, and the sequence restarts every
            5 minutes while the host stays offline.
          '';
        };
      };
    };
    tailscale.watchdog = {
      enable = lib.mkEnableOption ''
        restarting tailscaled, and then rebooting, while the internet answers
        but the tailnet does not (NixOS): this node is offline to the
        control plane and no listed peer answers a `tailscale ping`
      '';
      peers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "vps-01" ];
        description = "Tailnet peers whose answer to `tailscale ping` counts as the tailnet working.";
      };
      restartAfter = lib.mkOption {
        type = lib.types.ints.positive;
        default = 5;
        description = "Minutes of tailnet outage, with internet up, before each restart of tailscaled.";
      };
      rebootAfter = lib.mkOption {
        type = lib.types.ints.positive;
        default = 30;
        description = "Minutes of tailnet outage, with internet up, before rebooting.";
      };
    };
  };
}
