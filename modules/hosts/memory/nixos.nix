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
          # The T3 Code server's is node-MainThread, which other Node
          # processes do not take; `systemd` is the user manager, since PID 1
          # is never killed. An avoided process counts 3 GiB less resident
          # memory, so it goes first only when it outgrows the rest by that.
          "--avoid"
          "^(node-MainThread|dockerd|sshd|systemd)$"
        ];
      };
    })

    # Without swap, memory pressure evicts page cache until the machine
    # thrashes; zram gives cold anonymous pages somewhere to go first.
    (lib.mkIf cfg.zramSwap.enable { zramSwap.enable = true; })
  ];
}
