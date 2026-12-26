{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.nix;
  cleanup = pkgs.callPackage ../../../packages/nix-cleanup { nixPackage = config.nix.package; };
in
{
  config = lib.mkMerge [
    # Finder relists all of /nix/store on every store change once a window has
    # shown a symlink into it, and keeps doing so after the window closes. The
    # undocumented `ignore` marker stops fseventsd's events for the volume;
    # kqueue watchers still see changes. fseventsd reads it when it mounts the
    # volume, so removing the file by hand also takes a reboot to undo this.
    # It checks `no_log` before `ignore`, and `no_log` still delivers live
    # events, so that marker has to go for `ignore` to apply.
    {
      system.activationScripts.postActivation.text = ''
        if [ ! -e /nix/.fseventsd/ignore ] || [ -e /nix/.fseventsd/no_log ]; then
          mkdir -p /nix/.fseventsd
          rm -f /nix/.fseventsd/no_log
          touch /nix/.fseventsd/ignore
          echo 'fseventsd ignores /nix from the next reboot' >&2
        fi
      '';
    }

    (lib.mkIf cfg.linuxBuilder.enable {
      nix.linux-builder = {
        enable = true;

        config = {
          virtualisation = {
            cores = 4;
            memorySize = lib.mkForce (6 * 1024); # 6 GB in MB
            diskSize = lib.mkForce (50 * 1024); # 50 GB in MB
          };
        };
      };

      # The VM holds its cores and memory for as long as it runs, so it starts
      # on demand (see the option description) rather than at boot.
      launchd.daemons.linux-builder.serviceConfig = {
        KeepAlive = lib.mkForce false;
        RunAtLoad = lib.mkForce false;
      };
    })

    # launchd has no randomized delay, so the job draws the same 2h window
    # NixOS gets from its timer.
    (lib.mkIf cfg.gc.enable {
      nix.gc.interval = [
        {
          Hour = 3;
          Minute = 15;
        }
      ];
      launchd.daemons.nix-gc.command = lib.mkForce "${pkgs.writeShellScript "nix-gc" ''
        sleep $((RANDOM % 7200))
        exec ${lib.getExe cleanup} --system --flake-lock ${../../../flake.lock}
      ''}";
    })
  ];
}
