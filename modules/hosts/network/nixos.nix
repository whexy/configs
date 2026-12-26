{
  config,
  lib,
  perSystem,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.network;
  # WSL shares the Windows network stack, so the Windows client owns the
  # tailnet node; a Linux tailscaled there would register a second one.
  wsl = config.dotfiles.platform.wsl.enable;
in
{
  config = lib.mkMerge [
    { networking.nftables.enable = cfg.nftables.enable; }

    (lib.mkIf cfg.answerRefused.enable {
      networking.firewall = {
        rejectPackets = true;
        # What passes every rule before it is refused.
        extraInputRules = lib.mkOrder 2000 ''
          counter comment "refused"
        '';
      };
    })

    (lib.mkIf cfg.consoleAddress.enable {
      services.getty.helpLine = "IPv4: \\4  IPv6: \\6";
    })

    # Setting one entry drops glibc's defaults, so the rest repeats them.
    (lib.mkIf cfg.preferIpv4.enable {
      networking.getaddrinfo.precedence = {
        "::1/128" = 50;
        "::/0" = 40;
        "2002::/16" = 30;
        "::/96" = 20;
        "::ffff:0:0/96" = 100;
      };
    })

    (lib.mkIf cfg.networkmanager.enable { networking.networkmanager.enable = true; })

    (lib.mkIf (cfg.tailscale.enable && !wsl) {
      services.tailscale = {
        enable = true;
        package = perSystem.self.tailscale;
        port = cfg.tailscale.port;
        # trustedInterfaces below covers traffic inside the tunnel, not the UDP
        # underlay tailscaled binds. Without this the nixos-fw input chain drops
        # unsolicited packets on that port, so a peer whose source port this
        # host cannot predict -- a Kubernetes pod behind flannel's `MASQUERADE
        # --random-fully` -- never establishes a direct path and stays on DERP.
        # Ordinary peers hide the problem because this host dials them first and
        # conntrack admits the reply.
        openFirewall = true;
        # Set either way, so turning the option off stops a server tailscaled
        # would otherwise keep across restarts.
        extraSetFlags = [ "--ssh=${lib.boolToString cfg.tailscale.ssh.enable}" ];
      };
      networking.firewall.trustedInterfaces = [ "tailscale0" ];
    })

    (lib.mkIf (cfg.tailscale.enable && cfg.tailscale.userOperator && !wsl) {
      services.tailscale.extraSetFlags = [ "--operator=${config.dotfiles.host.username}" ];
    })

    (lib.mkIf (cfg.tailscale.enable && wsl) {
      environment.systemPackages = [ pkgs.tailscale-wsl ];
    })

    # A user service, because only the user's manager has WSL's interop, which
    # runs tailscale.exe. The routes are left in place on stop: removing port
    # 22's would cut the ssh session that switched this host.
    (lib.mkIf (cfg.tailscale.enable && wsl && cfg.wslServe != { }) {
      systemd.user.services.tailscale-wsl-serve = {
        description = "Tailscale Serve routes from the Windows node to WSL";
        wantedBy = [ "default.target" ];
        unitConfig.ConditionUser = config.dotfiles.host.username;
        path = [
          pkgs.tailscale-wsl
          pkgs.jq
          pkgs.coreutils
        ];
        serviceConfig = {
          ExecStart = pkgs.writeShellScript "tailscale-wsl-serve" ''
            while true; do
              if status=$(timeout -k 2 10 tailscale status --json) &&
                name=$(jq -er 'select(.BackendState == "Running") | .Self.DNSName | select(type == "string" and length > 0) | rtrimstr(".")' <<<"$status") &&
                serve=$(timeout -k 2 10 tailscale serve status --json); then
                ${lib.concatMapStrings (
                  route:
                  let
                    port = toString route.port;
                  in
                  if route.https then
                    ''
                      jq -e --arg host "$name:${port}" '.Web[$host].Handlers["/"].Proxy == "http://${route.target}"' <<<"$serve" >/dev/null ||
                        timeout -k 2 10 tailscale serve --bg --https=${port} http://${route.target} >/dev/null ||
                        echo 'tailscale-wsl-serve: could not route port ${port}; retrying' >&2
                    ''
                  else
                    ''
                      jq -e '.TCP["${port}"].TCPForward == "${route.target}"' <<<"$serve" >/dev/null ||
                        timeout -k 2 10 tailscale serve --bg --tcp=${port} tcp://${route.target} >/dev/null ||
                        echo 'tailscale-wsl-serve: could not route port ${port}; retrying' >&2
                    ''
                ) (lib.attrValues cfg.wslServe)}
              fi
              sleep 30
            done
          '';
          Restart = "always";
          RestartSec = 10;
        };
      };
    })
  ];
}
