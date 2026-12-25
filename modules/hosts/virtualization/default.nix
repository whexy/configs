# Virtualization group: Docker, Podman, Incus.
{ lib, ... }:
{
  options.dotfiles.virtualization = {
    docker = {
      enable = lib.mkEnableOption "Docker";

      gvisor = lib.mkEnableOption "the gVisor (runsc) container runtime";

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

      onDemand = lib.mkEnableOption ''
        starting dockerd on first use of its socket instead of at boot.
        Containers with a restart policy come up only once Docker starts'';

      autoPrune = lib.mkEnableOption ''
        a weekly `docker system prune` of stopped containers, unused
        networks, dangling images and dangling build cache; tagged images
        and volumes are kept, unless `pruneImagesAfter` is set'';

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

      publishAddress = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "127.0.0.1";
        description = ''
          The host address `docker run -p` binds when it names none. Docker's
          port forwarding bypasses the NixOS firewall, so a host on a public
          network sets this to keep published ports off it.
        '';
      };

      manyNetworks = lib.mkEnableOption ''
        room for 4096 Docker networks instead of about 30. Harbor gives every
        trial a network of its own, so the default pools cap how many trials
        run at once. It takes all of 172.16.0.0/12, which the host must not
        reach anything else through'';
    };

    podman.enable = lib.mkEnableOption "Podman";

    incus = {
      enable = lib.mkEnableOption "Incus system containers and VMs";

      onDemand = lib.mkEnableOption ''
        starting incusd on first use of its socket instead of at boot.
        Instances that autostart still bring it up at boot'';
    };
  };
}
