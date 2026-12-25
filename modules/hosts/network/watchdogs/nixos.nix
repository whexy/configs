{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.network;
  inherit (config.dotfiles.platform) wsl;
  online = import ../../../../lib/online-probe.nix lib cfg.internetWatchdog.targets;
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.internetWatchdog.enable {
      systemd.services.internet-watchdog = {
        description = "Reboot after 20 minutes without internet";
        wantedBy = [ "multi-user.target" ];
        # Restarting on switch would reset the outage clock.
        restartIfChanged = false;
        serviceConfig = {
          ExecStart = lib.getExe (
            pkgs.writeShellApplication {
              name = "internet-watchdog";
              runtimeInputs = [
                pkgs.coreutils
                pkgs.iputils
                pkgs.systemd
              ];
              text = ''
                # Seconds offline before a reboot. The count starts with this
                # service, so each boot gets the full wait.
                base=1200
                max=14400

                ${online}
                # Reboots in a row that never got back online. Each one doubles
                # the wait from the second on, up to `max`, so a lasting
                # upstream outage is retried less often but never given up on.
                state=$STATE_DIRECTORY/offline-reboots
                reboots=$(cat "$state" 2>/dev/null || echo 0)
                [[ $reboots =~ ^[0-9]+$ ]] || reboots=0
                limit=$base
                for (( i = 1; i < reboots && limit < max; i++ )); do
                  limit=$(( limit * 2 ))
                done
                if (( limit > max )); then
                  limit=$max
                fi
                echo "started after $reboots offline reboot(s); rebooting after $(( limit / 60 )) minutes offline"

                last_ok=$SECONDS
                while true; do
                  if online; then
                    if (( SECONDS - last_ok > 120 )); then
                      echo "internet back after $(( (SECONDS - last_ok) / 60 )) minutes"
                    fi
                    if (( reboots > 0 )); then
                      echo 0 >"$state"
                      reboots=0
                      limit=$base
                    fi
                    last_ok=$SECONDS
                  fi
                  down=$(( SECONDS - last_ok ))
                  if (( down >= limit )); then
                    echo "no internet for $(( down / 60 )) minutes; rebooting"
                    echo $(( reboots + 1 )) >"$state"
                    sync "$state"
                    systemctl reboot --check-inhibitors=no
                    exit 0
                  elif (( down >= 120 )); then
                    echo "no internet for $(( down / 60 )) minutes"
                  fi
                  sleep 60
                done
              '';
            }
          );
          StateDirectory = "internet-watchdog";
          Restart = "always";
          RestartSec = 10;
        };
      };
    })

    (lib.mkIf cfg.internetWatchdog.linkReset.enable {
      assertions = [
        {
          assertion = cfg.internetWatchdog.linkReset.interface != null;
          message = "dotfiles.network.internetWatchdog.linkReset.interface must name the uplink to reset.";
        }
      ];

      systemd.services.internet-link-reset = {
        description = "Reset ${toString cfg.internetWatchdog.linkReset.interface} while there is no internet";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          ExecStart = lib.getExe (
            pkgs.writeShellApplication {
              name = "internet-link-reset";
              runtimeInputs = [
                pkgs.coreutils
                pkgs.iproute2
                pkgs.iputils
              ];
              text = ''
                iface=${lib.escapeShellArg cfg.internetWatchdog.linkReset.interface}
                # Seconds offline before the first reset, between its three
                # steps, and before the steps start over.
                first=120
                gap=90
                pause=300

                # Resolved while the interface exists: after an unbind or a PCI
                # remove it is gone until the device is re-added.
                dev=""
                driver=""
                resolve() {
                  if [[ -e /sys/class/net/$iface/device/driver ]]; then
                    dev=$(readlink -f "/sys/class/net/$iface/device")
                    driver=$(basename "$(readlink -f "$dev/driver")")
                  fi
                }

                ${online}
                reset_step() {
                  local pci
                  pci=$(basename "$dev")
                  case $1 in
                    0)
                      echo "bouncing $iface"
                      ip link set dev "$iface" down || true
                      sleep 2
                      ip link set dev "$iface" up || true
                      ;;
                    1)
                      echo "rebinding $pci to $driver"
                      echo "$pci" >"/sys/bus/pci/drivers/$driver/unbind" || true
                      sleep 2
                      echo "$pci" >"/sys/bus/pci/drivers/$driver/bind" || true
                      ;;
                    2)
                      echo "removing and rescanning $pci"
                      echo 1 >"$dev/remove" || true
                      sleep 2
                      echo 1 >/sys/bus/pci/rescan || true
                      ;;
                  esac
                }

                last_ok=$SECONDS
                step=0
                next=$first
                while true; do
                  resolve
                  if online; then
                    if (( step > 0 )); then
                      echo "online again after $step reset step(s)"
                    fi
                    last_ok=$SECONDS
                    step=0
                    next=$first
                  else
                    down=$(( SECONDS - last_ok ))
                    if (( down >= next )); then
                      if [[ -n $dev ]]; then
                        reset_step $(( step % 3 ))
                      else
                        echo "$iface has never been seen; nothing to reset"
                      fi
                      step=$(( step + 1 ))
                      if (( step % 3 == 0 )); then
                        next=$(( down + pause ))
                      else
                        next=$(( down + gap ))
                      fi
                    fi
                  fi
                  sleep 20
                done
              '';
            }
          );
          Restart = "always";
          RestartSec = 10;
          # A driver call stuck on wedged hardware cannot be killed; do not
          # let it hold up the watchdog's reboot.
          TimeoutStopSec = 10;
        };
      };
    })

    (lib.mkIf (cfg.tailscale.enable && cfg.tailscale.watchdog.enable && !wsl.enable) {
      systemd.services.tailscale-watchdog = {
        description = "Restart tailscaled, then reboot, while the internet works but the tailnet does not";
        wantedBy = [ "multi-user.target" ];
        after = [ "tailscaled.service" ];
        serviceConfig = {
          ExecStart = lib.getExe (
            pkgs.writeShellApplication {
              name = "tailscale-watchdog";
              runtimeInputs = [
                config.services.tailscale.package
                pkgs.coreutils
                pkgs.iputils
                pkgs.jq
                pkgs.systemd
              ];
              text = ''
                peers=(${lib.escapeShellArgs cfg.tailscale.watchdog.peers})
                # Seconds without the tailnet while the internet is up.
                restart_after=300
                reboot_after=1800

                ${online}
                # Healthy while the control plane sees this node or any peer
                # answers, so neither a coordination-server outage nor the
                # peers being down alone counts against it.
                tailnet() {
                  local peer
                  if tailscale status --json 2>/dev/null |
                    jq -e '.BackendState == "Running" and .Self.Online == true' >/dev/null; then
                    return 0
                  fi
                  for peer in "''${peers[@]}"; do
                    if tailscale ping -c 1 --timeout 5s "$peer" >/dev/null 2>&1; then
                      return 0
                    fi
                  done
                  return 1
                }

                last_ok=$SECONDS
                restarted=0
                while true; do
                  # Without internet the tailnet cannot work; that outage is
                  # the internet watchdog's.
                  if ! online || tailnet; then
                    if (( SECONDS - last_ok > 120 )); then
                      echo "tailnet back after $(( (SECONDS - last_ok) / 60 )) minutes"
                    fi
                    last_ok=$SECONDS
                    restarted=0
                  else
                    down=$(( SECONDS - last_ok ))
                    if (( down >= reboot_after )); then
                      echo "tailnet down for $(( down / 60 )) minutes with internet up; rebooting"
                      systemctl reboot --check-inhibitors=no
                      exit 0
                    elif (( down >= restart_after && SECONDS - restarted >= restart_after )); then
                      echo "tailnet down for $(( down / 60 )) minutes with internet up; restarting tailscaled"
                      systemctl restart tailscaled.service || true
                      restarted=$SECONDS
                    fi
                  fi
                  sleep 60
                done
              '';
            }
          );
          Restart = "always";
          RestartSec = 10;
        };
      };
    })

  ];
}
