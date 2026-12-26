{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.boot;
in
{
  config = lib.mkMerge [
    # Inert without systemd-boot. Each listed generation keeps its kernel and
    # initrd on the ESP, so under auto-upgrades an uncapped menu fills a
    # 512 MiB ESP, after which switch-to-configuration fails and the host
    # stops converging.
    { boot.loader.systemd-boot.configurationLimit = lib.mkDefault 2; }

    (lib.mkIf cfg.assessment.enable {
      boot.loader.systemd-boot.bootCounting.enable = true;

      # boot-complete.target, which marks the boot entry good, waits for the
      # host to be reachable: a generation that boots but cannot get back
      # online is never blessed, and the internet watchdog's reboots spend
      # its tries until systemd-boot falls back to the last good one.
      systemd.services.boot-health = {
        description = "Wait for internet${lib.optionalString config.services.tailscale.enable " and the tailnet"} before marking this boot good";
        requiredBy = [ "boot-complete.target" ];
        before = [ "boot-complete.target" ];
        # It judges the booted generation, so a switch must never stop it:
        # stopping it stops boot-complete.target and with it
        # systemd-bless-boot, which the switch then starts again, and
        # `systemd-bless-boot good` fails once the booted entry has left the
        # ESP, failing the switch.
        restartIfChanged = false;
        unitConfig.X-StopOnRemoval = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          TimeoutStartSec = "infinity";
          ExecStart = lib.getExe (
            pkgs.writeShellApplication {
              name = "boot-health";
              runtimeInputs = [
                pkgs.coreutils
                pkgs.curl
                pkgs.iputils
                pkgs.jq
              ]
              ++ lib.optional config.services.tailscale.enable config.services.tailscale.package;
              text = ''
                ${import ../../../lib/online-probe.nix lib config.dotfiles.network.internetWatchdog.targets}
                tailnet() {
                  ${
                    if config.services.tailscale.enable then
                      ''
                        tailscale status --json 2>/dev/null |
                          jq -e '.BackendState == "Running" and .Self.Online == true' >/dev/null
                      ''
                    else
                      "true"
                  }
                }
                waiting=
                while true; do
                  if ! online; then
                    missing="the internet"
                  elif ! tailnet; then
                    missing="the tailnet"
                  else
                    break
                  fi
                  if [[ $missing != "$waiting" ]]; then
                    echo "waiting for $missing"
                    waiting=$missing
                  fi
                  sleep 15
                done
                echo "online; this boot is good"
              '';
            }
          );
        };
      };

      # Upgrades between two reboots push the generation the host runs out of
      # configurationLimit, and with it the one systemd-boot would fall back
      # to. The boot loader installer also lists every profile in
      # system-profiles, so this one keeps the last good generation on the ESP
      # and out of garbage collection. That makes at most three kernels.
      systemd.services.boot-last-good = {
        description = "Keep this good boot's generation for later fallback";
        wantedBy = [ "boot-complete.target" ];
        requires = [ "boot-complete.target" ];
        after = [ "boot-complete.target" ];
        path = [ config.nix.package ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          profile=/nix/var/nix/profiles/system-profiles/last-good
          mkdir -p "''${profile%/*}"
          nix-env -p "$profile" --set "$(readlink -f /run/booted-system)"
          nix-env -p "$profile" --delete-generations old
        '';
      };
    })

    (lib.mkIf cfg.bootvine.enable {
      services.bootvine.enable = true;
      # bootvine silences the console only once it starts; this keeps the
      # kernel's earlier warnings off the screen (they stay in the journal).
      boot.consoleLogLevel = lib.mkDefault 3;
    })
  ];
}
