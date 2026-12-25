{
  config,
  lib,
  perSystem,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.network;

  # Apple's /etc/pf.conf already evaluates `anchor "com.apple/*"`, so rules
  # loaded beneath it apply without editing pf.conf, which macOS updates
  # restore.
  tailscaleOnlyAnchor = "com.apple/090.dotfiles.tailscale-only";
  tailscaleOnlyRules = pkgs.writeText "tailscale-only.pf.conf" ''
    ifs = "{ ${lib.concatStringsSep " " cfg.tailscaleOnly.interfaces} }"
    # Peers behind a smaller MTU (Kubernetes pods) fragment large WireGuard
    # packets, and later fragments carry no ports to match state with.
    scrub in on $ifs all fragment reassemble
    pass out on $ifs all keep state
    pass in quick on $ifs inet proto udp from any port 67 to any port 68
    pass in quick on $ifs inet6 proto udp from any port 547 to any port 546
    pass in quick on $ifs inet6 proto icmp6 all
    block in quick on $ifs all
  '';
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.tailscale.enable (
      lib.mkMerge [
        {
          services.tailscale = {
            enable = true;
            package = perSystem.self.tailscale;
          };
          # nix-darwin links /etc/resolver/ts.net into /etc/static, but tailscaled
          # writes /etc/resolver through os.Root, which rejects symlinks leaving
          # the directory and so fails the whole DNS configuration. tailscaled
          # writes the same MagicDNS resolver file itself.
          environment.etc."resolver/ts.net".enable = false;
        }

        # nix-darwin has no counterpart to NixOS's extraSetFlags. tailscaled may
        # not be up yet on first activation; the next one applies it.
        (lib.mkIf cfg.tailscale.userOperator {
          system.activationScripts.postActivation.text = ''
            ${lib.getExe' config.services.tailscale.package "tailscale"} set --operator=${config.dotfiles.host.username} \
              || echo "warning: could not make ${config.dotfiles.host.username} the Tailscale operator" >&2
          '';
        })

        # Set either way, so turning the option off stops a server tailscaled
        # would otherwise keep across restarts.
        {
          system.activationScripts.postActivation.text = ''
            ${lib.getExe' config.services.tailscale.package "tailscale"} set --ssh=${lib.boolToString cfg.tailscale.ssh.enable} \
              || echo "warning: could not set Tailscale SSH; the next activation retries" >&2
          '';
        }
      ]
    ))

    # tailscaled picks its own UDP port here, so unsolicited packets to it are
    # dropped too: peers this host dials first still connect directly, others
    # fall back to DERP.
    (lib.mkIf (cfg.tailscaleOnly.interfaces != [ ]) {
      # Rules this macOS cannot parse stop the switch while the previous
      # daemon and its rules are still in place. system.checks would also run
      # at boot, where stopping would leave /etc unrestored.
      system.activationScripts.preActivation.text = ''
        if ! /sbin/pfctl -n -a ${tailscaleOnlyAnchor} -f ${tailscaleOnlyRules}; then
          echo "error: pfctl rejects the dotfiles.network.tailscaleOnly rules" >&2
          exit 2
        fi
      '';

      # A failed load changes no rules, so the interfaces stay as they were:
      # open after a boot, until a retry succeeds. There is no block-all
      # fallback because Tailscale, the only way in, uses these interfaces.
      launchd.daemons.pf-tailscale-only = {
        script = ''
          set -e
          /sbin/pfctl -a ${tailscaleOnlyAnchor} -f ${tailscaleOnlyRules}
          /sbin/pfctl -E
        '';
        serviceConfig = {
          RunAtLoad = true;
          # Each successful -E takes another reference on pf, so only a
          # failed run may repeat.
          KeepAlive.SuccessfulExit = false;
          StandardOutPath = "/var/log/pf-tailscale-only.log";
          StandardErrorPath = "/var/log/pf-tailscale-only.log";
        };
      };
    })
  ];
}
