{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.dotfiles.virtualization;

  # Served by dockerd itself rather than by docker.socket, so it exists only
  # while Docker runs and connecting to it never starts Docker.
  dockerDirectSocket = "/run/docker-direct.sock";

  # The bridges of Docker's default and other networks, and of Podman's.
  bridges = [
    "docker0"
    "br-*"
    "podman*"
  ];

  # The firewall's open ports, as nftables rules on the port the sender asked
  # for: Docker has already rewritten the packet to the container's own.
  openPublished =
    let
      fw = config.networking.firewall;
      rule =
        protocol: ports: ranges:
        let
          elements = map toString ports ++ map (r: "${toString r.from}-${toString r.to}") ranges;
        in
        lib.optionalString (elements != [ ]) ''
          meta l4proto ${protocol} ct original proto-dst { ${lib.concatStringsSep ", " elements} } accept
        '';
    in
    rule "tcp" fw.allowedTCPPorts fw.allowedTCPPortRanges
    + rule "udp" fw.allowedUDPPorts fw.allowedUDPPortRanges;
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.docker.enable {
      virtualisation = {
        docker = {
          enable = true;
          enableOnBoot = false;
          autoPrune = {
            enable = true;
            flags = lib.optionals (cfg.docker.pruneImagesAfter != null) [
              "--all"
              "--filter=until=${cfg.docker.pruneImagesAfter}"
            ];
          };
          extraPackages = [ pkgs.gvisor ];
          daemon.settings = lib.mkMerge [
            {
              # A company contract requires the gVisor runtime.
              runtimes.runsc.path = "${pkgs.gvisor}/bin/runsc";
              hosts = [ "unix://${dockerDirectSocket}" ];
            }
            (lib.mkIf (cfg.docker.buildCacheLimit != null) {
              # Docker drops all of its defaults once one is set, and sizes the
              # allowance for cache mounts, such as cargo's, from the reserved
              # space.
              builder.gc = {
                enabled = true;
                defaultReservedSpace = cfg.docker.buildCacheLimit;
                defaultMaxUsedSpace = cfg.docker.buildCacheLimit;
              };
            })
            (lib.mkIf cfg.docker.manyNetworks {
              default-address-pools = [
                {
                  base = "172.16.0.0/12";
                  size = 24;
                }
              ];
            })
          ];
        };
      };

      # beszel-agent polls Docker from boot on, which through docker.sock
      # would start it.
      services.beszel.agent.environment.DOCKER_HOST = "unix://${dockerDirectSocket}";

      # Requiring docker.service would start Docker for every weekly prune,
      # along with each container that has a restart policy.
      systemd.services.docker-prune = {
        requires = lib.mkForce [ ];
        serviceConfig.ExecCondition = "${config.systemd.package}/bin/systemctl is-active --quiet docker.service";
      };
    })

    # Docker puts containers in system.slice, where nothing bounds their sum.
    (lib.mkIf (cfg.docker.enable && cfg.docker.memoryCap != null) {
      virtualisation.docker.daemon.settings.cgroup-parent = "containers.slice";
      systemd.slices.containers = {
        description = "Docker containers";
        sliceConfig = {
          MemoryMax = cfg.docker.memoryCap;
          CPUWeight = 50;
        };
      };
    })

    (lib.mkIf cfg.podman.enable {
      virtualisation = {
        podman.enable = true;
        containers.registries.settings.unqualified-search-registries = [ "docker.io" ];
      };
    })

    (lib.mkIf cfg.containerFirewall.hostPorts.enable {
      networking.firewall.interfaces =
        let
          high = [
            {
              from = 1024;
              to = 65535;
            }
          ];
        in
        lib.genAttrs bridges (_: {
          allowedTCPPortRanges = high;
          allowedUDPPortRanges = high;
        });
    })

    # Only traffic forwarded into the containers' bridges: Incus guests, subnet
    # routes and what containers send out take other ways, which
    # `networking.firewall.filterForward` would close as well.
    (lib.mkIf cfg.containerFirewall.publishedPorts.enable {
      assertions = [
        {
          assertion = config.networking.firewall.enable && config.networking.nftables.enable;
          message = "dotfiles.virtualization.containerFirewall.publishedPorts needs the nftables firewall.";
        }
      ];
      networking.nftables.tables.nixos-fw.content = lib.mkAfter ''
        chain container-forward {
          type filter hook forward priority filter; policy accept;
          ${lib.concatMapStringsSep "\n  " (name: ''oifname "${name}" jump published-ports'') bridges}
        }

        chain published-ports {
          ct state vmap { established : accept, related : accept, invalid : drop }
          ${lib.concatMapStringsSep "\n  " (name: ''iifname "${name}" accept'') (
            [
              "tailscale0"
              "incusbr*"
            ]
            ++ bridges
          )}
          meta l4proto . ct original proto-dst @temp-ports accept
          ${openPublished}
          counter comment "refused"
          meta l4proto tcp reject with tcp reset
          reject with icmpx admin-prohibited
        }
      '';
    })

    (lib.mkIf cfg.incus.enable {
      virtualisation.incus = {
        enable = true;
        socketActivation = true;
      };

      # socketActivation drops incus-startup from boot as well. Its
      # `incusd activateifneeded` starts the daemon only for autostarting
      # instances, a network listener or scheduled snapshots, and its stop
      # shuts running instances down with the host.
      systemd.services.incus-startup.wantedBy = [ "multi-user.target" ];

      # incus.service requires lxcfs, so lxcfs starts along with it.
      systemd.services.lxcfs.wantedBy = lib.mkForce [ ];
    })
  ];
}
