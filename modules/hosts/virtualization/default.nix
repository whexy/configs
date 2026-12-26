# Virtualization group: Docker, Podman, Incus.
{ lib, ... }:
{
  options.dotfiles.virtualization = {
    docker = {
      enable = lib.mkEnableOption ''
        Docker with the gVisor (runsc) runtime. dockerd starts on first use of
        its socket instead of at boot, so containers with a restart policy
        come up only once Docker starts. A weekly `docker system prune`
        removes stopped containers, unused networks, dangling images and
        dangling build cache; tagged images and volumes are kept, unless
        `pruneImagesAfter` is set'';

      buildCacheLimit = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "50GB";
        description = ''
          The disk space Docker's build cache may take before its garbage
          collector removes the least recently used entries; null keeps
          Docker's default, a share of the disk.
        '';
      };

      pruneImagesAfter = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "336h";
        description = ''
          Make the weekly prune also remove tagged images that no container
          uses and that were built longer ago than this; null keeps them.
          The age is the image's build date, not when it was pulled, so an
          old upstream image goes at the first prune that finds it unused.
          Stopped containers and networks younger than this are then kept.
        '';
      };

      memoryCap = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "65%";
        description = ''
          The memory all containers may use together, as systemd's MemoryMax
          takes it; null sets no limit. Containers then run in a slice of
          their own, which also yields the CPU to user sessions under
          contention. A container started with its own `--cgroup-parent` is
          outside it.
        '';
      };

      manyNetworks = lib.mkEnableOption ''
        room for 4096 Docker networks instead of about 30. Harbor gives every
        trial a network of its own, so the default pools cap how many trials
        run at once. It takes all of 172.16.0.0/12, which the host must not
        reach anything else through'';
    };

    podman.enable = lib.mkEnableOption "Podman";

    containerFirewall = {
      hostPorts.enable = lib.mkEnableOption ''
        Docker and Podman containers reaching this host's ports from 1024 up,
        such as a development server or database that an agent runs beside
        them, through the NixOS firewall'';

      publishedPorts.enable = lib.mkEnableOption ''
        the NixOS firewall for ports that containers publish, which would
        otherwise be open to everyone: only this host, the tailnet and local
        containers and Incus guests reach them. A port opened in the NixOS
        firewall is open for containers too, by the number it is published
        under. Refused connections are answered and counted in
        `nft list chain inet nixos-fw published-ports`'';
    };

    incus.enable = lib.mkEnableOption ''
      Incus system containers and VMs. incusd starts on first use of its
      socket instead of at boot, unless an instance autostarts'';
  };
}
