{ lib, ... }:
{
  options.dotfiles.network = {
    internetWatchdog = {
      enable = lib.mkEnableOption ''
        rebooting the host after 20 minutes without internet (NixOS only),
        for unattended machines whose network stack can wedge. From the second
        reboot in a row that never got back online the wait doubles, up to 4
        hours
      '';
      targets = lib.mkOption {
        type = lib.types.nonEmptyListOf lib.types.str;
        default = [
          "1.1.1.1"
          "8.8.8.8"
          "9.9.9.9"
        ];
        description = ''
          Addresses pinged each minute, and asked over HTTPS when no ping
          comes back; any one answering counts as online.
          IP literals, so a broken resolver alone does not trigger a reboot.
        '';
      };
      linkReset = {
        enable = lib.mkEnableOption ''
          resetting `interface` once the host is offline for 2 minutes, well
          before the reboot: bounce the link, then rebind its driver, then
          remove and rescan its PCI device, repeating while offline. It runs
          as its own service, so a reset that hangs in the driver cannot hold
          off the reboot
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
      };
    };
    tailscale.watchdog = {
      enable = lib.mkEnableOption ''
        restarting tailscaled, first after 5 minutes and then ever less often,
        while the internet answers but the tailnet does not (NixOS): this node
        is offline to the control plane and no listed peer answers a
        `tailscale ping`. A node that is stopped, logged out, unapproved or
        whose key expired is left alone, because only a person can bring it
        back
      '';
      reboot = lib.mkEnableOption ''
        rebooting when restarts have not brought the tailnet back within 30
        minutes. From the second reboot in a row that did not help the wait
        doubles, up to 4 hours. For machines nobody can reach another way
      '';
      peers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "vps-01" ];
        description = "Tailnet peers whose answer to `tailscale ping` counts as the tailnet working.";
      };
    };
  };
}
