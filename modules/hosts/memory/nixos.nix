{ config, lib, ... }:
let
  cfg = config.dotfiles.memory;
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.earlyoom.enable {
      services.earlyoom = {
        enable = true;
        freeMemThreshold = 5;
        extraArgs = [
          # Pick the victim by resident memory alone; oom_score would also
          # weigh the oom_score_adj that services set for themselves.
          "--sort-by-rss"
          # Matched against the kernel's process name (/proc/<pid>/comm).
          # The T3 Code server's is t3, tailscaled's is its Nix wrapper's name
          # cut to 15 characters; `systemd` is the user manager, since
          # PID 1 is never killed. An avoided process counts 3 GiB less resident
          # memory, so it goes first only when it outgrows the rest by that.
          "--avoid"
          "^(t3|dockerd|sshd|systemd|[.]tailscaled-wra)$"
        ];
      };
    })

    # Without swap, memory pressure evicts page cache until the machine
    # thrashes; zram gives cold anonymous pages somewhere to go first.
    (lib.mkIf cfg.zramSwap.enable { zramSwap.enable = true; })

    # What `t3 service protect` sets up, which cannot write to /etc here. The
    # server's own half is in its unit (modules/home/t3code/services.nix).
    (lib.mkIf cfg.protectServices.enable {
      systemd = {
        # The kernel caps a unit's MemoryLow at its parents', so each level
        # down to the server has to grant it.
        slices = {
          user.sliceConfig.MemoryLow = "2G";
          "user-" = {
            overrideStrategy = "asDropin";
            sliceConfig.MemoryLow = "2G";
          };
          system.sliceConfig.MemoryLow = "512M";
        };
        services = {
          # A user manager cannot give a service a lower score than its own.
          "user@".serviceConfig = {
            MemoryLow = "2G";
            OOMScoreAdjust = -900;
          };
          # No OOMScoreAdjust: login shells would inherit it, and with it a
          # runaway job started over SSH.
          sshd = lib.mkIf config.services.openssh.enable { serviceConfig.MemoryLow = "256M"; };
          tailscaled = lib.mkIf config.services.tailscale.enable {
            serviceConfig.MemoryLow = "256M";
          };
        };
        user = {
          slices.app = {
            overrideStrategy = "asDropin";
            sliceConfig.MemoryLow = "1536M";
          };
          # Otherwise every user service, agents included, starts just above
          # the manager's -900.
          settings.Manager.DefaultOOMScoreAdjust = 200;
        };
      };
    })
  ];
}
